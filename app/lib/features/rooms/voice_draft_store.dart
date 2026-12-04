import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'voice_message.dart';

class VoiceDraft {
  const VoiceDraft({
    required this.source,
    required this.recordingToken,
    required this.duration,
    required this.peaks,
    required this.start,
    required this.end,
    this.caption = '',
    this.replyToId,
    this.sendToken,
  });

  final File source;
  final String recordingToken;
  final Duration duration;
  final List<int> peaks;
  final Duration start;
  final Duration end;
  final String caption;
  final String? replyToId;
  final String? sendToken;

  bool get needsTrim => start > Duration.zero || end < duration;

  List<int> get waveform => voiceWaveform(
    peaks,
    start: start.inMilliseconds / duration.inMilliseconds,
    end: end.inMilliseconds / duration.inMilliseconds,
  );

  VoiceDraft withEdits({
    required Duration start,
    required Duration end,
    required String caption,
    String? replyToId,
    String? sendToken,
  }) => VoiceDraft(
    source: source,
    recordingToken: recordingToken,
    duration: duration,
    peaks: peaks,
    start: start,
    end: end,
    caption: caption,
    replyToId: replyToId,
    sendToken: sendToken,
  );
}

/// Stores one draft per account and room. Only metadata changes when the user
/// adjusts the selection or caption. The original recording stays untouched.
class VoiceDraftStore {
  VoiceDraftStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  Future<void> _pending = Future.value();

  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _pending.then((_) => work());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<Directory> _folder(String user, String room) async => Directory(
    '${(await _directory()).path}/voice_drafts/'
    '${Uri.encodeComponent(user)}/${Uri.encodeComponent(room)}',
  );

  Future<VoiceDraft?> load(String user, String room) =>
      _serial(() async => _read(await _folder(user, room)));

  Future<VoiceDraft?> _read(Directory folder) async {
    final metadata = File('${folder.path}/draft.json');
    if (!metadata.existsSync()) return null;

    final data =
        jsonDecode(await metadata.readAsString()) as Map<String, dynamic>;
    final token = data['recording_token'] as String;
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(token)) return null;
    final source = File('${folder.path}/$token.m4a');
    if (!source.existsSync()) return null;
    return VoiceDraft(
      source: source,
      recordingToken: token,
      duration: Duration(milliseconds: data['duration_ms'] as int),
      peaks: [
        for (final digit in (data['peaks'] as String).split(''))
          int.parse(digit, radix: 16),
      ],
      start: Duration(milliseconds: data['start_ms'] as int),
      end: Duration(milliseconds: data['end_ms'] as int),
      caption: data['caption'] as String,
      replyToId: data['reply_to_id'] as String?,
      sendToken: data['send_token'] as String?,
    );
  }

  Future<VoiceDraft> create({
    required String user,
    required String room,
    required File recording,
    required String token,
    required Duration duration,
    required List<int> peaks,
    required String caption,
    String? replyToId,
  }) => _serial(() async {
    final folder = await _folder(user, room);
    await folder.create(recursive: true);
    final original = await recording.copy('${folder.path}/$token.m4a');
    final draft = VoiceDraft(
      source: original,
      recordingToken: token,
      duration: duration,
      peaks: peaks,
      start: Duration.zero,
      end: duration > maxVoiceDuration ? maxVoiceDuration : duration,
      caption: caption,
      replyToId: replyToId,
    );
    await _write(folder, draft);
    await for (final item in folder.list()) {
      if (item is File &&
          item.path.endsWith('.m4a') &&
          item.path != original.path) {
        await item.delete();
      }
    }
    return draft;
  });

  Future<void> save(String user, String room, VoiceDraft draft) =>
      _serial(() async {
        final folder = await _folder(user, room);
        if ((await _read(folder))?.recordingToken == draft.recordingToken) {
          await _write(folder, draft);
        }
      });

  Future<void> _write(Directory folder, VoiceDraft draft) async {
    final staging = File('${folder.path}/draft.tmp');
    await staging.writeAsString(
      jsonEncode({
        'recording_token': draft.recordingToken,
        'duration_ms': draft.duration.inMilliseconds,
        'peaks': encodeVoiceWaveform(draft.peaks),
        'start_ms': draft.start.inMilliseconds,
        'end_ms': draft.end.inMilliseconds,
        'caption': draft.caption,
        'reply_to_id': draft.replyToId,
        'send_token': draft.sendToken,
      }),
      flush: true,
    );
    await staging.rename('${folder.path}/draft.json');
  }

  Future<void> clear({
    required String user,
    required String room,
    required String recordingToken,
    String? sentToken,
  }) => _serial(() async {
    final folder = await _folder(user, room);
    final draft = await _read(folder);
    if (draft?.recordingToken != recordingToken ||
        (sentToken != null && draft?.sendToken != sentToken)) {
      return;
    }
    await folder.delete(recursive: true);
  });

  Future<void> clearAccount(String user) => _serial(() async {
    final path = (await _directory()).path;
    final folder = Directory('$path/voice_drafts/${Uri.encodeComponent(user)}');
    if (folder.existsSync()) await folder.delete(recursive: true);
  });
}

final voiceDraftStoreProvider = Provider<VoiceDraftStore>(
  (ref) => VoiceDraftStore(),
);
