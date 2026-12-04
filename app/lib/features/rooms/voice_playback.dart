import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'rooms_repository.dart';

final voicePlaybackProvider = Provider<VoicePlayback>((ref) {
  final playback = VoicePlayback();
  ref.onDispose(playback.dispose);
  return playback;
});

/// Owns the system media session. Draft playback uses a separate, local
/// player so an unsent recording never appears on the lock screen.
class VoicePlayback extends BaseAudioHandler {
  final activeId = ValueNotifier<String?>(null);
  final loading = ValueNotifier(false);
  final _playbackSpeed = ValueNotifier(1.0);
  ValueListenable<double> get playbackSpeed => _playbackSpeed;
  late final player = _createPlayer();
  AudioPlayer? _engine;
  Future<AudioHandler>? _background;
  Object? _owner;
  VoidCallback? _onError;
  Set<String>? _available;
  Future<void> _queueChange = Future.value();
  int _request = 0;
  bool _disposed = false;

  bool isActive(Object owner, String id) =>
      identical(_owner, owner) && activeId.value == id;

  bool ownsPlayback(Object owner) => identical(_owner, owner);

  AudioPlayer _createPlayer() {
    final engine = _engine = AudioPlayer(maxSkipsOnError: 1);
    engine.playerEventStream.listen((_) => _publishState(engine));
    engine.speedStream.listen((_) => _publishState(engine));
    engine.sequenceStateStream.listen((state) {
      if (_owner == null || loading.value) return;
      final item = state.currentSource?.tag as MediaItem?;
      if (item != null) {
        activeId.value = item.id;
        mediaItem.add(item);
      }
    });
    engine.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        unawaited(_resetCompleted(engine));
      }
    });
    engine.errorStream.listen((_) {
      if (!loading.value) _onError?.call();
    });
    return engine;
  }

  Future<void> _resetCompleted(AudioPlayer engine) async {
    final request = _request;
    try {
      await engine.pause();
      if (request == _request && _owner != null) {
        await engine.seek(Duration.zero);
      }
    } on PlayerInterruptedException {
      // A newer playback request replaced the completed item.
    }
  }

  void _publishState(AudioPlayer engine) {
    playbackState.add(
      PlaybackState(
        controls: _owner == null
            ? const []
            : [
                if (engine.playing) MediaControl.pause else MediaControl.play,
                MediaControl.stop,
              ],
        systemActions: _owner == null
            ? const {}
            : const {MediaAction.seek, MediaAction.setSpeed},
        processingState: _owner == null
            ? AudioProcessingState.idle
            : switch (engine.processingState) {
                ProcessingState.idle => AudioProcessingState.idle,
                ProcessingState.loading => AudioProcessingState.loading,
                ProcessingState.buffering => AudioProcessingState.buffering,
                ProcessingState.ready => AudioProcessingState.ready,
                ProcessingState.completed => AudioProcessingState.completed,
              },
        playing: _owner != null && engine.playing,
        updatePosition: engine.position,
        bufferedPosition: engine.bufferedPosition,
        speed: engine.speed,
      ),
    );
  }

  Future<void> toggle({
    required Object owner,
    required RoomMessage message,
    required List<RoomMessage> next,
    required RoomsRepository repository,
    required String title,
    required VoidCallback onError,
    Duration? position,
  }) async {
    if (isActive(owner, message.id) && !loading.value) {
      try {
        if (position != null) {
          await seek(position);
        } else if (player.playing) {
          await pause();
        } else {
          await play();
        }
      } catch (_) {
        onError();
      }
      return;
    }

    final request = ++_request;
    _owner = owner;
    _onError = onError;
    _available = null;
    activeId.value = message.id;
    loading.value = true;
    try {
      await player.stop();
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await (_background ??=
          AudioService.init(
            builder: () => this,
            config: const AudioServiceConfig(
              androidNotificationChannelId:
                  'com.github.tiltozavr2545.amicus.voice_playback',
              androidNotificationChannelName: 'Voice playback',
              androidNotificationIcon: 'drawable/ic_stat_notify',
              androidStopForegroundOnPause: false,
            ),
          ).onError((Object error, StackTrace stack) {
            _background = null;
            Error.throwWithStackTrace(error, stack);
          }));
      if (request != _request) return;
      final playlist = [message, ...next];
      final urls = await repository.resolveMediaUrls([
        for (final item in playlist) item.voice!.storagePath,
      ]);
      if (request != _request) return;
      if (!urls.containsKey(message.voice!.storagePath)) {
        throw StateError('Voice audio is unavailable');
      }
      final sources = [
        for (final item in playlist)
          if ((_available?.contains(item.id) ?? true) &&
              urls.containsKey(item.voice!.storagePath))
            AudioSource.uri(
              Uri.parse(urls[item.voice!.storagePath]!),
              tag: MediaItem(
                id: item.id,
                title: title,
                album: 'Amicus',
                duration: item.voice!.duration,
              ),
            ),
      ];
      await player.setAudioSources(sources, initialPosition: position);
      if (request != _request) return;
      mediaItem.add(sources.first.tag as MediaItem);
      loading.value = false;
      if (_available case final available?) {
        await removeUnavailable(owner, available);
      }
      if (request != _request) return;
      if (player.speed != _playbackSpeed.value) {
        await player.setSpeed(_playbackSpeed.value);
        if (request != _request) return;
      }
      await play();
    } catch (_) {
      if (request == _request) {
        await stop();
        onError();
      }
    }
  }

  /// A removal or moderation update invalidates an already prepared URL.
  Future<void> removeUnavailable(Object owner, Set<String> available) async {
    final engine = _engine;
    if (!identical(_owner, owner) || engine == null) return;
    _available = available;
    if (!available.contains(activeId.value)) {
      await stop();
      return;
    }
    if (loading.value) return;
    final request = _request;
    _queueChange = _queueChange.then((_) async {
      if (request != _request) return;
      try {
        for (var index = engine.sequence.length - 1; index >= 0; index--) {
          if (request != _request) return;
          final item =
              engine.sequence.elementAtOrNull(index)?.tag as MediaItem?;
          if (item != null && !(_available?.contains(item.id) ?? true)) {
            await engine.removeAudioSourceAt(index);
          }
        }
      } on PlayerInterruptedException {
        // The player switched sources while the update was queued.
      }
    });
    await _queueChange;
  }

  Future<void> stopFor(Object owner) async {
    if (identical(_owner, owner)) await stop();
  }

  @override
  Future<void> play() async {
    if (_owner != null) await player.play();
  }

  @override
  Future<void> pause() async => _engine?.pause();

  @override
  Future<void> seek(Duration position) async => _engine?.seek(position);

  @override
  Future<void> setSpeed(double speed) async {
    _playbackSpeed.value = speed;
    await _engine?.setSpeed(speed);
  }

  @override
  Future<void> stop() async {
    final request = ++_request;
    _owner = null;
    _onError = null;
    _available = null;
    activeId.value = null;
    loading.value = false;
    await _engine?.stop();
    if (request != _request) return;
    await _engine?.clearAudioSources();
    if (request != _request) return;
    mediaItem.add(null);
    await super.stop();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_request;
    _owner = null;
    _onError = null;
    unawaited(_engine?.dispose());
    activeId.dispose();
    loading.dispose();
    _playbackSpeed.dispose();
  }
}
