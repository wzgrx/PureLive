part of 'translation_host.dart';

typedef _OfflineSegment = (int, int, int, int, String, bool);
typedef _OfflineReply = (List<_OfflineSegment>, int);
typedef OfflineSpeechWorker = void Function(List<Object>);

const _loadFailure = TranslationError(
  TranslationErrorKind.modelUnavailable, '离线语音模型加载失败，请检查运行库和模型版本',
);
const _stopped = TranslationError(TranslationErrorKind.cancelled, '本机推理已停止');

/// Shared by live speech, recording transcription and installer trial loads.
/// A permit is held through exit, not just until cancel() is requested.
final class OfflineSpeechProvider implements CostEstimatingSpeechProvider, OfflineLanguageAccess {
  @override
  OfflineLanguageMatrix get offlineLanguages =>
      OfflineLanguageMatrix(textModels: const [], speech: languages);

  OfflineSpeechProvider({
    required this.worker,
    required this.paths,
    required this.languages,
    this.onActivity,
    this.telemetry,
    this.allowPreview,
    this.allowStart,
  });

  final OfflineSpeechWorker worker;
  final Future<Map<String, String>?> Function() paths;
  final List<String> languages;
  final void Function()? onActivity;
  final void Function(int bytes, double rtf)? telemetry;
  final bool Function()? allowPreview;
  final bool Function({required bool live})? allowStart;

  void _checkTemperature({required bool live}) {
    if (allowStart?.call(live: live) == false) {
      throw const TranslationError(TranslationErrorKind.overloaded,
          '设备温度偏高，请在降温后重试本机推理');
    }
  }

  _InferencePort? _owner;
  bool get busy => _owner != null;
  bool _live = false;

  void restrictForHeat({required bool critical}) {
    if (critical || !_live) unawaited(stop());
  }
  @override
  String get id => 'local-zipformer';
  @override
  String get displayName => 'Silero VAD + Zipformer';
  @override
  TranslationMode get mode => TranslationMode.localOffline;
  @override
  double get estimatedCentsPerMinute => 0;
  @override
  SpeechCapabilities get capabilities => const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr},
    acceptedFormats: [AudioFormat.pcm16kMono],
    supportsInterim: true,
    supportsNativeFinal: true,
    silencePolicy: SilenceHandlingPolicy.sendExplicitEndOfSpeech,
  );

  _InferencePort _claim({bool live = false}) {
    _checkTemperature(live: live);
    if (busy) {
      throw const TranslationError(TranslationErrorKind.overloaded, '本机语音识别正在使用中');
    }
    final port = _InferencePort(worker);
    _owner = port;
    _live = live;
    unawaited(port.done.then((_) {
      if (identical(_owner, port)) {
        _owner = null;
        onActivity?.call();
      }
    }));
    onActivity?.call();
    return port;
  }

  Future<void> stop() async {
    await _owner?.close();
  }

  /// Probe a staged VAD or ASR independently before its directory is promoted.
  Future<void> trial(Map<String, String> files) async {
    final port = _claim();
    try {
      await port.start(files, trial: true);
      _checkTemperature(live: false);
    } finally {
      await port.close();
    }
  }

  @override
  Future<ProviderHealthResult> testConnection() async {
    final timer = Stopwatch()..start();
    try {
      final port = _claim();
      try {
        final files = await paths();
        if (port.closing) throw _stopped;
        if (files == null) throw _loadFailure;
        await port.start(files, trial: true);
        _checkTemperature(live: false);
      } finally {
        await port.close();
      }
      return ProviderHealthResult(
        ok: true, authenticated: true, latencyMs: timer.elapsedMilliseconds,
        message: '已完成本机语音模型试加载', supportsNativeFinal: true,
      );
    } catch (error) {
      final reason = error is TranslationError ? error : _loadFailure;
      return ProviderHealthResult(
        ok: false, authenticated: false, latencyMs: timer.elapsedMilliseconds,
        message: reason.message, errorKind: reason.kind,
      );
    }
  }

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    if (request.mode != SpeechMode.streamingAsr ||
        request.format != AudioFormat.pcm16kMono || request.maxThreads < 1) {
      throw const TranslationError(TranslationErrorKind.unsupportedFormat,
          '离线识别需要 16 kHz 单声道 PCM 和可用的推理线程');
    }
    if (!offlineLanguages.canRecognize(request.sourceLanguage)) {
      throw const TranslationError(TranslationErrorKind.unsupportedLanguage,
          '当前语音模型未声明支持所选语言');
    }
    // Cooling or switching rooms can request a new stream while the former
    // worker is still releasing native handles. Never wait on a live owner.
    final retiring = _owner;
    if (retiring != null && retiring.closing) await retiring.done;
    if (request.cancelToken?.isCancelled == true) throw _stopped;
    final port = _claim(live: !request.recording);
    final session = _OfflineSession(port, request, languages, telemetry, allowPreview);
    request.cancelToken?.addListener(session.abort);
    try {
      final files = await paths();
      if (port.closing) throw _stopped;
      if (files == null) throw _loadFailure;
      await port.start(files, strict: request.silenceGateLevel == SilenceGateLevel.strict,
          recording: request.recording);
      if (port.closing) throw _stopped;
      unawaited(port.done.then((_) {
        if (!session._closed) {
          if (!port.closing) session._events.add(const SpeechFailure(_loadFailure));
          session.abort();
        }
      }));
      return session;
    } catch (_) {
      await session.cancel();
      rethrow;
    }
  }
}

