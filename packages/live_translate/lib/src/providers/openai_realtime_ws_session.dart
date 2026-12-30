part of 'openai_compatible_speech.dart';

/// Streaming WebSocket session for cloud ASR and direct translation.
final class _StreamingSpeechWsSession implements SpeechSession {
  new({
    required this.duplex,
    required this.provider,
    required this.request,
    required this.protocol,
    required this.model,
  }) {
    request.cancelToken?.addListener(_onExternalCancelled);
    _sub = duplex.frames.listen(
      _onFrame,
      onError: (Object e) {
        if (_closed) return;
        _events.add(
          SpeechFailure(
            e is TranslationError
                ? e
                : const TranslationError(TranslationErrorKind.network, '流式语音 WebSocket 连接中断', retryable: true),
          ),
        );
        _onExternalCancelled();
      },
      onDone: _onExternalCancelled,
      cancelOnError: true,
    );
    final limit = provider.capabilities.maxSessionDuration;
    if (limit != null) {
      _rotation = Timer(limit, () {
        if (_closed) return;
        _emitEstimatedStreamingUsageIfNeeded(force: true);
        _events.add(
          const SpeechFailure(TranslationError(TranslationErrorKind.timeout, '流式语音会话到期，请重新连接', retryable: true)),
        );
        _onExternalCancelled();
      });
    }
  }

  static const int _maxTrackedItems = 64;

  final TranslationSocketDuplex duplex;
  final OpenAiCompatibleSpeechProvider provider;
  final SpeechRequest request;
  final RealtimeSpeechProtocol protocol;
  final String model;
  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>();
  StreamSubscription<List<int>>? _sub;
  final LinkedHashMap<String, StringBuffer> _deltas = LinkedHashMap();
  final Map<String, int> _revisions = {};
  final LinkedHashMap<String, String> _transcriptByItemId = LinkedHashMap();
  final LinkedHashMap<String, String> _responseToSourceItemId = LinkedHashMap();
  final LinkedHashMap<String, ({String outputItemId, String targetText, int revision})>
  _completedTranslationsBySourceId = LinkedHashMap();
  Timer? _rotation;
  final Set<String> _emittedFinalIds = {};
  int _fallbackUtterance = 0;
  int _deepgramSegment = 0;
  int _sentAudioUs = 0;
  int _unbilledAudioUs = 0;
  bool _closed = false;

  bool _firstFinal(String id) {
    if (!_emittedFinalIds.add(id)) return false;
    if (_emittedFinalIds.length > _maxTrackedItems) _emittedFinalIds.remove(_emittedFinalIds.first);
    return true;
  }

  bool _acceptRealtimeFinal(String kind, String serverId) {
    if (serverId.isNotEmpty) {
      return _firstFinal('$kind:$serverId');
    }
    // Keep the fallback ID stable across deltas until this utterance completes.
    _fallbackUtterance++;
    return true;
  }

