import 'dart:io';

import 'package:live_player/src/hardware_capabilities.dart';
import 'package:meta/meta.dart';

/// Adaptive demuxer memory and cache budget for one `MpvEngine` instance.
@immutable
final class MpvDemuxerBudget {
  /// Creates an explicit demuxer budget.
  const new({
    required this.demuxerMaxBytes,
    required this.demuxerMaxBackBytes,
    required this.cacheSecs,
    required this.demuxerReadaheadSecs,
  });

  /// Computes a per-engine demuxer budget from device memory and concurrency.
  factory forDevice({
    required int? totalMemoryBytes,
    required bool android,
    int concurrentCells = 1,
    bool liveRewindEnabled = false,
  }) {
    const mib = 1024 * 1024;
    final cells = concurrentCells < 1 ? 1 : concurrentCells;
    final multiview = cells >= 2;
    final rewind = liveRewindEnabled && !multiview;
    final lowMem = totalMemoryBytes != null && totalMemoryBytes <= lowMemoryThresholdBytes;
    final moderateMem =
        !lowMem &&
        ((totalMemoryBytes != null && totalMemoryBytes <= moderateMemoryThresholdBytes) ||
            (android && totalMemoryBytes == null));

    if (lowMem) {
      return multiview
          ? const MpvDemuxerBudget(
              demuxerMaxBytes: 6 * mib,
              demuxerMaxBackBytes: 1 * mib,
              cacheSecs: 3,
              demuxerReadaheadSecs: 1,
            )
          : MpvDemuxerBudget(
              demuxerMaxBytes: 12 * mib,
              demuxerMaxBackBytes: (rewind ? 8 : 2) * mib,
              cacheSecs: 4,
              demuxerReadaheadSecs: 1,
            );
    }
    if (moderateMem) {
      return multiview
          ? const MpvDemuxerBudget(
              demuxerMaxBytes: 10 * mib,
              demuxerMaxBackBytes: 2 * mib,
              cacheSecs: 4,
              demuxerReadaheadSecs: 1,
            )
          : MpvDemuxerBudget(
              demuxerMaxBytes: 24 * mib,
              demuxerMaxBackBytes: (rewind ? 16 : 4) * mib,
              cacheSecs: 5,
              demuxerReadaheadSecs: 2,
            );
    }
    if (multiview) {
      return cells == 2
          ? const MpvDemuxerBudget(
              demuxerMaxBytes: 24 * mib,
              demuxerMaxBackBytes: 4 * mib,
              cacheSecs: 5,
              demuxerReadaheadSecs: 2,
            )
          : const MpvDemuxerBudget(
              demuxerMaxBytes: 16 * mib,
              demuxerMaxBackBytes: 2 * mib,
              cacheSecs: 4,
              demuxerReadaheadSecs: 2,
            );
    }
    return MpvDemuxerBudget(
      demuxerMaxBytes: 32 * mib,
      demuxerMaxBackBytes: (rewind ? 32 : 4) * mib,
      cacheSecs: 6,
      demuxerReadaheadSecs: 2,
    );
  }

  /// Devices at or below 2 GiB total RAM (2 GB Android TVs/boxes/phones).
  static const int lowMemoryThresholdBytes = 2 * 1024 * 1024 * 1024;

  /// Devices at or below 4 GiB total RAM (3-4 GB Android phones/TVs).
  static const int moderateMemoryThresholdBytes = 4 * 1024 * 1024 * 1024;

  /// Forward demuxer cache limit in bytes (`demuxer-max-bytes`).
  final int demuxerMaxBytes;

  /// Backward demuxer cache limit in bytes (`demuxer-max-back-bytes`).
  final int demuxerMaxBackBytes;

  /// Maximum cached media duration in seconds (`cache-secs`).
  final int cacheSecs;

  /// Demuxer readahead window in seconds (`demuxer-readahead-secs`).
  final int demuxerReadaheadSecs;

