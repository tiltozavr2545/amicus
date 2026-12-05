import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';

import '../../l10n/app_localizations.dart';
import 'voice_draft_store.dart';
import 'voice_message.dart';
import 'voice_playback.dart';

String voiceTime(Duration duration) {
  final seconds = duration.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class VoiceMessagePlayer extends StatelessWidget {
  const VoiceMessagePlayer({
    super.key,
    required this.messageId,
    required this.voice,
    required this.playback,
    required this.owner,
    required this.onToggle,
    required this.onSeek,
  });

  final String messageId;
  final VoiceMessage voice;
  final VoicePlayback playback;
  final Object owner;
  final VoidCallback onToggle;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([playback.activeId, playback.loading]),
      builder: (context, _) {
        final active = playback.isActive(owner, messageId);
        final loading = active && playback.loading.value;
        final player = active && !loading ? playback.player : null;
        return SizedBox(
          width: 216,
          child: StreamBuilder<PlayerState>(
            stream: player?.playerStateStream,
            builder: (context, snapshot) {
              final state = player?.playerState;
              return Row(
                children: [
                  _PlayButton(
                    loading:
                        loading ||
                        state?.processingState == ProcessingState.buffering,
                    playing: state?.playing ?? false,
                    onPressed: onToggle,
                  ),
                  Expanded(
                    child: StreamBuilder<Duration>(
                      stream: player?.positionStream,
                      builder: (context, snapshot) {
                        final duration = player?.duration ?? voice.duration;
                        final position = player?.position ?? Duration.zero;
                        return _SeekWaveform(
                          waveform: voice.waveform,
                          position: position,
                          duration: duration,
                          onSeek: loading ? null : onSeek,
                        );
                      },
                    ),
                  ),
                  _SpeedButton(playback: playback),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _SpeedButton extends StatelessWidget {
  const _SpeedButton({required this.playback});

  final VoicePlayback playback;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = NumberFormat.decimalPattern(l10n.localeName);
    String label(double speed) => '${format.format(speed)}×';
    return ValueListenableBuilder<double>(
      valueListenable: playback.playbackSpeed,
      builder: (context, speed, _) {
        return PopupMenuButton<double>(
          tooltip: l10n.voicePlaybackSpeed,
          initialValue: speed,
          onSelected: playback.setSpeed,
          itemBuilder: (context) => [
            for (final option in [0.5, 1.0, 1.5, 2.0])
              CheckedPopupMenuItem(
                value: option,
                checked: option == speed,
                child: Text(label(option)),
              ),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Align(
              widthFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: ShapeDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  shape: StadiumBorder(
                    side: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                ),
                child: Text(label(speed), style: theme.textTheme.labelMedium),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.loading,
    required this.playing,
    required this.onPressed,
  });

  final bool loading;
  final bool playing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return IconButton(
      tooltip: playing ? l10n.voicePause : l10n.voicePlay,
      onPressed: loading ? null : onPressed,
      icon: loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
    );
  }
}

class _SeekWaveform extends StatefulWidget {
  const _SeekWaveform({
    required this.waveform,
    required this.position,
    required this.duration,
    required this.onSeek,
  });

  final List<int> waveform;
  final Duration position;
  final Duration duration;
  final ValueChanged<Duration>? onSeek;

  @override
  State<_SeekWaveform> createState() => _SeekWaveformState();
}

class _SeekWaveformState extends State<_SeekWaveform> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final max = widget.duration.inMilliseconds.clamp(
      1,
      maxVoiceDuration.inMilliseconds,
    );
    final positionMs = (_dragValue ?? widget.position.inMilliseconds).clamp(
      0,
      max,
    );
    final position = Duration(milliseconds: positionMs.round());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 30,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _WaveformPainter(
                  waveform: widget.waveform,
                  active: theme.colorScheme.primary,
                  inactive: theme.colorScheme.outlineVariant,
                  end: positionMs / max,
                ),
              ),
              SliderTheme(
                data: theme.sliderTheme.copyWith(
                  trackHeight: 0,
                  thumbColor: Colors.transparent,
                  thumbShape: SliderComponentShape.noThumb,
                  overlayShape: SliderComponentShape.noOverlay,
                  padding: EdgeInsets.zero,
                ),
                child: Slider(
                  value: positionMs.toDouble(),
                  max: max.toDouble(),
                  semanticFormatterCallback: (value) => l10n.voiceSeekPosition(
                    voiceTime(Duration(milliseconds: value.round())),
                  ),
                  onChanged: widget.onSeek == null
                      ? null
                      : (value) => setState(() => _dragValue = value),
                  onChangeEnd: (value) {
                    setState(() => _dragValue = null);
                    widget.onSeek?.call(Duration(milliseconds: value.round()));
                  },
                ),
              ),
            ],
          ),
        ),
        Text(
          positionMs == 0
              ? voiceTime(widget.duration)
              : '${voiceTime(position)} / ${voiceTime(widget.duration)}',
          style: theme.textTheme.labelSmall,
        ),
      ],
    );
  }
}

class VoiceDraftPanel extends StatelessWidget {
  const VoiceDraftPanel({
    super.key,
    required this.draft,
    required this.player,
    required this.onPlay,
    required this.onRemove,
    required this.onTrim,
    required this.onTrimEnd,
    required this.busy,
  });

  final VoiceDraft draft;
  final AudioPlayer? player;
  final VoidCallback onPlay;
  final VoidCallback onRemove;
  final ValueChanged<RangeValues> onTrim;
  final VoidCallback onTrimEnd;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final max = draft.duration.inMilliseconds.toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.voiceDeleteDraft,
            onPressed: busy ? null : onRemove,
            icon: const Icon(Icons.delete_outline),
          ),
          StreamBuilder<PlayerState>(
            stream: player?.playerStateStream,
            builder: (context, snapshot) => _PlayButton(
              loading: player?.processingState == ProcessingState.loading,
              playing: player?.playing ?? false,
              onPressed: busy ? null : onPlay,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 38,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: _WaveformPainter(
                          waveform: voiceWaveform(draft.peaks),
                          active: theme.colorScheme.primary,
                          inactive: theme.colorScheme.outlineVariant,
                          start: draft.start.inMilliseconds / max,
                          end: draft.end.inMilliseconds / max,
                        ),
                      ),
                      SliderTheme(
                        data: theme.sliderTheme.copyWith(
                          trackHeight: 0,
                          activeTrackColor: Colors.transparent,
                          inactiveTrackColor: Colors.transparent,
                        ),
                        child: RangeSlider(
                          values: RangeValues(
                            draft.start.inMilliseconds.toDouble(),
                            draft.end.inMilliseconds.toDouble(),
                          ),
                          max: max,
                          labels: RangeLabels(
                            voiceTime(draft.start),
                            voiceTime(draft.end),
                          ),
                          semanticFormatterCallback: (value) =>
                              l10n.voiceTrimAt(
                                voiceTime(
                                  Duration(milliseconds: value.round()),
                                ),
                              ),
                          onChanged: busy ? null : onTrim,
                          onChangeEnd: (_) => onTrimEnd(),
                        ),
                      ),
                    ],
                  ),
                ),
                StreamBuilder<Duration>(
                  stream: player?.positionStream,
                  builder: (context, snapshot) {
                    final selected = draft.end - draft.start;
                    final position = player?.position ?? Duration.zero;
                    return Text(
                      position == Duration.zero
                          ? voiceTime(selected)
                          : '${voiceTime(position)} / ${voiceTime(selected)}',
                      style: theme.textTheme.labelSmall,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter({
    required this.waveform,
    required this.active,
    required this.inactive,
    this.start = 0,
    required this.end,
  });

  final List<int> waveform;
  final Color active;
  final Color inactive;
  final double start;
  final double end;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    final step = size.width / waveform.length;
    paint.strokeWidth = (step * 0.55).clamp(1.0, 3.0);
    for (var index = 0; index < waveform.length; index++) {
      final fraction = (index + 0.5) / waveform.length;
      paint.color = fraction >= start && fraction <= end ? active : inactive;
      final height = 2 + waveform[index] / 15 * (size.height - 10);
      final x = size.width * fraction;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2),
        Offset(x, (size.height + height) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) =>
      oldDelegate.waveform != waveform ||
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.active != active ||
      oldDelegate.inactive != inactive;
}
