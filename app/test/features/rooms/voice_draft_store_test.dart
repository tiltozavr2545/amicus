import 'dart:io';

import 'package:amicus/features/rooms/voice_draft_store.dart';
import 'package:amicus/features/rooms/voice_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'restores a trimmed draft and keeps it scoped to its account and chat',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'voice-draft-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      Future<Directory> location() async => directory;
      final store = VoiceDraftStore(directory: location);
      final recording = await File(
        '${directory.path}/recording.m4a',
      ).writeAsBytes([1, 2, 3]);
      const token = '10000000-0000-4000-8000-000000000001';
      final draft = await store.create(
        user: 'alice',
        room: 'direct',
        recording: recording,
        token: token,
        duration: const Duration(seconds: 10),
        peaks: [1, 5, 15, 7],
        caption: '',
      );
      await store.save(
        'alice',
        'direct',
        draft.withEdits(
          start: const Duration(seconds: 2),
          end: const Duration(seconds: 7),
          caption: 'An update',
          replyToId: 'message',
          sendToken: 'attempt',
        ),
      );
      await recording.delete();

      final restarted = VoiceDraftStore(directory: location);
      final restored = (await restarted.load('alice', 'direct'))!;
      expect(restored.caption, 'An update');
      expect(restored.start, const Duration(seconds: 2));
      expect(restored.end, const Duration(seconds: 7));
      expect(restored.needsTrim, isTrue);
      expect(restored.waveform, hasLength(voiceWaveformBars));
      expect(restored.replyToId, 'message');
      expect(restored.sendToken, 'attempt');
      expect(await restored.source.readAsBytes(), [1, 2, 3]);
      expect(await restarted.load('bob', 'direct'), isNull);
      expect(await restarted.load('alice', 'another-chat'), isNull);

      await restarted.clear(
        user: 'alice',
        room: 'direct',
        recordingToken: token,
        sentToken: 'old-attempt',
      );
      expect(await restarted.load('alice', 'direct'), isNotNull);
      await restarted.clear(
        user: 'alice',
        room: 'direct',
        recordingToken: token,
        sentToken: 'attempt',
      );
      expect(await restarted.load('alice', 'direct'), isNull);
      expect(restored.source.existsSync(), isFalse);
    },
  );

  test('the trimmed waveform represents the selected audio only', () {
    final levels = voiceWaveform([15, 2, 4, 12], start: 0.25, end: 0.75);
    expect(levels, hasLength(voiceWaveformBars));
    expect(levels.first, 2);
    expect(levels.last, 4);
    expect(levels, everyElement(isIn([2, 4])));
    expect(decodeVoiceWaveform(encodeVoiceWaveform(levels)), levels);
  });
}
