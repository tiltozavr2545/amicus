import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../shared/refresh_after_await.dart';
import '../../shared/write_ban.dart';
import '../auth/auth_providers.dart';
import '../rooms/room_wallpaper.dart';
import '../rooms/rooms_repository.dart';
import 'wallpaper_store.dart';

enum _WallpaperAction { pickLocal, clearLocal, pickShared, clearShared }

/// A still image bounded for use as a background. Re-encoding removes EXIF
/// and other metadata before a selected photo can be shared with a room.
Future<Uint8List?> _pickWallpaper() async {
  const maxSide = 1280;
  final picked = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: maxSide.toDouble(),
    maxHeight: maxSide.toDouble(),
  );
  if (picked == null) return null;
  final buffer = await ui.ImmutableBuffer.fromFilePath(picked.path);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      if (width <= maxSide && height <= maxSide) {
        return const ui.TargetImageSize();
      }
      return width >= height
          ? const ui.TargetImageSize(width: maxSide)
          : const ui.TargetImageSize(height: maxSide);
    },
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('Wallpaper could not be encoded');
      return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class WallpaperSetting extends ConsumerStatefulWidget {
  const WallpaperSetting({
    super.key,
    this.roomId,
    this.canSetShared = false,
    this.isDirect = false,
  });

  final String? roomId;
  final bool canSetShared;
  final bool isDirect;

  @override
  ConsumerState<WallpaperSetting> createState() => _WallpaperSettingState();
}

class _WallpaperSettingState extends ConsumerState<WallpaperSetting> {
  bool _busy = false;

  Future<void> _open(WallpaperSlot slot, bool hasLocal, bool hasShared) async {
    final l10n = AppLocalizations.of(context)!;
    final roomId = slot.roomId;
    final action = await showModalBottomSheet<_WallpaperAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        Widget option(IconData icon, String label, _WallpaperAction action) =>
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.pop(context, action),
            );

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                option(
                  Icons.photo_library_outlined,
                  roomId == null
                      ? l10n.wallpaperPickLabel
                      : l10n.wallpaperPickPersonalLabel,
                  _WallpaperAction.pickLocal,
                ),
                if (hasLocal)
                  option(
                    Icons.hide_image_outlined,
                    roomId == null
                        ? l10n.wallpaperResetLabel
                        : l10n.wallpaperClearPersonalLabel,
                    _WallpaperAction.clearLocal,
                  ),
                if (widget.canSetShared) ...[
                  const Divider(),
                  option(
                    Icons.group_outlined,
                    widget.isDirect
                        ? l10n.wallpaperPickForBothLabel
                        : l10n.wallpaperPickForEveryoneLabel,
                    _WallpaperAction.pickShared,
                  ),
                  if (hasShared)
                    option(
                      Icons.hide_image_outlined,
                      l10n.wallpaperClearSharedLabel,
                      _WallpaperAction.clearShared,
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
    if (action == null || !mounted || _busy) return;

    final container = refreshAfterAwait(context);
    setState(() => _busy = true);
    try {
      final picksImage =
          action == _WallpaperAction.pickLocal ||
          action == _WallpaperAction.pickShared;
      final bytes = picksImage ? await _pickWallpaper() : null;
      if (picksImage && bytes == null) return;
      if (!mounted || ref.read(currentUserIdProvider) != slot.userId) return;

      final store = ref.read(wallpaperStoreProvider);
      switch (action) {
        case _WallpaperAction.pickLocal:
        case _WallpaperAction.clearLocal:
          await store.save(slot, bytes);
          container.invalidate(localWallpaperProvider(slot));
        case _WallpaperAction.pickShared:
        case _WallpaperAction.clearShared:
          final path = roomWallpaperPathProvider(roomId!);
          try {
            await ref.read(roomsRepositoryProvider).setWallpaper(roomId, bytes);
          } finally {
            // A timed-out request may still have committed on the server.
            container.invalidate(path);
          }
          if (action == _WallpaperAction.pickShared && hasLocal) {
            await store.save(slot, null);
            container.invalidate(localWallpaperProvider(slot));
          }
      }
    } catch (error) {
      if (!mounted) return;
      final bannedUntil = writeBanUntil(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            bannedUntil == null
                ? l10n.wallpaperSaveError
                : l10n.writeRestrictedError(bannedUntil),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final roomId = widget.roomId;
    final slot = (userId: userId, roomId: roomId);
    final hasLocal = ref.watch(localWallpaperProvider(slot)).value != null;
    final hasShared =
        roomId != null &&
        ref.watch(roomWallpaperPathProvider(roomId)).value != null;
    return ListTile(
      leading: const Icon(Icons.wallpaper_outlined),
      title: Text(
        roomId == null ? l10n.feedWallpaperLabel : l10n.chatWallpaperLabel,
      ),
      subtitle: Text(
        hasLocal
            ? roomId == null
                  ? l10n.wallpaperPhotoLabel
                  : l10n.wallpaperPersonalLabel
            : hasShared
            ? widget.isDirect
                  ? l10n.wallpaperForBothLabel
                  : l10n.wallpaperForEveryoneLabel
            : l10n.appearanceDefaultLabel,
      ),
      trailing: _busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: _busy ? null : () => _open(slot, hasLocal, hasShared),
    );
  }
}
