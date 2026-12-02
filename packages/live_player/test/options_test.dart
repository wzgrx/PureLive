import 'dart:ffi' show Abi;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  test('issue300: Linux output remains embedded for every external output choice', () {
    for (final driver in ['gpu', 'gpu-next', 'x11', 'xv', 'vdpau', 'vaapi', 'dmabuf-wayland', 'libmpv', 'invalid']) {
      final config = MpvEngineConfig(platform: MpvPlatform.linux, customOutput: true, videoOutputDriver: driver);
      expect(config.videoOutput, 'libmpv', reason: driver);
    }
    expect(const MpvEngineConfig(platform: MpvPlatform.linux).videoOutput, 'libmpv');
    expect(
      const MpvEngineConfig(platform: MpvPlatform.linux, customOutput: true, videoOutputDriver: 'null').videoOutput,
      'null',
    );
  });
  test('issue300: Linux copy decoders do not require native display interop', () {
    expect(const MpvEngineConfig(platform: MpvPlatform.linux).preferredHardwareDecoder, 'auto-copy');
    for (final pair in {
      'auto': 'auto-copy',
      'auto-safe': 'auto-copy',
      'yes': 'auto-copy',
      'auto-copy': 'auto-copy',
      'vaapi': 'vaapi-copy',
      'vaapi-copy': 'vaapi-copy',
      'nvdec': 'nvdec-copy',
      'nvdec-copy': 'nvdec-copy',
      'cuda': 'cuda-copy',
      'vdpau': 'vdpau-copy',
      'vulkan': 'vulkan-copy',
      'no': 'no',
      'd3d11va': 'auto-copy',
    }.entries) {
      expect(
        MpvEngineConfig(
          platform: MpvPlatform.linux,
          customOutput: true,
          hardwareDecoder: pair.key,
        ).preferredHardwareDecoder,
        pair.value,
      );
    }
    const software = MpvEngineConfig(platform: MpvPlatform.linux, hardwareDecoding: false);
    expect(software.preferredHardwareDecoder, 'no');
    expect(software.hardwareVideoOutput, isTrue, reason: 'software decoding may still use an embedded GL texture');
    expect(
      const MpvEngineConfig(
        platform: MpvPlatform.linux,
        customOutput: true,
        videoOutputDriver: 'null',
      ).hardwareVideoOutput,
      isFalse,
    );
  });
  test('macOS permits compatible VideoToolbox decoding independently of its renderer', () {
    const enabled = MpvEngineConfig(platform: MpvPlatform.macos);
    expect(enabled.preferredHardwareDecoder, 'videotoolbox-copy');
    expect(enabled.liveProperties['hwdec'], 'videotoolbox-copy');
    expect(enabled.hwdecFor(software: true), 'no');
    expect(enabled.hardwareVideoOutput, isFalse, reason: 'rendering does not force software decoding');
    expect(const MpvEngineConfig(platform: MpvPlatform.macos, hardwareDecoding: false).preferredHardwareDecoder, 'no');
    expect(
      const MpvEngineConfig(
        platform: MpvPlatform.macos,
        customOutput: true,
        hardwareDecoder: 'no',
      ).preferredHardwareDecoder,
      'no',
    );
    for (final choice in ['auto', 'auto-safe', 'videotoolbox', 'videotoolbox-copy', 'd3d11va', 'invalid']) {
      expect(
        MpvEngineConfig(
          platform: MpvPlatform.macos,
          customOutput: true,
          hardwareDecoder: choice,
        ).preferredHardwareDecoder,
        'videotoolbox-copy',
      );
    }
  });

  test('issue266: Linux uses native audio probing without forcing a distro-specific ALSA backend', () {
    const config = MpvEngineConfig(platform: MpvPlatform.linux);
    expect(config.audioOutput, isNull);
    expect(config.liveProperties.containsKey('ao'), isFalse);
    expect(config.audioDisabled, isFalse);
  });

  test('issue266: expert auto and an empty audio choice retain native platform probing', () {
    for (final platform in [MpvPlatform.linux, MpvPlatform.windows, MpvPlatform.macos, MpvPlatform.ios]) {
      for (final driver in ['auto', '']) {
        final config = MpvEngineConfig(platform: platform, customOutput: true, audioOutputDriver: driver);
        expect(config.audioOutput, isNull, reason: '$platform/$driver');
        expect(config.audioDisabled, isFalse);
      }
    }
  });

  test('issue266: explicit desktop outputs and disabled audio stay explicit', () {
    for (final driver in ['pulse', 'pipewire', 'alsa', 'null']) {
      final config = MpvEngineConfig(platform: MpvPlatform.linux, customOutput: true, audioOutputDriver: driver);
      expect(config.audioOutput, driver);
      expect(config.liveProperties['ao'], driver);
      expect(config.audioDisabled, driver == 'null');
    }
    expect(const MpvEngineConfig(customOutput: true).audioOutput, 'audiotrack,aaudio,opensles,');
  });

  test("live properties: G03.1's probe and 3.x's bounded buffer", () {
    const config = MpvEngineConfig();
    final properties = config.liveProperties;
    expect(properties['demuxer-lavf-probesize'], '1048576');
    expect(properties['demuxer-lavf-analyzeduration'], '1');
    expect(properties['network-timeout'], '15');
    expect(properties['hwdec-software-fallback'], '1');
    expect(properties['demuxer-max-bytes'], '33554432');
    expect(properties['demuxer-max-back-bytes'], '4194304');
    expect(properties['demuxer-donate-buffer'], 'no');
    expect(properties['cache-on-disk'], 'no');
    expect(properties['ao'], 'audiotrack,aaudio,opensles,');
    expect(properties.containsKey('hwdec'), isFalse);
    expect(const MpvEngineConfig(platform: MpvPlatform.macos).liveProperties['hwdec'], 'videotoolbox-copy');
    expect(
      const MpvEngineConfig(platform: MpvPlatform.windows, rtxVideoSuperResolution: true).liveProperties['vf'],
      'd3d11vpp=scale=2:scaling-mode=nvidia',
    );
  });

  test('disk rewind retains bounded metadata and validates its separate allocation target', () {
    const config = MpvEngineConfig(liveRewindEnabled: true);
    expect(config.liveProperties['cache-on-disk'], 'no', reason: 'enabled per live open, never globally for VOD');
    expect(config.liveProperties['demuxer-max-back-bytes'], '${32 * 1024 * 1024}');
    expect(config.liveRewindLimitBytes, 1024 * 1024 * 1024);
    expect(const MpvEngineConfig(liveRewindDiskMiB: -1).liveRewindLimitBytes, 256 * 1024 * 1024);
    expect(const MpvEngineConfig(liveRewindDiskMiB: 99999999).liveRewindLimitBytes, 8 * 1024 * 1024 * 1024);
  });

  test('wzgrx/pure_live#38: "音量增强" is mpv volume-gain in dB, absent when off, at most 12', () {
    expect(const MpvEngineConfig().liveProperties.containsKey('volume-gain'), isFalse);
    expect(const MpvEngineConfig(volumeGainDb: 6).liveProperties['volume-gain'], '6');
    expect(const MpvEngineConfig(volumeGainDb: 30).liveProperties['volume-gain'], '12');
    expect(const MpvEngineConfig(volumeGainDb: -3).liveProperties.containsKey('volume-gain'), isFalse);
  });

  test('G03.1: the probe is 1 MiB / 1 s unless the build overrides it', () {
    // No --dart-define in the test run: 1 MiB / 1 s (3.x had 2 MiB / 2 s).
    expect(mpvProbeValues(), (probeSize: '1048576', analyzeDuration: '1'));
    expect(mpvProbeValues(probeSize: '2097152', analyzeDuration: '2'), (probeSize: '2097152', analyzeDuration: '2'));
    expect(mpvProbeValues(probeSize: '1048576', analyzeDuration: '1'), (probeSize: '1048576', analyzeDuration: '1'));
    expect(mpvProbeValues(probeSize: ' 524288 ', analyzeDuration: '0.5'), (
      probeSize: '524288',
      analyzeDuration: '0.5',
    ));
    // Each value falls back on its own; mpv refuses a probe under 32 bytes.
    expect(mpvProbeValues(probeSize: '31', analyzeDuration: '2'), (probeSize: '1048576', analyzeDuration: '2'));
    for (final bad in ['', 'abc', '-1', '0', '1e400', 'NaN', '99999999999']) {
      expect(mpvProbeValues(probeSize: bad, analyzeDuration: bad), (
        probeSize: '1048576',
        analyzeDuration: '1',
      ), reason: bad);
    }
    expect(mpvProbeValues(analyzeDuration: '3601'), (probeSize: '1048576', analyzeDuration: '1'));
    final overridden = const MpvEngineConfig().liveProperties;
    expect(overridden['demuxer-lavf-probesize'], mpvProbeValues().probeSize);
    expect(overridden['demuxer-lavf-analyzeduration'], mpvProbeValues().analyzeDuration);
  });

  test('decoder and output choices follow 3.x settings', () {
    expect(const MpvEngineConfig().hwdecFor(software: false), 'auto-safe');
    expect(const MpvEngineConfig().hwdecFor(software: true), 'no');
    expect(const MpvEngineConfig(hardwareDecoding: false).preferredHardwareDecoder, 'no');
    expect(const MpvEngineConfig(androidCompatibility: true).preferredHardwareDecoder, 'mediacodec');
    expect(const MpvEngineConfig(androidCompatibility: true).videoOutput, 'mediacodec_embed');
    expect(const MpvEngineConfig(customOutput: true, hardwareDecoder: 'bogus').preferredHardwareDecoder, 'auto');
    expect(const MpvEngineConfig(customOutput: true).audioOutput, 'audiotrack,aaudio,opensles,');
    expect(
      const MpvEngineConfig(platform: MpvPlatform.windows, customOutput: true, audioOutputDriver: 'wasapi').audioOutput,
      'wasapi',
    );
    expect(const MpvEngineConfig(customOutput: true, audioOutputDriver: 'null').audioDisabled, isTrue);
    expect(const MpvEngineConfig(platform: MpvPlatform.linux).audioOutput, isNull);
  });

  test('HEVC FLV is rewritten only where the bundled FFmpeg is older or unknown', () {
    expect(nativeBundleTarget(Abi.androidArm64), 'android_arm64');
    expect(mpvEngineProfile(Abi.androidArm64).rewriteLegacyHevcFlv, isFalse);
    expect(mpvEngineProfile(Abi.windowsX64).rewriteLegacyHevcFlv, isFalse);
    expect(mpvEngineProfile(Abi.linuxX64).rewriteLegacyHevcFlv, isFalse);
    expect(mpvEngineProfile(Abi.androidIA32).rewriteLegacyHevcFlv, isTrue);
    expect(mpvEngineProfile(Abi.macosArm64).rewriteLegacyHevcFlv, isTrue);
  });

  test('display size applies rotation and needs both sides', () {
    expect(displaySizeOf(const VideoParams(w: 1920, h: 1080)), (width: 1920, height: 1080));
    expect(displaySizeOf(const VideoParams(dw: 1080, dh: 1920, rotate: 90)), (width: 1920, height: 1080));
    expect(displaySizeOf(const VideoParams(w: 1920)), isNull);
  });

  test('background playback and room volume keep 3.x rules', () {
    expect(shouldContinueInBackground(backgroundPlaybackEnabled: false, sleepSessionActive: false), isFalse);
    expect(shouldContinueInBackground(backgroundPlaybackEnabled: true, sleepSessionActive: false), isTrue);
    expect(shouldContinueInBackground(backgroundPlaybackEnabled: false, sleepSessionActive: true), isTrue);
    expect(roomVolumeKey('Douyu ', ' 9999 '), 'room_vol_douyu_9999');
    final saved = {'room_vol_douyu_9999': 1.4};
    double volume({bool mute = false, bool mobile = false, String room = '9999'}) =>
        roomVolume(platform: 'douyu', roomId: room, saved: saved, globalMute: mute, mobile: mobile);
    expect(volume(), 1);
    expect(volume(mute: true), 0);
    expect(volume(room: '1', mobile: true), 0.5);
    expect(volume(room: '1'), 1);
  });
}
