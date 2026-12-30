import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/shared/translate/translation_hardware_admission.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';

import '../../support.dart';

void main() {
  test('decoder overrides require custom output, but disabling codecs always wins', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    final settings = store.settings;
    await settings.set(Settings.videoHardwareDecoder, 'no');
    expect(isHardwareDecodeDisabledBySettings(settings), isFalse);
    await settings.set(Settings.customPlayerOutput, true);
    expect(isHardwareDecodeDisabledBySettings(settings), isTrue);
    await settings.set(Settings.customPlayerOutput, false);
    await settings.set(Settings.enableCodec, false);
    expect(isHardwareDecodeDisabledBySettings(settings), isTrue);
  });

  test('Android ignores timed-out RAM and keeps the last measurement before process memory', () {
    const timeout = OfflineDeviceTelemetry(
      totalRamBytes: 100,
      availRamBytes: 0,
      isArm64: true,
      thermalSeverity: .nominal,
      processPssBytes: 0,
      nativeHeapBytes: 0,
      telemetryTimedOut: true,
    );
    final known = resolveKnownTotalRamBytes(
      telemetry: timeout,
      processDeviceMemoryBytes: 60,
      isAndroid: true,
      lastKnownRamBytes: 80,
    );
    expect(known, 80);
    expect(resolveKnownTotalRamBytes(telemetry: timeout, processDeviceMemoryBytes: null, isAndroid: true), 0);
  });

  test('unknown live stats probe unless software decoding was confirmed', () {
    HardwareVideoDecodeState state({bool? live, bool? last}) => resolveLiveHardwareDecodeState(
      platformHwAvailable: true,
      settingsDisabled: false,
      liveHwActive: live,
      lastKnownLiveHwDecode: last,
      hasActiveRoom: true,
      hasActiveInput: true,
    );
    expect(state(last: true), HardwareVideoDecodeState.probing);
    expect(state(last: false), HardwareVideoDecodeState.software);
    expect(state(live: false, last: true), HardwareVideoDecodeState.software);
    expect(state(live: true, last: false), HardwareVideoDecodeState.verified);
  });

  test('unsettled profiles get exactly three fast rechecks with active input', () {
    bool retry(DeviceTranslationProfile profile, int attempt, {bool active = true}) =>
        shouldScheduleFastHardwareRecheck(profile: profile, hasActiveInput: active, attempt: attempt);
    for (final profile in const [
      DeviceTranslationProfile(hardwareVideoDecodeState: .probing),
      DeviceTranslationProfile(hardwareVideoDecodeState: .software),
      DeviceTranslationProfile(telemetryTimedOut: true),
      DeviceTranslationProfile(totalRamBytes: 0),
    ]) {
      expect([for (var i = -1; i <= 3; i++) retry(profile, i)], [false, true, true, true, false]);
      expect(retry(profile, 0, active: false), isFalse);
    }
    expect(retry(const DeviceTranslationProfile(), 0), isFalse);
  });

  test('decoder status does not duplicate the status strip', () {
    for (final reason in [TranslationStateReason.hwDecodeProbing, TranslationStateReason.softwareVideoDecode]) {
      expect(deriveTranslationGuardBanner(TranslationRuntimeSnapshot(reason: reason), enabled: true), isNull);
    }
  });
}
