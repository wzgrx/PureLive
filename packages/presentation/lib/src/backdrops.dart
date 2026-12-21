part of '../astra_presentation.dart';

typedef WallpaperItem = ({String title,Uri preview,Uri original});

/// Immutable draft. Asset IDs are local catalogue keys, never arbitrary paths.
/// A draft only becomes current after the user confirms its preview.
final class WallpaperScene {
  const WallpaperScene(this.kind,this.id,{this.image,this.video,this.source='',
      this.fit=BoxFit.cover,this.mask=.35,this.blur=0,this.retain});
  final String kind,id,source;
  final ImageProvider? image;
  final Uri? video;
  final BoxFit fit;
  final double mask,blur;
  /// Keep an owned copy available until this layer or draft releases it.
  final VoidCallback Function()? retain;
  WallpaperScene display({BoxFit? fit,double? mask,double? blur}) =>
      WallpaperScene(kind,id,image:image,video:video,source:source,
          fit:fit??this.fit,mask:mask??this.mask,blur:blur??this.blur,retain:retain);
}

abstract interface class WallpaperShelf {
  WallpaperScene? current();
  Future<WallpaperScene?> pick({required bool video});
  Future<WallpaperScene?> receive(BuildContext context);
  Future<WallpaperScene> fetch(Uri uri,String category);
  Future<List<WallpaperItem>> collection(String category,int page);
  Future<void> commit(WallpaperScene? scene);
  Future<void> discard(WallpaperScene? scene);
}

const _swatches = <String,(String,int,int)>{
  'marine':('海蓝',0xff355e99,0xff355e99),'sky':('青空',0xff187b9c,0xff187b9c),
  'iris':('紫藤',0xff7659a1,0xff7659a1),'mint':('薄荷',0xff238276,0xff238276),
  'coral':('珊瑚',0xffac4c58,0xffac4c58),'amber':('暖橙',0xffbb5e38,0xffbb5e38),
  'midnight':('午夜',0xff172948,0xff674d89),'mist':('山雾',0xff205e6e,0xff69829b),
  'spring':('春色',0xff226376,0xffa95d7d),'lake':('春水',0xff744273,0xff3a8a9f),
  'dusk':('晚霞',0xff3b4d82,0xffcd7353),'coast':('海岸',0xff293969,0xff427ea5),
};
const _fits = {BoxFit.cover:'覆盖',BoxFit.contain:'完整显示',BoxFit.fill:'拉伸',
  BoxFit.fitWidth:'按宽度',BoxFit.fitHeight:'按高度',BoxFit.none:'原始尺寸',BoxFit.scaleDown:'仅缩小'};

class _WallpaperLayer extends StatefulWidget {
  const _WallpaperLayer(this.s,this.scene,{this.preview=false});
  final Services s;
  final WallpaperScene scene;
  final bool preview;
  @override
  State<_WallpaperLayer> createState()=>_WallpaperLayerState();
}

class _WallpaperLayerState extends State<_WallpaperLayer> {
  VoidCallback? _release;
  Widget? _photo;
  VoidCallback? _keep() {
    final release=widget.scene.retain?.call();
    final uri=widget.scene.video;
    if (uri==null) return release;
    final pool=_handoff(widget.s);
    pool.retainPoster(uri);
    return () {
      pool.releasePoster(uri);
      release?.call();
    };
  }
  @override
  void initState() {
    super.initState();
    _release=_keep();
  }
  @override
  void didUpdateWidget(_WallpaperLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preview && (!widget.preview || oldWidget.scene.image!=widget.scene.image)) {
      _WallpaperRaster.previewClosed(oldWidget.scene.image);
    }
    if (oldWidget.scene.image!=widget.scene.image || oldWidget.scene.blur!=widget.scene.blur ||
        oldWidget.scene.fit!=widget.scene.fit || oldWidget.preview!=widget.preview) {
      _photo=null;
    }
    if (widget.scene.id!=oldWidget.scene.id || widget.scene.video!=oldWidget.scene.video ||
        widget.s!=oldWidget.s) {
      final prior=_release;
      _release=_keep();
      prior?.call();
    }
  }
  @override
  void dispose() {
    if (widget.preview) _WallpaperRaster.previewClosed(widget.scene.image);
    _release?.call();
    super.dispose();
  }

  Widget _still(ImageProvider source,BoxFit fit,double blur,bool preview) {
    // Rotation may retain this source. A different draft must never
    // inherit the former selection's pixels while its image is loading.
    final photo=Image(key:ValueKey(source),image:source,fit:fit,excludeFromSemantics:true,gaplessPlayback:true,
        filterQuality:FilterQuality.low,errorBuilder:(_,_,_)=>const SizedBox.expand());
    if (blur<=0) return preview?RepaintBoundary(child:photo):photo;
    final filtered=ClipRect(child:ImageFiltered(
        imageFilter:ui.ImageFilter.blur(sigmaX:blur,sigmaY:blur,tileMode:ui.TileMode.clamp),
        child:photo));
    // A mask slider changes only the veil above this preview. Keep the
    // underlying filtered layer intact while that control is dragged.
    if (preview) return RepaintBoundary(child:filtered);
    return LayoutBuilder(builder:(context,box) {
      final size=box.biggest;
      if (size.isEmpty || !size.isFinite) return filtered;
      final scale=math.min(MediaQuery.devicePixelRatioOf(context),1920/size.longestSide);
      final spec=(source:source,fit:fit,blur:blur,size:size,
          width:math.max(1,(size.width*scale).round()),height:math.max(1,(size.height*scale).round()));
      return _PreparedWallpaper(spec,filtered,key:ValueKey(source));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s=widget.s,scene=widget.scene,preview=widget.preview;
    final scheme = Theme.of(context).colorScheme;
    if (scene.mask>=1 && !preview) {
      return IgnorePointer(child:ColoredBox(color:scheme.surface.withAlpha(255)));
    }
    final swatch = _swatches[scene.id];
    Widget surface;
    if (scene.video != null) {
      // Static images should not subscribe to route visibility changes.
      final onTop = ModalRoute.isCurrentOf(context) != false && TickerMode.valuesOf(context).enabled;
      surface = onTop && (!MediaQuery.disableAnimationsOf(context) || preview)
          ? _WallpaperMovie(s,scene.video!,scene.fit,retain:scene.retain,key:ValueKey(scene.id))
          : _handoff(s).poster(scene.video!,scene.fit);
    } else if (scene.image != null) {
      surface = _photo ??= _still(scene.image!,scene.fit,scene.blur,preview);
    } else {
      final hex = int.tryParse(scene.id,radix:16);
      surface = swatch != null ? DecoratedBox(decoration:BoxDecoration(
          gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
              colors:[Color(swatch.$2),Color(swatch.$3)]))) :
          ColoredBox(color:hex==null ? scheme.surface : Color(hex|0xff000000));
    }
    final strength = MediaQuery.highContrastOf(context) && !preview ? math.max(.82,scene.mask) : scene.mask;
    return RepaintBoundary(child:IgnorePointer(child:Stack(fit:StackFit.expand,children:[
      ColoredBox(color:scheme.surface.withAlpha(255)),surface,
      ColoredBox(color:scheme.surface.withValues(alpha:strength)),
    ])));
  }
}

