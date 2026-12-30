import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

const _epoch = TranslationEpoch();
const _speech = SpeechRequest(epoch: _epoch, mode: SpeechMode.streamingAsr, effectiveAsrLanguage: 'yue');

Matcher _fails(TranslationErrorKind kind) => throwsA(isA<TranslationError>().having((e) => e.kind, 'kind', kind));

Future<void> _stream(HttpServer server, CompanionTranslationClient client) async {
  final frames = Completer<List<Object?>>();
  server.listen((request) async {
    expect(request.uri.path, '/v1/speech');
    expect(request.headers.value('Authorization'), 'Bearer paired');
    final ws = await WebSocketTransformer.upgrade(request);
    frames.complete(ws.cast<Object?>().take(3).toList());
  });
  final session = await client.open(_speech);
  final audio = Uint8List(640);
  final sent = session.send(
    TimedAudioFrame(
      epoch: _epoch,
      sequence: 1,
      mediaStartUs: const MediaTimeUs(0),
      durationUs: 20000,
      format: AudioFormat.pcm16kMono,
      data: audio,
    ),
  );
  await session.cancel();
  await sent;
  final received = await frames.future.timeout(const Duration(seconds: 5));
  final start = jsonDecode(received.first! as String) as TranslationJson;
  expect(start['type'], 'session.start');
  expect(start['source_language'], 'yue');
  expect(received[1], audio);
  expect(jsonDecode(received.last! as String), {'type': 'session.end'});
}

// HttpServer.listenOn accepts ServerSocket, while SecureServerSocket exposes Stream<SecureSocket>.
final class _TlsListener extends StreamView<Socket> implements ServerSocket {
  new(this.listener) : super(listener);

  final SecureServerSocket listener;
  @override
  InternetAddress get address => listener.address;
  @override
  int get port => listener.port;
  @override
  Future<ServerSocket> close() async {
    await listener.close();
    return this;
  }
}

