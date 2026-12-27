import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Resolved on-disk paths of a 4-file streaming Zipformer ONNX bundle.
@immutable
final class ZipformerBundlePaths {
  /// Creates bundle paths.
  const new({
    required this.modelId,
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
  });

  /// Catalog model identifier (`streaming-zipformer-en-20m` or `streaming-zipformer-int8`).
  final String modelId;

  /// Encoder `.onnx` absolute path.
  final String encoder;

  /// Decoder `.onnx` absolute path.
  final String decoder;

  /// Joiner `.onnx` absolute path.
  final String joiner;

  /// Token vocabulary `tokens.txt` absolute path.
  final String tokens;
}

/// Real on-device 100% offline streaming ASR [SpeechProvider] powered by
/// `sherpa_onnx` (`OnlineRecognizer`, strictly <= 2 threads in a dedicated
/// background [Isolate]) + Android hardware `MediaCodec` ADTS AAC decoder.
final class SherpaOnnxOfflineSpeechProvider implements SpeechProvider {
  /// Creates an offline streaming speech provider bound to [bundle].
  const new({required this.bundle, this.latencyProfileProvider, this.onAsrDecodeTiming});

  /// Read once per session so the worker receives only primitive settings.
  final TranslationLatencyProfile Function()? latencyProfileProvider;

  /// Duration of each chunk's Zipformer decode loop in milliseconds.
  final void Function(int decodeMs)? onAsrDecodeTiming;

  /// Verified 4-file Zipformer bundle on device storage.
  final ZipformerBundlePaths bundle;

  static const MethodChannel _aacChannel = MethodChannel('pure_live/aac_pcm_decoder');

  @override
  String get id => 'offline_${bundle.modelId}';

  @override
  String get displayName => '本机离线流式语音 (${bundle.modelId})';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  SpeechCapabilities get capabilities => const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr},
    acceptedFormats: [
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 1),
      AudioFormat.pcm16kMono,
    ],
    supportsInterim: true,
    supportsNativeFinal: true,
    // Native endpointing needs silence beyond the default 900 ms PCM gate.
    requiresContinuousAudio: true,
    silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
  );

  @override
  Future<ProviderHealthResult> testConnection() async =>
      ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1, message: '本机离线流式语音就绪 (${bundle.modelId})');

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    final session = _SherpaOfflineSpeechSession(
      bundle: bundle,
      aacChannel: _aacChannel,
      request: request,
      profile: latencyProfileProvider?.call() ?? TranslationLatencyProfile.ultraLow,
      onAsrDecodeTiming: onAsrDecodeTiming,
    );
    await session.start();
    return session;
  }
}

final class _SherpaOfflineSpeechSession implements SpeechSession {
  new({
    required this.bundle,
    required this.aacChannel,
    required this.request,
    required this.profile,
    required this.onAsrDecodeTiming,
  });

  final TranslationLatencyProfile profile;
  final void Function(int decodeMs)? onAsrDecodeTiming;

  final ZipformerBundlePaths bundle;
  final MethodChannel aacChannel;
  final SpeechRequest request;

  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>.broadcast();
  ReceivePort? _receivePort;
  SendPort? _workerPort;
  Isolate? _isolate;
  bool _closed = false;
  bool _aacOpened = false;
  int _utteranceSeq = 0;
  int _revision = 0;
  String _lastText = '';
  MediaTimeUs? _utteranceStart;

  @override
  Stream<SpeechEvent> get events => _events.stream;

