import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_translate.dart' show OfflineDeviceTelemetry;

/// The saved decoder override only applies while custom player output is enabled.
bool isHardwareDecodeDisabledBySettings(SettingsStore settings) {
  try {
    if (!settings.get(Settings.enableCodec)) return true;
    if (!settings.get(Settings.customPlayerOutput)) return false;
    final decoder = settings.get(Settings.videoHardwareDecoder).trim().toLowerCase();
    return const {'no', 'none', 'off'}.contains(decoder);
  } on Object {
    // Unavailable settings give no evidence that hardware decoding is disabled.
    return false;
  }
}

/// Uses the same RAM sources during activation and subsequent telemetry polls.
///
/// A timeout can carry a placeholder value. Prefer a previous measurement
/// over the process estimate, and reserve the 8 GiB fallback for non-Android hosts.
int resolveKnownTotalRamBytes({
  required OfflineDeviceTelemetry? telemetry,
  required int? processDeviceMemoryBytes,
  required bool isAndroid,
  int lastKnownRamBytes = 0,
}) {
  if (telemetry != null && !telemetry.telemetryTimedOut && telemetry.totalRamBytes > 0) {
    return telemetry.totalRamBytes;
  }
  if (lastKnownRamBytes > 0) return lastKnownRamBytes;
  if (processDeviceMemoryBytes != null && processDeviceMemoryBytes > 0) {
    return processDeviceMemoryBytes;
  }
  // Unknown Android RAM keeps admission pending until a probe succeeds.
  return isAndroid ? 0 : 8 * 1024 * 1024 * 1024;
}

/// Distinguishes missing startup statistics from confirmed software decoding.
///
/// Only an active room can supply a current reading. A previous software
/// reading remains in effect until superseded by fresh player statistics.
HardwareVideoDecodeState resolveLiveHardwareDecodeState({
  required bool platformHwAvailable,
  required bool settingsDisabled,
  required bool? liveHwActive,
  required bool? lastKnownLiveHwDecode,
  required bool hasActiveRoom,
  required bool hasActiveInput,
}) {
  if (!platformHwAvailable || settingsDisabled) return .software;

  if (hasActiveRoom && liveHwActive != null) {
    return liveHwActive ? .verified : .software;
  }

  if (lastKnownLiveHwDecode == false) return .software;
  return hasActiveRoom && hasActiveInput ? .probing : .verified;
}

/// Short polling intervals while the player and device telemetry settle.
const List<Duration> fastHardwareRecheckDelays = [
  Duration(milliseconds: 1500),
  Duration(seconds: 3),
  Duration(seconds: 6),
];

/// Returns null outside the bounded sequence of zero-based attempts.
Duration? nextFastHardwareRecheckDelay(int attempt) =>
    attempt >= 0 && attempt < fastHardwareRecheckDelays.length ? fastHardwareRecheckDelays[attempt] : null;

/// Even an initial software decode report can change shortly after stream open.
bool shouldScheduleFastHardwareRecheck({
  required DeviceTranslationProfile profile,
  required bool hasActiveInput,
  required int attempt,
}) {
  return hasActiveInput &&
      nextFastHardwareRecheckDelay(attempt) != null &&
      (profile.telemetryTimedOut ||
          profile.totalRamBytes <= 0 ||
          profile.effectiveHardwareVideoDecodeState != HardwareVideoDecodeState.verified);
}