final class _InferencePort {
  _InferencePort(this.entry, {this.failure = _loadFailure});
  final TranslationError failure;
  final OfflineSpeechWorker entry;
  final _exit = Completer<void>();
  Future<void> get done => _exit.future;
  bool closing = false;
  ReceivePort? _inbox;
  SendPort? _commands;
  Isolate? _isolate;
  Timer? _stopTimeout;
  Completer<Object?>? _reply;
  int _baseline = 0;
  int get estimatedBytes =>
      _baseline <= 0 ? 0 : math.max(0, _rss() - _baseline);

  static int _rss() {
    try {
      return ProcessInfo.currentRss;
    } catch (_) {
      return 0;
    }
  }

  void _resolve(Object? value) {
    final waiter = _reply;
    _reply = null;
    waiter?.complete(value);
  }

  void _release() {
    _stopTimeout?.cancel();
    _inbox?.close();
    _resolve(null);
    if (!_exit.isCompleted) _exit.complete();
  }

  Future<void> start(Map<String, String> paths, {
    bool strict = false, bool trial = false, bool recording = false,
  }) async {
    if (closing) throw _stopped;
    _baseline = _rss();
    final inbox = _inbox = ReceivePort();
    final ready = _reply = Completer<Object?>();
    inbox.listen((dynamic message) {
      if (message == null) {
        _release();
        return;
      }
      if (message is SendPort) {
        _commands = message;
        if (closing) message.send(null);
      }
      _resolve(message);
    });
    try {
      _isolate = await Isolate.spawn<List<Object>>(
        entry, [inbox.sendPort, Map<String, String>.of(paths), strict, trial, recording],
        onExit: inbox.sendPort, onError: inbox.sendPort,
        debugName: 'PureLive offline inference', errorsAreFatal: true,
      );
    } catch (_) {
      _release();
      throw failure;
    }
    if (closing) throw _stopped;
    final result = await ready.future.timeout(
      const Duration(seconds: 25), onTimeout: () => null,
    );
    if (closing) throw _stopped;
    if (result is! SendPort || _exit.isCompleted) throw failure;
    checkBudget();
  }

  void checkBudget() {
    if (estimatedBytes > OfflineGuardrailSpec.degradeAiMemoryBytes) {
      throw const TranslationError(TranslationErrorKind.overloaded,
          '本机模型载入后进程内存增量超过 500 MB，已停止本机推理');
    }
  }

