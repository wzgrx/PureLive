import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/widgets.dart';

part 'android_subtitles.dart';

/// Each decoder owns a texture. Android is authoritative for readiness:
/// allocation, stream metadata and audio progress do not count as video.
final class AndroidDecoder with _AndroidSubtitles implements SubtitleDecoderBridge, PlaybackDiagnosticSource, DetectedVoiceInput, CellAwareDecoder, StandbyOutput, VideoSurfaceIdentity, ConfiguredDecoder, ArchiveDecoder, ReplayFrameMonitor, MediaCompletion, VideoGeometry, DirectVideoOutput, PreviewFrameReader, InputMeter, ClockedLiveBuffer, LiveWindowRecovery, FrameRateUpdates, AudioTrim, ListeningOutput, AudioFocusOutput {
  bool _focus = false;
  bool _watchReplayFrames=false;
  @override
  void watchReplayFrames()=>_watchReplayFrames=true;
  bool _reusable=false;
  static void discardStandby()=>_port.invokeMethod<void>('discardStandby',<String,Object?>{}).ignore();
  @override
  void allowReuse()=>_reusable=true;
  @override
  Future<void> retireForReuse()=>_release(keep:_reusable);
  void Function()? _onInterruption;
  @override
  void singleSession({required bool allowMixing,required void Function() interrupted}) {
    _focus=!allowMixing;
    _onInterruption=interrupted;
  }

  @override
  Future<VideoMetrics?> metrics() async {
    final current=_texture;
    if(_closed || current==null) return null;
    final raw=await _port.invokeMapMethod<String,dynamic>('metrics',{'id':current});
    if(raw==null || _closed || current!=_texture) return null;
    int? count(String key) => switch(raw[key]) {int n when n>=0=>n,_=>null};
    double? rate(String key) => switch(raw[key]) {num n when n.isFinite && n>=0=>n.toDouble(),_=>null};
    final clock=count('renderClock'),epoch=count('renderEpoch'),rendered=count('rendered');
    final speed=rate('playbackRate'),dropped=count('dropped');
    return VideoMetrics(engine:'Android · Media3',requested:_output.hwdec,hardware:raw['hardware'] as String?,output:raw['output'] as String?,
      width:count('width'),height:count('height'),codec:raw['codec'] as String?,
      decoder:raw['decoder'] as String?,rate:VideoMetrics.validRate(rate('fps')),audio:raw['audio'] as String?,
      sampleRate:count('hz'),channels:count('channels'),decoded:count('decoded'),
      dropped:dropped,buffered:rate('buffer'),bytesPerSecond:rate('input'),
      mediaPositionMs:count('mediaPositionMs'),
      frames:clock!=null && epoch!=null && rendered!=null && dropped!=null && speed!=null && speed>0
          ?(clock:clock,epoch:epoch,rendered:rendered,dropped:dropped,speed:speed):null);
  }

  final _videoRates=StreamController<double?>.broadcast();
  @override Stream<double?> get videoRates=>_videoRates.stream;
  final _liveResets=StreamController<void>.broadcast();
  @override Stream<void> get liveWindowResets=>_liveResets.stream;
  bool _rewind=false;
  int _liveEpoch=0;
  @override
  void enableRewind(int mebibytes) { _rewind=true; }

  @override
  Future<LiveWindow?> readWindow() async {
    final texture=_texture;
    if (!_rewind || _closed || texture==null) return null;
    try {
      final revision=_liveEpoch;
      final times=await _port.invokeListMethod<int>('liveWindow',{'id':texture,'epoch':revision});
      if(_closed || revision!=_liveEpoch || texture!=_texture || times==null || (times.length!=3 && times.length!=4)) return null;
      final window=LiveWindow(Duration(milliseconds:times[0]),Duration(milliseconds:times[1]),
          Duration(milliseconds:times[2]),
          mediaTime:times.length==4 ? Duration(milliseconds:times[3]) : null);
      return window.valid?window:null;
    } catch (_) { return null; }
  }