typedef _WallpaperSpec=({ImageProvider source,BoxFit fit,double blur,Size size,int width,int height});

// One raster for identical, simultaneously mounted home / TV backgrounds.
// No global image-cache flush. The last layer releases the pixels, including
// a late result of a resize that has already been superseded.
final class _WallpaperRaster {
  static final active=<_WallpaperSpec,_WallpaperRaster>{};
  int users=0;
  ui.Image? image;
  Future<void>? pending;
  VoidCallback? _cancelRead;

  void release(_WallpaperSpec spec) {
    if (--users!=0) return;
    active.remove(spec);
    _cancelRead?.call();
    image?.dispose();
    image=null;
  }

  // Once the applied raster replaces the filtered fallback, the original
  // decode can otherwise occupy another 2048 x 2048 pixels in the image
  // cache. Only release an idle entry, never an active preview or load.
  static void previewClosed(ImageProvider? source) {
    if (source==null) return;
    for (final entry in active.entries) {
      if (entry.key.source==source && entry.value.image!=null) {
        unawaited(entry.value._trimSource(entry.key));
        break;
      }
    }
  }

  Future<void> _trimSource(_WallpaperSpec spec) async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (users==0 || image==null || spec.source is! ResizeImage) return;
      final key=await spec.source.obtainKey(ImageConfiguration.empty);
      if (users==0 || active.entries.any((e)=>e.key.source==spec.source && e.value.image==null)) return;
      final cache=PaintingBinding.instance.imageCache;
      final status=cache.statusForKey(key);
      if (status.keepAlive && !status.live && !status.pending) cache.evict(key,includeLive:false);
    } catch (_) { /* Cache cleanup never changes the displayed frame. */ }
  }

  Future<void> prepare(_WallpaperSpec spec,{required bool resizing}) async {
    try {
      // Rotation and desktop window drags can produce many transient sizes.
      // Start expensive work only while this size still has a mounted owner.
      if (resizing) {
        await Future<void>.delayed(const Duration(milliseconds:80));
        if (users==0) return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (users==0) return;
      final stream=spec.source.resolve(ImageConfiguration.empty);
      final first=Completer<ImageInfo?>();
      final listener=ImageStreamListener((value,_) {
        if (first.isCompleted) {
          value.dispose();
        } else {
          first.complete(value);
        }
      },onError:(error,stack) {
        if (!first.isCompleted) first.completeError(error,stack);
      });
      final ImageInfo? info;
      stream.addListener(listener);
      _cancelRead=() {
        if (!first.isCompleted) first.complete(null);
      };
      try {
        info=await first.future.timeout(const Duration(seconds:12));
      } finally {
        _cancelRead=null;
        stream.removeListener(listener);
      }
      if (info==null) return;
      try {
        if (users==0) return;
        final recorder=ui.PictureRecorder();
        final bounds=Offset.zero & spec.size;
        final canvas=ui.Canvas(recorder)
          ..scale(spec.width/spec.size.width,spec.height/spec.size.height)
          ..clipRect(bounds);
        final ui.Picture picture;
        try {
          canvas.saveLayer(bounds,ui.Paint()..imageFilter=ui.ImageFilter.blur(
            sigmaX:spec.blur,sigmaY:spec.blur,tileMode:ui.TileMode.clamp));
          paintImage(canvas:canvas,rect:bounds,image:info.image,scale:info.scale,
            fit:spec.fit,filterQuality:FilterQuality.low);
          canvas.restore();
          picture=recorder.endRecording();
        } finally {
          if (recorder.isRecording) recorder.endRecording().dispose();
        }
        try {
          final result=await picture.toImage(spec.width,spec.height);
          if (users==0) {
            result.dispose();
          } else {
            image=result;
            unawaited(_trimSource(spec));
          }
        } finally {
          picture.dispose();
        }
      } finally {
        info.dispose();
      }
    } catch (_) {
      // The ordinary filtered image is already on screen.
    }
  }
}

