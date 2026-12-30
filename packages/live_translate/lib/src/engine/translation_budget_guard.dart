import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:meta/meta.dart';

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

/// Video decoder state reported by the player.
enum HardwareVideoDecodeState {
  /// Hardware decoding is active.
  verified,

  /// The decoder has yet to be identified.
  probing,

  /// Software decoding is active.
  software,
}

/// Outcome of checking the build, device and current decoder for offline use.
enum OfflineHardwareAdmissionStatus {
  /// Local speech and text are permitted.
  eligible,

  /// The build lacks the offline runtime.
  buildFlavorStandard,

  /// Device telemetry is missing or timed out.
  telemetryUnavailable,

  /// System-visible memory is below the minimum.
  ramInsufficient,

  /// The offline runtime requires ARM64.
  abiUnsupported,

  /// Video decoder detection is pending.
  hwDecodeProbing,

  /// Software decoding leaves insufficient headroom for local speech.
  hwDecodeUnavailable,
}

/// Offline permissions for one hardware snapshot.
@immutable
final class OfflineHardwareAdmission {
  /// Creates a decision with a diagnostic and the reported RAM.
  const new({required this.status, required this.message, this.detectedRamBytes = 0});

  /// Result of the admission check.
  final OfflineHardwareAdmissionStatus status;

  /// Diagnostic explaining the result.
  final String message;

  /// System-visible memory in bytes, or zero when unknown.
  final int detectedRamBytes;

  /// Whether offline speech recognition can run.
  bool get allowsLocalSpeech => status == OfflineHardwareAdmissionStatus.eligible;

  /// Whether lightweight text translation can run.
  bool get allowsLocalText => !isHardDeviceRejection;

  /// Whether speech is waiting for telemetry or decoder confirmation.
  bool get isProbing =>
      status == OfflineHardwareAdmissionStatus.telemetryUnavailable ||
      status == OfflineHardwareAdmissionStatus.hwDecodeProbing;

  /// Whether both local engines must be disabled.
  bool get isHardDeviceRejection =>
      status == OfflineHardwareAdmissionStatus.buildFlavorStandard ||
      status == OfflineHardwareAdmissionStatus.ramInsufficient ||
      status == OfflineHardwareAdmissionStatus.abiUnsupported;
}

/// Hardware telemetry snapshot used to enforce non-disableable PureLive AI guardrails.
final class DeviceTranslationProfile {
  /// Creates a device translation capability profile.
  const new({
    this.buildFlavor = TranslationBuildFlavor.standard,
    this.totalRamBytes = 8 * 1024 * 1024 * 1024,
    this.isArm64 = true,
    this.hardwareVideoDecodeVerified = true,
    this.hardwareVideoDecodeState,
    this.telemetryTimedOut = false,
  });

  /// Distribution build flavor (`standard` ships 0 ONNX; `pureLiveAi` allows local offline).
  final TranslationBuildFlavor buildFlavor;

  /// Total device RAM in bytes.
  final int totalRamBytes;

  /// Whether the host CPU ABI is ARM64.
  final bool isArm64;

  /// Whether hardware video decode has been verified active.
  final bool hardwareVideoDecodeVerified;

  /// Explicit player state, when the player distinguishes probing from software decoding.
  final HardwareVideoDecodeState? hardwareVideoDecodeState;

  /// Whether device telemetry failed to arrive in time.
  final bool telemetryTimedOut;

  /// Preserves the original boolean contract for older players.
  HardwareVideoDecodeState get effectiveHardwareVideoDecodeState =>
      hardwareVideoDecodeState ??
      (hardwareVideoDecodeVerified ? HardwareVideoDecodeState.verified : HardwareVideoDecodeState.software);
}

/// Grades offline speech and text separately so decoder changes preserve text translation.
OfflineHardwareAdmission evaluateOfflineHardwareAdmission(
  DeviceTranslationProfile profile, {
  OfflineGuardrailSpec guardrails = const OfflineGuardrailSpec(),
}) {
  final ram = profile.totalRamBytes;
  OfflineHardwareAdmission result(OfflineHardwareAdmissionStatus status, String message) =>
      OfflineHardwareAdmission(status: status, message: message, detectedRamBytes: ram);

  if (profile.buildFlavor == TranslationBuildFlavor.standard) {
    return result(.buildFlavorStandard, 'PureLive Standard 不包含离线运行时，可使用原始字幕');
  }

  // Missing telemetry permits local text, so enforce known hardware limits first.
  if (!profile.isArm64) {
    return result(.abiUnsupported, '离线语音与翻译需要 ARM64 架构，当前设备仍可显示原始字幕');
  }
  if (ram > 0 && !guardrails.hasSufficientRam(ram)) {
    final gb = (ram / (1024 * 1024 * 1024)).toStringAsFixed(1);
    return result(.ramInsufficient, '设备可用内存 $gb GB，低于离线语音与翻译所需的 6 GB 机型门槛（约 5.0 GB 系统可见内存）');
  }
  if (profile.telemetryTimedOut || ram <= 0) {
    return result(.telemetryUnavailable, '暂未获取到设备信息，离线语音等待检测，原始字幕和文字翻译仍可用');
  }
  return switch (profile.effectiveHardwareVideoDecodeState) {
    .verified => result(.eligible, '设备满足离线语音与翻译要求'),
    .probing => result(.hwDecodeProbing, '正在检测视频硬件解码，离线语音等待检测，原始字幕和文字翻译仍可用'),
    .software => result(.hwDecodeUnavailable, '当前视频使用软件解码，已暂停离线语音识别，原始字幕和文字翻译仍可用'),
  };
}
