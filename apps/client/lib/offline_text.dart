part of 'translation_host.dart';

const _textLoadFailure = TranslationError(
  TranslationErrorKind.modelUnavailable, '本机翻译模型加载失败，请检查分词器、词表与 ONNX 运行库',
);
const _unsupportedPair = TranslationError(
  TranslationErrorKind.unsupportedLanguage, '请指定原文语言并安装对应的目标语言模型',
);

/// One serialized language pair across live captions, chat and recordings.
/// Keep it warm briefly between utterances. Never overlap native sessions
/// during cancellation, trial installation or a change of language.
final class OfflineTextProvider implements CostEstimatingTextTranslator, OfflineLanguageAccess {
  @override
  OfflineLanguageMatrix get offlineLanguages => OfflineLanguageMatrix(textModels: models().values);

  OfflineTextProvider({
    required this.worker,
    required this.models,
    required this.paths,
    this.onActivity,
    this.allowStart,
    this.idle = const Duration(seconds: 20),
  });

  final OfflineSpeechWorker worker;
  final Map<String, OfflineModelManifest> Function() models;
  final Future<Map<String, String>?> Function(String id) paths;
  final void Function()? onActivity;
  final bool Function()? allowStart;
  final Duration idle;

  @override
  String get id => 'local-marian';
  @override
  String get displayName => 'MarianMT INT8';
  @override
  TranslationMode get mode => TranslationMode.localOffline;
  @override
  double estimateRequestCostCents({required int inputChars, int itemCount = 1}) => 0;
  @override
  TextCapabilities get capabilities {
    final all = models().values;
    return TextCapabilities(
      supportedSourceLanguages: {'auto', ...all.expand((m) => m.supportedSourceLanguages)},
      supportedTargetLanguages: all.expand((m) => m.supportedTargetLanguages).toSet(),
      maxContextSentences: 0,
      supportsGlossary: true,
    );
  }

  _InferencePort? _port;
  Timer? _expiry;
  String? _loaded;
  int _generation = 0;
  int _pending = 0;
  Future<void> _tail = Future.value();
  bool get busy => _pending > 0;

  Future<void> _release() async {
    _expiry?.cancel();
    final current = _port;
    await current?.close();
    if (current == _port) {
      _loaded = null;
      _port = null;
    }
  }

  Future<void> stop() {
    _generation++;
    return _release();
  }

  Future<T> _serial<T>(TranslationCancelToken? cancel,
      Future<T> Function(void Function() check) action) async {
    if (_pending >= 12) {
      throw const TranslationError(TranslationErrorKind.overloaded, '本机翻译队列已满');
    }
    final generation = _generation;
    void check() {
      if (cancel?.isCancelled == true || generation != _generation) throw _stopped;
      if (allowStart?.call() == false) {
        throw const TranslationError(TranslationErrorKind.overloaded, '设备温度偏高，请稍后重试');
      }
    }
    check();
    final previous = _tail;
    final finished = Completer<void>();
    _tail = finished.future;
    _expiry?.cancel();
    if (++_pending == 1) onActivity?.call();
    await previous;
    void abort() => unawaited(_release());
    cancel?.addListener(abort);
    try {
      check();
      final result = await action(check);
      check();
      return result;
    } catch (error) {
      // A bad sentence does not invalidate the already verified graphs.
      if (error is! TranslationError || (error.kind != TranslationErrorKind.unsupportedFormat &&
          error.kind != TranslationErrorKind.unsupportedLanguage)) {
        await _release();
      }
      rethrow;
    } finally {
      cancel?.removeListener(abort);
      finished.complete();
      if (--_pending == 0) {
        if (_port != null) _expiry = Timer(idle, () => unawaited(_release()));
        onActivity?.call();
      }
    }
  }

  Future<_InferencePort> _open(String key, void Function() check,
      {Map<String, String>? trialFiles}) async {
    check();
    final cached = _port;
    if (trialFiles == null && _loaded == key && cached != null && !cached.closing) {
      return cached;
    }
    await _release();
    check();
    final files = trialFiles ?? await paths(key);
    check();
    if (files == null) throw _textLoadFailure;
    final port = _port = _InferencePort(worker, failure: _textLoadFailure);
    await port.start(files, trial: trialFiles != null);
    check();
    _loaded = key;
    return port;
  }

  Future<void> trial(Map<String, String> files) => _serial<void>(null, (check) async {
    await _open('', check, trialFiles: files);
    await _release();
  });