class _PreparedWallpaper extends StatefulWidget {
  const _PreparedWallpaper(this.spec,this.fallback,{required super.key});
  final _WallpaperSpec spec;
  final Widget fallback;
  @override
  State<_PreparedWallpaper> createState()=>_PreparedWallpaperState();
}

class _PreparedWallpaperState extends State<_PreparedWallpaper> with WidgetsBindingObserver {
  late _WallpaperRaster _raster;
  ({_WallpaperSpec spec,_WallpaperRaster raster})? _prior;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connect();
  }

  void _dropPrior() {
    final prior=_prior;
    _prior=null;
    if (prior!=null) prior.raster.release(prior.spec);
  }

  @override
  void didHaveMemoryPressure() {
    if (_prior!=null && mounted) setState(_dropPrior);
  }

  @override
  void didUpdateWidget(_PreparedWallpaper old) {
    super.didUpdateWidget(old);
    if (old.spec==widget.spec) return;
    final samePhoto=old.spec.source==widget.spec.source &&
        old.spec.blur==widget.spec.blur && old.spec.fit==widget.spec.fit;
    if (!samePhoto || _raster.image!=null) _dropPrior();
    if (samePhoto && _raster.image!=null) {
      // Transfer (do not duplicate) this layer's existing reservation. The
      // retained image contains no page, mask, live texture or player frames.
      _prior=(spec:old.spec,raster:_raster);
    } else {
      _raster.release(old.spec);
    }
    _connect(resizing:samePhoto);
  }

  void _connect({bool resizing=false}) {
    final spec=widget.spec;
    final next=_WallpaperRaster.active.putIfAbsent(spec,_WallpaperRaster.new);
    _raster=next;
    next.users++;
    if (next.image!=null) {
      _dropPrior();
      return;
    }
    final ready=next.pending??=next.prepare(spec,resizing:resizing);
    unawaited(ready.then((_) {
      if (identical(next.pending,ready)) next.pending=null;
      if (mounted && identical(next,_raster) && (next.image!=null || _prior!=null)) {
        setState(_dropPrior);
      }
    }));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dropPrior();
    _raster.release(widget.spec);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame=_raster.image;
    if (frame!=null) return RawImage(image:frame,fit:BoxFit.fill,filterQuality:FilterQuality.low);
    final previous=_prior?.raster.image;
    if (previous==null) return widget.fallback;
    return RawImage(image:previous,fit:widget.spec.fit==BoxFit.contain?BoxFit.contain:BoxFit.cover,
        filterQuality:FilterQuality.low);
  }
}

class _WallpaperMovie extends StatefulWidget {
  const _WallpaperMovie(this.s,this.uri,this.fit,{this.retain,super.key});
  final Services s;
  final Uri uri;
  final BoxFit fit;
  final VoidCallback Function()? retain;
  @override
  State<_WallpaperMovie> createState()=>_WallpaperMovieState();
}

/// A video background is optional. Keep a single owner through route transitions,
/// and let a foreground decoder retain its claim until native disposal completes.
final _scenes=Expando<_WallpaperHandoff>();
_WallpaperHandoff _handoff(Services s)=>_scenes[s]??=_WallpaperHandoff();

final class _WallpaperHandoff {
  _WallpaperMovieState? desired,active;
  int holds=0;
  // The saved backdrop and one draft can overlap. A draft must not evict
  // the saved poster while its settings page is open. Retain only bounded
  // decoded wallpaper pixels, without an extra PNG or global cache entry.
  final _posters=<Uri,ui.Image>{};
  final _posterOwners=<Uri,int>{};
  void retainPoster(Uri source) {
    _posterOwners[source]=(_posterOwners[source]??0)+1;
  }

  void releasePoster(Uri source) {
    final remaining=(_posterOwners[source]??1)-1;
    if (remaining>0) {
      _posterOwners[source]=remaining;
      return;
    }
    _posterOwners.remove(source);
    _posters.remove(source)?.dispose();
  }

  Widget poster(Uri source,BoxFit fit) {
    final frame=_posters[source];
    return ColoredBox(color:const Color(0xff162035),child:frame==null?null:
        RawImage(image:frame,fit:fit,filterQuality:FilterQuality.low));
  }

  Future<void> remember(_WallpaperMovieState owner,Decoder decoder) async {
    final source=owner.widget.uri;
    if (_posters.length>=2 || _posters.containsKey(source) || decoder is! VideoFrameReader) return;
    bool current()=>owns(owner) && identical(owner._video,decoder) &&
        _posterOwners.containsKey(source) && !_posters.containsKey(source);
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? info;
    ui.Codec? codec;
    ui.Image? frame;
    try {
      const edge=840;
      final request=decoder is PreviewFrameReader?decoder.frame(maxEdge:edge):decoder.frame();
      final bytes=await request.timeout(const Duration(seconds:2));
      if (!current() || bytes==null || bytes.length<24 ||
          bytes.length>8388608 || ByteData.sublistView(bytes).getUint32(0)!=0x89504e47) return;
      buffer=await ui.ImmutableBuffer.fromUint8List(bytes);
      if (!current()) return;
      info=await ui.ImageDescriptor.encoded(buffer);
      final w=info.width,h=info.height;
      if (!current() || w<1 || h<1 || w>32768 || h>32768 || w*h>120000000) return;
      final scale=math.min(1.0,edge/math.max(w,h));
      codec=await info.instantiateCodec(targetWidth:math.max(1,(w*scale).round()),
          targetHeight:math.max(1,(h*scale).round()));
      if (!current()) return;
      frame=(await codec.getNextFrame()).image;
      if (!current() || frame.width>edge || frame.height>edge || _posters.length>=2) return;
      _posters[source]=frame;
      frame=null;
    } catch (_) { /* Solid backdrop if the platform cannot export a frame. */ }
    finally {
      frame?.dispose();
      codec?.dispose();
      info?.dispose();
      buffer?.dispose();
    }
  }
  bool _disabled=false,_dirty=false;
  Future<void>? _running;
  void request(_WallpaperMovieState owner,bool show) {
    if (show) {
      desired=owner;
    } else if (desired==owner) {
      desired=null;
    }
    _sync();
  }

