import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Pull-based decoding of a selected local recording. Native readers never
/// receive URLs or credentials. The next chunk waits for the speech sender.
final class RecordingPcmReader {
  RecordingPcmReader({MethodChannel channel = const MethodChannel('astra/recording-pcm')})
      : _channel = channel;

  static int _serial = 0;
  final int _id = ++_serial;
  final MethodChannel _channel;
  bool _opened = false;
  Future<void>? _closing;

  Stream<Uint8List> read(File file, int offsetUs, {int rate = 16000}) =>
      _read('open', {'path': file.absolute.path, 'offset': offsetUs}, offsetUs, rate);

  Stream<Uint8List> readFragment(Uint8List bytes, String ext, int rate) =>
      _read('fragment', {'bytes': bytes, 'ext': ext}, 0, rate);

  Stream<Uint8List> _read(String method, Map<String, Object> params,
      int offsetUs, int rate) async* {
    if (_opened || _closing != null) throw StateError('Recording reader closed');
    if (offsetUs < 0 || (rate != 16000 && rate != 24000)) {
      throw ArgumentError('Unsupported recording PCM request');
    }
    _opened = true;
    final converter = RecordingMonoConverter(offsetUs: offsetUs, rate: rate);
    try {
      await _channel.invokeMethod<void>(method, {
        'id': _id, ...params,
      }).timeout(const Duration(seconds: 12));
      while (_closing == null) {
        final packet = await _channel.invokeListMethod<Object?>(
          'read', {'id': _id},
        ).timeout(const Duration(seconds: 8));
        if (_closing != null) return;
        if (packet == null) break;
        if (packet case [final int pts, final int hz, final int channels, final Uint8List data]) {
          final mono = converter.convert(pts, hz, channels, data);
          if (mono.isNotEmpty) yield mono;
        } else {
          throw const FormatException('Invalid recording audio packet');
        }
      }
      if (_closing == null && converter.samples == 0) {
        throw const FormatException('No recording audio at this offset');
      }
    } finally {
      await close();
    }
  }

  Future<void> close() => _closing ??= _release();

  Future<void> _release() async {
    if (!_opened) return;
    try {
      await _channel.invokeMethod<void>('close', {'id': _id})
          .timeout(const Duration(seconds: 3));
    } on PlatformException {
      // Native read failures already release the decoder.
    } on TimeoutException {
      // A timed-out worker still processes the ordered close command.
    } on MissingPluginException {
      // Preserve the original unsupported-platform error.
    }
  }
}

/// Convert interleaved S16LE to mono with a fractional sample clock. Match
/// the requested position even when the codec seeks to a preceding keyframe.
final class RecordingMonoConverter {
  RecordingMonoConverter({required this.offsetUs, required this.rate});
  final int offsetUs;
  final int rate;
  int samples = 0;
  int _hz = 0;
  int _weight = 0;
  double _sum = 0;

  Uint8List convert(int pts, int hz, int channels, Uint8List data) {
    final stride = channels * 2;
    if (channels < 1 || channels > 8 || hz < 8000 || hz > 192000 ||
        data.isEmpty || data.length > 1048576 || data.length % stride != 0) {
      throw const FormatException('Unsupported decoded audio');
    }
    final expected = offsetUs + samples * 1000000 ~/ rate;
    final delta = pts - expected;
    final frames = data.length ~/ stride;
    if (delta > 2000000) throw const FormatException('Discontinuous recording');
    final trim = delta < -(samples == 0 ? 0 : 2000)
        ? (-delta * hz + 999999) ~/ 1000000 : 0;
    if (trim >= frames) return Uint8List(0);
    final pad = delta > 2000 ? delta * rate ~/ 1000000 : 0;
    if (pad > 0 || trim > 0 || _hz != hz) {
      _hz = hz;
      _weight = 0;
      _sum = 0;
    }
    final output = Int16List(pad + ((frames - trim) * rate + _weight) ~/ hz);
    var cursor = pad;
    final input = ByteData.sublistView(data);
    for (var i = trim * stride; i < data.length; i += stride) {
      var sum = 0;
      for (var c = 0; c < channels; c++) {
        sum += input.getInt16(i + c * 2, Endian.little);
      }
      final average = sum / channels;
      var left = rate;
      while (left > 0) {
        final count = left < hz - _weight ? left : hz - _weight;
        _weight += count;
        left -= count;
        _sum += average * count;
        if (_weight == hz) {
          output[cursor++] = (_sum / hz).round();
          _sum = 0;
          _weight = 0;
        }
      }
    }
    samples += cursor;
    return Uint8List.view(output.buffer, 0, cursor * 2);
  }
}
