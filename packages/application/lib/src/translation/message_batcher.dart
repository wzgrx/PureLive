import 'dart:async';
import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';

import 'media_resource_arbiter.dart';
import 'subtitle_normalizer.dart';

/// Read-only sidecar store mapping `(roomKey, presentationId)` -> [MessageTranslation].
/// Original [ChatEvent] instances are NEVER mutated.
final class MessageTranslationStore {
  MessageTranslationStore({this.maxEntriesPerRoom = 2000});

  final int maxEntriesPerRoom;
  final Map<String, LinkedHashMap<String, MessageTranslation>> _byRoom = {};
  final StreamController<MessageTranslation> _updates =
      StreamController<MessageTranslation>.broadcast();

  Stream<MessageTranslation> get updates => _updates.stream;

  // Allocate only for mounted rows. Keep the stream stable across parent builds.
  final _rows = <(String, String), StreamController<void>>{};

  Stream<void> watchRow(String roomKey, String presentationId) {
    if (_updates.isClosed) return const Stream<void>.empty();
    final key = (roomKey, presentationId);
    return _rows.putIfAbsent(key, () {
      late final StreamController<void> row;
      row = StreamController<void>.broadcast(onCancel: () {
        // A reverse list may move the same message between slots in one frame.
        scheduleMicrotask(() {
          if (row.hasListener || !identical(_rows[key], row)) return;
          _rows.remove(key);
          unawaited(row.close());
        });
      });
      return row;
    }).stream;
  }

  void _notify(String roomKey, String id) => _rows[(roomKey, id)]?.add(null);

  MessageTranslation? lookup(String roomKey, String presentationId) =>
      _byRoom[roomKey]?[presentationId];

  Map<String, MessageTranslation> snapshotForRoom(String roomKey) =>
      Map.unmodifiable(_byRoom[roomKey] ?? const {});

  void put(MessageTranslation item) {
    final map = _byRoom.putIfAbsent(
      item.roomKey,
      () => LinkedHashMap<String, MessageTranslation>(),
    );
    map.remove(item.presentationId);
    map[item.presentationId] = item;
    while (map.length > maxEntriesPerRoom) {
      final oldest = map.keys.first;
      map.remove(oldest);
      _notify(item.roomKey, oldest);
    }
    _notify(item.roomKey, item.presentationId);
    if (!_updates.isClosed) {
      _updates.add(item);
    }
  }

  void clearRoom(String roomKey) {
    if (_byRoom.remove(roomKey) == null) return;
    for (final key in _rows.keys) {
      if (key.$1 == roomKey) _notify(roomKey, key.$2);
    }
  }

  void clearAll() {
    _byRoom.clear();
    for (final row in _rows.values) {
      row.add(null);
    }
  }

  Future<void> dispose() async {
    _byRoom.clear();
    final rows = _rows.values.toList();
    _rows.clear();
    for (final row in rows) {
      unawaited(row.close());
    }
    await _updates.close();
  }
}

/// Immutable configuration identity for message batch compatibility and cache keying (P1-15 / P1-65).
final class MessageTranslationConfig {
  const MessageTranslationConfig({
    required this.providerId,
    required this.endpointIdentity,
    required this.model,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.roomKey,
    required this.glossaryRevision,
    required this.glossaryFingerprint,
  });

  final String providerId;
  final int endpointIdentity;
  final String model;
  final String sourceLanguage;
  final String targetLanguage;
  final String roomKey;
  final int glossaryRevision;
  final String glossaryFingerprint;

  @override
  bool operator ==(Object other) =>
      other is MessageTranslationConfig &&
      other.providerId == providerId &&
      other.endpointIdentity == endpointIdentity &&
      other.model == model &&
      other.sourceLanguage == sourceLanguage &&
      other.targetLanguage == targetLanguage &&
      other.roomKey == roomKey &&
      other.glossaryRevision == glossaryRevision &&
      other.glossaryFingerprint == glossaryFingerprint;

