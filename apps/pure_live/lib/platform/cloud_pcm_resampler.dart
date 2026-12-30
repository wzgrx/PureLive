import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';

/// Streaming mono PCM16LE converter with a third of an input sample of delay.
final class Pcm16kTo24kResampler {
  int? _previous;
  bool _odd = false;
  TranslationEpoch? _epoch;
  int? _nextOutSampleIndex;

  /// Discards interpolation history and fractional sample position.
  void reset() {
    _previous = null;
    _odd = false;
    _epoch = null;
    _nextOutSampleIndex = null;
  }

  /// Converts complete little-endian samples, carrying odd lengths across calls.
  Uint8List resample(Uint8List input) {
    if (input.length.isOdd) throw ArgumentError('Incomplete PCM16 sample');
    final count = input.length ~/ 2;
    final output = Uint8List((count * 3 + (_odd ? 1 : 0)) ~/ 2 * 2);
    var offset = 0;
    for (var i = 0; i < input.length; i += 2) {
      final current = (input[i] | (input[i + 1] << 8)).toSigned(16);
      final previous = _previous ?? current;
      // Each pair emits positions -1/3, 1/3 and 1 relative to its first sample.
      final sum = _odd ? 2 * previous + current : previous + 2 * current;
      final mixed = (sum + sum.sign) ~/ 3;
      output[offset++] = mixed;
      output[offset++] = mixed >> 8;
      if (_odd) {
        output[offset++] = current;
        output[offset++] = current >> 8;
      }
      _previous = current;
      _odd = !_odd;
    }
    return output;
  }

  /// Retains the media timeline, starting fresh after gaps or epoch changes.
  TimedAudioFrame resampleFrame(TimedAudioFrame frame) {
    if (frame.format != AudioFormat.pcm16kMono) throw ArgumentError('Expected 16 kHz mono PCM16');
    if (frame.discontinuity || frame.epoch != _epoch) reset();
    _epoch = frame.epoch;
    final data = resample(frame.data);
    final index = _nextOutSampleIndex ?? frame.sampleIndex * 3 ~/ 2;
    _nextOutSampleIndex = index + data.length ~/ 2;
    return TimedAudioFrame(
      epoch: frame.epoch,
      sequence: frame.sequence,
      mediaStartUs: frame.mediaStartUs,
      durationUs: frame.durationUs,
      sampleIndex: index,
      anchor: frame.anchor,
      discontinuity: frame.discontinuity,
      format: AudioFormat.pcm24kMono,
      data: data,
    );
  }
}
