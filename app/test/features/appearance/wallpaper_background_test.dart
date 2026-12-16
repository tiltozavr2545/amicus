import 'dart:convert';

import 'package:amicus/features/appearance/wallpaper_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('WallpaperBackground body shrinks when viewInsets.bottom grows', (
    tester,
  ) async {
    addTearDown(tester.view.resetViewInsets);

    final source = MemoryImage(
      base64Decode('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: WallpaperBackground(
              image: source,
              decodeViewport: MediaQuery.sizeOf(context),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );

    Future<Object> wallpaperKey() => tester
        .widget<Image>(find.byType(Image))
        .image
        .obtainKey(ImageConfiguration.empty);

    final priorKey = await wallpaperKey();

    final heightBefore = tester
        .getSize(find.byType(WallpaperBackground))
        .height;

    tester.view.viewInsets = const FakeViewPadding(bottom: 400);
    await tester.pumpAndSettle();

    final heightAfter = tester.getSize(find.byType(WallpaperBackground)).height;

    expect(await wallpaperKey(), priorKey);
    expect(heightAfter, lessThan(heightBefore));
  });
}