  _WallpaperMovieState? get _target =>
      _disabled || holds!=0 || desired?._usable!=true ? null : desired;
  bool owns(_WallpaperMovieState state)=>state==_target && state==active;
  Future<void> _sync() {
    _dirty=true;
    return _running??=Future<void>.microtask(_drain);
  }

  Future<void> _drain() async {
    try {
      while (_dirty) {
        _dirty=false;
        final old=active;
        if (old!=null && old!=_target) {
          active=null;
          try {
            await old._release();
          } catch (_) {
            _disabled=true;
          }
        }
        final next=_target;
        if (next!=null && active==null) {
          active=next;
          try {
            next._open();
          } catch (_) {
            next._failed();
          }
        }
        if (active!=_target) _dirty=true;
      }
    } finally {
      _running=null;
    }
  }

  Future<void> hold() {
    holds++;
    return _sync().timeout(const Duration(seconds:3),onTimeout:(){
        // The release still owns its handle. Skip further decorative video
        // allocations for this process if the native callback never arrives.
        _disabled=true;
      });
  }
  void resume() {
    holds--;
    _sync();
  }

  Future<void> present(NavigatorState navigator,MaterialPageRoute<void> route,
      {AgendaDelivery? deliver,VoidCallback? onPopped}) async {
    try {
      await hold();
      if (!navigator.mounted) return;
      late Future<void> popped;
      bool push() {
        popped=navigator.push<void>(route);
        return true;
      }
      if(!(deliver?.call(push)??push())) return;
      await popped;
      onPopped?.call();
      await route.completed;
    } finally {
      resume();
    }
  }

  void retire(Future<void> actual) {
    holds++;
    unawaited(actual.then<void>((_) {},onError:(Object _) {
      _disabled=true;
    }).whenComplete(() {
      holds--;
      _sync();
    }));
  }
}

class _WallpaperMovieState extends State<_WallpaperMovie> {
  Decoder? _video;
  VoidCallback? _releaseFile;
  StreamSubscription<void>? _loop;
  StreamSubscription<Failure>? _failure;
  late final AppLifecycleListener _life;
  late final _pool=_handoff(widget.s);
  bool _broken=false,_done=false,_rewinding=false,_presented=false;
  bool get _usable=>mounted && !_broken && !_done;
  @override
  void initState() {
    super.initState();
    _life=AppLifecycleListener(onStateChange:_visibility);
    _visibility(WidgetsBinding.instance.lifecycleState);
  }

  void _visibility(AppLifecycleState? state) {
    _pool.request(this,state==null || state==AppLifecycleState.resumed || state==AppLifecycleState.inactive);
  }

  void _open() {
    if (!_pool.owns(this)) return;
    final decoder=widget.s.player();
    _video=decoder;
    _releaseFile=widget.retain?.call();
    setState(() {});
    _failure=decoder.failures.listen((_) {
      if (decoder==_video) _failed();
    });
    // Retiring the owner must be able to close a slow open immediately.
    // The hand-off still awaits the native close before granting a new
    // decoder. No completion from this attempt can adopt a successor.
    unawaited(_start(decoder).catchError((Object _) {
      if (_pool.owns(this) && identical(_video,decoder)) _failed();
    }));
  }

  Future<void> _start(Decoder decoder) async {
    await decoder.volume(0).timeout(const Duration(seconds:3));
    if (!_pool.owns(this) || !identical(_video,decoder)) return;
    if (decoder is MediaCompletion && decoder is Timeline) {
      _loop=(decoder as MediaCompletion).completed.listen((_) async {
        if (_rewinding || !_pool.owns(this) || _video!=decoder) return;
        _rewinding=true;
        try {
          await (decoder as Timeline).seek(Duration.zero);
          if (_pool.owns(this) && _video==decoder) await decoder.pause(false);
        } catch (_) {
          if (_pool.owns(this) && _video==decoder) _failed();
        } finally {
          if (decoder==_video) _rewinding=false;
        }
      });
    }
    await decoder.open(Line(widget.uri)).timeout(const Duration(seconds:8));
    if (!_pool.owns(this) || !identical(_video,decoder)) return;
    // A successful open can precede the first actual buffer. Keep the
    // surface mounted under the poster until that buffer is presented.
    await decoder.rendered.timeout(const Duration(seconds:8));
    if (!_pool.owns(this) || !identical(_video,decoder)) return;
    setState(()=>_presented=true);
    unawaited(_pool.remember(this,decoder));
  }

  void _failed() {
    if (!_usable) return;
    setState(()=>_broken=true);
    _pool.request(this,false);
  }

  Future<void> _release() async {
    final previous=_video;
    final releaseFile=_releaseFile;
    _releaseFile=null;
    _video=null;
    _presented=false;
    _rewinding=false;
    if (!_done && mounted) setState(() {});
    _failure?.cancel().ignore();
    _loop?.cancel().ignore();
    _failure=null;
    _loop=null;
    // Native open / close can outlive the preview and its route animation.
    // A replaced movie is kept until the decoder gives up its file handle.
    try {
      await previous?.close();
    } finally {
      releaseFile?.call();
    }
  }