  @override
  bool operator ==(Object other) =>
      other is MpvDemuxerBudget &&
      demuxerMaxBytes == other.demuxerMaxBytes &&
      demuxerMaxBackBytes == other.demuxerMaxBackBytes &&
      cacheSecs == other.cacheSecs &&
      demuxerReadaheadSecs == other.demuxerReadaheadSecs;

  @override
  int get hashCode => Object.hash(demuxerMaxBytes, demuxerMaxBackBytes, cacheSecs, demuxerReadaheadSecs);
}

/// The platforms mpv runs on, for option defaults.
enum MpvPlatform {
  /// Android.
  android,

  /// iOS.
  ios,

  /// Windows.
  windows,

  /// Linux.
  linux,

  /// macOS.
  macos,
}

/// How `MpvEngine` configures libmpv (3.x's `applyNativeLiveProperties`,
/// `LiveBufferPolicy` and `mpv_platform_profile.dart`, with the settings
/// they read passed in). One property set for the room player and every
/// multiview cell.
@immutable
final class MpvEngineConfig {
  /// Creates a configuration; the defaults are 3.x's default settings.
  const new({
    this.platform = MpvPlatform.android,
    this.hardwareDecoding = true,
    this.customOutput = false,
    this.standaloneWindow = false,
    this.videoOutputDriver = 'gpu',
    this.hardwareDecoder = 'auto',
    this.audioOutputDriver = 'auto',
    this.androidCompatibility = false,
    this.androidSurfaceView = false,
    this.rtxVideoSuperResolution = false,
    this.volumeGainDb = 0,
    this.liveRewindEnabled = false,
    this.liveRewindDiskMiB = 1024,
    this.demuxerMaxBytes,
    this.demuxerMaxBackBytes,
    this.cacheSecs,
    this.demuxerReadaheadSecs,
    this.linuxWayland,
  });

  /// The platform the defaults are for.
  final MpvPlatform platform;

  /// 3.x's "硬件解码" (`enableCodec`): `auto-safe` when on, `no` when off.
  final bool hardwareDecoding;

  /// The room opted into disk-backed history for this media open.
  final bool liveRewindEnabled;

  /// Sampled disk target; immutable after the engine is created. The watcher
  /// turns off further writes near this target without reopening playback.
  final int liveRewindDiskMiB;

  /// Validated resource target (256 MiB through 8 GiB).
  int get liveRewindLimitBytes => liveRewindDiskMiB.clamp(256, 8192) * 1024 * 1024;

  /// Optional forward demuxer cache limit in bytes (`demuxer-max-bytes`),
  /// clamped to 2 MiB..64 MiB; null keeps the 32 MiB default.
  final int? demuxerMaxBytes;

  /// Optional backward demuxer cache limit in bytes (`demuxer-max-back-bytes`),
  /// clamped to 512 KiB..32 MiB; null keeps the 4 MiB (or 32 MiB rewind) default.
  final int? demuxerMaxBackBytes;

  /// Optional cache window in seconds (`cache-secs`), clamped to 2..12;
  /// null keeps the 6 s default.
  final int? cacheSecs;

  /// Optional demuxer readahead window in seconds (`demuxer-readahead-secs`),
  /// clamped to 1..4; null keeps the 2 s default.
  final int? demuxerReadaheadSecs;

  /// Optional override indicating a Linux Wayland session for standalone window
  /// options; null auto-detects `WAYLAND_DISPLAY` / `XDG_SESSION_TYPE=wayland`.
  final bool? linuxWayland;

  /// Resolved `demuxer-max-bytes` within [2 MiB, 64 MiB].
  int get effectiveDemuxerMaxBytes => (demuxerMaxBytes ?? 32 * 1024 * 1024).clamp(2 * 1024 * 1024, 64 * 1024 * 1024);

  /// Resolved `demuxer-max-back-bytes` within [512 KiB, 32 MiB].
  int get effectiveDemuxerMaxBackBytes =>
      (demuxerMaxBackBytes ?? (liveRewindEnabled ? 32 : 4) * 1024 * 1024).clamp(512 * 1024, 32 * 1024 * 1024);

