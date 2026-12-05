import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:amicus/features/auth/auth_providers.dart';
import 'package:amicus/features/feed/create_post_screen.dart';
import 'package:amicus/features/feed/feed_repository.dart';
import 'package:amicus/features/feed/post_draft_store.dart';
import 'package:amicus/l10n/app_localizations.dart';

/// Only the member CreatePostScreen calls needs real behaviour; the rest
/// satisfy the `implements` contract.
class _FakeFeedRepository implements FeedRepository {
  /// Every idempotency token the screen has sent, failed attempts included —
  /// the token exists for what happens across a *failed* submit, so it is
  /// recorded before [createThrows] gets its say.
  final List<String> tokens = [];

  final List<String?> texts = [];

  /// Stands in for the server (or the network) refusing the submission.
  bool createThrows = false;
  Completer<void>? publication;

  /// Recorded calls to [updatePost], for the edit-mode tests.
  int updateCalls = 0;
  String? lastUpdatedText;
  List<ComposerMediaItem>? lastFinalMedia;

  /// Stands in for the editor opening with no connectivity: the composer
  /// resolves every existing item's preview up front, and that call is fired
  /// unawaited from initState, so its failure has nowhere to propagate.
  bool resolveThrows = false;

  @override
  Future<Map<String, String>> resolveMediaUrls(
    List<String> storagePaths,
  ) async {
    if (resolveThrows) throw Exception('offline');
    return {for (final path in storagePaths) path: 'https://signed/$path'};
  }

  /// The audience each call carried — the selector is only meaningful if
  /// what it picks actually reaches the repository.
  final List<PostVisibility> visibilities = [];
  final List<PostVisibility?> updatedVisibilities = [];

  @override
  Future<void> createPost({
    required String clientToken,
    required String authorId,
    String? text,
    List<PendingMedia> media = const [],
    PostVisibility visibility = PostVisibility.connections,
  }) async {
    tokens.add(clientToken);
    texts.add(text);
    visibilities.add(visibility);
    if (createThrows) throw Exception('rejected');
    await publication?.future;
  }

  @override
  Future<void> updatePost({
    required String postId,
    required String authorId,
    required String postClientToken,
    String? text,
    required List<ComposerMediaItem> finalMedia,
    PostVisibility? visibility,
  }) async {
    updateCalls++;
    updatedVisibilities.add(visibility);
    lastUpdatedText = text;
    lastFinalMedia = finalMedia;
    if (createThrows) throw Exception('rejected');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Drafts extends PostDraftStore {
  PostDraft? value;
  bool failRead = false;
  Object? _editor;

  @override
  Future<PostDraft?> load(String user, {Object? editor}) async {
    _editor = editor;
    if (failRead) throw StateError('Media is unavailable');
    return value;
  }

  @override
  Future<void> save(String user, PostDraft draft, {Object? editor}) async {
    if (editor != null && !identical(_editor, editor)) return;
    value = draft;
  }

  @override
  Future<void> clear(String user, {Object? editor}) async {
    if (editor != null && !identical(_editor, editor)) return;
    value = null;
  }
}

Widget _wrap(_FakeFeedRepository repo, {Post? existingPost, _Drafts? drafts}) {
  return ProviderScope(
    overrides: [
      currentUserIdProvider.overrideWithValue('test-user'),
      feedRepositoryProvider.overrideWithValue(repo),
      postDraftStoreProvider.overrideWithValue(drafts ?? _Drafts()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: CreatePostScreen(existingPost: existingPost),
    ),
  );
}

Future<void> _tapPublish(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Publish'));
  await tester.pump();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Save'));
  await tester.pump();
}

void main() {
  testWidgets('a prior publication leaves a newer saved draft intact', (
    tester,
  ) async {
    final oldPublish = Completer<void>();
    final firstRepo = _FakeFeedRepository()..publication = oldPublish;
    final drafts = _Drafts();
    await tester.pumpWidget(_wrap(firstRepo, drafts: drafts));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'First post');
    await _tapPublish(tester);
    expect(firstRepo.texts, ['First post']);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(_wrap(_FakeFeedRepository(), drafts: drafts));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'New draft');
    await tester.pump(const Duration(milliseconds: 300));
    expect(drafts.value?.text, 'New draft');

    oldPublish.complete();
    await tester.pump();
    expect(drafts.value?.text, 'New draft');
  });

  testWidgets('Closing after a restore failure preserves the saved draft', (
    tester,
  ) async {
    final drafts = _Drafts()
      ..failRead = true
      ..value = const PostDraft(
        token: 'saved-token',
        text: 'Saved story',
        visibility: PostVisibility.connections,
        media: [],
      );
    await tester.pumpWidget(_wrap(_FakeFeedRepository(), drafts: drafts));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(drafts.value?.text, 'Saved story');
  });

  testWidgets('The composer is read-only while publication is pending', (
    tester,
  ) async {
    final publication = Completer<void>();
    final repo = _FakeFeedRepository()..publication = publication;
    await tester.pumpWidget(_wrap(repo));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ready to publish');
    await _tapPublish(tester);

    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    expect(
      tester
          .widget<AbsorbPointer>(
            find
                .ancestor(
                  of: find.byType(TextField),
                  matching: find.byType(AbsorbPointer),
                )
                .first,
          )
          .absorbing,
      isTrue,
    );

    publication.complete();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'A new composer restores text, audience and token, then clears after publication',
    (tester) async {
      final drafts = _Drafts()
        ..value = const PostDraft(
          token: 'restored-token',
          text: 'Saved story',
          visibility: PostVisibility.favorites,
          media: [],
        );
      final repo = _FakeFeedRepository();
      await tester.pumpWidget(_wrap(repo, drafts: drafts));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Saved story',
      );
      await _tapPublish(tester);
      await tester.pumpAndSettle();
      expect(repo.tokens.single, 'restored-token');
      expect(repo.visibilities.single, PostVisibility.favorites);
      expect(drafts.value, isNull);
    },
  );

  testWidgets(
    'Leaving the composer flushes the last text without waiting for debounce',
    (tester) async {
      final drafts = _Drafts();
      await tester.pumpWidget(_wrap(_FakeFeedRepository(), drafts: drafts));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Just typed');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(drafts.value!.text, 'Just typed');
      await tester.pumpWidget(_wrap(_FakeFeedRepository(), drafts: drafts));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Just typed',
      );
    },
  );

