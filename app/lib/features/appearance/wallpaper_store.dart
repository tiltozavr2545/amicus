import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

typedef WallpaperSlot = ({String userId, String? roomId});

/// Keeps the selected photo in application support, outside the picker cache.
class WallpaperStore {
  WallpaperStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  Future<void> _tail = Future.value();

  Future<T> _serial<T>(Future<T> Function() work) {
    final operation = _tail.then((_) => work());
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  Future<Directory> _folder(WallpaperSlot slot) async {
    final user = await _accountFolder(slot.userId);
    final location = slot.roomId == null
        ? 'feed'
        : 'room-${Uri.encodeComponent(slot.roomId!)}';
    return Directory('${user.path}/$location');
  }

  Future<Directory> _accountFolder(String userId) async => Directory(
    '${(await _directory()).path}/wallpapers/${Uri.encodeComponent(userId)}',
  );

  Future<void> clearAccount(String userId) => _serial(() async {
    final folder = await _accountFolder(userId);
    if (folder.existsSync()) await folder.delete(recursive: true);
  });

  Future<File?> read(WallpaperSlot slot) => _serial(() async {
    final folder = await _folder(slot);
    final selection = File('${folder.path}/current');
    if (!selection.existsSync()) return null;
    final name = await selection.readAsString();
    if (!RegExp(r'^[0-9a-f-]{36}[.]png$').hasMatch(name)) return null;
    final image = File('${folder.path}/$name');
    return image.existsSync() ? image : null;
  });

  Future<void> save(WallpaperSlot slot, Uint8List? bytes) => _serial(() async {
    final folder = await _folder(slot);
    final selection = File('${folder.path}/current');
    String? selectedName;
    if (bytes == null) {
      if (selection.existsSync()) await selection.delete();
    } else {
      await folder.create(recursive: true);
      // Immutable filenames keep decoded image caches from returning the old
      // photo. Publishing the pointer last preserves the previous selection
      // if writing the new file is interrupted.
      selectedName = '${const Uuid().v4()}.png';
      final image = File('${folder.path}/$selectedName');
      await image.writeAsBytes(bytes, flush: true);
      final staging = File('${folder.path}/current.tmp');
      await staging.writeAsString(selectedName, flush: true);
      await staging.rename(selection.path);
    }
    try {
      if (folder.existsSync()) {
        await for (final entry in folder.list()) {
          if (entry is File &&
              entry.path != selection.path &&
              entry.uri.pathSegments.last != selectedName) {
            await entry.delete();
          }
        }
      }
    } on FileSystemException {
      // The new selection is committed. A later write can clean up old files.
    }
  });
}

final wallpaperStoreProvider = Provider<WallpaperStore>((ref) {
  return WallpaperStore();
});

final localWallpaperProvider = FutureProvider.autoDispose
    .family<File?, WallpaperSlot>(
      (ref, slot) => ref.watch(wallpaperStoreProvider).read(slot),
      retry: (_, _) => null,
    );
