import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/apple_speech_analyzer.dart';
import 'package:pure_live/platform/cloud_aac_vad_gate.dart';
import 'package:pure_live/platform/desktop_ffmpeg_aac_decoder.dart';
import 'package:pure_live/platform/offline_vad_segmenter.dart';

typedef _PlBoxIsRunningNative = Int32 Function();
typedef _PlBoxIsRunningDart = int Function();
typedef _PlLlamaInitNative = Pointer<Void> Function(Pointer<Utf8>, Int32, Int32, Pointer<Utf8>, Int32);
typedef _PlLlamaInitDart = Pointer<Void> Function(Pointer<Utf8>, int, int, Pointer<Utf8>, int);

final class _Vad extends Fake implements NeuralVadBackend {
  double sample = 0;
  int frees = 0;

  @override
  int get windowSize => 512;
  @override
  void acceptWaveform(Float32List samples) {
    expect(samples.length, windowSize);
    sample = samples.firstWhere((s) => s != 0, orElse: () => 0);
  }

  @override
  bool isDetected() => sample > 0;
  @override
  bool isEmpty() => true;
  @override
  void reset() => sample = 0;
  @override
  void free() => frees++;
}

final class _AudioTap extends Fake implements AudioSource {
  final events = StreamController<AudioEvent>(sync: true);