  void _onExternalCancelled() {
    request.cancelToken?.removeListener(_onExternalCancelled);
    if (_closed) return;
    _closed = true;
    _rotation?.cancel();
    _clearPartialState();
    unawaited(duplex.close().catchError((Object _) {}));
    if (!_events.isClosed) unawaited(_events.close());
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  Future<void> _sendJsonAsync(TranslationJson payload) async {
    if (_closed || (request.cancelToken?.isCancelled ?? false)) return;
    final raw = jsonEncode(payload);
    if (duplex is BackpressureDuplex) {
      await (duplex as BackpressureDuplex).sendTextAsync(raw);
    } else if (duplex is TranslationTextDuplex) {
      (duplex as TranslationTextDuplex).sendText(raw);
    } else {
      duplex.write(utf8.encode(raw));
    }
  }

  Future<void> sendSessionInitAsync() async {
    if (protocol == RealtimeSpeechProtocol.deepgramNova3) return;
    final langHint = _asrLanguageHint(request);
    if (protocol == RealtimeSpeechProtocol.dashscopeQwenRealtime) {
      await _sendJsonAsync({
        'type': 'session.update',
        'session': {
          'input_audio_format': 'pcm',
          'sample_rate': 16000,
          'input_audio_transcription': {if (langHint.isNotEmpty) 'language': langHint},
          'turn_detection': {'type': 'server_vad'},
        },
      });
      return;
    }
    if (protocol == RealtimeSpeechProtocol.openaiRealtime) {
      if (request.mode == SpeechMode.streamingAsr) {
        await _sendJsonAsync({
          'type': 'session.update',
          'session': {
            'type': 'transcription',
            'audio': {
              'input': {
                'format': {'type': 'audio/pcm', 'rate': request.format.sampleRate},
                'transcription': {
                  'model': model,
                  if (langHint.isNotEmpty) 'language': langHint,
                  if (request.prompt.isNotEmpty) 'prompt': request.prompt,
                },
                'turn_detection': {'type': 'server_vad', 'silence_duration_ms': 550},
              },
            },
          },
        });
      } else {
        await _sendJsonAsync({
          'type': 'session.update',
          'session': {
            'type': 'realtime',
            'output_modalities': ['text'],
            'instructions':
                'Translate all incoming audio accurately into ${request.targetLanguage}. Output ONLY the translation.',
            'audio': {
              'input': {
                'format': {'type': 'audio/pcm', 'rate': request.format.sampleRate},
                'transcription': {'model': 'gpt-4o-mini-transcribe', if (langHint.isNotEmpty) 'language': langHint},
                'turn_detection': {'type': 'server_vad', 'silence_duration_ms': 550},
              },
            },
          },
        });
      }
      return;
    }

    await _sendJsonAsync({
      'type': 'session.update',
      'session': {
        'model': model,
        'mode': request.mode.name,
        'input_audio_format': request.format.encoding.name,
        'sample_rate': request.format.sampleRate,
        'source_language': langHint.isEmpty ? 'auto' : langHint,
        'target_language': request.targetLanguage,
      },
    });
  }

  void _onFrame(List<int> raw) {
    if (_closed || _events.isClosed) return;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! TranslationJson) return;
      final type = safeJsonString(decoded['type']) ?? '';
      final rawItemId = safeJsonString(decoded['item_id'])?.trim() ?? '';
      final serverId = rawItemId.isNotEmpty ? rawItemId : (safeJsonString(decoded['utterance_id'])?.trim() ?? '');
      final itemId = serverId.isEmpty ? 'rt_$_fallbackUtterance' : serverId;

      switch (type) {
        case 'Results':
          if (protocol == RealtimeSpeechProtocol.deepgramNova3) _onDeepgramResult(decoded);
        case 'conversation.item.added':
        case 'conversation.item.created':
        case 'response.output_item.added':
          final itemObj = decoded['item'];
          final createdId = itemObj is TranslationJson
              ? safeJsonString(itemObj['id'])
              : safeJsonString(decoded['item_id']);
          final linkedSourceId =
              safeJsonString(decoded['previous_item_id']) ??
              safeJsonString(decoded['source_item_id']) ??
              (itemObj is TranslationJson
                  ? (safeJsonString(itemObj['previous_item_id']) ?? safeJsonString(itemObj['source_item_id']))
                  : null);
          if (createdId != null && linkedSourceId != null && linkedSourceId.isNotEmpty) {
            _responseToSourceItemId[createdId] = linkedSourceId;
            while (_responseToSourceItemId.length > _maxTrackedItems) {
              _responseToSourceItemId.remove(_responseToSourceItemId.keys.first);
            }
          }
        case 'conversation.item.input_audio_transcription.text':
          final text = (safeJsonString(decoded['text']) ?? '') + (safeJsonString(decoded['stash']) ?? '');
          if (text.isNotEmpty) _emitPartial(itemId, text);
        case 'conversation.item.input_audio_transcription.delta':
          final delta = safeJsonString(decoded['delta']) ?? '';
          final buf = _touchBuffer(itemId)..write(delta);
          _emitPartial(itemId, buf.toString());
        case 'conversation.item.input_audio_transcription.completed':
          final transcript =
              safeJsonString(decoded['transcript'])?.trim() ?? _deltas.remove(itemId)?.toString().trim() ?? '';
          _deltas.remove(itemId);
          _revisions.remove(itemId);
          if (transcript.isNotEmpty && _acceptRealtimeFinal('source', serverId)) {
            if (request.mode == SpeechMode.directTranslation) {
              final pendingOut = _completedTranslationsBySourceId.remove(itemId);
              if (pendingOut != null) {
                _responseToSourceItemId.remove(pendingOut.outputItemId);
                _events.add(
                  SpeechTranslation(
                    utteranceId: pendingOut.outputItemId,
                    revision: pendingOut.revision + 1,
                    sourceText: transcript,
                    targetText: pendingOut.targetText,
                    isFinal: true,
                  ),
                );
              } else {
                _transcriptByItemId[itemId] = transcript;
                while (_transcriptByItemId.length > _maxTrackedItems) {
                  _transcriptByItemId.remove(_transcriptByItemId.keys.first);
                }
              }
            } else {
              _events.add(SpeechFinal(utteranceId: itemId, text: transcript));
            }
          }
        case 'conversation.item.input_audio_transcription.failed':
          _deltas.remove(itemId);
          _revisions.remove(itemId);
          final errObj = decoded['error'];
          final msg = errObj is TranslationJson ? safeJsonString(errObj['message']) ?? '实时转写失败' : '实时转写失败';
          _events.add(SpeechFailure(TranslationError(TranslationErrorKind.protocol, msg)));
        case 'response.output_text.delta':
        case 'response.text.delta':
        case 'translation.delta':
          final delta = safeJsonString(decoded['delta']) ?? '';
          final buf = _touchBuffer(itemId)..write(delta);
          final rev = (_revisions[itemId] ?? 0) + 1;
          _revisions[itemId] = rev;
          final sourceText = _resolveCorrelatedSource(decoded, itemId, consume: false);
          _events.add(
            SpeechTranslation(
              utteranceId: itemId,
              revision: rev,
              sourceText: sourceText,
              targetText: buf.toString(),
              isFinal: false,
            ),
          );
        case 'response.output_text.done':
        case 'response.text.done':
        case 'translation.done':
          final text = safeJsonString(decoded['text'])?.trim() ?? _deltas.remove(itemId)?.toString().trim() ?? '';
          final rev = (_revisions.remove(itemId) ?? 0) + 1;
          _deltas.remove(itemId);
          if (text.isEmpty || !_acceptRealtimeFinal('output', serverId)) return;
          final linkedSourceId = _findLinkedSourceId(decoded, itemId);
          final sourceText = _resolveCorrelatedSource(decoded, itemId, consume: true);
          if (text.isNotEmpty) {
            if (request.mode == SpeechMode.directTranslation && sourceText == null && linkedSourceId != null) {
              _completedTranslationsBySourceId[linkedSourceId] = (
                outputItemId: itemId,
                targetText: text,
                revision: rev,
              );
              while (_completedTranslationsBySourceId.length > _maxTrackedItems) {
                _completedTranslationsBySourceId.remove(_completedTranslationsBySourceId.keys.first);
              }
            }
            _events.add(
              SpeechTranslation(
                utteranceId: itemId,
                revision: rev,
                sourceText: sourceText,
                targetText: text,
                isFinal: true,
              ),
            );
          }
        case 'response.done':
          final respObj = decoded['response'];
          final usage = respObj is TranslationJson ? respObj['usage'] : decoded['usage'];
          if (usage is TranslationJson) {
            final inTok = safeJsonInt(usage['input_tokens']) ?? 0;
            final outTok = safeJsonInt(usage['output_tokens']) ?? 0;
            final audioSec = _unbilledAudioUs / 1000000.0;
            _unbilledAudioUs = 0;
            _events.add(
              SpeechUsage(
                audioSeconds: audioSec,
                billedAudioSeconds: audioSec,
                inputTokens: inTok,
                outputTokens: outTok,
                estimatedCostCents: provider.mode == TranslationMode.cloudByok
                    ? (audioSec / 60.0) * provider.centsPerMinute
                    : 0.0,
                isServerConfirmed: true,
              ),
            );
          }
        case 'error':
          _clearPartialState();
          final errObj = decoded['error'];
          final msg = errObj is TranslationJson
              ? safeJsonString(errObj['message']) ?? '流式语音协议错误'
              : safeJsonString(decoded['message']) ?? '流式语音协议错误';
          _events.add(SpeechFailure(TranslationError(TranslationErrorKind.protocol, msg)));
      }
    } on FormatException {
      _events.add(const SpeechFailure(TranslationError(TranslationErrorKind.protocol, '流式语音 WebSocket 返回了非法 JSON 帧')));
    }
  }

  void _emitPartial(String id, String text) {
    final revision = (_revisions[id] ?? 0) + 1;
    _revisions[id] = revision;
    if (_revisions.length > _maxTrackedItems) _revisions.remove(_revisions.keys.first);
    _events.add(SpeechPartial(utteranceId: id, revision: revision, text: text));
  }

  void _onDeepgramResult(TranslationJson frame) {
    if (frame['channel'] case {'alternatives': [{'transcript': final String transcript}, ...]}) {
      final text = transcript.trim();
      if (text.isEmpty) return;
      final id = 'dg_${frame['start'] ?? _deepgramSegment}';
      if (frame['is_final'] == true || frame['speech_final'] == true) {
        if (!_firstFinal(id)) return;
        _deepgramSegment++;
        _revisions.remove(id);
        _events.add(SpeechFinal(utteranceId: id, text: text));
      } else {
        _emitPartial(id, text);
      }
    }
  }

  StringBuffer _touchBuffer(String itemId) {
    final existing = _deltas.remove(itemId);
    final buf = existing ?? StringBuffer();
    _deltas[itemId] = buf;
    while (_deltas.length > _maxTrackedItems) {
      final oldestKey = _deltas.keys.first;
      _deltas.remove(oldestKey);
      _revisions.remove(oldestKey);
    }
    return buf;
  }

  String? _findLinkedSourceId(TranslationJson decoded, String itemId) =>
      safeJsonString(decoded['source_item_id']) ??
      safeJsonString(decoded['previous_item_id']) ??
      _responseToSourceItemId[itemId] ??
      (_transcriptByItemId.containsKey(itemId) ? itemId : null);

  String? _resolveCorrelatedSource(TranslationJson decoded, String itemId, {required bool consume}) {
    final inline = safeJsonString(decoded['source_text'])?.trim();
    if (inline != null && inline.isNotEmpty) {
      if (consume) _responseToSourceItemId.remove(itemId);
      return inline;
    }
    final linkedId = _findLinkedSourceId(decoded, itemId);
    if (linkedId == null) return null;
    final found = consume ? _transcriptByItemId.remove(linkedId) : _transcriptByItemId[linkedId];
    if (consume && found != null) _responseToSourceItemId.remove(itemId);
    return found;
  }

  void _clearPartialState() {
    _deltas.clear();
    _revisions.clear();
    _transcriptByItemId.clear();
    _responseToSourceItemId.clear();
    _completedTranslationsBySourceId.clear();
  }

  void _emitEstimatedStreamingUsageIfNeeded({bool force = false}) {
    if (_events.isClosed || _unbilledAudioUs <= 0) return;
    if (!force && _unbilledAudioUs < 5000000) return;
    final seconds = _unbilledAudioUs / 1000000.0;
    _unbilledAudioUs = 0;
    _events.add(
      SpeechUsage(
        audioSeconds: seconds,
        billedAudioSeconds: seconds,
        estimatedCostCents: provider.mode == TranslationMode.cloudByok
            ? (seconds / 60.0) * provider.centsPerMinute
            : 0.0,
      ),
    );
  }

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed || (request.cancelToken?.isCancelled ?? false)) return;
    if (frame.format != request.format || frame.format.encoding != AudioEncoding.pcmS16le) {
      throw TranslationError(TranslationErrorKind.unsupportedFormat, '流式语音会话仅接受 ${request.format}，拒绝 ${frame.format}');
    }
    if (protocol == RealtimeSpeechProtocol.deepgramNova3) {
      if (duplex case final BackpressureDuplex writer) {
        await writer.writeAsync(frame.data);
      } else {
        duplex.write(frame.data);
      }
    } else {
      await _sendJsonAsync({'type': 'input_audio_buffer.append', 'audio': base64Encode(frame.data)});
    }
    _sentAudioUs += frame.durationUs;
    _unbilledAudioUs += frame.durationUs;
    _emitEstimatedStreamingUsageIfNeeded();
  }

  @override
  Future<void> finishInput() async {
    if (_closed || (request.cancelToken?.isCancelled ?? false)) return;
    await _sendJsonAsync({
      'type': protocol == RealtimeSpeechProtocol.deepgramNova3 ? 'Finalize' : 'input_audio_buffer.commit',
    });
    _emitEstimatedStreamingUsageIfNeeded(force: true);
  }

  @override
  Future<void> cancel() async {
    request.cancelToken?.removeListener(_onExternalCancelled);
    if (_closed) {
      try {
        await _sub?.cancel();
      } on Object {
        // Ignore cancel errors.
      }
      if (!_events.isClosed) unawaited(_events.close());
      return;
    }
    _emitEstimatedStreamingUsageIfNeeded(force: true);
    _closed = true;
    _rotation?.cancel();
    _clearPartialState();
    try {
      await _sub?.cancel();
    } on Object {
      // Ignore cancel errors.
    }
    try {
      await duplex.close();
    } on Object {
      // Ignore close errors.
    }
    if (!_events.isClosed) unawaited(_events.close());
  }

  int get totalSentAudioUs => _sentAudioUs;
}

