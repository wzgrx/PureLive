import 'dart:async';
import 'dart:collection';

import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/runtime_models.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/glossary_resolver.dart';
import 'package:live_translate/src/engine/media_resource_arbiter.dart';
import 'package:live_translate/src/engine/message_translation_store.dart';

/// Micro-batcher for SuperChat (immediate high-priority, bounded concurrency) and
/// visible chat messages (micro-batch window, serialized flush, LRU cache).
///
/// Original host chat objects are never mutated; results are stored strictly in
/// [MessageTranslationStore].
final class MessageBatcher {
  /// Creates a message translation micro-batcher.
  new({
    required this.store,
    this.batchWindow = const Duration(milliseconds: 160),
    this.batchWindowResolver,
    this.instantResolver,
    this.onTranslationTiming,
    this.maxBatchItems = 16,
    this.maxBatchChars = 2000,
    this.maxConcurrentSuperChat = 2,
    this.cacheCapacity = 2000,
    this.cacheTtl = const Duration(minutes: 20),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Read-only sidecar store receiving completed message translations.
  final MessageTranslationStore store;

  /// Batch coalescing window for visible regular chat messages.
  final Duration batchWindow;

  /// Resolves the current profile's window, falling back to [batchWindow].
  final Duration Function()? batchWindowResolver;

  /// A translation, an empty string to skip, or null to continue to the provider.
  final String? Function(String sourceText, String targetLanguage)? instantResolver;

  /// Receives one sample per successful provider batch or immediate translation.
  final void Function(int latencyMs, {required bool fastPath})? onTranslationTiming;

  /// Maximum items per single batch request.
  final int maxBatchItems;

  /// Maximum characters per single batch request.
  final int maxBatchChars;

  /// Maximum concurrent in-flight SuperChat translation requests.
  final int maxConcurrentSuperChat;

  /// Maximum entries in the TTL-bounded LRU cache.
  final int cacheCapacity;

  /// Cache entry lifetime.
  final Duration cacheTtl;

  final DateTime Function() _clock;
  final LinkedHashMap<String, _CacheEntry> _lru = LinkedHashMap();
  final List<_PendingMessage> _pendingChat = [];
  final List<_PendingMessage> _pendingSuperChat = [];
  final Set<_InFlightBatch> _inFlight = {};

  Timer? _flushTimer;
  Object? _flushMicrotask;
  int _requestSeq = 0;
  int _dispatchGeneration = 0;
  bool _flushingRegular = false;
  int _inFlightSuperChat = 0;
  bool _disposed = false;

  /// Number of queued regular chat and SuperChat items awaiting dispatch.
  int get pendingCount => _pendingChat.length + _pendingSuperChat.length;

  /// Number of active entries currently in the LRU cache.
  int get cacheSize => _lru.length;

  /// Current dispatch generation fence.
  int get dispatchGeneration => _dispatchGeneration;

  /// Number of active in-flight HTTP/translator requests.
  int get activeInFlightCount => _inFlight.length;

  /// Enqueues a read-only [message] for sidecar translation.
  ///
  /// Returns `true` if queued/dispatched to [translator], or `false` if skipped,
  /// unauthorized, or satisfied immediately from cache.
  Future<bool> enqueue({
    required TranslatableChatMessage message,
    required String presentationId,
    required String roomKey,
    required TranslationEpoch epoch,
    required TranslationAuthorization authorization,
    required TextTranslator? translator,
    required String targetLanguage,
    String sourceLanguage = 'auto',
    String model = '',
    Map<String, String> glossary = const {},
    int glossaryRevision = 0,
    bool Function(TranslationEpoch)? isEpochCurrent,
    bool Function({required bool isSuperChat})? isAuthorizedForChannel,
    bool Function()? isAuthorized,
    double? Function(int estimatedChars, int itemCount)? reserveBudget,
    void Function(TranslationUsage usage, double reservedCents)? onSettleUsage,
    void Function(TranslationUsage usage)? onUsage,
    bool Function()? canSpendBudget,
    OfflineThreadPermit? Function()? acquireOfflinePermit,
    void Function(OfflineThreadPermit permit)? releaseOfflinePermit,
  }) async {
    if (_disposed || (isEpochCurrent != null && !isEpochCurrent(epoch))) return false;

    final isSuperChat = message.kind == TranslatableChatKind.superChat;
    final isRegularChat = message.kind == TranslatableChatKind.text;
    if (!isSuperChat && !isRegularChat) return false;
    if (isSuperChat && !authorization.effectiveSuperChat) return false;
    if (isRegularChat && !authorization.effectiveVisibleChat) return false;
    if (isAuthorized != null && !isAuthorized()) return false;
    if (isAuthorizedForChannel != null && !isAuthorizedForChannel(isSuperChat: isSuperChat)) {
      return false;
    }

    final plainText = message.plainText.trim();
    void storeInstant(String translated, {String cacheKey = ''}) {
      store.put(
        MessageTranslation(
          presentationId: presentationId,
          roomKey: roomKey,
          translatedText: translated,
          targetLanguage: targetLanguage,
          isSuperChat: isSuperChat,
          cacheKey: cacheKey,
        ),
      );
      onTranslationTiming?.call(0, fastPath: true);
    }

    // The offline dictionary can recognize tokens that the generic noise filter drops.
    final instant = instantResolver?.call(plainText, targetLanguage);
    if (instant != null) {
      if (instant.isNotEmpty) storeInstant(instant);
      return false;
    }
    if (translator == null || shouldSkipText(plainText, targetLanguage: targetLanguage)) return false;

    final caps = translator.capabilities;
    final effectiveMaxChars = caps.maxBatchChars > 0
        ? (caps.maxBatchChars < maxBatchChars ? caps.maxBatchChars : maxBatchChars)
        : maxBatchChars;
    final clippedText = plainText.length > effectiveMaxChars ? plainText.substring(0, effectiveMaxChars) : plainText;

    final glossaryFingerprint = GlossaryResolver.fingerprint(glossary);
    final endpointId = identityHashCode(translator);
    final config = MessageTranslationConfig(
      providerId: translator.id,
      endpointIdentity: endpointId,
      model: model,
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
      roomKey: roomKey,
      glossaryRevision: glossaryRevision,
      glossaryFingerprint: glossaryFingerprint,
    );

    final cacheKey = buildCacheKey(
      normalizedText: clippedText,
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
      providerId: translator.id,
      endpointIdentity: endpointId,
      model: model,
      glossaryRevision: glossaryRevision,
      roomKey: roomKey,
      glossaryFingerprint: glossaryFingerprint,
    );

    final cached = _lookupCache(cacheKey);
    if (cached != null) {
      storeInstant(cached, cacheKey: cacheKey);
      return false;
    }

    final pending = _PendingMessage(
      presentationId: presentationId,
      roomKey: roomKey,
      text: clippedText,
      cacheKey: cacheKey,
      config: config,
      epoch: epoch,
      dispatchGeneration: _dispatchGeneration,
      isSuperChat: isSuperChat,
      translator: translator,
      glossary: Map<String, String>.unmodifiable(glossary),
      isEpochCurrent: isEpochCurrent,
      isAuthorizedForChannel: isAuthorizedForChannel,
      isAuthorized: isAuthorized,
      reserveBudget: reserveBudget,
      onSettleUsage: onSettleUsage,
      onUsage: onUsage,
      canSpendBudget: canSpendBudget,
      acquireOfflinePermit: acquireOfflinePermit,
      releaseOfflinePermit: releaseOfflinePermit,
    );

    if (isSuperChat) {
      _pendingSuperChat.add(pending);
      await _drainSuperChat();
      return true;
    }

    _pendingChat.add(pending);
    final delay = batchWindowResolver?.call() ?? batchWindow;
    if (delay <= Duration.zero) {
      _scheduleFlush(delay);
      return true;
    }
    final effItems = _effectiveMaxItems(caps);
    final totalChars = _pendingChat.fold<int>(0, (acc, m) => acc + m.text.length);
    if (!caps.supportsBatch || _pendingChat.length >= effItems || totalChars >= effectiveMaxChars) {
      _cancelScheduledFlush();
      await flush();
    } else {
      _scheduleFlush(delay);
    }
    return true;
  }

  void _cancelScheduledFlush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _flushMicrotask = null;
  }

  void _scheduleFlush(Duration delay) {
    if (_flushingRegular || _flushMicrotask != null) return;
    if (delay <= Duration.zero) {
      _cancelScheduledFlush();
      final ticket = _flushMicrotask = Object();
      scheduleMicrotask(() {
        if (_flushMicrotask != ticket) return;
        _flushMicrotask = null;
        unawaited(flush());
      });
    } else {
      _flushTimer ??= Timer(delay, () {
        _flushTimer = null;
        unawaited(flush());
      });
    }
  }

  /// Cancels any queued regular chat items that scrolled out of the visible viewport.
  int cancelInvisible(Set<String> visiblePresentationIds) {
    final before = _pendingChat.length;
    _pendingChat.removeWhere((item) => !item.isSuperChat && !visiblePresentationIds.contains(item.presentationId));
    if (_pendingChat.isEmpty) _cancelScheduledFlush();
    return before - _pendingChat.length;
  }

  /// Clears queued & in-flight work for a single channel (`superChat` or regular chat).
  void clearChannel({required bool superChat}) {
    if (superChat) {
      _pendingSuperChat.clear();
    } else {
      _pendingChat.clear();
      _cancelScheduledFlush();
    }
    final matching = _inFlight.where((b) => b.isSuperChat == superChat).toList(growable: false);
    for (final b in matching) {
      _inFlight.remove(b);
      b.cancelSynchronously();
    }
  }

  /// Synchronously invalidates dispatch generation, cancels timers, empties queues,
  /// and cancels + completes every active batch so OFF emits zero outbound requests.
  void suspendAndClear([String? roomKey]) {
    _dispatchGeneration++;
    _cancelScheduledFlush();
    if (roomKey == null) {
      _pendingChat.clear();
      _pendingSuperChat.clear();
    } else {
      _pendingChat.removeWhere((m) => m.roomKey == roomKey);
      _pendingSuperChat.removeWhere((m) => m.roomKey == roomKey);
    }
    final batches = _inFlight.where((b) => roomKey == null || b.roomKey == roomKey).toList(growable: false);
    for (final batch in batches) {
      _inFlight.remove(batch);
      batch.cancelSynchronously();
    }
  }

  /// Alias for [suspendAndClear].
  void clearPending([String? roomKey]) => suspendAndClear(roomKey);

  Future<void> _drainSuperChat() async {
    while (!_disposed && _pendingSuperChat.isNotEmpty && _inFlightSuperChat < maxConcurrentSuperChat) {
      final next = _pendingSuperChat.removeAt(0);
      _inFlightSuperChat++;
      try {
        await _dispatchBatch([next]);
      } finally {
        _inFlightSuperChat--;
      }
    }
  }

  /// Flushes queued visible regular chat items in provider-compatible batches.
  Future<void> flush() async {
    if (_disposed || _flushingRegular || _pendingChat.isEmpty) return;
    _flushingRegular = true;
    _cancelScheduledFlush();

    try {
      while (_pendingChat.isNotEmpty && !_disposed) {
        final first = _pendingChat.first;
        if (first.dispatchGeneration != _dispatchGeneration) {
          _pendingChat.removeAt(0);
          continue;
        }
        final caps = first.translator.capabilities;
        final effMaxItems = _effectiveMaxItems(caps);
        final effMaxChars = caps.maxBatchChars > 0
            ? (caps.maxBatchChars < maxBatchChars ? caps.maxBatchChars : maxBatchChars)
            : maxBatchChars;

        final batch = <_PendingMessage>[];
        var chars = 0;
        var i = 0;
        while (i < _pendingChat.length && batch.length < effMaxItems) {
          final candidate = _pendingChat[i];
          if (candidate.dispatchGeneration != _dispatchGeneration) {
            _pendingChat.removeAt(i);
            continue;
          }
          final compatible =
              candidate.epoch == first.epoch &&
              candidate.config == first.config &&
              identical(candidate.translator, first.translator);
          if (!compatible) {
            i++;
            continue;
          }
          if (batch.isNotEmpty && chars + candidate.text.length > effMaxChars) break;
          batch.add(_pendingChat.removeAt(i));
          chars += candidate.text.length;
        }
        if (batch.isEmpty) break;
        await _dispatchBatch(batch);
      }
    } finally {
      _flushingRegular = false;
    }
  }

  int _effectiveMaxItems(TextCapabilities caps) {
    if (!caps.supportsBatch) return 1;
    final capLimit = caps.maxBatchItems > 0 ? caps.maxBatchItems : maxBatchItems;
    return capLimit < maxBatchItems ? capLimit : maxBatchItems;
  }

  Future<void> _dispatchBatch(List<_PendingMessage> batch) async {
    if (batch.isEmpty || _disposed) return;
    final head = batch.first;
    final gen = head.dispatchGeneration;

    if (gen != _dispatchGeneration) return;
    if (head.isAuthorized != null && !head.isAuthorized!()) return;
    if (head.isAuthorizedForChannel != null && !head.isAuthorizedForChannel!(isSuperChat: head.isSuperChat)) {
      return;
    }
    if (head.isEpochCurrent != null && !head.isEpochCurrent!(head.epoch)) return;
    if (head.canSpendBudget != null && !head.canSpendBudget!()) return;

    final byItemId = <String, List<_PendingMessage>>{};
    final uniqueItems = <TranslationItem>[];
    final cacheKeyToItemId = <String, String>{};
    var itemIdx = 0;
    var totalChars = 0;
    for (final msg in batch) {
      final existingId = cacheKeyToItemId[msg.cacheKey];
      if (existingId != null) {
        byItemId[existingId]!.add(msg);
      } else {
        final id = 'm${++itemIdx}';
        cacheKeyToItemId[msg.cacheKey] = id;
        byItemId[id] = [msg];
        uniqueItems.add(TranslationItem(id: id, text: msg.text));
        totalChars += msg.text.runes.length;
      }
    }

    OfflineThreadPermit? offlinePermit;
    if (head.acquireOfflinePermit != null) {
      offlinePermit = head.acquireOfflinePermit!();
      if (offlinePermit == null) return;
    }

    var reservedCents = 0.0;
    if (head.reserveBudget != null) {
      final res = head.reserveBudget!(totalChars, uniqueItems.length);
      if (res == null || res < 0) {
        if (offlinePermit != null) {
          if (head.releaseOfflinePermit != null) {
            head.releaseOfflinePermit!(offlinePermit);
          } else {
            offlinePermit.release();
          }
        }
        return;
      }
      reservedCents = res;
    }

    var settled = false;
    void settle(TranslationUsage usage) {
      if (settled) return;
      settled = true;
      if (head.onSettleUsage != null) {
        head.onSettleUsage!(usage, reservedCents);
      } else {
        head.onUsage?.call(usage);
      }
    }

    var permitReleased = false;
    void releasePermitOnce() {
      if (permitReleased || offlinePermit == null) return;
      permitReleased = true;
      if (head.releaseOfflinePermit != null) {
        head.releaseOfflinePermit!(offlinePermit);
      } else {
        offlinePermit.release();
      }
    }

    final cancelToken = TranslationCancelToken();
    final req = TranslationRequest(
      requestId: 'msg_${++_requestSeq}',
      epoch: head.epoch,
      items: uniqueItems,
      sourceLanguage: head.config.sourceLanguage,
      targetLanguage: head.config.targetLanguage,
      context: TranslationContext(
        roomId: head.roomKey,
        glossary: head.glossary,
        glossaryRevision: head.config.glossaryRevision,
      ),
      isSuperChat: head.isSuperChat,
      maxThreads: offlinePermit?.threads ?? 0,
      cancelToken: cancelToken,
    );

    final completer = Completer<void>();
    late final _InFlightBatch handle;
    // Cancelled via `handle.cancelSynchronously()` on teardown, expiry, or stream done.
    // ignore: cancel_subscriptions
    late final StreamSubscription<TranslationEvent> sub;

    var receivedResult = false;
    final stopwatch = Stopwatch()..start();
    sub = head.translator
        .translate(req)
        .listen(
          (ev) {
            if (ev is TranslationUsage) {
              settle(ev);
              return;
            }
            final stillAuthorized =
                !_disposed &&
                gen == _dispatchGeneration &&
                (head.isAuthorized == null || head.isAuthorized!()) &&
                (head.isAuthorizedForChannel == null || head.isAuthorizedForChannel!(isSuperChat: head.isSuperChat)) &&
                (head.isEpochCurrent == null || head.isEpochCurrent!(head.epoch));
            if (!stillAuthorized) {
              _inFlight.remove(handle);
              handle.cancelSynchronously();
              return;
            }
            if (ev is TranslationResult) {
              final targets = byItemId[ev.itemId];
              if (targets == null) return;
              final translated = ev.translatedText.trim();
              if (translated.isEmpty) return;
              receivedResult = true;
              _putCache(targets.first.cacheKey, translated);
              for (final msg in targets) {
                store.put(
                  MessageTranslation(
                    presentationId: msg.presentationId,
                    roomKey: msg.roomKey,
                    translatedText: translated,
                    targetLanguage: msg.config.targetLanguage,
                    isSuperChat: msg.isSuperChat,
                    cacheKey: msg.cacheKey,
                  ),
                );
              }
            }
          },
          onError: (Object _) {
            _inFlight.remove(handle);
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            _inFlight.remove(handle);
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );

    handle = _InFlightBatch(
      subscription: sub,
      completer: completer,
      cancelToken: cancelToken,
      isSuperChat: head.isSuperChat,
      roomKey: head.roomKey,
      onCancelSettle: () {
        releasePermitOnce();
        settle(TranslationUsage(inputChars: totalChars, estimatedCostCents: reservedCents));
      },
    );
    _inFlight.add(handle);

    try {
      await completer.future;
      stopwatch.stop();
      if (receivedResult && !cancelToken.isCancelled && !_disposed && gen == _dispatchGeneration) {
        onTranslationTiming?.call(stopwatch.elapsedMilliseconds, fastPath: false);
      }
    } finally {
      _inFlight.remove(handle);
      releasePermitOnce();
      if (!settled) {
        settle(TranslationUsage(inputChars: totalChars, estimatedCostCents: reservedCents));
      }
    }
  }

  String? _lookupCache(String key) {
    final hit = _lru.remove(key);
    if (hit == null) return null;
    if (_clock().difference(hit.insertedAt) > cacheTtl) return null;
    _lru[key] = hit;
    return hit.value;
  }

  void _putCache(String key, String value) {
    _lru.remove(key);
    _lru[key] = _CacheEntry(value, _clock());
    while (_lru.length > cacheCapacity) {
      _lru.remove(_lru.keys.first);
    }
  }

  /// Deterministic cache key incorporating provider, endpoint identity, model,
  /// language pair, room, glossary revision, and resolved glossary fingerprint.
  static String buildCacheKey({
    required String normalizedText,
    required String sourceLanguage,
    required String targetLanguage,
    required String providerId,
    required String model,
    required int glossaryRevision,
    int endpointIdentity = 0,
    String roomKey = '',
    String glossaryFingerprint = '',
  }) =>
      '$providerId#$endpointIdentity|$model|$sourceLanguage>$targetLanguage|$roomKey|g$glossaryRevision|$glossaryFingerprint|$normalizedText';

  /// Skips empty messages, bare URLs/mentions, spam laughter (`www`), and messages
  /// predominantly already in [targetLanguage].
  static bool shouldSkipText(String text, {required String targetLanguage}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    if (RegExp(r'^(?:https?://\S+|@\S+)$', caseSensitive: false).hasMatch(trimmed)) return true;

    var cjkCount = 0;
    var kanaCount = 0;
    var hangulCount = 0;
    var latinCount = 0;
    var otherScriptCount = 0;

    for (final rune in trimmed.runes) {
      if (_isCjkIdeograph(rune)) {
        cjkCount++;
      } else if (_isKana(rune)) {
        kanaCount++;
      } else if (_isHangul(rune)) {
        hangulCount++;
      } else if (_isLatinLetter(rune)) {
        latinCount++;
      } else if (_isOtherLinguisticScript(rune)) {
        otherScriptCount++;
      }
    }

    final total = cjkCount + kanaCount + hangulCount + latinCount + otherScriptCount;
    if (total == 0) return true;
    if (RegExp(r'^([wWｗＷ]{3,}|\d+)$').hasMatch(trimmed)) return true;

    final target = targetLanguage.toLowerCase();
    if (target.startsWith('zh') &&
        cjkCount > 0 &&
        kanaCount == 0 &&
        hangulCount == 0 &&
        otherScriptCount == 0 &&
        cjkCount / total >= 0.75) {
      return true;
    }
    if (target.startsWith('ko') &&
        hangulCount > 0 &&
        kanaCount == 0 &&
        otherScriptCount == 0 &&
        hangulCount / total >= 0.75) {
      return true;
    }
    if (target.startsWith('ja') &&
        kanaCount > 0 &&
        hangulCount == 0 &&
        otherScriptCount == 0 &&
        (kanaCount + cjkCount) / total >= 0.85) {
      return true;
    }
    return false;
  }

  static bool _isCjkIdeograph(int r) => (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF);
  static bool _isKana(int r) => (r >= 0x3040 && r <= 0x309F) || (r >= 0x30A0 && r <= 0x30FF);
  static bool _isHangul(int r) => (r >= 0xAC00 && r <= 0xD7AF) || (r >= 0x1100 && r <= 0x11FF);
  static bool _isLatinLetter(int r) =>
      (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A) || (r >= 0x00C0 && r <= 0x024F);
  static bool _isOtherLinguisticScript(int r) =>
      (r >= 0x0370 && r <= 0x03FF) ||
      (r >= 0x0400 && r <= 0x052F) ||
      (r >= 0x0530 && r <= 0x058F) ||
      (r >= 0x0590 && r <= 0x06FF) ||
      (r >= 0x0900 && r <= 0x097F) ||
      (r >= 0x0E00 && r <= 0x0EFF) ||
      (r >= 0x10A0 && r <= 0x10FF) ||
      (r >= 0x1E00 && r <= 0x1EFF);

  /// Disposes timers and cancels all queued and in-flight requests.
  void dispose() {
    _disposed = true;
    suspendAndClear();
  }
}

final class _InFlightBatch {
  new({
    required this.subscription,
    required this.completer,
    required this.cancelToken,
    required this.onCancelSettle,
    required this.isSuperChat,
    required this.roomKey,
  });

  final StreamSubscription<TranslationEvent> subscription;
  final Completer<void> completer;
  final TranslationCancelToken cancelToken;
  final void Function() onCancelSettle;
  final bool isSuperChat;
  final String roomKey;

  void cancelSynchronously() {
    cancelToken.cancel();
    unawaited(subscription.cancel().catchError((Object _) {}));
    onCancelSettle();
    if (!completer.isCompleted) completer.complete();
  }
}

final class _CacheEntry {
  const new(this.value, this.insertedAt);
  final String value;
  final DateTime insertedAt;
}

final class _PendingMessage {
  const new({
    required this.presentationId,
    required this.roomKey,
    required this.text,
    required this.cacheKey,
    required this.config,
    required this.epoch,
    required this.dispatchGeneration,
    required this.isSuperChat,
    required this.translator,
    required this.glossary,
    required this.isEpochCurrent,
    required this.isAuthorizedForChannel,
    required this.isAuthorized,
    required this.reserveBudget,
    required this.onSettleUsage,
    required this.onUsage,
    required this.canSpendBudget,
    required this.acquireOfflinePermit,
    required this.releaseOfflinePermit,
  });

  final String presentationId;
  final String roomKey;
  final String text;
  final String cacheKey;
  final MessageTranslationConfig config;
  final TranslationEpoch epoch;
  final int dispatchGeneration;
  final bool isSuperChat;
  final TextTranslator translator;
  final Map<String, String> glossary;
  final bool Function(TranslationEpoch)? isEpochCurrent;
  final bool Function({required bool isSuperChat})? isAuthorizedForChannel;
  final bool Function()? isAuthorized;
  final double? Function(int estimatedChars, int itemCount)? reserveBudget;
  final void Function(TranslationUsage usage, double reservedCents)? onSettleUsage;
  final void Function(TranslationUsage usage)? onUsage;
  final bool Function()? canSpendBudget;
  final OfflineThreadPermit? Function()? acquireOfflinePermit;
  final void Function(OfflineThreadPermit permit)? releaseOfflinePermit;
}