  @override
  Future<bool> moveBehind(Duration behind)=>_jump(behind,null);
  @override
  Future<bool> moveToClock(Duration mediaTime)=>_jump(Duration.zero,mediaTime);

  Future<bool> _jump(Duration behind,Duration? clock) async {
    final texture=_texture;
    if (!_rewind || _closed || texture==null || behind.isNegative) return false;
    try {
      final revision=_liveEpoch;
      final ok=await _port.invokeMethod<bool>('behind',{
        'id':texture,'epoch':revision,'ms':behind.inMilliseconds,
        if(clock!=null) 'mediaMs':clock.inMilliseconds,
      });
      return ok==true && !_closed && revision==_liveEpoch && texture==_texture;
    } catch (_) { return false; }
  }

  @override
  Future<double?> inputRate() async {
    if(_closed || _texture==null) return null;
    try {
      return await _port.invokeMethod<double>('input',{'id':_texture});
    } on PlatformException {return null;}
  }
  @override
  Future<Uint8List?> frame({int? maxEdge}) async {
    final id=_texture;
    if (_closed || id==null || !_ready.isCompleted || _size.value.isEmpty) return null;
    final bytes=await _port.invokeMethod<Uint8List>('frame',{
      'id':id,if (maxEdge!=null && maxEdge>0) 'maxEdge':maxEdge,
    });
    return !_closed && _texture==id?bytes:null;
  }

  final _direct = ValueNotifier<int?>(null);
  bool _preferSurface = false;
  @override
  void preferSurface(bool enabled) {
    if (_texture == null && !_closed) _preferSurface = enabled && hardware;
  }
  Future<void>? _switchingToTexture;

  Future<void> _bindTexture(int id) async {
    await _port.invokeMethod<void>('texture',{'id':id});
    if (!_closed && _direct.value==id) _direct.value=null;
  }

  @override
  Future<void> useTexture() async {
    _preferSurface=false;
    if (_closed) return;
    // A transform can be requested between create() and its platform reply.
    // In that interval _direct has not been published yet. The opening path
    // observes the new preference and shares this same transition.
    final pending=_creation;
    if (_texture==null && pending!=null) await pending;
    if (_closed) return;
    final id=_direct.value;
    if (id==null) return;
    await (_switchingToTexture??=_bindTexture(id).whenComplete(() { _switchingToTexture=null; }));
  }
  Future<void> _fit(int output,BoxFit value) async {
    if (_closed || _direct.value != output) return;
    try {
      await _port.invokeMethod<void>('fit',{'id':output,'fit':value.name});
    } on PlatformException {
      if (!_closed) await useTexture();
    }
  }
  @override
  void Function() watchSize(void Function(int width,int height) changed) {
    final value = _geometry;
    void update() {
      if (_closed) return;
      final size = value.value;
      if (!size.isEmpty) changed(size.width.round(),size.height.round());
    }
    value.addListener(update);
    update();
    return () => value.removeListener(update);
  }
  final _done = StreamController<void>.broadcast();
  @override
  Stream<void> get completed => _done.stream;
  @override
  Future<({Duration position, Duration length})> readPosition() async {
    if (_closed || _texture == null)
      return (position: Duration.zero, length: Duration.zero);
    final pair = await _port.invokeListMethod<int>('position', {
      'id': _texture,
    });
    return (
      position: Duration(milliseconds: pair?.first ?? 0),
      length: Duration(milliseconds: pair?.last ?? 0),
    );
  }

  @override
  Future<void> enterArchive(ArchiveSlice slice) async {
    final id=_texture;
    if (_closed || id==null) throw const Failure(Problem.cancelled,'回放已结束');
    await _port.invokeMethod<void>('archiveWindow',{
      'id':id,'uri':slice.entry.toString(),'ms':slice.start.inMilliseconds,
    });
  }

  @override
  Future<void> seek(Duration target) async {
    if (!_closed && _texture != null)
      await _port.invokeMethod<void>('seek', {
        'id': _texture,
        'ms': target.inMilliseconds,
      });
  }