  Future<void> start() async {
    final rx = ReceivePort();
    _receivePort = rx;
    final ready = Completer<SendPort>();

    rx.listen((msg) {
      if (msg is SendPort) {
        if (!ready.isCompleted) ready.complete(msg);
        return;
      }
      if (_closed || _events.isClosed) return;
      if (msg is Map) {
        final kind = msg['type'] as String?;
        if (kind == 'metric') {
          if (!(request.cancelToken?.isCancelled ?? false)) onAsrDecodeTiming?.call(msg['decodeMs']! as int);
          return;
        }
        if (kind == 'error') {
          _events.add(
            SpeechFailure(TranslationError(TranslationErrorKind.protocol, (msg['message'] as String?) ?? '离线语音引擎异常')),
          );
          return;
        }
        final text = ((msg['text'] as String?) ?? '').trim();
        final isFinal = msg['isFinal'] == true;
        final tsUs = (msg['tsUs'] as int?) ?? 0;
        if (text.isEmpty) return;
        if (!isFinal && text == _lastText) return;
        _lastText = text;
        final uttId = 'offline-utt-$_utteranceSeq';
        _utteranceStart ??= MediaTimeUs(tsUs);
        if (isFinal) {
          _events.add(
            SpeechFinal(
              utteranceId: uttId,
              text: text,
              startUs: _utteranceStart,
              endUs: MediaTimeUs(tsUs),
              detectedLanguage: bundle.modelId.contains('en-20m') ? 'en' : 'auto',
            ),
          );
          _utteranceSeq++;
          _revision = 0;
          _lastText = '';
          _utteranceStart = null;
        } else {
          _revision++;
          _events.add(
            SpeechPartial(
              utteranceId: uttId,
              revision: _revision,
              text: text,
              startUs: _utteranceStart,
              endUs: MediaTimeUs(tsUs),
            ),
          );
        }
      }
    });

    final (silence, utterance) = switch (profile) {
      TranslationLatencyProfile.ultraLow => (0.55, 10.0),
      TranslationLatencyProfile.balanced => (0.90, 14.0),
      TranslationLatencyProfile.accurate => (1.35, 20.0),
    };
    _isolate = await Isolate.spawn(_sherpaWorkerEntry, {
      'rule2MinTrailingSilence': silence,
      'rule3MinUtteranceLength': utterance,
      'threads': request.maxThreads.clamp(1, 2),
      'replyPort': rx.sendPort,
      'encoder': bundle.encoder,
      'decoder': bundle.decoder,
      'joiner': bundle.joiner,
      'tokens': bundle.tokens,
    });
    _workerPort = await ready.future.timeout(const Duration(seconds: 12));
  }

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed || _workerPort == null || frame.data.isEmpty) return;
    Uint8List floatBytes;
    if (frame.format.encoding == AudioEncoding.aac) {
      if (defaultTargetPlatform != TargetPlatform.android) return;
      try {
        if (!_aacOpened) {
          await aacChannel.invokeMethod<bool>('open', {
            'sampleRate': frame.format.sampleRate,
            'channels': frame.format.channels,
          });
          _aacOpened = true;
        }
        final decoded = await aacChannel.invokeMethod<Uint8List>('decode', {'bytes': frame.data});
        if (decoded == null || decoded.lengthInBytes < 4) return;
        floatBytes = decoded;
      } on Object {
        return;
      }
    } else if (frame.format.encoding == AudioEncoding.pcmS16le) {
      final bd = ByteData.sublistView(frame.data);
      final count = frame.data.lengthInBytes ~/ 2;
      final floats = Float32List(count);
      for (var i = 0; i < count; i++) {
        floats[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
      }
      floatBytes = floats.buffer.asUint8List();
    } else {
      return;
    }

    if (_closed) return;
    _workerPort?.send({
      'cmd': 'audio',
      'pcm': TransferableTypedData.fromList([floatBytes]),
      'tsUs': frame.mediaStartUs.us,
    });
  }

  @override
  Future<void> finishInput() async {
    if (_closed) return;
    _workerPort?.send({'cmd': 'flush'});
  }

  @override
  Future<void> cancel() async {
    if (_closed) return;
    _closed = true;
    _workerPort?.send({'cmd': 'close'});
    _workerPort = null;
    if (_aacOpened && defaultTargetPlatform == TargetPlatform.android) {
      _aacOpened = false;
      try {
        await aacChannel.invokeMethod<Object?>('close');
      } on Object {
        // Ignore teardown error.
      }
    }
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill();
    _isolate = null;
    if (!_events.isClosed) await _events.close();
  }
}

void _sherpaWorkerEntry(Map<String, Object?> init) {
  final reply = init['replyPort']! as SendPort;
  final rx = ReceivePort();
  sherpa.OnlineRecognizer? recognizer;
  sherpa.OnlineStream? stream;
  var lastTsUs = 0;

  try {
    sherpa.initBindings();
    final cfg = sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: init['encoder']! as String,
          decoder: init['decoder']! as String,
          joiner: init['joiner']! as String,
        ),
        tokens: init['tokens']! as String,
        numThreads: init['threads']! as int,
        modelType: 'zipformer',
      ),
      // Leave the unconditional silence rule at 2.4 s so it cannot preempt rule 2.
      rule2MinTrailingSilence: init['rule2MinTrailingSilence']! as double,
      rule3MinUtteranceLength: init['rule3MinUtteranceLength']! as double,
    );
    recognizer = sherpa.OnlineRecognizer(cfg);
    stream = recognizer.createStream();
  } on Object catch (e) {
    reply
      ..send({'type': 'error', 'message': '离线语音引擎初始化失败：$e'})
      ..send(rx.sendPort);
    rx.close();
    return;
  }

  reply.send(rx.sendPort);

  rx.listen((msg) {
    if (msg is! Map) return;
    final cmd = msg['cmd'] as String?;
    if (cmd == 'close') {
      stream?.free();
      recognizer?.free();
      rx.close();
      return;
    }
    final rec = recognizer;
    final st = stream;
    if (rec == null || st == null) return;

    if (cmd == 'flush') {
      final tail = Float32List(4800);
      st.acceptWaveform(samples: tail, sampleRate: 16000);
      while (rec.isReady(st)) {
        rec.decode(st);
      }
      final text = rec.getResult(st).text.trim();
      if (text.isNotEmpty) {
        reply.send({'type': 'result', 'text': text, 'isFinal': true, 'tsUs': lastTsUs});
      }
      rec.reset(st);
      return;
    }

    if (cmd == 'audio') {
      final ttd = msg['pcm']! as TransferableTypedData;
      lastTsUs = (msg['tsUs'] as int?) ?? lastTsUs;
      final byteBuf = ttd.materialize();
      final floatCount = byteBuf.lengthInBytes ~/ 4;
      if (floatCount <= 0) return;
      final samples = byteBuf.asFloat32List(0, floatCount);
      st.acceptWaveform(samples: samples, sampleRate: 16000);
      final stopwatch = Stopwatch()..start();
      while (rec.isReady(st)) {
        rec.decode(st);
      }
      stopwatch.stop();
      reply.send({'type': 'metric', 'decodeMs': stopwatch.elapsedMilliseconds});
      final text = rec.getResult(st).text.trim();
      final endpoint = rec.isEndpoint(st);
      if (text.isNotEmpty) {
        reply.send({'type': 'result', 'text': text, 'isFinal': endpoint, 'tsUs': lastTsUs});
      }
      if (endpoint) {
        rec.reset(st);
      }
    }
  });
}
