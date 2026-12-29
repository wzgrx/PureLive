import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/asr_isolate_pool.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as s;

const _clause = '今天我们一起看看这场精彩的比赛接下来会发生什么。';

final class _Stream extends Fake implements s.OnlineStream {
  static int finalizedFrees = 0;
  final int generation = finalizedFrees;
  int samplesFed = 0;
  bool ready = false;
  bool finished = false;
  String text = '';
  @override
  void inputFinished() => finished = true;

  @override
  void acceptWaveform({required Float32List samples, required int sampleRate}) {
    samplesFed += samples.length;
    ready = samplesFed >= 7680;
  }

  @override
  void free() {
    if (finished) finalizedFrees++;
  }
}

final class _Recognizer extends Fake implements s.OnlineRecognizer {
  @override
  _Stream createStream({String hotwords = ''}) => _Stream();
  @override
  bool isReady(covariant _Stream stream) => stream.ready;
  @override
  void decode(covariant _Stream stream) {
    stream.ready = false;
    stream.text = stream.finished && stream.samplesFed >= 2560 + 12800 ? '$_clause 下半场' : _clause;
    if (stream.generation > 0) stream.text = 'stream ${stream.generation} samples ${stream.samplesFed}';
  }

  @override
  bool isEndpoint(covariant _Stream stream) => stream.samplesFed == 7680;
  @override
  void reset(covariant _Stream stream) {
    stream
      ..samplesFed = 0
      ..finished = false
      ..text = '';
  }

  @override
  void free() {}
  @override
  s.OnlineRecognizerResult getResult(covariant _Stream stream) =>
      s.OnlineRecognizerResult(text: stream.text, tokens: const [], timestamps: const []);
}

s.OnlineRecognizer _factory(s.OnlineRecognizerConfig config) {
  final expected = config.model.modelType == 'zipformer' ? ('modified_beam_search', 4) : ('greedy_search', 1);
  if ((config.decodingMethod, config.maxActivePaths) != expected) throw StateError('Expected $expected');
  return _Recognizer();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/priming');
  const id = 'x-asr-480ms-zh-en-punct-int8';
  Future<SpeechSession> open(String type) => SherpaOnnxOfflineSpeechProvider(
    bundle: ZipformerBundlePaths(modelId: id, modelType: type, encoder: '', decoder: '', joiner: '', tokens: ''),
    recognizerFactoryOverride: _factory,
    aacChannelOverride: channel,
  ).open(const SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.streamingAsr));

  test('generic zipformer keeps beam search', () async => await (await open('zipformer')).cancel());

  test('idle exit evicts the worker and closes its ports before the next lease', () async {
    final pool = AsrIsolatePool();
    final rx = ReceivePort();
    final entry = WarmAsrWorkerEntry(
      key: id,
      workerId: 1,
      isolate: Isolate.current,
      controlPort: rx.sendPort,
      receivePort: rx,
      errorPort: ReceivePort(),
      vadActive: false,
    );
    final disposed = Completer<void>();
    await pool.release(
      entry,
      resetWorker: () async => true,
      disposeWorker: () async {
        rx.close();
        entry.errorPort.close();
        disposed.complete();
      },
    );
    rx.sendPort.send(null);
    await disposed.future;
    expect(entry.isAlive, isFalse);
    expect(pool.take(id), isNull);
  });

  Future<List<SpeechFinal>> decodeAac(List<int> sizes, double amplitude, {int? flushBefore}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var count = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'flush') return null;
      if (call.method != 'decodeWithMeta') return true;
      final size = sizes[count++];
      return {'pcm': (Float32List(size)..fillRange(0, size, amplitude)).buffer.asUint8List()};
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final session = await open('zipformer2');
    final events = session.events.where((e) => e is SpeechFinal).cast<SpeechFinal>().toList();
    for (var i = 0; i < sizes.length; i++) {
      if (i == flushBefore) await session.finishInput();
      await session.send(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: i,
          mediaStartUs: MediaTimeUs(1000000 + i * 21333),
          durationUs: 21333,
          format: const AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2),
          data: Uint8List(4),
        ),
      );
    }
    await session.finishInput();
    await session.cancel();
    return await events;
  }

  test('finishInput frees the finalized stream before creating the next stream for send', () async {
    final [_, next] = await decodeAac([2560, 2560], 0.5, flushBefore: 1);
    expect(next.text, 'stream 1 samples 15360');
  });

  test('flush decodes a quiet 160 ms tail after a 480 ms endpoint without extending media time', () async {
    final [first, tail] = await decodeAac([0, 0, 7680, 2560], 0.005);
    expect(first.endUs!.us, 1480000);
    expect((tail.text, tail.startUs!.us, tail.endUs!.us), ('$_clause 下半场', 1480000, 1640000));
  });

  test('greedy X-ASR preserves clause cache and AAC origin through flush', () async {
    final [first, last] = await decodeAac([0, 0, 40000, 1600], 0.5);
    expect((first.text, first.startUs!.us, first.endUs!.us), (_clause, 1000000, 3500000));
    expect((last.text, last.startUs!.us, last.endUs!.us), ('下半场', 3500000, 3600000));
  });
}
