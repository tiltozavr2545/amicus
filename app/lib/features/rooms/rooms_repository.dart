import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../shared/delete_order.dart';
import '../../shared/media_bucket.dart';
import '../../shared/media_gallery.dart';
import '../../shared/media_picking.dart';
import '../../shared/network_timeout.dart';
import '../../shared/parse_timestamp.dart';
import '../../shared/signed_url_cache.dart';
import '../../shared/signed_urls.dart';
import '../../shared/tolerant_upload.dart';
import 'voice_message.dart';
import '../auth/auth_providers.dart';

/// One member of a room, as the room list and the members screen show them.
class RoomMember {
  const RoomMember({required this.userId, required this.name, this.avatarPath});

  final String userId;
  final String name;
  final String? avatarPath;

  factory RoomMember.fromJson(Map<String, dynamic> json) => RoomMember(
    userId: json['id'] as String,
    name: json['name'] as String,
    avatarPath: json['avatar_path'] as String?,
  );

  /// Value equality, so that [Room]'s can compare membership — see there for
  /// why a room needs to be comparable at all.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RoomMember &&
          other.userId == userId &&
          other.name == name &&
          other.avatarPath == avatarPath);

  @override
  int get hashCode => Object.hash(userId, name, avatarPath);
}

/// A room: a chat shared by [members].
///
/// [isDirect] is the two-person case, and it is a different thing rather than
/// a smaller one: it has no name of its own (each side sees the other's
/// name — see [roomDisplayName]), it can never take a third member, and it
/// dies when either side leaves. Both facts are enforced server-side; the
/// screens only hide the buttons.
class Room {
  const Room({
    required this.id,
    required this.isDirect,
    this.avatarPath,
    required this.ownerId,
    required this.createdAt,
    required this.members,
    this.name,
    this.lastMessageAt,
    this.lastMessageText,
    this.lastMessageAuthorId,
    this.lastMessageHasMedia = false,
    this.lastMessageHasVoice = false,
    this.supportsVoiceMessages = false,
    this.unreadCount = 0,
    this.notificationsMuted = false,
  });

  final String id;

  /// The room's own name, or null when nobody has set one — then the name is
  /// the list of the other members, assembled per viewer by [roomDisplayName]
  /// rather than stored. Storing that enumeration would have frozen it: names
  /// change and so does the membership.
  final String? name;

  /// The room's own picture, set by its owner. Only a group room can have
  /// one: a two-person room is the other person, and wears their avatar.
  final String? avatarPath;

  final bool isDirect;

  /// The member who may rename the room, add and remove people. Server-side
  /// this is not a stored column but "the member who joined first"
  /// (`room_owner_id()`), which is what makes ownership pass to the longest-
  /// standing member on its own when the creator leaves.
  final String ownerId;

  final DateTime createdAt;

  /// The room chat's last message — what the list shows instead of a member
  /// count once anybody has said anything, and what sorts the list. Null while
  /// the chat is empty, and deleted messages don't count: the preview would be
  /// a blank line.
  final DateTime? lastMessageAt;
  final String? lastMessageText;
  final String? lastMessageAuthorId;

  /// The last message carried photos or videos. One bit rather than the
  /// attachments themselves: the row only has to say "a photo" instead of
  /// leaving a blank line where a caption would be, and what to write there
  /// is a matter of the reader's own language.
  final bool lastMessageHasMedia;
  final bool lastMessageHasVoice;
  final bool supportsVoiceMessages;

  /// Messages by other people since this viewer last read the room. Own
  /// messages never count — sending one is what produced it.
  final int unreadCount;

  /// This viewer has silenced this one room's pushes. Per member, not per
  /// room: the flag lives on their own `room_members` row, so muting one room
  /// says nothing about the others.
  ///
  /// It is NOT hidden from the other members, and this comment used to claim
  /// it was. `room_members` is readable by every member of the room (the same
  /// policy that lets the room list show names and avatars) and the SELECT
  /// grant is on the whole table, so a peer who asks for the column gets it.
  /// Nothing in the app asks — `fetchMemberReceipts` selects three columns and
  /// this is not one of them — but "nobody currently looks" is not the same as
  /// "nobody can". Closing it means a per-column grant, and `room_members` is
  /// in the realtime publication that carries the delivered/read marks, so
  /// that change needs verifying against a live client first; see the header
  /// of migration 20260924100000 and "Rooms" in docs/data-model.md.
  ///
  /// Pushes only. [unreadCount] keeps counting and the badge keeps showing —
  /// silencing a room is not the same as no longer reading it.
  final bool notificationsMuted;

  /// Everyone in the room, the owner first (server-side `order by seq`).
  final List<RoomMember> members;

  factory Room.fromRow(Map<String, dynamic> row) => Room(
    id: row['id'] as String,
    name: row['name'] as String?,
    avatarPath: row['avatar_path'] as String?,
    isDirect: row['is_direct'] as bool,
    ownerId: row['owner_id'] as String,
    createdAt: parseTimestamp(row['created_at'] as String),
    lastMessageAt: row['last_message_at'] == null
        ? null
        : parseTimestamp(row['last_message_at'] as String),
    lastMessageText: row['last_message_text'] as String?,
    lastMessageAuthorId: row['last_message_author_id'] as String?,
    lastMessageHasMedia: row['last_message_has_media'] as bool? ?? false,
    lastMessageHasVoice: row['last_message_has_voice'] as bool? ?? false,
    supportsVoiceMessages: row.containsKey('last_message_has_voice'),
    unreadCount: (row['unread_count'] as num?)?.toInt() ?? 0,
    notificationsMuted: row['notifications_muted'] as bool? ?? false,
    members: [
      for (final member in (row['members'] as List<dynamic>? ?? const []))
        RoomMember.fromJson(member as Map<String, dynamic>),
    ],
  );

  /// The other people in the room — everyone but the viewer. The two-person
  /// room's single entry is what names it.
  List<RoomMember> othersThan(String? viewerId) => [
    for (final member in members)
      if (member.userId != viewerId) member,
  ];

  bool isOwnedBy(String? userId) => userId != null && ownerId == userId;

  /// The member with [userId], or null when they are no longer in the room —
  /// which is exactly what happens to the author of an old message after they
  /// leave, and why every caller has to handle the null.
  RoomMember? memberById(String? userId) {
    if (userId == null) return null;
    for (final member in members) {
      if (member.userId == userId) return member;
    }
    return null;
  }

