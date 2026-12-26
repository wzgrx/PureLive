import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';

/// Tracks session & daily translation cost with atomic pre-dispatch reservations
/// and local calendar day rollover.
final class TranslationBudgetGuard {
  /// Creates a budget guard backed by optional injectable [calendarClock].
  new({DateTime Function()? calendarClock}) : _calendarClock = calendarClock ?? DateTime.now {
    _dayStamp = _currentDayStamp();
  }

  final DateTime Function() _calendarClock;
  late String _dayStamp;
  double _sessionCostCents = 0;
  double _dailyCostCents = 0;
  double _inFlightEstimatedCents = 0;
  bool _serverUsageAvailable = false;

  /// Accumulated session cost in cents.
  double get sessionCostCents => _sessionCostCents;

  /// Accumulated daily cost in cents (auto-rolls over at midnight).
  double get dailyCostCents {
    _rolloverDayIfNeeded();
    return _dailyCostCents;
  }

  /// Reserved cost for currently in-flight cloud requests in cents.
  double get inFlightEstimatedCents => _inFlightEstimatedCents;

  /// Whether at least one server-confirmed usage settlement has been recorded.
  bool get serverUsageAvailable => _serverUsageAvailable;

  /// Resets session cost counter (called on room change).
  void resetSession() => _sessionCostCents = 0;

  /// Resets daily cost counter.
  void resetDaily() {
    _dailyCostCents = 0;
    _dayStamp = _currentDayStamp();
  }

  /// Atomically verifies budget caps and reserves [estimatedCents] for an upcoming call.
  bool tryReserve({required int sessionBudgetCents, required int dailyBudgetCents, required double estimatedCents}) {
    _rolloverDayIfNeeded();
    final safeEst = estimatedCents.isFinite && estimatedCents > 0 ? estimatedCents : 0.0;
    if (!isWithinBudget(
      sessionBudgetCents: sessionBudgetCents,
      dailyBudgetCents: dailyBudgetCents,
      upcomingEstimatedCents: safeEst,
    )) {
      return false;
    }
    _inFlightEstimatedCents += safeEst;
    return true;
  }

  /// Directly reserves [estimatedCents] in flight.
  void reserveInFlight(double estimatedCents) {
    if (estimatedCents.isFinite && estimatedCents > 0) {
      _inFlightEstimatedCents += estimatedCents;
    }
  }

  /// Settles actual [costCents] and releases [reservedCents] from the in-flight pool.
  void settleUsage({required double costCents, required bool isServerConfirmed, double reservedCents = 0.0}) {
    _rolloverDayIfNeeded();
    if (reservedCents.isFinite && reservedCents > 0) {
      _inFlightEstimatedCents = (_inFlightEstimatedCents - reservedCents).clamp(0.0, double.infinity);
    }
    if (costCents.isFinite && costCents > 0) {
      _sessionCostCents += costCents;
      _dailyCostCents += costCents;
    }
    if (isServerConfirmed) _serverUsageAvailable = true;
  }

  /// Checks whether session and daily budgets remain strictly below configured caps.
  bool isWithinBudget({
    required int sessionBudgetCents,
    required int dailyBudgetCents,
    double upcomingEstimatedCents = 0.0,
  }) {
    _rolloverDayIfNeeded();
    final pendingSession = _sessionCostCents + _inFlightEstimatedCents + upcomingEstimatedCents;
    final pendingDaily = _dailyCostCents + _inFlightEstimatedCents + upcomingEstimatedCents;
    if (sessionBudgetCents > 0 && pendingSession >= sessionBudgetCents) return false;
    if (dailyBudgetCents > 0 && pendingDaily >= dailyBudgetCents) return false;
    return true;
  }

  void _rolloverDayIfNeeded() {
    final nowStamp = _currentDayStamp();
    if (nowStamp != _dayStamp) {
      _dayStamp = nowStamp;
      _dailyCostCents = 0;
    }
  }

  String _currentDayStamp() {
    final d = _calendarClock();
    return '${d.year}-${d.month}-${d.day}';
  }
}

/// Hardware telemetry snapshot used to enforce non-disableable PureLive AI guardrails.
final class DeviceTranslationProfile {
  /// Creates a device translation capability profile.
  const new({
    this.buildFlavor = TranslationBuildFlavor.standard,
    this.totalRamBytes = 8 * 1024 * 1024 * 1024,
    this.isArm64 = true,
    this.hardwareVideoDecodeVerified = true,
  });

  /// Distribution build flavor (`standard` ships 0 ONNX; `pureLiveAi` allows local offline).
  final TranslationBuildFlavor buildFlavor;

  /// Total device RAM in bytes.
  final int totalRamBytes;

  /// Whether the host CPU ABI is ARM64.
  final bool isArm64;

  /// Whether hardware video decode has been verified active.
  final bool hardwareVideoDecodeVerified;
}