  @override
  Future<void> rate(double value) async {
    if (!_closed && _texture != null)
      await _port.invokeMethod<void>('rate', {
        'id': _texture,
        'speed': value.clamp(.25, 4),
      });
  }

  final int? memoryMiB;
  int _cells=0;
  PlaybackCapacity get _capacity=>PlaybackCapacity.select(memoryMiB,_cells);

  @override
  void playbackCells(int cells) {
    if (_closed || _cells==cells) return;
    _cells=cells;
    final texture=_texture;
    if (texture!=null) _resizeCache(texture);
  }

  void _resizeCache(int texture) {
    _port.invokeMethod<void>('bufferLimit',{
      'id':texture,'forwardBytes':_capacity.forwardBytes,'cells':_cells,
    }).ignore();
  }

  AndroidDecoder({required bool hardware,this.settings,this.memoryMiB}) :
      _output = PlaybackOutput('android',settings,allowHardware:hardware);
  final PlaybackOutput _output;
  bool get hardware => _output.hardware;
  @override
  bool get requestedHardware => hardware;
  final Library? settings;
  static const _port = MethodChannel('astra/media');
  static final _sessions = <int, AndroidDecoder>{};
  static void initialize() {
    _port.setMethodCallHandler((call) async {
      final data = call.arguments as Map;
      final instance = _sessions[data['id']];
      if (instance == null || instance._closed) return;
      if (call.method=='subtitleFrame') {
        instance._receiveSubtitle(data);
        return;
      }
      if (call.method=='frameRate') {
        final milli=data['code'];
        if (milli is int && instance._texture==data['id']) {
          instance._videoRates.add(VideoMetrics.validRate(milli/1000));
        }
        return;
      }
      final w = data['width'] as int, h = data['height'] as int;
      if (call.method == 'surfaceLost' || call.method == 'textureFallback') {
        instance._lastDimensions=null;
        instance._size.value = Size.zero;
        if (call.method == 'textureFallback') instance._direct.value = null;
      }
      // Size metadata arrives before a valid first buffer on some codecs.
      if ((call.method=='rendered' || call.method=='overlayGeometry') && w>1 && h>1) {
        // Report display dimensions to layout and PiP. The native surface
        // and decoder metrics keep the actual buffer dimensions.
        instance._lastDimensions=(w,h);
        final aspect=data['aspect'];
        final displayWidth=aspect is num && aspect.isFinite && aspect>0?aspect.toDouble()*h:w.toDouble();
        final size=Size(displayWidth,h.toDouble());
        if (call.method=='rendered') instance._size.value=size;
        if (!instance._closed) instance._geometry.value=size;
      }
      if (call.method == 'rendered' && !instance._ready.isCompleted) {
        instance._voice=data['voice']==true;
        instance._ready.complete();
      }
      if (call.method == 'liveWindowReset' && instance._rewind && instance._texture==data['id']) {
        final revision=data['code'];
        if (revision is int && revision>instance._liveEpoch) {
          instance._liveEpoch=revision;
          instance._liveResets.add(null);
        }
      }
      if (call.method == 'interrupted') instance._onInterruption?.call();
      if (call.method == 'completed') instance._done.add(null);
      if (call.method == 'failure') {
        final code = data['code'] as int;
        final phase=PlaybackCode.values.where((item)=>item.name==data['fault']).firstOrNull;
        // Expired HLS segments are a source problem even though Media3's
        // behind-live-window code is outside the 2xxx transport range.
        final kind=phase==PlaybackCode.liveWindow || (code>=2000 && code<3000)
            ?Problem.transport:Problem.decoder;
        instance._faultOutput=data['overlay']==true?ReportedOutput.media3Overlay:
            data['direct']==true?ReportedOutput.media3Surface:ReportedOutput.media3Texture;
        if (data['audioOnly'] is bool) instance._listening=data['audioOnly']==true;
        instance._failed.add(Failure(kind, '播放失败（$code），请重试或切换线路',
            playbackCode:phase??PlaybackCode.native));
      }
    });
  }