  @override
  AudioSourceCapabilities get capabilities => const AudioSourceCapabilities(
    kind: AudioSourceKind.flvAudioTap,
    supportedFormats: [AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2)],
  );

  @override
  Stream<AudioEvent> open(AudioRequest request) => events.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('Cloud AAC VAD', () {
    const epoch = TranslationEpoch();
    const format = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2);
    const caps = SpeechCapabilities(modes: {SpeechMode.chunkedAsr}, acceptedFormats: [format]);
    final silence = Uint8List(320 * 4);
    final speech = (Float32List(320)..first = 0.5).buffer.asUint8List();
    late _AudioTap tap;
    late _Vad vad;
    late CloudAacVadGate gate;
    late CloudVadAudioSource source;
    late List<void Function(Uint8List, int)> callbacks;
    late List<(int, bool?)> decisions;
    late List<AudioGateAction> actions;
    late bool fail;

    void send(int index, {bool discontinuity = false, int durationUs = 20000}) {
      tap.events.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: epoch,
            sequence: index,
            mediaStartUs: MediaTimeUs(index * 20000),
            durationUs: durationUs,
            format: format,
            data: Uint8List(8),
            discontinuity: discontinuity,
          ),
        ),
      );
    }

    setUp(() {
      tap = _AudioTap();
      vad = _Vad();
      gate = CloudAacVadGate(level: SilenceGateLevel.standard, vadBackendOverride: vad);
      callbacks = [];
      decisions = [];
      actions = [];
      fail = false;
      source = CloudVadAudioSource(
        upstream: tap,
        gate: gate,
        failOpenTimeout: const Duration(milliseconds: 30),
        aacDecoderOverride: (_, callback) async {
          if (fail) throw StateError('decoder stopped');
          callbacks.add(callback);
        },
      );
    });

    StreamSubscription<AudioEvent> listen() {
      final filter = SilenceHallucinationGate();
      return source.open(const AudioRequest(epoch: epoch)).listen((event) {
        if (event is! AudioFrameEvent) return;
        final frame = event.frame;
        final decision = source.takeDecision(frame);
        decisions.add((frame.sequence, decision));
        actions.add(filter.evaluateAudio(frame, capabilities: caps, externalVadSpeech: decision).action);
      });
    }

    tearDown(() async {
      await source.close();
      await tap.events.close();
      await gate.dispose();
      expect(vad.frees, 1);
    });

    test('PCM mode emits only signed little-endian samples with the original Silero decisions', () async {
      expect(source.capabilities.supportsFormat(AudioFormat.pcm16kMono), isFalse);
      final voiced = Float32List(512)..setAll(0, [0.5, -0.5, 1, -1]);
      source = CloudVadAudioSource(
        upstream: tap,
        gate: gate,
        emitDecodedPcm16k: true,
        aacDecoderOverride: (frame, emit) async {
          emit(Uint8List.sublistView(voiced), frame.mediaStartUs.us);
          emit(Uint8List(512 * 4), frame.mediaStartUs.us + 32000);
        },
      );
      expect(source.capabilities.supportedFormats, containsAll([format, AudioFormat.pcm16kMono]));
      final frames = source.open(const AudioRequest(epoch: epoch)).cast<AudioFrameEvent>().map((e) => e.frame).toList();
      send(1, durationUs: 64000);
      await tap.events.close();
      final decoded = await frames;
      expect(decoded.map((f) => (f.sequence, f.mediaStartUs.us, f.durationUs)), [(1, 20000, 32000), (2, 52000, 32000)]);
      expect(
        decoded.every((f) => f.epoch == epoch && f.format == AudioFormat.pcm16kMono && f.data.length == 1024),
        isTrue,
      );
      expect(decoded.first.data.take(8), [0, 64, 0, 192, 255, 127, 0, 128]);
      expect(decoded.map(source.takeDecision), [true, false]);
      expect(vad.sample, 0);
      expect(tap.events.hasListener, isFalse);
    });

    test('mobile AAC uses a single shared allocator ID and drains before closing', () async {
      const channel = MethodChannel('test/aac');
      final previous = allocateNativeAacDecoderSessionId();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments! as Map<Object?, Object?>;
        expect(args['sessionId'], previous + 1);
        calls.add(call.method);
        if (call.method == 'decodeWithMeta') return {'owned': true, 'pcm': silence};
        if (call.method == 'flush') return {'owned': true, 'pcm': speech};
        return true;
      });
      source = CloudVadAudioSource(upstream: tap, gate: gate, emitDecodedPcm16k: true, aacChannelOverride: channel);
      final events = source.open(const AudioRequest(epoch: epoch)).cast<AudioFrameEvent>().toList();
      send(1);
      send(2);
      await tap.events.close();
      expect((await events).map((e) => e.frame.mediaStartUs.us), [20000, 40000, 60000]);
      expect(calls, ['open', 'decodeWithMeta', 'decodeWithMeta', 'flush', 'close']);
      expect(allocateNativeAacDecoderSessionId(), previous + 2);
    });

    test('native fallback consumes batched and partial PCM and resets before post-jump input', () async {
      const channel = MethodChannel('test/aac/jump');
      final calls = <Object>[];
      final sessions = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments! as Map<Object?, Object?>;
        calls.add(args['ptsUs'] ?? call.method);
        if (call.method == 'open') sessions.add(args['sessionId']! as int);
        if (call.method == 'reset') return calls.where((c) => c == 'reset').length == 1;
        if (call.method == 'flush') return {'pcm': silence};
        if (call.method != 'decodeWithMeta') return true;
        return switch (args['ptsUs']) {
          20000 => {'pcm': Uint8List(0)},
          40000 => {'pcm': Uint8List(2560)},
          80000 => {'pcm': Uint8List(640)},
          _ => {'pcm': silence, 'firstOutputPtsUs': -1},
        };
      });
      source = CloudVadAudioSource(upstream: tap, gate: gate, emitDecodedPcm16k: true, aacChannelOverride: channel);
      final events = source.open(const AudioRequest(epoch: epoch)).cast<AudioFrameEvent>().toList();
      [1, 2, 4, 5, 20].forEach(send);
      send(21, discontinuity: true);
      await tap.events.close();
      final frames = (await events).map((e) => e.frame);
      expect(calls.take(7), ['open', 20000, 40000, 80000, 100000, 'reset', 400000]);
      expect(calls.skip(7), ['reset', 'close', 'open', 420000, 'flush', 'close']);
      expect(sessions.toSet(), hasLength(2));
      expect(frames.map((f) => f.mediaStartUs.us), [20000, 80000, 90000, 400000, 420000, 440000]);
      expect(frames.map((f) => f.discontinuity), [false, false, false, true, true, false]);
    });

    Stream<AudioFrameEvent> nativePcm(Map<String, Object> Function(int) decode) {
      const channel = MethodChannel('test/aac/pcm');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'flush') return {'owned': true};
        if (call.method != 'decodeWithMeta') return true;
        final args = call.arguments! as Map<Object?, Object?>;
        return decode(args['ptsUs']! as int);
      });
      source = CloudVadAudioSource(upstream: tap, gate: gate, emitDecodedPcm16k: true, aacChannelOverride: channel);
      return source.open(const AudioRequest(epoch: epoch)).cast<AudioFrameEvent>();
    }

    test('PCM retries a lost session and marks only the first recovered frame', () async {
      final events = nativePcm((pts) => pts == 20000 ? {'owned': false} : {'pcm': silence}).toList();
      send(1);
      send(2);
      send(3);
      await tap.events.close();
      final frames = (await events).map((e) => e.frame);
      expect(frames.map((f) => (f.mediaStartUs.us, f.discontinuity)), [(40000, true), (60000, false)]);
    });

    test('PCM reports an error and closes after three failed retries without waiting for EOF', () async {
      var attempts = 0;
      final events = nativePcm((_) {
        attempts++;
        throw PlatformException(code: 'decode');
      });
      final done = expectLater(events, emitsInOrder([emitsError(isA<StateError>()), emitsDone]));
      for (var i = 0; i < 5; i++) {
        send(i);
      }
      await done;
      expect(attempts, 4);
      expect(tap.events.hasListener, isFalse);
    });

    test('native PTS tracks delayed output and re-anchors on jumps and decoder discontinuity', () async {
      final inputs = <int>[];
      final events = nativePcm((pts) {
        inputs.add(pts);
        if (inputs.length == 1) return {'owned': true};
        return {'pcm': silence, 'firstOutputPtsUs': inputs.length * 21000, 'discontinuity': inputs.length == 5};
      }).toList();
      [1, 2, 3, 253, 254].forEach(send);
      await tap.events.close();
      final frames = (await events).map((e) => e.frame);
      expect(inputs, [20000, 40000, 60000, 5060000, 5080000]);
      expect(frames.map((f) => f.mediaStartUs.us), [20000, 41000, 5060000, 5080000]);
      expect(frames.map((f) => f.discontinuity), [false, false, true, true]);
    });

    test('delayed silence, 300 ms burst, single-emission pre-roll, hangover and compressed EOS stay ordered', () async {
      final subscription = listen();
      for (var i = 0; i < 18; i++) {
        send(i);
      }
      await Future<void>.delayed(Duration.zero);
      expect(decisions, isEmpty);
      // Decode 0..300 ms silence: frames 0..2 age past 256 ms pre-roll hold (emitted once as false); 3..14 stay held.
      callbacks.first(Uint8List(15 * silence.length), 0);
      for (var i = 18; i < 33; i++) {
        send(i);
      }
      await Future<void>.delayed(Duration.zero);
      expect(decisions, [for (var i = 0; i < 3; i++) (i, false)]);
      expect(actions, everyElement(AudioGateAction.dropSilence));

      // Speech starts at frame 18. Frame 19 completes the first voiced window, releasing pre-roll from frame 7.
      for (var i = 15; i < 33; i++) {
        callbacks[i](i < 18 ? silence : speech, i * 20000);
      }
      await Future<void>.delayed(Duration.zero);
      expect(decisions, [for (var i = 0; i < 7; i++) (i, false), for (var i = 7; i < 33; i++) (i, true)]);
      expect(actions.skip(7), everyElement(AudioGateAction.forwardSpeech));

      // Sustained trailing silence drains hangover (350 ms) then emits silence + compressed EOS cleanly.
      for (var i = 33; i < 95; i++) {
        send(i);
        callbacks[i](silence, i * 20000);
      }
      await Future<void>.delayed(Duration.zero);
      expect(decisions.map((d) => d.$1).toList(), List.generate(decisions.length, (i) => i));
      expect(actions, contains(AudioGateAction.emitEndOfSpeech));
      await subscription.cancel();
    });

    test('multi-frame 320 ms AAC batch waits for contiguous full interval before silence classification', () async {
      final subscription = listen();
      send(0, durationUs: 320000);
      await Future<void>.delayed(Duration.zero);
      // Disjoint silence chunks at 0..32 ms and 300..320 ms (268 ms gap) must NOT classify as silent.
      callbacks.first(Uint8List(512 * 4), 0);
      callbacks.first(silence, 300000);
      await Future<void>.delayed(Duration.zero);
      expect(decisions, isEmpty);
      // Speech arriving inside the remaining interval immediately classifies the batch as speech.
      callbacks.first(speech, 32000);
      await Future<void>.delayed(Duration.zero);
      expect(decisions, [(0, true)]);
      // A non-AAC bypass frame flushes pending AAC first to preserve FIFO ordering.
      send(1);
      tap.events.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: epoch,
            sequence: 2,
            mediaStartUs: const MediaTimeUs(40000),
            durationUs: 20000,
            format: const AudioFormat(encoding: AudioEncoding.pcmF32, sampleRate: 16000, channels: 1),
            data: silence,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      send(3);
      callbacks.first(speech, 60000);
      callbacks.last(silence, 60000);
      await source.close();
      expect(decisions, [(0, true), (1, null), (2, false), (3, false)]);
      await subscription.cancel();
    });

    test('a stall fails open, then decoding recovers until a decoder error', () async {
      final subscription = listen();
      send(0);
      send(1);
      await Future<void>.delayed(const Duration(milliseconds: 55));
      expect(decisions, [(0, null), (1, null)]);
      send(2);
      callbacks.first(speech, 40000);
      callbacks.last(silence, 40000);
      fail = true;
      send(3);
      await Future<void>.delayed(Duration.zero);
      send(4);
      await Future<void>.delayed(Duration.zero);
      expect(decisions.skip(2), [(2, false), (3, null), (4, null)]);
      await subscription.cancel();
    });

    test('gap, discontinuity and disposal invalidate old decoder callbacks', () async {
      final subscription = listen();
      send(0);
      tap.events.add(const AudioGap(epoch: epoch, missedFromUs: MediaTimeUs(0), missedToUs: MediaTimeUs(20000)));
      send(1);
      callbacks.first(speech, 20000);
      send(2, discontinuity: true);
      callbacks[1](speech, 40000);
      callbacks[2](silence, 40000);
      send(3);
      await source.close();
      await gate.dispose();
      callbacks.last(speech, 60000);
      expect(decisions, [(0, null), (1, null), (2, false), (3, null)]);
      expect(vad.sample, 0);
      expect(tap.events.hasListener, isFalse);
      await subscription.cancel();
    });
  });

  test('Apple speech falls back for missing plugins and unsupported locales', () async {
    const channel = MethodChannel('test/apple/missing');
    Future<bool> probe() => AppleSpeechAnalyzerBridge.isAvailableForLocale('en-US', channel: channel);
    expect(await probe(), isFalse);
    messenger.setMockMethodCallHandler(channel, (_) async => {'available': false});
    expect(await probe(), isFalse);
  });

  test('Apple speech streams partial and final revisions and finishes before close', () async {
    const channel = MethodChannel('test/apple');
    const events = EventChannel('test/apple/events');
    const provider = AppleSpeechAnalyzerProvider(channel: channel, eventChannel: events);
    const request = SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.streamingAsr, sourceLanguage: 'en-US');
    final calls = <String>[];
    late MockStreamHandlerEventSink sink;
    messenger
      ..setMockStreamHandler(events, MockStreamHandler.inline(onListen: (_, events) => sink = events))
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        final args = call.arguments as Map<Object?, Object?>?;
        if (call.method == 'isAvailable') return {'available': true};
        if (call.method == 'open') expect(args?['locale'], 'en-US');
        if (call.method == 'feedPcm') {
          expect(args?['pcm'], [0, 64]);
          sink.success({'type': 'partial', 'text': 'hi', 'startUs': 10, 'endUs': 10});
        }
        if (call.method == 'finish') {
          sink
            ..success({'type': 'final', 'text': 'hi!', 'startUs': 9, 'endUs': 30})
            ..success({'type': 'partial', 'text': 'bye', 'startUs': 40, 'endUs': 80})
            ..success({'type': 'final', 'text': 'bye!', 'endUs': 60})
            ..success({'type': 'partial', 'text': 'ok', 'startUs': 90, 'endUs': 110})
            ..success({'type': 'final', 'text': 'ok!'})
            ..endOfStream();
        }
        return null;
      });
    expect(await AppleSpeechAnalyzerBridge.isAvailableForLocale('en-US', channel: channel), isTrue);
    final session = await provider.open(request);
    final results = session.events.toList();
    await session.send(
      TimedAudioFrame(
        epoch: request.epoch,
        sequence: 1,
        mediaStartUs: const MediaTimeUs(10),
        durationUs: 62,
        format: AudioFormat.pcm16kMono,
        data: Uint8List.fromList([0, 64]),
      ),
    );
    await session.finishInput();
    final transcript = await results;
    final draft = transcript.first as SpeechPartial;
    final committed = transcript[1] as SpeechFinal;
    expect((draft.text, draft.startUs, draft.endUs), ('hi', 10, 11));
    expect((committed.text, committed.startUs, committed.endUs), ('hi!', 9, 30));
    expect(committed.utteranceId, draft.utteranceId);
    final corrected = transcript[3] as SpeechFinal;
    final fallback = transcript.last as SpeechFinal;
    expect((corrected.text, corrected.startUs, corrected.endUs), ('bye!', 40, 60));
    expect((fallback.text, fallback.startUs, fallback.endUs), ('ok!', 90, 110));
    await session.cancel();
    expect(calls, ['isAvailable', 'open', 'feedPcm', 'finish', 'close']);
  });

  test('Cloud PCM downmixes both formats synchronously without AAC hangover', () {
    final vad = _Vad();
    final gate = CloudAacVadGate(level: SilenceGateLevel.standard, vadBackendOverride: vad);
    addTearDown(gate.dispose);
    bool evaluate(AudioEncoding encoding, TypedData samples) => gate.evaluatePcm(
      TimedAudioFrame(
        epoch: const TranslationEpoch(),
        sequence: 0,
        mediaStartUs: const MediaTimeUs(0),
        durationUs: 20000,
        format: AudioFormat(encoding: encoding, sampleRate: 16000, channels: 2),
        data: Uint8List.sublistView(samples),
      ),
    );
    expect(evaluate(AudioEncoding.pcmS16le, Int16List(320 * 2)..first = 16384), isFalse);
    expect(evaluate(AudioEncoding.pcmS16le, Int16List(192 * 2)), isTrue);
    expect(vad.sample, 0.25);
    expect(evaluate(AudioEncoding.pcmF32, Float32List(320 * 2)..first = 1), isTrue);
    gate.reset();
    expect(evaluate(AudioEncoding.pcmF32, Float32List(512 * 2)..setAll(0, [0.5, -0.5])), isFalse);
    expect(evaluate(AudioEncoding.pcmF32, Float32List(1024 * 2)..first = 1), isTrue);
    expect(vad.sample, 0);

    // Fractional resampling phase keeps 48 kHz 128-sample frames drift-free (3 * 128 = 384 -> exact 128 @ 16 kHz).
    final phase = [0.0, 0.0];
    var totalOut = 0;
    for (var i = 0; i < 3; i++) {
      final f = TimedAudioFrame(
        epoch: const TranslationEpoch(),
        sequence: i,
        mediaStartUs: MediaTimeUs(i * 2667),
        durationUs: 2667,
        format: const AudioFormat(encoding: AudioEncoding.pcmF32, sampleRate: 48000, channels: 1),
        data: Uint8List(128 * 4),
      );
      totalOut += CloudAacVadGate.mono16k(f, phaseState: phase).length;
    }
    expect(totalOut, 128);
  });

  test('desktop seek replaces the child and unexpected EOF drops residual bytes and timing', () async {
    if (Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('aac_eof');
    addTearDown(() => dir.delete(recursive: true));
    final child = await File('${dir.path}/child').writeAsString('#!/bin/sh\nexec head -c 1283\n');
    await Process.run('chmod', ['+x', child.path]);
    final emitted = <(int, int)>[];
    final decoder = DesktopFfmpegAacDecoder(
      ffmpegExecutableOverride: child.path,
      onPcm: (pcm, ts) => emitted.add((ts, pcm.first)),
    );
    addTearDown(decoder.close);
    Future<void> feed(int i) => decoder.addFrame(
      TimedAudioFrame(
        data: Uint8List(i == 1 ? 8 : 1283)..first = i,
        format: const AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2),
        mediaStartUs: MediaTimeUs(i * 30000),
        durationUs: 20000,
        epoch: const TranslationEpoch(),
        sequence: i,
        discontinuity: i == 2,
      ),
    );
    await feed(1);
    final first = decoder.stdoutDone!;
    await feed(2);
    expect(decoder.stdoutDone, isNot(same(first)));
    await decoder.stdoutDone!.timeout(const Duration(seconds: 3));
    await feed(3);
    await decoder.stdoutDone!.timeout(const Duration(seconds: 3));
    expect(emitted, [(60000, 2), (90000, 3)]);
  });

  test('DesktopFfmpegAacDecoder decodes real ADTS AAC frames into 16kHz Float32 PCM', () async {
    expect(DesktopFfmpegAacDecoder.ffmpegArgs, containsAllInOrder(['-af', 'highpass=f=80']));
    final ffmpeg = await DesktopFfmpegAacDecoder.resolveFfmpegPath();
    if (ffmpeg == null) return;
    final gen = await Process.run(ffmpeg, const [
      '-hide_banner',
      '-loglevel',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=1.0',
      '-c:a',
      'aac',
      '-b:a',
      '64k',
      '-f',
      'adts',
      'pipe:1',
    ], stdoutEncoding: null);
    expect(gen.exitCode, 0, reason: 'ffmpeg ADTS synthesis should succeed');
    final adtsBytes = Uint8List.fromList(gen.stdout as List<int>);
    expect(adtsBytes.length, greaterThan(1000));

    final received = BytesBuilder(copy: false);
    final gotEnough = Completer<void>();
    String? errorMessage;
    final decoder = DesktopFfmpegAacDecoder(
      ffmpegExecutableOverride: ffmpeg,
      onPcm: (pcm, tsUs) {
        expect(tsUs, received.length ~/ 4 * 1000000 ~/ 16000);
        received.add(pcm);
        if (received.length >= 32000 && !gotEnough.isCompleted) {
          gotEnough.complete();
        }
      },
      onError: (msg) => errorMessage = msg,
    );
    addTearDown(decoder.close);

    const fmt = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 1);
    const chunkSize = 512;
    for (var offset = 0; offset < adtsBytes.length; offset += chunkSize) {
      final end = (offset + chunkSize).clamp(0, adtsBytes.length);
      await decoder.addFrame(
        TimedAudioFrame(
          data: Uint8List.sublistView(adtsBytes, offset, end),
          format: fmt,
          mediaStartUs: MediaTimeUs(offset * 100),
          durationUs: 21333,
          epoch: const TranslationEpoch(),
          sequence: offset ~/ chunkSize,
        ),
      );
    }

    await gotEnough.future.timeout(const Duration(seconds: 5));
    await decoder.finishInput();
    expect(errorMessage, isNull);
    expect(received.length, greaterThanOrEqualTo(32000));
    expect(received.length % 4, 0, reason: 'Float32 PCM must be 4-byte aligned');

    final floats = ByteData.sublistView(received.takeBytes());
    var peak = 0.0;
    for (var i = 0; i < floats.lengthInBytes; i += 4) {
      final v = floats.getFloat32(i, Endian.little).abs();
      if (v > peak) peak = v;
    }
    expect(peak, greaterThan(0.1), reason: 'Decoded 440 Hz PCM must have real signal amplitude');
    await decoder.close();
  });

  test('DesktopFfmpegAacDecoder.finishInput drains tail PCM without discarding short AAC input', () async {
    final ffmpeg = await DesktopFfmpegAacDecoder.resolveFfmpegPath();
    if (ffmpeg == null) return;
    final gen = await Process.run(ffmpeg, const [
      '-hide_banner',
      '-loglevel',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=0.12',
      '-c:a',
      'aac',
      '-b:a',
      '64k',
      '-f',
      'adts',
      'pipe:1',
    ], stdoutEncoding: null);
    expect(gen.exitCode, 0);
    final adtsBytes = Uint8List.fromList(gen.stdout as List<int>);
    expect(adtsBytes.length, greaterThan(100));

    final received = BytesBuilder(copy: false);
    final decoder = DesktopFfmpegAacDecoder(ffmpegExecutableOverride: ffmpeg, onPcm: (pcm, _) => received.add(pcm));
    addTearDown(decoder.close);

    const fmt = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 1);
    await decoder.addFrame(
      TimedAudioFrame(
        data: adtsBytes,
        format: fmt,
        mediaStartUs: const MediaTimeUs(0),
        durationUs: 120000,
        epoch: const TranslationEpoch(),
        sequence: 1,
      ),
    );
    await decoder.finishInput();

    final drained = received.takeBytes();
    // 0.12 s @ 16 kHz Float32 is ~7680 bytes; verify full tail drained & 4-byte aligned.
    expect(drained.length, greaterThanOrEqualTo(5000));
    expect(drained.length % 4, 0);
    final floats = ByteData.sublistView(drained);
    var peak = 0.0;
    for (var i = 0; i < floats.lengthInBytes; i += 4) {
      final v = floats.getFloat32(i, Endian.little).abs();
      if (v > peak) peak = v;
    }
    expect(peak, greaterThan(0.1));
    await decoder.close();
  });

  test('DesktopFfmpegAacDecoder serializes concurrent addFrame/reset/finishInput without emitting stale PCM', () async {
    final ffmpeg = await DesktopFfmpegAacDecoder.resolveFfmpegPath();
    if (ffmpeg == null) return;
    final gen = await Process.run(ffmpeg, const [
      '-hide_banner',
      '-loglevel',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=0.15',
      '-c:a',
      'aac',
      '-b:a',
      '64k',
      '-f',
      'adts',
      'pipe:1',
    ], stdoutEncoding: null);
    expect(gen.exitCode, 0);
    final adtsBytes = Uint8List.fromList(gen.stdout as List<int>);
    const fmt = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 1);

    final emittedTs = <int>[];
    final decoder = DesktopFfmpegAacDecoder(ffmpegExecutableOverride: ffmpeg, onPcm: (_, tsUs) => emittedTs.add(tsUs));
    addTearDown(decoder.close);

    // Fire an initial frame concurrently with reset(), ensuring stale gen-0 frame is suppressed.
    final staleAdd = decoder.addFrame(
      TimedAudioFrame(
        data: adtsBytes,
        format: fmt,
        mediaStartUs: const MediaTimeUs(111),
        durationUs: 150000,
        epoch: const TranslationEpoch(),
        sequence: 1,
      ),
    );
    final resetFut = decoder.reset();
    await Future.wait([staleAdd, resetFut]);
    expect(emittedTs, isNot(contains(111)));

    // Subsequent frame + finishInput must still decode cleanly after reset.
    await decoder.addFrame(
      TimedAudioFrame(
        data: adtsBytes,
        format: fmt,
        mediaStartUs: const MediaTimeUs(222),
        durationUs: 150000,
        epoch: const TranslationEpoch(),
        sequence: 2,
      ),
    );
    await decoder.finishInput();
    expect(emittedTs, contains(222));
    await decoder.close();
  });

  test('Desktop native singbox and llama libraries load and export expected ABI when built', () {
    if (!Platform.isLinux && !Platform.isWindows) return;
    final singboxPath = Platform.isWindows
        ? '../../native/singbox_loopback/build/purelive_singbox.dll'
        : '../../native/singbox_loopback/build/libpurelive_singbox.so';
    final singbox = File(singboxPath);
    if (singbox.existsSync()) {
      final lib = DynamicLibrary.open(singbox.absolute.path);
      final isRunning = lib.lookupFunction<_PlBoxIsRunningNative, _PlBoxIsRunningDart>('pl_box_is_running');
      expect(isRunning(), 0);
    }
    final llamaPath = Platform.isWindows
        ? '../../native/purelive_llama/build/purelive_llama.dll'
        : '../../native/purelive_llama/build/libpurelive_llama.so';
    final llama = File(llamaPath);
    if (llama.existsSync()) {
      final lib = DynamicLibrary.open(llama.absolute.path);
      final init = lib.lookupFunction<_PlLlamaInitNative, _PlLlamaInitDart>('pl_llama_init');
      using((arena) {
        final badPath = '/nonexistent/model.gguf'.toNativeUtf8(allocator: arena);
        final errBuf = arena<Uint8>(256).cast<Utf8>();
        final handle = init(badPath, 2, 512, errBuf, 256);
        expect(handle, nullptr);
        expect(errBuf.toDartString(), isNotEmpty);
      });
    }
  });
}
