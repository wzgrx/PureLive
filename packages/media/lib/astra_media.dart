import 'dart:async';
import 'dart:typed_data';
import 'dart:io';
import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as libmpv;

import 'package:flutter/foundation.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
part 'cache_reader.dart';

class MpvDecoder implements Decoder, ConfiguredDecoder, Timeline, MediaCompletion, VideoGeometry, VideoFrameReader, InputMeter, LiveBuffer, MediaMetrics, AudioTrim, ListeningOutput {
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
  Future<bool> moveBehind(Duration behind) async {
    final range=await readWindow();
    if (_closed || range==null || behind.isNegative || behind>range.span) return false;
    final target=range.edge-(behind==Duration.zero?const Duration(milliseconds:750):behind);
    await player.seek(target);
    return !_closed;
  }
  final _faults=StreamController<Failure>.broadcast();
  StreamSubscription<String>? _nativeErrors;
  StreamSubscription<bool>? _buffering;
  Timer? _stall;
  bool _userPaused = false;
  bool _started = false;

  void _bufferState(bool buffering) {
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
      _faults.add(const Failure(Problem.transport,'长时间没有收到播放数据，请重试或切换线路'));
    });
  }

  @override
  Future<double?> inputRate() async {
    final value=double.tryParse(await property('cache-speed'));
    return value!=null && value.isFinite && value>=0?value:null;
  }
  @override
  Future<VideoMetrics?> metrics() async {
    if(_closed || player.platform is! NativePlayer) return null;
    final fields=<String,String>{};
    for(final key in const [
      'current-vo','hwdec-current','video-codec','video-format','container-fps','estimated-vf-fps',
      'audio-codec-name','audio-params/samplerate','audio-params/channel-count',
      'frame-drop-count','decoder-frame-drop-count','estimated-frame-number','demuxer-cache-duration',
      'cache-speed',
    ]) {
      final value=await property(key);
      if(_closed) return null;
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
    final fps=decimal('container-fps');
    return VideoMetrics(engine:standalone?'mpv · 独立窗口':'mpv · media_kit',
      requested:_output.hwdec,decoder:fields['video-codec'],codec:fields['video-format'],hardware:fields['hwdec-current'],
      output:fields['current-vo'],width:player.state.width,height:player.state.height,
      rate:fps!=null && fps>0?fps:decimal('estimated-vf-fps'),
      audio:fields['audio-codec-name'],sampleRate:integer('audio-params/samplerate'),
      channels:integer('audio-params/channel-count'),dropped:integer('frame-drop-count')??
        integer('decoder-frame-drop-count'),decoded:integer('estimated-frame-number'),
      estimated:true,buffered:decimal('demuxer-cache-duration'),bytesPerSecond:decimal('cache-speed'));
  }

  bool _snapshotting=false;
  @override
  Future<Uint8List?> frame() async {
    if (_snapshotting || _closed || _audio) return null;
    _snapshotting=true;
    try {
      final data=await player.screenshot(format:'image/png',includeLibassSubtitles:false);
      if (_closed) return null;
      return data;
    } finally { _snapshotting=false; }
  }
  @override
  void Function() watchSize(void Function(int width,int height) changed) {
    if (standalone) return () {};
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
  Future<void> seek(Duration target) => player.seek(target);
  @override
  Future<void> rate(double value) => player.setRate(value.clamp(.25, 4));
  static void initialize() => MediaKit.ensureInitialized();

  final Library? settings;
  final bool standalone,hardware;
  late final _output = PlaybackOutput(Platform.operatingSystem,settings,
      allowHardware:hardware,detached:standalone);
  @override
  bool get requestedHardware => _output.hardware;
  MpvDecoder({this.hardware=true,this.settings,this.standalone=false}) {
    if (standalone) return;
    final owner = player;
    try {
      controller = VideoController(
        owner,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: _output.gpuTexture,
          hwdec: _output.hwdec,
        ),
      );
      // Creation completes asynchronously. Attach a handler immediately,
      // before an awaited volume command has a chance to delay open().
      controller.platform.future.ignore();
    } catch (_) {
      Future<void>.sync(owner.dispose).ignore();
      rethrow;
    }
  }
  late final Player player = Player(
    configuration: PlayerConfiguration(
      title:'PureLive Astra',vo:standalone ? _output.vo : 'null',
      protocolWhitelist: const [
        'udp',
        'rtp',
        'tcp',
        'tls',
        'file',
        'http',
        'https',
        'crypto',
        'rtsp',
        'rtmp',
        'rtmps',
      ],
    ),
  );
  late final VideoController controller;
  bool _closed = false;
  bool _audio = false;
  @override
  Future<void> open(Line line) async {
    if (_closed) return;
    final api=player.platform;
    if (api is NativePlayer) {
      if (!standalone) await controller.platform.future;
      if (_closed) return;
      final audio = _output.ao;
      if (audio != null) await api.setProperty('ao',audio);
      if (_closed) return;
      if (_output.hardware) await api.setProperty('hwdec-software-fallback','1');
      if (_output.enhance && !line.audioOnly && !_closed) {
        await api.setProperty('vf','d3d11vpp=scale=2:scaling-mode=nvidia');
      }
      if (standalone && !_closed) {
        await api.setProperty('hwdec',_output.hwdec);
        await api.setProperty('force-window','yes');
        await api.setProperty('input-default-bindings','yes');
        await api.setProperty('input-vo-keyboard','yes');
      }
    }
    if (api is NativePlayer && !_closed) {
      final cache=_packets;
      if (cache!=null) {
        await cache.configure(api);
      } else {
        await api.setProperty('cache-on-disk','no');
      }
    }
    if (_closed) return;
    final proxy=settings?.route(RouteScope.video,line.uri);
    if (proxy!=null) {
      final core=player.platform;
      if (core is! NativePlayer) throw const Failure(Problem.unsupported,'当前播放器不支持代理');
      await core.setProperty('http-proxy','http://'+proxy.authority);
    }
    if (_closed) return;
    _audio = line.audioOnly;
    // A late load must stay silent if its session was retired meanwhile.
    await player.open(Media(line.uri.toString(),httpHeaders:line.headers),play:false);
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
    _buffering = player.stream.buffering.listen(_bufferState);
    _bufferState(player.state.buffering);
  }

  Future<void> _waitForOutput() async {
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
    if (_audio == enabled) return true;
    if (enabled && (await property('audio-codec')).isEmpty) return false;
    if (_closed) return false;
    await player.setVideoTrack(enabled ? VideoTrack.no() : VideoTrack.auto());
    if (_closed) return false;
    _audio = enabled;
    return true;
  }

  Future<String> property(String key) async {
    final backend = player.platform;
    if (!_closed && backend is NativePlayer) {
      try {
        return await backend.getProperty(key);
      } catch (_) {}
    }
    return '';
  }

  @override
  Stream<Failure> get failures {
    if (!_closed) {
      _nativeErrors ??= player.stream.error.listen((error) {
        if(error.isNotEmpty && !_closed) {
          final network = RegExp(r'^(?:tcp|tls|http|https):|connection (?:timed out|refused|reset)|network is unreachable|http error [45]\d\d',
              caseSensitive:false).hasMatch(error);
          _faults.add(network
              ? const Failure(Problem.transport,'播放连接失败，请检查网络或切换线路')
              : const Failure(Problem.decoder,'解码器未能播放此线路，试试其他线路或关闭硬解'));
        }
      });
    }
    return _faults.stream;
  }
  @override
  Future<void> pause(bool paused) async {
    if (_closed) return;
    _userPaused = paused;
    _bufferState(false);
    await (paused ? player.pause() : player.play());
    if (!_closed && !paused) _bufferState(player.state.buffering);
  }
  @override
  Future<void> volume(double percent) =>
      player.setVolume(percent.clamp(0, 150).toDouble());
  int _trim=0;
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
        await native.setProperty('volume-gain',value.toString());
        final actual=double.tryParse(await native.getProperty('volume-gain'));
        if(actual!=null && actual.isFinite) {
          _trim=actual.round();
          accepted=_trim==value;
        }
      } catch (_) {
        // Older libmpv versions may have no volume-gain option.
      }
    }
    if(!_closed && percent>0) await volume(percent);
    return accepted;
  }
  Widget display({BoxFit fit = BoxFit.contain}) => standalone
      ? const Center(child:Text('画面正在独立 mpv 窗口播放',textAlign:TextAlign.center,
          style:TextStyle(color:Color(0xffccd6ec),fontSize:16)))
      : Video(
    key: ObjectKey(controller),
    controller: controller,
    controls: NoVideoControls,
    fit: fit,
    pauseUponEnteringBackgroundMode: false,
    resumeUponEnteringForegroundMode: false,
  );
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _stall?.cancel();
    _buffering?.cancel().ignore();
    _packets?.dispose();
    _nativeErrors?.cancel().ignore();
    unawaited(_faults.close());
    await player.dispose();
  }
}