  /// Resolved `cache-secs` within [2, 12].
  int get effectiveCacheSecs => (cacheSecs ?? 6).clamp(2, 12);

  /// Resolved `demuxer-readahead-secs` within [1, 4].
  int get effectiveDemuxerReadaheadSecs => (demuxerReadaheadSecs ?? 2).clamp(1, 4);

  /// Returns a copy applying [budget] to the demuxer/cache fields.
  MpvEngineConfig withDemuxerBudget(MpvDemuxerBudget budget) => MpvEngineConfig(
    platform: platform,
    hardwareDecoding: hardwareDecoding,
    customOutput: customOutput,
    standaloneWindow: standaloneWindow,
    videoOutputDriver: videoOutputDriver,
    hardwareDecoder: hardwareDecoder,
    audioOutputDriver: audioOutputDriver,
    androidCompatibility: androidCompatibility,
    androidSurfaceView: androidSurfaceView,
    rtxVideoSuperResolution: rtxVideoSuperResolution,
    volumeGainDb: volumeGainDb,
    liveRewindEnabled: liveRewindEnabled,
    liveRewindDiskMiB: liveRewindDiskMiB,
    demuxerMaxBytes: budget.demuxerMaxBytes,
    demuxerMaxBackBytes: budget.demuxerMaxBackBytes,
    cacheSecs: budget.cacheSecs,
    demuxerReadaheadSecs: budget.demuxerReadaheadSecs,
    linuxWayland: linuxWayland,
  );

  bool get _useLinuxWayland {
    if (platform != MpvPlatform.linux || !usesStandaloneWindow) return false;
    if (linuxWayland case final override?) return override;
    if (!Platform.isLinux) return false;
    final display = Platform.environment['WAYLAND_DISPLAY']?.trim() ?? '';
    if (display.isNotEmpty) return true;
    return Platform.environment['XDG_SESSION_TYPE']?.trim().toLowerCase() == 'wayland';
  }

  /// 3.x's expert output overrides (`customPlayerOutput`): use
  /// [videoOutputDriver], [hardwareDecoder] and [audioOutputDriver].
  final bool customOutput;

  /// Explicit single-room desktop window. Other platforms keep embedded output.
  /// Multi-view callers must leave this off to preserve one embedded surface per cell.
  final bool standaloneWindow;

  /// Whether this explicit setting applies on the current platform.
  bool get usesStandaloneWindow =>
      standaloneWindow && (platform == MpvPlatform.windows || platform == MpvPlatform.linux);

  /// Only the Windows embedded mailbox produces presented-frame revisions.
  /// A native window, null output or another platform cannot supply that clock.
  bool get reportsEmbeddedFrames => platform == MpvPlatform.windows && (videoOutput == null || videoOutput == 'libmpv');

  /// mpv `vo` with [customOutput].
  final String videoOutputDriver;

  /// mpv `hwdec` with [customOutput].
  final String hardwareDecoder;

  /// mpv `ao` with [customOutput].
  final String audioOutputDriver;

  /// Android compatibility mode (`playerCompatMode`): `mediacodec_embed`
  /// output with `mediacodec` decoding.
  final bool androidCompatibility;

  /// Android native `SurfaceView` direct hardware overlay: pairs a real
  /// underlay `SurfaceView` with `mediacodec_embed` + `mediacodec` so TV SoCs
  /// (e.g. MediaTek MT9655) enter `hwRender:1` / `DispLink` instead of
  /// deadlocking on Flutter `ImageReader` (`SurfaceProducer`).
  final bool androidSurfaceView;

  /// Whether native Android `SurfaceView` direct hardware overlay is active for
  /// this configuration. Software decoding or custom non-`mediacodec_embed`
  /// output drivers fall back to Flutter `SurfaceProducer`.
  bool get useAndroidSurfaceView =>
      platform == MpvPlatform.android &&
      androidSurfaceView &&
      hardwareDecoding &&
      (!customOutput || hardwareDecoder != 'no' && videoOutputDriver == 'mediacodec_embed');

  /// Windows RTX Video Super Resolution (`enableRtxVsr`).
  final bool rtxVideoSuperResolution;

