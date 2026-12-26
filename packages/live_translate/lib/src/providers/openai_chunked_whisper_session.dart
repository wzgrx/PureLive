part of 'openai_compatible_speech.dart';

/// Chunked Whisper-compatible ASR session uploading PCM16LE WAV segments to `/v1/audio/transcriptions`.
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
  }) : _vad = vadAssistedFlush ? ZeroBloatLocalVad.lowLatency(level: request.silenceGateLevel) : null {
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
  Future<void> _emitChain = Future<void>.value();
  MediaTimeUs? _chunkStartUs;
  MediaTimeUs? _expectedNextMediaUs;
  int _bufferedDurationUs = 0;
  bool _bufferedHasSpeech = false;
  int _utteranceCounter = 0;
  bool _cancelled = false;
  final TranslationCancelToken _sessionCancelToken = TranslationCancelToken();

  void _onExternalCancelled() {
    _cancelled = true;
    _sessionCancelToken.cancel();
    _buffer.clear();
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_cancelled) return;
    final isPcm = frame.format.encoding == AudioEncoding.pcmS16le;
    final isAac = frame.format.encoding == AudioEncoding.aac;
    if (frame.format != request.format || (!isPcm && !isAac)) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        'Whisper 分块上传仅接受 ${request.format}，拒绝 ${frame.format}',
      );
    }

    final hasTimeGap =
        _expectedNextMediaUs != null && (frame.mediaStartUs.us - _expectedNextMediaUs!.us).abs() > 250000;
    if ((frame.discontinuity || hasTimeGap) && _buffer.isNotEmpty) {
      await _flushChunk();
    }

    var vadEndOfSpeech = false;
    final vad = isPcm ? _vad : null;
    if (vad != null) {
      final decision = vad.processFrame(frame);
      if (decision.isSpeech) _bufferedHasSpeech = true;
      vadEndOfSpeech = decision.isEndOfSpeech;
    } else if (isAac) {
      _bufferedHasSpeech = true;
    }

    _chunkStartUs ??= frame.mediaStartUs;
    _buffer.add(frame.data);
    _bufferedDurationUs += frame.durationUs;
    _expectedNextMediaUs = MediaTimeUs(frame.mediaStartUs.us + frame.durationUs);

    final shouldEarlyFlush = vadEndOfSpeech && _bufferedHasSpeech && _bufferedDurationUs >= minVadFlushDurationUs;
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
    await _emitChain;
  }

  Future<void> _flushChunk() async {
    if (_cancelled || _buffer.isEmpty) return;
    final pcm = _buffer.takeBytes();
    final startUs = _chunkStartUs ?? const MediaTimeUs(0);
    final durationUs = _bufferedDurationUs;
    _chunkStartUs = null;
    _expectedNextMediaUs = null;
    _bufferedDurationUs = 0;
    _bufferedHasSpeech = false;

    if (!vadAssistedFlush || maxConcurrentUploads <= 1) {
      await _uploadAndEmitOrdered(pcm: pcm, startUs: startUs, durationUs: durationUs);
      return;
    }

    while (_inFlightUploads.length >= maxConcurrentUploads && !_cancelled) {
      await _inFlightUploads.first;
    }
    if (_cancelled) return;

    late final Future<void> uploadFuture;
    uploadFuture = _uploadAndEmitOrdered(pcm: pcm, startUs: startUs, durationUs: durationUs).whenComplete(() {
      _inFlightUploads.remove(uploadFuture);
    });
    _inFlightUploads.addLast(uploadFuture);
  }

  Future<void> _uploadAndEmitOrdered({
    required Uint8List pcm,
    required MediaTimeUs startUs,
    required int durationUs,
  }) async {
    final isAac = request.format.encoding == AudioEncoding.aac;
    final payloadBytes = isAac
        ? pcm
        : encodePcm16LeToWav(pcm, sampleRate: request.format.sampleRate, channels: request.format.channels);
    final filename = isAac ? 'chunk.aac' : 'chunk.wav';
    final contentType = isAac ? 'audio/aac' : 'audio/wav';

    final activeModel = request.model.isNotEmpty ? request.model : provider.model;
    final responseFormat = OpenAiCompatibleSpeechProvider._usesSimpleJsonFormat(activeModel) ? 'json' : 'verbose_json';

    final fields = <String, String>{
      'model': activeModel,
      'response_format': responseFormat,
      if (request.sourceLanguage.isNotEmpty && request.sourceLanguage != 'auto')
        'language': request.sourceLanguage.split('-').first,
      if (request.prompt.isNotEmpty) 'prompt': request.prompt,
    };

    final pendingEvents = <SpeechEvent>[];
    try {
      final resp = await provider._http.postMultipart(
        joinApiPath(provider._baseUri, '/audio/transcriptions'),
        fields: fields,
        fileField: 'file',
        filename: filename,
        contentType: contentType,
        fileBytes: payloadBytes,
        headers: provider._headers(),
        cancelToken: _sessionCancelToken,
      );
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
            const SpeechFailure(TranslationError(TranslationErrorKind.protocol, 'Whisper 响应体不是有效 JSON 对象')),
          );
        } else {
          final detectedLang = safeJsonString(decoded['language']) ?? '';
          final segments = decoded['segments'];
          if (segments is List && segments.isNotEmpty) {
            for (final seg in segments) {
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
                  utteranceId: 'w_${++_utteranceCounter}',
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
            final text = safeJsonString(decoded['text'])?.trim() ?? '';
            if (text.isNotEmpty) {
              pendingEvents.add(
                SpeechFinal(
                  utteranceId: 'w_${++_utteranceCounter}',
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
        pendingEvents.add(
          SpeechFailure(TranslationError(TranslationErrorKind.protocol, 'Whisper JSON 解析失败: ${e.message}')),
        );
      }
    }

    if (pendingEvents.isEmpty || _cancelled || _events.isClosed) return;
    final prev = _emitChain;
    _emitChain = prev.then((_) {
      if (_cancelled || _events.isClosed) return;
      for (final ev in pendingEvents) {
        if (_cancelled || _events.isClosed) break;
        _events.add(ev);
      }
    });
    await _emitChain;
  }

  @override
  Future<void> cancel() async {
    request.cancelToken?.removeListener(_onExternalCancelled);
    _cancelled = true;
    _sessionCancelToken.cancel();
    _buffer.clear();
    if (!_events.isClosed) unawaited(_events.close());
  }
}