  int? _texture;
  Future<int?>? _creation;
  Future<void>? _retiring;
  @override int? get outputId=>_closed?null:_texture;
  bool _closed = false;
  final _ready = Completer<void>();
  bool _voice=false,_listening=false;
  ReportedOutput? _faultOutput;
  (int,int)? _lastDimensions;
  @override
  DecoderSummary get decoderSummary {
    final shape=_lastDimensions;
    final mode=_texture==null?ReportedOutput.unknown:
        _direct.value!=null?ReportedOutput.media3Surface:ReportedOutput.media3Texture;
    return (output:_faultOutput??mode,audioOnly:_listening || _voice,
        width:shape?.$1,height:shape?.$2);
  }
  @override
  bool get audioOnlyInput=>_voice;
  // While Android owns the output, geometry can change without a Flutter
  // frame. A size update alone must never make the old texture visible.
  final _geometry = ValueNotifier<Size>(Size.zero);
  final _size = ValueNotifier<Size>(Size.zero);
  final _failed = StreamController<Failure>.broadcast();
  @override
  Future<void> get rendered => _ready.future;
  @override
  Stream<Failure> get failures => _failed.stream;

  @override
  Future<void> open(Line line) async {
    if (_closed) return;
    if (_creation!=null) throw StateError('Android output already requested');
    if (line.fragmentsOnly) throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
    _listening=line.audioOnly;
    final direct = _preferSurface && hardware && !line.audioOnly && !line.mayBeVoice;
    final proxy=settings?.route(RouteScope.video,line.uri);
    final cells=_cells;
    final pending = _creation = _port.invokeMethod<int>('create', {'hardware':hardware,'direct':direct,
        'forwardBytes':_capacity.forwardBytes,'cells':cells,
        'compatible':_output.useSurface,'standby':_reusable,
        if (proxy!=null) ...{'proxyHost':proxy.host,'proxyPort':proxy.port}});
    final id = await pending;
    // The retiring owner alone returns a late texture. Its close future
    // remains part of the mixer's output budget until Android confirms it.
    if (_closed) return;
    if (id == null) throw const Failure(Problem.decoder, '输出表面创建失败',playbackCode:PlaybackCode.videoOutput);
    _texture = id;
    _sessions[id] = this;
    if (_cells!=cells) _resizeCache(id);
    if (direct) {
      _direct.value=id;
      if (!_preferSurface) await useTexture();
      if (_closed) return;
    }
    if (_volume!=100 || _trim!=0) await output(_volume,_trim);
    if (_closed) return;
    await _port.invokeMethod<void>('open', {
      'id': id,
      'direct':_direct.value==id,
      'uri': line.uri.toString(),
      if (line.audioFile case final audio?) 'audioFile':audio.toString(),
      'headers': line.headers,
      'audioOnly': line.audioOnly,
      if (line.mayBeVoice) 'detectVoice':true,
      // Wall cells share one Android focus request, even in a one-cell layout.
      'single':_onInterruption!=null && _cells==0,
      'wall':_onInterruption!=null && _cells>0,
      'focus':_focus,
      'hls':line.isLivePlaylist,
      if (_watchReplayFrames && !line.audioOnly) 'watchReplayFrames':true,
      if (line.carousel case final slot?) 'broadcastStartMs':slot.start.inMilliseconds,
    });
  }

  @override
  Future<bool> listenOnly(bool enabled) async {
    final id = _texture;
    if (_closed || id == null) return false;
    final changed=await _port.invokeMethod<bool>('listenOnly',{'id':id,'enabled':enabled}) ?? false;
    if (changed && !_closed && _texture==id && _faultOutput==null) _listening=enabled;
    return changed;
  }