  @override
  void dispose() {
    _done=true;
    _life.dispose();
    _pool.request(this,false);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final player = _video;
    return Stack(fit:StackFit.expand,children:[
      if (player!=null && !_broken) widget.s.display(player,widget.fit),
      if (player==null || !_presented || _broken) _pool.poster(widget.uri,widget.fit),
      if (_broken) const Center(child:AstraText('视频背景播放失败')),
    ]);
  }
}

class _BackgroundPage extends StatefulWidget {
  const _BackgroundPage(this.s,{this.target});
  final String? target;
  final Services s;
  @override
  State<_BackgroundPage> createState()=>_BackgroundPageState();
}

class _BackgroundPageState extends State<_BackgroundPage> {
  // A picker or first-frame decode may complete after the route was popped.
  // Keep the originating shelf for cleanup once State.widget is detached.
  late final WallpaperShelf shelf;
  WallpaperScene? _draft;
  VoidCallback? _releaseDraft;

  void _replaceDraft(WallpaperScene? next) {
    if (_draft?.id!=next?.id) {
      final release=_releaseDraft;
      _releaseDraft=next?.retain?.call();
      release?.call();
    }
    _draft=next;
  }

  @override
  void initState() {
    super.initState();
    shelf=widget.s.wallpapers;
    _replaceDraft(shelf.current());
  }
  bool _saving=false, _loading=false, _modified=false;
  String? _message;

  String _label(WallpaperScene? scene) {
    if(scene==null) return ClientWords.of(context,'跟随主题');
    final swatch=_swatches[scene.id];
    if (swatch!=null) return ClientWords.of(context,swatch.$1);
    if (scene.source.isNotEmpty) return _wallpaperTitle(context,scene.source);
    return ClientWords.of(context,scene.video==null?'图片背景':'视频壁纸');
  }

  @override
  void dispose() {
    if (_modified && !_saving) unawaited(shelf.discard(_draft));
    _releaseDraft?.call();
    super.dispose();
  }

  Future<void> _load(Future<WallpaperScene?> Function() pick) async {
    if (_loading || _saving) return;
    setState(() { _loading=true; _message=null; });
    WallpaperScene? unclaimed;
    try {
      final next=await pick();
      if (next == null) return;
      unclaimed=next;
      if (!mounted) return;
      // Decode the exact provider used by preview and home while the old
      // scene is still visible. A corrupt image must never replace it.
      if (next.image case final image?) {
        var failed=false;
        try {
          await precacheImage(image,context,onError:(_,_) { failed=true; })
              .timeout(const Duration(seconds:12));
        } catch (_) {
          failed=true;
        }
        if (failed || !mounted) {
          if (mounted) setState(()=>_message='读取背景失败，请检查文件格式或存储空间');
          return;
        }
      }
      final prior=_draft;
      final saved=shelf.current();
      setState(() {
        _modified=true;
        _replaceDraft(next.display(fit:prior?.fit ?? saved?.fit,mask:prior?.mask ?? saved?.mask,
            blur:prior?.blur ?? saved?.blur));
      });
      unclaimed=null;
      if (prior?.id!=next.id) await shelf.discard(prior);
    } on Failure catch (e) {
      if (mounted) setState(()=>_message=e.description);
    } on FormatException catch (e) {
      if (mounted) setState(()=>_message=e.message);
    } catch (_) {
      if (mounted) setState(()=>_message='读取背景失败，请检查文件格式或存储空间');
    } finally {
      if (unclaimed!=null) unawaited(shelf.discard(unclaimed));
      if(mounted) setState(()=>_loading=false);
    }
  }

  Future<void> _save() async {
    if (!_modified || _loading || _saving) return;
    setState(()=>_saving=true);
    try {
      await shelf.commit(_draft);
    } catch (_) {
      if (mounted) {
        setState(() { _saving=false; _message='背景保存失败，原设置已保留'; });
      } else {
        await shelf.discard(_draft);
      }
      return;
    }
    _modified=false;
    if(mounted) Navigator.pop(context,true);
  }

  Future<WallpaperScene?> _colors() => showDialog<WallpaperScene>(
    context:context,builder:(ctx)=>AlertDialog(
      title:const AstraText('纯色与渐变'),
      content:SizedBox(width:560,child:SingleChildScrollView(child:Wrap(spacing:10,runSpacing:10,
        children:[for(final entry in _swatches.entries)
          SizedBox(width:120,child:OutlinedButton(
            autofocus:entry.key==_swatches.keys.first,
            style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:6,vertical:10)),
            onPressed:()=>Navigator.pop(ctx,WallpaperScene(
                entry.value.$2==entry.value.$3?'color':'gradient',entry.key)),
            child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              Container(width:27,height:27,decoration:BoxDecoration(
                  borderRadius:BorderRadius.circular(7),gradient:LinearGradient(
                      colors:[Color(entry.value.$2),Color(entry.value.$3)]))),
              const SizedBox(width:6),Flexible(child:AstraText(entry.value.$1,maxLines:2,overflow:TextOverflow.ellipsis)),
              if(entry.key==_draft?.id) const Icon(Icons.check,size:16),
            ]))),
        ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消'))],
    ));

