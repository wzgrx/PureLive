part of '../astra_contracts.dart';

/// Freeze one output decision when allocating a player. Never send raw backup
/// values to libmpv. An option from another OS stays saved but is inert here.
final class PlaybackOutput {
  PlaybackOutput(this.host, Library? settings, {
    bool allowHardware = true,
    this.detached = false,
  }) {
    final audio = settings?.preference('audioOutputDriver');
    final customSetting = settings?.preference('customPlayerOutput');
    // Early Astra builds exposed a desktop audio selector without a gate.
    custom = customSetting == true || (customSetting == null &&
        audio is String && audio != 'auto' && audioDrivers.contains(audio));
    audioDriver = audio is String && audioDrivers.contains(audio) ? audio : 'auto';
    final codec = settings?.preference('videoHardwareDecoder');
    decoder = codec is String && decoders.contains(codec) ? codec : 'auto';
    final output = settings?.preference('videoOutputDriver');
    videoDriver = output is String && videoDrivers.contains(output) ? output : videoDrivers.first;
    compatible = android && settings?.preference('playerCompatMode') == true;
    vsr = windows && settings?.preference('enableRtxVsr') == true;
    hardware = allowHardware && settings?.preference('hardware') != false &&
        (!custom || decoder != 'no');
  }

  final String host;
  final bool detached;
  late final bool custom, hardware, compatible, vsr;
  late final String audioDriver, videoDriver, decoder;
  bool get android => host == 'android';
  bool get windows => host == 'windows';
  bool get mac => host == 'macos';
  bool get linux => host == 'linux';
  bool get canDetach => windows || linux;
  bool get enhance => vsr && hardware;
  bool get useSurface => android && hardware &&
      (compatible || (custom && videoDriver == 'mediacodec_embed'));
  bool get gpuTexture => !mac && (linux || hardware);
  List<String> get audioDrivers => [
    'auto',
    if (windows) ...['wasapi','openal'],
    if (linux) ...['pipewire','pulse','alsa','jack'],
    if (mac) 'coreaudio',
    if (canDetach || mac) 'null',
  ];
  List<String> get videoDrivers => android ? const ['texture','mediacodec_embed']
      : canDetach ? const ['gpu','gpu-next'] : const ['libmpv'];
  List<String> get decoders => [
    'auto',
    if (!android && !mac) ...['auto-safe','auto-copy'],
    if (windows) ...['d3d11va','d3d11va-copy','dxva2','dxva2-copy'],
    if (linux) ...['vaapi','vaapi-copy','vdpau-copy','drm-copy'],
    if (canDetach) ...['nvdec','nvdec-copy','vulkan-copy'],
    if (host == 'ios') 'videotoolbox',
    if (mac || host == 'ios') 'videotoolbox-copy',
    if (android) 'mediacodec',
    'no',
  ];

  String get hwdec {
    if (!hardware) return 'no';
    if (android) return 'mediacodec';
    if (mac) return 'videotoolbox-copy';
    if (enhance) return 'd3d11va';
    if (!custom || decoder == 'auto') {
      return linux && !detached ? 'auto-copy' : 'auto-safe';
    }
    if (linux && !detached) {
      if (decoder == 'vaapi' || decoder == 'nvdec') return decoder + '-copy';
    }
    return decoder;
  }

  String get vo => detached && canDetach ? (custom ? videoDriver : 'gpu') : 'libmpv';
  String? get ao => custom && audioDriver != 'auto' ? audioDriver : null;
}

/// The requested policy is distinct from the native decoder actually in use.
abstract interface class ConfiguredDecoder {
  bool get requestedHardware;
}

extension PlaybackDefaults on Library {
  String get playbackCodec => preferenceRules['preferredVideoCodec']!
      .normalize(preference('preferredVideoCodec') ?? preference('preferH264')) as String;
}
