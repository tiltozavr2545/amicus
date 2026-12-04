const minVoiceDuration = Duration(milliseconds: 250);
const maxVoiceDuration = Duration(minutes: 5);
const voiceWaveformBars = 48;

class VoiceMessage {
  const VoiceMessage({
    required this.storagePath,
    required this.duration,
    required this.waveform,
  });

  final String storagePath;
  final Duration duration;
  final List<int> waveform;

  static VoiceMessage? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final path = value['storage_path'];
    final duration = value['duration_ms'];
    final waveform = decodeVoiceWaveform(value['waveform']);
    if (path is! String || duration is! int || waveform == null) return null;
    return VoiceMessage(
      storagePath: path,
      duration: Duration(milliseconds: duration),
      waveform: waveform,
    );
  }

  Map<String, dynamic> toJson() => {
    'storage_path': storagePath,
    'duration_ms': duration.inMilliseconds,
    'waveform': encodeVoiceWaveform(waveform),
  };
}

String encodeVoiceWaveform(List<int> levels) =>
    levels.map((level) => level.toRadixString(16)).join();

List<int>? decodeVoiceWaveform(Object? value) {
  if (value is! String || !RegExp(r'^[0-9a-f]{48}$').hasMatch(value)) {
    return null;
  }
  return [for (final digit in value.split('')) int.parse(digit, radix: 16)];
}

/// Keeps the strongest peak represented by each bar. A short selection may
/// overlap one input bar more than once, which keeps the preview continuous.
List<int> voiceWaveform(List<int> peaks, {double start = 0, double end = 1}) {
  if (peaks.isEmpty) return List.filled(voiceWaveformBars, 0);
  return List.generate(voiceWaveformBars, (index) {
    final width = (end - start) / voiceWaveformBars;
    final first = ((start + index * width) * peaks.length).floor().clamp(
      0,
      peaks.length - 1,
    );
    final last = ((start + (index + 1) * width) * peaks.length).ceil().clamp(
      first + 1,
      peaks.length,
    );
    var peak = 0;
    for (var sample = first; sample < last; sample++) {
      if (peaks[sample] > peak) peak = peaks[sample];
    }
    return peak;
  }, growable: false);
}