  Future<WallpaperScene?> _url() async {
    String address='';
    final input=widget.s.televisionLayout
        ? await _TvEditor.of(widget.s).askFor(context,widget.s,
            ClientWords.of(context,'网络图片'),ClientWords.of(context,'HTTPS 原图地址'),limit:4096)
        : await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const AstraText('网络图片'),
      content:TextField(autofocus:true,keyboardType:TextInputType.url,
        autocorrect:false,enableSuggestions:false,maxLength:4096,
        decoration:InputDecoration(labelText:ClientWords.of(ctx,'HTTPS 原图地址'),
            helperText:ClientWords.of(ctx,'仅下载当前图片，不保存地址'),helperMaxLines:3),
        onChanged:(v)=>address=v.trim(),onSubmitted:(v)=>Navigator.pop(ctx,v.trim())),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,address),child:const AstraText('预览'))],
    ));
    if(input==null || !mounted) return null;
    return shelf.fetch(Uri.parse(input),'网络图片');
  }

  Future<WallpaperScene?> _library() async {
    final selected=await Navigator.push<WallpaperItem>(context,MaterialPageRoute(
        builder:(_)=>_WallLibrary(shelf)));
    if(selected==null || !mounted) return null;
    return shelf.fetch(selected.original,selected.title);
  }

  Future<void> _clear() async {
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const AstraText('恢复主题背景？'),
      content:const AstraText('点击应用后清除已保存的背景副本，原文件会保留。'),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
        TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('恢复'))],
    ));
    if (!mounted || confirmed!=true || _loading || _saving) return;
    final old=_draft;
    setState((){ _replaceDraft(null); _modified=true; _message=null; });
    await shelf.discard(old);
  }

  void _adjust(WallpaperScene scene) {
    if (_loading || _saving) return;
    setState(() { _draft=scene; _modified=true; });
  }

  Widget _options() {
    final draft=_draft;
    final media=draft?.image!=null || draft?.video!=null;
    final pending=widget.target;
    final needsMedia=pending=='fit' && !media;
    final needsScene=draft==null && (pending=='clear' || pending=='mask');
    Widget mark(String key,Widget child,{String? hint})=>pending==key?
        _SettingTarget(key:ValueKey(key),hint:hint,child:child):child;
    final options=<(String,IconData,String,Future<WallpaperScene?> Function())>[
          ('color',Icons.palette_outlined,'纯色与渐变',_colors),
          ('library',Icons.collections_outlined,'壁纸图库',_library),
          ('local',Icons.add_photo_alternate_outlined,'本地图片',()=>shelf.pick(video:false)),
          ('url',Icons.link,'网络图片',_url),
          ('video',Icons.movie_outlined,'视频壁纸',()=>shelf.pick(video:true)),
          ('phone',Icons.qr_code_2,'手机发送',()=>shelf.receive(context)),
    ];
    if (widget.s.televisionLayout) {
      Future<void> level(bool blur) async {
        if (draft==null || _saving || _loading) return;
        final current=blur ? (draft.blur/2).round() : (draft.mask*20).round();
        final index=await _systemChoice(context,true,ClientWords.of(context,blur?'模糊程度':'遮罩浓度'),
            [for (var n=0;n<=(blur?24:20);n++) blur ? '${n*2}' : '${n*5}%'],
            selected:current);
        if (!mounted || index==null || _saving || _loading || draft!=_draft) return;
        _adjust(blur ? draft.display(blur:index*2.0) : draft.display(mask:index/20));
      }
      return SingleChildScrollView(
        padding:const EdgeInsets.symmetric(vertical:4),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          for (final option in options)
            mark(option.$1,_TvRow(option.$3,()=>_load(option.$4),icon:option.$2,
                enabled:!_loading && !_saving,translate:true,
                autofocus:option.$1=='color',firstInPane:option.$1=='color')),
          if (draft!=null) ...[
            if (media) mark('fit',_TvRow('图片适配方式',() async {
              final index=await _systemChoice(context,true,ClientWords.of(context,'图片适配方式'),
                  [for (final name in _fits.values) ClientWords.of(context,name,role:'wallpaper')],
                  selected:_fits.keys.toList().indexOf(draft.fit));
              if (mounted && index!=null && draft==_draft && !_loading && !_saving) {
                _adjust(draft.display(fit:_fits.keys.elementAt(index)));
              }
            },translate:true,enabled:!_loading && !_saving,value:ClientWords.of(context,_fits[draft.fit]??'覆盖',role:'wallpaper'))),
            mark('mask',_TvRow('遮罩浓度',()=>level(false),translate:true,enabled:!_loading && !_saving,
                value:'${(draft.mask*100).round()}%')),
            if (draft.image!=null)
              _TvRow('模糊程度',()=>level(true),translate:true,enabled:!_loading && !_saving,value:draft.blur.round().toString()),
            if (draft.video!=null) AstraText('视频静音循环。进入直播间或切到后台后停止播放。',style:_tvMenuDetail(context)),
            mark('clear',_TvRow('清除背景',(){
              if (!_loading && !_saving) unawaited(_clear());
            },translate:true,enabled:!_loading && !_saving,icon:Icons.layers_clear)),
          ],
          if (_modified) _TvRow('应用背景',_save,translate:true,enabled:!_loading && !_saving,icon:Icons.check),
        ]),
      );
    }
    return SingleChildScrollView(padding:const EdgeInsets.symmetric(vertical:8),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(needsMedia || needsScene) mark(pending!,ListTile(
          title:AstraText(needsMedia?'图片适配方式':pending=='clear'?'清除背景':'主题遮罩'),
          subtitle:AstraText(needsMedia?'先选择图片或视频，随后可调整适配方式。':
              pending=='clear'?'当前没有设置背景。':'先选择背景，随后可调整遮罩。'))),
        for(final option in options)
          mark(option.$1,ListTile(autofocus:pending==null && option.$1=='color',
              enabled:!_loading && !_saving,leading:Icon(option.$2),
              title:AstraText(option.$3),onTap:()=>_load(option.$4))),
        if(draft!=null)...[
          const Divider(),
          if(media) mark('fit',LayoutBuilder(builder:(context,box) {
            final stacked=box.maxWidth<360 || MediaQuery.textScalerOf(context).scale(16)>18;
            final menu=DropdownButton<BoxFit>(
              value:draft.fit,isExpanded:true,itemHeight:null,
              items:[for(final e in _fits.entries) DropdownMenuItem(value:e.key,
                  child:AstraText(e.value,role:'wallpaper',maxLines:2,overflow:TextOverflow.ellipsis))],
              onChanged:_loading || _saving?null:(v) { if(v!=null) _adjust(draft.display(fit:v)); });
            return ListTile(title:const AstraText('图片适配方式'),subtitle:stacked?menu:null,
                trailing:stacked?null:SizedBox(width:math.min(220.0,box.maxWidth*.48),child:menu));
          })),
          mark('mask',ListTile(title:Text(ClientWords.of(context,'遮罩浓度')+'  '+(draft.mask*100).round().toString()+'%'),
            subtitle:Slider(value:draft.mask,divisions:20,onChanged:(v)=>_adjust(draft.display(mask:v))))),
          if(draft.image!=null)
            ListTile(title:Text(ClientWords.of(context,'模糊程度')+'  '+draft.blur.round().toString()),
              subtitle:Slider(max:48,divisions:24,value:draft.blur,
                onChanged:(v)=>_adjust(draft.display(blur:v)))),
          if(draft.video!=null) const Padding(padding:EdgeInsets.symmetric(horizontal:16),
            child:AstraText('视频静音循环。进入直播间或切到后台后停止播放。')),
          mark('clear',ListTile(leading:const Icon(Icons.layers_clear),enabled:!_loading && !_saving,
            title:const AstraText('清除背景'),onTap:_clear)),
        ],
      ]));
  }

  @override
  Widget build(BuildContext context) {
    final draft=_draft;
    final preview=RepaintBoundary(child:ClipRRect(borderRadius:BorderRadius.circular(14),
        child:Stack(fit:StackFit.expand,children:[
          if (draft!=null) _WallpaperLayer(widget.s,draft,preview:true)
          else ColoredBox(color:Theme.of(context).colorScheme.surfaceContainer),
          // Reserve the actual localized caption height before laying out
          // the sample. A two-line label must never cover its navigation.
          LayoutBuilder(builder:(_,box)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(child:_WallpaperNavigation(widget.s)),
            Container(constraints:BoxConstraints(maxHeight:box.maxHeight),
              padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),color:Colors.black54,
              child:Text(draft?.video!=null && _handoff(widget.s).holds>0?
                ClientWords.of(context,'正在播放媒体 · 视频壁纸已暂停，结束后恢复'):
                ClientWords.of(context,_modified?'预览':'当前背景')+' · '+_label(draft),
                style:const TextStyle(color:Colors.white),maxLines:2,overflow:TextOverflow.ellipsis)),
          ])),
        ])));
    final content=Column(children:[
        if(_loading || _saving) const LinearProgressIndicator(),
        if(_message case final message?) Padding(padding:const EdgeInsets.all(8),
            child:AstraText(message,style:TextStyle(color:Theme.of(context).colorScheme.error))),
        Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),
          child:LayoutBuilder(builder:(_,c) {
            final minimum=widget.s.televisionLayout?math.max(296.0,_tvMenuUnit(context)*7+76):296.0;
            final wide=c.maxWidth>=math.max(640.0,minimum+320);
            if(wide) return Row(children:[
              SizedBox(width:(c.maxWidth*.37).clamp(minimum,math.max(392.0,minimum)).toDouble(),child:_options()),
              const SizedBox(width:12),Expanded(child:AspectRatio(aspectRatio:16/9,child:preview))]);
            return Column(children:[
              SizedBox(height:math.min(c.maxHeight*.35,c.maxWidth*9/16),width:c.maxWidth,child:preview),
              Expanded(child:_options())]);
          }))),
      ]);
    if (widget.s.televisionLayout) {
      return PopScope(canPop:!_saving,child:_TvLayout(ClientWords.of(context,'背景设置'),content));
    }
    return PopScope(canPop:!_saving,child:Scaffold(
      appBar:AppBar(titleSpacing:8,title:const FittedBox(fit:BoxFit.scaleDown,
        alignment:AlignmentDirectional.centerStart,child:AstraText('背景设置')),actions:[
        Padding(padding:const EdgeInsets.only(right:12),child:ConstrainedBox(
          constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.36),
          child:FilledButton(onPressed:!_modified||_saving||_loading?null:_save,
              child:const FittedBox(fit:BoxFit.scaleDown,child:AstraText('应用')))))]),
      body:SafeArea(child:content),
    ));
  }
}

