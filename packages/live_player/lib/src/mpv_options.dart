import 'package:live_player/src/hardware_capabilities.dart';
import 'package:meta/meta.dart';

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
      if (!customOutput) return hardwareDecoding ? 'auto-copy' : 'no';
      // Copy decoding does not require the Flutter GL context to expose a
      // matching VAAPI/VDPAU/CUDA interop device. Keep the user's stored choice.
      return switch (hardwareDecoder) {
        'no' => 'no',
        'vaapi' || 'vaapi-copy' => 'vaapi-copy',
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
  Map<String, String> get liveProperties {
    final probe = mpvProbeValues();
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
      'cache-secs': '6',
      'demuxer-max-bytes': '${32 * 1024 * 1024}',
      'demuxer-max-back-bytes': '${(liveRewindEnabled ? 32 : 4) * 1024 * 1024}',
      'demuxer-donate-buffer': 'no',
      'demuxer-readahead-secs': '2',
      'network-timeout': '15',
      // Leave a failing hardware decoder after the first failing frame.
      'hwdec-software-fallback': '1',
      'ao': ?audioOutput,
      if (volumeGainDb > 0) 'volume-gain': '${volumeGainDb.clamp(0, maxVolumeGainDb)}',
      if (platform == MpvPlatform.macos) 'hwdec': preferredHardwareDecoder,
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
