import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

const _epoch = TranslationEpoch();
TimedAudioFrame _frame([int index = 0]) => TimedAudioFrame(
  epoch: _epoch,
  sequence: index,
  mediaStartUs: MediaTimeUs(index * 20000),
  durationUs: 20000,
  format: AudioFormat.pcm16kMono,
  data: makeSpeechPcm16(320, 2400),
);

void main() {
  late HttpServer server;
  late Uri url;
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${server.port}/v1');
  });
  tearDown(() => server.close(force: true));

  late Completer<void> firstRequest;
  Future<List<SpeechEvent>> upload(String model, {bool pair = false, bool silicon = false, bool chat = false}) async {
    final client = HttpClient()..findProxy = (_) => silicon ? 'PROXY 127.0.0.1:${server.port}' : 'DIRECT';
    addTearDown(() => client.close(force: true));
    final provider = OpenAiCompatibleSpeechProvider(
      baseUri: silicon ? url.replace(host: 'siliconflow.test') : url,
      requiresApiKey: false,
      model: model,
      wireProtocol: chat ? SpeechWireProtocol.chatInputAudio : SpeechWireProtocol.multipartTranscriptions,
      httpClient: IoTranslationHttpClient(client: client),
      vadAssistedFlush: pair,
      chunkFlushDuration: const Duration(milliseconds: 20),
    );
    final session = await provider.open(
      SpeechRequest(
        epoch: _epoch,
        mode: SpeechMode.chunkedAsr,
        sourceLanguage: chat ? 'auto' : 'zh_HK',
        prompt: 'hint',
      ),
    );
    final events = session.events.toList();
    await session.send(_frame());
    if (pair) {
      await firstRequest.future;
      await session.send(_frame(1));
    }
    await session.finishInput();
    await session.cancel();
    return await events;
  }

  for (final fail in [false, true]) {
    test('T-08 ordered concurrent uploads, first failure = $fail', () async {
      firstRequest = Completer<void>();
      final second = Completer<void>();
      var count = 0;
      server.listen((req) async {
        final n = ++count;
        await req.drain<void>();
        if (n == 1) {
          firstRequest.complete();
          await second.future;
        }
        if (n == 1 && fail) req.response.statusCode = 500;
        req.response.write('{"text":"$n"}');
        await req.response.close();
        if (n == 2) second.complete();
      });
      final events = (await upload('whisper-1', pair: true)).where((e) => e is! SpeechUsage).toList();
      expect(events, hasLength(2));
      expect(events.first, fail ? isA<SpeechFailure>() : isA<SpeechFinal>().having((e) => e.text, 'text', '1'));
      expect((events.last as SpeechFinal).text, '2');
      expect((events.last as SpeechFinal).utteranceId, 'chunk_1_0');
    });
  }

  test('T-08 SiliconFlow minimal fields and DashScope auto ITN', () async {
    server.listen((req) async {
      final body = await latin1.decoder.bind(req).join();
      if (req.uri.path.endsWith('/transcriptions')) {
        expect(RegExp(' name="([^"]+)"').allMatches(body).map((m) => m[1]), ['model', 'file']);
        req.response.write('{"text":"ok"}');
      } else {
        expect((jsonDecode(body) as TranslationJson)['asr_options'], {'enable_itn': true});
        req.response.write('{"choices":[{"message":{"content":"ok"}}]}');
      }
      await req.response.close();
    });
    expect((await upload('SenseVoiceSmall', silicon: true)).last, isA<SpeechFinal>());
    expect((await upload('qwen3-asr-flash', chat: true)).last, isA<SpeechFinal>());
  });

  test('T-09 model-specific multipart formats and Cantonese hint', () async {
    final bodies = <String>[];
    server.listen((req) async {
      bodies.add(await latin1.decoder.bind(req).join());
      req.response.write('{"text":"ok"}');
      await req.response.close();
    });
    for (final model in ['gpt-transcribe', 'gpt-live-transcribe', 'gpt-4o-mini-transcribe', 'whisper-1']) {
      await upload(model);
      final format = model == 'whisper-1' ? 'verbose_json' : 'json';
      expect(bodies.last, contains('name="response_format"\r\n\r\n$format'));
      expect(bodies.last, contains('name="language"\r\n\r\nyue'));
    }
  });

  Future<(SpeechSession, WebSocket, StreamIterator<dynamic>)> connect(
    RealtimeSpeechProtocol protocol, {
    bool direct = false,
  }) async {
    final peer = Completer<WebSocket>();
    final ga = protocol == RealtimeSpeechProtocol.openaiRealtime;
    server.listen((req) async {
      if (ga) expect(req.uri.query, direct ? 'model=gpt-realtime' : 'intent=transcription');
      if (protocol == RealtimeSpeechProtocol.deepgramNova3) expect(req.headers.value('authorization'), 'Token test');
      peer.complete(await WebSocketTransformer.upgrade(req));
    });
    final provider = OpenAiCompatibleSpeechProvider(
      realtimeWsUri: url.replace(scheme: 'ws', query: ga ? 'intent=transcription&model=old' : null),
      realtimeProtocol: protocol,
      apiKey: 'test',
      model: direct ? 'gpt-realtime' : 'gpt-transcribe',
    );
    if (ga) expect(provider.capabilities.maxSessionDuration, const Duration(minutes: 55));
    final session = await provider.open(
      SpeechRequest(
        epoch: _epoch,
        mode: direct ? SpeechMode.directTranslation : SpeechMode.streamingAsr,
        format: ga ? AudioFormat.pcm24kMono : AudioFormat.pcm16kMono,
        effectiveAsrLanguage: 'zh-HK',
      ),
    );
    addTearDown(session.cancel);
    final ws = await peer.future;
    final frames = StreamIterator<dynamic>(ws);
    addTearDown(frames.cancel);
    return (session, ws, frames);
  }

  for (final direct in [false, true]) {
    test('T-10 GA query, correlation, dual finals and drop, direct = $direct', () async {
      final (session, ws, frames) = await connect(RealtimeSpeechProtocol.openaiRealtime, direct: direct);
      final events = session.events.toList();
      await frames.moveNext();
      expect(frames.current, contains('"language":"yue"'));
      if (!direct) expect(frames.current, contains('"model":"gpt-transcribe"'));
      ws.add('{"type":"conversation.item.input_audio_transcription.completed","item_id":"a","transcript":"hi"}');
      if (direct) {
        ws
          ..add('{"type":"conversation.item.added","previous_item_id":"a","item":{"id":"b"}}')
          ..add('{"type":"response.output_text.done","item_id":"b","text":"hello"}')
          ..add('{"type":"response.text.done","item_id":"b","text":"hello"}')
          ..add('{"type":"response.text.done","text":"hello"}')
          ..add('{"type":"response.text.done","utterance_id":"","text":"hello"}');
      } else {
        ws
          ..add('{"type":"conversation.item.input_audio_transcription.completed","item_id":"a","transcript":"hi"}')
          ..add('{"type":"conversation.item.input_audio_transcription.completed","transcript":"hi"}')
          ..add('{"type":"conversation.item.input_audio_transcription.completed","item_id":"","transcript":"hi"}');
      }
      await ws.close();
      final result = await events;
      if (direct) expect((result.first as SpeechTranslation).sourceText, 'hi');
      final ids = direct
          ? result.cast<SpeechTranslation>().map((e) => e.utteranceId)
          : result.cast<SpeechFinal>().map((e) => e.utteranceId);
      expect(ids, [if (direct) 'b' else 'a', 'rt_0', 'rt_1']);
      await session.send(_frame());
    });
  }

  test('T-11 DashScope PCM and partial/final', () async {
    final (session, ws, frames) = await connect(RealtimeSpeechProtocol.dashscopeQwenRealtime);
    final events = session.events.toList();
    await frames.moveNext();
    expect((jsonDecode(frames.current as String) as TranslationJson)['session'], {
      'input_audio_format': 'pcm',
      'sample_rate': 16000,
      'input_audio_transcription': {'language': 'yue'},
      'turn_detection': {'type': 'server_vad'},
    });
    await session.send(_frame());
    await frames.moveNext();
    expect(frames.current, contains(base64Encode(_frame().data)));
    ws
      ..add('{"type":"conversation.item.input_audio_transcription.text","item_id":"a","text":"h"}')
      ..add('{"type":"conversation.item.input_audio_transcription.completed","item_id":"a","transcript":"hi"}');
    await ws.close();
    expect(await events, [isA<SpeechPartial>(), isA<SpeechFinal>()]);
  });

  test('T-11 Deepgram binary PCM, Finalize and Results', () async {
    final (session, ws, frames) = await connect(RealtimeSpeechProtocol.deepgramNova3);
    final events = session.events.toList();
    await session.send(_frame());
    await frames.moveNext();
    expect(frames.current, _frame().data);
    await session.finishInput();
    await frames.moveNext();
    expect(frames.current, '{"type":"Finalize"}');
    for (final done in [false, true]) {
      ws.add('{"type":"Results","is_final":$done,"channel":{"alternatives":[{"transcript":"hi"}]}}');
    }
    await ws.close();
    expect(await events, [isA<SpeechUsage>(), isA<SpeechPartial>(), isA<SpeechFinal>()]);
  });
}
