import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:astra_ort/astra_ort.dart' show loadOrtApi;
import 'package:dart_sentencepiece_tokenizer/dart_sentencepiece_tokenizer.dart'
    show SentencePieceTokenizer;
import 'package:ffi/ffi.dart';
import 'package:onnxruntime_core/native.dart' as ort;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

part 'marian.dart';
part 'marian_ort.dart';

void Function(List<Object>)? get textWorker => _runMarian;

void Function(List<Object>)? get speechWorker => _run;

typedef _Result = (int, int, int, int, String, bool);

/// Own all native handles in one isolate. Each invocation handles exactly one
/// lease, and the caller waits for each block before sending the next.
void _run(List<Object> init) async {
  final output = init[0] as SendPort;
  final paths = init[1] as Map<String, String>;
  final strict = init[2] as bool;
  final trial = init[3] as bool;
  final input = ReceivePort();
  sherpa.VoiceActivityDetector? vad;
  sherpa.OnlineRecognizer? asr;
  _Pipeline? pipeline;
  try {
    sherpa.initBindings();
    final silero = paths['silero_vad.onnx'];
    if (silero != null) {
      vad = sherpa.VoiceActivityDetector(
        config: sherpa.VadModelConfig(
          sileroVad: sherpa.SileroVadModelConfig(
            model: silero,
            threshold: strict ? .65 : .5,
            minSpeechDuration: strict ? .24 : .16,
            minSilenceDuration: .40,
            maxSpeechDuration: 10,
            windowSize: 512,
          ),
          sampleRate: 16000, numThreads: 1, debug: false,
        ),
        bufferSizeInSeconds: 16,
      );
      vad.acceptWaveform(Float32List(1024));
      vad.reset();
    }
    if (paths.containsKey('encoder.onnx')) {
      asr = sherpa.OnlineRecognizer(sherpa.OnlineRecognizerConfig(
        model: sherpa.OnlineModelConfig(
          transducer: sherpa.OnlineTransducerModelConfig(
            encoder: paths['encoder.onnx']!,
            decoder: paths['decoder.onnx']!,
            joiner: paths['joiner.onnx']!,
          ),
          tokens: paths['tokens.txt']!,
          numThreads: 1,
          debug: false,
        ),
        enableEndpoint: false,
      ));
      // A successful constructor alone does not verify the graph can run.
      final probe = asr.createStream();
      try {
        probe.acceptWaveform(samples: Float32List(16000), sampleRate: 16000);
        probe.inputFinished();
        if (!asr.isReady(probe)) throw StateError('No ASR window');
        while (asr.isReady(probe)) {
          asr.decode(probe);
        }
        asr.getResult(probe);
      } finally {
        probe.free();
      }
    }
    if (vad == null && asr == null) throw StateError('Empty trial');
    if (!trial) pipeline = _Pipeline(vad!, asr!, init[4] as bool);
    output.send(input.sendPort);
    await for (final message in input) {
      if (message == null) break;
      final work = Stopwatch()..start();
      final rows = <_Result>[];
      if (message == 'finish') {
        pipeline!.finish(rows);
      } else {
        final (audio, startUs, discontinuity, preview) =
            message as (TransferableTypedData, int, bool, bool);
        final active = pipeline!;
        active.allowPreview = preview;
        active.send(audio.materialize().asByteData(), startUs, discontinuity, rows);
      }
      output.send((rows, work.elapsedMicroseconds));
    }
  } catch (_) {
    output.send('error');
  } finally {
    input.close();
    pipeline?.dispose();
    asr?.free();
    vad?.free();
  }
}

final class _Pipeline {
  _Pipeline(this.vad, this.asr, this.recording);

  final sherpa.VoiceActivityDetector vad;
  final sherpa.OnlineRecognizer asr;
  final bool recording;
  bool allowPreview = true;
  static const _window = 512;
  final _history = Queue<Float32List>();
  Float32List _buffer = Float32List(_window);
  sherpa.OnlineStream? _stream;
  int? _origin;
  int _total = 0, _filled = 0, _streamStart = 0, _utterance = 0;
  int _revision = 0, _lastPreview = 0;
  String _preview = '';