// Keep provider categories and stored titles stable across locale changes.
// Only generated category / resolution labels have translatable components.
String _wallpaperTitle(BuildContext context,String text) {
  final parts=text.split(' · ');
  if (parts.length==2 && _WallLibraryState._tabs.contains(parts.first)) {
    final resolution=parts.last=='高清'?ClientWords.of(context,'高清'):parts.last;
    return ClientWords.of(context,parts.first)+' · '+resolution;
  }
  if (const {'本地图片','本地视频','手机发送','网络图片','每日一图'}.contains(text)) {
    return ClientWords.of(context,text);
  }
  return text;
}

class _WallLibrary extends StatefulWidget {
  const _WallLibrary(this.shelf);
  final WallpaperShelf shelf;
  @override
  State<_WallLibrary> createState()=>_WallLibraryState();
}

class _WallLibraryState extends State<_WallLibrary> {
  static const _tabs=['每日一图','风景','热门','最新','动漫','随机'];
  String category=_tabs.first;
  final items=<WallpaperItem>[];
  int page=0, revision=0;
  bool more=true, busy=false;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(replace:true));
  }
  Future<void> _load({bool replace=false}) async {
    if(!replace && (!more || busy)) return;
    final ticket=++revision;
    final next=replace?1:page+1;
    setState(() {
      if(replace) { page=0; items.clear(); more=true; }
      busy=true; error=null;
    });
    try {
      final result=await widget.shelf.collection(category,next);
      if (!mounted || ticket!=revision) return;
      final known=items.map((item)=>item.original).toSet();
      items.addAll(result.where((item)=>known.add(item.original)));
      page=next;
      more=result.isNotEmpty && next<(category=='每日一图'?2:100);
    } on Failure catch (e) {
      if (ticket==revision) error=e.description;
    } on FormatException catch (e) {
      if (ticket==revision) error=e.message;
    } catch (_) {
      if (ticket==revision) error='网络连接失败，请稍后重试';
    } finally {
      if(mounted && ticket==revision) setState(()=>busy=false);
    }
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text((category=='每日一图'?'Bing':'Wallhaven')+' · '+ClientWords.of(context,category)),
      actions:[IconButton(tooltip:ClientWords.of(context,'重新加载'),onPressed:busy?null:()=>_load(replace:true),icon:const Icon(AstraIcons.refresh))]),
    body:SafeArea(child:Column(children:[
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        for(final tab in _tabs) Padding(padding:const EdgeInsets.symmetric(horizontal:4),
          child:ChoiceChip(label:AstraText(tab),selected:category==tab,autofocus:tab==_tabs.first,
            onSelected:(_) { if (category!=tab) { category=tab; unawaited(_load(replace:true)); } })),
      ])),
      Expanded(child:GridView.builder(
        key:ValueKey(category),padding:const EdgeInsets.all(12),
        gridDelegate:const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:368,
            crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.55),
        itemCount:items.length,itemBuilder:(_,i) {
          final item=items[i];
          return Card(clipBehavior:Clip.antiAlias,margin:EdgeInsets.zero,
            child:Stack(fit:StackFit.expand,children:[
              Image(image:ResizeImage(NetworkImage(item.preview.toString()),
                width:420,height:420,policy:ResizeImagePolicy.fit),fit:BoxFit.cover,
                excludeFromSemantics:true,errorBuilder:(_,_,_)=>const Center(
                  child:AstraText('缩略图失败，仍可预览原图',textAlign:TextAlign.center))),
              Align(alignment:Alignment.bottomLeft,child:Container(color:Colors.black54,width:double.infinity,
                padding:const EdgeInsets.all(7),child:Text(_wallpaperTitle(context,item.title),maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:Colors.white,fontSize:12)))),
              Material(color:Colors.transparent,child:InkWell(
                focusColor:Theme.of(context).colorScheme.primary.withValues(alpha:.48),
                onTap:()=>Navigator.pop(context,item))),
            ]));
        })),
      if(busy) const LinearProgressIndicator() else if(error!=null || more || items.isEmpty)
        TextButton(onPressed:()=>_load(replace:items.isEmpty),child:Text(
          error!=null?ClientWords.of(context,error!)+' · '+ClientWords.of(context,'重试'):
              ClientWords.of(context,items.isEmpty?'重新加载':'加载更多'))),
    ])),
  );
}

