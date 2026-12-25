import 'dart:async';
import 'dart:io';
import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as libmpv;
// media_kit 1.2.6 uses this exact selection when constructing NativePlayer.
import 'package:media_kit/src/player/native/core/native_library.dart' show NativeLibrary;

import 'package:flutter/foundation.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:flutter/services.dart' show MethodChannel, StandardMessageCodec;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'frame_png.dart';
import 'subtitle_bridge.dart';

export 'audio_pipeline.dart';
export 'subtitle_bridge.dart';

part 'cache_reader.dart';
part 'windows_viewport.dart';

/// Inspect only the FFmpeg linked into media_kit's selected libmpv. This
/// table describes compiled APIs. It neither opens a GPU nor proves that a
/// device can decode the current stream. Hidden symbols leave it unknown.
Set<String>? _linuxDeviceTypes() {
  try {
    final library=DynamicLibrary.open(NativeLibrary.path);
    try {
      final next=library.lookupFunction<Int32 Function(Int32),int Function(int)>(
          'av_hwdevice_iterate_types');
      final name=library.lookupFunction<Pointer<Uint8> Function(Int32),Pointer<Uint8> Function(int)>(
          'av_hwdevice_get_type_name');
      final ids=<int>{},families=<String>{};
      final family=RegExp(r'^[a-z][a-z0-9_]{0,31}$');
      var id=0;
      for (var n=0;n<64;n++) {
        id=next(id);
        if (id==0) return families;
        if (id<0 || !ids.add(id)) return null;
        final raw=name(id);
        if (raw==nullptr) return null;
        var length=0;
        while (length<=32 && raw[length]!=0) { length++; }
        if (length==0 || length>32) return null;
        final value=String.fromCharCodes(raw.asTypedList(length));
        if (!family.hasMatch(value)) return null;
        families.add(value);
      }
    } finally {
      library.close();
    }
  } catch (_) {
    // Valid libraries may export only the public mpv ABI.
  }
  return null;
}

/// Values are read once per isolate. An invalid override must not discard
/// the other control or turn a new source into an unbounded probe.
final Map<String,String> _networkInputProperties=() {
  const bytes=String.fromEnvironment('MPV_PROBESIZE');
  const seconds=String.fromEnvironment('MPV_ANALYZEDURATION');
  final size=int.tryParse(bytes.trim());
  final duration=double.tryParse(seconds.trim());
  return <String,String>{
    'demuxer-lavf-probesize':size!=null && size>=32 && size<=0x7fffffff?size.toString():'1048576',
    'demuxer-lavf-analyzeduration':duration!=null && duration>0 && duration<=3600?seconds.trim():'1',
    'network-timeout':'15',
  };
}();

final class _IdleMpv {
  _IdleMpv(this.player,this.controller,this.config);
  final Player player;
  final VideoController controller;
  final Object config;
}

class MpvDecoder implements Decoder, BufferingEvents, WindowedOutput, PreparedTranslationInput, SubtitleDecoderBridge, PlaybackDiagnosticSource, DetectedVoiceInput, FixedAudioOutput, CellAwareDecoder, StandbyOutput, ConfiguredDecoder, ReloadingArchiveDecoder, MediaCompletion, VideoGeometry, PreviewFrameReader, InputMeter, ClockedLiveBuffer, MediaMetrics, AudioTrim, ListeningOutput, PictureTextureChanges {
  _PacketWindow? _packets;
  @override
  void enableRewind(int mebibytes) {
    if (!_closed) _packets ??= _PacketWindow(mebibytes);
  }
  @override
  Future<LiveWindow?> readWindow() async {
    if (_closed || _packets==null || _audio) return null;
    final api=player.platform;
    if (api is! NativePlayer) return null;
    return _packets?.read(api,player.state.position);
  }
  @override
  Future<bool> moveToClock(Duration mediaTime) async {
    final range=await readWindow();
    if(_closed || range==null || mediaTime<range.first || mediaTime>=range.edge) return false;
    _resetEstimate();
    await player.seek(mediaTime);
    return !_closed;
  }
  @override
  Future<bool> moveBehind(Duration behind) async {
    final range=await readWindow();
    if (_closed || range==null || behind.isNegative || behind>range.span) return false;
    final target=range.edge-(behind==Duration.zero?const Duration(milliseconds:750):behind);
    _resetEstimate();
    await player.seek(target);
    return !_closed;
  }
  final _faults=StreamController<Failure>.broadcast();
  StreamSubscription<String>? _nativeErrors;
  StreamSubscription<bool>? _buffering;
  Timer? _stall;
  // FLV sometimes reports its timebase (1000) as a video frame rate.
  // Only use a filter estimate after two distinct, consistent readings.
  final _rateClock=Stopwatch()..start();
  int _rateEpoch=0;
  (int?,int?,String?,String?,String?)? _rateStream;
  ({int time,double value})? _estimate;
  double? _stable;
  void _resetEstimate() {
    _rateEpoch++;
    _rateStream=null;
    _estimate=null;
    _stable=null;
  }

  double? _measuredRate(Map<String,String> fields,double? container,double? estimate) {
    final exact=VideoMetrics.validRate(container);
    final value=VideoMetrics.validRate(estimate);
    final stream=(player.state.width,player.state.height,fields['video-codec'],
      fields['video-format'],fields['hwdec-current']);
    if (stream!=_rateStream || exact!=null || value==null || _audio ||
        _userPaused || !player.state.playing || player.state.buffering) {
      _rateStream=stream;
      _estimate=null;
      _stable=null;
    }
    if (exact!=null || value==null || _audio || _userPaused ||
        !player.state.playing || player.state.buffering) return exact;
    final time=_rateClock.elapsedMilliseconds,prior=_estimate;
    if (prior!=null && time-prior.time<900) return _stable;
    _estimate=(time:time,value:value);
    _stable=prior!=null && time-prior.time<=6000 &&
        (value-prior.value).abs()<=prior.value*.01?value:null;
    return _stable;
  }

  bool _userPaused = false;
  bool _started = false;

  @override
  DecoderSummary get decoderSummary {
    // A reused controller can still report its previous file's dimensions
    // before the new input presents a frame.
    final current=_started && !_closed?_owner?.state:null;
    return (output:standalone?ReportedOutput.mpvWindow:ReportedOutput.mpvEmbedded,
        audioOnly:_audio || _output.videoDisabled,width:current?.width,height:current?.height);
  }

  @override
  bool get waitingForMedia=>!_closed && _started && !_userPaused &&
      _owner?.state.completed==false && _owner?.state.buffering==true;

  @override
  Stream<bool> get bufferingChanges=>player.stream.buffering;

  void _bufferState(bool buffering) {
    if (buffering) _resetEstimate();
    if (_closed || !_started || _userPaused || !buffering) {
      _stall?.cancel();
      _stall = null;
      return;
    }
    // Repeated true notifications for the same stall must not defer recovery.
    if (_stall != null) return;
    final position = player.state.position;
    _stall = Timer(const Duration(seconds:15),() {
      _stall = null;
      if (_closed || _userPaused || player.state.completed || !player.state.buffering) return;
      if (player.state.position != position) {
        _bufferState(true);
        return;
      }
      _faults.add(const Failure(Problem.transport,'长时间没有收到播放数据，请重试或切换线路',
          playbackCode:PlaybackCode.bufferingStall));
    });
  }