  int _time(int sample) => _origin! + (sample * 1000000 ~/ 16000);

  void send(ByteData audio, int startUs, bool discontinuity, List<_Result> out) {
    if (discontinuity) {
      _reset();
    } else if (_origin != null && (startUs - _time(_total)).abs() > 40000) {
      finish(out);
    }
    for (var pos = 0; pos < audio.lengthInBytes; pos += 2) {
      _buffer[_filled++] = audio.getInt16(pos, Endian.little) / 32768;
      _origin ??= startUs + (pos * 1000000 ~/ 32000);
      ++_total;
      if (_filled == _window) _process(out);
    }
  }

  void _process(List<_Result> out) {
    final block = _buffer;
    final first = _total - _filled;
    _buffer = Float32List(_window);
    _filled = 0;
    vad.acceptWaveform(block);
    if (_stream == null) {
      // Silero reports the onset after multiple windows. Preserve up to
      // 320 ms before detection to retain the first consonant.
      _history.addLast(block);
      if (_history.length > 10) _history.removeFirst();
      if (vad.isDetected()) {
        _begin(first - (_history.length - 1) * _window);
        for (final previous in _history) {
          _feed(previous);
        }
        _history.clear();
      }
    } else {
      _feed(block);
    }
    _drain(out);
    final stream = _stream;
    if (stream == null) return;
    if (_total - _streamStart >= 12 * 16000) {
      // Bound a continuous speech run even if VAD never finds a gap.
      finish(out);
    } else if (!recording && allowPreview && _total - _lastPreview >= 3200) {
      _lastPreview = _total;
      final text = asr.getResult(stream).text.trim();
      if (text.isNotEmpty && text != _preview) {
        _preview = text;
        out.add((_utterance, ++_revision, _time(_streamStart), _time(_total), text, false));
      }
    }
  }

  void _begin(int first) {
    _stream = asr.createStream();
    _streamStart = first;
    _lastPreview = first;
    _utterance++;
    _revision = 0;
    _preview = '';
  }

  void _feed(Float32List samples) {
    final stream = _stream!;
    stream.acceptWaveform(samples: samples, sampleRate: 16000);
    while (asr.isReady(stream)) {
      asr.decode(stream);
    }
  }

  void _drain(List<_Result> out) {
    while (!vad.isEmpty()) {
      final segment = vad.front();
      vad.pop();
      if (segment.samples.isEmpty) continue;
      if (_stream == null) {
        _begin(segment.start);
        _feed(segment.samples);
      }
      _complete(segment.start, segment.start + segment.samples.length, out);
      _history.clear();
    }
  }

  void _complete(int first, int end, List<_Result> out) {
    final stream = _stream!;
    try {
      // Supply right context for the final encoder chunk. The silence used
      // for padding must not extend the subtitle beyond the media clock.
      _feed(Float32List(6400));
      stream.inputFinished();
      while (asr.isReady(stream)) {
        asr.decode(stream);
      }
      final text = asr.getResult(stream).text.trim();
      final stop = math.min(end, _total);
      if (text.isNotEmpty && stop > first) {
        out.add((_utterance, ++_revision, _time(first), _time(stop), text, true));
      }
    } finally {
      _stream = null;
      stream.free();
    }
  }

  void finish(List<_Result> out) {
    if (_origin == null) return;
    if (_filled != 0) _process(out);
    if (_origin == null) return;
    vad.flush();
    _drain(out);
    if (_stream != null) _complete(_streamStart, _total, out);
    _reset();
  }

  void _reset() {
    dispose();
    vad.reset();
    _history.clear();
    _origin = null;
    _filled = _total = 0;
    _buffer = Float32List(_window);
  }

  void dispose() {
    _stream?.free();
    _stream = null;
  }
}
