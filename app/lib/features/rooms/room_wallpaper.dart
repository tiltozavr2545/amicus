import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

import '../appearance/wallpaper_background.dart';
import '../appearance/wallpaper_store.dart';
import '../auth/auth_providers.dart';
import 'rooms_repository.dart';

final FutureProviderFamily<String?, String> roomWallpaperPathProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, roomId) {
      if (ref.watch(currentUserIdProvider) == null) return null;
      ref.watch(_wallpaperUpdatesProvider(roomId));
      return ref.watch(roomsRepositoryProvider).fetchWallpaperPath(roomId);
    }, retry: (_, _) => null);

final _wallpaperUpdatesProvider = Provider.autoDispose.family<void, String>((
  ref,
  roomId,
) {
  ref.watch(currentUserIdProvider);
  final unsubscribe = ref.watch(roomsRepositoryProvider).subscribeToWallpaper(
    roomId,
    () {
      if (ref.mounted) ref.invalidate(roomWallpaperPathProvider(roomId));
    },
  );
  ref.onDispose(unsubscribe);
});

final _wallpaperUrlProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, path) async {
      if (ref.watch(currentUserIdProvider) == null) return null;
      final urls = await ref.watch(roomsRepositoryProvider).resolveMediaUrls([
        path,
      ]);
      return urls[path];
    });

class RoomWallpaperBackground extends ConsumerWidget {
  const RoomWallpaperBackground({
    super.key,
    required this.roomId,
    required this.child,
  });

  final String roomId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider);
    final local = userId == null
        ? null
        : ref
              .watch(localWallpaperProvider((userId: userId, roomId: roomId)))
              .value;
    final path = ref.watch(roomWallpaperPathProvider(roomId)).value;
    final url = local == null && path != null
        ? ref.watch(_wallpaperUrlProvider(path)).value
        : null;
    return WallpaperBackground(
      decodeViewport: MediaQuery.sizeOf(context),
      image: local != null
          ? FileImage(local)
          : url != null
          ? CachedNetworkImageProvider(url, cacheKey: path)
          : null,
      child: child,
    );
  }
}
