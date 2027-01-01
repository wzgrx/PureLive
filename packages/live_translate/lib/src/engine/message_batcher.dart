import 'dart:async';
import 'dart:collection';

import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/runtime_models.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/glossary_resolver.dart';
import 'package:live_translate/src/engine/http_cooldown_registry.dart';
import 'package:live_translate/src/engine/media_resource_arbiter.dart';
import 'package:live_translate/src/engine/message_translation_store.dart';
import 'package:live_translate/src/engine/slang_glossary_catalog.dart';

export 'http_cooldown_registry.dart';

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
    this.shouldDeferRegularChat,
    this.instantResolver,
    this.onTranslationTiming,
    this.onItemsSettledWithoutTranslation,
    this.maxBatchItems = 16,
    this.maxBatchChars = 2000,
    this.maxConcurrentSuperChat = 2,
    this.maxPendingChat = 192,
    this.maxPendingSuperChat = 32,
    this.maxPendingWait = const Duration(seconds: 15),
    this.batchTimeout = const Duration(seconds: 12),
    this.cacheCapacity = 2000,
    this.cacheTtl = const Duration(minutes: 20),
    DateTime Function()? clock,
    HttpEndpointCooldownRegistry? cooldownRegistry,
  }) : _clock = clock ?? DateTime.now,
       _cooldowns = cooldownRegistry ?? HttpEndpointCooldownRegistry(clock: clock);

  final HttpEndpointCooldownRegistry _cooldowns;

  /// Read-only sidecar store receiving completed message translations.
  final MessageTranslationStore store;

  /// Batch coalescing window for visible regular chat messages.
  final Duration batchWindow;

  /// Resolves the current profile's window, falling back to [batchWindow].
  final Duration Function()? batchWindowResolver;

  /// Lets regular chat yield to higher-priority work without delaying SuperChat.
  final bool Function()? shouldDeferRegularChat;

  /// A translation, an empty string to skip, or null to continue to the provider.
  final String? Function(String sourceText, String targetLanguage)? instantResolver;

  /// Receives one sample per successful provider batch or immediate translation.
  final void Function(int latencyMs, {required bool fastPath})? onTranslationTiming;

  /// Notifies callers cleanly (after queue mutation) whenever one or more
  /// presentation IDs terminate without writing a [MessageTranslation] to [store]
  /// (skipped, overflowed, expired, cancelled, same-language, empty, error, or timeout).
  final void Function(List<String> presentationIds, String reason)? onItemsSettledWithoutTranslation;

  /// Maximum items per single batch request.
  final int maxBatchItems;

  /// Maximum characters per single batch request.
  final int maxBatchChars;

  /// Maximum concurrent in-flight SuperChat translation requests.
  final int maxConcurrentSuperChat;

  /// Hard queue ceiling for unseen regular chat items (oldest dropped under burst load).
  final int maxPendingChat;

  /// Hard queue ceiling for pending SuperChat items.
  final int maxPendingSuperChat;

  /// Maximum age a queued message may wait before being dropped as stale.
  final Duration maxPendingWait;

  /// Per-batch translation timeout preventing stalled providers from pinning thread permits.
  final Duration batchTimeout;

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
  Timer? _superChatRetryTimer;
  Timer? _expiryTimer;
  Object? _flushMicrotask;
  int _requestSeq = 0;
  int _dispatchGeneration = 0;
  int _droppedPendingCount = 0;
  bool _flushingRegular = false;
  Duration? _retryRegularAfterFlush;
  int _inFlightSuperChat = 0;
  bool _disposed = false;

  /// Number of queued regular chat and SuperChat items awaiting dispatch.
  int get pendingCount => _pendingChat.length + _pendingSuperChat.length;

  /// Count of queued items dropped because queue caps were exceeded under burst load.
  int get droppedPendingCount => _droppedPendingCount;

  /// Number of active entries currently in the LRU cache.
  int get cacheSize => _lru.length;

  /// Current dispatch generation fence.
  int get dispatchGeneration => _dispatchGeneration;

  /// Number of active in-flight HTTP/translator requests.
  int get activeInFlightCount => _inFlight.length;

  void _notifySettledWithoutTranslation(List<String> ids, String reason) {
    if (ids.isEmpty || onItemsSettledWithoutTranslation == null) return;
    try {
      onItemsSettledWithoutTranslation!(List<String>.unmodifiable(ids), reason);
    } on Object {
      // Isolate observer exceptions from batcher state.
    }
  }

  /// Wakes queued chat immediately when speech finishes or an offline permit becomes available.
  void notifyPermitAvailable() {
    if (_disposed) return;
    if (_pendingSuperChat.isNotEmpty) {
      _superChatRetryTimer?.cancel();
      _superChatRetryTimer = null;
      unawaited(_drainSuperChat());
    }
    if (_pendingChat.isNotEmpty && !_flushingRegular) {
      _cancelScheduledFlush();
      unawaited(flush());
    }
  }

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
    List<GlossaryEntry> glossaryEntries = const [],
    int glossaryRevision = 0,
    bool builtInSlangEnabled = true,
    List<String> enabledSlangPacks = SlangPackCategory.defaultEnabledIds,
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
    if (_disposed || (isEpochCurrent != null && !isEpochCurrent(epoch))) {
      _notifySettledWithoutTranslation([presentationId], 'stale_epoch');
      return false;
    }

    final isSuperChat = message.kind == TranslatableChatKind.superChat;
    final isRegularChat = message.kind == TranslatableChatKind.text;
    if (!isSuperChat && !isRegularChat) {
      _notifySettledWithoutTranslation([presentationId], 'unsupported_kind');
      return false;
    }
    if (isSuperChat && !authorization.effectiveSuperChat) {
      _notifySettledWithoutTranslation([presentationId], 'unauthorized');
      return false;
    }
    if (isRegularChat && !authorization.effectiveVisibleChat) {
      _notifySettledWithoutTranslation([presentationId], 'unauthorized');
      return false;
    }
    if (isAuthorized != null && !isAuthorized()) {
      _notifySettledWithoutTranslation([presentationId], 'unauthorized');
      return false;
    }
    if (isAuthorizedForChannel != null && !isAuthorizedForChannel(isSuperChat: isSuperChat)) {
      _notifySettledWithoutTranslation([presentationId], 'unauthorized');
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
          sourceText: plainText,
          isSuperChat: isSuperChat,
          cacheKey: cacheKey,
        ),
      );
      onTranslationTiming?.call(0, fastPath: true);
    }

    // The offline dictionary can recognize tokens (`8888`, `💀`, `KEKW`) that the generic noise filter drops.
    // When a high-tier engine (e.g. Hy-MT3 1.8B) refines SuperChats, bypass ML Kit draft cache hits while STILL
    // running exact glossary/slang dictionary lookup BEFORE generic noise filtering so valid SuperChats are never dropped!
    final bypassDraftInstant = isSuperChat && (translator?.capabilities.usesDraftPreviewTier ?? false);
    if (!bypassDraftInstant) {
      final instant = instantResolver?.call(plainText, targetLanguage);
      if (instant != null) {
        if (instant.isNotEmpty) {
          storeInstant(instant);
        } else {
          _notifySettledWithoutTranslation([presentationId], 'noise');
        }
        return false;
      }
    } else {
      final dictHit = GlossaryTermProtector.matchExact(
        cleanedText: plainText,
        userGlossary: glossaryEntries.isNotEmpty ? const {} : glossary,
        userGlossaryEntries: glossaryEntries,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        builtInSlangEnabled: builtInSlangEnabled,
        enabledSlangPacks: enabledSlangPacks,
      );
      if (dictHit != null && dictHit.isNotEmpty) {
        storeInstant(dictHit);
        return false;
      }
    }
    if (translator == null || shouldSkipText(plainText, targetLanguage: targetLanguage)) {
      _notifySettledWithoutTranslation([presentationId], translator == null ? 'no_translator' : 'skipped');
      return false;
    }

    final caps = translator.capabilities;
    final effectiveMaxChars = caps.maxBatchChars > 0
        ? (caps.maxBatchChars < maxBatchChars ? caps.maxBatchChars : maxBatchChars)
        : maxBatchChars;
    final clippedText = plainText.length > effectiveMaxChars ? plainText.substring(0, effectiveMaxChars) : plainText;

    final baseGlossaryFp = glossaryEntries.isNotEmpty
        ? GlossaryResolver.fingerprintEntries(glossaryEntries)
        : GlossaryResolver.fingerprint(glossary);
    final slangSig = builtInSlangEnabled ? enabledSlangPacks.join(',') : 'off';
    final tierSig = isSuperChat && caps.usesDraftPreviewTier ? '|sc' : '';
    final glossaryFingerprint = '$baseGlossaryFp|s:$slangSig$tierSig';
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
      glossaryEntries: List<GlossaryEntry>.unmodifiable(glossaryEntries),
      builtInSlangEnabled: builtInSlangEnabled,
      enabledSlangPacks: List<String>.unmodifiable(enabledSlangPacks),
      isEpochCurrent: isEpochCurrent,
      isAuthorizedForChannel: isAuthorizedForChannel,
      isAuthorized: isAuthorized,
      reserveBudget: reserveBudget,
      onSettleUsage: onSettleUsage,
      onUsage: onUsage,
      canSpendBudget: canSpendBudget,
      acquireOfflinePermit: acquireOfflinePermit,
      releaseOfflinePermit: releaseOfflinePermit,
      enqueuedAt: _clock(),
    );

    if (isSuperChat) {
      final evictedIds = <String>[];
      while (_pendingSuperChat.length >= maxPendingSuperChat) {
        evictedIds.add(_pendingSuperChat.removeAt(0).presentationId);
        _droppedPendingCount++;
      }
      _pendingSuperChat.add(pending);
      _armExpiryTimer();
      _notifySettledWithoutTranslation(evictedIds, 'overflow');
      await _drainSuperChat();
      return true;
    }

    final evictedIds = <String>[];
    while (_pendingChat.length >= maxPendingChat) {
      evictedIds.add(_pendingChat.removeAt(0).presentationId);
      _droppedPendingCount++;
    }
    _pendingChat.add(pending);
    _armExpiryTimer();
    _notifySettledWithoutTranslation(evictedIds, 'overflow');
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

  void _armExpiryTimer() {
    if (_disposed || (_pendingChat.isEmpty && _pendingSuperChat.isEmpty)) {
      _expiryTimer?.cancel();
      _expiryTimer = null;
      return;
    }
    if (_expiryTimer != null) return;
    _expiryTimer = Timer(maxPendingWait, _pruneExpiredPending);
  }

  void _pruneExpiredPending() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    if (_disposed) return;
    final droppedIds = <String>[];
    _pendingChat.removeWhere((m) {
      final drop = m.dispatchGeneration != _dispatchGeneration || _isPendingExpired(m);
      if (drop) droppedIds.add(m.presentationId);
      return drop;
    });
    _pendingSuperChat.removeWhere((m) {
      final drop = m.dispatchGeneration != _dispatchGeneration || _isPendingExpired(m);
      if (drop) droppedIds.add(m.presentationId);
      return drop;
    });
    _droppedPendingCount += droppedIds.length;
    if (_pendingChat.isNotEmpty || _pendingSuperChat.isNotEmpty) {
      _armExpiryTimer();
    }
    _notifySettledWithoutTranslation(droppedIds, 'expired');
  }

  void _scheduleSuperChatRetry() {
    if (_disposed || _superChatRetryTimer != null || _pendingSuperChat.isEmpty) return;
    _superChatRetryTimer = Timer(const Duration(milliseconds: 120), () {
      _superChatRetryTimer = null;
      if (!_disposed && _pendingSuperChat.isNotEmpty) {
        unawaited(_drainSuperChat());
      }
    });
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
    final droppedIds = <String>[];
    _pendingChat.removeWhere((item) {
      final drop = !item.isSuperChat && !visiblePresentationIds.contains(item.presentationId);
      if (drop) droppedIds.add(item.presentationId);
      return drop;
    });
    if (_pendingChat.isEmpty) _cancelScheduledFlush();
    _notifySettledWithoutTranslation(droppedIds, 'invisible');
    return droppedIds.length;
  }

  /// Clears queued & in-flight work for a single channel (`superChat` or regular chat).
  void clearChannel({required bool superChat}) {
    final droppedIds = <String>[];
    if (superChat) {
      for (final m in _pendingSuperChat) {
        droppedIds.add(m.presentationId);
      }
      _pendingSuperChat.clear();
      _superChatRetryTimer?.cancel();
      _superChatRetryTimer = null;
    } else {
      for (final m in _pendingChat) {
        droppedIds.add(m.presentationId);
      }
      _pendingChat.clear();
      _retryRegularAfterFlush = null;
      _cancelScheduledFlush();
    }
    if (_pendingChat.isEmpty && _pendingSuperChat.isEmpty) {
      _expiryTimer?.cancel();
      _expiryTimer = null;
    }
    final matching = _inFlight.where((b) => b.isSuperChat == superChat).toList(growable: false);
    for (final b in matching) {
      _inFlight.remove(b);
      b.cancelSynchronously();
    }
    _notifySettledWithoutTranslation(droppedIds, 'cancelled');
  }

  /// Synchronously invalidates dispatch generation, cancels timers, empties queues,
  /// and cancels + completes every active batch so OFF emits zero outbound requests.
  void suspendAndClear([String? roomKey]) {
    _dispatchGeneration++;
    _retryRegularAfterFlush = null;
    _cancelScheduledFlush();
    _superChatRetryTimer?.cancel();
    _superChatRetryTimer = null;
    final droppedIds = <String>[];
    if (roomKey == null) {
      for (final m in _pendingChat) {
        droppedIds.add(m.presentationId);
      }
      for (final m in _pendingSuperChat) {
        droppedIds.add(m.presentationId);
      }
      _pendingChat.clear();
      _pendingSuperChat.clear();
    } else {
      _pendingChat.removeWhere((m) {
        final drop = m.roomKey == roomKey;
        if (drop) droppedIds.add(m.presentationId);
        return drop;
      });
      _pendingSuperChat.removeWhere((m) {
        final drop = m.roomKey == roomKey;
        if (drop) droppedIds.add(m.presentationId);
        return drop;
      });
    }
    if (_pendingChat.isEmpty && _pendingSuperChat.isEmpty) {
      _expiryTimer?.cancel();
      _expiryTimer = null;
    }
    final batches = _inFlight.where((b) => roomKey == null || b.roomKey == roomKey).toList(growable: false);
    for (final batch in batches) {
      _inFlight.remove(batch);
      batch.cancelSynchronously();
    }
    _notifySettledWithoutTranslation(droppedIds, 'cancelled');
  }

  /// Alias for [suspendAndClear].
  void clearPending([String? roomKey]) => suspendAndClear(roomKey);

  bool _isPendingExpired(_PendingMessage msg) => _clock().difference(msg.enqueuedAt) > maxPendingWait;

  void _requeueOnPermitUnavailable(List<_PendingMessage> batch) {
    if (_disposed || batch.isEmpty) return;
    final head = batch.first;
    final targetQueue = head.isSuperChat ? _pendingSuperChat : _pendingChat;
    final maxCap = head.isSuperChat ? maxPendingSuperChat : maxPendingChat;
    final fresh = <_PendingMessage>[];
    final droppedIds = <String>[];
    for (final m in batch) {
      if (m.dispatchGeneration == _dispatchGeneration && !_isPendingExpired(m)) {
        fresh.add(m);
      } else {
        droppedIds.add(m.presentationId);
      }
    }
    if (fresh.isEmpty) {
      _notifySettledWithoutTranslation(droppedIds, 'expired');
      return;
    }
    targetQueue.insertAll(0, fresh);
    while (targetQueue.length > maxCap) {
      droppedIds.add(targetQueue.removeLast().presentationId);
      _droppedPendingCount++;
    }
    if (head.isSuperChat) {
      _scheduleSuperChatRetry();
    } else if (_flushingRegular) {
      // Defer timer arming until `flush()` exits its `_flushingRegular` guard.
      _retryRegularAfterFlush = const Duration(milliseconds: 120);
    } else {
      _scheduleFlush(const Duration(milliseconds: 120));
    }
    _armExpiryTimer();
    _notifySettledWithoutTranslation(droppedIds, 'overflow');
  }

  Future<void> _drainSuperChat() async {
    while (!_disposed && _pendingSuperChat.isNotEmpty && _inFlightSuperChat < maxConcurrentSuperChat) {
      final next = _pendingSuperChat.removeAt(0);
      if (next.dispatchGeneration != _dispatchGeneration || _isPendingExpired(next)) {
        _droppedPendingCount++;
        _notifySettledWithoutTranslation([next.presentationId], 'expired');
        continue;
      }
      _inFlightSuperChat++;
      var permitUnavailable = false;
      try {
        permitUnavailable = !(await _dispatchBatch([next]));
      } finally {
        _inFlightSuperChat--;
      }
      if (permitUnavailable) break;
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
        if (first.dispatchGeneration != _dispatchGeneration || _isPendingExpired(first)) {
          _pendingChat.removeAt(0);
          _droppedPendingCount++;
          _notifySettledWithoutTranslation([first.presentationId], 'expired');
          continue;
        }
        if (shouldDeferRegularChat?.call() == true) {
          // _scheduleFlush can arm the retry only after the flush guard is released.
          _retryRegularAfterFlush = const Duration(milliseconds: 60);
          break;
        }
        final caps = first.translator.capabilities;
        final effMaxItems = _effectiveMaxItems(caps);
        final effMaxChars = caps.maxBatchChars > 0
            ? (caps.maxBatchChars < maxBatchChars ? caps.maxBatchChars : maxBatchChars)
            : maxBatchChars;

        final batch = <_PendingMessage>[];
        final expiredIds = <String>[];
        var chars = 0;
        var i = 0;
        while (i < _pendingChat.length && batch.length < effMaxItems) {
          final candidate = _pendingChat[i];
          if (candidate.dispatchGeneration != _dispatchGeneration || _isPendingExpired(candidate)) {
            _pendingChat.removeAt(i);
            _droppedPendingCount++;
            expiredIds.add(candidate.presentationId);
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
        _notifySettledWithoutTranslation(expiredIds, 'expired');
        if (batch.isEmpty) break;
        final dispatched = await _dispatchBatch(batch);
        if (!dispatched) break;
        // Under sustained burst load with a 0 ms idle window, yield a brief 16 ms coalescing
        // boundary when fewer than a full batch remain so rapid arrivals group efficiently.
        final configuredWindow = batchWindowResolver?.call() ?? batchWindow;
        if (!_disposed &&
            configuredWindow <= Duration.zero &&
            caps.supportsBatch &&
            _pendingChat.isNotEmpty &&
            _pendingChat.length < effMaxItems) {
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
      }
    } finally {
      _flushingRegular = false;
      final retry = _retryRegularAfterFlush;
      _retryRegularAfterFlush = null;
      if (!_disposed && retry != null && _pendingChat.isNotEmpty) {
        _scheduleFlush(retry);
      }
    }
  }

  int _effectiveMaxItems(TextCapabilities caps) {
    if (!caps.supportsBatch) return 1;
    final capLimit = caps.maxBatchItems > 0 ? caps.maxBatchItems : maxBatchItems;
    return capLimit < maxBatchItems ? capLimit : maxBatchItems;
  }

  Future<bool> _dispatchBatch(List<_PendingMessage> batch) async {
    if (batch.isEmpty || _disposed) return true;
    final head = batch.first;
    final gen = head.dispatchGeneration;
    List<String> allBatchIds() => [for (final m in batch) m.presentationId];

    final endpoint = '${head.config.providerId}#${head.config.endpointIdentity}';
    bool authorized() =>
        !_disposed &&
        gen == _dispatchGeneration &&
        (head.isAuthorized?.call() ?? true) &&
        (head.isAuthorizedForChannel?.call(isSuperChat: head.isSuperChat) ?? true) &&
        (head.isEpochCurrent?.call(head.epoch) ?? true);

    if (!authorized() || _cooldowns.isCoolingDown(endpoint) || !(head.canSpendBudget?.call() ?? true)) {
      _notifySettledWithoutTranslation(allBatchIds(), 'rejected');
      return true;
    }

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
      if (offlinePermit == null) {
        _requeueOnPermitUnavailable(batch);
        return false;
      }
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
        _notifySettledWithoutTranslation(allBatchIds(), 'budget');
        return true;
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
    TranslationError? failureError;
    var emittedAnyOutput = false;
    _InFlightBatch? handle;
    var receivedResult = false;
    var timedOut = false;
    var hadError = false;
    final translatedIds = <String>{};
    final stopwatch = Stopwatch()..start();

    void settleFallback() {
      final error = failureError;
      if (!receivedResult && error != null && HttpEndpointCooldownRegistry.shouldSettleZeroCost(error)) {
        settle(const TranslationUsage());
      } else {
        settle(TranslationUsage(inputChars: totalChars, estimatedCostCents: reservedCents));
      }
    }

    Future<void> attempt() async {
      final completer = Completer<void>();
      failureError = null;
      final req = TranslationRequest(
        requestId: 'msg_${++_requestSeq}',
        epoch: head.epoch,
        items: uniqueItems,
        sourceLanguage: head.config.sourceLanguage,
        targetLanguage: head.config.targetLanguage,
        context: TranslationContext(
          roomId: head.roomKey,
          glossary: head.glossary,
          glossaryEntries: head.glossaryEntries,
          glossaryRevision: head.config.glossaryRevision,
          builtInSlangEnabled: head.builtInSlangEnabled,
          enabledSlangPacks: head.enabledSlangPacks,
        ),
        isSuperChat: head.isSuperChat,
        isChat: !head.isSuperChat,
        maxThreads: offlinePermit?.threads ?? 0,
        cancelToken: cancelToken,
      );

      final sub = head.translator
          .translate(req)
          .listen(
            (ev) {
              if (ev is TranslationUsage) {
                settle(ev);
                return;
              }
              if (!authorized()) {
                cancelToken.cancel();
                handle?.cancelSynchronously();
                return;
              }
              if (ev is TranslationFailure) {
                failureError = ev.error;
                if (ev.error.kind == TranslationErrorKind.rateLimited) {
                  _cooldowns.recordCooldown(endpoint, ev.error.retryAfter ?? const Duration(seconds: 5));
                }
              }
              if (ev is TranslationPartial || ev is TranslationResult) emittedAnyOutput = true;
              if (ev is TranslationResult) {
                if (ev.isSameLanguage) return;
                final targets = byItemId[ev.itemId];
                if (targets == null) return;
                final translated = ev.translatedText.trim();
                if (translated.isEmpty) return;
                receivedResult = true;
                if (!ev.isFallbackTier) {
                  _putCache(targets.first.cacheKey, translated);
                }
                for (final msg in targets) {
                  translatedIds.add(msg.presentationId);
                  store.put(
                    MessageTranslation(
                      presentationId: msg.presentationId,
                      roomKey: msg.roomKey,
                      translatedText: translated,
                      targetLanguage: msg.config.targetLanguage,
                      sourceText: msg.text,
                      isSuperChat: msg.isSuperChat,
                      cacheKey: msg.cacheKey,
                    ),
                  );
                }
              }
            },
            onError: (Object _) {
              hadError = true;
              if (!completer.isCompleted) completer.complete();
            },
            onDone: () {
              if (!completer.isCompleted) completer.complete();
            },
            cancelOnError: true,
          );

      final active = _InFlightBatch(
        subscription: sub,
        completer: completer,
        cancelToken: cancelToken,
        isSuperChat: head.isSuperChat,
        roomKey: head.roomKey,
        onCancelSettle: () {
          releasePermitOnce();
          settleFallback();
        },
      );
      handle = active;
      _inFlight.add(active);
      if (cancelToken.isCancelled) active.cancelSynchronously();

      await completer.future.timeout(
        batchTimeout,
        onTimeout: () {
          timedOut = true;
          active.cancelSynchronously();
        },
      );
    }

    try {
      await attempt();
      final error = failureError;
      bool canRetry() =>
          error != null &&
          !settled &&
          !cancelToken.isCancelled &&
          authorized() &&
          HttpEndpointCooldownRegistry.shouldRetryBatchOnce(
            error: error,
            isSuperChat: head.isSuperChat,
            emittedAnyOutput: emittedAnyOutput,
            elapsed: _clock().difference(head.enqueuedAt),
          );
      if (canRetry()) {
        await Future<void>.delayed(HttpEndpointCooldownRegistry.batchRetryDelay(error!));
        if (canRetry() && !_cooldowns.isCoolingDown(endpoint)) {
          _inFlight.remove(handle);
          await attempt();
        }
      }
      stopwatch.stop();
      if (receivedResult && !cancelToken.isCancelled && !_disposed && gen == _dispatchGeneration) {
        onTranslationTiming?.call(stopwatch.elapsedMilliseconds, fastPath: false);
      }
    } on Object {
      hadError = true;
      // Synchronous translator/subscription throw is contained so permits and budget settle cleanly.
    } finally {
      if (handle != null) _inFlight.remove(handle);
      releasePermitOnce();
      if (!settled) settleFallback();
      final unsettled = [
        for (final msg in batch)
          if (!translatedIds.contains(msg.presentationId)) msg.presentationId,
      ];
      if (unsettled.isNotEmpty) {
        final reason = timedOut
            ? 'timeout'
            : (cancelToken.isCancelled ? 'cancelled' : (hadError ? 'error' : 'untranslated'));
        _notifySettledWithoutTranslation(unsettled, reason);
      }
    }
    return true;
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
    required this.builtInSlangEnabled,
    required this.enabledSlangPacks,
    required this.isEpochCurrent,
    required this.isAuthorizedForChannel,
    required this.isAuthorized,
    required this.reserveBudget,
    required this.onSettleUsage,
    required this.onUsage,
    required this.canSpendBudget,
    required this.acquireOfflinePermit,
    required this.releaseOfflinePermit,
    required this.enqueuedAt,
    this.glossaryEntries = const [],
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
  final List<GlossaryEntry> glossaryEntries;
  final bool builtInSlangEnabled;
  final List<String> enabledSlangPacks;
  final bool Function(TranslationEpoch)? isEpochCurrent;
  final bool Function({required bool isSuperChat})? isAuthorizedForChannel;
  final bool Function()? isAuthorized;
  final double? Function(int estimatedChars, int itemCount)? reserveBudget;
  final void Function(TranslationUsage usage, double reservedCents)? onSettleUsage;
  final void Function(TranslationUsage usage)? onUsage;
  final bool Function()? canSpendBudget;
  final OfflineThreadPermit? Function()? acquireOfflinePermit;
  final void Function(OfflineThreadPermit permit)? releaseOfflinePermit;
  final DateTime enqueuedAt;
}
