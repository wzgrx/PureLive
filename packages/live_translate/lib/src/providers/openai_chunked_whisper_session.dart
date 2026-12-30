part of 'openai_compatible_speech.dart';

/// Chunked HTTP ASR session for multipart transcriptions and chat input audio.
///
/// Supports optional [vadAssistedFlush] using [ZeroBloatLocalVad.lowLatency] to
/// flush immediately on natural speech pauses and bounded pipelined uploads so
/// incoming audio frames never stall while an HTTP upload is in flight.
final class _ChunkedWhisperSession implements SpeechSession {
  new({
    required this.provider,
    required this.request,
    required this.flushDurationUs,
    this.vadAssistedFlush = false,
    this.minVadFlushDurationUs = 750000,
    this.maxConcurrentUploads = 2,
  }) : _vad = vadAssistedFlush && request.format.encoding == AudioEncoding.pcmS16le
           ? ZeroBloatLocalVad.lowLatency(level: request.silenceGateLevel)
           : null {
    _validateChatEncoding(request.format.encoding);
    request.cancelToken?.addListener(_onExternalCancelled);
  }

  final OpenAiCompatibleSpeechProvider provider;
  final SpeechRequest request;
  final int flushDurationUs;
  final bool vadAssistedFlush;
  final int minVadFlushDurationUs;
  final int maxConcurrentUploads;
  final ZeroBloatLocalVad? _vad;

  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>();
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  final ListQueue<Future<void>> _inFlightUploads = ListQueue();
  final Map<int, List<SpeechEvent>> _completedSlots = {};
  int _nextUploadSlot = 0;
  int _nextEmitSlot = 0;
  MediaTimeUs? _chunkStartUs;
  MediaTimeUs? _expectedNextMediaUs;
  int _bufferedDurationUs = 0;
  bool _bufferedHasSpeech = false;
  bool _pendingVadEndOfSpeech = false;
  bool _cancelled = false;
  final TranslationCancelToken _sessionCancelToken = TranslationCancelToken();

  void _validateChatEncoding(AudioEncoding encoding) {
    if (provider.wireProtocol == SpeechWireProtocol.chatInputAudio && encoding != AudioEncoding.pcmS16le) {
      throw const TranslationError(TranslationErrorKind.unsupportedFormat, '聊天音频输入仅接受 PCM16 音频');
    }
  }

  void _onExternalCancelled() {
    _cancelled = true;
    _sessionCancelToken.cancel();
    _completedSlots.clear();
    _pendingVadEndOfSpeech = false;
    _buffer.clear();
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_cancelled) return;
    _validateChatEncoding(frame.format.encoding);
    final isPcm = frame.format.encoding == AudioEncoding.pcmS16le;
    final isAac = frame.format.encoding == AudioEncoding.aac;
    if (frame.format != request.format || (!isPcm && !isAac)) {
      throw TranslationError(TranslationErrorKind.unsupportedFormat, '语音分块上传仅接受 ${request.format}，拒绝 ${frame.format}');
    }

    final hasTimeGap =
        _expectedNextMediaUs != null && (frame.mediaStartUs.us - _expectedNextMediaUs!.us).abs() > 250000;
    if ((frame.discontinuity || hasTimeGap) && _buffer.isNotEmpty) {
      await _flushChunk();
    }

    final vad = _vad;
    if (vad != null) {
      final decision = vad.processFrame(frame);
      if (decision.isSpeech) {
        _bufferedHasSpeech = true;
        _pendingVadEndOfSpeech = false;
      }
      if (decision.isEndOfSpeech && _bufferedHasSpeech) {
        _pendingVadEndOfSpeech = true;
      }
    }

    _chunkStartUs ??= frame.mediaStartUs;
    _buffer.add(frame.data);
    _bufferedDurationUs += frame.durationUs;
    _expectedNextMediaUs = MediaTimeUs(frame.mediaStartUs.us + frame.durationUs);

