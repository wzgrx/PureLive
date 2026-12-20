part of '../astra_contracts.dart';

/// Freeze one output decision when allocating a player. Never send raw backup
/// values to libmpv. An option from another OS stays saved but is inert here.
final class PlaybackOutput {
  static Set<String>? _linuxDevices;
  /// Compiled FFmpeg device families, not attached GPUs. Missing symbols
  /// give null, distinct from a known library with no such families.
  static Set<String>? get linuxDevices=>_linuxDevices;
  static void setLinuxDevices(Set<String>? families) {
    _linuxDevices=families==null?null:Set<String>.unmodifiable(families);
  }

  final Set<String>? _compiled;
  PlaybackOutput(this.host, Library? settings, {
    bool allowHardware = true,
    this.detached = false,
  }) : _compiled=host=='linux'?_linuxDevices:null {
    final savedAudio = settings?.preference('audioOutputDriver');
    final audio=linux && savedAudio is String?savedAudio.trim():savedAudio;
    final customSetting = settings?.preference('customPlayerOutput');
    // Early Astra builds exposed a desktop audio selector without a gate.
    custom = customSetting == true || (customSetting == null &&
        audio is String && audio != 'auto' && audioDrivers.contains(audio));
    audioDriver = audio is String && audioDrivers.contains(audio) ? audio : 'auto';
    final saved=settings?.preference('videoHardwareDecoder');
    final codec=linux && saved is String?saved.trim():saved;
    // An unavailable family only changes this instance's effective setting.
    // A different libmpv can still honour the user's saved Vulkan choice.
    if (linux && (codec=='vulkan' || codec=='vulkan-copy') && _compiled?.contains('vulkan')==false) {
      decoder=detached?'auto-safe':'auto-copy';
    } else if (linuxEmbedded && codec is String && codec.isNotEmpty &&
        codec!='yes' && !decoders.contains(codec)) {
      // Keep an incompatible, imported decoder out of libmpv's native options.
      decoder='auto-copy';
    } else {
      decoder = codec is String && decoders.contains(codec) ? codec : 'auto';
    }
    final output = settings?.preference('videoOutputDriver');
    // An old profile can disable both sinks. Keep its explicit mute and
    // restore just the embedded picture without rewriting either preference.
    videoDriver = linuxEmbedded && output=='null' && audioDriver=='null' ? 'libmpv'
        : output is String && videoDrivers.contains(output) ? output : videoDrivers.first;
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
  bool get linuxEmbedded=>linux && !detached;
  bool get videoDisabled=>linuxEmbedded && custom && videoDriver=='null';
  bool get canDetach => windows || linux;
  bool get enhance => vsr && hardware;
  bool get useSurface => android && hardware &&
      (compatible || (custom && videoDriver == 'mediacodec_embed'));
  bool get gpuTexture => !mac && !videoDisabled && (linux || hardware);
  List<String> get audioDrivers => [
    'auto',
    if (windows) ...['wasapi','openal'],
    if (linux) ...['pipewire','pulse','alsa','jack'],
    if (mac) 'coreaudio',
    if (canDetach || mac) 'null',
  ];
  List<String> get videoDrivers => linuxEmbedded ? const ['libmpv','null']
      : linux ? const ['gpu-next','gpu']
      : android ? const ['texture','mediacodec_embed']
      : canDetach ? const ['gpu','gpu-next'] : const ['libmpv'];
  List<String> get decoders => [
    'auto',
    if (!android && !mac) ...['auto-safe','auto-copy'],
    if (windows) ...['d3d11va','d3d11va-copy','dxva2','dxva2-copy'],
    if (linux) ...['vaapi','vaapi-copy','vdpau','vdpau-copy','drm-copy','cuda','cuda-copy'],
    if (canDetach) ...['nvdec','nvdec-copy'],
    if (linux && _compiled?.contains('vulkan')!=false) ...['vulkan','vulkan-copy'],
    if (windows) 'vulkan-copy',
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
    if (linuxEmbedded) {
      // media_kit_video passes the active Wayland/X11 display to libmpv.
      // VAAPI can try direct interop before copying back to system memory.
      final selected=custom?decoder:'auto';
      return switch (selected) {
        'auto' || 'auto-safe' => _compiled?.contains('vaapi')==false?'auto-copy':'vaapi,auto-copy',
        'vaapi' => _compiled?.contains('vaapi')==false?'auto-copy':'vaapi,vaapi-copy',
        'nvdec' || 'cuda' || 'vdpau' || 'vulkan' => selected+'-copy',
        _=>selected,
      };
    }
    if (linux && detached && custom) return decoder;
    if (!custom || decoder == 'auto') return 'auto-safe';
    return decoder;
  }

  // Only a stand-alone window owns the display connection. Embedded
  // output inherits GTK's actual display, which can be XWayland even on
  // a Wayland desktop. Select from the effective decoder after fallback.
  ({String context,String? api})? windowGraphics(Map<String,String> environment) {
    if (!linux || !detached) return null;
    final display=environment['WAYLAND_DISPLAY']?.trim();
    final session=environment['XDG_SESSION_TYPE']?.trim().toLowerCase();
    if ((display==null || display.isEmpty) && session!='wayland') return null;
    if (const {'vulkan','vulkan-copy'}.contains(hwdec)) {
      return (context:'waylandvk',api:'vulkan');
    }
    return (context:'wayland',api:null);
  }

  String get vo => videoDisabled?'null':
      detached && canDetach ? (custom ? videoDriver : videoDrivers.first) : 'libmpv';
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
