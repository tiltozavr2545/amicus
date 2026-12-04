import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, TextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:native_audio_trimmer/native_audio_trimmer.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../l10n/app_localizations.dart';
import '../../shared/bounded_image.dart';
import '../../shared/media_gallery.dart';
import '../../shared/media_pick_message.dart';
import '../../shared/media_picking.dart';
import '../../shared/photo_viewer_route.dart';
import '../../shared/refresh_after_await.dart';
import '../../shared/signed_url_cache.dart';
import '../../shared/sized_memory_image.dart';
import '../../shared/write_ban.dart';
import '../auth/auth_providers.dart';
import '../connections/friend_profile_screen.dart';
import '../moderation/report_repository.dart';
import '../moderation/report_sheet.dart';
import 'room_avatar.dart';
import 'room_details_screen.dart';
import 'room_wallpaper.dart';
import 'rooms_repository.dart';
import 'voice_draft_store.dart';
import 'voice_message.dart';
import 'voice_playback.dart';
import 'voice_widgets.dart';

part 'room_chat_voice.dart';

/// How long after the last keystroke this viewer stops being "typing".
///
/// Long enough to survive a pause for thought, short enough that a draft
/// abandoned mid-word doesn't leave a lie on someone else's screen. The flag
/// is also cleared on send and on leaving the screen — this timer is only
/// for the case where neither happens.
const _typingIdleTimeout = Duration(seconds: 4);

/// How many messages one page of history holds. The screen names it rather
/// than leaning on the repository's default because it also reads it back:
/// a page shorter than this is the end of the history.
const _pageSize = 50;

/// How long after a failed page load the next attempt is allowed. See
/// [_RoomChatScreenState._lastLoadFailure].
const _loadRetryBackoff = Duration(seconds: 5);

/// How many photos/videos one message may carry. Mirrors the CHECK on
/// `room_messages.media` (20260828120000) — the server refuses an eleventh,
/// and being told so after the upload would be a wasted upload.
const _maxAttachments = 10;

/// Whether [a] and [b] fall on the same calendar day in the viewer's local
/// zone. `createdAt` on both messages and receipts is already local —
/// converted once at [parseTimestamp]'s boundary — so this compares the
/// fields directly rather than converting again.
bool _isSameLocalDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

int _newestFirst(RoomMessage a, RoomMessage b) {
  final byTime = b.createdAt.compareTo(a.createdAt);
  return byTime == 0 ? b.id.compareTo(a.id) : byTime;
}

/// The later of two read/delivered marks. They only ever move forward
/// server-side, so this is what "reconcile these two versions" means — see
/// [_RoomChatScreenState._loadReceipts].
DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

/// The line a reply's quote shows for the message it answers: the text if
/// there is any, "Photo" if it's media with no caption, or the tombstone
/// label if the original was deleted — same fallback order as a room's own
/// last-message preview in the rooms list.
String _replyPreviewSnippet(
  AppLocalizations l10n, {
  required bool isDeleted,
  required String text,
  required bool hasMedia,
  bool hasVoice = false,
}) {
  if (isDeleted) return l10n.deletedMessageLabel;
  if (text.isNotEmpty) return text;
  if (hasVoice) return l10n.voiceMessageLabel;
  return hasMedia ? l10n.mediaMessagePreview : '';
}

/// A room's chat: everyone in the room reads and writes, nobody else can do
/// either — the RLS policy on `room_messages` decides that, and the same
/// policy is applied to the realtime subscription per subscriber.
///
/// Mute and block deliberately do not apply inside a room, so this list has no
/// holes in it: a conversation with someone's half missing reads worse than a
/// conversation with someone you'd rather not hear from.
class RoomChatScreen extends ConsumerStatefulWidget {
  const RoomChatScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<RoomChatScreen> createState() => _RoomChatScreenState();
}