    final shouldEarlyFlush =
        _pendingVadEndOfSpeech && _bufferedHasSpeech && _bufferedDurationUs >= minVadFlushDurationUs;
    if (shouldEarlyFlush || _bufferedDurationUs >= flushDurationUs) {
      await _flushChunk();
    }
  }

  @override
  Future<void> finishInput() async {
    if (_cancelled) return;
    if (_buffer.isNotEmpty) await _flushChunk();
    while (_inFlightUploads.isNotEmpty && !_cancelled) {
      final pending = _inFlightUploads.first;
      await pending;
    }
  }

  Future<void> _flushChunk() async {
    if (_cancelled || _buffer.isEmpty) return;
    final startUs = _chunkStartUs ?? const MediaTimeUs(0);
    final durationUs = _bufferedDurationUs;
    _chunkStartUs = null;
    _expectedNextMediaUs = null;
    _bufferedDurationUs = 0;
    _pendingVadEndOfSpeech = false;
    if (_vad != null && !_bufferedHasSpeech) {
      _buffer.clear();
      return;
    }
    final pcm = _buffer.takeBytes();
    _bufferedHasSpeech = false;

    final slot = _nextUploadSlot++;
    if (!vadAssistedFlush || maxConcurrentUploads <= 1) {
      await _uploadAndEmitOrdered(slot: slot, pcm: pcm, startUs: startUs, durationUs: durationUs);
      return;
    }

    while (_inFlightUploads.length >= maxConcurrentUploads && !_cancelled) {
      await _inFlightUploads.first;
    }
    if (_cancelled) return;

    late final Future<void> uploadFuture;
    uploadFuture = _uploadAndEmitOrdered(slot: slot, pcm: pcm, startUs: startUs, durationUs: durationUs).whenComplete(
      () {
        _inFlightUploads.remove(uploadFuture);
      },
    );
    _inFlightUploads.addLast(uploadFuture);
  }

  static String _effectivePrompt(SpeechRequest request) {
    final prompt = request.prompt.trim();
    if (prompt.isNotEmpty || request.glossary.isEmpty) return prompt;

    final separators = RegExp(r'[,\x00-\x1f\x7f-\x9f\u2028\u2029]+');
    final terms = <String>{};
    var length = 0;
    for (final raw in request.glossary.entries.expand((entry) => [entry.key, entry.value])) {
      final term = raw.replaceAll(separators, ' ').trim();
      if (term.isEmpty || terms.contains(term)) continue;
      final nextLength = length + (terms.isEmpty ? 0 : 2) + term.length;
      if (nextLength > 180) continue;
      terms.add(term);
      length = nextLength;
      if (terms.length == 16) break;
    }
    return terms.join(', ');
  }

  static String _chatTranscript(TranslationJson decoded) {
    if (decoded case {'choices': [{'message': {'content': final content}}, ...]}) {
      if (content is String) return content.trim();
      if (content is List) {
        return content.whereType<TranslationJson>().map((part) => part['text']).whereType<String>().join().trim();
      }
    }
    throw const FormatException('Missing chat transcription content');
  }

  Future<void> _uploadAndEmitOrdered({
    required int slot,
    required Uint8List pcm,
    required MediaTimeUs startUs,
    required int durationUs,
  }) async {
    _validateChatEncoding(request.format.encoding);
    final isAac = request.format.encoding == AudioEncoding.aac;
    final payloadBytes = isAac
        ? pcm
        : encodePcm16LeToWav(pcm, sampleRate: request.format.sampleRate, channels: request.format.channels);
    final activeModel = request.model.isNotEmpty ? request.model : provider.model;
    final langHint = _asrLanguageHint(request);
    final promptHint = _effectivePrompt(request);
    final isChat = provider.wireProtocol == SpeechWireProtocol.chatInputAudio;

    final pendingEvents = <SpeechEvent>[];
    try {
      final TranslationHttpResponse resp;
      if (isChat) {
        final body = <String, Object?>{
          'model': activeModel,
          'stream': false,
          'messages': [
            if (promptHint.isNotEmpty) {'role': 'system', 'content': promptHint},
            {
              'role': 'user',
              'content': [
                {
                  'type': 'input_audio',
                  'input_audio': {'data': 'data:audio/wav;base64,${base64Encode(payloadBytes)}'},
                },
              ],
            },
          ],
          'asr_options': {'enable_itn': true, if (langHint.isNotEmpty) 'language': langHint},
        };
        resp = await provider._http.postJson(
          joinApiPath(provider._baseUri, '/chat/completions'),
          body,
          headers: provider._headers(),
          cancelToken: _sessionCancelToken,
        );
      } else {
        final verbose = OpenAiCompatibleSpeechProvider._supportsVerboseJson(provider.wireProtocol, activeModel);
        resp = await provider._http.postMultipart(
          joinApiPath(provider._baseUri, '/audio/transcriptions'),
          fields: {
            'model': activeModel,
            if (!provider._baseUri.host.toLowerCase().contains('siliconflow')) ...{
              'response_format': verbose ? 'verbose_json' : 'json',
              if (langHint.isNotEmpty) 'language': langHint,
              if (promptHint.isNotEmpty) 'prompt': promptHint,
            },
          },
          fileField: 'file',
          filename: isAac ? 'chunk.aac' : 'chunk.wav',
          contentType: isAac ? 'audio/aac' : 'audio/wav',
          fileBytes: payloadBytes,
          headers: provider._headers(),
          cancelToken: _sessionCancelToken,
        );
      }
      if (_cancelled || _events.isClosed) return;

      if (!resp.isSuccess) {
        pendingEvents.add(SpeechFailure(mapHttpError(resp)));
      } else {
        final audioSeconds = durationUs / 1000000.0;
        pendingEvents.add(
          SpeechUsage(
            audioSeconds: audioSeconds,
            billedAudioSeconds: audioSeconds,
            estimatedCostCents: provider.mode == TranslationMode.cloudByok
                ? (audioSeconds / 60.0) * provider.centsPerMinute
                : 0.0,
          ),
        );

        final decoded = jsonDecode(resp.body);
        if (decoded is! TranslationJson) {
          pendingEvents.add(
            const SpeechFailure(TranslationError(TranslationErrorKind.protocol, '语音识别响应体不是有效 JSON 对象')),
          );
        } else {
          final detectedLang = isChat ? langHint : safeJsonString(decoded['language']) ?? '';
          final segments = isChat ? null : decoded['segments'];
          if (segments is List && segments.isNotEmpty) {
            for (final (segIdx, seg) in segments.indexed) {
              if (seg is! TranslationJson) continue;
              final text = safeJsonString(seg['text'])?.trim() ?? '';
              if (text.isEmpty) continue;
              final segStartSec = safeJsonDouble(seg['start']) ?? 0.0;
              final segEndSec = safeJsonDouble(seg['end']);
              final safeStartUs = segStartSec >= 0 ? startUs.us + (segStartSec * 1000000).round() : startUs.us;
              final safeEndUs = segEndSec != null && segEndSec >= segStartSec
                  ? MediaTimeUs(startUs.us + (segEndSec * 1000000).round())
                  : null;
              pendingEvents.add(
                SpeechFinal(
                  utteranceId: 'chunk_${slot}_$segIdx',
                  text: text,
                  startUs: MediaTimeUs(safeStartUs),
                  endUs: safeEndUs,
                  noSpeechProb: safeJsonDouble(seg['no_speech_prob']),
                  avgLogProb: safeJsonDouble(seg['avg_logprob']),
                  compressionRatio: safeJsonDouble(seg['compression_ratio']),
                  detectedLanguage: detectedLang,
                ),
              );
            }
          } else {
            final text = isChat ? _chatTranscript(decoded) : safeJsonString(decoded['text'])?.trim() ?? '';
            if (text.isNotEmpty) {
              pendingEvents.add(
                SpeechFinal(
                  utteranceId: 'chunk_${slot}_0',
                  text: text,
                  startUs: startUs,
                  endUs: MediaTimeUs(startUs.us + durationUs),
                  detectedLanguage: detectedLang,
                ),
              );
            }
          }
        }
      }
    } on TranslationError catch (e) {
      if (!_cancelled && !_events.isClosed) pendingEvents.add(SpeechFailure(e));
    } on FormatException catch (e) {
      if (!_cancelled && !_events.isClosed) {
        pendingEvents.add(SpeechFailure(TranslationError(TranslationErrorKind.protocol, '语音识别响应解析失败: ${e.message}')));
      }
    } on Object {
      pendingEvents.add(
        const SpeechFailure(TranslationError(TranslationErrorKind.network, '语音分块上传失败', retryable: true)),
      );
    }

    if (_cancelled || _events.isClosed) return;
    _completedSlots[slot] = pendingEvents;
    while (true) {
      final ready = _completedSlots.remove(_nextEmitSlot);
      if (ready == null) break;
      _nextEmitSlot++;
      ready.forEach(_events.add);
    }
  }

  @override
  Future<void> cancel() async {
    request.cancelToken?.removeListener(_onExternalCancelled);
    _onExternalCancelled();
    if (!_events.isClosed) unawaited(_events.close());
  }
}
