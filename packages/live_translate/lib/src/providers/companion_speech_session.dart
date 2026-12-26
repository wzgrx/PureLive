part of 'companion_client.dart';

final class _CompanionSpeechSession implements SpeechSession {
  new(this._duplex, {required this.expectedFormat, this.cancelToken}) {
    cancelToken?.addListener(_onExternalCancelled);
    _sub = _duplex.frames.listen(
      _onFrame,
      onError: (Object e) {
        if (!_events.isClosed) {
          _events.add(
            SpeechFailure(
              e is TranslationError
                  ? e
                  : const TranslationError(TranslationErrorKind.network, 'Companion WS 连接中断', retryable: true),
            ),
          );
        }
      },
      onDone: _closeEventsSafely,
    );
  }

  final TranslationSocketDuplex _duplex;
  final AudioFormat expectedFormat;
  final TranslationCancelToken? cancelToken;
  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>();
  StreamSubscription<List<int>>? _sub;
  bool _closed = false;

  void _onExternalCancelled() {
    if (_closed) return;
    _closed = true;
    unawaited(_duplex.close().catchError((Object _) {}));
    _closeEventsSafely();
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  void sendConfig(TranslationJson payload) {
    if (_closed) return;
    final text = jsonEncode(payload);
    if (_duplex is TranslationTextDuplex) {
      _duplex.sendText(text);
    } else {
      _duplex.write(utf8.encode(text));
    }
  }

  Future<void> sendConfigAsync(TranslationJson payload) async {
    if (_closed) return;
    final text = jsonEncode(payload);
    if (_duplex is BackpressureDuplex) {
      await _duplex.sendTextAsync(text);
    } else if (_duplex is TranslationTextDuplex) {
      _duplex.sendText(text);
    } else {
      _duplex.write(utf8.encode(text));
    }
  }

  void _onFrame(List<int> raw) {
    if (_closed || _events.isClosed) return;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! TranslationJson) return;
      final type = safeJsonString(decoded['type']) ?? '';
      final uid = safeJsonString(decoded['utterance_id']) ?? 'u0';
      final startRaw = safeJsonInt(decoded['start_us']);
      final endRaw = safeJsonInt(decoded['end_us']);
      final startUs = startRaw != null && startRaw >= 0 ? MediaTimeUs(startRaw) : null;
      final endUs = endRaw != null && endRaw >= 0 ? MediaTimeUs(endRaw) : null;
      final noSpeech = safeJsonDouble(decoded['no_speech_prob']);
      final avgLogProb = safeJsonDouble(decoded['avg_logprob']);
      final compression = safeJsonDouble(decoded['compression_ratio']);

      switch (type) {
        case 'partial':
          _events.add(
            SpeechPartial(
              utteranceId: uid,
              revision: safeJsonInt(decoded['revision']) ?? 0,
              text: safeJsonString(decoded['text']) ?? '',
              startUs: startUs,
              endUs: endUs,
              noSpeechProb: noSpeech,
              avgLogProb: avgLogProb,
              compressionRatio: compression,
            ),
          );
        case 'final':
          _events.add(
            SpeechFinal(
              utteranceId: uid,
              text: safeJsonString(decoded['text']) ?? '',
              startUs: startUs,
              endUs: endUs,
              isNativeFinal: decoded['native_final'] != false,
              noSpeechProb: noSpeech,
              avgLogProb: avgLogProb,
              compressionRatio: compression,
              detectedLanguage: safeJsonString(decoded['language']) ?? '',
            ),
          );
        case 'translation':
          _events.add(
            SpeechTranslation(
              utteranceId: uid,
              revision: safeJsonInt(decoded['revision']) ?? 0,
              sourceText: safeJsonString(decoded['source_text']),
              targetText: safeJsonString(decoded['target_text']) ?? '',
              isFinal: decoded['is_final'] == true,
              startUs: startUs,
              endUs: endUs,
              noSpeechProb: noSpeech,
            ),
          );
        case 'endpoint':
          _events.add(SpeechEndpoint(utteranceId: uid, mediaTimeUs: startUs ?? const MediaTimeUs(0)));
        case 'error':
          _events.add(
            SpeechFailure(
              TranslationError(TranslationErrorKind.protocol, safeJsonString(decoded['message']) ?? 'Companion 推理错误'),
            ),
          );
      }
    } on FormatException {
      _events.add(
        const SpeechFailure(TranslationError(TranslationErrorKind.protocol, 'Companion WebSocket 返回了非法 JSON 帧')),
      );
    }
  }

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed || (cancelToken?.isCancelled ?? false)) return;
    if (frame.format != expectedFormat) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        'Companion 音频帧格式不匹配: 期望 $expectedFormat，收到 ${frame.format}',
      );
    }
    if (_duplex is BackpressureDuplex) {
      await _duplex.writeAsync(frame.data);
    } else {
      _duplex.write(frame.data);
    }
  }

  @override
  Future<void> finishInput() async {
    if (_closed || (cancelToken?.isCancelled ?? false)) return;
    await sendConfigAsync({'type': 'input.commit'});
  }

  @override
  Future<void> cancel() async {
    cancelToken?.removeListener(_onExternalCancelled);
    if (_closed) {
      try {
        await _sub?.cancel();
      } on Object {
        // Ignore cancel errors.
      }
      _closeEventsSafely();
      return;
    }
    try {
      sendConfig({'type': 'session.end'});
    } on Object {
      // Best-effort end frame before closing socket.
    }
    _closed = true;
    try {
      await _sub?.cancel();
    } on Object {
      // Ignore cancel errors.
    }
    try {
      await _duplex.close();
    } on Object {
      // Ignore close errors.
    }
    _closeEventsSafely();
  }

  void _closeEventsSafely() {
    if (!_events.isClosed) unawaited(_events.close());
  }
}