final class _SpeechWebSocketDuplex implements BackpressureDuplex {
  new(this._ws, {TranslationCancelToken? cancelToken})
    : _writer = BoundedWebSocketWriter(_ws, isCancelled: cancelToken == null ? null : () => cancelToken.isCancelled);

  final WebSocket _ws;
  final BoundedWebSocketWriter _writer;

  static Future<_SpeechWebSocketDuplex> connect(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 10),
    TranslationCancelToken? cancelToken,
  }) async {
    final client = HttpClient()
      ..findProxy = (u) => isLoopbackUri(u) ? 'DIRECT' : HttpClient.findProxyFromEnvironment(u);
    final future = Future<WebSocket>.sync(
      () => WebSocket.connect(uri.toString(), headers: headers, customClient: client),
    );
    var connected = false;
    try {
      final ws = await future.timeout(timeout);
      ws.pingInterval = const Duration(seconds: 20);
      final duplex = _SpeechWebSocketDuplex(ws, cancelToken: cancelToken);
      connected = true;
      return duplex;
    } on TimeoutException {
      throw const TranslationError(TranslationErrorKind.timeout, '流式语音 WebSocket 连接超时', retryable: true);
    } on HandshakeException catch (e) {
      throw TranslationError(
        TranslationErrorKind.authentication,
        '流式语音 TLS 握手失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
      );
    } on WebSocketException catch (e) {
      throw TranslationError(
        TranslationErrorKind.protocol,
        '流式语音 WebSocket 协议错误: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on SocketException catch (e) {
      throw TranslationError(
        TranslationErrorKind.network,
        '流式语音 WebSocket 连接失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on Object catch (e) {
      throw TranslationError(
        TranslationErrorKind.network,
        '流式语音 WebSocket 连接异常: ${TranslationSyncIsolation.redactDiagnostic(e.toString())}',
        retryable: true,
      );
    } finally {
      if (!connected) {
        unawaited(future.then((lateWs) => lateWs.close(), onError: (Object _) {}));
      }
      client.close(force: !connected);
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
  Future<void> close() {
    _writer.markClosed();
    return _ws.close();
  }
}
