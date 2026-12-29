import 'dart:collection';
import 'dart:convert';

import 'package:meta/meta.dart';

/// Immutable rolling latency and fast-path telemetry for real-time translation.
@immutable
final class TranslationLatencyMetrics {
  /// Creates a latency telemetry snapshot.
  const new({
    this.samples = 0,
    this.lastTtftMs = 0,
    this.avgTtftMs = 0,
    this.p95TtftMs = 0,
    this.lastTotalMs = 0,
    this.avgTotalMs = 0,
    this.cacheHits = 0,
    this.glossaryFastPathHits = 0,
    this.previewReuseHits = 0,
    this.networkRequests = 0,
    this.streamingRequests = 0,
  });

  /// Number of completed latency samples in the rolling window.
  final int samples;

  /// Most recent Time-To-First-Token in milliseconds (0 for instant local hits).
  final int lastTtftMs;

  /// Rolling average Time-To-First-Token in milliseconds.
  final int avgTtftMs;

  /// Rolling 95th percentile Time-To-First-Token in milliseconds.
  final int p95TtftMs;

  /// Most recent end-to-end utterance translation latency in milliseconds.
  final int lastTotalMs;

  /// Rolling average end-to-end utterance translation latency in milliseconds.
  final int avgTotalMs;

  /// Utterances served in 0 ms from [UtteranceTranslationCache].
  final int cacheHits;

  /// Utterances served in 0 ms directly from exact glossary match.
  final int glossaryFastPathHits;

  /// Committed utterances served in 0 ms by reusing an identical preview translation.
  final int previewReuseHits;

  /// Total network/provider translation requests dispatched.
  final int networkRequests;

  /// Total requests that received incremental streaming partial tokens.
  final int streamingRequests;

  /// Total zero-latency local hits (`cache + glossary + previewReuse`).
  int get zeroLatencyHits => cacheHits + glossaryFastPathHits + previewReuseHits;

  /// Percentage `[0.0 .. 1.0]` of utterances satisfied in 0 ms without a network round-trip.
  double get zeroLatencyHitRate {
    final total = zeroLatencyHits + networkRequests;
    return total == 0 ? 0.0 : zeroLatencyHits / total;
  }

  /// Concise human-readable status summary for UI diagnostics.
  String get summary {
    if (networkRequests == 0 && zeroLatencyHits == 0) return '待命中';
    final hitPct = (zeroLatencyHitRate * 100).round();
    if (networkRequests == 0) return '零延迟命中 $zeroLatencyHits 次 (100%)';
    return '首字 $lastTtftMs ms (均 $avgTtftMs ms) · 整句 $lastTotalMs ms · 零延迟命中 $hitPct%';
  }
}

/// Rolling latency and cache/fast-path counter tracker.
final class TranslationLatencyTracker {
  /// Creates a tracker keeping the latest [windowSize] network latency samples.
  new({this.windowSize = 48});

  /// Maximum retained latency samples for rolling average / p95.
  final int windowSize;

  final ListQueue<int> _ttftSamples = ListQueue();
  final ListQueue<int> _totalSamples = ListQueue();

  int _lastTtftMs = 0;
  int _lastTotalMs = 0;
  int _cacheHits = 0;
  int _glossaryHits = 0;
  int _previewReuseHits = 0;
  int _networkRequests = 0;
  int _streamingRequests = 0;

  /// Records a 0 ms utterance cache hit.
  void recordCacheHit() {
    _cacheHits++;
    _lastTtftMs = 0;
    _lastTotalMs = 0;
  }

  /// Records a 0 ms exact glossary fast-path hit.
  void recordGlossaryFastPath() {
    _glossaryHits++;
    _lastTtftMs = 0;
    _lastTotalMs = 0;
  }

  /// Records a 0 ms committed-from-identical-preview reuse hit.
  void recordPreviewReuse() {
    _previewReuseHits++;
    _lastTtftMs = 0;
    _lastTotalMs = 0;
  }

  /// Records a completed provider/network translation round-trip.
  void recordNetworkTranslation({required int ttftMs, required int totalMs, required bool usedStreaming}) {
    final safeTtft = ttftMs < 0 ? 0 : ttftMs;
    final safeTotal = totalMs < safeTtft ? safeTtft : totalMs;
    _networkRequests++;
    if (usedStreaming) _streamingRequests++;
    _lastTtftMs = safeTtft;
    _lastTotalMs = safeTotal;
    _ttftSamples.addLast(safeTtft);
    _totalSamples.addLast(safeTotal);
    while (_ttftSamples.length > windowSize) {
      _ttftSamples.removeFirst();
    }
    while (_totalSamples.length > windowSize) {
      _totalSamples.removeFirst();
    }
  }