  /// Value equality, and not for tidiness: [roomProvider] rebuilds this out
  /// of [myRoomsProvider] on every refetch, and Riverpod only notifies its
  /// watchers when the new value differs from the old one. With identity as
  /// the comparison a fresh instance always differed, so every refetch of the
  /// room list rebuilt the whole chat screen — every bubble, every status
  /// line — whether or not anything about the room had actually changed.
  ///
  /// The scalars are compared before the membership because they are where a
  /// difference almost always is: a new last message, a moved unread count.
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Room ||
        other.id != id ||
        other.name != name ||
        other.avatarPath != avatarPath ||
        other.isDirect != isDirect ||
        other.ownerId != ownerId ||
        other.createdAt != createdAt ||
        other.lastMessageAt != lastMessageAt ||
        other.lastMessageText != lastMessageText ||
        other.lastMessageAuthorId != lastMessageAuthorId ||
        other.lastMessageHasMedia != lastMessageHasMedia ||
        other.lastMessageHasVoice != lastMessageHasVoice ||
        other.supportsVoiceMessages != supportsVoiceMessages ||
        other.unreadCount != unreadCount ||
        other.notificationsMuted != notificationsMuted ||
        other.members.length != members.length) {
      return false;
    }
    for (var i = 0; i < members.length; i++) {
      if (other.members[i] != members[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    avatarPath,
    isDirect,
    ownerId,
    createdAt,
    lastMessageAt,
    lastMessageText,
    lastMessageAuthorId,
    lastMessageHasMedia,
    lastMessageHasVoice,
    supportsVoiceMessages,
    unreadCount,
    notificationsMuted,
    Object.hashAll(members),
  );
}

/// One photo or video attached to a message.
///
/// Unlike a post's media this is not a row of its own but an element of
/// `room_messages.media` (migration 20260828120000). The reason is realtime:
/// a subscriber is handed the message ROW and nothing else, so attachments
/// living in a second table would arrive — if at all — a request later, and
/// everyone else's screen would show an empty bubble until then.
class RoomMessageMedia implements GalleryMedia {
  const RoomMessageMedia({
    required this.storagePath,
    required this.isVideo,
    this.posterPath,
    this.url,
    this.posterUrl,
  });

  @override
  final String storagePath;

  @override
  final String? posterPath;

  @override
  final bool isVideo;

  @override
  final String? url;

  @override
  final String? posterUrl;

  @override
  RoomMessageMedia withUrls({String? url, String? posterUrl}) =>
      RoomMessageMedia(
        storagePath: storagePath,
        posterPath: posterPath,
        isVideo: isVideo,
        url: url ?? this.url,
        posterUrl: posterUrl ?? this.posterUrl,
      );

  factory RoomMessageMedia.fromJson(Map<String, dynamic> json) =>
      RoomMessageMedia(
        storagePath: json['storage_path'] as String,
        posterPath: json['poster_path'] as String?,
        isVideo: json['media_type'] == 'video',
      );

  /// What goes into the row. The server checks this shape itself
  /// (`room_message_media_ok()`), including that every path sits under this
  /// room's and this author's own prefix.
  Map<String, dynamic> toJson() => {
    'media_type': isVideo ? 'video' : 'image',
    'storage_path': storagePath,
    if (posterPath != null) 'poster_path': posterPath,
  };
}

/// What a reply quotes of the message it answers: just enough to show a
/// compact preview, not the whole row.
///
/// Only ever set on a message read through [RoomsRepository.fetchMessages] or
/// returned by [RoomsRepository.sendMessage], both of which embed it via the
/// `reply_to_id` foreign key. A message arriving over realtime carries the
/// raw `reply_to_id` column and no join — Postgres Changes payloads never
/// embed relations — so the screen falls back to whatever it already has
/// loaded locally for that id, the same way it resolves [RoomMessage.authorName].
class RoomMessageReplyPreview {
  const RoomMessageReplyPreview({
    required this.id,
    required this.text,
    required this.hasMedia,
    required this.authorName,
    required this.isDeleted,
    this.hasVoice = false,
  });

  final String id;
  final String text;
  final bool hasMedia;
  final bool hasVoice;
  final String? authorName;
  final bool isDeleted;

  factory RoomMessageReplyPreview.fromRow(Map<String, dynamic> row) =>
      RoomMessageReplyPreview(
        id: row['id'] as String,
        text: row['text'] as String? ?? '',
        hasMedia: (row['media'] as List<dynamic>? ?? const []).isNotEmpty,
        hasVoice: row['voice'] != null,
        authorName:
            (row['author'] as Map<String, dynamic>?)?['name'] as String?,
        isDeleted: row['deleted_at'] != null,
      );
}

/// One chat message.
///
/// A deleted message keeps its row: [deletedAt] is set and [text] is emptied
/// server-side. It stays in the list as a tombstone rather than vanishing,
/// for the same reason a deleted comment does — and because realtime hands
/// out a DELETE event without the row's contents, so a tombstone arrives as
/// an ordinary UPDATE that RLS can still filter.
class RoomMessage {
  const RoomMessage({
    required this.id,
    required this.roomId,
    required this.authorId,
    required this.text,
    required this.createdAt,
    this.media = const [],
    this.voice,
    this.authorName,
    this.deletedAt,
    this.editedAt,
    this.replyToId,
    this.replyToPreview,
    this.clientToken,
  });

  final String id;
  final String roomId;
  final String authorId;
  final String text;
  final DateTime createdAt;
  final String? clientToken;

  /// When the author last edited this message, or null if never — what the
  /// bubble's "edited" mark reads. Set only by the server
  /// (`edit_own_room_message()`, migration 20261019120000); no earlier
  /// version is kept anywhere.
  final DateTime? editedAt;

  /// Up to 10 photos/videos, in the order they were picked. Empty for a
  /// text-only message, and always empty on a tombstone — deleting a message
  /// drops its attachments in the same statement that blanks its text.
  final List<RoomMessageMedia> media;
  final VoiceMessage? voice;

  /// Only ever set on a message read through [RoomsRepository.fetchMessages],
  /// which embeds it. A message arriving over realtime carries the raw row and
  /// no join, so the screen resolves the name from the room's member list.
  final String? authorName;

  final DateTime? deletedAt;

  /// The message this one answers, or null when it isn't a reply. Always
  /// present when set — it is a plain column, unlike [replyToPreview].
  final String? replyToId;

  /// The quote of [replyToId], present only when the row came with the join
  /// (see [RoomMessageReplyPreview]). Null on a realtime insert even when
  /// [replyToId] is set.
  final RoomMessageReplyPreview? replyToPreview;

  bool get isDeleted => deletedAt != null;

  /// A tombstone has nothing left to call edited.
  bool get isEdited => editedAt != null && !isDeleted;

  /// Whether [viewerId] may still edit this message at [now]: own, live, and
  /// younger than [messageEditWindow]. Only decides whether to OFFER the
  /// action — the server checks the same rule itself and has the last word.
  bool canBeEditedBy(String? viewerId, DateTime now) =>
      viewerId != null &&
      authorId == viewerId &&
      !isDeleted &&
      now.difference(createdAt) < messageEditWindow;

  /// This row with the joins a realtime payload cannot carry filled in from
  /// [previous], the copy of the same message already on screen.
  ///
  /// Postgres Changes hands over the bare row, so an UPDATE — an edit or a
  /// tombstone — arrives without [authorName] and without [replyToPreview].
  /// Keep these joins on a bare update. When [replace] is set, fresh HTTP
  /// joins take precedence, including a null quote for a hidden original.
  RoomMessage withEmbedsFrom(RoomMessage other, {bool replace = false}) =>
      RoomMessage(
        id: id,
        roomId: roomId,
        authorId: authorId,
        text: text,
        createdAt: createdAt,
        clientToken: clientToken ?? other.clientToken,
        media: media,
        voice: voice,
        authorName: replace ? other.authorName : authorName ?? other.authorName,
        deletedAt: deletedAt,
        editedAt: editedAt,
        replyToId: replyToId,
        replyToPreview: replace
            ? other.replyToPreview
            : replyToPreview ??
                  (other.replyToId == replyToId ? other.replyToPreview : null),
      );

  factory RoomMessage.fromRow(Map<String, dynamic> row) => RoomMessage(
    id: row['id'] as String,
    roomId: row['room_id'] as String,
    authorId: row['author_id'] as String,
    text: row['text'] as String? ?? '',
    createdAt: parseTimestamp(row['created_at'] as String),
    clientToken: row['client_token'] as String?,
    media: [
      for (final item in (row['media'] as List<dynamic>? ?? const []))
        RoomMessageMedia.fromJson(item as Map<String, dynamic>),
    ],
    voice: VoiceMessage.fromJson(row['voice']),
    authorName: (row['author'] as Map<String, dynamic>?)?['name'] as String?,
    deletedAt: row['deleted_at'] == null
        ? null
        : parseTimestamp(row['deleted_at'] as String),
    editedAt: row['edited_at'] == null
        ? null
        : parseTimestamp(row['edited_at'] as String),
    replyToId: row['reply_to_id'] as String?,
    replyToPreview: _parseReplyToPreview(row['reply_to']),
  );
}

/// Reads [RoomMessage.replyToPreview] out of a fetched row's `reply_to` key.
///
/// A to-one PostgREST embed is an object, but self-referencing relationships
/// are exactly the case where "which end is `!hint` naming" can be read
/// either way (see [_replyToColumns]) — a list here would mean that reading
/// slipped again, and this falls back to its first element rather than
/// crashing the whole page over it.
RoomMessageReplyPreview? _parseReplyToPreview(dynamic value) {
  if (value == null) return null;
  if (value is List) {
    return value.isEmpty
        ? null
        : RoomMessageReplyPreview.fromRow(value.first as Map<String, dynamic>);
  }
  return RoomMessageReplyPreview.fromRow(value as Map<String, dynamic>);
}

/// What to call [room] on [viewerId]'s screen.
///
/// A named room is its name for everyone. An unnamed one is the list of its
/// other members, which is why the same room reads as "Аня" to me and as my
/// own name to Аня — the two-person case is not special-cased here, it just
/// falls out of "everyone except me".
///
/// [fallback] covers the room whose other members are all gone: a group can
/// briefly be down to one person before its last member leaves, and an empty
/// title is worse than a generic one.
String roomDisplayName(
  Room room,
  String? viewerId, {
  required String fallback,
}) {
  final name = room.name;
  if (name != null && name.isNotEmpty) return name;
  final others = room.othersThan(viewerId);
  if (others.isEmpty) return fallback;
  return others.map((member) => member.name).join(', ');
}

/// One member's read/delivered marks, as read straight off their
/// `room_members` row.
///
/// The chat screen never stores a per-message status — it compares each of
/// the viewer's own messages against these marks instead: read if the
/// mark is no older than the message, delivered the same way against
/// [lastDeliveredAt]. That is also why only a message's own author needs
/// this — nobody draws ticks on a message they received.
class RoomMemberReceipt {
  const RoomMemberReceipt({
    required this.userId,
    required this.lastReadAt,
    required this.lastDeliveredAt,
  });

  final String userId;
  final DateTime lastReadAt;
  final DateTime lastDeliveredAt;

  factory RoomMemberReceipt.fromRow(Map<String, dynamic> row) =>
      RoomMemberReceipt(
        userId: row['user_id'] as String,
        lastReadAt: parseTimestamp(row['last_read_at'] as String),
        lastDeliveredAt: parseTimestamp(row['last_delivered_at'] as String),
      );
}

/// The live half of a room's chat: what this screen is allowed to say about
/// itself while it is open, and how to stop saying it.
///
/// A pair of callbacks rather than the channel itself, for the same reason
/// [RoomsRepository.subscribeToMessages] hands back one: the screen has no
/// other reason to know that Realtime exists, and a test can hand back no-ops
/// instead of building a socket.
class RoomPresenceHandle {
  const RoomPresenceHandle({
    required this.setTyping,
    required this.setActive,
    required this.unsubscribe,
  });

  final void Function(bool typing) setTyping;

  /// Withdraws presence while the chat is hidden and restores it on return.
  final void Function(bool active) setActive;

  /// Must be called when the screen goes away, or the channel outlives it and
  /// the viewer stays "present" in a chat they have left.
  final void Function() unsubscribe;
}

/// Where a room's own picture lives: `rooms/<room_id>/<token>.<ext>`, one
/// folder per room the way `avatars/` and `posts/` use one per user. Both the
/// CHECK on `rooms.avatar_path` and the storage policies read the room id out
/// of this path, so its shape is load-bearing, not a convention.
String roomAvatarPath({
  required String roomId,
  required String token,
  required String ext,
}) => 'rooms/$roomId/$token.$ext';

/// Where one attachment of a message lives:
/// `messages/<room_id>/<author_id>/<send token>/<file token>.<ext>`.
///
/// Every segment is load-bearing, and by two independent readers: the storage
/// policies (a member of that room may read it, its author may write it) and
/// the CHECK on `room_messages.media`, which refuses a row whose paths sit
/// outside its own room and author. The send token groups one submission, the
/// file token names the item — minted once per pick, so a retry addresses the
/// same object instead of leaving a copy behind.
String roomMessageMediaPath({
  required String roomId,
  required String authorId,
  required String clientToken,
  required String mediaToken,
  required String ext,
}) => 'messages/$roomId/$authorId/$clientToken/$mediaToken.$ext';

/// How long after sending a message its author may still edit it (IMM-208).
/// The server enforces the same 48 hours in `edit_own_room_message()`,
/// counted from `created_at` rather than from the last edit — otherwise one
/// edit every two days would keep the window open forever.
const messageEditWindow = Duration(hours: 48);

/// SQLSTATE `edit_own_room_message()` answers once [messageEditWindow] has
/// passed — its own code, for the same reason a write ban has one (see
/// `shared/write_ban.dart`): "the time is up" is a different sentence from
/// "something went wrong".
const _editWindowPassedSqlState = 'AME01';

/// Whether [error] is the server refusing an edit because the window passed.
bool isEditWindowPassed(Object error) =>
    error is PostgrestException && error.code == _editWindowPassedSqlState;

/// Path of a video's poster frame — same prefix as its video, own file.
String roomMessagePosterPath({
  required String roomId,
  required String authorId,
  required String clientToken,
  required String mediaToken,
}) => 'messages/$roomId/$authorId/$clientToken/${mediaToken}_poster.jpg';

/// The embed that turns a bare `reply_to_id` into a [RoomMessageReplyPreview]:
/// PostgREST follows the FK to fetch just enough of the quoted row for a
/// preview. `media` rides along so [RoomMessageReplyPreview] can say "Photo"
/// without a second round trip, the same bit [Room] carries for a room's own
/// last-message preview.
///
/// `reply_to:reply_to_id(...)` — the FK COLUMN itself as the embed target,
/// not `room_messages!reply_to_id` or `room_messages!room_messages_reply_to_id_fkey`.
/// Both of those were tried first and broke every fetch, not just replies —
/// naming `room_messages` as its OWN embedded table apparently isn't how
/// PostgREST resolves a self-reference: the constraint-name hint came back
/// `PGRST200 "Could not find a relationship"` outright, and the column-name
/// hint resolved to something, but the wrong something — every row's
/// `reply_to` was `[]`, shaped like the REVERSE relationship (messages
/// replying to this one) rather than the one this message answers. PostgREST's
/// own docs cover self-references (e.g. an employee's manager) with exactly
/// the bare-column form used here, and it's the one that actually resolves
/// to-one.
// Wildcard selection includes optional voice metadata when the server has it.
const _replyToColumns = 'reply_to:reply_to_id(*, author:users(name))';

bool _postgresChangesReady(Object? payload) =>
    payload is Map<Object?, Object?> &&
    payload['extension'] == 'postgres_changes' &&
    payload['status'] == 'ok';

class RoomsRepository {
  RoomsRepository(this._client, this._signedUrls);

  final SupabaseClient _client;

  /// Signatures already obtained for this bucket's objects — see
  /// [SignedUrlCache], which exists for the chat list in particular.
  final SignedUrlCache _signedUrls;

  /// The whole room list in one round trip — name, membership (the list shows
  /// avatars) and last activity — instead of a query per room. See
  /// `my_rooms()`; it reads `users` from inside `security definer`, which is
  /// what lets it hand back names of room peers the viewer has no Connection
  /// with.
  Future<List<Room>> fetchRooms() async {
    final rows = await _client.rpc('my_rooms').timeout(networkTimeout);
    // Fire-and-forget: fetching the list is itself the only "delivered"
    // signal this app has (no push-delivery acks), and a failure here
    // shouldn't hold up showing the list itself.
    unawaited(markRoomsDelivered().catchError((_) {}));
    return [
      for (final row in (rows as List<dynamic>))
        Room.fromRow(row as Map<String, dynamic>),
    ];
  }

  /// Marks every room this device knows about as delivered as of now — see
  /// [RoomMemberReceipt]. Called on every [fetchRooms], since pulling the
  /// room list is the only moment this app can be sure the device is online
  /// and synced.
  Future<void> markRoomsDelivered() async {
    await _client.rpc('mark_rooms_delivered').timeout(networkTimeout);
  }

  /// Creates a room with [memberIds] (the caller is added server-side) and
  /// returns its id.
  ///
  /// With a single member this is the two-person room, and the call is
  /// idempotent: asking for a room with someone you already have one with
  /// hands back the existing room instead of a second copy of it. [name] is
  /// ignored in that case — a two-person room is named after the other person.
  Future<String> createRoom({
    required List<String> memberIds,
    String? name,
    String? clientToken,
  }) async {
    final id = await _client
        .rpc(
          clientToken == null ? 'create_room' : 'create_room_once',
          params: {
            'p_member_ids': memberIds,
            if (clientToken != null) 'p_client_token': clientToken,
            'p_name': (name != null && name.isNotEmpty) ? name : null,
          },
        )
        .timeout(networkTimeout);
    return id as String;
  }

  /// Renames the room, or clears the name back to the member enumeration when
  /// [name] is null or empty. Owner only, and never a two-person room — both
  /// are refused server-side.
  Future<void> renameRoom({required String roomId, String? name}) async {
    await _client
        .rpc(
          'rename_room',
          params: {
            'p_room_id': roomId,
            'p_name': (name != null && name.isNotEmpty) ? name : null,
          },
        )
        .timeout(networkTimeout);
  }

  Future<void> addMember({
    required String roomId,
    required String userId,
  }) async {
    await _client
        .rpc(
          'add_room_member',
          params: {'p_room_id': roomId, 'p_user_id': userId},
        )
        .timeout(networkTimeout);
  }

  Future<void> removeMember({
    required String roomId,
    required String userId,
  }) async {
    await _client
        .rpc(
          'remove_room_member',
          params: {'p_room_id': roomId, 'p_user_id': userId},
        )
        .timeout(networkTimeout);
  }

  /// Uploads [file] as the room's picture and points the room at it.
  ///
  /// [token] is minted once per pick, not per attempt, so a retry addresses
  /// the same object instead of leaving a copy behind — same reasoning as
  /// `postMediaPath` and `profilePhotoPath`. The row is written first and the
  /// replaced object deleted after, because a room pointing at bytes that are
  /// gone is a hole every member sees, while bytes nothing points at are just
  /// bytes (see [deleteRowsThenObjects]).
  Future<void> setRoomAvatar({
    required String roomId,
    required File file,
    required String token,
    required String ext,
  }) async {
    final path = roomAvatarPath(roomId: roomId, token: token, ext: ext);
    await uploadTolerantFile(
      _client,
      bucket: mediaBucket,
      path: path,
      file: file,
    );
    await _replaceAvatarPath(roomId: roomId, path: path);
  }

  /// Drops the room's own picture; the list falls back to a member's avatar.
  Future<void> clearRoomAvatar(String roomId) =>
      _replaceAvatarPath(roomId: roomId, path: null);

  Future<void> _replaceAvatarPath({
    required String roomId,
    required String? path,
  }) async {
    String? orphaned;
    await deleteRowsThenObjects(
      rows: () async {
        orphaned =
            await _client
                    .rpc(
                      'set_room_avatar',
                      params: {'p_room_id': roomId, 'p_avatar_path': path},
                    )
                    .timeout(networkTimeout)
                as String?;
      },
      objects: () async {
        final stale = orphaned;
        if (stale == null) return;
        await _client.storage
            .from(mediaBucket)
            .remove([stale])
            .timeout(networkTimeout);
      },
    );
  }

  Future<String?> fetchWallpaperPath(String roomId) async {
    final row = await _client
        .from('room_wallpapers')
        .select('storage_path')
        .eq('room_id', roomId)
        .maybeSingle()
        .timeout(networkTimeout);
    return row?['storage_path'] as String?;
  }

  Future<void> setWallpaper(String roomId, Uint8List? bytes) async {
    String? path;
    if (bytes != null) {
      final userId = _client.auth.currentUser!.id;
      path = 'wallpapers/$roomId/$userId/${const Uuid().v4()}.png';
      await uploadTolerant(
        _client,
        bucket: mediaBucket,
        path: path,
        bytes: bytes,
        contentType: 'image/png',
      );
    }
    await _client
        .rpc(
          'set_room_wallpaper',
          params: {'p_room_id': roomId, 'p_storage_path': path},
        )
        .timeout(networkTimeout);
  }

  void Function() subscribeToWallpaper(String roomId, void Function() refresh) {
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'room_id',
      value: roomId,
    );
    final channel = _client
        .channel('room_wallpaper:$roomId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'room_wallpapers',
          filter: filter,
          callback: (_) => refresh(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'room_wallpapers',
          filter: filter,
          callback: (_) => refresh(),
        )
        .onSystemEvents((payload) {
          if (_postgresChangesReady(payload)) refresh();
        })
        .subscribe();
    return () => channel.unsubscribe();
  }

  /// One page of a room's chat, newest first. [before] is the oldest message
  /// already on screen — the keyset cursor, same shape as the feed's.
  Future<List<RoomMessage>> fetchMessages({
    required String roomId,
    RoomMessage? before,
    int limit = 50,
  }) async {
    var query = _client
        .from('room_messages')
        .select('*, author:users(name), $_replyToColumns')
        .eq('room_id', roomId);
    if (before != null) {
      // Keyset, not offset: a message arriving while the user scrolls would
      // shift every offset by one and duplicate a row across pages.
      final at = before.createdAt.toUtc().toIso8601String();
      query = query.or(
        'created_at.lt.$at,and(created_at.eq.$at,id.lt.${before.id})',
      );
    }
    final rows = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit)
        .timeout(networkTimeout);
    return [for (final row in rows) RoomMessage.fromRow(row)];
  }

  /// Rechecks loaded history through the same RLS and joins as the latest
  /// page. The ID filter keeps the response proportional to loaded history.
  Future<List<RoomMessage>> fetchMessagesByIds({
    required String roomId,
    required List<String> ids,
  }) async {
    const batchSize = 50;
    final messages = <RoomMessage>[];
    for (var start = 0; start < ids.length; start += batchSize) {
      final end = start + batchSize;
      final rows = await _client
          .from('room_messages')
          .select('*, author:users(name), $_replyToColumns')
          .eq('room_id', roomId)
          .inFilter(
            'id',
            ids.sublist(start, end < ids.length ? end : ids.length),
          )
          .timeout(networkTimeout);
      messages.addAll(rows.map(RoomMessage.fromRow));
    }
    return messages;
  }

  /// Sends a message. [clientToken] makes the send idempotent — a retry after
  /// a timeout that actually committed lands on the same unique index instead
  /// of saying the same thing twice.
  ///
  /// Returns the stored row: the screen needs the server's `created_at` (it
  /// orders the list) and the id, and cannot mint either itself.
  ///
  /// A plain insert with the duplicate handled afterwards, NOT an upsert, and
  /// that is not a style choice — an upsert here failed every single send,
  /// for two independent reasons:
  ///
  ///  * `on_conflict=author_id,client_token` asks Postgres to infer an index,
  ///    and the index behind it is partial (`where client_token is not null`).
  ///    Inference on a partial index only matches when the statement repeats
  ///    the index predicate, which PostgREST has no way to send — so the
  ///    server answered 42P10, "no unique or exclusion constraint matching the
  ///    ON CONFLICT specification". `posts` and `comments` get away with the
  ///    same idempotency trick because their indexes are not partial.
  ///  * even with a matching index, an upsert resolves to `DO UPDATE`, and
  ///    `room_messages` has neither an UPDATE grant nor an UPDATE policy on
  ///    purpose: an UPDATE policy cannot restrict *which* columns change — it
  ///    would open `created_at`, which is what unread counts are measured
  ///    against. Editing goes through its own RPC instead ([editMessage]).
  ///
  /// So the duplicate is answered where it actually shows up: 23505 from the
  /// unique index means this exact submission already landed, and the row it
  /// collided with is the answer the caller wanted.
  Future<RoomMessage> sendMessage({
    required String roomId,
    required String authorId,
    required String text,
    required String clientToken,
    List<PickedMedia> media = const [],
    String? replyToId,
  }) async {
    // Files first, row second, exactly as the composer publishes a post: the
    // row is what everyone else's screen reacts to, so it must not name bytes
    // that are not there yet. A send that dies in between leaves objects
    // nothing points at — `reap_orphaned_media()` collects those, and since
    // 20260828120000 it knows the `messages/` prefix too.
    final items = <RoomMessageMedia>[];
    for (final item in media) {
      items.add(
        await _uploadMessageMedia(
          roomId: roomId,
          authorId: authorId,
          clientToken: clientToken,
          item: item,
        ),
      );
    }
    return _insertMessage(
      roomId: roomId,
      authorId: authorId,
      text: text,
      clientToken: clientToken,
      media: items,
      replyToId: replyToId,
    );
  }

  Future<RoomMessage> sendVoiceMessage({
    required String roomId,
    required String authorId,
    required String text,
    required String clientToken,
    required String recordingToken,
    required File file,
    required Duration duration,
    required List<int> waveform,
    String? replyToId,
  }) async {
    final path = roomMessageMediaPath(
      roomId: roomId,
      authorId: authorId,
      clientToken: clientToken,
      mediaToken: recordingToken,
      ext: 'm4a',
    );
    await uploadTolerantFile(
      _client,
      bucket: mediaBucket,
      path: path,
      file: file,
      contentType: 'audio/mp4',
    );
    return _insertMessage(
      roomId: roomId,
      authorId: authorId,
      text: text,
      clientToken: clientToken,
      media: const [],
      voice: VoiceMessage(
        storagePath: path,
        duration: duration,
        waveform: waveform,
      ),
      replyToId: replyToId,
    );
  }

  Future<RoomMessage> _insertMessage({
    required String roomId,
    required String authorId,
    required String text,
    required String clientToken,
    required List<RoomMessageMedia> media,
    VoiceMessage? voice,
    String? replyToId,
  }) async {
    const columns = '*, author:users(name), $_replyToColumns';
    try {
      final row = await _client
          .from('room_messages')
          .insert({
            'room_id': roomId,
            'author_id': authorId,
            'text': text,
            'client_token': clientToken,
            'media': [for (final item in media) item.toJson()],
            if (voice != null) 'voice': voice.toJson(),
            if (replyToId != null) 'reply_to_id': replyToId,
          })
          .select(columns)
          .single()
          .timeout(networkTimeout);
      return RoomMessage.fromRow(row);
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow;
      final row = await _client
          .from('room_messages')
          .select(columns)
          .eq('author_id', authorId)
          .eq('client_token', clientToken)
          .single()
          .timeout(networkTimeout);
      return RoomMessage.fromRow(row);
    }
  }

  /// Edits own message: [text] and the attachments, which become [kept] (the
  /// ones it already had and still should) followed by [added] (picked now).
  ///
  /// The same order as [sendMessage] and [deleteMessage] combined: new files
  /// go up first, because the row must not name bytes that are not there
  /// yet; the row is rewritten; and only then are the attachments the edit
  /// dropped removed — the server hands their paths back, and bytes nobody
  /// names are just bytes, while a row naming bytes that are gone is a hole
  /// every member sees. An edit that dies after the uploads leaves objects
  /// nothing points at, which `reap_orphaned_media()` collects a day later.
  ///
  /// [editToken] takes the place of a send's `client_token` in the new
  /// files' paths. It identifies nothing on the row — the edit is not
  /// idempotent by key, it is idempotent by content: sending the same text
  /// and attachments again is a no-op on the server.
  ///
  /// Returns the stored row, re-read with its joins, so the bubble keeps its
  /// quote and author name.
  Future<RoomMessage> editMessage({
    required RoomMessage message,
    required String text,
    required List<RoomMessageMedia> kept,
    required String editToken,
    List<PickedMedia> added = const [],
  }) async {
    final items = [...kept];
    for (final item in added) {
      items.add(
        await _uploadMessageMedia(
          roomId: message.roomId,
          authorId: message.authorId,
          clientToken: editToken,
          item: item,
        ),
      );
    }
    var orphaned = const <String>[];
    await deleteRowsThenObjects(
      rows: () async {
        final rows = await _client
            .rpc(
              'edit_own_room_message',
              params: {
                'p_message_id': message.id,
                'p_text': text,
                'p_media': [for (final item in items) item.toJson()],
              },
            )
            .timeout(networkTimeout);
        orphaned = [
          for (final row in (rows as List<dynamic>? ?? const []))
            (row as Map<String, dynamic>)['storage_path'] as String,
        ];
      },
      objects: () async {
        if (orphaned.isEmpty) return;
        await _client.storage
            .from(mediaBucket)
            .remove(orphaned)
            .timeout(networkTimeout);
      },
    );
    final row = await _client
        .from('room_messages')
        .select('*, author:users(name), $_replyToColumns')
        .eq('id', message.id)
        .single()
        .timeout(networkTimeout);
    return RoomMessage.fromRow(row);
  }

  /// Uploads one picked file and returns the attachment that will name it in
  /// the row.
  ///
  /// A video is uploaded from its path rather than its bytes (only the file
  /// being sent is ever resident), and its poster frame goes up as a second
  /// object under the same prefix.
  Future<RoomMessageMedia> _uploadMessageMedia({
    required String roomId,
    required String authorId,
    required String clientToken,
    required PickedMedia item,
  }) async {
    final path = roomMessageMediaPath(
      roomId: roomId,
      authorId: authorId,
      clientToken: clientToken,
      mediaToken: item.token,
      ext: item.ext,
    );
    if (item.isVideo) {
      final posterPath = roomMessagePosterPath(
        roomId: roomId,
        authorId: authorId,
        clientToken: clientToken,
        mediaToken: item.token,
      );
      await uploadTolerantFile(
        _client,
        bucket: mediaBucket,
        path: path,
        file: File(item.filePath!),
      );
      await uploadTolerant(
        _client,
        bucket: mediaBucket,
        path: posterPath,
        bytes: item.posterBytes!,
      );
      return RoomMessageMedia(
        storagePath: path,
        posterPath: posterPath,
        isVideo: true,
      );
    }
    await uploadTolerant(
      _client,
      bucket: mediaBucket,
      path: path,
      bytes: item.bytes!,
    );
    return RoomMessageMedia(storagePath: path, isVideo: false);
  }

  /// Signs attachment paths so they can be shown. Same call the feed makes
  /// for post media — one bucket, one TTL (see [resolveSignedUrls]).
  ///
  /// What comes back is kept in [SignedUrlCache] and asked of it first, so
  /// the same object is signed once per day rather than once per widget. In
  /// the chat that is the difference between a photo that stays put and one
  /// that blinks on every arriving message — the reasoning in full is on
  /// [SignedUrlCache] itself.
  Future<Map<String, String>> resolveMediaUrls(
    List<String> storagePaths,
  ) async {
    final cached = _signedUrls.read(storagePaths);
    final missing = [
      for (final path in storagePaths)
        if (!cached.containsKey(path)) path,
    ];
    if (missing.isEmpty) return cached;
    final signed = await resolveSignedUrls(_client, missing);
    _signedUrls.write(signed);
    return {...cached, ...signed};
  }

  /// What [resolveMediaUrls] can answer without the network.
  ///
  /// The synchronous half, and the one that matters to a widget rebuilt from
  /// scratch: it has to decide what to paint *before* its first frame, and
  /// "a spinner, then the photo a round trip later" is exactly the flicker
  /// the cache exists to remove. Paths not held are absent, same shape as
  /// [resolveMediaUrls].
  Map<String, String> cachedMediaUrls(List<String> storagePaths) =>
      _signedUrls.read(storagePaths);

  /// Tombstones own message. Server-side it clears the text AND the
  /// attachments in the same statement, so nothing is left to read back — and
  /// hands back the paths that nothing points at any more, which is why the
  /// objects go only after the row write has committed (see
  /// [deleteRowsThenObjects]): bytes nobody names are just bytes, a row
  /// naming bytes that are gone is a hole every member sees.
  Future<void> deleteMessage(String messageId) async {
    var orphaned = const <String>[];
    await deleteRowsThenObjects(
      rows: () async {
        final rows = await _client
            .rpc('delete_own_room_message', params: {'p_message_id': messageId})
            .timeout(networkTimeout);
        orphaned = [
          for (final row in (rows as List<dynamic>? ?? const []))
            (row as Map<String, dynamic>)['storage_path'] as String,
        ];
      },
      objects: () async {
        if (orphaned.isEmpty) return;
        await _client.storage
            .from(mediaBucket)
            .remove(orphaned)
            .timeout(networkTimeout);
      },
    );
  }

  /// Silences (or unsilences) this one room's pushes for this viewer.
  ///
  /// An RPC rather than a plain update, for the same reason [markRoomRead] is
  /// one: `room_members` has no UPDATE grant at all, and a policy that gave
  /// it one could not restrict *which* columns change — it would open
  /// `last_read_at` and `last_delivered_at`, the two marks unread counts and
  /// ticks are measured against.
  Future<void> setRoomMuted({
    required String roomId,
    required bool muted,
  }) async {
    await _client
        .rpc('set_room_muted', params: {'p_room_id': roomId, 'p_muted': muted})
        .timeout(networkTimeout);
  }

  /// Moves this viewer's read mark to now. Also what silences the room's push
  /// notifications while they are actually in the chat — the server skips a
  /// member whose mark is fresher than a minute.
  Future<void> markRoomRead(String roomId) async {
    await _client
        .rpc('mark_room_read', params: {'p_room_id': roomId})
        .timeout(networkTimeout);
  }

  /// Read/delivered marks for everyone in the room — what the chat screen
  /// compares each of the viewer's own messages against to draw its ticks.
  /// `room_members` is already readable by fellow members (the same policy
  /// that lets the room list show names and avatars), so this is a plain
  /// select, not an RPC.
  Future<List<RoomMemberReceipt>> fetchMemberReceipts(String roomId) async {
    final rows = await _client
        .from('room_members')
        .select('user_id, last_read_at, last_delivered_at')
        .eq('room_id', roomId)
        .timeout(networkTimeout);
    return [for (final row in rows) RoomMemberReceipt.fromRow(row)];
  }

  /// Live updates to [fetchMemberReceipts] — fires whenever any member's read
  /// or delivered mark moves, so a tick can flip while the sender is still
  /// looking at the screen. Same shape as [subscribeToMessages].
  ///
  /// [onReady] lets the caller catch up after the database subscription starts.
  void Function() subscribeToMemberReceipts({
    required String roomId,
    required void Function(RoomMemberReceipt receipt) onUpdate,
    required void Function() onReady,
  }) {
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'room_id',
      value: roomId,
    );
    final channel = _client
        .channel('room_members_receipts:$roomId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'room_members',
          filter: filter,
          callback: (payload) =>
              onUpdate(RoomMemberReceipt.fromRow(payload.newRecord)),
        )
        .onSystemEvents((payload) {
          if (_postgresChangesReady(payload)) onReady();
        })
        .subscribe();
    return () => channel.unsubscribe();
  }

  /// Live messages for one room. Returns the unsubscribe callback — the caller
  /// must call it when the screen goes away, or the channel outlives it and
  /// its callbacks fire into a dead widget.
  ///
  /// A callback rather than the channel itself: the screen has no other reason
  /// to know that Supabase Realtime exists, and a test can hand back a no-op
  /// instead of building a socket.
  ///
  /// Inserts and updates both matter: an update is how a delete arrives (see
  /// [RoomMessage]). The server-side filter is on `room_id`, and RLS is
  /// applied on top of it per subscriber, so another room's traffic cannot
  /// reach this channel even if the filter were wrong.
  ///
  /// [onReady] refreshes the snapshot after replication starts and whenever
  /// moderation changes visibility. A hidden row cannot emit its own update
  /// to a client that can no longer read it.
  void Function() subscribeToMessages({
    required String roomId,
    required void Function(RoomMessage message) onInsert,
    required void Function(RoomMessage message) onUpdate,
    required void Function() onReady,
  }) {
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'room_id',
      value: roomId,
    );
    final channel = _client
        .channel('room_messages:$roomId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'room_messages',
          filter: filter,
          callback: (payload) =>
              onInsert(RoomMessage.fromRow(payload.newRecord)),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'room_messages',
          filter: filter,
          callback: (payload) =>
              onUpdate(RoomMessage.fromRow(payload.newRecord)),
        )
        .onSystemEvents((payload) {
          if (_postgresChangesReady(payload)) onReady();
        })
        .subscribe();
    // Keep this binding separate so a server running an older schema can
    // still subscribe to ordinary message events.
    final visibility = _client
        .channel('room_message_visibility:$roomId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'room_message_visibility_changes',
          filter: filter,
          callback: (_) => onReady(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'room_message_visibility_changes',
          filter: filter,
          callback: (_) => onReady(),
        )
        .onSystemEvents((payload) {
          if (_postgresChangesReady(payload)) onReady();
        })
        .subscribe();
    return () {
      unawaited(channel.unsubscribe());
      unawaited(visibility.unsubscribe());
    };
  }

  /// Who is in this room's chat right now, and who is typing in it.
  ///
  /// Realtime presence, not a table: both facts are only true while a screen
  /// is open, and a value that goes stale a second after it is written has
  /// nowhere to be stored. That also draws the feature's edge — "online" here
  /// means "in this chat now", not "opened the app today", and "last seen at
  /// 12:40" is deliberately not on offer.
  ///
  /// The channel is PRIVATE (migration 20260828130000). An ordinary Realtime
  /// channel is open to anyone who knows its name: presence and broadcast,
  /// unlike Postgres Changes, check no RLS at all, because they read no
  /// tables. A private one does — subscribing and announcing go through
  /// `realtime.messages`, whose policies ask the one question that matters
  /// here: is this topic a room I am in.
  ///
  /// [onChange] is called with everyone present and everyone typing, the
  /// caller included — the screen filters itself out, since only it knows
  /// who is looking. It is also called with two empty sets whenever the
  /// channel stops being up: presence is only ever a claim about right now,
  /// and a list left over from a channel that has since dropped is a lie
  /// that outlives the only thing making it true.
  ///
  /// [onSubscribed] supplies the current typing state on every join. Updates
  /// while disconnected stay local, so only current state is sent on rejoin.
  RoomPresenceHandle subscribeToPresence({
    required String roomId,
    required String userId,
    required bool active,
    required void Function(Set<String> present, Set<String> typing) onChange,
    required bool Function() onSubscribed,
  }) {
    final channel = _client.channel(
      'room:$roomId',
      opts: const RealtimeChannelConfig(private: true),
    );
    var isActive = active;
    var isTyping = false;
    var joined = false;
    var disposed = false;
    var revision = 0;
    Timer? retry;

    Future<void> publish() async {
      retry?.cancel();
      final attempt = ++revision;
      if (disposed || !joined || !channel.canPush) return;
      const timeout = Duration(seconds: 3);
      try {
        final result = isActive
            ? await channel.track(
                {'user_id': userId, 'typing': isTyping},
                {'timeout': timeout},
              )
            : await channel.untrack({'timeout': timeout});
        if (result == ChannelResponse.ok) return;
      } catch (_) {
        // A dropped connection or failed acknowledgement is handled below.
      }
      if (attempt == revision && joined && channel.canPush) {
        retry = Timer(const Duration(seconds: 2), publish);
      }
    }

    channel
        .onPresenceSync((_) {
          if (disposed || !channel.canPush) return;
          final present = <String>{};
          final typing = <String>{};
          for (final state in channel.presenceState()) {
            for (final presence in state.presences) {
              final id = presence.payload['user_id'];
              if (id is! String) continue;
              present.add(id);
              if (presence.payload['typing'] == true) typing.add(id);
            }
          }
          onChange(present, typing);
        })
        .subscribe((status, error) {
          if (disposed) return;
          joined = status == RealtimeSubscribeStatus.subscribed;
          if (joined) {
            isTyping = isActive && onSubscribed();
            if (isActive) unawaited(publish());
          } else {
            revision++;
            retry?.cancel();
            onChange(const {}, const {});
          }
        });

    return RoomPresenceHandle(
      setTyping: (typing) {
        if (typing == isTyping) return;
        isTyping = typing;
        if (isActive) unawaited(publish());
      },
      setActive: (active) {
        if (active == isActive) return;
        isActive = active;
        isTyping = active && onSubscribed();
        unawaited(publish());
      },
      unsubscribe: () {
        disposed = true;
        joined = false;
        retry?.cancel();
        unawaited(channel.unsubscribe());
      },
    );
  }

  /// Leaves the room. This can end the room: a two-person room always goes
  /// (it is the pair), and a group room goes when its last member leaves.
  /// Otherwise ownership simply moves on to the next longest-standing member.
  Future<void> leaveRoom(String roomId) async {
    await _client
        .rpc('leave_room', params: {'p_room_id': roomId})
        .timeout(networkTimeout);
  }
}