  @override
  int get hashCode => Object.hash(
    providerId,
    endpointIdentity,
    model,
    sourceLanguage,
    targetLanguage,
    roomKey,
    glossaryRevision,
    glossaryFingerprint,
  );
}

final class _InFlightBatch {
  _InFlightBatch({
    required this.targets,
    required this.completer,
    required this.cancelToken,
    required this.onCancelSettle,
    required this.isSuperChat,
    required this.roomKey,
  });

  final Map<String, List<_PendingMessage>> targets;
  StreamSubscription<TranslationEvent>? subscription;
  final Completer<void> completer;
  final TranslationCancelToken cancelToken;
  final void Function() onCancelSettle;
  final bool isSuperChat;
  final String roomKey;

  void cancelSynchronously() {
    // P0-3: Abort underlying pending HTTP transport synchronously on cancellation!
    cancelToken.cancel();
    unawaited(subscription?.cancel().catchError((Object _) {}));
    onCancelSettle();
    if (!completer.isCompleted) {
      completer.complete();
    }
  }
}

/// Micro-batcher for SuperChat (immediate high-priority, bounded concurrency) and
/// visible chat messages (400–600ms batch window, serialized flush, provider limit enforcement).
///
/// R2 fixes:
/// - **P0-7 / P1-11**: Every in-flight batch tracks `(subscription, completer, settle)`.
///   [suspendAndClear] synchronously cancels subscriptions, completes their completers,
///   and settles reservations once so `_flushingRegular` & SC slots never leak or deadlock!
/// - **P1-10**: Rejects dispatch immediately when `reserveBudget` returns `< 0` (`null`).
/// - **P1-12**: Supports per-channel authorization & selective [clearChannel].
/// - **P1-15**: Includes immutable `endpointIdentity` in [buildCacheKey].
final class MessageBatcher {
  MessageBatcher({
    required this.store,
    this.batchWindow = const Duration(milliseconds: 500),
    this.maxBatchItems = 16,
    this.maxBatchChars = 2000,
    this.maxConcurrentSuperChat = 2,
    this.cacheCapacity = 2000,
    this.cacheTtl = const Duration(minutes: 20),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MessageTranslationStore store;
  final Duration batchWindow;
  final int maxBatchItems;
  final int maxBatchChars;
  final int maxConcurrentSuperChat;
  final int cacheCapacity;
  final Duration cacheTtl;
  final DateTime Function() _clock;

  final LinkedHashMap<String, _CacheEntry> _lru = LinkedHashMap();
  final List<_PendingMessage> _pendingChat = [];
  final List<_PendingMessage> _pendingSuperChat = [];
  final Set<_InFlightBatch> _inFlight = {};

  Timer? _flushTimer;
  int _requestSeq = 0;
  int _dispatchGeneration = 0;
  bool _flushingRegular = false;
  int _inFlightSuperChat = 0;
  bool _disposed = false;

  int get pendingCount => _pendingChat.length + _pendingSuperChat.length;
  int get cacheSize => _lru.length;
  int get dispatchGeneration => _dispatchGeneration;
  int get activeInFlightCount => _inFlight.length;

  /// Enqueues a read-only [ChatEvent] for sidecar translation.
  Future<bool> enqueue({
    required ChatEvent event,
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
    if (_disposed || translator == null) return false;

    final isSuperChat = event.kind == ChatKind.highlight;
    final isRegularChat = event.kind == ChatKind.text;
    if (!isSuperChat && !isRegularChat) return false;
    if (isSuperChat && !authorization.effectiveSuperChat) return false;
    if (isRegularChat && !authorization.effectiveVisibleChat) return false;
    if (isAuthorized != null && !isAuthorized()) return false;
    if (isAuthorizedForChannel != null &&
        !isAuthorizedForChannel(isSuperChat: isSuperChat)) {
      return false;
    }

    final plainText = event.withoutPictures.trim();
    // A user-selected Japanese source can contain only Han characters.
    // Keep URL/emoji filtering but do not discard that as already Chinese.
    final explicitJapanese = OfflineLanguageMatrix.base(sourceLanguage) == 'ja' &&
        targetLanguage.toLowerCase().startsWith('zh');
    if (shouldSkipText(plainText, targetLanguage: explicitJapanese ? '' : targetLanguage)) {
      return false;
    }

    final caps = translator.capabilities;
    final effectiveMaxChars = caps.maxBatchChars > 0
        ? (caps.maxBatchChars < maxBatchChars
              ? caps.maxBatchChars
              : maxBatchChars)
        : maxBatchChars;
    final clippedText = plainText.length > effectiveMaxChars
        ? plainText.substring(0, effectiveMaxChars)
        : plainText;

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

    final existing = store.lookup(roomKey, presentationId);
    if (existing?.cacheKey == cacheKey && existing?.isSuperChat == isSuperChat) {
      return false;
    }
    // Changing one channel's settings can re-announce the other channel's
    // visible rows. Do not reserve or send the same work a second time.
    bool same(_PendingMessage other) =>
        other.presentationId == presentationId && other.epoch == epoch &&
        other.roomKey == roomKey && other.cacheKey == cacheKey;
    final pendingChannel = isSuperChat ? _pendingSuperChat : _pendingChat;
    if (pendingChannel.any(same) || _inFlight.any((batch) =>
        batch.isSuperChat == isSuperChat && batch.roomKey == roomKey &&
        batch.targets.values.any((rows) => rows.any(same)))) return false;

    final cached = _lookupCache(cacheKey);
    if (cached != null) {
      store.put(
        MessageTranslation(
          presentationId: presentationId,
          roomKey: roomKey,
          translatedText: cached,
          targetLanguage: targetLanguage,
          phase: CaptionPhase.committed,
          isSuperChat: isSuperChat,
          cacheKey: cacheKey,
        ),
      );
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
    final effItems = _effectiveMaxItems(caps);
    final totalChars = _pendingChat.fold<int>(
      0,
      (acc, m) => acc + m.text.length,
    );
    if (!caps.supportsBatch ||
        _pendingChat.length >= effItems ||
        totalChars >= effectiveMaxChars) {
      _flushTimer?.cancel();
      _flushTimer = null;
      await flush();
    } else {
      final scheduledGen = _dispatchGeneration;
      _flushTimer ??= Timer(batchWindow, () {
        _flushTimer = null;
        if (_disposed || scheduledGen != _dispatchGeneration) return;
        unawaited(flush());
      });
    }
    return true;
  }

  /// Retain only rows still visible. A shared transport remains active until
  /// its last target disappears, including when several rows share one text.
  int cancelInvisible(Set<String> visiblePresentationIds, {String? roomKey}) {
    bool hidden(_PendingMessage item) =>
        (roomKey == null || roomKey == item.roomKey) &&
        !visiblePresentationIds.contains(item.presentationId);

    final before = _pendingChat.length;
    _pendingChat.removeWhere(hidden);
    var removed = before - _pendingChat.length;
    if (_pendingChat.isEmpty) {
      _flushTimer?.cancel();
      _flushTimer = null;
    }
    for (final batch in _inFlight.toList(growable: false)) {
      if (batch.isSuperChat || (roomKey != null && batch.roomKey != roomKey)) continue;
      batch.targets.removeWhere((_, rows) {
        final count = rows.length;
        rows.removeWhere(hidden);
        removed += count - rows.length;
        return rows.isEmpty;
      });
      if (batch.targets.isEmpty) {
        _inFlight.remove(batch);
        batch.cancelSynchronously();
      }
    }
    return removed;
  }

  /// Clears queued & in-flight work for a single channel (`superChat` or `regularChat`, P1-12).
  void clearChannel({required bool superChat}) {
    if (superChat) {
      _pendingSuperChat.clear();
    } else {
      _pendingChat.clear();
      _flushTimer?.cancel();
      _flushTimer = null;
    }
    final matching = _inFlight
        .where((b) => b.isSuperChat == superChat)
        .toList(growable: false);
    for (final b in matching) {
      _inFlight.remove(b);
      b.cancelSynchronously();
    }
  }

  /// Synchronously invalidates dispatch generation, cancels timers, empties queues,
  /// and cancels + completes every active batch so OFF emits ZERO outbound requests
  /// and never leaves `_flushingRegular` or SC slots stuck (P0-7 / P1-11).
  void suspendAndClear([String? roomKey]) {
    if (roomKey == null) {
      _dispatchGeneration++;
      _pendingChat.clear();
      _pendingSuperChat.clear();
    } else {
      _pendingChat.removeWhere((m) => m.roomKey == roomKey);
      _pendingSuperChat.removeWhere((m) => m.roomKey == roomKey);
    }
    if (_pendingChat.isEmpty) {
      _flushTimer?.cancel();
      _flushTimer = null;
    }
    final batches = _inFlight
        .where((b) => roomKey == null || b.roomKey == roomKey)
        .toList(growable: false);
    for (final batch in batches) {
      _inFlight.remove(batch);
      batch.cancelSynchronously();
    }
  }

  void clearPending([String? roomKey]) => suspendAndClear(roomKey);

  Future<void> _drainSuperChat() async {
    while (!_disposed &&
        _pendingSuperChat.isNotEmpty &&
        _inFlightSuperChat < maxConcurrentSuperChat) {
      final next = _pendingSuperChat.removeAt(0);
      _inFlightSuperChat++;
      try {
        await _dispatchBatch([next]);
      } finally {
        _inFlightSuperChat--;
      }
    }
  }

  Future<void> flush() async {
    if (_disposed || _flushingRegular || _pendingChat.isEmpty) return;
    _flushingRegular = true;
    _flushTimer?.cancel();
    _flushTimer = null;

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
            ? (caps.maxBatchChars < maxBatchChars
                  ? caps.maxBatchChars
                  : maxBatchChars)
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
          if (batch.isNotEmpty && chars + candidate.text.length > effMaxChars) {
            break;
          }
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
    final capLimit = caps.maxBatchItems > 0
        ? caps.maxBatchItems
        : maxBatchItems;
    return capLimit < maxBatchItems ? capLimit : maxBatchItems;
  }

  Future<void> _dispatchBatch(List<_PendingMessage> batch) async {
    if (batch.isEmpty || _disposed) return;
    final head = batch.first;
    final gen = head.dispatchGeneration;

    // P0-7 & P1-12: Recheck generation, per-channel authorization, epoch, and budget!
    if (gen != _dispatchGeneration) return;
    if (head.isAuthorized != null && !head.isAuthorized!()) return;
    if (head.isAuthorizedForChannel != null &&
        !head.isAuthorizedForChannel!(isSuperChat: head.isSuperChat)) {
      return;
    }
    if (head.isEpochCurrent != null && !head.isEpochCurrent!(head.epoch)) {
      return;
    }
    if (head.canSpendBudget != null && !head.canSpendBudget!()) {
      return;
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

    // P1-16: Acquire an owned offline thread permit for localOffline chat dispatch!
    OfflineThreadPermit? offlinePermit;
    if (head.acquireOfflinePermit != null) {
      offlinePermit = head.acquireOfflinePermit!();
      if (offlinePermit == null) return;
    }

    // P1-10: Typed nullable budget reservation — reject immediately if denied (`null` or `< 0`)!
    double reservedCents = 0.0;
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
    final handle = _InFlightBatch(
      targets: byItemId,
      completer: completer,
      cancelToken: cancelToken,
      isSuperChat: head.isSuperChat,
      roomKey: head.roomKey,
      onCancelSettle: () {
        releasePermitOnce();
        settle(
          TranslationUsage(
            inputChars: totalChars,
            estimatedCostCents: reservedCents,
            isServerConfirmed: false,
          ),
        );
      },
    );
    _inFlight.add(handle);

    try {
      handle.subscription = head.translator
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
                  (head.isAuthorizedForChannel == null ||
                      head.isAuthorizedForChannel!(
                        isSuperChat: head.isSuperChat,
                      )) &&
                  (head.isEpochCurrent == null ||
                      head.isEpochCurrent!(head.epoch));
              if (!stillAuthorized) {
                _inFlight.remove(handle);
                handle.cancelSynchronously();
                return;
              }
              if (ev is TranslationResult) {
                if (ev.requestId != req.requestId) return;
                final targets = byItemId[ev.itemId];
                if (targets == null) return;
                final translated = ev.translatedText.trim();
                if (translated.isEmpty) return;
                _putCache(targets.first.cacheKey, translated);
                for (final msg in targets) {
                  store.put(
                    MessageTranslation(
                      presentationId: msg.presentationId,
                      roomKey: msg.roomKey,
                      translatedText: translated,
                      targetLanguage: msg.config.targetLanguage,
                      phase: CaptionPhase.committed,
                      isSuperChat: msg.isSuperChat,
                      cacheKey: msg.cacheKey,
                    ),
                  );
                }
              }
            },
            onError: (_) {
              _inFlight.remove(handle);
              if (!completer.isCompleted) completer.complete();
            },
            onDone: () {
              _inFlight.remove(handle);
              if (!completer.isCompleted) completer.complete();
            },
            cancelOnError: true,
          );
      await completer.future;
    } catch (_) {
      // Some providers reject a request before returning a stream.
      handle.cancelSynchronously();
    } finally {
      _inFlight.remove(handle);
      releasePermitOnce();
      if (!settled) {
        settle(
          TranslationUsage(
            inputChars: totalChars,
            estimatedCostCents: reservedCents,
            isServerConfirmed: false,
          ),
        );
      }
    }
  }

  String? _lookupCache(String key) {
    final hit = _lru.remove(key);
    if (hit == null) return null;
    if (_clock().difference(hit.insertedAt) > cacheTtl) {
      return null;
    }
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

  /// Deterministic cache key incorporating provider, immutable endpoint identity,
  /// model, language pair, room, glossary revision, and resolved glossary fingerprint (P1-15).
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

  static bool shouldSkipText(String text, {required String targetLanguage}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    if (RegExp(
      r'^(?:https?://\S+|@\S+)$',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return true;
    }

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

    final total =
        cjkCount + kanaCount + hangulCount + latinCount + otherScriptCount;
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

  static bool _isCjkIdeograph(int r) =>
      (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF);

  static bool _isKana(int r) =>
      (r >= 0x3040 && r <= 0x309F) || (r >= 0x30A0 && r <= 0x30FF);

  static bool _isHangul(int r) =>
      (r >= 0xAC00 && r <= 0xD7AF) || (r >= 0x1100 && r <= 0x11FF);

  static bool _isLatinLetter(int r) =>
      (r >= 0x41 && r <= 0x5A) ||
      (r >= 0x61 && r <= 0x7A) ||
      (r >= 0x00C0 && r <= 0x024F);

  static bool _isOtherLinguisticScript(int r) =>
      (r >= 0x0370 && r <= 0x03FF) ||
      (r >= 0x0400 && r <= 0x052F) ||
      (r >= 0x0530 && r <= 0x058F) ||
      (r >= 0x0590 && r <= 0x06FF) ||
      (r >= 0x0900 && r <= 0x097F) ||
      (r >= 0x0E00 && r <= 0x0EFF) ||
      (r >= 0x10A0 && r <= 0x10FF) ||
      (r >= 0x1E00 && r <= 0x1EFF);

  void dispose() {
    _disposed = true;
    suspendAndClear();
  }
}

final class _CacheEntry {
  const _CacheEntry(this.value, this.insertedAt);
  final String value;
  final DateTime insertedAt;
}

final class _PendingMessage {
  const _PendingMessage({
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
  final void Function(TranslationUsage, double)? onSettleUsage;
  final void Function(TranslationUsage)? onUsage;
  final bool Function()? canSpendBudget;
  final OfflineThreadPermit? Function()? acquireOfflinePermit;
  final void Function(OfflineThreadPermit permit)? releaseOfflinePermit;
}