  @override
  Future<double?> inputRate() async {
    final value=double.tryParse(await property('cache-speed'));
    return value!=null && value.isFinite && value>=0?value:null;
  }

  static final _driver=RegExp(r'^[a-z0-9_-]{1,64}$');
  static String? _drivers(String? value,{bool list=false}) {
    if (value==null || value.length>512 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) return null;
    final names=value.toLowerCase().split(',').map((e)=>e.trim()).toList();
    if (names.length>(list?8:1) || names.any((s)=>!_driver.hasMatch(s))) return null;
    return names.join(',');
  }

  static String? _version(String? value) {
    final text=value?.trim();
    return text!=null && RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._+():~-]{0,159}$').hasMatch(text)?text:null;
  }

  @override
  Future<VideoMetrics?> metrics() async {
    if(_closed || player.platform is! NativePlayer) return null;
    final epoch=_rateEpoch;
    final fields=<String,String>{};
    for(final key in [
      'current-vo','hwdec-current','video-codec','video-format','container-fps','estimated-vf-fps',
      'audio-codec-name','audio-params/samplerate','audio-params/channel-count',
      'frame-drop-count','decoder-frame-drop-count','paused-for-cache','demuxer-cache-duration',
      'cache-speed',
      if (Platform.isLinux) ...['current-ao','gpu-context','hwdec-interop','hwdec','mpv-version','ffmpeg-version'],
    ]) {
      final value=await property(key);
      if(_closed || epoch!=_rateEpoch) return null;
      if(value.isNotEmpty && value!='unavailable' && value!='unknown') fields[key]=value;
    }
    int? integer(String key) {
      final v=int.tryParse(fields[key]??'');
      return v!=null && v>=0?v:null;
    }
    double? decimal(String key) {
      final v=double.tryParse(fields[key]??'');
      return v!=null && v.isFinite && v>=0?v:null;
    }
    final fps=_measuredRate(fields,decimal('container-fps'),decimal('estimated-vf-fps'));
    final linux=Platform.isLinux;
    String? actual(String key,{bool list=false}) {
      final value=_drivers(fields[key],list:list);
      return value=='auto'?null:value;
    }
    return VideoMetrics(engine:standalone?'mpv · 独立窗口':Platform.isAndroid?'Android · mpv':'mpv · media_kit',
      requested:linux?(_drivers(fields['hwdec'],list:true)??_activeHwdec):_activeHwdec,
      decoder:fields['video-codec'],codec:fields['video-format'],
      hardware:linux?actual('hwdec-current'):fields['hwdec-current'],
      output:linux?actual('current-vo'):fields['current-vo'],
      audioOutput:actual('current-ao'),gpuContext:actual('gpu-context'),interop:actual('hwdec-interop',list:true),
      mpvVersion:_version(fields['mpv-version']),ffmpegVersion:_version(fields['ffmpeg-version']),
      width:player.state.width,height:player.state.height,
      rate:fps,
      audio:fields['audio-codec-name'],sampleRate:integer('audio-params/samplerate'),
      channels:integer('audio-params/channel-count'),
      // mpv's estimated-frame-number is a position, not a decoded frame count.
      dropCounts:(output:integer('frame-drop-count'),decoder:integer('decoder-frame-drop-count')),
      waitingForCache:switch(fields['paused-for-cache']){'yes'=>true,'no'=>false,_=>null},
      buffered:decimal('demuxer-cache-duration'),bytesPerSecond:decimal('cache-speed'));
  }

  bool _snapshotting=false;
  @override
  Future<Uint8List?> frame({int? maxEdge}) async {
    final owner=_owner;
    if (owner==null || _snapshotting || _closed || _audio || _output.videoDisabled) return null;
    bool current()=>!_closed && identical(owner,_owner) && !_audio && !_output.videoDisabled;
    _snapshotting=true;
    try {
      final data=await captureMpvFrame(owner,current,maxEdge:maxEdge);
      return current()?data:null;
    } finally { _snapshotting=false; }
  }
  @override
  void Function() watchSize(void Function(int width,int height) changed) {
    if (standalone || _output.videoDisabled) return () {};
    if (_closed) return () {};
    final value = controller.rect;
    void update() {
      if (_closed) return;
      final r = controller.rect.value;
      if (r != null && r.width > 1 && r.height > 1) changed(r.width.round(),r.height.round());
    }
    value.addListener(update);
    update();
    return () => value.removeListener(update);
  }
  @override
  Stream<void> get completed => player.stream.completed.where((v) => v).map<void>((_) {});
  @override
  Future<({Duration position, Duration length})> readPosition() async =>
      (position: player.state.position, length: player.state.duration);
  @override
  Future<void> enterArchive(ArchiveSlice slice) async {
    if (_closed) throw const Failure(Problem.cancelled,'回放已结束');
    final uri=slice.entry;
    if (uri.scheme!='http' || uri.host!='127.0.0.1' || !uri.hasPort) {
      throw const Failure(Problem.malformed,'回放入口有误');
    }
    _bufferState(false);
    _resetEstimate();
    // A non-zero loadfile start can jump to the *next* TS keyframe.
    // Open at the first packet, then seek inside the new window only.
    // At a timestamp reset even an explicit seek to zero loses a GOP.
    final watch=Stopwatch()..start();
    _openingArchive=true;
    try {
      await player.open(Media(uri.toString()),play:false);
      if (_closed) return;
      if (slice.start.inMilliseconds>0) await _seekInArchive(slice,watch);
    } finally {
      _openingArchive=false;
    }
    if (_closed) return;
    if (_speed!=1) await player.setRate(_speed);
    if (_closed) return;
    // completed belongs to the previous manifest. In particular a late
    // EOF may be discarded by ReplayProgress while the new window opens.
    // Honour the latest pause, including one issued during open/setRate.
    if (!_userPaused) await player.play();
    if (!_closed && !_userPaused) _bufferState(player.state.buffering);
  }

  bool _openingArchive=false;
  Future<void> _seekInArchive(ArchiveSlice slice,Stopwatch watch) async {
    final api=player.platform;
    final target=Duration(milliseconds:slice.start.inMilliseconds);
    // ReplayProgress serializes opens with a six second deadline. Never
    // leave a detached seek running against the next media or a pooled player.
    while (!_closed && watch.elapsedMilliseconds<5000) {
      if (player.state.duration>Duration.zero &&
          await property('path')==slice.entry.toString() &&
          await property('seeking')=='no' && !_closed) {
        final range=api is NativePlayer
            ?_PacketWindow.rangeAt(api,target,archiveBuffer:player.state.buffer):null;
        // The paused open already shows the earliest frame. A forced
        // seek before it can discard that frame or skip the whole GOP.
        if (range!=null && target<range.first) return;
        if (range!=null && range.edge>range.first) {
          await player.seek(target>range.edge?range.edge:target);
          return;
        }
        // A paused demuxer may stop filling before a full GOP (small
        // cache or last segment). Keep one bounded native seek in that case.
        if (watch.elapsedMilliseconds>=4500) {
          await player.seek(target);
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds:50));
    }
    if (!_closed) throw TimeoutException('回放分片未就绪');
  }

  @override
  Future<void> seek(Duration target) async {
    if (_closed) return;
    _resetEstimate();
    await player.seek(target);
  }
  double _speed=1;
  @override
  Future<void> rate(double value) async {
    if (_closed) return;
    final next=value.clamp(.25,4).toDouble();
    await player.setRate(next);
    if (!_closed) _speed=next;
  }
  static bool get _wslgPulse {
    if (!Platform.isLinux) return false;
    final env=Platform.environment;
    if (env['PULSE_SERVER']!='unix:/mnt/wslg/PulseServer' ||
        env.containsKey('PIPEWIRE_REMOTE')) return false;
    final runtime=env['XDG_RUNTIME_DIR'];
    return runtime==null || FileSystemEntity.typeSync('$runtime/pipewire-0')==FileSystemEntityType.notFound;
  }

  static void initialize() {
    if (!Platform.isLinux) {
      MediaKit.ensureInitialized();
      return;
    }
    // The video plugin already links this SONAME. Reuse its loaded instance:
    // opening an absolute path can load a second engine under LD_LIBRARY_PATH
    // and passing handles between the two aborts inside mpv_render_context_create.
    const soname='libmpv.so.2';
    final bundled=File(Platform.resolvedExecutable).parent.uri.resolve('lib/$soname');
    MediaKit.ensureInitialized(libmpv:File.fromUri(bundled).existsSync()?soname:null);
    PlaybackOutput.setLinuxDevices(_linuxDeviceTypes());
  }

  final Library? settings;
  @override
  final bool standalone;
  final bool hardware;
  late final _output = PlaybackOutput(Platform.operatingSystem,settings,
      allowHardware:hardware,detached:standalone);
  @override
  bool get requestedHardware => _output.hardware;
  @override
  bool get videoDisabled=>_output.videoDisabled;
  MpvDecoder({this.hardware=true,this.settings,this.standalone=false,this.pictureSupported=false,
      this.memoryMiB,this.silentDisplay=false});
  // The projection process only paints pixels. Its audio track must not
  // compete with the main player for an output device or a second URL.
  final bool silentDisplay;
  final int? memoryMiB;
  int _cells=0;
  PlaybackCapacity get _capacity=>PlaybackCapacity.select(memoryMiB,_cells,rewind:_packets!=null);
  bool _canResizeCache=false;
  int _planRevision=0;
  Future<void> _adjustment=Future<void>.value();

  @override
  void playbackCells(int cells) {
    if (_closed || _cells==cells) return;
    _cells=cells;
    final backend=_owner?.platform;
    if (_canResizeCache && backend is NativePlayer) {
      _configureCapacity(backend).ignore();
    }
  }

  @override
  void Function()? onWindowDismissed;

  Future<void> _configureWindow(NativePlayer backend) async {
    if (Platform.isLinux) {
      // Allow mpv to use Mesa software GL when no GPU context is available.
      // This does not force software decoding or override the selected VO.
      try { await backend.setProperty('gpu-sw','yes'); } catch (_) {}
    }
    if (_closed) return;
    // libmpv's default quit command shuts down the engine without notifying
    // the session. Pause immediately, then release through the owning session.
    const signal='user-data/astra-window-dismissed';
    await backend.observeProperty(signal,(value) async {
      if (_closed || value.isEmpty) return;
      // Never dispose a player inside its native event dispatcher.
      Timer.run(() {
        if (!_closed) onWindowDismissed?.call();
      });
    });
    if (_closed) return;
    const action='set pause yes ; set $signal yes';
    await backend.command(['define-section','astra-window',
      'CLOSE_WIN $action\nq $action\nQ $action','force']);
    if (!_closed) await backend.command(['enable-section','astra-window']);
    if (_closed) return;
    await backend.setProperty('input-default-bindings','yes');
    await backend.setProperty('input-vo-keyboard','yes');
    if (_closed || !Platform.isLinux) return;
    final graphics=_output.windowGraphics(Platform.environment);
    if (graphics==null || _closed) return;
    // Set both before force-window creates a surface. An older bundled
    // libmpv may reject either option. Do not leave a partial Vulkan
    // request behind or persist a workaround into the user's settings.
    try {
      await backend.setProperty('gpu-context',graphics.context);
      if (!_closed && graphics.api!=null) {
        await backend.setProperty('gpu-api',graphics.api!);
      }
    } catch (_) {
      for (final key in ['gpu-context',if(graphics.api!=null)'gpu-api']) {
        if (_closed) return;
        try { await backend.setProperty(key,'auto'); } catch (_) {}
      }
    }
  }

  Future<void> _configureInput(NativePlayer backend,Line line) async {
    // Keep local recordings on the demuxer's file defaults. The session
    // excludes them from the shared network player pool.
    if (line.uri.scheme=='file') return;
    final properties=<String,String>{
      ..._networkInputProperties,
      'cache':'yes','force-seekable':'yes','demuxer-donate-buffer':'no',
    };
    for (final option in properties.entries) {
      if (_closed) return;
      try {
        await backend.setProperty(option.key,option.value);
      } catch (_) {
        // Some embedded builds omit individual optional demuxer controls.
      }
    }
  }

  Future<void> _configureCapacity(NativePlayer backend) {
    final revision=++_planRevision;
    final size=_capacity;
    final next=_adjustment.then((_) async {
      for (final setting in <String,int>{
        'demuxer-max-bytes':size.forwardBytes,
        'demuxer-max-back-bytes':size.backBytes,
        'cache-secs':size.cacheSeconds,
        'demuxer-readahead-secs':size.readSeconds,
      }.entries) {
        if (_closed || revision!=_planRevision || !identical(backend,_owner?.platform)) return;
        try {
          await backend.setProperty(setting.key,setting.value.toString());
        } catch (_) {
          // Some platform builds omit a tuning option. The initial
          // PlayerConfiguration still limits the native input queue.
        }
      }
    });
    _adjustment=next;
    return next;
  }


  final bool pictureSupported;
  bool _picture=false;
  @override
  void enablePicture() {
    if (pictureSupported && Platform.isIOS && !standalone && !_closed && _owner==null) {
      _picture=true;
    }
  }
  bool get _canPublishTexture =>
      _picture && !standalone && !_closed && !_output.videoDisabled && _owner!=null;

  @override
  int? get pictureTexture {
    if (!_canPublishTexture || _audio) return null;
    final texture=_controller.id.value;
    return texture!=null && texture>=0 ? texture : null;
  }

  @override
  void Function()? listenPicture(void Function() changed) {
    if (!_canPublishTexture) return null;
    final source=_controller.id;
    source.addListener(changed);
    return ()=>source.removeListener(changed);
  }

  // Keep iOS OpenGL out of the background. VideoToolbox can still decode
  // into CPU-accessible memory when hardware decoding is enabled.
  String get _activeHwdec =>
      _picture ? (_output.hardware ? 'videotoolbox-copy' : 'no') :
      Platform.isAndroid && _output.hardware ? 'auto-safe' : _output.hwdec;

  static _IdleMpv? _idle;
  static Timer? _expiry;
  static int _generation=0;
  static void discardStandby() {
    ++_generation;
    _expiry?.cancel();
    _expiry=null;
    final old=_idle;
    _idle=null;
    if (old!=null) Future<void>.sync(old.player.dispose).ignore();
  }

  Object get _config=>(_output.host,_output.hwdec,_output.hardware,_output.gpuTexture,
      _output.ao,_output.vo,_output.enhance,silentDisplay);
  int? _ticket;
  Player? _owner;
  bool _reused=false;
  bool _clean=true;
  final _presented=ValueNotifier(false);
  late final VideoController _controller;
  VideoController get controller {
    if (_owner==null) _create();
    return _controller;
  }
  @override
  void allowReuse() {
    // The Windows display process has its own isolate and a permanently
    // silent player. Its output must never be handed to an audible session.
    if (silentDisplay && !Platform.isWindows) return;
    if (!standalone && !_picture && !_output.videoDisabled && _owner==null) _ticket=++_generation;
  }

  Player get player=>_owner??_create();

  Player _create() {
    if (_closed) throw const Failure(Problem.cancelled,'播放已结束');
    if (_ticket==_generation) {
      _expiry?.cancel();
      _expiry=null;
      final saved=_idle;
      _idle=null;
      if (saved!=null) {
        if (saved.config==_config) {
          _reused=true;
          _controller=saved.controller;
          _owner = saved.player;
          if (_subtitleConsumerCount > 0) {
            _attachPlayerSubtitleListeners(saved.player);
          }
          return saved.player;
        }
        Future<void>.sync(saved.player.dispose).ignore();
      }
    }
    final owner=Player(
      configuration: PlayerConfiguration(
        title:'PureLive Astra',vo:standalone ? _output.vo : 'null',
        bufferSize:_capacity.forwardBytes,
        protocolWhitelist: const [
          'httpproxy',
          'udp',
          'rtp',
          'mms',
          'mmsh',
          'mmst',
          'tcp',
          'tls',
          'file',
          'http',
          'https',
          'crypto',
          'rtsp',
          'rtsps',
          'srt',
          'rtmp',
          'rtmps',
        ],
      ),
    );
    if (!standalone && !_output.videoDisabled) {
      try {
        _controller=VideoController(owner,configuration:VideoControllerConfiguration(
          vo:_output.linuxEmbedded?_output.vo:null,
          enableHardwareAcceleration:!_picture && _output.gpuTexture,hwdec:_activeHwdec));
        _controller.platform.future.ignore();
      } catch (_) {
        Future<void>.sync(owner.dispose).ignore();
        rethrow;
      }
    }
    _owner = owner;
    if (_subtitleConsumerCount > 0) {
      _attachPlayerSubtitleListeners(owner);
    }
    return owner;
  }
  bool _closed = false;
  bool _audio = false;
  bool _separateSound=false;
  ValueNotifier<int?>? _windowTexture;

  void _watchWindowTexture() {
    // The native renderer keeps the last good registration while switching
    // from a failed GPU to software. Only a terminal failure publishes -1.
    if (_closed || (_windowTexture?.value ?? 0)>=0) return;
    _clean=false;
    if (!_audio) _faults.add(const Failure(Problem.decoder,'视频输出初始化失败',playbackCode:PlaybackCode.videoOutput));
  }
  @override
  void bindTranslationInput(LocalPlaylist? relay, Uri? localFile) {
    if (_closed) return;
    _translationInput=(relay:relay,localFile:localFile);
    _waitingTranslation?.complete(_translationInput);
    _waitingTranslation=null;
  }

  ({LocalPlaylist? relay,Uri? localFile})? _translationInput;
  Completer<({LocalPlaylist? relay,Uri? localFile})?>? _waitingTranslation;
  Future<({LocalPlaylist? relay,Uri? localFile})?> translationInput() {
    if (_closed || _translationInput!=null) return Future.value(_translationInput);
    return (_waitingTranslation??=Completer()).future;
  }
  Duration get translationPosition=>_owner?.state.position??Duration.zero;

  @override
  Future<void> open(Line line) async {
    _resetEstimate();
    if (line.fragmentsOnly) throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
    if (_closed) return;
    final api=player.platform;
    final sound=silentDisplay?null:line.audioFile;
    if (sound!=null && api is! NativePlayer) {
      throw const Failure(Problem.decoder,'当前播放器不支持独立音轨');
    }
    if (api is NativePlayer) {
      if (!standalone && !_output.videoDisabled) {
        final output=await controller.platform.future;
        if (_closed) return;
        if (Platform.isWindows && !line.audioOnly) {
          if ((output.id.value??-1)<0) {
            throw const Failure(Problem.decoder,'视频输出初始化失败',playbackCode:PlaybackCode.videoOutput);
          }
          _windowTexture=output.id;
          output.id.addListener(_watchWindowTexture);
        }
      }
      if (_closed) return;
      if (silentDisplay) {
        await api.setProperty('aid','no');
        if (_closed) return;
      }
      final audio = silentDisplay?'null':_output.ao;
      if (audio != null) await api.setProperty('ao',audio);
      // With WSLg's RDP sink, restarting a suspended Pulse stream can block
      // mpv's audio thread on resume. Keep this stream silent while paused.
      // Leave native desktops and explicit output driver choices untouched.
      if (audio==null && !_closed && _wslgPulse) {
        try { await api.setProperty('audio-stream-silence','yes'); } catch (_) {}
      }
      if (_closed) return;
      if (_output.hardware) await api.setProperty('hwdec-software-fallback','1');
      if (_output.enhance && !line.audioOnly && !_closed) {
        await api.setProperty('vf','d3d11vpp=scale=2:scaling-mode=nvidia');
      }
      if (standalone && !_closed) {
        await api.setProperty('hwdec',_output.hwdec);
        await _configureWindow(api);
        if (_closed) return;
        // media_kit starts with vid=no. A detached output has no controller.
        if (_output.canDetach && !line.audioOnly) await api.setProperty('vid','auto');
        if (!_closed) await api.setProperty('force-window','yes');
      }
      if (!_closed && !_nativeSubtitleVisible.value) {
        await api.setProperty('sub-visibility', 'no');
        await api.setProperty('secondary-sub-visibility', 'no');
      }
    }
    if (api is NativePlayer && !_closed) {
      if (_separateSound || sound!=null) {
        // mpv treats audio-files as a path list. Send the URL as a single
        // list element, including on Windows and when the URL has a colon.
        _clean=false;
        await api.setProperty('audio-files','');
        if (_closed) return;
        _separateSound=sound!=null;
        if (sound!=null) {
          await api.command(['change-list','audio-files','append',sound.toString()]);
          if (_closed) return;
        }
      }
      await _configureInput(api,line);
      if (_closed) return;
      final cache=_packets;
      if (cache!=null) {
        await cache.configure(api,_capacity);
      } else {
        await api.setProperty('cache-on-disk','no');
        _canResizeCache=true;
        await _configureCapacity(api);
      }
    }
    if (_closed) return;
    final proxy=settings?.route(RouteScope.video,line.uri);
    // Avoid retaining sources with per-room credentials or a proxy. A disk
    // rewind reader owns a separate native cleanup sequence.
    _clean=proxy==null && !_separateSound && !line.audioOnly && line.uri.scheme!='file' &&
        !line.headers.keys.any((key)=>!const {'accept','user-agent','referer','origin'}.contains(key.toLowerCase()));
    // media_kit enables experimental HLS subtitle demuxing. On Windows
    // FFmpeg 6 waits for EOF on rolling WebVTT, starving the video stream.
    // Replace just this option and keep the protocol whitelist intact.
    if (Platform.isWindows && api is NativePlayer &&
        _translationInput?.relay is DirectLivePlaylist &&
        RegExp(r'^n?6\.').hasMatch(await property('ffmpeg-version')) &&
        (await property('demuxer-lavf-o')).split(',').contains('strict=experimental')) {
      if (_closed) return;
      _clean=false; // Never reuse a customized player for another source.
      await api.command(['change-list','demuxer-lavf-o','append','strict=normal']);
    }
    if (proxy!=null) {
      final core=player.platform;
      if (core is! NativePlayer) throw const Failure(Problem.unsupported,'当前播放器不支持代理');
      await core.setProperty('http-proxy','http://'+proxy.authority);
    }
    if (_closed) return;
    _audio = line.audioOnly || _output.videoDisabled;
    _checkVoice=line.mayBeVoice && !_audio;
    _sourceVoice=false;
    // A late load must stay silent if its session was retired meanwhile.
    final start=line.carousel?.start;
    await player.open(Media(line.uri.toString(),httpHeaders:line.headers,start:start),play:false);
    if (_closed) return;
    await player.play();
    if (api is NativePlayer && !_closed) {
      _packets?.start(api,() {
        if (_closed) return;
        _faults.add(const Failure(Problem.unavailable,'磁盘缓存未能停止，已关闭本次播放。请关闭直播回退后重试'));
        unawaited(close());
      });
    }
  }

  @override
  Future<void> get rendered async {
    await _waitForOutput();
    if (_closed || _started) return;
    _started = true;
    if (!_audio) _presented.value=true;
    _buffering = player.stream.buffering.listen(_bufferState);
    _bufferState(player.state.buffering);
  }

  bool _checkVoice=false;
  @override
  bool get audioOnlyInput=>_audio && _checkVoice && _sourceVoice;
  bool _sourceVoice=false;

  /// Some live rooms carry either speech or video in the same container.
  /// Never treat a black frame, a slow renderer or a missing video decoder
  /// as proof of speech. Require a populated audio track and *no* video
  /// track, then confirm the media clock has advanced across two samples.
  Future<bool> _confirmVoice() async {
    Duration? first;
    while (!_closed) {
      if ((player.state.width??0)>1 && (player.state.height??0)>1) return false;
      final count=int.tryParse(await property('track-list/count'));
      if (_closed) return false;
      if (count!=null && count>0 && count<=32) {
        var audio=false,known=true;
        for (var i=0;i<count;i++) {
          final type=await property('track-list/$i/type');
          if (_closed || type=='video') return false;
          if (type=='audio') audio=true;
          if (type.isEmpty) known=false;
        }
        final position=player.state.position;
        if (audio && known && player.state.playing && position>Duration.zero &&
            (await property('audio-codec')).isNotEmpty) {
          if (first!=null && position-first>=const Duration(milliseconds:300)) {
            return !_closed && (player.state.width??0)<2 && (player.state.height??0)<2;
          }
          if (first==null || position<first) first=position;
        } else {
          first=null;
        }
      } else {
        first=null;
      }
      await Future<void>.delayed(const Duration(milliseconds:100));
    }
    return false;
  }

  Future<void> _waitForOutput() async {
    if (_checkVoice && await _confirmVoice()) {
      _sourceVoice=true;
      _audio=true;
      _clean=false;
      return;
    }
    if (_closed) throw const Failure(Problem.cancelled,'播放已结束');
    if (_audio) {
      while (!_closed) {
        if (player.state.playing &&
            player.state.position > Duration.zero &&
            (await property('audio-codec')).isNotEmpty)
          return;
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      throw const Failure(Problem.cancelled, '播放已结束');
    }
    if (_separateSound) {
      // The same first-frame deadline covers both tracks. A silent video
      // cannot win a race with the failure of its audio connection.
      while (!_closed && (await property('audio-codec')).isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds:80));
      }
      if (_closed) throw const Failure(Problem.cancelled,'播放已结束');
    }
    if (standalone) {
      // mpv owns this HWND/Wayland surface. No Flutter texture exists here.
      while (!_closed) {
        if (player.state.playing && player.state.position>Duration.zero &&
            (player.state.width??0)>1 && (player.state.height??0)>1 &&
            await property('vo-configured')=='yes' &&
            const {'gpu','gpu-next'}.contains(await property('current-vo'))) return;
        await Future<void>.delayed(const Duration(milliseconds:80));
      }
      throw const Failure(Problem.cancelled,'独立窗口已关闭');
    }
    await controller.waitUntilFirstFrameRendered;
    // Some native backends initially report the 1x1 texture as a frame.
    // Require a populated video plane and give the widget a paint pass.
    var polls = 0;
    while (!_closed) {
      if (kDebugMode && polls++ % 40 == 0)
        debugPrint(
          'Astra plane: vo=' +
              await property('current-vo') +
              ' configured=' +
              await property('vo-configured') +
              ' audio=' +
              await property('current-ao') +
              ' hw=' +
              await property('hwdec-current') +
              ' frames=' +
              await property('estimated-frame-number'),
        );
      final rect = controller.rect.value;
      if (rect != null &&
          rect.width > 1 &&
          rect.height > 1 &&
          (player.state.width ?? 0) > 1 &&
          (player.state.height ?? 0) > 1 &&
          player.state.position > Duration.zero &&
          (!_reused || (await property('vo-configured')=='yes' &&
              (int.tryParse(await property('video-params/w'))??0)>1)) &&
          (!Platform.isAndroid ||
              (await property('current-vo') == 'gpu' &&
                  await property('vo-configured') == 'yes'))) {
        await WidgetsBinding.instance.endOfFrame;
        if (!_closed) return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 35));
    }
    throw const Failure(Problem.cancelled, '播放已结束');
  }

  @override
  Future<bool> listenOnly(bool enabled) async {
    if (_closed) return false;
    if (_output.videoDisabled) return enabled;
    if (_audio == enabled) return true;
    if (!enabled && (_windowTexture?.value??0)<0) return false;
    if (enabled && (await property('audio-codec')).isEmpty) return false;
    if (_closed) return false;
    await player.setVideoTrack(enabled ? VideoTrack.no() : VideoTrack.auto());
    if (_closed) return false;
    _audio = enabled;
    _clean=false;
    if (!enabled && !_presented.value) _presented.value=true;
    return true;
  }

  Future<String> property(String key) async {
    final backend = player.platform;
    if (!_closed && backend is NativePlayer) {
      try {
        if (Platform.isLinux) {
          await backend.waitForPlayerInitialization;
          await backend.waitForVideoControllerInitializationIfAttached;
          if (_closed || backend.disposed || backend.ctx==nullptr) return '';
          // Linux builds can omit hwdec-interop and other optional fields.
          // media_kit 1.2.6 frees the key only when the lookup succeeds.
          // Release both allocations on every poll, even while unloading.
          final name=key.toNativeUtf8();
          try {
            final value=backend.mpv.mpv_get_property_string(backend.ctx,name.cast());
            if (value==nullptr) return '';
            try {
              return value.cast<Utf8>().toDartString();
            } finally {
              backend.mpv.mpv_free(value.cast());
            }
          } finally {
            malloc.free(name);
          }
        }
        return await backend.getProperty(key);
      } catch (_) {}
    }
    return '';
  }

  // Native error messages can contain signed URLs. Classify at the
  // boundary and never forward the raw text into diagnostics or the UI.
  static final _unsupported = RegExp(
    r'protocol (?:not found|is not on whitelist)|unsupported protocol|unknown protocol',
    caseSensitive: false,
  );
  static final _transport = RegExp(
    r'^(?:tcp|tls|https?):|connection (?:timed out|refused|reset)|network is unreachable|http error [45]\d\d'
    r'''|^failed to open\s+['"]?https?://''',
    caseSensitive: false,
  );

  @visibleForTesting
  static Failure classifyFailure(String error, {required bool started}) {
    if (_unsupported.hasMatch(error)) {
      return const Failure(Problem.unsupported,'当前播放内核未提供此协议');
    }
    if (_transport.hasMatch(error.trimLeft())) {
      return const Failure(Problem.transport,'播放连接失败，请检查网络或切换线路',
          playbackCode:PlaybackCode.transport);
    }
    return Failure(Problem.decoder,'解码器未能播放此线路，试试其他线路或关闭硬解',
        playbackCode:started?PlaybackCode.decoderRuntime:PlaybackCode.decoderInit);
  }

  @override
  Stream<Failure> get failures {
    if (!_closed) {
      _nativeErrors ??= player.stream.error.listen((error) {
        if(error.isNotEmpty && !_closed) {
          _faults.add(classifyFailure(error, started: _started));
        }
      });
    }
    return _faults.stream;
  }
  @override
  Future<void> pause(bool paused) async {
    if (_closed) return;
    if (_userPaused!=paused) _resetEstimate();
    _userPaused = paused;
    _bufferState(false);
    if (_openingArchive) return;
    await (paused ? player.pause() : player.play());
    if (!_closed && !paused) _bufferState(player.state.buffering);
  }
  @override
  Future<void> volume(double percent) async {
    if (!_closed) await player.setVolume(silentDisplay?0.0:percent.clamp(0,150).toDouble());
  }
  double? _trim=0;
  String? _gainProperty;

  // Some bundled libmpv builds predate volume-gain. Their fallback gain
  // also works in dB, independently of the volume fader, when tag-based
  // ReplayGain is off. Never override an existing ReplayGain configuration.
  Future<String?> _selectGainProperty(NativePlayer native) async {
    Future<String> read(String name) async {
      try { return await native.getProperty(name); } catch (_) { return ''; }
    }
    if (double.tryParse(await read('volume-gain'))?.isFinite==true) return 'volume-gain';
    if (await read('replaygain')=='no' &&
        double.tryParse(await read('replaygain-fallback'))==0) return 'replaygain-fallback';
    return null;
  }

  @override
  Future<bool> output(double percent,int decibels) async {
    if(_closed) return false;
    final value=decibels.clamp(-12,12);
    // Mute first. A simultaneous change of trim must never unmute a slot.
    if(percent==0) await volume(0);
    var accepted=value==_trim;
    final native=player.platform;
    if(!accepted && !_closed && native is NativePlayer) {
      try {
        final property=_gainProperty??=await _selectGainProperty(native);
        if (property!=null && !_closed) {
          // If readback fails after writing, neither assume zero nor reuse
          // this player for another room until a reset is confirmed.
          _trim=null;
          await native.setProperty(property,value.toString());
          _trim=double.tryParse(await native.getProperty(property));
          accepted=_trim==value;
        }
      } catch (_) {
        // Keep ordinary volume control available on unsupported outputs.
      }
    }
    if(!_closed && percent>0) await volume(percent);
    return accepted;
  }
  final ValueNotifier<bool> _nativeSubtitleVisible = ValueNotifier<bool>(true);
  final SubtitleCueEmitterFilter _subtitleFilter = SubtitleCueEmitterFilter();
  StreamController<SubtitleCueEvent>? _subtitleCueController;
  StreamController<List<SubtitleTrackInfo>>? _subtitleTrackController;
  StreamSubscription<Tracks>? _mpvTracksSub;
  StreamSubscription<String>? _mpvSelectionSub;
  StreamSubscription<List<String>>? _mpvSubtitleSub;
  StreamSubscription<SubtitleCueEvent>? _vodCueSub;
  StreamSubscription<List<SubtitleTrackInfo>>? _vodTracksSub;
  VodSubtitleTrackBridge? _vodSubtitles;
  TranslationEpoch _subtitleEpoch = const TranslationEpoch();
  int _subtitleEventSerial = 0;
  int _subtitleConsumerCount = 0;

  /// Current native / Flutter `SubtitleView` visibility flag (controlled via
  /// [setNativeSubtitleVisible] and [SubtitleRenderOwner] to prevent double-rendering).
  bool get nativeSubtitleVisible => _nativeSubtitleVisible.value;

  ValueListenable<bool> get nativeSubtitleVisibilityListenable =>
      _nativeSubtitleVisible;

  /// Updates the [TranslationEpoch] stamped onto emitted [SubtitleCueEvent]s
  /// and invalidates any in-flight async mpv property reads (P1-37, P1-38).
  void updateSubtitleEpoch(TranslationEpoch epoch) {
    _subtitleEpoch = epoch;
    _subtitleEventSerial++;
    _subtitleFilter.reset();
    _vodSubtitles?.updateSubtitleEpoch(epoch);
  }

  /// Attaches an optional VOD/external subtitle bridge so existing VOD cues are
  /// surfaced through this decoder's [SubtitleTrackSource] streams.
  void attachVodSubtitles(VodSubtitleTrackBridge? bridge) {
    if (_closed) return;
    if (identical(_vodSubtitles, bridge)) return;
    _vodCueSub?.cancel();
    _vodTracksSub?.cancel();
    _vodCueSub = null;
    _vodTracksSub = null;
    _vodSubtitles = bridge;
    if (bridge != null) {
      bridge.updateSubtitleEpoch(_subtitleEpoch);
      if (_subtitleConsumerCount > 0) {
        _bindVodStreams(bridge);
      }
      unawaited(_emitCurrentTracks());
    }
  }

  void _bindVodStreams(VodSubtitleTrackBridge bridge) {
    _vodCueSub?.cancel();
    _vodTracksSub?.cancel();
    _vodCueSub = bridge.subtitleCues.listen((cue) {
      if (_closed) return;
      _subtitleCueController?.add(cue);
    });
    _vodTracksSub = bridge.subtitleTracks.listen((_) {
      if (_closed) return;
      unawaited(_emitCurrentTracks());
    });
  }

  /// Reference-counted listener lifecycle (P2-18): attaches underlying mpv and
  /// VOD subscriptions on first consumer and detaches them when the last
  /// consumer leaves so translation OFF incurs 0 subtitle property reads.
  void _onSubtitleConsumerAdded() {
    if (_closed) return;
    _subtitleConsumerCount++;
    if (_subtitleConsumerCount == 1) {
      final owner = _owner;
      if (owner != null) {
        _attachPlayerSubtitleListeners(owner);
      }
      final vod = _vodSubtitles;
      if (vod != null) {
        _bindVodStreams(vod);
      }
    }
  }

  void _onSubtitleConsumerRemoved() {
    if (_subtitleConsumerCount > 0) {
      _subtitleConsumerCount--;
    }
    if (_subtitleConsumerCount == 0) {
      _detachUnderlyingSubtitleListeners();
    }
  }

  void _detachUnderlyingSubtitleListeners() {
    _subtitleEventSerial++;
    _mpvTracksSub?.cancel().ignore();
    _mpvSelectionSub?.cancel().ignore();
    _mpvSubtitleSub?.cancel().ignore();
    _vodCueSub?.cancel().ignore();
    _vodTracksSub?.cancel().ignore();
    _mpvTracksSub = null;
    _mpvSelectionSub = null;
    _mpvSubtitleSub = null;
    _vodCueSub = null;
    _vodTracksSub = null;
    _subtitleFilter.reset();
  }

  void _ensureSubtitleControllers() {
    if (_closed) return;
    _subtitleCueController ??= StreamController<SubtitleCueEvent>.broadcast(
      onListen: _onSubtitleConsumerAdded,
      onCancel: _onSubtitleConsumerRemoved,
    );
    _subtitleTrackController ??=
        StreamController<List<SubtitleTrackInfo>>.broadcast(
          onListen: _onSubtitleConsumerAdded,
          onCancel: _onSubtitleConsumerRemoved,
        );
  }

  void _attachPlayerSubtitleListeners(Player owner) {
    _mpvTracksSub?.cancel();
    _mpvSubtitleSub?.cancel();
    _mpvSelectionSub?.cancel();
    var selected = owner.state.track.subtitle.id;
    _mpvSelectionSub = owner.stream.track.map((track) => track.subtitle.id).listen((id) {
      if (_closed || !identical(owner, _owner) || selected == id) return;
      selected = id;
      _subtitleEventSerial++;
      _subtitleFilter.reset();
      unawaited(_emitCurrentTracks());
    });
    _mpvTracksSub = owner.stream.tracks.listen((_) {
      if (_closed) return;
      unawaited(_emitCurrentTracks());
    });
    _mpvSubtitleSub = owner.stream.subtitle.listen((lines) {
      if (_closed) return;
      unawaited(_handleMpvSubtitleLines(owner, lines));
    });
  }

  Future<void> _handleMpvSubtitleLines(Player owner, List<String> lines) async {
    if (_closed || !identical(_owner, owner) || _subtitleConsumerCount <= 0) {
      return;
    }
    // Capture serial, epoch, track, and position synchronously BEFORE awaiting
    // mpv properties so seek/track/newer-event races never combine stale text
    // with fresh timestamps or a newer epoch (P1-37).
    final serial = ++_subtitleEventSerial;
    final capturedEpoch = _subtitleEpoch;
    final selected = owner.state.track.subtitle;
    final trackId = selected.id.isNotEmpty ? selected.id : 'mpv-sub';
    final language = selected.language ?? '';
    final fallbackPositionUs = owner.state.position.inMicroseconds;

    final primary = lines.isNotEmpty ? lines.first.trim() : '';
    final secondary = lines.length > 1 ? lines[1].trim() : '';
    final text = primary.isNotEmpty ? primary : secondary;
    if (text.isEmpty) {
      _subtitleFilter.reset();
      final controller = _subtitleCueController;
      if (controller != null && !controller.isClosed && controller.hasListener) {
        controller.add(SubtitleCueEvent(
          trackId: trackId,
          text: '',
          startUs: MediaTimeUs(fallbackPositionUs),
          epoch: capturedEpoch,
          clearsScreen: true,
        ));
      }
      return;
    }

    final startSeconds = double.tryParse(await property('sub-start'));
    if (_closed ||
        !identical(_owner, owner) ||
        serial != _subtitleEventSerial ||
        capturedEpoch != _subtitleEpoch ||
        owner.state.track.subtitle.id != selected.id) {
      return;
    }
    final endSeconds = double.tryParse(await property('sub-end'));
    if (_closed ||
        !identical(_owner, owner) ||
        serial != _subtitleEventSerial ||
        capturedEpoch != _subtitleEpoch ||
        owner.state.track.subtitle.id != selected.id) {
      return;
    }

    final startUs =
        startSeconds != null && startSeconds.isFinite && startSeconds >= 0
        ? (startSeconds * 1000000).round()
        : fallbackPositionUs;
    final endUs =
        endSeconds != null &&
            endSeconds.isFinite &&
            endSeconds >= 0 &&
            (endSeconds * 1000000).round() > startUs
        ? (endSeconds * 1000000).round()
        : null;

    if (!_subtitleFilter.shouldEmit(
      trackId: trackId,
      text: text,
      startUs: startUs,
      endUs: endUs,
    )) {
      return;
    }

    final controller = _subtitleCueController;
    if (controller != null && !controller.isClosed) {
      controller.add(
        SubtitleCueEvent(
          trackId: trackId,
          text: text,
          startUs: MediaTimeUs(startUs),
          endUs: endUs != null ? MediaTimeUs(endUs) : null,
          hasMediaTiming: startSeconds != null && startSeconds.isFinite &&
              startSeconds >= 0 && endUs != null,
          epoch: capturedEpoch,
          isFinal: true,
          isFromVod: false,
          language: language,
        ),
      );
    }
  }

  Future<void> _emitCurrentTracks() async {
    final controller = _subtitleTrackController;
    if (_closed || controller == null || controller.isClosed) return;
    final tracks = await listSubtitleTracks();
    if (!_closed && !controller.isClosed) {
      controller.add(tracks);
    }
  }

  static SubtitleTrackInfo _mapMpvSubtitleTrack(
    SubtitleTrack track, {
    required String selectedId,
  }) {
    final codec = track.codec ?? '';
    final isImage =
        track.image == true ||
        const {
          'hdmv_pgs_subtitle',
          'dvd_subtitle',
          'dvb_subtitle',
          'pgssub',
          'vobsub',
        }.contains(codec.toLowerCase());
    return SubtitleTrackInfo(
      id: track.id,
      language: track.language ?? '',
      title: track.title ?? '',
      codec: codec,
      isExternal: track.uri || track.data,
      isImageBased: isImage,
      isSelected: track.id == selectedId,
      uri: track.uri ? Uri.tryParse(track.id) : null,
    );
  }

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async {
    if (_closed) return const [];
    final result = <SubtitleTrackInfo>[];
    final owner = _owner;
    if (owner != null) {
      final selectedId = owner.state.track.subtitle.id;
      for (final track in owner.state.tracks.subtitle) {
        if (track.id == 'auto' || track.id == 'no') continue;
        result.add(_mapMpvSubtitleTrack(track, selectedId: selectedId));
      }
    }
    final vod = _vodSubtitles;
    if (vod != null) {
      final existingIds = {for (final t in result) t.id};
      for (final track in await vod.listSubtitleTracks()) {
        if (existingIds.add(track.id)) {
          result.add(track);
        }
      }
    }
    return List.unmodifiable(result);
  }

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async {
    if (_closed) return false;
    _subtitleFilter.reset();

    final vod = _vodSubtitles;
    if (vod != null &&
        trackId != null &&
        trackId != 'auto' &&
        trackId != 'no') {
      final vodTracks = await vod.listSubtitleTracks();
      if (vodTracks.any((t) => t.id == trackId)) {
        final ok = await vod.selectSubtitleTrack(trackId);
        await _emitCurrentTracks();
        return ok;
      }
    }

    final owner = _owner;
    if (owner == null) {
      if (vod != null) return vod.selectSubtitleTrack(trackId);
      return false;
    }

    if (trackId == null || trackId.isEmpty || trackId == 'no') {
      await owner.setSubtitleTrack(SubtitleTrack.no());
      await vod?.selectSubtitleTrack(null);
      await _emitCurrentTracks();
      return !_closed;
    }
    if (trackId == 'auto') {
      await owner.setSubtitleTrack(SubtitleTrack.auto());
      await _emitCurrentTracks();
      return !_closed;
    }

    SubtitleTrack? match;
    for (final track in owner.state.tracks.subtitle) {
      if (track.id == trackId) {
        match = track;
        break;
      }
    }
    if (match == null) {
      final parsed = Uri.tryParse(trackId);
      if (parsed != null &&
          const {'http', 'https', 'file'}.contains(parsed.scheme)) {
        match = SubtitleTrack.uri(trackId);
      } else {
        return false;
      }
    }
    await owner.setSubtitleTrack(match);
    await _emitCurrentTracks();
    return !_closed;
  }

  /// Suppresses or restores native libmpv & Flutter `SubtitleView` rendering
  /// while keeping the selected subtitle track active so `sub-text`/`sub-start`/
  /// `sub-end` continue streaming to the translation pipeline (R4 zero double-draw).
  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    if (_closed) return false;
    _nativeSubtitleVisible.value = visible;
    await _vodSubtitles?.setNativeSubtitleVisible(visible);
    final owner = _owner;
    if (owner != null) {
      final native = owner.platform;
      if (native is NativePlayer) {
        try {
          // Never close the subtitle track (`sid`) here: keep `sub-text` live.
          final mpvVisible = visible && standalone ? 'yes' : 'no';
          await native.setProperty('sub-visibility', mpvVisible);
          await native.setProperty('secondary-sub-visibility', mpvVisible);
        } catch (_) {
          return false;
        }
      }
    }
    return !_closed;
  }

  @override
  Stream<SubtitleCueEvent> get subtitleCues {
    if (_closed) return const Stream<SubtitleCueEvent>.empty();
    _ensureSubtitleControllers();
    return _subtitleCueController!.stream;
  }

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks {
    if (_closed) return const Stream<List<SubtitleTrackInfo>>.empty();
    _ensureSubtitleControllers();
    return _subtitleTrackController!.stream;
  }

  _WindowBudget? _viewport;
  Widget display({BoxFit fit = BoxFit.contain,bool wall=false}) {
    if (_closed) return const SizedBox.expand();
    if (_output.videoDisabled) {
      return const Center(child:Icon(Icons.volume_up_outlined,color:Color(0xffccd6ec),size:48));
    }
    if (standalone) return const SizedBox.expand();
    Widget view = ValueListenableBuilder<bool>(
      valueListenable: _nativeSubtitleVisible,
      builder: (_, showNativeSubtitles, __) => Video(
        key: ObjectKey(this),
        controller: controller,
        controls: NoVideoControls,
        fit: fit,
        subtitleViewConfiguration: SubtitleViewConfiguration(
          visible: showNativeSubtitles,
        ),
        pauseUponEnteringBackgroundMode: false,
        resumeUponEnteringForegroundMode: false,
      ),
    );
    if (wall && Platform.isWindows) {
      view=_WindowTile(key:ObjectKey(this),target:_viewport??=_WindowBudget(this),fit:fit,child:view);
    }
    if (_picture) {
      // Keep the normal video and gestures on top. The AVKit source layer
      // follows this surface through orientation and full-screen changes.
      return ValueListenableBuilder<int?>(valueListenable:controller.id,child:view,
        builder:(_,texture,child)=>Stack(fit:StackFit.expand,children:[
          if (texture!=null && texture>=0)
            IgnorePointer(child:ExcludeSemantics(child:UiKitView(
              key:ValueKey<int>(texture),viewType:'astra/picture',
              creationParams:<String,int>{'texture':texture},
              creationParamsCodec:const StandardMessageCodec(),
              layoutDirection:TextDirection.ltr,
            ))),
          child!,
        ]));
    }
    if (!_reused) return view;
    // A controller's first-frame future belongs to its first file. Keep the
    // texture covered until the new file has produced picture and progress.
    return ValueListenableBuilder(valueListenable:_presented,child:view,
      builder:(_,visible,child)=>Stack(fit:StackFit.expand,children:[
        child!,if (!visible) const ColoredBox(color:Color(0xff000000)),
      ]));
  }
  @override
  Future<void> close()=>_retire(false);
  @override
  Future<void> retireForReuse()=>_retire(true);

  Future<void> _retire(bool keep) async {
    if (_closed) return;
    _closed = true;
    _waitingTranslation?.complete(null);
    _waitingTranslation=null;
    _translationInput=null;
    onWindowDismissed=null;
    _windowTexture?.removeListener(_watchWindowTexture);
    _windowTexture=null;
    _viewport?.close(reusable:keep);
    _stall?.cancel();
    _buffering?.cancel().ignore();
    _subtitleConsumerCount = 0;
    _detachUnderlyingSubtitleListeners();
    if (_subtitleCueController != null) {
      unawaited(_subtitleCueController!.close());
    }
    if (_subtitleTrackController != null) {
      unawaited(_subtitleTrackController!.close());
    }
    _packets?.dispose();
    _nativeErrors?.cancel().ignore();
    unawaited(_faults.close());
    _presented.dispose();
    _nativeSubtitleVisible.dispose();
    final owner=_owner;
    if (owner==null) return;
    if (keep && !_picture && _ticket==_generation && _started && _clean && !_snapshotting &&
        !standalone && !_audio && _packets==null && !_output.enhance && _trim==0) {
      try {
        await owner.stop();
        final core=owner.platform;
        if (core is NativePlayer) {
          await core.setProperty('http-header-fields','');
          await core.setProperty('sub-visibility', 'no');
          await core.setProperty('secondary-sub-visibility', 'no');
          await owner.setRate(1);
          await owner.setVolume(silentDisplay?0:100);
          if (_ticket==_generation && _idle==null && !owner.state.playing &&
              owner.state.playlist.medias.isEmpty) {
            _idle=_IdleMpv(owner,controller,_config);
            _expiry=Timer(const Duration(seconds:45),discardStandby);
            return;
          }
        }
      } catch (_) {
        // Only a completely stopped and cleared player is eligible.
      }
    }
    final backend=owner.platform;
    if (standalone && backend is NativePlayer) {
      // media_kit stops playback immediately but defers mpv destruction.
      // Let the stop close the surface instead of keeping a black window.
      try { await backend.setProperty('force-window','no'); } catch (_) {}
    }
    await owner.dispose();
  }
}
