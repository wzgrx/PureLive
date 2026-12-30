import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/cloud_pcm_resampler.dart';
import 'package:pure_live/platform/desktop_companion_server.dart';

TimedAudioFrame _frame(Uint8List bytes, {int index = 0, bool gap = false}) => TimedAudioFrame(
  sampleIndex: index,
  discontinuity: gap,
  epoch: const TranslationEpoch(),
  sequence: 1,
  mediaStartUs: const MediaTimeUs(0),
  durationUs: bytes.length * 1000000 ~/ 32000,
  format: AudioFormat.pcm16kMono,
  data: bytes,
);

final class _Translator extends Fake implements TextTranslator {
  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    yield const TranslationUsage(inputTokens: 2);
    for (final item in request.items) {
      yield TranslationResult(
        requestId: request.requestId,
        itemId: item.id,
        translatedText: request.context.glossary[item.text]!,
        detectedSourceLanguage: request.sourceLanguage,
      );
    }
  }
}

final class _PendingTranslator extends Fake implements TextTranslator {
  final started = Completer<TranslationRequest>();
  final cancelled = Completer<void>();
  final release = Completer<void>();

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) {
    started.complete(request);
    return StreamController<TranslationEvent>(
      onCancel: () {
        cancelled.complete();
        return release.future;
      },
    ).stream;
  }
}

final class _Provider extends Fake implements SpeechProvider {
  final session = _Session();

  @override
  Future<SpeechSession> open(SpeechRequest request) async => session;
}

final class _Session implements SpeechSession {
  final _events = StreamController<SpeechEvent>();
  final cancelled = Completer<void>();
  Completer<void>? cancelGate;
  final frames = <TimedAudioFrame>[];

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {
    frames.add(frame);
    _events.add(const SpeechPartial(utteranceId: 'a', revision: 1, text: 'he'));
  }

  @override
  Future<void> finishInput() async {
    _events.add(const SpeechFinal(utteranceId: 'a', text: 'hello'));
  }

  @override
  Future<void> cancel() async {
    await cancelGate?.future;
    await _events.close();
    cancelled.complete();
  }
}

Matcher _status(int code) => throwsA(isA<TranslationError>().having((e) => e.statusCode, 'status', code));

