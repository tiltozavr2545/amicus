import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../shared/bottom_navigation_inset.dart';
import '../../shared/content_width.dart';
import '../../shared/connection_name.dart';
import '../../shared/write_ban.dart';
import '../../shared/refresh_after_await.dart';
import '../auth/auth_providers.dart';
import '../feed/feed_repository.dart';
import '../profile/profile_repository.dart';
import '../settings/settings_button.dart';
import 'blocked_users_screen.dart';
import 'connection_duration.dart';
import 'connection_qr_screen.dart';
import 'connections_repository.dart';
import 'friend_profile_screen.dart';
import '../../shared/sized_memory_image.dart';

class FriendAvatar extends ConsumerWidget {
  const FriendAvatar({super.key, required this.avatarPath});

  final String? avatarPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (avatarPath == null) {
      return CircleAvatar(
        radius: 24,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        child: const Icon(Icons.person_outline),
      );
    }

    final avatarAsync = ref.watch(avatarBytesProvider(avatarPath!));
    return CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
      radius: 24,
      backgroundImage: avatarAsync.value != null
          ? sizedMemoryImage(context, avatarAsync.value!, logicalWidth: 48)
          : null,
      child: avatarAsync.value == null ? const Icon(Icons.person) : null,
    );
  }
}

class _FriendListItem extends ConsumerWidget {
  const _FriendListItem({required this.friend, required this.currentUserId});

  final Friend friend;
  final String currentUserId;

  /// Runs one relation change and refreshes the list, reporting any failure.
  ///
  /// [refreshFeed] is the whole difference between the two variants this used
  /// to have. Muting or blocking changes what the feed is allowed to show, but
  /// the feed tab lives in the shell's IndexedStack and keeps whatever it
  /// loaded last — leaving the newly hidden person's posts on screen, with
  /// buttons whose requests RLS now rejects. Same on the way back: unmuting has
  /// to bring the posts back without a manual pull-to-refresh. Favoriting is
  /// different: it's purely personal bookkeeping for notifications, changes
  /// nothing about visibility, and bumping the feed for it would just be a
  /// pointless reload.
  Future<void> _run(
    BuildContext context,
    Future<void> Function() action, {
    bool refreshFeed = true,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    // Captured before the await — see [refreshAfterAwait]. The feed tab this
    // bumps is a different screen from the one that may be gone by now.
    final container = refreshAfterAwait(context);
    try {
      await action();
      container.invalidate(friendsProvider);
      if (refreshFeed) container.read(feedRefreshTickProvider.notifier).bump();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.unexpectedError)));
    }
  }

  Future<void> _confirmAndRun(
    BuildContext context, {
    required String title,
    required String content,
    required String confirmLabel,
    required Future<void> Function() action,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancelButton),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!context.mounted) return;
    await _run(context, action);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final repo = ref.read(connectionsRepositoryProvider);

    PopupMenuItem<VoidCallback> action(
      String label,
      IconData icon,
      VoidCallback run, {
      Color? color,
    }) => PopupMenuItem(
      value: run,
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
        ],
      ),
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      onTap: () => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          builder: (_) => FriendProfileScreen(
            friendId: friend.userId,
            friendName: friend.name,
            avatarPath: friend.avatarPath,
          ),
        ),
      ),
      leading: FriendAvatar(avatarPath: friend.avatarPath),
      title: ConnectionName(name: friend.name, connection: friend),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(formatConnectionDuration(l10n, friend.connectedAt)),
          Text(
            formatConnectionSinceDate(l10n, friend.connectedAt),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      trailing: PopupMenuButton<VoidCallback>(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        icon: const Icon(Icons.more_horiz),
        tooltip: l10n.connectionActionsTooltip(friend.name),
        onSelected: (run) => run(),
        itemBuilder: (_) => [
          action(
            friend.isFavorite
                ? l10n.unfavoriteFriendTooltip
                : l10n.favoriteFriendTooltip,
            friend.isFavorite ? Icons.star : Icons.star_outline,
            () => _run(
              context,
              () =>
                  (friend.isFavorite ? repo.unfavoriteUser : repo.favoriteUser)(
                    userId: currentUserId,
                    favoriteId: friend.userId,
                  ),
              refreshFeed: false,
            ),
          ),
          action(
            friend.isMuted ? l10n.unmuteFriendTooltip : l10n.muteFriendTooltip,
            friend.isMuted
                ? Icons.volume_up_outlined
                : Icons.volume_off_outlined,
            () {
              if (friend.isMuted) {
                _run(
                  context,
                  () => repo.unmuteUser(
                    muterId: currentUserId,
                    mutedId: friend.userId,
                  ),
                );
              } else {
                _confirmAndRun(
                  context,
                  title: l10n.muteFriendTitle(friend.name),
                  content: l10n.muteFriendContent,
                  confirmLabel: l10n.muteButton,
                  action: () => repo.muteUser(
                    muterId: currentUserId,
                    mutedId: friend.userId,
                  ),
                );
              }
            },
          ),
          action(
            friend.isBlocked ? l10n.unblockButton : l10n.blockFriendTooltip,
            Icons.block,
            () {
              if (friend.isBlocked) {
                _run(
                  context,
                  () => repo.unblockUser(
                    blockerId: currentUserId,
                    blockedId: friend.userId,
                  ),
                );
              } else {
                _confirmAndRun(
                  context,
                  title: l10n.blockFriendTitle(friend.name),
                  content: l10n.blockFriendContent,
                  confirmLabel: l10n.blockButton,
                  action: () => repo.blockUser(
                    blockerId: currentUserId,
                    blockedId: friend.userId,
                  ),
                );
              }
            },
            color: Theme.of(context).colorScheme.error,
          ),
        ],
      ),
    );
  }
}