  testWidgets('An empty post is rejected before anything is sent', (
    tester,
  ) async {
    final repo = _FakeFeedRepository();
    await tester.pumpWidget(_wrap(repo));

    await _tapPublish(tester);

    expect(find.text('Add text, a photo, or a video'), findsOneWidget);
    expect(repo.tokens, isEmpty);
  });

  testWidgets('Whitespace alone counts as empty', (tester) async {
    final repo = _FakeFeedRepository();
    await tester.pumpWidget(_wrap(repo));

    await tester.enterText(find.byType(TextField), '   ');
    await _tapPublish(tester);

    expect(find.text('Add text, a photo, or a video'), findsOneWidget);
    expect(repo.tokens, isEmpty);
  });

  testWidgets('A failed publish shows a message and keeps the typed text', (
    tester,
  ) async {
    final repo = _FakeFeedRepository()..createThrows = true;
    await tester.pumpWidget(_wrap(repo));

    await tester.enterText(find.byType(TextField), 'my post');
    await _tapPublish(tester);

    expect(find.text('Failed to publish. Please try again.'), findsOneWidget);
    // The text survives so the user can retry without retyping it — which is
    // exactly what makes the token below matter.
    expect(find.widgetWithText(TextField, 'my post'), findsOneWidget);
  });

  // `.timeout()` only stops waiting; it does not cancel the request. So a
  // publish that "failed" may in fact have committed, and the retry the test
  // above invites has to be recognisable as the *same* submission, or the user
  // ends up with the post twice.
  group('idempotency token', () {
    testWidgets('a retry of unchanged content reuses the token', (
      tester,
    ) async {
      final repo = _FakeFeedRepository()..createThrows = true;
      await tester.pumpWidget(_wrap(repo));

      await tester.enterText(find.byType(TextField), 'my post');
      await _tapPublish(tester);

      repo.createThrows = false;
      await _tapPublish(tester);

      expect(repo.tokens, hasLength(2));
      expect(repo.tokens[0], repo.tokens[1]);
    });

    testWidgets('editing the text after a failure keeps the same token', (
      tester,
    ) async {
      final repo = _FakeFeedRepository()..createThrows = true;
      await tester.pumpWidget(_wrap(repo));

      await tester.enterText(find.byType(TextField), 'my post');
      await _tapPublish(tester);

      repo.createThrows = false;
      await tester.enterText(find.byType(TextField), 'my corrected post');
      await _tapPublish(tester);

      // The token used to be re-minted here, because the server answered a
      // repeat token by doing nothing and would have published the original
      // wording. It answers one now by rewriting the post it already has
      // (migration 20260824100000), so the correction lands *and* the first
      // attempt — which may well have committed after the screen gave up on
      // it — can no longer become a second post with a second push.
      expect(repo.tokens, hasLength(2));
      expect(repo.tokens[0], repo.tokens[1]);
      expect(repo.texts.last, 'my corrected post');
    });
  });