  /// "音量增强": mpv `volume-gain` in dB on top of the volume (0 to
  /// [maxVolumeGainDb]; 0 leaves the property alone). mpv adds it to the
  /// sound before the output, so a stream that already peaks near full scale
  /// can clip: it is the user's choice, off by default.
  final int volumeGainDb;

  /// The largest [volumeGainDb] (mpv's own `volume-gain-max` is 12).
  static const maxVolumeGainDb = 12;

  /// Hardware decoders the settings may store per platform (iOS has its own
  /// list; the others share 3.x's `PlayerConsts.hardwareDecoder`).
  static const hardwareDecoders = {
    'no', 'auto', 'auto-safe', 'yes', 'auto-copy', 'd3d11va', 'd3d11va-copy', 'videotoolbox', //
    'videotoolbox-copy', 'vaapi', 'vaapi-copy', 'nvdec', 'nvdec-copy', 'drm', 'drm-copy', 'vulkan', 'vulkan-copy',
    'dxva2', 'dxva2-copy', 'vdpau', 'vdpau-copy', 'mediacodec', 'mediacodec-copy', 'cuda', 'cuda-copy', 'crystalhd',
    'rkmpp',
  };

  /// Hardware decoders the settings may store on iOS.
  static const iosHardwareDecoders = {'auto', 'auto-safe', 'auto-copy', 'no', 'videotoolbox', 'videotoolbox-copy'};

  /// Video outputs the settings may store (3.x's `PlayerConsts.videoOutputDrivers`;
  /// iOS only has `libmpv`).
  static const videoOutputDrivers = {
    'gpu', 'gpu-next', 'xv', 'x11', 'vdpau', 'direct3d', 'sdl', 'dmabuf-wayland', 'vaapi', 'null', 'libmpv', //
    'mediacodec_embed',
  };

  /// Audio drivers 3.x offered on Android.
  static const androidAudioOutputDrivers = {'auto', 'audiotrack', 'aaudio', 'opensles', 'null'};

  /// The `hwdec` of a hardware open (3.x's `_preferredHardwareDecoder`).
  String get preferredHardwareDecoder {
    if (usesStandaloneWindow && !hardwareDecoding) return 'no';
    if (platform == MpvPlatform.macos) {
      if (!hardwareDecoding || customOutput && hardwareDecoder == 'no') return 'no';
      // The compatible macOS renderer consumes software frames. VideoToolbox
      // copy still decodes in hardware while returning frames to system RAM.
      return 'videotoolbox-copy';
    }
    if (platform == MpvPlatform.linux) {
      if (usesStandaloneWindow) {
        if (!hardwareDecoding) return 'no';
        return customOutput && hardwareDecoders.contains(hardwareDecoder) ? hardwareDecoder : 'auto-safe';
      }
      // Embedded `vo=libmpv` supplies `MPV_RENDER_PARAM_WL_DISPLAY` /
      // `MPV_RENDER_PARAM_X11_DISPLAY` for zero-copy VAAPI EGL DMABUF interop.
      // Probe zero-copy VAAPI first and fall back to copy decoding when the
      // active GPU/driver does not expose VAAPI EGL interop.
      if (!customOutput) return hardwareDecoding ? 'vaapi,auto-copy' : 'no';
      return switch (hardwareDecoder) {
        'no' => 'no',
        'vaapi' => 'vaapi,vaapi-copy',
        'vaapi-copy' => 'vaapi-copy',
        'auto' || 'auto-safe' || 'yes' => 'vaapi,auto-copy',
        'auto-copy' => 'auto-copy',
        'nvdec' || 'nvdec-copy' => 'nvdec-copy',
        'cuda' || 'cuda-copy' => 'cuda-copy',
        'vdpau' || 'vdpau-copy' => 'vdpau-copy',
        'vulkan' || 'vulkan-copy' => 'vulkan-copy',
        _ => 'auto-copy',
      };
    }
    if (useAndroidSurfaceView) return 'mediacodec';
    if (androidCompatibility && platform == MpvPlatform.android) return 'mediacodec';
    if (customOutput) {
      final known = platform == MpvPlatform.ios ? iosHardwareDecoders : hardwareDecoders;
      return known.contains(hardwareDecoder) ? hardwareDecoder : 'auto';
    }
    return hardwareDecoding ? 'auto-safe' : 'no';
  }