  @override
  Future<ProviderHealthResult> testConnection() async {
    final timer = Stopwatch()..start();
    try {
      final ids = models().keys.toList();
      if (ids.isEmpty) throw _textLoadFailure;
      await _serial<void>(null, (check) async {
        for (final key in ids) {
          await _release();
          await _open(key, check);
        }
        await _release();
      });
      return ProviderHealthResult(ok: true, authenticated: true,
          latencyMs: timer.elapsedMilliseconds, availableModels: ids,
          message: '本机翻译模型均已通过编码和解码试加载');
    } catch (error) {
      final e = error is TranslationError ? error : _textLoadFailure;
      return ProviderHealthResult(ok: false, authenticated: false,
          latencyMs: timer.elapsedMilliseconds, errorKind: e.kind, message: e.message);
    }
  }

  Future<(String, int, int)> _sentence(TranslationRequest request,
      TranslationItem item, String lang, void Function() check) async {
    final model = models().values.where((m) =>
        m.supportedSourceLanguages.contains(lang) &&
        m.supportedTargetLanguages.contains(request.targetLanguage)).firstOrNull;
    if (model == null) throw _unsupportedPair;
    final terms = request.context.glossary;
    final keys = terms.keys.where((k) => k.isNotEmpty && k.length <= 100 &&
        terms[k]!.trim().isNotEmpty && item.text.contains(k)).take(64).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final out = StringBuffer();
    var input = 0, output = 0;
    final budget = math.min(request.maxTokens ?? 127, 127);
    Future<void> translatePart(String part) async {
      check();
      if (part.isEmpty) return;
      if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(part)) {
        out.write(part);
        return;
      }
      final port = await _open(model.modelId, check);
      check();
      final (translated, used, generated) = await port.process<(String, int, int)>(
        (part, budget - output),
      );
      check();
      port.checkBudget();
      if (translated.isEmpty) {
        throw const TranslationError(TranslationErrorKind.unsupportedFormat,
            '本机词表未覆盖原文或句子超出长度限制，请缩短后重试');
      }
      input += used;
      output += generated;
      out.write(translated);
    }

    var cursor = 0;
    if (keys.isNotEmpty) {
      final pattern = RegExp(keys.map(RegExp.escape).join('|'));
      for (final match in pattern.allMatches(item.text)) {
        await translatePart(item.text.substring(cursor, match.start));
        out.write(terms[match[0]!]!);
        cursor = match.end;
      }
    }
    await translatePart(item.text.substring(cursor));
    return (out.toString(), input, output);
  }

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    try {
      if (request.maxThreads < 1 || (request.maxTokens ?? 1) < 1 ||
          request.items.isEmpty || request.items.length > capabilities.maxBatchItems ||
          request.items.any((i) => i.text.trim().isEmpty) ||
          request.items.fold<int>(0, (sum, i) => sum + i.text.length) > capabilities.maxBatchChars) {
        throw const TranslationError(TranslationErrorKind.unsupportedFormat, '本机翻译请求超出范围');
      }
      var input = 0, output = 0, chars = 0;
      TranslationError? skipped;
      for (final item in request.items) {
        if (request.cancelToken?.isCancelled == true) throw _stopped;
        final lang = OfflineLanguageMatrix.sourceFor(request.sourceLanguage, item.text);
        try {
          if (lang == 'auto' || !offlineLanguages.canTranslate(lang, request.targetLanguage)) {
            throw _unsupportedPair;
          }
          final (translated, used, generated) = await _serial(request.cancelToken,
              (check) => _sentence(request, item, lang, check));
          if (request.cancelToken?.isCancelled == true) throw _stopped;
          input += used;
          output += generated;
          chars += item.text.length;
          yield TranslationResult(requestId: request.requestId, itemId: item.id,
              translatedText: translated, detectedSourceLanguage: lang);
        } on TranslationError catch (error) {
          // Unsupported items stay untranslated. Continue other messages by id.
          if (error.kind != TranslationErrorKind.unsupportedLanguage &&
              error.kind != TranslationErrorKind.unsupportedFormat) rethrow;
          skipped ??= error;
        }
      }
      if (chars == 0 && skipped != null) throw skipped;
      yield TranslationUsage(inputChars: chars, inputTokens: input, outputTokens: output);
    } catch (error) {
      yield TranslationFailure(requestId: request.requestId,
          error: error is TranslationError ? error : _textLoadFailure);
    }
  }
}
