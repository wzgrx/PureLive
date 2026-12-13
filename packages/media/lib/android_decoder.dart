import 'dart:async';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/widgets.dart';

/// Each decoder owns a texture. Android is authoritative for readiness:
/// allocation, stream metadata and audio progress do not count as video.
final class AndroidDecoder implements Decoder, StandbyOutput, VideoSurfaceIdentity, ConfiguredDecoder, Timeline, MediaCompletion, VideoGeometry, DirectVideoOutput, VideoFrameReader, InputMeter, LiveBuffer, MediaMetrics, AudioTrim, ListeningOutput, AudioFocusOutput {
  bool _focus = false;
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
    return VideoMetrics(engine:'Android · Media3',requested:_output.hwdec,hardware:raw['hardware'] as String?,output:raw['output'] as String?,
      width:count('width'),height:count('height'),codec:raw['codec'] as String?,
      decoder:raw['decoder'] as String?,rate:rate('fps'),audio:raw['audio'] as String?,
      sampleRate:count('hz'),channels:count('channels'),decoded:count('decoded'),
      dropped:count('dropped'),buffered:rate('buffer'),bytesPerSecond:rate('input'));
  }

  bool _rewind=false;
  @override
  void enableRewind(int mebibytes) { _rewind=true; }

  @override
  Future<LiveWindow?> readWindow() async {
    final texture=_texture;
    if (!_rewind || _closed || texture==null) return null;
    try {
      final times=await _port.invokeListMethod<int>('liveWindow',{'id':texture});
      if(_closed || texture!=_texture || times==null || times.length!=3) return null;
      final window=LiveWindow(Duration(milliseconds:times[0]),Duration(milliseconds:times[1]),
          Duration(milliseconds:times[2]));
      return window.valid?window:null;
    } catch (_) { return null; }
  }

  @override
  Future<bool> moveBehind(Duration behind) async {
    final texture=_texture;
    if (!_rewind || _closed || texture==null || behind.isNegative) return false;
    try {
      final ok=await _port.invokeMethod<bool>('behind',{'id':texture,'ms':behind.inMilliseconds});
      return ok==true && !_closed && texture==_texture;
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
  Future<Uint8List?> frame() async {
    final id=_texture;
    if (_closed || id==null || !_ready.isCompleted || _size.value.isEmpty) return null;
    final bytes=await _port.invokeMethod<Uint8List>('frame',{'id':id});
    return !_closed && _texture==id?bytes:null;
  }

  final _direct = ValueNotifier<int?>(null);
  bool _preferSurface = false;
  @override
  void preferSurface(bool enabled) {
    if (_texture == null && !_closed) _preferSurface = enabled && hardware;
  }
  @override
  Future<void> useTexture() async {
    _preferSurface = false;
    final id = _direct.value;
    if (_closed || id == null) return;
    await _port.invokeMethod<void>('texture',{'id':id});
    if (!_closed) _direct.value = null;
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
    final value = _size;
    void update() {
      if (_closed) return;
      final size = _size.value;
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

  AndroidDecoder({required bool hardware,this.settings}) :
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
      final w = data['width'] as int, h = data['height'] as int;
      if (call.method == 'surfaceLost' || call.method == 'textureFallback') {
        instance._size.value = Size.zero;
        if (call.method == 'textureFallback') instance._direct.value = null;
      }
      // Size metadata arrives before a valid first buffer on some codecs.
      if (call.method == 'rendered' && w > 1 && h > 1) {
        instance._size.value = Size(w.toDouble(),h.toDouble());
      }
      if (call.method == 'rendered' && !instance._ready.isCompleted)
        instance._ready.complete();
      if (call.method == 'interrupted') instance._onInterruption?.call();
      if (call.method == 'completed') instance._done.add(null);
      if (call.method == 'failure') {
        final code = data['code'] as int;
        final kind = code >= 2000 && code < 3000
            ? Problem.transport
            : Problem.decoder;
        instance._failed.add(Failure(kind, '播放失败（$code），请重试或切换线路'));
      }
    });
  }

  int? _texture;
  @override int? get outputId=>_closed?null:_texture;
  bool _closed = false;
  final _ready = Completer<void>();
  final _size = ValueNotifier<Size>(Size.zero);
  final _failed = StreamController<Failure>.broadcast();
  @override
  Future<void> get rendered => _ready.future;
  @override
  Stream<Failure> get failures => _failed.stream;

  @override
  Future<void> open(Line line) async {
    final direct = _preferSurface && hardware && !line.audioOnly;
    final proxy=settings?.route(RouteScope.video,line.uri);
    final id = await _port.invokeMethod<int>('create', {'hardware':hardware,'direct':direct,
        'compatible':_output.useSurface,'standby':_reusable,
        if (proxy!=null) ...{'proxyHost':proxy.host,'proxyPort':proxy.port}});
    if (id == null) throw const Failure(Problem.decoder, '输出表面创建失败');
    if (_closed) {
      await _port.invokeMethod<void>('close', {'id': id});
      return;
    }
    _texture = id;
    _sessions[id] = this;
    if (direct) _direct.value = id;
    if (_volume!=100 || _trim!=0) await output(_volume,_trim);
    if (_closed) return;
    await _port.invokeMethod<void>('open', {
      'id': id,
      'direct':direct,
      'uri': line.uri.toString(),
      'headers': line.headers,
      'audioOnly': line.audioOnly,
      'single':_onInterruption!=null,
      'focus':_focus,
      'hls':
          line.label == 'hls' ||
          line.uri.path.toLowerCase().endsWith('.m3u8') ||
          {'ts', 'fmp4'}.contains(line.label),
    });
  }

  @override
  Future<bool> listenOnly(bool enabled) async {
    final id = _texture;
    if (_closed || id == null) return false;
    return await _port.invokeMethod<bool>('listenOnly',{'id':id,'enabled':enabled}) ?? false;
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
  Future<void> _release({required bool keep}) async {
    if (_closed) return;
    _closed = true;
    _onInterruption=null;
    final id = _texture;
    if (id != null) _sessions.remove(id);
    if (!_ready.isCompleted) _ready.complete();
    // A paused Dart subscriber must not keep the native player alive.
    unawaited(_done.close());
    unawaited(_failed.close());
    try {
      if (id != null) await _port.invokeMethod<void>('close', {'id':id,'standby':keep});
    } finally {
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