  /// The `hwdec` of an open; software decoding is `no`.
  String hwdecFor({
    required bool software,
    MpvHardwareCapabilities capabilities = const MpvHardwareCapabilities.unknown(),
  }) {
    if (software) return 'no';
    final requested = preferredHardwareDecoder;
    if (platform == MpvPlatform.linux &&
        (requested == 'vulkan' || requested == 'vulkan-copy') &&
        capabilities.supports('vulkan') == false) {
      // A compiled-family negative is different from an unavailable GPU. Keep
      // hardware probing enabled, and leave the user's persisted choice alone.
      return usesStandaloneWindow ? 'auto-safe' : 'auto-copy';
    }
    if (platform == MpvPlatform.linux &&
        (requested == 'vaapi,auto-copy' || requested == 'vaapi,vaapi-copy') &&
        capabilities.supports('vaapi') == false) {
      return 'auto-copy';
    }
    return requested;
  }

  /// The `vo` of the video controller, or null for media_kit's default.
  String? get videoOutput {
    if (usesStandaloneWindow) return 'gpu-next';
    // External mpv outputs own another window and bypass the Flutter texture.
    // Preserve explicit video disabling without advertising a detached player.
    if (platform == MpvPlatform.linux) return customOutput && videoOutputDriver == 'null' ? 'null' : 'libmpv';
    if (useAndroidSurfaceView) return 'mediacodec_embed';
    if (androidCompatibility && platform == MpvPlatform.android) return 'mediacodec_embed';
    if (customOutput) {
      if (platform == MpvPlatform.ios) return 'libmpv';
      return videoOutputDrivers.contains(videoOutputDriver) ? videoOutputDriver : 'gpu';
    }
    return null;
  }

  /// Accelerated output interop is independent of hardware decoding. The
  /// macOS compatibility renderer accepts VideoToolbox-copy frames in RAM.
  bool get hardwareVideoOutput => platform == MpvPlatform.linux
      ? videoOutput != 'null'
      : platform != MpvPlatform.macos && preferredHardwareDecoder != 'no';

  /// The `ao` sent to mpv (3.x's `effectiveMpvAudioOutputDriverForPlatform`):
  /// Android prefers AudioTrack with AAudio and OpenSL ES as fallbacks.
  /// Desktop and iOS leave native device probing enabled; forcing ALSA on
  /// Linux bypasses PulseAudio/PipeWire and ties playback to ALSA plugins.
  String? get audioOutput {
    final platformDefault = switch (platform) {
      MpvPlatform.android => 'audiotrack,aaudio,opensles,',
      _ => null,
    };
    if (!customOutput) return platformDefault;
    final driver = audioOutputDriver.trim();
    // "auto" is the setting's sentinel, not an audio output backend name.
    if (driver.isEmpty || driver == 'auto') return platformDefault;
    if (platform == MpvPlatform.android && !androidAudioOutputDrivers.contains(driver)) {
      return platformDefault;
    }
    return driver;
  }

  /// Whether audio is switched off (`ao=null`): an automatic recovery must
  /// not turn it on.
  bool get audioDisabled => customOutput && audioOutputDriver.trim() == 'null';

  /// Properties applied once after the player is created, in 3.x's order.
  Map<String, String> get liveProperties => livePropertiesFor();

