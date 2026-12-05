import 'dart:io';
import 'dart:typed_data';

import 'package:amicus/features/appearance/wallpaper_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wallpapers persist independently by account and room', () async {
    final directory = await Directory.systemTemp.createTemp('wallpapers-test-');
    addTearDown(() => directory.delete(recursive: true));
    final store = WallpaperStore(directory: () async => directory);
    final reopened = WallpaperStore(directory: () async => directory);
    const feed = (userId: 'me', roomId: null);
    const room = (userId: 'me', roomId: 'room-1');
    const otherMember = (userId: 'other', roomId: 'room-1');

    await store.save(feed, Uint8List.fromList([1]));
    await store.save(room, Uint8List.fromList([2]));
    final old = (await reopened.read(room))!;
    await Future.wait([
      store.save(room, Uint8List.fromList([3])),
      store.save(room, Uint8List.fromList([4])),
    ]);
    final latest = (await reopened.read(room))!;
    expect(latest.path, isNot(old.path));
    expect(await latest.readAsBytes(), [4]);
    expect(old.existsSync(), isFalse);
    expect(await (await reopened.read(feed))!.readAsBytes(), [1]);
    expect(await reopened.read(otherMember), isNull);

    await store.save(room, null);
    expect(await reopened.read(room), isNull);
    expect(await reopened.read(feed), isNotNull);
    await store.clearAccount('me');
    expect(await reopened.read(feed), isNull);
  });
}
