import 'package:live_translate/src/contracts/provider_contracts.dart';

/// Tracks rate limits independently for each provider endpoint.
final class HttpEndpointCooldownRegistry {
  /// Creates a registry with an injectable wall clock.
  new({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, DateTime> _expires = {};

  /// Whether new requests should be withheld for [key].
  bool isCoolingDown(String key) => remaining(key) > Duration.zero;

  /// Time left until the endpoint accepts requests again.
  Duration remaining(String key) {
    final expiry = _expires[key];
    if (expiry == null) return Duration.zero;
    final left = expiry.difference(_clock());
    if (left > Duration.zero) return left;
    clear(key);
    return Duration.zero;
  }

  /// Extends an endpoint cooldown by setting a deadline at most two minutes away.
  void recordCooldown(String key, Duration duration) {
    final now = _clock();
    _expires.removeWhere((_, expiry) => !expiry.isAfter(now));
    if (duration <= Duration.zero) return;
    const cap = Duration(seconds: 120);
    final until = now.add(duration > cap ? cap : duration);
    if (until.isAfter(_expires[key] ?? now)) _expires[key] = until;
  }

  /// Clears a previously recorded rate limit.
  void clear(String key) => _expires.remove(key);

  /// Rejections that happen before billable inference.
  static bool shouldSettleZeroCost(TranslationError error) => switch (error.kind) {
    TranslationErrorKind.authentication ||
    TranslationErrorKind.permission ||
    TranslationErrorKind.rateLimited ||
    TranslationErrorKind.quotaExceeded ||
    TranslationErrorKind.unsupportedFormat => true,
    // Some provider contract versions also distinguish invalid input.
    _ => error.kind.name == 'invalidInput',
  };

  /// Only a fresh SuperChat with no output can be replayed.
  static bool shouldRetryBatchOnce({
    required TranslationError error,
    required bool isSuperChat,
    required bool emittedAnyOutput,
    required Duration elapsed,
    Duration maxFreshness = const Duration(seconds: 2),
  }) => error.retryable && isSuperChat && !emittedAnyOutput && elapsed < maxFreshness;

  /// Limits the time a retry can hold a SuperChat slot.
  static Duration batchRetryDelay(TranslationError error) {
    final delay = error.retryAfter ?? const Duration(milliseconds: 200);
    const cap = Duration(seconds: 1);
    return delay.isNegative ? Duration.zero : (delay > cap ? cap : delay);
  }

  /// One-based reconnect delays, capped at thirty seconds.
  static Duration speechReconnectBackoff(int consecutiveFailures) =>
      Duration(seconds: consecutiveFailures >= 6 ? 30 : 1 << (consecutiveFailures - 1).clamp(0, 4));

  /// Reconnect only after a transient speech failure marked retryable by the provider.
  static bool isReconnectableSpeechError(TranslationError error) =>
      error.retryable &&
      const {
        TranslationErrorKind.network,
        TranslationErrorKind.timeout,
        TranslationErrorKind.overloaded,
        TranslationErrorKind.rateLimited,
        TranslationErrorKind.protocol,
      }.contains(error.kind);
}