class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

enum _ConnectionQrAction { show, scan }

class _ConnectionsScreenState extends ConsumerState<ConnectionsScreen> {
  final _codeController = TextEditingController();

  String? _myInviteCode;
  bool _isCreatingLink = false;
  String? _createLinkError;

  bool _isActivating = false;
  String? _activationMessage;
  bool _activationSucceeded = false;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  /// Shows the caller's invite code, or replaces it when one is already on
  /// screen — the button relabels itself to "create new code" at that point,
  /// and until `rotate_invite_link()` existed it did not do that: the RPC
  /// behind it is idempotent and handed back the very same string, so a code
  /// sent to the wrong chat could never be taken back.
  ///
  /// Replacing is confirmed first, like every other irreversible action on
  /// this screen: whoever already holds the old code loses it, and if it was
  /// sent to the right person and simply not redeemed yet, that is a real
  /// loss rather than a cosmetic one.
  Future<void> _createInviteLink() async {
    final l10n = AppLocalizations.of(context)!;
    final isRotating = _myInviteCode != null;
    if (isRotating) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.rotateInviteCodeTitle),
          content: Text(l10n.rotateInviteCodeContent),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancelButton),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.createNewCodeButton),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _isCreatingLink = true;
      _createLinkError = null;
    });
    try {
      final repo = ref.read(connectionsRepositoryProvider);
      final code = isRotating
          ? await repo.rotateInviteLink()
          : await repo.createInviteLink();
      if (!mounted) return;
      setState(() => _myInviteCode = code);
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final bannedUntil = writeBanUntil(e);
      setState(
        () => _createLinkError = bannedUntil != null
            ? l10n.writeRestrictedError(bannedUntil)
            : l10n.unexpectedError,
      );
    } finally {
      if (mounted) setState(() => _isCreatingLink = false);
    }
  }

  Future<void> _activate() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      // Nothing to activate — tell the user plainly instead of firing a
      // request that comes back with a raw "Invite code not found".
      setState(() {
        _activationSucceeded = false;
        _activationMessage = AppLocalizations.of(
          context,
        )!.inviteCodeRequiredError;
      });
      return;
    }
    setState(() {
      _isActivating = true;
      _activationMessage = null;
    });
    try {
      final connection = await ref
          .read(connectionsRepositoryProvider)
          .activateInviteLink(code);
      if (!mounted) return;
      setState(() {
        _activationSucceeded = true;
        _activationMessage = AppLocalizations.of(
          context,
        )!.nowConnectedWithMessage(connection.ownerName);
      });
      ref.invalidate(friendsProvider);
      // A new Connection changes what the feed is allowed to show, same as
      // mute/block in _run() above — the feed tab's cached IndexedStack state
      // won't pick up the new friend's posts on its own.
      ref.read(feedRefreshTickProvider.notifier).bump();
    } on PostgrestException catch (e) {
      // Switch on the SQLSTATE, never on e.message: the same exception type
      // also carries statement timeouts and constraint violations, whose raw
      // text names tables and constraints. The three codes below are raised
      // deliberately by activate_invite_link(); anything else is unexpected and
      // gets the generic message, same as any other failure.
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _activationSucceeded = false;
        _activationMessage = switch (e.code) {
          'PT404' => l10n.inviteCodeNotFoundError,
          'PT409' => l10n.inviteCodeAlreadyUsedError,
          'PT422' => l10n.ownInviteCodeError,
          _ => l10n.unexpectedError,
        };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _activationSucceeded = false;
        _activationMessage = AppLocalizations.of(context)!.unexpectedError;
      });
    } finally {
      if (mounted) setState(() => _isActivating = false);
    }
  }

  Future<void> _refresh() async {
    try {
      await Future.wait<void>([
        ref.refresh(friendsProvider.future),
        ref.refresh(connectionRequestsProvider.future),
      ]);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.unexpectedError)),
      );
    }
  }

  void _scanQrCode() {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => const ScanConnectionQrScreen()),
    );
  }

  Future<void> _showQrCode() async {
    final container = refreshAfterAwait(context);
    final userId = ref.read(currentUserIdProvider);
    final confirmed = await Navigator.of(context, rootNavigator: true)
        .push<bool>(
          MaterialPageRoute(builder: (_) => const ShowConnectionQrScreen()),
        );
    if (confirmed != true && container.read(currentUserIdProvider) == userId) {
      // The other phone may have finished while the last status poll was in flight.
      container.invalidate(friendsProvider);
      container.read(feedRefreshTickProvider.notifier).bump();
    }
  }

  @override
  Widget build(BuildContext context) {
    final friendsAsync = ref.watch(friendsProvider);
    final userId = ref.watch(currentUserIdProvider);
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.connectionsTitle),
        actions: [
          PopupMenuButton<_ConnectionQrAction>(
            icon: const Icon(Icons.qr_code_2),
            tooltip: l10n.qrConnectionsTooltip,
            onSelected: (action) {
              switch (action) {
                case _ConnectionQrAction.show:
                  _showQrCode();
                case _ConnectionQrAction.scan:
                  _scanQrCode();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _ConnectionQrAction.show,
                child: Text(l10n.qrShowTitle),
              ),
              PopupMenuItem(
                value: _ConnectionQrAction.scan,
                child: Text(l10n.qrScanTitle),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.block),
            tooltip: l10n.blockedUsersTooltip,
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(builder: (_) => const BlockedUsersScreen()),
            ),
          ),
          const SettingsButton(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ContentWidth(
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              24 + BottomNavigationInset.of(context),
            ),
            children: [
              Material(
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  key: ValueKey(
                    friendsAsync.hasValue &&
                        (friendsAsync.value?.isEmpty ?? false),
                  ),
                  initiallyExpanded:
                      friendsAsync.hasValue &&
                      (friendsAsync.value?.isEmpty ?? false),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: const Icon(Icons.person_add_alt_1_outlined),
                  title: Text(l10n.inviteSectionTitle),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_myInviteCode != null)
                            Row(
                              children: [
                                Expanded(
                                  child: SelectableText(
                                    _myInviteCode!,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.copy),
                                  tooltip: l10n.copyTooltip,
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: _myInviteCode!),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(l10n.codeCopiedMessage),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          const SizedBox(height: 8),
                          if (_createLinkError != null) ...[
                            Text(
                              _createLinkError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          FilledButton(
                            onPressed: _isCreatingLink
                                ? null
                                : _createInviteLink,
                            child: _isCreatingLink
                                ? const SizedBox(
                                    height: 16,
                                    width: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    _myInviteCode == null
                                        ? l10n.createInviteCodeButton
                                        : l10n.createNewCodeButton,
                                  ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            l10n.haveCodeSectionTitle,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _codeController,
                            decoration: InputDecoration(
                              labelText: l10n.inviteCodeLabel,
                              prefixIcon: const Icon(Icons.key_outlined),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_activationMessage != null) ...[
                            Text(
                              _activationMessage!,
                              style: TextStyle(
                                color: _activationSucceeded
                                    ? Colors.green
                                    : Theme.of(context).colorScheme.error,
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          FilledButton.tonal(
                            onPressed: _isActivating ? null : _activate,
                            child: _isActivating
                                ? const SizedBox(
                                    height: 16,
                                    width: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(l10n.activateButton),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const _IncomingRequests(),
              const SizedBox(height: 8),
              Text(
                l10n.myConnectionsTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              friendsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stack) =>
                    Text(l10n.failedToLoadConnectionsError),
                data: (friends) => friends.isEmpty
                    ? Text(l10n.noConnectionsYetMessage)
                    : Column(
                        children: friends
                            .map(
                              (friend) => _FriendListItem(
                                friend: friend,
                                currentUserId: userId!,
                              ),
                            )
                            .toList(),
                      ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "somebody wants to be your connection" section.
///
/// Only ever people the viewer already shares a room with — the server allows
/// no others — so a request here is never a stranger out of nowhere.
class _IncomingRequests extends ConsumerStatefulWidget {
  const _IncomingRequests();

  @override
  ConsumerState<_IncomingRequests> createState() => _IncomingRequestsState();
}

class _IncomingRequestsState extends ConsumerState<_IncomingRequests> {
  /// Ids being answered right now, so a second tap can't send a second answer
  /// while the first is in flight — per row, not per section: answering one
  /// must not freeze the others.
  final _busy = <String>{};

  Future<void> _answer(ConnectionRequest request, bool accept) async {
    final l10n = AppLocalizations.of(context)!;
    if (!_busy.add(request.id)) return;
    setState(() {});
    // Captured before the await — see [refreshAfterAwait].
    final container = refreshAfterAwait(context);
    try {
      await ref
          .read(connectionsRepositoryProvider)
          .respondToRequest(requestId: request.id, accept: accept);
      container.read(connectionRequestsTickProvider.notifier).bump();
      // Accepting adds a Connection, and the list right below this one is
      // where it lands.
      if (accept) container.invalidate(friendsProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.failedToAnswerRequestError)));
    } finally {
      if (mounted) setState(() => _busy.remove(request.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Incoming AND still pending: the provider now also carries this viewer's
    // own answered requests (so the room screen can keep the "ask" button
    // away), and an answered row has nothing left to offer buttons for.
    final incoming = [
      for (final request
          in ref.watch(connectionRequestsProvider).value ??
              const <ConnectionRequest>[])
        if (request.isIncoming && request.isPending) request,
    ];
    // Silent while there is nothing to answer, and silent while the list is
    // still loading or failed to: a heading over an empty space is worse
    // than no heading.
    if (incoming.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 32),
        Text(
          l10n.connectionRequestsTitle,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final request in incoming)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: FriendAvatar(avatarPath: request.otherAvatarPath),
            // Their profile is readable because of the room the two share, so
            // a name can go missing while the request stays answerable — see
            // [ConnectionRequest.otherName]. Naming them generically keeps the
            // buttons reachable; dropping the row would hide the request.
            title: Text(request.otherName ?? l10n.connectionRequestUnknownName),
            subtitle: Text(l10n.connectionRequestSubtitle),
            trailing: _busy.contains(request.id)
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.check),
                        tooltip: l10n.acceptRequestTooltip,
                        onPressed: () => _answer(request, true),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: l10n.declineRequestTooltip,
                        onPressed: () => _answer(request, false),
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}