  /// Resets all counters and rolling samples.
  void reset() {
    _ttftSamples.clear();
    _totalSamples.clear();
    _lastTtftMs = 0;
    _lastTotalMs = 0;
    _cacheHits = 0;
    _glossaryHits = 0;
    _previewReuseHits = 0;
    _networkRequests = 0;
    _streamingRequests = 0;
  }

  /// Returns an immutable snapshot of current latency metrics.
  TranslationLatencyMetrics snapshot() {
    var avgTtft = 0;
    var p95Ttft = 0;
    var avgTotal = 0;
    if (_ttftSamples.isNotEmpty) {
      final sorted = _ttftSamples.toList()..sort();
      avgTtft = (_ttftSamples.fold<int>(0, (a, b) => a + b) / _ttftSamples.length).round();
      final p95Index = ((sorted.length - 1) * 0.95).round();
      p95Ttft = sorted[p95Index];
    }
    if (_totalSamples.isNotEmpty) {
      avgTotal = (_totalSamples.fold<int>(0, (a, b) => a + b) / _totalSamples.length).round();
    }
    return TranslationLatencyMetrics(
      samples: _ttftSamples.length,
      lastTtftMs: _lastTtftMs,
      avgTtftMs: avgTtft,
      p95TtftMs: p95Ttft,
      lastTotalMs: _lastTotalMs,
      avgTotalMs: avgTotal,
      cacheHits: _cacheHits,
      glossaryFastPathHits: _glossaryHits,
      previewReuseHits: _previewReuseHits,
      networkRequests: _networkRequests,
      streamingRequests: _streamingRequests,
    );
  }
}

/// Bounded TTL LRU cache for live caption and subtitle utterances enabling
/// 0 ms instant responses for repeated livestream catchphrases and VOD re-seeks.
final class UtteranceTranslationCache {
  /// Creates an utterance translation cache.
  new({this.capacity = 512, this.ttl = const Duration(minutes: 10), DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Maximum retained cache entries.
  final int capacity;

  /// Entry expiration lifetime.
  final Duration ttl;

  final DateTime Function() _clock;
  final LinkedHashMap<String, _UtteranceCacheEntry> _lru = LinkedHashMap();

  /// Current number of stored entries.
  int get length => _lru.length;

  /// Builds a deterministic cache key scoped to provider, model, template version, language pair,
  /// room, and glossary revision/fingerprint.
  static String buildKey({
    required String text,
    required String sourceLanguage,
    required String targetLanguage,
    required String providerId,
    required String model,
    required int glossaryRevision,
    String roomKey = '',
    String glossaryFingerprint = '',
    String templateVersion = '',
  }) => jsonEncode([
    providerId,
    model,
    templateVersion,
    sourceLanguage,
    targetLanguage,
    roomKey,
    glossaryRevision,
    glossaryFingerprint,
    normalizeText(text),
  ]);

  /// Normalizes whitespace for cache lookup while preserving linguistic meaning.
  static String normalizeText(String raw) => raw.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Looks up a cached translation, returning `null` on miss or expiry.
  String? get(String key) {
    final entry = _lru.remove(key);
    if (entry == null) return null;
    if (_clock().difference(entry.insertedAt) > ttl) return null;
    _lru[key] = entry;
    return entry.translatedText;
  }

  /// Stores a translated utterance in the LRU cache.
  void put(String key, String translatedText) {
    final cleaned = translatedText.trim();
    if (cleaned.isEmpty) return;
    _lru.remove(key);
    _lru[key] = _UtteranceCacheEntry(cleaned, _clock());
    while (_lru.length > capacity) {
      _lru.remove(_lru.keys.first);
    }
  }

  /// Matches an exact single-term glossary hit (`0 ms` fast path) when the full
  /// utterance equals a configured glossary source term.
  static String? matchExactGlossary(String text, Map<String, String> glossary) {
    if (glossary.isEmpty) return null;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final direct = glossary[trimmed];
    if (direct != null && direct.trim().isNotEmpty) return direct.trim();
    final lower = trimmed.toLowerCase();
    for (final entry in glossary.entries) {
      if (entry.key.trim().toLowerCase() == lower && entry.value.trim().isNotEmpty) {
        return entry.value.trim();
      }
    }
    return null;
  }

  /// Clears all cached entries.
  void clear() => _lru.clear();
}

final class _UtteranceCacheEntry {
  const new(this.translatedText, this.insertedAt);
  final String translatedText;
  final DateTime insertedAt;
}
