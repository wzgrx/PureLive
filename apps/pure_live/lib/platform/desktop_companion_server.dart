import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';

/// Desktop Companion v1 HTTP and WebSocket endpoint.
final class DesktopCompanionServer {
  /// Creates a server with optional local inference providers.
  new({
    this.textTranslator,
    this.speechProvider,
    this.requireAuth = true,
    this.accelerator = 'cpu',
    this.advertisedModels = const [],
  });

  /// Backend for batch translations.
  final TextTranslator? textTranslator;

  /// Backend for streaming PCM.
  final SpeechProvider? speechProvider;

  /// Requires a paired bearer token for protected routes.
  final bool requireAuth;

  /// Compute backend reported during discovery.
  final String accelerator;

  /// Model identifiers exposed to clients.
  final List<String> advertisedModels;

  final _random = Random.secure();
  final _failures = <int>[];
  final _clients = <WebSocket, TranslationCancelToken>{};
  final _speechCleanup = <Future<void>>{};
  final _translations = <TranslationCancelToken, Future<void>>{};
  Future<Uri>? _starting;
  Future<void>? _stopping;
  int _generation = 0;
  HttpServer? _server;
  bool _secure = false;
  String _tlsFingerprint = '';
  String _code = '';
  int _expires = 0;
  String _token = '';

  /// Whether the listener is bound.
  bool get isRunning => _server != null;

  /// Bound HTTP/HTTPS address, including the actual ephemeral port.
  Uri? get baseUri {
    final server = _server;
    return server == null
        ? null
        : Uri(scheme: _secure ? 'https' : 'http', host: server.address.address, port: server.port);
  }

  /// Unconsumed pairing code, or empty after expiry.
  String get currentPairingCode => TranslationClock.nowUs() < _expires ? _code : '';

  /// Current bearer credential, empty until the first exchange.
  String get activeToken => _token;

  /// Number of upgraded speech sockets.
  int get activeClientCount => _clients.length;

  /// Replaces the displayed code without clearing the failed-attempt window.
  String rotatePairingCode() {
    final old = _code;
    do {
      _code = _random.nextInt(1000000).toString().padLeft(6, '0');
    } while (_code == old);
    _expires = TranslationClock.nowUs() + const Duration(minutes: 5).inMicroseconds;
    return _code;
  }

  /// Binds locally unless an explicit LAN address with TLS or [allowInsecureLan] is supplied.
  Future<Uri> start({
    InternetAddress? address,
    int port = 18765,
    SecurityContext? securityContext,
    String tlsFingerprint = '',
    bool allowInsecureLan = false,
  }) {
    if (_server != null) return Future.syncValue(baseUri!);
    final bindAddr = address ?? InternetAddress.loopbackIPv4;
    if (!bindAddr.isLoopback && securityContext == null && !allowInsecureLan) {
      throw StateError('Non-loopback Companion bind requires TLS SecurityContext or explicit allowInsecureLan: true');
    }
    final generation = _generation;
    return _starting ??=
        _bind(
          bindAddr,
          port,
          generation,
          securityContext: securityContext,
          tlsFingerprint: normalizeTlsFingerprint(tlsFingerprint),
        ).whenComplete(() {
          if (_generation == generation) _starting = null;
        });
  }

  Future<Uri> _bind(
    InternetAddress address,
    int port,
    int generation, {
    SecurityContext? securityContext,
    String tlsFingerprint = '',
  }) async {
    if (_stopping != null) await _stopping;
    final secure = securityContext != null;
    final server = secure
        ? await HttpServer.bindSecure(address, port, securityContext)
        : await HttpServer.bind(address, port);
    if (generation != _generation) {
      final uri = Uri(scheme: secure ? 'https' : 'http', host: server.address.address, port: server.port);
      await server.close(force: true);
      return uri;
    }
    _server = server;
    _secure = secure;
    _tlsFingerprint = secure ? tlsFingerprint : '';
    rotatePairingCode();
    server.listen((req) => unawaited(_handle(req, server)));
    return baseUri!;
  }