  /// Properties applied once after the player is created, incorporating
  /// compiled [capabilities] for standalone Linux Wayland GPU context selection.
  Map<String, String> livePropertiesFor({
    MpvHardwareCapabilities capabilities = const MpvHardwareCapabilities.unknown(),
  }) {
    final probe = mpvProbeValues();
    final wayland = _useLinuxWayland;
    final waylandVulkan =
        wayland && const {'vulkan', 'vulkan-copy'}.contains(hwdecFor(software: false, capabilities: capabilities));
    return {
      'force-seekable': 'yes',
      'protocol_whitelist': 'httpproxy,udp,rtp,tcp,tls,data,file,http,https,crypto,rtmp,rtmps,rtsp,srt',
      // Live FLV/HLS need a short probe, not a long-file analysis pass
      // ([mpvProbeValues]).
      'demuxer-lavf-probesize': probe.probeSize,
      'demuxer-lavf-analyzeduration': probe.analyzeDuration,
      // Disk mode is enabled per live open, never for VOD. In disk mode these
      // byte limits account for packet metadata, not file allocation. The
      // per-open watcher separately measures file-cache-bytes.
      'cache': 'yes',
      'cache-on-disk': 'no',
      'cache-secs': '$effectiveCacheSecs',
      'demuxer-max-bytes': '$effectiveDemuxerMaxBytes',
      'demuxer-max-back-bytes': '$effectiveDemuxerMaxBackBytes',
      'demuxer-donate-buffer': 'no',
      'demuxer-readahead-secs': '$effectiveDemuxerReadaheadSecs',
      'network-timeout': '15',
      // Leave a failing hardware decoder after the first failing frame.
      'hwdec-software-fallback': '1',
      'ao': ?audioOutput,
      if (volumeGainDb > 0) 'volume-gain': '${volumeGainDb.clamp(0, maxVolumeGainDb)}',
      if (platform == MpvPlatform.macos) 'hwdec': preferredHardwareDecoder,
      if (waylandVulkan) ...{
        'gpu-context': 'waylandvk',
        'gpu-api': 'vulkan',
      } else if (wayland) ...{
        'gpu-context': 'wayland',
      },
      if (platform == MpvPlatform.windows && rtxVideoSuperResolution) ...{
        'hwdec': 'd3d11va',
        'vf': 'd3d11vpp=scale=2:scaling-mode=nvidia',
      },
    };
  }
}

/// `--dart-define=MPV_PROBESIZE=<bytes>` of the build, '' without one.
const String _probeSizeDefine = String.fromEnvironment('MPV_PROBESIZE');

/// `--dart-define=MPV_ANALYZEDURATION=<seconds>` of the build, '' without
/// one.
const String _analyzeDurationDefine = String.fromEnvironment('MPV_ANALYZEDURATION');

/// The probe without a build override (see [mpvProbeValues]).
const ({String probeSize, String analyzeDuration}) mpvProbeDefaults = (probeSize: '1048576', analyzeDuration: '1');

/// mpv's probe of a new input (`demuxer-lavf-probesize` in bytes,
/// `demuxer-lavf-analyzeduration` in seconds): 1 MiB / 1 s (G03.1: on the
/// K90 Bilibili's first frame came after 1802 ms with 3.x's 2 MiB / 2 s and
/// 708 ms with these, cold, median of 5, sound every time; its CDN sends
/// one or two seconds at once and then real time, so a 2 s analysis waits
/// for the stream; other platforms did not change), unless the build names
/// other values for an A/B on a phone: `flutter build apk --profile
/// --dart-define=MPV_PROBESIZE=2097152 --dart-define=MPV_ANALYZEDURATION=2`.
/// A value mpv would refuse (not a number, a probe under 32 bytes or over 2^31 - 1, a duration that is not
/// above 0 and at most 3600) keeps its default. The parameters exist for
/// tests; the app passes none.
({String probeSize, String analyzeDuration}) mpvProbeValues({
  String probeSize = _probeSizeDefine,
  String analyzeDuration = _analyzeDurationDefine,
}) {
  final size = int.tryParse(probeSize.trim());
  final seconds = double.tryParse(analyzeDuration.trim());
  return (
    probeSize: size != null && size >= 32 && size <= 0x7fffffff ? '$size' : mpvProbeDefaults.probeSize,
    analyzeDuration: seconds != null && seconds > 0 && seconds <= 3600
        ? analyzeDuration.trim()
        : mpvProbeDefaults.analyzeDuration,
  );
}
