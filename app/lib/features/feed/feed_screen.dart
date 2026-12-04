import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../shared/amicus_mark.dart';
import '../../shared/content_width.dart';
import '../appearance/wallpaper_background.dart';
import '../appearance/wallpaper_store.dart';
import '../auth/auth_providers.dart';
import '../settings/settings_button.dart';
import 'post_list_view.dart';

class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final userId = ref.watch(currentUserIdProvider);
    final wallpaper = userId == null
        ? null
        : ref
              .watch(localWallpaperProvider((userId: userId, roomId: null)))
              .value;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const AmicusMark(size: 26),
            const SizedBox(width: 10),
            Text('Amicus', style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
        actions: const [SettingsButton()],
      ),
      body: WallpaperBackground(
        image: wallpaper == null ? null : FileImage(wallpaper),
        child: ContentWidth(
          child: PostListView(
            emptyState: (context) => Column(
              children: [
                const SizedBox(height: 48),
                Icon(
                  Icons.people_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 20),
                Text(l10n.noPostsYetMessage, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => context.go('/connections'),
                  child: Text(l10n.addConnectionsButton),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