  Future<T> process<T>(Object message) async {
    if (closing) throw _stopped;
    if (_commands == null || _exit.isCompleted) throw failure;
    if (_reply != null) throw StateError('Concurrent inference');
    final response = _reply = Completer<Object?>();
    _commands!.send(message);
    final value = await response.future.timeout(
      const Duration(seconds: 15), onTimeout: () => null,
    );
    if (closing) throw _stopped;
    if (value is! T) throw failure;
    return value;
  }

  Future<void> close() {
    if (closing || _exit.isCompleted) return done;
    closing = true;
    _resolve(null);
    if (_inbox == null) {
      _release();
    } else {
      _commands?.send(null);
      // Normal shutdown drains the in-flight call, then frees all native
      // handles. A broken worker must not pin the sole lease indefinitely.
      _stopTimeout = Timer(const Duration(seconds: 30), () {
        _isolate?.kill(priority: Isolate.immediate);
      });
    }
    return done;
  }
}

final class _OfflineSession implements SpeechSession {
  _OfflineSession(this.port, this.request, this.languages, this.telemetry, this.allowPreview);
  final bool Function()? allowPreview;
  final _InferencePort port;
  final SpeechRequest request;
  final List<String> languages;
  final void Function(int, double)? telemetry;
  final _events = StreamController<SpeechEvent>();
  int _workUs = 0, _audioUs = 0;
  bool _closed = false;

  @override
  Stream<SpeechEvent> get events => _events.stream;

  void abort() => unawaited(cancel());

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed) throw _stopped;
    if (!frame.epoch.matches(request.epoch)) return;
    if (frame.format != request.format || frame.data.length.isOdd ||
        frame.data.length > request.format.bytesPerSecond * 2) {
      await _fail(const TranslationError(TranslationErrorKind.unsupportedFormat,
          '离线语音输入格式或分块大小不符'));
      return;
    }
    if (frame.data.isEmpty) return;
    _audioUs += frame.data.length * 1000000 ~/ request.format.bytesPerSecond;
    await _dispatch((TransferableTypedData.fromList([frame.data]),
        frame.mediaStartUs.us, frame.discontinuity,
        !request.recording && (allowPreview?.call() ?? true)));
  }

  Future<void> _fail(TranslationError error) async {
    if (!_closed) _events.add(SpeechFailure(error));
    await cancel();
    if (request.recording) throw error;
  }

  Future<void> _dispatch(Object message) async {
    try {
      final (segments, work) = await port.process<_OfflineReply>(message);
      if (_closed) return;
      _workUs += work;
      if (_audioUs >= 1000000) {
        port.checkBudget();
        if (!request.recording) telemetry?.call(port.estimatedBytes, _workUs / _audioUs);
        _audioUs = _workUs = 0;
      }
      for (final (index, revision, start, end, text, finalText) in segments) {
        if (_closed || text.isEmpty || end <= start) continue;
        if (finalText) {
          _events.add(SpeechFinal(
            utteranceId: 'zip-$index', text: text,
            startUs: MediaTimeUs(start), endUs: MediaTimeUs(end),
            detectedLanguage: languages.length == 1 ? languages.first : '',
          ));
        } else if (!request.recording && (allowPreview?.call() ?? true)) {
          _events.add(SpeechPartial(
            utteranceId: 'zip-$index', revision: revision, text: text,
            startUs: MediaTimeUs(start), endUs: MediaTimeUs(end),
          ));
        }
      }
    } catch (error) {
      if (_closed) return;
      await _fail(error is TranslationError ? error : _loadFailure);
    }
  }

  @override
  Future<void> finishInput() async {
    if (_closed) return;
    await _dispatch('finish');
    if (request.recording) await cancel();
  }

  @override
  Future<void> cancel() async {
    if (!_closed) {
      _closed = true;
      request.cancelToken?.removeListener(abort);
      unawaited(_events.close());
    }
    await port.close();
  }
}