void main() {
  final host = InternetAddress.loopbackIPv4;
  test('T-06 pairs, negotiates speech and serializes audio and end over WS', () async {
    final server = await HttpServer.bind(host, 0);
    addTearDown(() => server.close(force: true));
    final uri = Uri.parse('http://127.0.0.1:${server.port}');
    final api = await HttpServer.bind(host, 0);
    addTearDown(() => api.close(force: true));
    api.listen((request) async {
      if (request.uri.path == '/v1/pair') {
        expect(request.method, 'POST');
        expect(jsonDecode(await utf8.decoder.bind(request).join()), {'code': '123456'});
        request.response.write('{"token":"paired","tls_fingerprint":"abcd"}');
      } else {
        expect(request.uri.path, '/v1/capabilities');
        request.response.write('{"speech":{"modes":["streamingAsr"],"sample_rates":[16000]}}');
      }
      await request.response.close();
    });
    final client = CompanionTranslationClient(baseUri: uri.replace(port: api.port));
    final pair = await client.exchangePairingCode(pairingCode: ' 123456 ');
    expect(pair, (token: 'paired', tlsFingerprint: 'abcd'));
    await client.fetchCapabilities();
    final unsupported = _fails(TranslationErrorKind.unsupportedFormat);
    await expectLater(client.open(const SpeechRequest(epoch: _epoch, mode: SpeechMode.chunkedAsr)), unsupported);
    const bad = SpeechRequest(epoch: _epoch, mode: SpeechMode.streamingAsr, format: AudioFormat.pcm24kMono);
    await expectLater(client.open(bad), unsupported);
    final cancelled = TranslationCancelToken()..cancel();
    for (final fetch in [client.fetchHealth, client.fetchCapabilities, client.fetchModels]) {
      await expectLater(fetch(cancelToken: cancelled), _fails(TranslationErrorKind.cancelled));
    }
    await _stream(server, CompanionTranslationClient(baseUri: uri, pairingToken: pair.token));
  });

  test('T-06 pins WSS even when the peer is trusted', () async {
    final dir = await Directory.systemTemp.createTemp('companion-');
    addTearDown(() => dir.delete(recursive: true));
    final cert = '${dir.path}/cert.pem';
    final key = '${dir.path}/key.pem';
    try {
      final result = await Process.run('openssl', [
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-days',
        '1',
        '-subj',
        '/CN=localhost',
        '-addext',
        'subjectAltName=IP:127.0.0.1',
        '-keyout',
        key,
        '-out',
        cert,
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    } on ProcessException {
      expect(normalizeTlsFingerprint('SHA256:AA:BB'), 'aabb');
      return;
    }
    final context = SecurityContext()
      ..useCertificateChain(cert)
      ..usePrivateKey(key);
    final listener = await SecureServerSocket.bind(host, 0, context);
    final server = HttpServer.listenOn(_TlsListener(listener));
    addTearDown(() => server.close(force: true));
    addTearDown(listener.close);
    final pem = await File(cert).readAsLines();
    final pin = sha256.convert(base64Decode(pem.where((line) => !line.startsWith('-')).join())).toString();
    CompanionTranslationClient client(String fingerprint) => CompanionTranslationClient(
      baseUri: Uri.parse('https://127.0.0.1:${server.port}'),
      pairingToken: 'paired',
      tlsFingerprint: fingerprint,
    );
    await _stream(server, client('SHA256:$pin'));
    SecurityContext.defaultContext.setTrustedCertificates(cert);
    await expectLater(client('0' * 64).open(_speech), _fails(TranslationErrorKind.authentication));
  });

  test('T-12 validates complete DeepL batches, per-item billing and glossary language', () async {
    final server = await HttpServer.bind(host, 0);
    addTearDown(() => server.close(force: true));
    late TranslationJson body;
    const first = {'text': 'ok', 'billed_characters': 7};
    var rows = <Object?>[first];
    server.listen((request) async {
      body = jsonDecode(await utf8.decoder.bind(request).join()) as TranslationJson;
      request.response.write(jsonEncode({'translations': rows}));
      await request.response.close();
    });
    final translator = DeepLTextTranslator(
      apiKey: 'test',
      customBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      glossaryId: ' terms ',
      modelType: ' latency_optimized ',
    );
    Future<List<TranslationEvent>> run(String source) => translator
        .translate(
          TranslationRequest(
            requestId: 'batch',
            epoch: _epoch,
            sourceLanguage: source,
            targetLanguage: 'de',
            items: const [
              TranslationItem(id: '1', text: 'a'),
              TranslationItem(id: '2', text: '😀b'),
            ],
          ),
        )
        .toList();
    for (final batch in [
      [first],
      [first, null],
      [
        first,
        {'text': ' '},
      ],
    ]) {
      rows = batch;
      final failure = (await run('auto')).single as TranslationFailure;
      expect(failure.error.kind, TranslationErrorKind.protocol);
    }
    expect(body.containsKey('glossary_id'), isFalse);
    expect(body.containsKey('source_lang'), isFalse);
    rows = [
      first,
      {'text': 'two'},
    ];
    final usage = (await run('en')).whereType<TranslationUsage>().single;
    expect(body['glossary_id'], 'terms');
    expect(body['source_lang'], 'EN');
    expect(body['model_type'], 'latency_optimized');
    expect(usage.inputChars, 9);
    expect(usage.isServerConfirmed, isFalse);
    rows = [first, first];
    expect((await run('en')).whereType<TranslationUsage>().single.isServerConfirmed, isTrue);
  });

  test('T-12 redacts standalone provider keys', () {
    const keys = 'oc_sk_1234_ab- gsk_abcde123 AIza12345678901234567890 12345678-abcd-abcd-abcd-123456789012:fx';
    expect(TranslationSyncIsolation.redactDiagnostic(keys), List.filled(4, '[REDACTED]').join(' '));
  });
}