  @override
  Future<void> pause(bool paused) =>
      _port.invokeMethod<void>('pause', {'id': _texture, 'paused': paused});
  double _volume = 100;
  int _trim=0;
  @override
  Future<void> volume(double percent) async {
    await output(percent,0);
  }
  @override
  Future<bool> output(double percent,int decibels) async {
    _volume=percent.clamp(0,100).toDouble();
    _trim=decibels.clamp(-12,12);
    if (_texture==null || _closed) return !_closed;
    return await _port.invokeMethod<bool>('volume',{
      'id':_texture,'value':_volume,'trim':_trim,
    })??false;
  }

  @override
  Future<void> close()=>_release(keep:false);
  Future<void> _release({required bool keep}) => _retiring??=_finishRelease(keep);
  Future<void> _finishRelease(bool keep) async {
    _closeSubtitles();
    _closed = true;
    _onInterruption=null;
    final id = _texture;
    if (id != null) _sessions.remove(id);
    if (!_ready.isCompleted) _ready.complete();
    // A paused Dart subscriber must not keep the native player alive.
    unawaited(_videoRates.close());
    unawaited(_liveResets.close());
    unawaited(_done.close());
    unawaited(_failed.close());
    try {
      var output = id;
      if (output == null && _creation != null) {
        try {
          output = await _creation;
        } catch (_) {
          // A rejected create has no output ID. The original open reports it.
          return;
        }
      }
      if (output != null) {
        await _port.invokeMethod<void>('close', {'id':output,'standby':keep && id!=null});
      }
    } finally {
      _geometry.dispose();
      _size.dispose();
      _direct.dispose();
    }
  }

  Widget display({BoxFit fit = BoxFit.contain}) => ValueListenableBuilder<int?>(
    key:ObjectKey(this),
    valueListenable:_direct,
    builder:(_,id,_) => id == null || _closed ? _textureWidget(fit) :
        _DirectDisplay(key:ValueKey(id),id:id,decoder:this,fit:fit),
  );

  Widget _textureWidget(BoxFit fit) => ValueListenableBuilder(
    valueListenable: _size,
    builder: (_, size, child) {
      if (_texture == null || size.isEmpty || _closed)
        return const SizedBox.expand();
      return ClipRect(
        child: FittedBox(
          fit: fit,
          child: SizedBox.fromSize(
            size: size,
            child: Texture(textureId: _texture!),
          ),
        ),
      );
    },
  );
}

/// Force hybrid composition so a real SurfaceView reaches the compositor.
/// The Flutter player retains D-pad focus, gestures, chat and control layers.
class _DirectDisplay extends StatefulWidget {
  const _DirectDisplay({required super.key,required this.id,required this.decoder,required this.fit});
  final AndroidDecoder decoder;
  final int id;
  final BoxFit fit;
  @override
  State<_DirectDisplay> createState() => _DirectDisplayState();
}

class _DirectDisplayState extends State<_DirectDisplay> {
  void refresh() {
    if (mounted) unawaited(widget.decoder._fit(widget.id,widget.fit));
  }
  @override
  void didUpdateWidget(_DirectDisplay old) {
    super.didUpdateWidget(old);
    if (widget.fit != old.fit) refresh();
  }
  @override
  Widget build(BuildContext context) => ExcludeFocus(child:PlatformViewLink(
    viewType:'astra/tv-video',
    surfaceFactory:(_,controller) => AndroidViewSurface(
      controller:controller as AndroidViewController,
      hitTestBehavior:PlatformViewHitTestBehavior.transparent,
      gestureRecognizers:const <Factory<OneSequenceGestureRecognizer>>{},
    ),
    onCreatePlatformView:(params) {
      final controller = PlatformViewsService.initExpensiveAndroidView(
        id:params.id,viewType:'astra/tv-video',layoutDirection:TextDirection.ltr,
        creationParams:{'output':widget.id},creationParamsCodec:const StandardMessageCodec());
      controller.addOnPlatformViewCreatedListener((id) {
        if (!mounted) return;
        params.onPlatformViewCreated(id);
        refresh();
      });
      unawaited(controller.create().catchError((Object _) async {
        if (mounted) await widget.decoder.useTexture();
      }));
      return controller;
    },
  ));
}