final roomsRepositoryProvider = Provider<RoomsRepository>((ref) {
  return RoomsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(signedUrlCacheProvider),
  );
});

/// The viewer's rooms, newest activity first.
///
/// Not autoDispose: the composer reads it to offer its destination
/// checkboxes, and the rooms tab keeps its state in the shell's IndexedStack —
/// an autoDispose provider would refetch the list on every visit to either.
/// [roomsRefreshTickProvider] is what makes it reload when something actually
/// changed it.
final myRoomsProvider = FutureProvider<List<Room>>((ref) {
  ref.watch(roomsRefreshTickProvider);
  return ref.watch(roomsRepositoryProvider).fetchRooms();
});

/// One room out of [myRoomsProvider], or null while the list is still loading
/// (or once the room is gone — left, or emptied by its last member leaving).
///
/// Room screens watch this rather than holding the [Room] they were opened
/// with: a rename, an added member or a departure has to show up on a screen
/// that is already open, and the list is refetched as a whole anyway.
final roomProvider = Provider.family<Room?, String>((ref, roomId) {
  final rooms = ref.watch(myRoomsProvider).value;
  if (rooms == null) return null;
  for (final room in rooms) {
    if (room.id == roomId) return room;
  }
  return null;
});

/// Bumped whenever the room list stops matching the server: a room created,
/// renamed, left, or a post published into one (which reorders the list by
/// last activity). Same shape and same reason as `feedRefreshTickProvider`.
class RoomsRefreshTick extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final roomsRefreshTickProvider = NotifierProvider<RoomsRefreshTick, int>(
  RoomsRefreshTick.new,
);