  group('edit mode', () {
    Post existingPost({List<PostMedia> media = const []}) => Post(
      id: 'post-1',
      authorId: 'test-user',
      authorName: 'Me',
      createdAt: DateTime(2026, 1, 1),
      clientToken: 'post-token',
      text: 'original text',
      media: media,
    );

    testWidgets(
      'shows the edit title and Save button, prefilled with the post',
      (tester) async {
        final repo = _FakeFeedRepository();
        await tester.pumpWidget(_wrap(repo, existingPost: existingPost()));

        expect(find.text('Edit post'), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'original text'), findsOneWidget);
      },
    );

    testWidgets('saving calls updatePost, not createPost', (tester) async {
      final repo = _FakeFeedRepository();
      await tester.pumpWidget(_wrap(repo, existingPost: existingPost()));

      await tester.enterText(find.byType(TextField), 'edited text');
      await _tapSave(tester);

      expect(repo.updateCalls, 1);
      expect(repo.lastUpdatedText, 'edited text');
      expect(repo.tokens, isEmpty);
    });

    testWidgets(
      'a kept photo appears in the grid and survives to the save call',
      (tester) async {
        final repo = _FakeFeedRepository();
        final media = const PostMedia(
          id: 'm1',
          position: 0,
          mediaType: MediaType.image,
          storagePath: 'posts/test-user/post-token/m1.jpg',
          url: 'https://example.invalid/signed',
        );
        await tester.pumpWidget(
          _wrap(repo, existingPost: existingPost(media: [media])),
        );
        await tester.pump();

        await _tapSave(tester);

        expect(repo.updateCalls, 1);
        expect(repo.lastFinalMedia, hasLength(1));
        expect(repo.lastFinalMedia!.single, isA<KeptMedia>());
        expect((repo.lastFinalMedia!.single as KeptMedia).media.id, 'm1');
      },
    );

    testWidgets(
      'an editor opened offline reports it instead of throwing, and still '
      'keeps the photo on save',
      (tester) async {
        // Regression guard: _resolveExistingMediaUrls() is started unawaited
        // from initState, so before it caught anything a failed resolve
        // escaped as an unhandled async error rather than reaching the user.
        final repo = _FakeFeedRepository()..resolveThrows = true;
        // No `url`, so the composer actually has something to resolve.
        const media = PostMedia(
          id: 'm1',
          position: 0,
          mediaType: MediaType.image,
          storagePath: 'posts/test-user/post-token/m1.jpg',
        );
        await tester.pumpWidget(
          _wrap(repo, existingPost: existingPost(media: [media])),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(
          find.text('Failed to load photos. Please try again.'),
          findsOneWidget,
        );

        // An unresolved preview is a grey tile, not a dropped photo: the slot
        // still carries its PostMedia and saving sends it on unchanged.
        await _tapSave(tester);
        expect(repo.lastFinalMedia, hasLength(1));
        expect((repo.lastFinalMedia!.single as KeptMedia).media.id, 'm1');
      },
    );

    testWidgets('a failed save shows a dedicated message', (tester) async {
      final repo = _FakeFeedRepository()..createThrows = true;
      await tester.pumpWidget(_wrap(repo, existingPost: existingPost()));

      await _tapSave(tester);

      expect(
        find.text('Failed to save changes. Please try again.'),
        findsOneWidget,
      );
    });
  });

  group('visibility', () {
    testWidgets('a new post goes to all connections by default', (
      tester,
    ) async {
      final repo = _FakeFeedRepository();
      await tester.pumpWidget(_wrap(repo));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'hello');
      await _tapPublish(tester);

      expect(repo.visibilities.single, PostVisibility.connections);
    });

    testWidgets('picking favourites travels with the publish call', (
      tester,
    ) async {
      final repo = _FakeFeedRepository();
      await tester.pumpWidget(_wrap(repo));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'hello');
      await tester.tap(find.text('Favourites only'));
      await tester.pump();
      await _tapPublish(tester);

      expect(repo.visibilities.single, PostVisibility.favorites);
    });

    testWidgets('editing starts from what the post already says', (
      tester,
    ) async {
      // Saving an unrelated change must not quietly widen the audience.
      final repo = _FakeFeedRepository();
      await tester.pumpWidget(
        _wrap(
          repo,
          existingPost: Post(
            id: 'post-1',
            authorId: 'test-user',
            authorName: 'Me',
            createdAt: DateTime.utc(2026, 8, 29),
            clientToken: 'token-1',
            visibility: PostVisibility.favorites,
            text: 'old',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'new text');
      await _tapSave(tester);

      expect(repo.updatedVisibilities.single, PostVisibility.favorites);
    });

    testWidgets('an existing post can be reopened to all connections', (
      tester,
    ) async {
      final repo = _FakeFeedRepository();
      await tester.pumpWidget(
        _wrap(
          repo,
          existingPost: Post(
            id: 'post-1',
            authorId: 'test-user',
            authorName: 'Me',
            createdAt: DateTime.utc(2026, 8, 29),
            clientToken: 'token-1',
            visibility: PostVisibility.favorites,
            text: 'old',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('All connections'));
      await tester.pump();
      await _tapSave(tester);

      expect(repo.updatedVisibilities.single, PostVisibility.connections);
    });
  });
}