/// Preview the client's current navigation order without registering a second
/// keyboard traversal tree or activating the links inside the sample.
class _WallpaperNavigation extends StatelessWidget {
  const _WallpaperNavigation(this.s);
  final Services s;
  @override Widget build(BuildContext context) {
    final colors=Theme.of(context).colorScheme;
    final tv=s.televisionLayout;
    final slots=_savedPages(s.library);
    final items=< (String,IconData) >[
      if (tv) for(final entry in _TvRailPlan(s.library).entries.take(5))
        (entry.title,entry.icon)
      else for(final slot in slots.take(4)) (_homePages[slot].$2,_homePages[slot].$3),
    ];
    return IgnorePointer(child:ExcludeSemantics(child:LayoutBuilder(builder:(ctx,box){
      if (box.maxHeight<76 || box.maxWidth<190 || items.isEmpty) return const SizedBox.shrink();
      final columns=box.maxWidth>=410?3:2;
      final rail=tv || MediaQuery.sizeOf(ctx).width>=600 && s.library.preference('homeBottomBarOnWide')!=true;
      Widget nav(bool side)=>DecoratedBox(
        decoration:BoxDecoration(color:colors.surface.withValues(alpha:.80),
          borderRadius:BorderRadius.circular(10)),
        child:Flex(direction:side?Axis.vertical:Axis.horizontal,children:[
          for(final (i,item) in items.take(side?((box.maxHeight-15)/29).floor().clamp(1,5):4).indexed)
            Expanded(child:Center(child:Icon(item.$2,size:17,color:i==0?colors.primary:colors.onSurfaceVariant))),
        ]));
      return Padding(padding:const EdgeInsets.fromLTRB(10,9,10,6),child:Row(children:[
        if (rail) ...[SizedBox(width:36,child:nav(true)),const SizedBox(width:10)],
        Expanded(child:Column(children:[
          Expanded(child:Row(children:[
            for(var i=0;i<columns;i++) Expanded(child:Container(
              margin:const EdgeInsets.symmetric(horizontal:3),
              decoration:BoxDecoration(color:colors.surfaceContainer.withValues(alpha:.48),
                borderRadius:BorderRadius.circular(9)),
              alignment:Alignment.center,child:Icon(i==0?AstraIcons.play:AstraIcons.grid,
                size:17,color:colors.onSurface.withValues(alpha:.7)))),
          ])),
          if (!rail) ...[const SizedBox(height:6),SizedBox(height:32,child:nav(false))],
        ])),
      ]));
    })));
  }
}