  /// Revokes credentials and closes upgraded sockets as well as HTTP connections.
  Future<void> stop() {
    if (_starting == null && _stopping != null) return _stopping!;
    final generation = ++_generation;
    final pending = _starting;
    _starting = null;
    return _stopping = _stop(pending).whenComplete(() {
      if (_generation == generation) _stopping = null;
    });
  }

  Future<void> _stop(Future<Uri>? pending) async {
    final server = _server;
    _server = null;
    _token = _code = '';
    final clients = Map.of(_clients);
    _clients.clear();
    for (final token in _translations.keys.toList()) {
      token.cancel();
    }
    await Future.wait([
      if (pending != null) pending.then<void>((_) {}, onError: (Object _) {}),
      ..._speechCleanup,
      ..._translations.values,
      if (server != null) server.close(force: true),
      for (final entry in clients.entries) _close(entry.key, entry.value),
    ]);
  }

  Future<void> _close(WebSocket socket, TranslationCancelToken token) async {
    token.cancel();
    try {
      await socket.close(WebSocketStatus.goingAway);
    } on IOException {
      // Peer already disconnected.
    }
  }

  static bool _matches(String expected, Object? actual) {
    if (expected.isEmpty || actual is! String || actual.length != expected.length) return false;
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected.codeUnitAt(i) ^ actual.codeUnitAt(i);
    }
    return difference == 0;
  }

  Future<void> _handle(HttpRequest req, HttpServer listener) async {
    final response = req.response;
    Future<void> reply(TranslationJson body, [int status = 200]) async {
      response.statusCode = status;
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(body));
      await response.close();
    }

    Future<void> fail(int status) => reply({'ok': false, 'error': 'HTTP $status'}, status);
    try {
      final route = (req.method, req.uri.path);
      final info = {'version': '6.1.0', 'accelerator': accelerator};
      if (route == ('GET', '/v1/health')) {
        return await reply({...info, 'ok': true, 'status': 'ok', 'requires_pairing': requireAuth});
      }
      if (route == ('POST', '/v1/pair')) {
        final body = await _body(req);
        if (_server != listener) return;
        final now = TranslationClock.nowUs();
        _failures.removeWhere((time) => now - time >= Duration.microsecondsPerMinute);
        if (_failures.length >= 5) return await fail(429);
        if (!_matches(currentPairingCode, body['code'])) {
          _failures.add(now);
          return await fail(401);
        }
        _code = '';
        _token = List.generate(32, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
        return await reply({'ok': true, 'token': _token, 'tls_fingerprint': _tlsFingerprint});
      }
      final auth = req.headers[HttpHeaders.authorizationHeader];
      if (requireAuth && (_token.isEmpty || !_matches('Bearer $_token', auth?.join(',')))) return await fail(401);
      switch (route) {
        case ('GET', '/v1/capabilities'):
          return await reply({
            ...info,
            'speech': {
              'modes': ['streamingAsr', 'chunkedAsr'],
              'sample_rates': [16000],
              'supports_interim': true,
              'supports_native_final': true,
            },
            'text': {
              'supports_batch': true,
              'supports_context_window': true,
              'supports_glossary': true,
              'max_batch_items': 16,
              'max_batch_chars': 2000,
              'max_context_sentences': 5,
              'max_glossary_entries': 256,
            },
          });
        case ('GET', '/v1/models'):
          return await reply({'models': advertisedModels});
        case ('POST', '/v1/translate'):
          final translator = textTranslator;
          if (translator == null) return await fail(503);
          final body = await _body(req);
          if (_server != listener) return;
          final token = TranslationCancelToken();
          final cleanup = Completer<void>();
          _translations[token] = cleanup.future;
          try {
            final result = await _translate(translator, body, token);
            if (!token.isCancelled) await reply(result);
          } finally {
            unawaited(_translations.remove(token));
            cleanup.complete();
          }
          return;
        case ('GET', '/v1/speech'):
          final provider = speechProvider;
          if (provider == null) return await fail(503);
          if (!WebSocketTransformer.isUpgradeRequest(req)) return await fail(400);
          final socket = await WebSocketTransformer.upgrade(req);
          if (_server != listener) {
            await socket.close();
            return;
          }
          final cleanup = _speech(socket, provider);
          _speechCleanup.add(cleanup);
          try {
            await cleanup;
          } finally {
            _speechCleanup.remove(cleanup);
          }
          return;
        default:
          return await fail(404);
      }
    } on FormatException {
      if (_server == listener) await fail(400);
    } on Object {
      if (_server == listener) await fail(502);
    }
  }

  Future<TranslationJson> _body(HttpRequest req) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in req) {
      if (bytes.length + chunk.length > 262144) throw const FormatException();
      bytes.add(chunk);
    }
    return _map(jsonDecode(utf8.decode(bytes.takeBytes())));
  }

  TranslationJson _map(Object? value) => value is TranslationJson ? value : throw const FormatException();

  String _string(Object? value) => value is String && value.trim().isNotEmpty ? value : throw const FormatException();

  Map<String, String> _glossary(Object? value) {
    final terms = _map(value ?? const <String, Object?>{});
    if (terms.length > 256) throw const FormatException();
    return {for (final e in terms.entries) _string(e.key): _string(e.value)};
  }

  Future<TranslationJson> _translate(
    TextTranslator translator,
    TranslationJson body,
    TranslationCancelToken token,
  ) async {
    final rows = body['items'];
    if (rows is! List<Object?> || rows.isEmpty || rows.length > 16) throw const FormatException();
    final items = <TranslationItem>[];
    var chars = 0;
    for (final row in rows) {
      final item = _map(row);
      final text = _string(item['text']);
      chars += text.runes.length;
      if (chars > 2000) throw const FormatException();
      items.add(TranslationItem(id: _string(item['id']), text: text));
    }
    final context = _map(body['context'] ?? const <String, Object?>{});
    final recent = context['recent'] ?? const [];
    if (recent is! List<Object?> || recent.length > 5) throw const FormatException();
    final request = TranslationRequest(
      cancelToken: token,
      requestId: _string(body['request_id'] ?? 'companion'),
      epoch: const TranslationEpoch(),
      items: items,
      sourceLanguage: _string(body['source_language'] ?? 'auto'),
      targetLanguage: _string(body['target_language']),
      context: TranslationContext(
        roomTitle: context.containsKey('room_title') ? _string(context['room_title']) : '',
        streamerName: context.containsKey('streamer_name') ? _string(context['streamer_name']) : '',
        glossary: _glossary(context['glossary'] ?? body['glossary']),
        recentSentences: [
          for (final (i, row) in recent.indexed)
            CommittedSentence(
              utteranceId: '$i',
              sourceText: _string(_map(row)['source']),
              translatedText: _string(_map(row)['target']),
            ),
        ],
      ),
    );
    final results = <TranslationJson>[];
    var usage = const TranslationUsage();
    final cancelled = Completer<void>();
    token.addListener(cancelled.complete);
    final subscription = translator
        .translate(request)
        .map((event) {
          if (event is TranslationFailure) throw event.error;
          if (event is TranslationUsage) usage = event;
          if (event is TranslationResult) {
            results.add({
              'id': event.itemId,
              'text': event.translatedText,
              'detected_source_language': event.detectedSourceLanguage,
              'detected_language': event.detectedSourceLanguage,
            });
          }
          return event;
        })
        .listen(null);
    try {
      await Future.any([subscription.asFuture<void>(), cancelled.future]);
    } finally {
      token.removeListener(cancelled.complete);
      await subscription.cancel();
    }
    return {
      'translations': results,
      'usage': {
        'input_chars': usage.inputChars,
        'input_tokens': usage.inputTokens,
        'output_tokens': usage.outputTokens,
        'estimated_cost_cents': usage.estimatedCostCents,
        'is_server_confirmed': usage.isServerConfirmed,
      },
    };
  }

  Future<void> _speech(WebSocket socket, SpeechProvider provider) async {
    final token = _clients[socket] = TranslationCancelToken();
    SpeechSession? session;
    StreamSubscription<SpeechEvent>? events;
    var samples = 0;
    var sequence = 0;
    const epoch = TranslationEpoch();
    void send(TranslationJson data) {
      if (socket.readyState == WebSocket.open) socket.add(jsonEncode(data));
    }

    void error(Object _) => send({'type': 'error', 'message': 'Speech session failed'});
    try {
      await for (final Object? message in socket) {
        if (token.isCancelled) break;
        if (message is Uint8List && session != null) {
          if (message.length.isOdd || message.isEmpty) throw const FormatException();
          final start = samples * 1000000 ~/ 16000;
          final end = samples + message.length ~/ 2;
          await session.send(
            TimedAudioFrame(
              epoch: epoch,
              sequence: sequence++,
              sampleIndex: samples,
              mediaStartUs: MediaTimeUs(start),
              durationUs: end * 1000000 ~/ 16000 - start,
              format: AudioFormat.pcm16kMono,
              data: message,
            ),
          );
          samples = end;
          continue;
        }
        if (message is! String) throw const FormatException();
        final config = _map(jsonDecode(message));
        if (session == null) {
          if (config['type'] != 'session.start' ||
              config['sample_rate'] != 16000 ||
              config['channels'] != 1 ||
              config['encoding'] != 'pcmS16le') {
            throw const FormatException();
          }
          session = await provider.open(
            SpeechRequest(
              epoch: epoch,
              mode: switch (config['mode']) {
                'streamingAsr' => SpeechMode.streamingAsr,
                'chunkedAsr' => SpeechMode.chunkedAsr,
                _ => throw const FormatException(),
              },
              sourceLanguage: _string(config['source_language'] ?? 'auto'),
              targetLanguage: _string(config['target_language'] ?? 'zh-CN'),
              model: config.containsKey('model') ? _string(config['model']) : '',
              glossary: _glossary(config['glossary']),
              silenceGateLevel: SilenceGateLevel.values.byName(_string(config['silence_gate'] ?? 'standard')),
              cancelToken: token,
            ),
          );
          events = session.events.listen((event) {
            final data = _event(event);
            if (data != null) send(data);
          }, onError: error);
        } else if (config['type'] == 'input.commit') {
          await session.finishInput();
        } else if (config['type'] == 'session.end') {
          break;
        } else {
          throw const FormatException();
        }
      }
    } on Object catch (e) {
      error(e);
    } finally {
      _clients.remove(socket);
      try {
        try {
          await _close(socket, token);
        } finally {
          try {
            await events?.cancel();
          } finally {
            await session?.cancel();
          }
        }
      } on Object {
        // The socket has already been upgraded. Cleanup errors cannot be sent as HTTP replies.
      }
    }
  }

  TranslationJson? _event(SpeechEvent e) => switch (e) {
    SpeechPartial() => {
      'type': 'partial',
      'utterance_id': e.utteranceId,
      'text': e.text,
      'revision': e.revision,
      'start_us': e.startUs,
      'end_us': e.endUs,
      'no_speech_prob': e.noSpeechProb,
      'avg_logprob': e.avgLogProb,
      'compression_ratio': e.compressionRatio,
    },
    SpeechFinal() => {
      'type': 'final',
      'utterance_id': e.utteranceId,
      'text': e.text,
      'language': e.detectedLanguage,
      'native_final': e.isNativeFinal,
      'start_us': e.startUs,
      'end_us': e.endUs,
      'no_speech_prob': e.noSpeechProb,
      'avg_logprob': e.avgLogProb,
      'compression_ratio': e.compressionRatio,
    },
    SpeechTranslation() => {
      'type': 'translation',
      'utterance_id': e.utteranceId,
      'revision': e.revision,
      'source_text': e.sourceText,
      'target_text': e.targetText,
      'is_final': e.isFinal,
      'start_us': e.startUs,
      'end_us': e.endUs,
      'no_speech_prob': e.noSpeechProb,
    },
    SpeechEndpoint() => {'type': 'endpoint', 'utterance_id': e.utteranceId, 'start_us': e.mediaTimeUs},
    SpeechFailure() => {'type': 'error', 'message': e.error.kind.name},
    SpeechUsage() => null,
  };
}