void main() {
  test('PCM conversion preserves timing and interpolates across frame boundaries', () {
    final pcm = ByteData(1280);
    for (var i = 0; i < 640; i++) {
      pcm.setInt16(i * 2, (16000 * sin(2 * pi * 440 * i / 16000)).round(), Endian.little);
    }
    final converter = Pcm16kTo24kResampler();
    final first = converter.resampleFrame(_frame(pcm.buffer.asUint8List(0, 640)));
    expect(first.format, AudioFormat.pcm24kMono);
    expect(first.durationUs, 20000);
    expect(first.data.length, 480 * 2);
    final second = pcm.buffer.asUint8List(640);
    final next = converter.resampleFrame(_frame(second)).data;
    final wave = ByteData.sublistView(next);
    for (var i = 0; i < 480; i++) {
      final expected = 16000 * sin(2 * pi * 440 * (480 + i - 0.5) / 24000);
      expect(wave.getInt16(i * 2, Endian.little), closeTo(expected, 60));
    }
    converter.reset();
    expect(converter.resample(second), Pcm16kTo24kResampler().resample(second));
    converter.reset();
    expect(
      [...converter.resample(pcm.buffer.asUint8List(0, 638)), ...converter.resample(pcm.buffer.asUint8List(638))],
      [...first.data, ...next],
    );
  });

  test('odd input index after a gap anchors contiguous output samples', () {
    final converter = Pcm16kTo24kResampler()..resampleFrame(_frame(Uint8List(2)));
    final first = converter.resampleFrame(_frame(Uint8List(2), index: 5, gap: true));
    final next = converter.resampleFrame(_frame(Uint8List(2), index: 6));
    expect(first.sampleIndex, 7);
    expect(next.sampleIndex, first.sampleIndex + first.data.length ~/ 2);
  });

  test('concurrent starts share a bind and stop closes it before returning', () async {
    final host = DesktopCompanionServer();
    addTearDown(host.stop);
    final first = host.start(port: 0);
    final second = host.start(port: 0);
    await host.stop();
    final uri = await first;
    expect(await second, uri);
    expect(host.isRunning, isFalse);
    expect(await host.start(port: uri.port), uri);
  });

  test('stop cancels the translation token and awaits stream cancellation', () async {
    final translator = _PendingTranslator();
    final host = DesktopCompanionServer(textTranslator: translator, requireAuth: false);
    final guest = CompanionTranslationClient(baseUri: await host.start(port: 0));
    addTearDown(host.stop);
    const request = TranslationRequest(
      requestId: 'pending',
      epoch: TranslationEpoch(),
      items: [TranslationItem(id: 'a', text: 'hello')],
      targetLanguage: 'es',
    );
    guest.asTextTranslator().translate(request).drain<void>().ignore();
    final active = await translator.started.future;
    var stopped = false;
    final stop = host.stop().whenComplete(() => stopped = true);
    await translator.cancelled.future;
    expect(active.cancelToken?.isCancelled, isTrue);
    expect(stopped, isFalse);
    translator.release.complete();
    await stop;
  });

  late DesktopCompanionServer server;
  late CompanionTranslationClient guest;
  late CompanionTranslationClient client;
  late _Provider provider;
  late String code;

  group('Companion v1', () {
    setUp(() async {
      provider = _Provider();
      server = DesktopCompanionServer(
        textTranslator: _Translator(),
        speechProvider: provider,
        advertisedModels: const ['local'],
      );
      final uri = await server.start(port: 0);
      addTearDown(server.stop);
      guest = CompanionTranslationClient(baseUri: uri);
      code = server.currentPairingCode;
      expect(code, matches(r'^[0-9]{6}$'));
      final pair = await guest.exchangePairingCode(pairingCode: code);
      expect(pair.token, matches(r'^[a-f0-9]{64}$'));
      expect(pair.token, server.activeToken);
      client = CompanionTranslationClient(baseUri: uri, pairingToken: pair.token);
    });

    test('one-time exchange and five failed guesses per minute', () async {
      for (var i = 0; i < 5; i++) {
        await expectLater(guest.exchangePairingCode(pairingCode: code), _status(401));
      }
      await expectLater(guest.exchangePairingCode(pairingCode: server.rotatePairingCode()), _status(429));
    });

    test('public health and authenticated discovery', () async {
      expect((await guest.fetchHealth()).requiresPairing, isTrue);
      await expectLater(guest.fetchModels(), _status(401));
      await expectLater(guest.fetchCapabilities(), _status(401));
      expect((await client.fetchHealth()).version, '6.1.0');
      final caps = await client.fetchCapabilities();
      expect(caps.speech.modes, {SpeechMode.streamingAsr, SpeechMode.chunkedAsr});
      expect(caps.speech.acceptedFormats, [AudioFormat.pcm16kMono]);
      expect(caps.text.supportsGlossary, isTrue);
      expect(await client.fetchModels(), ['local']);
    });

    test('text translation forwards glossary and detected language', () async {
      const request = TranslationRequest(
        requestId: 'r',
        epoch: TranslationEpoch(),
        items: [TranslationItem(id: 'a', text: 'hello')],
        sourceLanguage: 'en',
        targetLanguage: 'es',
        context: TranslationContext(glossary: {'hello': 'hola'}),
      );
      final result = await client.asTextTranslator().translate(request).single as TranslationResult;
      expect(result.itemId, 'a');
      expect(result.translatedText, 'hola');
      expect(result.detectedSourceLanguage, 'en');
    });

    const request = SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.streamingAsr);
    test('PCM, commit and session end reach the provider', () async {
      final session = await client.open(request);
      final events = session.events.take(2).toList();
      final bytes = Uint8List(640)..[1] = 255;
      await session.send(_frame(bytes));
      await session.finishInput();
      final received = await events.timeout(const Duration(seconds: 5));
      expect((received.first as SpeechPartial).text, 'he');
      expect((received.last as SpeechFinal).text, 'hello');
      expect(provider.session.frames.single.data, bytes);
      expect(provider.session.frames.single.durationUs, 20000);
      await session.cancel();
      await provider.session.cancelled.future.timeout(const Duration(seconds: 5));
      expect(server.activeClientCount, 0);
    });

    test('stop awaits session cancellation even if event cancellation fails', () async {
      final gate = provider.session.cancelGate = Completer<void>();
      final cancelling = Completer<void>();
      provider.session._events.onCancel = () async {
        cancelling.complete();
        throw StateError('event cancellation failed');
      };
      final session = await client.open(request);
      addTearDown(session.cancel);
      await session.send(_frame(Uint8List(640)));
      await session.events.first.timeout(const Duration(seconds: 5));
      var stopped = false;
      final stop = server.stop().whenComplete(() => stopped = true);
      await cancelling.future;
      expect(stopped, isFalse);
      gate.complete();
      await stop;
      expect(provider.session.cancelled.isCompleted, isTrue);
    });

    test('stop closes a connected speech client', () async {
      final session = await client.open(request);
      addTearDown(session.cancel);
      await session.send(_frame(Uint8List(640)));
      await session.events.first.timeout(const Duration(seconds: 5));
      expect(server.activeClientCount, 1);
      await server.stop();
      await provider.session.cancelled.future.timeout(const Duration(seconds: 5));
      expect(server.activeClientCount, 0);
      expect(server.isRunning, isFalse);
    });
  });
}