class _RoomChatScreenState extends ConsumerState<RoomChatScreen>
    with WidgetsBindingObserver {
  final _scrollController = ScrollController(keepScrollOffset: false);
  final _messageKeys = <String, GlobalKey>{};
  final _textController = TextEditingController();
  VoiceDraftStore? _voiceStore;
  String? _voiceUser;
  VoiceDraft? _voiceDraft;
  VoicePlayback? _voicePlayback;
  AudioPlayer? _voicePreview;
  (String, Duration, Duration)? _voicePreviewSelection;
  AudioRecorder? _voiceRecorder;
  StreamSubscription<Amplitude>? _voiceAmplitude;
  final _voicePeaks = <int>[];
  Stopwatch? _recordingClock;
  final _voiceElapsed = ValueNotifier(Duration.zero);
  String? _recordingToken;
  Timer? _voiceTick;
  Timer? _voiceLimit;
  bool _voiceBusy = false;
  bool _voiceRestoring = false;

  void _changeVoice(VoidCallback change) => setState(change);

  VoicePlayback get _roomVoicePlayback {
    final playback =
        _voicePlayback ?? ref.read<VoicePlayback>(voicePlaybackProvider);
    _voicePlayback = playback;
    return playback;
  }

  /// Newest first. The scroll origin stays on the first loaded message until
  /// a quote jump needs to address a message that has not been laid out.
  String? _scrollAnchorId;
  double _scrollAnchorAlignment = 0;
  final _messages = <RoomMessage>[];

  // Only HTTP pages establish which part of history is contiguous. Live
  // inserts can arrive on the far side of a gap before a reconnect snapshot.
  final _fetchedMessageIds = <String>{};
  RoomMessage? _historyCursor;

  void Function()? _unsubscribe;
  void Function()? _unsubscribeReceipts;
  bool _isLoading = false;
  bool _hasMore = true;
  bool _isSending = false;
  bool _isPicking = false;
  String? _errorMessage;
  String? _loadError;

  /// Files picked for the message being typed, in the order they will be
  /// sent. They are uploaded on send, not on pick: a draft abandoned before
  /// sending should cost the bucket nothing.
  final _attachments = <PickedMedia>[];

  /// The `client_token` of the draft currently in the composer, minted lazily
  /// on the first send attempt and kept until it either lands or the draft
  /// changes.
  ///
  /// A retry has to reuse this rather than minting its own: `.timeout()`
  /// stops [_send] waiting on a slow request without cancelling it, so on a
  /// bad connection the abandoned insert can still land after the client has
  /// already shown an error — and since the text field is deliberately left
  /// as-is on failure (see [_send]'s catch branch), a user who simply taps
  /// send again is retrying the same draft, not writing a new one. A fresh
  /// token there would dodge `room_messages`' own `client_token` unique index
  /// and post the same line twice.
  String? _pendingSendToken;
  Completer<RoomMessage>? _sendConfirmation;

  RoomPresenceHandle? _presence;

  /// Everyone in this chat right now and everyone typing in it, the viewer
  /// included — filtered out where it is shown, since only the screen knows
  /// who is looking.
  Set<String> _present = const {};
  Set<String> _typing = const {};

  /// What this viewer last announced, so a keystroke doesn't re-announce
  /// "typing" on every character.
  bool _announcedTyping = false;
  Timer? _typingTimer;

  /// Every member's read/delivered marks, keyed by user id — what draws the
  /// ticks on the viewer's own messages. Absent while the first fetch is
  /// still in flight; a bubble with no entry for a member just shows no
  /// status yet rather than guessing.
  final Map<String, RoomMemberReceipt> _receipts = {};

  /// The message being answered, or null when the composer is writing a
  /// plain message. Cleared on send, on cancel, and whenever the draft it
  /// described stops matching what's about to go out — same rule as
  /// [_pendingSendToken], which this also resets for.
  RoomMessage? _replyTarget;

  /// The own message the composer is editing, or null when it is writing a
  /// new one (IMM-208). While set, the input holds that message's text,
  /// [_editKept] its attachments, [_attachments] whatever is added to them,
  /// and send saves the edit instead of posting.
  RoomMessage? _editTarget;

  /// The attachments [_editTarget] already has and should keep. Removing one
  /// here drops it from the message on save; the server then hands back its
  /// path and the object goes after the row (see [RoomsRepository.editMessage]).
  final _editKept = <RoomMessageMedia>[];

  /// Names the folder the edit's new files go into. Kept for the whole edit
  /// rather than minted per attempt: a retry after a timeout that actually
  /// landed then re-uploads to the same paths and sends the same content,
  /// which the server answers as a no-op instead of a second edit.
  String? _pendingEditToken;

  /// The draft that was in the composer when an edit began, put back when
  /// the edit ends — editing an old message should not cost the half-written
  /// new one.
  _ComposerDraft? _stashedDraft;

  /// The message [_scrollToMessage] most recently landed on, briefly tinted
  /// so the jump has something to land ON rather than just moving the list.
  String? _highlightedMessageId;
  Timer? _highlightTimer;

  /// Something happened here that the rooms list does not know about yet: a
  /// read mark moved, or a message went out. Refreshed once on the way out
  /// rather than at the moment it happens — see [_markRead].
  bool _roomListIsStale = false;

  /// The provider container, captured while there is still a context to get
  /// it from, because [dispose] has neither that nor a usable `ref` — the
  /// same trick and the same reason as [refreshAfterAwait], which this calls.
  late final ProviderContainer _container;

  /// A reconciliation with the server is in flight — see [_catchUp], which
  /// has two triggers that regularly fire within a moment of each other.
  bool _isCatchingUp = false;
  bool _catchUpRequested = false;
  int _historyGeneration = 0;
  bool _foreground =
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool _routeVisible = true;
  bool get _chatVisible => _foreground && _routeVisible;

  /// [_buildChatItems]'s answer for the current [_messages], or null when it
  /// has to be worked out again. Dropped by [_updateMessages], which is the
  /// only thing allowed to change the list it is derived from.
  ///
  /// Keep this across rebuilds for composer, presence and receipt changes.
  List<_ChatListItem>? _chatItems;
  final _chatItemIndices = <Key, int>{};

  /// When the last attempt to page in history failed.
  ///
  /// A failure leaves [_hasMore] true — there may well be more, the request
  /// simply didn't get there — and scrolling can check every frame, so the
  /// retry went out again the instant the previous one gave up:
  /// a request every [networkTimeout] for as long as the chat stayed open and
  /// offline. The backoff below leaves the retry in place (it is how this
  /// heals on its own when the connection comes back) and only stops it being
  /// continuous.
  DateTime? _lastLoadFailure;

  /// The page request currently on its way, or null when none is.
  ///
  /// [_isLoading] says the same thing to `build`, but only as a flag — this
  /// is the handle a second caller can *wait on*. Without it, a caller that
  /// arrives mid-request has only two moves, and both are wrong: issue a
  /// duplicate request for the same slice, or give up on a page that was
  /// about to arrive anyway.
  Future<void>? _pageInFlight;

  @override
  void initState() {
    super.initState();
    _container = refreshAfterAwait(context);
    unawaited(_restoreVoiceDraft());
    WidgetsBinding.instance.addObserver(this);
    _loadMore();
    _subscribe();
    _loadReceipts();
    _subscribeReceipts();
    // Opening the chat is reading it. This also silences the room's pushes
    // while the screen is up: the server skips a member whose read mark is
    // fresher than a minute, and every arriving message moves it again.
    _markRead();
    _subscribePresence();
    _scrollController.addListener(_maybeLoadMoreOnScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // An opaque route above the chat keeps its draft mounted, but the chat
    // is no longer visible. Dialogs and sheets leave its ticker mode enabled.
    final visible = TickerMode.of(context);
    if (_routeVisible == visible) return;
    _routeVisible = visible;
    if (!visible) {
      unawaited(_voicePlayback?.stopFor(this));
      unawaited(_voicePreview?.pause());
      if (_recordingClock != null) unawaited(_finishVoiceCapture());
    }
    _updatePresenceActivity();
    if (_chatVisible) _markRead();
  }

  /// Coming back to the app is coming back to the conversation.
  ///
  /// The channel's own re-subscription ([_catchUp]'s other trigger) is the
  /// tidier of the two, because it queries *after* the subscription is live.
  /// This one is the backstop for when the socket does not come back at all —
  /// then nothing would ever arrive, and a chat frozen at whatever was true
  /// before the app was backgrounded is the worst of the available answers.
  ///
  /// The read mark and the receipts are refreshed for the same reason: both
  /// moved while this screen was not being told about anything.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground != foreground) {
      _foreground = foreground;
      _updatePresenceActivity();
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_voicePreview?.pause());
      if (_recordingClock != null) unawaited(_finishVoiceCapture());
      setState(() {
        _present = const {};
        _typing = const {};
      });
    }
    if (!_foreground) return;
    _catchUp();
    _loadReceipts();
    _markRead();
  }

  void _updatePresenceActivity() {
    if (!_chatVisible) _stopTyping();
    _presence?.setActive(_chatVisible);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voiceLimit?.cancel();
    _voiceTick?.cancel();
    _voiceElapsed.dispose();
    unawaited(_voiceAmplitude?.cancel());
    unawaited(_voicePlayback?.stopFor(this));
    unawaited(_voicePreview?.dispose());
    if (!_voiceBusy && _recordingClock != null) {
      unawaited(_voiceRecorder?.cancel());
    }
    unawaited(_voiceRecorder?.dispose());
    // Unsubscribing is not optional: the channel outlives this State
    // otherwise, and its callbacks would call setState on a dead widget.
    _unsubscribe?.call();
    _unsubscribeReceipts?.call();
    // Leaving the screen is leaving the chat: without this the viewer stays
    // "present" in a room nobody has open, and "typing" can outlive the
    // draft that caused it.
    _typingTimer?.cancel();
    _highlightTimer?.cancel();
    _presence?.unsubscribe();
    _scrollController.dispose();
    _textController.dispose();
    super.dispose();
  }

  /// The one refresh of the rooms list this screen owes it, collected on the
  /// way out instead of once per message — see [_markRead].
  ///
  /// Two constraints meet here and between them leave exactly one place to
  /// put this. Riverpod refuses to have a provider modified from **any**
  /// widget life-cycle method, [deactivate] and [dispose] included ("Tried to
  /// modify a provider while the widget tree was building"), so the bump has
  /// to be deferred past the current frame. And `ref` cannot carry it there:
  /// it is backed by this element, which is what is being taken down — hence
  /// [_container], captured in [initState] (see [refreshAfterAwait] for the
  /// rule in full).
  @override
  void deactivate() {
    if (_roomListIsStale) {
      _roomListIsStale = false;
      final container = _container;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          container.read(roomsRefreshTickProvider.notifier).bump();
        } catch (_) {
          // The container itself is gone — the whole `ProviderScope` was torn
          // down in the same frame (sign-out, hot restart). Then there is no
          // rooms list left to be stale, and nothing to report to.
        }
      });
    }
    super.deactivate();
  }

  /// [_messages] with its day separators, worked out once per change to the
  /// list rather than once per caller — see [_chatItems].
  List<_ChatListItem> get _chatListItems {
    if (_chatItems case final items?) return items;
    final items = _buildChatItems();
    _chatItemIndices.clear();
    for (var index = 0; index < items.length; index++) {
      _chatItemIndices[items[index].key] = index;
    }
    return _chatItems = items;
  }

  /// The one way [_messages] is allowed to change: it repaints and drops the
  /// derived [_chatItems], which would otherwise go on describing the list as
  /// it was before [change] ran.
  void _updateMessages(VoidCallback change) {
    setState(() {
      change();
      _chatItems = null;
      if (_scrollAnchorId != null &&
          !_messages.any((message) => message.id == _scrollAnchorId)) {
        _scrollAnchorId = null;
        _scrollAnchorAlignment = 0;
      }
    });
    final playback = _voicePlayback;
    if (playback != null && playback.ownsPlayback(this)) {
      unawaited(
        playback.removeUnavailable(this, {
          for (final message in _messages)
            if (message.voice != null) message.id,
        }),
      );
    }
  }

  void _insertMessage(RoomMessage message) {
    final index = _messages.indexWhere(
      (known) => _newestFirst(message, known) < 0,
    );
    _messages.insert(index == -1 ? _messages.length : index, message);
  }

  /// A reversed viewport still reports the older end as extentAfter.
  void _maybeLoadMoreOnScroll() {
    if (!_hasMore || _isLoading || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.hasContentDimensions && position.extentAfter < 160) {
      _loadMore();
    }
  }

  void _subscribe() {
    _unsubscribe = ref
        .read(roomsRepositoryProvider)
        .subscribeToMessages(
          roomId: widget.roomId,
          onInsert: (message) {
            if (!mounted) return;
            _confirmPendingSend(message);
            // The sender already inserted its own message from [_send] — the
            // echo of it arrives here too, and without this check it would
            // appear twice.
            if (_messages.any((m) => m.id == message.id)) return;
            _updateMessages(() => _insertMessage(message));
            _markRead();
          },
          onUpdate: (message) {
            if (!mounted) return;
            final index = _messages.indexWhere((m) => m.id == message.id);
            if (index == -1) return;
            // An edit or a tombstone arrives as the bare row — keep the
            // author name and quote this screen already had for it.
            _updateMessages(
              () => _messages[index] = message.withEmbedsFrom(_messages[index]),
            );
            // Deleted from another device mid-edit: there is nothing left to
            // save the edit into.
            if (message.isDeleted && _editTarget?.id == message.id) {
              _endEdit();
            }
          },
          onReady: _catchUp,
        );
  }

  void _subscribePresence() {
    final viewerId = ref.read(currentUserIdProvider);
    if (viewerId == null) return;
    _presence = ref
        .read(roomsRepositoryProvider)
        .subscribeToPresence(
          roomId: widget.roomId,
          userId: viewerId,
          active: _chatVisible,
          onChange: (present, typing) {
            if (!mounted ||
                (setEquals(_present, present) && setEquals(_typing, typing))) {
              return;
            }
            setState(() {
              _present = present;
              _typing = typing;
            });
          },
          // Asked on every join, including the rejoin after the app comes
          // back from the background — see [RoomsRepository.subscribeToPresence].
          // The composer is the only place that knows the answer, and
          // [_announcedTyping] has to be re-synced with it here: the previous
          // channel is gone, so whatever was announced on it no longer counts,
          // and leaving the flag set would make [_announceTyping] skip the
          // keystroke that should have re-raised the indicator.
          onSubscribed: () {
            if (!mounted || !_chatVisible) return false;
            final typing =
                _editTarget == null &&
                _textController.text.trim().isNotEmpty &&
                (_typingTimer?.isActive ?? false);
            _announcedTyping = typing;
            return typing;
          },
        );
  }

  /// Announces "typing" while there is something to type, and takes it back
  /// [_typingIdleTimeout] after the last keystroke.
  void _onDraftChanged(String text) {
    // Selection and composing-range changes do not change the send payload.
    _pendingSendToken = null;
    _saveVoiceEdits();
    _typingTimer?.cancel();
    final typing =
        _chatVisible && _editTarget == null && text.trim().isNotEmpty;
    if (typing) {
      _typingTimer = Timer(_typingIdleTimeout, () => _announceTyping(false));
    }
    _announceTyping(typing);
  }

  void _stopTyping() {
    _typingTimer?.cancel();
    _announceTyping(false);
  }

  void _announceTyping(bool typing) {
    if (typing == _announcedTyping) return;
    _announcedTyping = typing;
    _presence?.setTyping(typing);
  }

  /// The line under the room's name: who is typing, or who is here.
  ///
  /// Typing wins over presence — it is the more specific fact, and it is the
  /// one worth watching. In a two-person room neither needs a name (there is
  /// only one other person); in a group both are named, because "someone is
  /// typing" in a room of five says almost nothing.
  String? _presenceLine(AppLocalizations l10n, Room? room, String? viewerId) {
    if (room == null || !_chatVisible) return null;
    final others = {
      for (final member in room.othersThan(viewerId)) member.userId,
    };
    final typing = _typing.intersection(others);
    final present = _present.intersection(others);

    if (typing.isNotEmpty) {
      if (room.isDirect || typing.length > 1) {
        return typing.length > 1
            ? l10n.severalTypingStatus(typing.length)
            : l10n.typingStatus;
      }
      final name = room.memberById(typing.first)?.name;
      return name == null ? l10n.typingStatus : l10n.someoneTypingStatus(name);
    }
    if (present.isEmpty) return null;
    return room.isDirect
        ? l10n.onlineStatus
        : l10n.onlineCountStatus(present.length);
  }

  void _openMemberProfile(RoomMember member) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => FriendProfileScreen(
          friendId: member.userId,
          friendName: member.name,
          avatarPath: member.avatarPath,
        ),
      ),
    );
  }

  Future<void> _markRead() async {
    if (!mounted || !_chatVisible) return;
    try {
      await ref.read(roomsRepositoryProvider).markRoomRead(widget.roomId);
      // The unread badge in the room list is now wrong by exactly this room —
      // but the list is behind this screen and nobody is looking at it, so
      // the refresh waits for the way out (see [deactivate]).
      //
      // It used to happen here, on every arriving message, and that one line
      // was the most expensive thing in the room. A bump refetches the whole
      // list through `my_rooms()` — a lateral per room for its last message,
      // a `count(*)` for its unread and an aggregation of its members — and
      // `fetchRooms()` follows it with `mark_rooms_delivered()`, which
      // rewrote every one of this viewer's `room_members` rows. Those rows
      // are published to realtime, so each rewrite woke every member of every
      // one of those rooms, whose screens then did the same thing back. Three
      // round trips and a fan-out, per message, for a badge nobody could see.
      _roomListIsStale = true;
    } catch (_) {
      // Best effort by design: failing to move a read mark is not worth a
      // message on screen, and the next open tries again.
    }
  }

  Future<void> _loadReceipts() async {
    if (!mounted || !_foreground) return;
    try {
      final receipts = await ref
          .read(roomsRepositoryProvider)
          .fetchMemberReceipts(widget.roomId);
      if (!mounted) return;
      setState(() {
        for (final fetched in receipts) {
          final known = _receipts[fetched.userId];
          // Merged, not assigned. This used to replace the map wholesale,
          // and it races the subscription that starts in the same
          // `initState`: a mark that moved while the fetch was in flight
          // arrives first and was then overwritten by the older values the
          // fetch was already carrying, so the tick went stale until the
          // next event happened to move it again. Marks only ever move
          // forward server-side, so the later of the two is right whichever
          // of them got here first — and the two move independently, which
          // is why they are compared one by one rather than as a pair.
          _receipts[fetched.userId] = known == null
              ? fetched
              : RoomMemberReceipt(
                  userId: fetched.userId,
                  lastReadAt: _later(known.lastReadAt, fetched.lastReadAt),
                  lastDeliveredAt: _later(
                    known.lastDeliveredAt,
                    fetched.lastDeliveredAt,
                  ),
                );
        }
      });
    } catch (_) {
      // Best effort, same reasoning as `_markRead`: a stale tick is not
      // worth a message on screen, and the next open tries again.
    }
  }

  void _subscribeReceipts() {
    _unsubscribeReceipts = ref
        .read(roomsRepositoryProvider)
        .subscribeToMemberReceipts(
          roomId: widget.roomId,
          onUpdate: (receipt) {
            if (!mounted) return;
            setState(() => _receipts[receipt.userId] = receipt);
          },
          // The channel was down, so somebody's mark may have moved without
          // this screen being told. Re-reading them is the receipts' half of
          // what [_catchUp] does for the messages themselves — and
          // [_loadReceipts] merges rather than assigns, so an event that
          // arrives while the fetch is in flight is not overwritten by the
          // older values it was already carrying.
          onReady: _loadReceipts,
        );
  }

  /// Reconciles the list with the server after a stretch during which
  /// nothing could have been delivered to it.
  ///
  /// Realtime is a stream, not a log: whatever happened while the socket was
  /// down is not replayed when it comes back, so after every trip to the
  /// background this list is missing every message sent meanwhile — and every
  /// deletion, which arrives as an edit to a row already here. Neither would
  /// ever have shown up: `_loadMore` only ever pages *older*, so the chat
  /// stayed wrong until it was closed and reopened.
  ///
  /// Re-reading the newest page covers both. It can be stitched to older
  /// history if it overlaps a page previously fetched from the server:
  ///
  ///  * **it overlaps** — nothing happened between that page and this list,
  ///    so the new messages are prepended and the rest are replaced in place,
  ///    which is what brings the tombstones.
  ///  * **it doesn't** — a page's worth arrived and there may be more still
  ///    between the two, so stitching would put a hole in the middle of the
  ///    conversation. The list starts again from that page instead: losing
  ///    the scroll position is a nuisance, a conversation with a silent gap
  ///    in it is a lie.
  Future<void> _catchUp() async {
    if (!mounted || !_foreground) return;
    _catchUpRequested = true;
    if (_isCatchingUp) return;
    _isCatchingUp = true;
    try {
      while (_catchUpRequested && mounted && _foreground) {
        final paging = _pageInFlight;
        if (paging != null) await paging;
        if (!mounted || !_foreground) return;
        _catchUpRequested = false;
        await _reconcileLatestPage();
      }
    } finally {
      _isCatchingUp = false;
    }
  }

  Future<void> _reconcileLatestPage() async {
    final knownBeforeRequest = {for (final message in _messages) message.id};
    final fetchedBeforeRequest = Set.of(_fetchedMessageIds);
    try {
      final page = await ref
          .read(roomsRepositoryProvider)
          .fetchMessages(roomId: widget.roomId, limit: _pageSize);
      if (!mounted) return;
      final hasOlderPage = page.length == _pageSize;
      final keepOlderHistory =
          hasOlderPage &&
          page.any((message) => fetchedBeforeRequest.contains(message.id));
      final oldest = page.lastOrNull;
      final current = {for (final message in _messages) message.id: message};
      final merged = <String, RoomMessage>{
        for (final message in _messages)
          if ((keepOlderHistory && _newestFirst(message, oldest!) > 0) ||
              (!knownBeforeRequest.contains(message.id) &&
                  (oldest == null || _newestFirst(message, oldest) < 0)))
            message.id: message,
      };
      for (final fetched in page) {
        final message = current[fetched.id];
        merged[fetched.id] = _mergeFetched(message, fetched);
      }
      _updateMessages(() {
        _messages
          ..clear()
          ..addAll(merged.values.toList()..sort(_newestFirst));
        _fetchedMessageIds.retainAll(merged.keys.toSet());
        _fetchedMessageIds.addAll(page.map((message) => message.id));
        if (!keepOlderHistory) {
          _historyGeneration++;
          _historyCursor = oldest;
          _hasMore = hasOlderPage;
        } else {
          final cursor = _historyCursor;
          if (cursor == null || _newestFirst(oldest!, cursor) > 0) {
            _historyCursor = oldest;
          }
        }
        if (_lastLoadFailure != null) {
          _lastLoadFailure = null;
          _loadError = null;
        }
      });
      if (_pendingSendToken case final token?) {
        for (final message in page) {
          if (message.clientToken == token) _confirmPendingSend(message);
        }
      }
      if (page.any((message) => !current.containsKey(message.id))) {
        unawaited(_markRead());
      }
      // A short page covers the entire room. A full page can only confirm
      // omissions at or above its oldest row.
      _reconcileComposer(merged, (target) {
        return !merged.containsKey(target.id) &&
            (!hasOlderPage || _newestFirst(target, oldest!) <= 0);
      });
      if (hasOlderPage) await _refreshOlderMessages(oldest!);
    } catch (_) {
      // A later resume or channel join tries again after a failed request.
    }
  }

  Future<void> _refreshOlderMessages(RoomMessage oldestOnLatestPage) async {
    final ids = {
      for (final message in [
        ..._messages,
        _editTarget,
        _replyTarget,
        _stashedDraft?.replyTarget,
      ])
        if (message != null && _newestFirst(message, oldestOnLatestPage) > 0)
          message.id,
    };
    if (ids.isEmpty) return;
    final rows = await ref
        .read(roomsRepositoryProvider)
        .fetchMessagesByIds(roomId: widget.roomId, ids: ids.toList());
    if (!mounted) return;
    final fetched = {for (final message in rows) message.id: message};
    final merged = <String, RoomMessage>{
      for (final message in _messages)
        if (!ids.contains(message.id))
          message.id: message
        else if (fetched[message.id] case final row?)
          message.id: _mergeFetched(message, row),
    };
    _updateMessages(() {
      _messages
        ..clear()
        ..addAll(merged.values);
      _fetchedMessageIds.retainAll(merged.keys.toSet());
    });
    _reconcileComposer(
      fetched,
      (target) => ids.contains(target.id) && !fetched.containsKey(target.id),
    );
  }

  void _reconcileComposer(
    Map<String, RoomMessage> visible,
    bool Function(RoomMessage) wasRemoved,
  ) {
    if (_stashedDraft case final stash?) {
      if (stash.replyTarget case final target? when wasRemoved(target)) {
        _stashedDraft = _ComposerDraft(
          text: stash.text,
          attachments: stash.attachments,
          replyTarget: null,
          sendToken: null,
        );
      }
    }
    if (_editTarget case final target?) {
      if (wasRemoved(target) || visible[target.id]?.isDeleted == true) {
        _endEdit();
      }
    }
    if (_replyTarget case final target? when wasRemoved(target)) _cancelReply();
  }

  RoomMessage _mergeFetched(RoomMessage? current, RoomMessage fetched) {
    // Realtime can have a newer body while HTTP carries the current joins.
    // A missing quote in the server response clears an earlier preview.
    return current != null && _isNewerRevision(current, fetched)
        ? current.withEmbedsFrom(fetched, replace: true)
        : fetched;
  }

  bool _isNewerRevision(RoomMessage live, RoomMessage fetched) {
    if (live.isDeleted != fetched.isDeleted) return live.isDeleted;
    final liveEdit = live.editedAt;
    final fetchedEdit = fetched.editedAt;
    return liveEdit != null &&
        (fetchedEdit == null || liveEdit.isAfter(fetchedEdit));
  }

  /// Pages in the next slice of older history.
  ///
  /// Returns whether waiting on this call moved anything: `true` when a page
  /// was fetched, or when one was already on its way and this call waited it
  /// out; `false` when nothing was done and nothing more can be right now —
  /// the history is exhausted, or the retry backoff after a failure is still
  /// open.
  ///
  /// That answer is not decoration. [_scrollToMessage] pages in a loop until
  /// the message it wants appears, and while this returned `void` a no-op was
  /// indistinguishable there from a page that simply didn't contain it: the
  /// backoff branch below returned on an already-completed future every
  /// iteration, so offline the loop became a spin on the event loop — 100% of
  /// a core for as long as the chat stayed open, healing only if the network
  /// came back. **Anything that loops on this has to stop on `false`.**
  ///
  /// The in-flight branch counts as progress rather than as "nothing can be
  /// done", and that distinction is what keeps the loop both terminating and
  /// honest. Whatever the awaited page brings, the caller's next turn sees a
  /// list that grew, a [_hasMore] that is now false, or a [_lastLoadFailure]
  /// that stops it — so the loop still ends, without giving up a round trip
  /// early on a page that was already coming.
  Future<bool> _loadMore() async {
    final inFlight = _pageInFlight;
    if (inFlight != null) {
      await inFlight;
      return true;
    }
    if (!_hasMore) return false;
    // See [_lastLoadFailure]: the scroll trigger fires every frame, so
    // without this a failure turned into a request every [networkTimeout],
    // forever.
    final failedAt = _lastLoadFailure;
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < _loadRetryBackoff) {
      return false;
    }
    final request = _fetchOlderPage();
    _pageInFlight = request;
    try {
      await request;
    } finally {
      _pageInFlight = null;
    }
    return true;
  }

  /// The request half of [_loadMore], with every early return already made.
  /// Split out so [_loadMore] can hand the future to a concurrent caller
  /// before this one's first `await`.
  Future<void> _fetchOlderPage() async {
    final generation = _historyGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final page = await ref
          .read(roomsRepositoryProvider)
          .fetchMessages(
            roomId: widget.roomId,
            before: _historyCursor,
            limit: _pageSize,
          );
      if (!mounted || generation != _historyGeneration) return;
      _lastLoadFailure = null;
      _updateMessages(() {
        // A realtime insert can land while this page is in flight and would
        // then be in both — the id check keeps the list a set.
        final known = {for (final m in _messages) m.id};
        _messages.addAll(page.where((m) => !known.contains(m.id)));
        _messages.sort(_newestFirst);
        _fetchedMessageIds.addAll(page.map((message) => message.id));
        if (page.isNotEmpty) _historyCursor = page.last;
        // A short page is the end of the history. `isNotEmpty` was not: a
        // full last page is non-empty, so there was always one more request
        // after it, answered with nothing.
        _hasMore = page.length == _pageSize;
      });
    } catch (e) {
      if (!mounted || generation != _historyGeneration) return;
      _lastLoadFailure = DateTime.now();
      setState(
        () => _loadError = AppLocalizations.of(
          context,
        )!.failedToLoadMessagesError,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickAttachments() async {
    if (_voiceDraft != null ||
        _recordingClock != null ||
        _voiceBusy ||
        _editTarget?.voice != null) {
      return;
    }
    if (_isPicking || _isSending) return;
    final l10n = AppLocalizations.of(context)!;
    final remaining = _maxAttachments - _attachments.length - _editKept.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.mediaLimitMessage)));
      return;
    }
    // Set before the picker rather than after, for the reason the composer
    // learned the hard way: the picker raises its own activity, and until it
    // returns nothing here has changed, so a second tap opened a second
    // picker and both batches were then trimmed against the same stale
    // `remaining`.
    setState(() => _isPicking = true);

    final MediaPickResult result;
    try {
      result = await pickMediaFiles(remaining: remaining);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isPicking = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.failedToAddMediaError)));
      return;
    }
    // The picker hands control to another activity, so this State can be gone
    // by the time it resolves.
    if (!mounted) return;
    setState(() {
      _attachments.addAll(result.items);
      _isPicking = false;
      if (result.items.isNotEmpty) _pendingSendToken = null;
    });
    if (mediaPickProblemMessage(result.firstProblem, l10n)
        case final message?) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _send() async {
    final l10n = AppLocalizations.of(context)!;
    final text = _textController.text.trim();
    final draft = _voiceDraft;
    // A photo with no caption is a message; an empty everything is not.
    if ((text.isEmpty && _attachments.isEmpty && draft == null) ||
        _isSending ||
        _isPicking ||
        _voiceBusy ||
        _recordingClock != null) {
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });
    _stopTyping();
    final clientToken = _pendingSendToken ??= const Uuid().v4();
    final confirmation = _sendConfirmation = Completer<RoomMessage>();
    final replyToId = _replyTarget?.id ?? draft?.replyToId;
    try {
      final request = draft != null
          ? _sendVoiceDraft(
              draft: draft,
              text: text,
              clientToken: clientToken,
              replyToId: replyToId,
            )
          : ref
                .read(roomsRepositoryProvider)
                .sendMessage(
                  roomId: widget.roomId,
                  authorId: ref.read(currentUserIdProvider)!,
                  text: text,
                  clientToken: clientToken,
                  media: List.of(_attachments),
                  replyToId: replyToId,
                );
      final message = await Future.any([request, confirmation.future]);
      if (!mounted) return;
      _finishSend(message);
    } catch (e) {
      if (!mounted) return;
      // The draft (and [_pendingSendToken]) deliberately survive a failure:
      // this is what lets a plain retap of send be answered by the unique
      // index instead of posting a second row.
      final bannedUntil = writeBanUntil(e);
      setState(
        () => _errorMessage = bannedUntil != null
            ? l10n.writeRestrictedError(bannedUntil)
            : l10n.failedToSendMessageError,
      );
    } finally {
      _sendConfirmation = null;
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _confirmPendingSend(RoomMessage message) {
    if (_pendingSendToken == null ||
        message.clientToken != _pendingSendToken ||
        message.authorId != ref.read(currentUserIdProvider) ||
        _editTarget != null) {
      return;
    }
    if (_sendConfirmation case final confirmation?) {
      if (!confirmation.isCompleted) confirmation.complete(message);
    } else {
      // The insert may arrive after HTTP has already reported a timeout.
      _finishSend(message);
    }
  }

  void _finishSend(RoomMessage message) {
    final draft = _voiceDraft;
    final sentToken = message.clientToken ?? _pendingSendToken;
    if (draft != null && sentToken != null) {
      unawaited(
        _clearSentVoiceDraft(
          _voiceStore!,
          _voiceUser!,
          widget.roomId,
          draft,
          sentToken,
        ),
      );
    }
    _textController.clear();
    _updateMessages(() {
      _pendingSendToken = null;
      _voiceDraft = null;
      _attachments.clear();
      _replyTarget = null;
      _errorMessage = null;
      final index = _messages.indexWhere((m) => m.id == message.id);
      if (index == -1) {
        _insertMessage(message);
      } else {
        final known = _messages[index];
        _messages[index] = _isNewerRevision(known, message)
            ? known.withEmbedsFrom(message)
            : message.withEmbedsFrom(known);
      }
    });
    _roomListIsStale = true;
  }

  Future<void> _delete(RoomMessage message) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteMessageDialogTitle),
        content: Text(l10n.deleteMessageDialogContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancelButton),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.deleteButton),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(roomsRepositoryProvider).deleteMessage(message.id);
      // The realtime UPDATE will bring the tombstone, but only if the socket
      // is up — repaint from here too rather than trusting it.
      if (!mounted) return;
      final index = _messages.indexWhere((m) => m.id == message.id);
      if (index != -1) {
        _updateMessages(
          () => _messages[index] = RoomMessage(
            id: message.id,
            roomId: message.roomId,
            authorId: message.authorId,
            text: '',
            createdAt: message.createdAt,
            authorName: message.authorName,
            deletedAt: DateTime.now(),
          ),
        );
      }
      if (_editTarget?.id == message.id) _endEdit();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.failedToDeleteMessageError)));
    }
  }

  /// Puts own [message] into the composer for editing: its text in the
  /// field, its attachments in the strip. Whatever draft was there is set
  /// aside and comes back when the edit ends, saved or not.
  void _startEdit(RoomMessage message) {
    if (_isSending ||
        _isPicking ||
        _voiceBusy ||
        _voiceDraft != null ||
        _recordingClock != null) {
      return;
    }
    _stopTyping();
    final stash =
        _stashedDraft ??
        _ComposerDraft(
          text: _textController.text,
          attachments: List.of(_attachments),
          replyTarget: _replyTarget,
          sendToken: _pendingSendToken,
        );
    setState(() {
      _stashedDraft = stash;
      _editTarget = message;
      _pendingEditToken = null;
      _editKept
        ..clear()
        ..addAll(message.media);
      _attachments.clear();
      _replyTarget = null;
      _errorMessage = null;
    });
    _textController.text = message.text;
  }

  /// Leaves edit mode and puts the set-aside draft back.
  void _endEdit() {
    final stash = _stashedDraft;
    setState(() {
      _editTarget = null;
      _pendingEditToken = null;
      _editKept.clear();
      _attachments
        ..clear()
        ..addAll(stash?.attachments ?? const []);
      _replyTarget = stash?.replyTarget;
      _stashedDraft = null;
      _pendingSendToken = stash?.sendToken;
    });
    _textController.text = stash?.text ?? '';
  }

  /// Saves the edit in the composer. An edit that changes nothing just
  /// leaves edit mode; one that would leave the message empty is refused
  /// here the same way an empty send is — removing everything is what
  /// delete is for.
  Future<void> _saveEdit() async {
    final target = _editTarget;
    if (target == null || _isSending || _isPicking) return;
    final l10n = AppLocalizations.of(context)!;
    final text = _textController.text.trim();
    if (text.isEmpty &&
        _editKept.isEmpty &&
        _attachments.isEmpty &&
        target.voice == null) {
      return;
    }

    final unchanged =
        text == target.text &&
        _attachments.isEmpty &&
        _editKept.length == target.media.length &&
        [
          for (var i = 0; i < _editKept.length; i++)
            _editKept[i].storagePath == target.media[i].storagePath,
        ].every((same) => same);
    if (unchanged) {
      _endEdit();
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });
    final editToken = _pendingEditToken ??= const Uuid().v4();
    try {
      final edited = await ref
          .read(roomsRepositoryProvider)
          .editMessage(
            message: target,
            text: text,
            kept: List.of(_editKept),
            added: List.of(_attachments),
            editToken: editToken,
          );
      if (!mounted) return;
      final index = _messages.indexWhere((m) => m.id == edited.id);
      if (index != -1) {
        _updateMessages(
          () => _messages[index] = edited.withEmbedsFrom(_messages[index]),
        );
      }
      if (_editTarget?.id == target.id) _endEdit();
      // The room's last-message preview may be the line just reworded.
      _roomListIsStale = true;
    } catch (e) {
      if (!mounted) return;
      // The edit stays in the composer, same as a failed send's draft.
      final bannedUntil = writeBanUntil(e);
      setState(
        () => _errorMessage = bannedUntil != null
            ? l10n.writeRestrictedError(bannedUntil)
            : isEditWindowPassed(e)
            ? l10n.editWindowPassedError
            : l10n.failedToEditMessageError,
      );
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  /// Picks [message] as what the next send answers. Replying to a tombstone
  /// is refused a level up (see [_MessageBubble]'s `onReply`) — there is
  /// nothing left to quote.
  void _startReply(RoomMessage message) {
    if (_isSending || _isPicking) return;
    setState(() {
      _replyTarget = message;
      _pendingSendToken = null;
    });
    _saveVoiceEdits();
  }

  void _cancelReply() {
    setState(() {
      _replyTarget = null;
      _pendingSendToken = null;
    });
    _saveVoiceEdits(cancelReply: true);
  }

  /// What a reply's quote should show for the message it answers, or null
  /// when nothing usable is known about it.
  ///
  /// The original as [_messages] holds it comes first, and the embedded
  /// [RoomMessage.replyToPreview] only after it. The loaded copy is the live
  /// one — realtime keeps it current when the original is edited or deleted
  /// (IMM-208) — while the embed is a snapshot taken when the reply was
  /// fetched, and would go on quoting the words the author has since taken
  /// back. The embed still answers for an original older than anything paged
  /// in. If neither knows it, the quote shows "unavailable" rather than a
  /// blank — [_scrollToMessage] still knows how to look further before giving
  /// up.
  RoomMessageReplyPreview? _resolveReplyPreview(
    RoomMessage message,
    Room? room,
  ) {
    final replyToId = message.replyToId;
    if (replyToId == null) return null;
    for (final candidate in _messages) {
      if (candidate.id != replyToId) continue;
      return RoomMessageReplyPreview(
        id: candidate.id,
        text: candidate.text,
        hasMedia: candidate.media.isNotEmpty,
        hasVoice: candidate.voice != null,
        authorName:
            room?.memberById(candidate.authorId)?.name ?? candidate.authorName,
        isDeleted: candidate.isDeleted,
      );
    }
    return message.replyToPreview;
  }

  /// Scrolls to and briefly highlights the message a reply's quote points at.
  /// Pages in older history first when it isn't loaded yet — a reply can
  /// answer a message from well before the first page fetched.
  Future<void> _scrollToMessage(String messageId) async {
    var index = _chatListItems.indexWhere(
      (item) => item.message?.id == messageId,
    );
    final needsPaging = index == -1;
    while (index == -1 && _hasMore) {
      // Stopping on `false` is what makes this a loop rather than a spin: see
      // [_loadMore]. It reports that it did nothing AND can do nothing right
      // now — the backoff after a failed page is still open — and since that
      // branch returns on an already-completed future, going round again
      // would burn a core until the connection came back rather than page
      // anything in.
      final moved = await _loadMore();
      if (!mounted) return;
      index = _chatListItems.indexWhere(
        (item) => item.message?.id == messageId,
      );
      if (!moved) break;
    }
    if (!mounted) return;
    if (needsPaging && index != -1) {
      // The scroll controller clamps to the previous layout's item count
      // until the newly fetched page has been built.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      index = _chatListItems.indexWhere(
        (item) => item.message?.id == messageId,
      );
    }
    if (index == -1) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.chatOriginalMessageUnavailableLabel,
          ),
        ),
      );
      return;
    }
    final target = _messageKeys[messageId]?.currentContext;
    if (target == null || !target.mounted) {
      // A distant row has no pixel offset yet. Give it the viewport's
      // origin so the slivers can lay it out directly.
      setState(() {
        _scrollAnchorId = messageId;
        _scrollAnchorAlignment = 0.5;
      });
    } else {
      await Scrollable.ensureVisible(
        target,
        alignment: 0.5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
    if (!mounted) return;
    setState(() => _highlightedMessageId = messageId);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _highlightedMessageId = null);
    });
  }

  /// [_messages] (newest first) with a day-label row spliced in wherever two
  /// consecutive messages fall on different calendar days.
  ///
  /// Rebuilt from [_messages] on every call rather than kept as state of its
  /// own: a live insert at index 0, an edit in place, and "load more"
  /// appending at the end all change day boundaries in different spots, and
  /// a derived list can't drift out of sync with its source the way a
  /// maintained one could.
  List<_ChatListItem> _buildChatItems() {
    final items = <_ChatListItem>[];
    for (var i = 0; i < _messages.length; i++) {
      final message = _messages[i];
      items.add(_ChatListItem.message(message));
      final next = i + 1 < _messages.length ? _messages[i + 1] : null;
      // The list is newest-first with `reverse: true`, so a day's separator
      // belongs right after its oldest message in list order — which is
      // above that message on screen, where the day's block starts.
      if (next == null || !_isSameLocalDay(message.createdAt, next.createdAt)) {
        items.add(_ChatListItem.daySeparator(message.createdAt));
      }
    }
    return items;
  }

  Widget _buildHistory(IndexedWidgetBuilder buildRow) {
    final items = _chatListItems;
    // Select the first anchor from the first layout, after any data that
    // arrived together with the initial page has been merged.
    final anchorId = _scrollAnchorId ??= _messages.firstOrNull?.id;
    final anchorIndex = anchorId == null
        ? 0
        : _chatItemIndices[ValueKey(anchorId)] ?? 0;
    final olderStart = items.isEmpty ? 0 : anchorIndex + 1;
    const center = ValueKey('chat-history-center');

    Widget row(BuildContext context, int index) {
      final child = buildRow(context, index);
      if (index == items.length) return child;
      return IndexedSemantics(
        key: items[index].key,
        index: index,
        child: child,
      );
    }

    // Newer rows grow outward on the other side of the center sliver.
    // The origin and the pixel offsets of older rows stay put during a drag
    // or fling, even when a new date label is inserted with a message.
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) _maybeLoadMoreOnScroll();
        return false;
      },
      child: CustomScrollView(
        key: ValueKey((_scrollAnchorId, _scrollAnchorAlignment)),
        controller: _scrollController,
        reverse: true,
        center: center,
        anchor: _scrollAnchorAlignment,
        physics: const _ChatScrollPhysics(),
        semanticChildCount: items.length,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverList.builder(
              addSemanticIndexes: false,
              itemCount: anchorIndex,
              itemBuilder: (context, index) =>
                  row(context, anchorIndex - 1 - index),
              findChildIndexCallback: (key) {
                final index = _chatItemIndices[key];
                return index != null && index < anchorIndex
                    ? anchorIndex - 1 - index
                    : null;
              },
            ),
          ),
          SliverPadding(
            key: center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverList.builder(
              addSemanticIndexes: false,
              itemCount: items.isEmpty ? 0 : 1,
              itemBuilder: (context, _) => row(context, anchorIndex),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            sliver: SliverList.builder(
              addSemanticIndexes: false,
              itemCount: items.length - olderStart + (_isLoading ? 1 : 0),
              itemBuilder: (context, index) => row(context, olderStart + index),
              findChildIndexCallback: (key) {
                final index = _chatItemIndices[key];
                return index != null && index >= olderStart
                    ? index - olderStart
                    : null;
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final room = ref.watch(roomProvider(widget.roomId));
    final viewerId = ref.watch(currentUserIdProvider);

    final status = _presenceLine(l10n, room, viewerId);
    final chatItems = _chatListItems;
    final error = _errorMessage ?? _loadError;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Tooltip(
          message: room?.isDirect == true
              ? l10n.profileTitle
              : l10n.roomMembersTitle,
          child: InkWell(
            key: const ValueKey('chat-header-link'),
            borderRadius: BorderRadius.circular(12),
            onTap: room == null
                ? null
                : () {
                    final others = room.othersThan(viewerId);
                    if (room.isDirect && others.isNotEmpty) {
                      _openMemberProfile(others.first);
                    } else {
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              RoomDetailsScreen(roomId: widget.roomId),
                        ),
                      );
                    }
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  if (room != null) ...[
                    RoomAvatar(room: room, viewerId: viewerId, radius: 18),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          room == null
                              ? l10n.roomChatTitle
                              : roomDisplayName(
                                  room,
                                  viewerId,
                                  fallback: l10n.roomFallbackName,
                                ),
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Visibility(
                          visible: status != null,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: Text(
                            status ?? ' ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          // Who is in the room, its name and its picture — one level down
          // from the conversation, the way a messenger puts them.
          IconButton(
            icon: const Icon(Icons.group_outlined),
            tooltip: l10n.roomMembersTitle,
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(
                builder: (_) => RoomDetailsScreen(roomId: widget.roomId),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: RoomWallpaperBackground(
              roomId: widget.roomId,
              child: _messages.isEmpty && !_isLoading
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          error ?? l10n.noMessagesYetMessage,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  // One `SelectionArea` over the whole list rather than one
                  // `SelectableText` per bubble: it's what gives "tap another
                  // bubble, or empty space between them, and the previous
                  // selection clears" for free — a lone `SelectableText` has
                  // no idea a tap ever happened outside its own render box, so
                  // a selection made in it would otherwise outlive the tap
                  // that was supposed to end it. It also leaves ordinary taps
                  // on descendants (a bubble's own `GestureDetector`, below)
                  // alone — `SelectionArea` only steps in for long-press/drag
                  // text selection, never for a plain tap a widget under it
                  // already claims.
                  : SelectionArea(
                      contextMenuBuilder: _chatSelectionToolbarBuilder,
                      child: _buildHistory((context, index) {
                        if (index >= chatItems.length) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final item = chatItems[index];
                        if (item.day case final day?) {
                          // "Today"/a date, not a message — nothing here
                          // belongs in a copied selection. `disabled` alone
                          // stops it from being selected, but the list's
                          // `SelectionArea` still owns long presses across
                          // its whole area regardless of what ends up
                          // selectable under the finger, so a long press
                          // here started a (fruitless) selection attempt —
                          // no menu, but still the haptic buzz that opening
                          // one gives. A no-op `onLongPress`, being the
                          // deeper recognizer, wins that gesture first and
                          // leaves `SelectionArea` nothing to attempt.
                          return GestureDetector(
                            onLongPress: () {},
                            child: SelectionContainer.disabled(
                              child: _DateSeparator(day: day),
                            ),
                          );
                        }
                        final message = item.message!;
                        return _MessageBubble(
                          key: _messageKeys.putIfAbsent(
                            message.id,
                            GlobalKey.new,
                          ),
                          message: message,
                          isMine: message.authorId == viewerId,
                          authorName:
                              room?.memberById(message.authorId)?.name ??
                              message.authorName ??
                              l10n.formerMemberLabel,
                          onOpenAuthor: switch (room?.memberById(
                            message.authorId,
                          )) {
                            final member? when member.userId != viewerId =>
                              () => _openMemberProfile(member),
                            _ => null,
                          },
                          room: room,
                          receipts: _receipts,
                          voicePlayer: switch (message.voice) {
                            final voice? => VoiceMessagePlayer(
                              messageId: message.id,
                              voice: voice,
                              owner: this,
                              playback: _roomVoicePlayback,
                              onToggle: () => _playVoice(message),
                              onSeek: (position) =>
                                  _playVoice(message, position: position),
                            ),
                            _ => null,
                          },
                          replyPreview: _resolveReplyPreview(message, room),
                          isHighlighted: message.id == _highlightedMessageId,
                          onDelete:
                              message.authorId == viewerId && !message.isDeleted
                              ? () => _delete(message)
                              : null,
                          // Offered while the window is open; the server
                          // checks it again and has the last word.
                          onEdit:
                              !_isSending &&
                                  !_isPicking &&
                                  !_voiceBusy &&
                                  _voiceDraft == null &&
                                  _recordingClock == null &&
                                  message.canBeEditedBy(
                                    viewerId,
                                    DateTime.now(),
                                  )
                              ? () => _startEdit(message)
                              : null,
                          // Not while editing: the reply would belong to the
                          // draft set aside for the edit, not to the edit.
                          onReply:
                              message.isDeleted ||
                                  _editTarget != null ||
                                  _isSending ||
                                  _isPicking
                              ? null
                              : () => _startReply(message),
                          onTapReply: message.replyToId == null
                              ? null
                              : () => _scrollToMessage(message.replyToId!),
                        );
                      }),
                    ),
            ),
          ),
          if (error != null && _messages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_attachments.isNotEmpty || _editKept.isNotEmpty)
            _AttachmentStrip(
              kept: _editKept,
              attachments: _attachments,
              onRemoveKept: _isSending
                  ? null
                  : (item) => setState(() => _editKept.remove(item)),
              onRemove: _isSending
                  ? null
                  : (item) => setState(() {
                      _attachments.remove(item);
                      _pendingSendToken = null;
                    }),
            ),
          if (_editTarget case final target?)
            _ComposerBanner(
              title: l10n.editingMessageLabel,
              snippet: _replyPreviewSnippet(
                l10n,
                isDeleted: false,
                text: target.text,
                hasMedia: target.media.isNotEmpty,
                hasVoice: target.voice != null,
              ),
              cancelTooltip: l10n.cancelEditTooltip,
              onCancel: _isSending ? null : _endEdit,
            ),
          if (_replyTarget != null)
            _ComposerBanner(
              title: l10n.replyingToLabel(
                room?.memberById(_replyTarget!.authorId)?.name ??
                    _replyTarget!.authorName ??
                    l10n.formerMemberLabel,
              ),
              cancelTooltip: l10n.cancelReplyTooltip,
              snippet: _replyPreviewSnippet(
                l10n,
                isDeleted: _replyTarget!.isDeleted,
                text: _replyTarget!.text,
                hasMedia: _replyTarget!.media.isNotEmpty,
                hasVoice: _replyTarget!.voice != null,
              ),
              onCancel: _isSending ? null : _cancelReply,
            )
          else if (_voiceDraft?.replyToId != null)
            _ComposerBanner(
              title: l10n.voiceReplyDraft,
              cancelTooltip: l10n.cancelReplyTooltip,
              snippet: '',
              onCancel: _isSending ? null : _cancelReply,
            ),
          SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_recordingClock != null)
                    Row(
                      children: [
                        IconButton(
                          tooltip: l10n.voiceCancelRecording,
                          onPressed: _voiceBusy
                              ? null
                              : () => _finishVoiceCapture(discard: true),
                          icon: const Icon(Icons.delete_outline),
                        ),
                        Icon(
                          Icons.fiber_manual_record,
                          size: 12,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ValueListenableBuilder(
                            valueListenable: _voiceElapsed,
                            builder: (context, elapsed, _) => Text(
                              '${voiceTime(elapsed)} / ${voiceTime(maxVoiceDuration)}',
                            ),
                          ),
                        ),
                        IconButton.filled(
                          tooltip: l10n.voiceFinishRecording,
                          onPressed: _voiceBusy ? null : _finishVoiceCapture,
                          icon: const Icon(Icons.stop_rounded),
                        ),
                      ],
                    ),
                  if (_voiceDraft case final draft?)
                    VoiceDraftPanel(
                      draft: draft,
                      player:
                          _voicePreviewSelection ==
                              (draft.source.path, draft.start, draft.end)
                          ? _voicePreview
                          : null,
                      onPlay: _toggleVoicePreview,
                      onRemove: _discardVoiceDraft,
                      onTrim: _trimVoice,
                      onTrimEnd: _saveVoiceEdits,
                      busy: _voiceBusy || _isSending,
                    ),
                  if (_recordingClock == null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (_voiceDraft == null && _editTarget?.voice == null)
                          IconButton(
                            icon: const Icon(Icons.attach_file),
                            tooltip: l10n.attachMediaTooltip,
                            onPressed: _isPicking || _isSending || _voiceBusy
                                ? null
                                : _pickAttachments,
                          ),
                        Expanded(
                          child: TextField(
                            controller: _textController,
                            onChanged: _onDraftChanged,
                            readOnly: _voiceBusy,
                            inputFormatters: _isSending
                                ? [
                                    TextInputFormatter.withFunction(
                                      (old, _) => old,
                                    ),
                                  ]
                                : null,
                            maxLines: 5,
                            minLines: 1,
                            maxLength: 5000,
                            textInputAction: TextInputAction.newline,
                            decoration: InputDecoration(
                              hintText:
                                  _voiceDraft != null ||
                                      _editTarget?.voice != null
                                  ? l10n.voiceCaptionHint
                                  : l10n.messageHint,
                              fillColor: Theme.of(
                                context,
                              ).colorScheme.surfaceContainerLow,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                              // The counter only matters as one approaches the
                              // limit, and a chat field with a permanent "0/5000"
                              // under it looks like a form.
                              counterText: '',
                            ),
                          ),
                        ),
                        if (room?.isDirect == true &&
                            room?.supportsVoiceMessages == true &&
                            _voiceDraft == null &&
                            _attachments.isEmpty &&
                            _editTarget == null)
                          IconButton(
                            tooltip: l10n.voiceRecord,
                            onPressed:
                                _voiceBusy ||
                                    _voiceRestoring ||
                                    _isSending ||
                                    _isPicking
                                ? null
                                : _startVoiceCapture,
                            icon: const Icon(Icons.mic_none_rounded),
                          ),
                        IconButton.filled(
                          icon: _isSending
                              ? const SizedBox(
                                  height: 24,
                                  width: 24,
                                  child: Center(
                                    child: SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                                )
                              : Icon(
                                  _editTarget == null
                                      ? Icons.send
                                      : Icons.check,
                                ),
                          tooltip: _editTarget == null
                              ? l10n.sendMessageTooltip
                              : l10n.saveEditTooltip,
                          onPressed: _isSending || _isPicking || _voiceBusy
                              ? null
                              : (_editTarget == null ? _send : _saveEdit),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of [RoomChatScreen]'s list: a message or, exclusively, the day
/// label above the block it heads. See [_RoomChatScreenState._buildChatItems].
class _ChatListItem {
  const _ChatListItem.message(this.message) : day = null;
  const _ChatListItem.daySeparator(this.day) : message = null;

  final RoomMessage? message;
  final DateTime? day;

  Key get key {
    if (message case final row?) return ValueKey(row.id);
    final date = day!;
    return ValueKey(DateTime(date.year, date.month, date.day));
  }
}

class _ChatScrollPhysics extends ScrollPhysics {
  const _ChatScrollPhysics({super.parent});

  @override
  _ChatScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _ChatScrollPhysics(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    // Follow incoming messages only when already resting at the newest edge.
    // Correct during layout so the active gesture never needs a jumpTo.
    final oldEdge = oldPosition.minScrollExtent;
    if (!isScrolling &&
        (oldPosition.pixels - oldEdge).abs() < 0.5 &&
        newPosition.pixels <= oldEdge + 0.5 &&
        newPosition.minScrollExtent < oldEdge) {
      return newPosition.minScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

/// The day label between two calendar days' worth of messages — "Today",
/// "Yesterday", or a full date further back.
class _DateSeparator extends StatelessWidget {
  const _DateSeparator({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final now = DateTime.now();
    final label = _isSameLocalDay(day, now)
        ? l10n.chatDateSeparatorToday
        : _isSameLocalDay(day, now.subtract(const Duration(days: 1)))
        ? l10n.chatDateSeparatorYesterday
        : DateFormat('d MMM y', l10n.localeName).format(day);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// What was in the composer when an edit began — see
/// [_RoomChatScreenState._stashedDraft].
class _ComposerDraft {
  const _ComposerDraft({
    required this.text,
    required this.attachments,
    required this.replyTarget,
    required this.sendToken,
  });

  final String text;
  final List<PickedMedia> attachments;
  final RoomMessage? replyTarget;
  final String? sendToken;
}

/// The banner above the composer that says what the draft is besides its
/// text: a reply ("Replying to: …" and a quote of the original) or an edit
/// ("Editing message" and the text being reworded), with a way out of that
/// mode. Same slot and same shape as [_AttachmentStrip], shown above the
/// input row only while there is one.
class _ComposerBanner extends StatelessWidget {
  const _ComposerBanner({
    required this.title,
    required this.snippet,
    required this.cancelTooltip,
    required this.onCancel,
  });

  final String title;
  final String snippet;
  final String cancelTooltip;

  /// Null while a send is in flight — same reasoning as
  /// [_AttachmentStrip.onRemove]: the reply or edit is already part of the
  /// request that's going out.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(color: theme.colorScheme.primary, width: 3),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                Text(
                  snippet,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            iconSize: 18,
            tooltip: cancelTooltip,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

/// The quote inside a sent reply: who it answers and a snippet of what they
/// said, or "unavailable" when [preview] couldn't be resolved (see
/// [_RoomChatScreenState._resolveReplyPreview]). Tapping it hands off to
/// [onTap] — [_RoomChatScreenState._scrollToMessage] — regardless of whether
/// [preview] is null, since a miss here only means the original hasn't been
/// paged in yet, not that it doesn't exist.
class _ReplyQuote extends StatelessWidget {
  const _ReplyQuote({required this.preview, this.onTap});

  final RoomMessageReplyPreview? preview;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final current = preview;
    // Null means "not a person we know" only in the sense that nothing is
    // known yet — showing nothing here beats guessing a name.
    final authorLabel = current == null
        ? null
        : (current.authorName ?? l10n.formerMemberLabel);
    final snippet = current == null
        ? l10n.chatOriginalMessageUnavailableLabel
        : _replyPreviewSnippet(
            l10n,
            isDeleted: current.isDeleted,
            text: current.text,
            hasMedia: current.hasMedia,
            hasVoice: current.hasVoice,
          );

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(6),
          border: Border(
            left: BorderSide(color: theme.colorScheme.primary, width: 3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (authorLabel != null)
              Text(
                authorLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            Text(
              snippet,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontStyle: current == null || current.isDeleted
                    ? FontStyle.italic
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// URLs recognized inside message text: an explicit `http://`/`https://`, or
/// a bare `www.` — the same prefixes a phone keyboard's own autolinking
/// already knows, so a pasted address reads as a link exactly where the
/// sender expects it to.
final RegExp _messageUrlPattern = RegExp(
  r'(?:https?://|www\.)\S+',
  caseSensitive: false,
);

/// Trailing characters trimmed off a matched URL. `\S+` is deliberately
/// greedy — an address can legitimately end mid-path with no trailing slash
/// — so it has no way to tell sentence punctuation from the address itself:
/// the period closing the sentence, the comma before "и", the bracket around
/// "(see example.com)".
const Set<String> _messageUrlTrailingPunctuation = {
  '.',
  ',',
  '!',
  '?',
  ':',
  ';',
  ')',
  ']',
  '}',
  '"',
  "'",
};

/// [text] split into alternating plain and link runs, in order — the shape
/// [_LinkifiedMessageText] renders as spans. A message with no URL comes back
/// as its own single, non-link run.
List<(String, bool)> _linkifyMessageText(String text) {
  final matches = _messageUrlPattern.allMatches(text);
  if (matches.isEmpty) return [(text, false)];

  final segments = <(String, bool)>[];
  var cursor = 0;
  for (final match in matches) {
    var end = match.end;
    while (end > match.start &&
        _messageUrlTrailingPunctuation.contains(text[end - 1])) {
      end--;
    }
    if (match.start > cursor) {
      segments.add((text.substring(cursor, match.start), false));
    }
    segments.add((text.substring(match.start, end), true));
    cursor = end;
  }
  if (cursor < text.length) {
    segments.add((text.substring(cursor), false));
  }
  return segments;
}

/// Marks the end of one message's text within the selectable list, invisible
/// on screen (a zero-width character, and not a line break — see
/// [_LinkifiedMessageText] on why not) but present in copied text. A real
/// `\n` there instead would be the honest way to write this, but this
/// Flutter build does two things that rule it out: a hard line break costs a
/// full extra line of height regardless of that run's own font size (an
/// empty line still renders at the paragraph's normal line height, not
/// whatever tiny size its own style asks for), and a `\n` sitting at the
/// very end of a selectable's text is silently trimmed from what actually
/// gets copied, so it would not even have shown up in the pasted result.
/// [_chatSelectionToolbarBuilder] turns this marker into the real `\n` the
/// clipboard should have carried all along, once the text has already left
/// the paragraph that couldn't afford it.
const String _messageSeparator = '​';

/// Rewrites [_messageSeparator] markers already on the clipboard into real
/// line breaks. Called right after the selection toolbar's own "Copy" —
/// see [_chatSelectionToolbarBuilder] — has written the selected text (each
/// message's markers included, since they're ordinary, if invisible,
/// characters) verbatim.
///
/// Reads back what was just written rather than composing the text itself:
/// nothing public exposes the selected content directly (`SelectableRegion`
/// keeps `getSelectedContent()` to itself), and the default "Copy" already
/// computed it correctly — including matching the exact substring the user
/// dragged over. Safe to call unconditionally after any copy, message
/// selections included, since it is a no-op without a marker to replace.
Future<void> _rewriteClipboardMessageSeparators() async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  final text = data?.text;
  if (text == null || !text.contains(_messageSeparator)) return;
  await Clipboard.setData(
    ClipboardData(text: text.replaceAll(_messageSeparator, '\n')),
  );
}

/// The message list's selection toolbar — the platform default (`Copy`,
/// `Select all`, ...), except "Copy" also runs
/// [_rewriteClipboardMessageSeparators] afterward.
Widget _chatSelectionToolbarBuilder(
  BuildContext context,
  SelectableRegionState state,
) {
  final items = [
    for (final item in state.contextMenuButtonItems)
      if (item.type == ContextMenuButtonType.copy && item.onPressed != null)
        item.copyWith(
          onPressed: () {
            item.onPressed!();
            unawaited(_rewriteClipboardMessageSeparators());
          },
        )
      else
        item,
  ];
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: state.contextMenuAnchors,
    buttonItems: items,
  );
}

/// A message's text, with any URL inside it underlined and tappable.
///
/// Deliberately a plain `Text.rich`, not a `SelectableText`: selection comes
/// from the `SelectionArea` the message list is wrapped in (see there), one
/// shared selection instead of one per bubble — a `SelectableText` has no
/// way to know a tap ever landed outside its own render box, so a selection
/// started in one bubble would never clear just because the next tap was on
/// a different bubble, or on nothing at all.
///
/// A [TapGestureRecognizer] per link is the only way [TextSpan] exposes a tap
/// target, and [TextSpan]'s own docs say whoever creates one must dispose it
/// — the reason this is a [StatefulWidget] rather than the plain function the
/// rest of this file would otherwise use for something this small.
class _LinkifiedMessageText extends StatefulWidget {
  const _LinkifiedMessageText({
    required this.text,
    required this.style,
    required this.linkColor,
  });

  final String text;
  final TextStyle? style;
  final Color linkColor;

  @override
  State<_LinkifiedMessageText> createState() => _LinkifiedMessageTextState();
}

class _LinkifiedMessageTextState extends State<_LinkifiedMessageText> {
  /// Rebuilt fresh in every [build] — see there — and disposed on the way
  /// out, whichever of the two ends this `State`'s life: a text change, or
  /// this widget leaving the tree.
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  /// A bare `www.` link has no scheme of its own — `Uri` needs one to treat
  /// it as absolute rather than a relative path, and `url_launcher` needs an
  /// absolute one to have anywhere to send it.
  Future<void> _openLink(String url) async {
    final normalized = url.startsWith(RegExp('https?://', caseSensitive: false))
        ? url
        : 'https://$url';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Nothing on the device can open it, or the platform call itself
      // failed. There's no in-app fallback for "no browser" — the tap
      // already told the user this was meant to be a link, and failing
      // silently beats crashing a chat bubble over it.
    }
  }

  /// Old recognizers are disposed and new ones built on every call, rather
  /// than only when [didUpdateWidget] sees [text] change — simpler, and safe
  /// regardless of whether this `State` outlives the message it belongs to
  /// (see the list's own note on that, at [_MessageMedia]).
  List<InlineSpan> _buildSpans() {
    _disposeRecognizers();
    final spans = <InlineSpan>[];
    for (final (segment, isLink) in _linkifyMessageText(widget.text)) {
      if (!isLink) {
        spans.add(TextSpan(text: segment, style: widget.style));
        continue;
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => _openLink(segment);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: segment,
          style: widget.style?.copyWith(
            color: widget.linkColor,
            decoration: TextDecoration.underline,
          ),
          recognizer: recognizer,
        ),
      );
    }
    // Selecting across bubbles concatenates each one's plain text with
    // nothing of its own in between — a margin or a bubble's rounded corners
    // aren't characters a copy can carry, so without this a multi-message
    // selection pastes as one unbroken run of text. See
    // [_messageSeparator] for why this is a marker turned into a real line
    // break after copying, rather than a `\n` here directly.
    spans.add(const TextSpan(text: _messageSeparator));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(TextSpan(children: _buildSpans()));
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.authorName,
    required this.room,
    required this.receipts,
    required this.replyPreview,
    this.voicePlayer,
    this.isHighlighted = false,
    this.onDelete,
    this.onEdit,
    this.onReply,
    this.onTapReply,
    this.onOpenAuthor,
  });

  final RoomMessage message;
  final bool isMine;
  final String authorName;

  /// Null while the room list hasn't loaded this room yet — the status row
  /// just doesn't render, same as everywhere else this screen reads [room].
  final Room? room;

  /// Every member's read/delivered marks, keyed by user id. Only read when
  /// [isMine], since ticks are drawn on one's own sent messages, never on a
  /// message received from someone else.
  final Map<String, RoomMemberReceipt> receipts;

  /// The quote [message] carries when it's a reply, resolved by the screen —
  /// see [_RoomChatScreenState._resolveReplyPreview]. Rendered only when
  /// [RoomMessage.replyToId] is set; null here then means "unavailable", not
  /// "not a reply".
  final RoomMessageReplyPreview? replyPreview;
  final Widget? voicePlayer;

  /// Briefly true right after [onTapReply] on some other bubble scrolls the
  /// list back to this one — see [_RoomChatScreenState._scrollToMessage].
  final bool isHighlighted;

  final VoidCallback? onDelete;

  /// Puts this message into the composer for editing. Null unless it is the
  /// viewer's own, live, and still inside [messageEditWindow].
  final VoidCallback? onEdit;

  /// Starts a reply addressed to this message. Null on a tombstone — see
  /// [_RoomChatScreenState._startReply].
  final VoidCallback? onReply;

  /// Scrolls to and highlights the message this one quotes. Null when
  /// [message] isn't a reply.
  final VoidCallback? onTapReply;
  final VoidCallback? onOpenAuthor;

  /// Ticks for [message], drawn only on the viewer's own, non-tombstoned
  /// messages — a direct room gets an icon (sent/delivered/read, the
  /// WhatsApp shape), a group room gets a "read N/total" count instead: a
  /// single icon cannot say "3 of 5 people have seen this", and the members
  /// screen already shows who these people are.
  Widget? _buildStatus(BuildContext context) {
    final currentRoom = room;
    if (!isMine || message.isDeleted || currentRoom == null) return null;

    final others = currentRoom.othersThan(message.authorId);
    final total = others.length;
    if (total == 0) return null;

    var read = 0;
    var delivered = 0;
    for (final other in others) {
      final receipt = receipts[other.userId];
      if (receipt == null) continue;
      if (!receipt.lastReadAt.isBefore(message.createdAt)) read++;
      if (!receipt.lastDeliveredAt.isBefore(message.createdAt)) delivered++;
    }

    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);

    if (currentRoom.isDirect) {
      if (read >= total) {
        return Semantics(
          label: l10n.roomMessageStatusReadLabel,
          child: Icon(Icons.done_all, size: 16, color: scheme.primary),
        );
      }
      if (delivered >= total) {
        return Semantics(
          label: l10n.roomMessageStatusDeliveredLabel,
          child: Icon(Icons.done_all, size: 16, color: scheme.onSurfaceVariant),
        );
      }
      return Semantics(
        label: l10n.roomMessageStatusSentLabel,
        child: Icon(Icons.check, size: 16, color: scheme.onSurfaceVariant),
      );
    }

    if (read > 0) {
      return Text(l10n.roomMessageReadCount(read, total), style: style);
    }
    if (delivered > 0) {
      return Text(
        l10n.roomMessageDeliveredCount(delivered, total),
        style: style,
      );
    }
    return null;
  }

  /// Actions sheet: reply (any live message), edit (own, live, within 48
  /// hours), delete (own, live) and report (someone else's live message).
  void _showActions(BuildContext context, AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onReply != null)
              ListTile(
                leading: const Icon(Icons.reply),
                title: Text(l10n.replyButton),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onReply!();
                },
              ),
            if (onEdit != null)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(l10n.editButton),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onEdit!();
                },
              ),
            if (onDelete != null)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(l10n.deleteButton),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onDelete!();
                },
              ),
            // Someone else's live message. There is nothing to report on the
            // placeholder of a deleted one, and nobody to report on your own: the
            // server rejects a report against yourself (AMR02).
            if (!isMine && !message.isDeleted)
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: Text(l10n.reportButton),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showReportSheet(
                    context,
                    kind: ReportTargetKind.roomMessage,
                    targetId: message.id,
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasActions = onReply != null || onEdit != null || onDelete != null;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      // A tap opens the actions sheet — not a long press, which the
      // `SelectionArea` the message list is wrapped in (see there) already
      // owns for word selection. The two don't compete: one is a quick
      // pointer-up, the other only wins after it's been held past the
      // long-press deadline, so a single gesture unambiguously resolves to
      // one or the other, on live message text included.
      child: GestureDetector(
        onTap: hasActions ? () => _showActions(context, l10n) : null,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: voicePlayer == null
              ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
              : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          constraints: BoxConstraints(
            // `sizeOf`, not `of`: the latter is a dependency on the whole
            // `MediaQueryData`, so opening the keyboard — which only moves
            // `viewInsets` — rebuilt every bubble on screen.
            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
          ),
          decoration: BoxDecoration(
            color: isHighlighted
                ? scheme.primary.withValues(alpha: 0.25)
                : (isMine
                      ? scheme.surfaceContainerHighest
                      : scheme.surfaceContainerLowest),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(isMine ? 20 : 6),
              bottomRight: Radius.circular(isMine ? 6 : 20),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Everything here but the message body itself opts out of the
              // list's `SelectionArea` — a name, a timestamp, or a
              // tombstone's placeholder isn't the message, and selecting the
              // whole bubble's worth of text on a drag that only meant to
              // grab a couple of words would be its own kind of bug.
              // Alignment identifies the sender in a direct chat. Group
              // messages from other members need the author's name.
              if (!isMine && room?.isDirect == false)
                SelectionContainer.disabled(
                  child: InkWell(
                    key: ValueKey('message-author-${message.authorId}'),
                    onTap: onOpenAuthor,
                    borderRadius: BorderRadius.circular(8),
                    child: Text(
                      authorName,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
              if (message.replyToId != null)
                SelectionContainer.disabled(
                  child: _ReplyQuote(preview: replyPreview, onTap: onTapReply),
                ),
              if (message.media.isNotEmpty)
                _MessageMedia(
                  // Per message, so a test can point at one bubble's
                  // attachments and two bubbles never share a key.
                  key: ValueKey('message-media-${message.id}'),
                  media: message.media,
                ),
              if (voicePlayer case final player?)
                SelectionContainer.disabled(child: player),
              // A message can be attachments alone — an empty line under them
              // would only add height. A tombstone has nothing worth
              // selecting or linking, so it stays a plain, non-selectable
              // `Text` — same as before, and the reason the sheet still opens
              // straight off a deleted message.
              if (message.isDeleted)
                SelectionContainer.disabled(
                  child: Text(
                    l10n.deletedMessageLabel,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else if (message.text.isNotEmpty)
                _LinkifiedMessageText(
                  text: message.text,
                  style: theme.textTheme.bodyMedium,
                  linkColor: scheme.primary,
                ),
              SelectionContainer.disabled(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Before the time, the way messengers put it: the time
                    // stays the sending time, the mark says the words since
                    // changed.
                    if (message.isEdited) ...[
                      Text(
                        l10n.editedMessageLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      DateFormat.Hm().format(message.createdAt),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (_buildStatus(context) case final status?) ...[
                      const SizedBox(width: 4),
                      status,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The draft's attachments, above the input: while editing, first the ones
/// the message already has ([kept]), then the ones picked now
/// ([attachments]).
///
/// Picked files are shown from the bytes already in hand (a video from its
/// poster frame), so nothing here waits on the network: the upload happens
/// on send. Kept ones are already in the bucket and show whatever signature
/// this session holds for them — the bubble being edited just drew them, so
/// that is the ordinary case.
class _AttachmentStrip extends StatelessWidget {
  const _AttachmentStrip({
    required this.attachments,
    this.kept = const [],
    this.onRemove,
    this.onRemoveKept,
  });

  final List<RoomMessageMedia> kept;
  final List<PickedMedia> attachments;

  /// Null while a send is in flight — those files are already going up, and
  /// removing one then would leave the message and the bucket disagreeing.
  final void Function(PickedMedia item)? onRemove;

  /// Same rule as [onRemove], for an attachment the edited message already
  /// has.
  final void Function(RoomMessageMedia item)? onRemoveKept;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    Widget removable({
      required Widget thumbnail,
      required bool isVideo,
      required VoidCallback? onRemove,
    }) => Stack(
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(8), child: thumbnail),
        if (isVideo)
          const Positioned.fill(
            child: Center(
              child: Icon(
                Icons.play_circle_fill,
                color: Colors.white,
                size: 28,
              ),
            ),
          ),
        if (onRemove != null)
          Positioned(
            top: -8,
            right: -8,
            child: IconButton(
              icon: const Icon(Icons.cancel),
              iconSize: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              tooltip: l10n.removeAttachmentTooltip,
              onPressed: onRemove,
            ),
          ),
      ],
    );

    return SizedBox(
      height: 88,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: kept.length + attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index < kept.length) {
            final item = kept[index];
            return removable(
              thumbnail: _KeptAttachmentThumbnail(item: item),
              isVideo: item.isVideo,
              onRemove: onRemoveKept == null ? null : () => onRemoveKept!(item),
            );
          }
          final item = attachments[index - kept.length];
          return removable(
            thumbnail: Image(
              image: sizedMemoryImage(
                context,
                item.previewBytes,
                logicalWidth: 80,
              ),
              width: 80,
              height: 80,
              fit: BoxFit.cover,
            ),
            isVideo: item.isVideo,
            onRemove: onRemove == null ? null : () => onRemove!(item),
          );
        },
      ),
    );
  }
}

/// An attachment the message being edited already has, as an 80×80
/// thumbnail in [_AttachmentStrip]. Reads the signature from the session's
/// cache only: the bubble this edit started from has just signed it, and a
/// miss just means a grey square for a file that is still there.
class _KeptAttachmentThumbnail extends ConsumerWidget {
  const _KeptAttachmentThumbnail({required this.item});

  final RoomMessageMedia item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = item.isVideo
        ? (item.posterPath ?? item.storagePath)
        : item.storagePath;
    final url = ref.read(roomsRepositoryProvider).cachedMediaUrls([path])[path];
    if (url == null) {
      return const SizedBox(
        width: 80,
        height: 80,
        child: ColoredBox(color: Colors.black12),
      );
    }
    return CachedMediaImage(
      imageUrl: url,
      // Keyed on the path, as in the bubble: the signature's query string
      // changes on every signing.
      cacheKey: path,
      width: 80,
      height: 80,
      fit: BoxFit.cover,
    );
  }
}

/// A message's attachments inside its bubble: thumbnails, and a tap opens the
/// same fullscreen viewer the feed uses.
///
/// Always a thumbnail, never an inline player — a chat bubble is too small a
/// frame to play a clip in, and "tap opens it properly" is one rule for
/// photos and videos alike.
class _MessageMedia extends ConsumerStatefulWidget {
  const _MessageMedia({super.key, required this.media});

  final List<RoomMessageMedia> media;

  @override
  ConsumerState<_MessageMedia> createState() => _MessageMediaState();
}

class _MessageMediaState extends ConsumerState<_MessageMedia> {
  late List<RoomMessageMedia> _items;

  /// Bumped whenever [_items] is replaced by a different message's
  /// attachments, so a signing round trip started against the previous list
  /// is dropped rather than writing indices that no longer mean the same
  /// slides. Same guard, for the same reason, as the feed carousel's.
  int _generation = 0;

  /// The [_generation] whose signing round trip is in flight, or null when
  /// none is.
  ///
  /// Deliberately not a bare `bool`, and that is the whole point of it.
  /// [didUpdateWidget] replaces [_items] while a request for the *previous*
  /// message can still be out, and a flag that only says "busy" then refuses
  /// the new list's own request at the guard in [_resolve] — so the old
  /// answer was thrown away by the generation check and the new one was never
  /// asked for at all. Nothing re-triggers a resolve on a surviving `State`,
  /// so that bubble's photographs sat on a spinner for good. Keyed by
  /// generation, "busy" means busy *with this list*, and a new one is always
  /// allowed through. The feed carousel says the same thing by clearing its
  /// `_resolving` set on the generation bump (`post_list_view.dart`).
  int? _resolvingGeneration;

  @override
  void initState() {
    super.initState();
    _items = _withCachedUrls(widget.media);
    _resolve();
  }

  /// The widget can be rebuilt with different media after a message edit,
  /// while a previously visited row can reuse its URLs from [SignedUrlCache].
  @override
  void didUpdateWidget(_MessageMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sameMedia(oldWidget.media, widget.media)) return;
    _generation++;
    _items = _withCachedUrls(widget.media);
    _resolve();
  }

  /// Whether two attachment lists describe the same objects. By storage path,
  /// which is the object's identity for its whole life. A difference means
  /// either a different message landed in this slot or this one was edited
  /// (IMM-208) — either way the list has to be signed again.
  static bool _sameMedia(List<RoomMessageMedia> a, List<RoomMessageMedia> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].storagePath != b[i].storagePath) return false;
    }
    return true;
  }

  /// [media] with every signature this session already holds filled in,
  /// **synchronously**, before the first frame.
  ///
  /// That timing is the whole point. Resolving from scratch means painting a
  /// spinner and replacing it a round trip later, and since this `State` is
  /// thrown away and rebuilt on every message that arrives, a photo already
  /// on screen would blink each time. See [SignedUrlCache].
  List<RoomMessageMedia> _withCachedUrls(List<RoomMessageMedia> media) {
    final indices = [for (var i = 0; i < media.length; i++) i];
    final cached = ref
        .read(roomsRepositoryProvider)
        .cachedMediaUrls(pathsToSign(media, indices));
    if (cached.isEmpty) return media;
    return applySignedUrls(media, indices, cached);
  }

  /// Signs whatever [_withCachedUrls] could not answer, in one round trip:
  /// ten is the most a message can carry, and a bubble shows them all at
  /// once anyway — the feed's window-of-one prefetch has nothing to save
  /// here. Returns without a request at all when the cache covered
  /// everything, which is the ordinary case after the first view.
  Future<void> _resolve() async {
    final generation = _generation;
    if (_resolvingGeneration == generation) return;
    final indices = [for (var i = 0; i < _items.length; i++) i];
    final paths = pathsToSign(_items, indices);
    if (paths.isEmpty) return;
    _resolvingGeneration = generation;
    try {
      final signed = await ref
          .read(roomsRepositoryProvider)
          .resolveMediaUrls(paths);
      if (!mounted || generation != _generation) return;
      setState(() => _items = applySignedUrls(_items, indices, signed));
    } catch (_) {
      // Offline, or the request timed out. The thumbnails stay on their
      // spinner; reopening the chat asks again, and there is nothing to say
      // here that the missing photo doesn't already say.
    } finally {
      // Only if this generation is still the one holding the slot: a newer
      // [_resolve] may already have claimed it while this request was out,
      // and clearing it then would let a third call issue a duplicate.
      if (_resolvingGeneration == generation) _resolvingGeneration = null;
    }
  }

  void _openFullscreen(int index) {
    Navigator.of(context, rootNavigator: true).push(
      photoViewerRoute(
        (_) => FullscreenMediaViewer(
          media: _items,
          initialIndex: index,
          resolve: ref.read(roomsRepositoryProvider).resolveMediaUrls,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // One attachment gets the room to be looked at; several become a grid of
    // squares, the way every chat shows an album.
    final side = _items.length == 1 ? 220.0 : 96.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (var index = 0; index < _items.length; index++)
            GestureDetector(
              onTap: () => _openFullscreen(index),
              child: _Thumbnail(item: _items[index], side: side),
            ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.item, required this.side});

  final RoomMessageMedia item;
  final double side;

  @override
  Widget build(BuildContext context) {
    // A video shows its poster; an image shows itself. Either way one URL,
    // which is null until the batch above comes back.
    final url = item.isVideo ? item.posterUrl : item.url;
    return SizedBox(
      width: side,
      height: side,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url == null)
              const ColoredBox(
                color: Colors.black12,
                child: Center(child: CircularProgressIndicator()),
              )
            else
              CachedMediaImage(
                imageUrl: url,
                // Keyed on the path, not the signed URL: the query string
                // changes on every signing and would cache-bust a photo that
                // has not changed at all.
                cacheKey: item.isVideo ? item.posterPath : item.storagePath,
                fit: BoxFit.cover,
              ),
            if (item.isVideo)
              const Center(
                child: Icon(
                  Icons.play_circle_fill,
                  color: Colors.white,
                  size: 40,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