final class _IoWebSocketDuplex implements BackpressureDuplex {
  new(this._ws, this._client, {TranslationCancelToken? cancelToken})
    : _writer = BoundedWebSocketWriter(_ws, isCancelled: cancelToken == null ? null : () => cancelToken.isCancelled);

  final WebSocket _ws;
  final HttpClient _client;
  final BoundedWebSocketWriter _writer;

  static Future<_IoWebSocketDuplex> connect(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 10),
    String expectedTlsFingerprint = '',
    TranslationCancelToken? cancelToken,
  }) async {
    final client = createPinnedHttpClient(expectedTlsFingerprint: expectedTlsFingerprint);
    try {
      final ws = await WebSocket.connect(uri.toString(), headers: headers, customClient: client).timeout(timeout);
      return _IoWebSocketDuplex(ws, client, cancelToken: cancelToken);
    } on TimeoutException {
      client.close(force: true);
      throw const TranslationError(TranslationErrorKind.timeout, 'WebSocket 连接超时', retryable: true);
    } on HandshakeException catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.authentication,
        'WebSocket TLS 握手失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
      );
    } on WebSocketException catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.protocol,
        'WebSocket 协议错误: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on SocketException catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.network,
        'WebSocket 连接失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on Object catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.network,
        'WebSocket 连接异常: ${TranslationSyncIsolation.redactDiagnostic(e.toString())}',
        retryable: true,
      );
    }
  }

  @override
  Stream<List<int>> get frames => _ws.map((event) => event is String ? utf8.encode(event) : (event as List<int>));

  @override
  void write(List<int> data) => _ws.add(data);

  @override
  void sendText(String text) => _ws.add(text);

  @override
  Future<void> writeAsync(List<int> data) => _writer.sendPayload(data, data.length);

  @override
  Future<void> sendTextAsync(String text) => _writer.sendPayload(text, utf8.encode(text).length);

  @override
  Future<void> close() async {
    _writer.markClosed();
    try {
      await _ws.close();
    } finally {
      _client.close(force: true);
    }
  }
}
