part of '../astra_presentation.dart';

typedef WallpaperItem = ({String title,Uri preview,Uri original});

/// Immutable draft. Asset IDs are local catalogue keys, never arbitrary paths.
/// A draft only becomes current after the user confirms its preview.
final class WallpaperScene {
  const WallpaperScene(this.kind,this.id,{this.image,this.video,this.source='',
      this.fit=BoxFit.cover,this.mask=.35,this.blur=0});
  final String kind,id,source;
  final ImageProvider? image;
  final Uri? video;
  final BoxFit fit;
  final double mask,blur;
  WallpaperScene display({BoxFit? fit,double? mask,double? blur}) =>
      WallpaperScene(kind,id,image:image,video:video,source:source,
          fit:fit??this.fit,mask:mask??this.mask,blur:blur??this.blur);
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

class _WallpaperLayer extends StatelessWidget {
  const _WallpaperLayer(this.s,this.scene,{this.preview=false});
  final Services s;
  final WallpaperScene scene;
  final bool preview;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final swatch = _swatches[scene.id];
    final onTop = ModalRoute.isCurrentOf(context) != false && TickerMode.of(context);
    Widget surface;
    if (scene.video != null) {
      surface = onTop && (!MediaQuery.disableAnimationsOf(context) || preview)
          ? _WallpaperMovie(s,scene.video!,scene.fit,key:ValueKey(scene.id))
          : const SizedBox.expand();
    } else if (scene.image != null) {
      surface = Image(image:scene.image!,fit:scene.fit,excludeFromSemantics:true,
        filterQuality:FilterQuality.low,errorBuilder:(_,_,_) => const SizedBox.expand());
    } else {
      final hex = int.tryParse(scene.id,radix:16);
      surface = swatch != null ? DecoratedBox(decoration:BoxDecoration(
          gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
              colors:[Color(swatch.$2),Color(swatch.$3)]))) :
          ColoredBox(color:hex==null ? scheme.surface : Color(hex|0xff000000));
    }
    if (scene.blur > 0 && scene.image != null) {
      surface = ClipRect(child:ImageFiltered(
        imageFilter:ui.ImageFilter.blur(sigmaX:scene.blur,sigmaY:scene.blur,tileMode:ui.TileMode.clamp),
        child:surface));
    }
    final strength = MediaQuery.highContrastOf(context) && !preview ? math.max(.82,scene.mask) : scene.mask;
    return RepaintBoundary(child:IgnorePointer(child:Stack(fit:StackFit.expand,children:[
      ColoredBox(color:scheme.surface),surface,
      ColoredBox(color:scheme.surface.withValues(alpha:strength)),
    ])));
  }
}

class _WallpaperMovie extends StatefulWidget {
  const _WallpaperMovie(this.s,this.uri,this.fit,{super.key});
  final Services s;
  final Uri uri;
  final BoxFit fit;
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
            await next._open();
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

  Future<void> present(NavigatorState navigator,MaterialPageRoute<void> route) async {
    try {
      await hold();
      if (!navigator.mounted) return;
      await navigator.push<void>(route);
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
  StreamSubscription<void>? _loop;
  StreamSubscription<Failure>? _failure;
  late final AppLifecycleListener _life;
  late final _pool=_handoff(widget.s);
  bool _broken=false,_done=false,_rewinding=false;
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

  Future<void> _open() async {
    if (!_pool.owns(this)) return;
    final decoder=widget.s.player();
    _video=decoder;
    setState(() {});
    _failure=decoder.failures.listen((_) {
      if (decoder==_video) _failed();
    });
    await decoder.volume(0);
    if (!_pool.owns(this)) return;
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
  }

  void _failed() {
    if (!_usable) return;
    setState(()=>_broken=true);
    _pool.request(this,false);
  }

  Future<void> _release() async {
    final previous=_video;
    _video=null;
    _rewinding=false;
    if (!_done && mounted) setState(() {});
    _failure?.cancel().ignore();
    _loop?.cancel().ignore();
    _failure=null;
    _loop=null;
    await previous?.close();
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
    if (_broken) return const Center(child:Text('视频背景播放失败'));
    return player==null ? const SizedBox.expand() : widget.s.display(player,widget.fit);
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
  WallpaperShelf get shelf => widget.s.wallpapers;
  WallpaperScene? _draft;
  @override
  void initState() { super.initState(); _draft=shelf.current(); }
  bool _saving=false, _loading=false, _modified=false;
  String? _message;

  String _label(WallpaperScene? scene) {
    if(scene==null) return '跟随主题';
    return _swatches[scene.id]?.$1 ?? (scene.source.isNotEmpty ? scene.source :
        scene.video==null?'图片背景':'视频背景');
  }

  @override
  void dispose() {
    if (_modified && !_saving) unawaited(shelf.discard(_draft));
    super.dispose();
  }

  Future<void> _load(Future<WallpaperScene?> Function() pick) async {
    if (_loading || _saving) return;
    setState(() { _loading=true; _message=null; });
    try {
      final next=await pick();
      if (next == null) return;
      if (!mounted) { await shelf.discard(next); return; }
      final prior=_draft;
      final saved=shelf.current();
      setState(() {
        _modified=true;
        _draft=next.display(fit:prior?.fit ?? saved?.fit,mask:prior?.mask ?? saved?.mask,
            blur:prior?.blur ?? saved?.blur);
      });
      if (prior?.id!=next.id) await shelf.discard(prior);
    } on Failure catch (e) {
      if (mounted) setState(()=>_message=e.description);
    } on FormatException catch (e) {
      if (mounted) setState(()=>_message=e.message);
    } catch (_) {
      if (mounted) setState(()=>_message='读取背景失败，请检查文件格式或存储空间');
    } finally {
      if(mounted) setState(()=>_loading=false);
    }
  }

  Future<void> _save() async {
    if (!_modified || _loading || _saving) return;
    setState(()=>_saving=true);
    try {
      await shelf.commit(_draft);
      _modified=false;
      if(mounted) Navigator.pop(context,true);
    } catch (_) {
      if(mounted) setState(() { _saving=false; _message='背景保存失败，原设置已保留'; });
    }
  }

  Future<WallpaperScene?> _colors() => showDialog<WallpaperScene>(
    context:context,builder:(ctx)=>AlertDialog(
      title:const Text('纯色与渐变'),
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
              const SizedBox(width:6),Flexible(child:Text(entry.value.$1,maxLines:1)),
              if(entry.key==_draft?.id) const Icon(Icons.check,size:16),
            ]))),
        ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消'))],
    ));

  Future<WallpaperScene?> _url() async {
    String address='';
    final input=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('网络图片'),
      content:TextField(autofocus:true,keyboardType:TextInputType.url,
        autocorrect:false,enableSuggestions:false,maxLength:4096,
        decoration:const InputDecoration(labelText:'HTTPS 原图地址',helperText:'仅下载当前图片，不保存地址'),
        onChanged:(v)=>address=v.trim(),onSubmitted:(v)=>Navigator.pop(ctx,v.trim())),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,address),child:const Text('预览'))],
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
      title:const Text('恢复主题背景？'),
      content:const Text('点击应用后清除已保存的背景副本，原文件会保留。'),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
        TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('恢复'))],
    ));
    if (!mounted || confirmed!=true) return;
    final old=_draft;
    setState((){ _draft=null; _modified=true; _message=null; });
    await shelf.discard(old);
  }

  void _adjust(WallpaperScene scene) {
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
    return SingleChildScrollView(padding:const EdgeInsets.symmetric(vertical:8),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(needsMedia || needsScene) mark(pending!,ListTile(
          title:Text(needsMedia?'图片适配方式':pending=='clear'?'清除背景':'主题遮罩'),
          subtitle:Text(needsMedia?'先选择图片或视频，随后可调整适配方式。':
              pending=='clear'?'当前没有设置背景。':'先选择背景，随后可调整遮罩。'))),
        for(final option in <(String,IconData,String,Future<WallpaperScene?> Function())>[
          ('color',Icons.palette_outlined,'纯色与渐变',_colors),
          ('library',Icons.collections_outlined,'壁纸图库',_library),
          ('local',Icons.add_photo_alternate_outlined,'本地图片',()=>shelf.pick(video:false)),
          ('url',Icons.link,'网络图片',_url),
          ('video',Icons.movie_outlined,'视频壁纸',()=>shelf.pick(video:true)),
          ('phone',Icons.qr_code_2,'手机发送',()=>shelf.receive(context)),
        ])
          mark(option.$1,ListTile(autofocus:pending==null && option.$1=='color',
              enabled:!_loading && !_saving,leading:Icon(option.$2),
              title:Text(option.$3),onTap:()=>_load(option.$4))),
        if(draft!=null)...[
          const Divider(),
          if(media) mark('fit',ListTile(title:const Text('适配方式'),trailing:DropdownButton<BoxFit>(
              value:draft.fit,items:[for(final e in _fits.entries) DropdownMenuItem(value:e.key,child:Text(e.value))],
              onChanged:(v) { if(v!=null) _adjust(draft.display(fit:v)); }))),
          mark('mask',ListTile(title:Text('遮罩浓度  '+(draft.mask*100).round().toString()+'%'),
            subtitle:Slider(value:draft.mask,divisions:20,onChanged:(v)=>_adjust(draft.display(mask:v))))),
          if(draft.image!=null)
            ListTile(title:Text('模糊程度  '+draft.blur.round().toString()),
              subtitle:Slider(max:48,divisions:24,value:draft.blur,
                onChanged:(v)=>_adjust(draft.display(blur:v)))),
          if(draft.video!=null) const Padding(padding:EdgeInsets.symmetric(horizontal:16),
            child:Text('视频静音循环。进入直播间或切到后台后停止播放。')),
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
          Align(alignment:Alignment.bottomLeft,child:Container(
              padding:const EdgeInsets.all(12),color:Colors.black54,
              child:Text((_modified?'预览 · ':'当前背景 · ')+_label(draft),
                style:const TextStyle(color:Colors.white),maxLines:2,overflow:TextOverflow.ellipsis))),
        ])));
    return PopScope(canPop:!_saving,child:Scaffold(
      appBar:AppBar(title:const AstraText('背景设置'),actions:[
        Padding(padding:const EdgeInsets.only(right:12),child:FilledButton(
          onPressed:!_modified||_saving||_loading?null:_save,child:const AstraText('应用')))]),
      body:SafeArea(child:Column(children:[
        if(_loading || _saving) const LinearProgressIndicator(),
        if(_message case final message?) Padding(padding:const EdgeInsets.all(8),
            child:Text(message,style:TextStyle(color:Theme.of(context).colorScheme.error))),
        Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),
          child:LayoutBuilder(builder:(_,c) {
            final wide=c.maxWidth>=640;
            if(wide) return Row(children:[
              SizedBox(width:(c.maxWidth*.37).clamp(296.0,392.0).toDouble(),child:_options()),
              const SizedBox(width:12),Expanded(child:AspectRatio(aspectRatio:16/9,child:preview))]);
            return Column(children:[
              SizedBox(height:math.min(c.maxHeight*.35,c.maxWidth*9/16),width:c.maxWidth,child:preview),
              Expanded(child:_options())]);
          }))),
      ])),
    ));
  }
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
      if (ticket==revision) error='图库列表读取失败 · '+e.description;
    } on FormatException catch (e) {
      if (ticket==revision) error=e.message;
    } catch (_) {
      if (ticket==revision) error='图库列表连接失败，请检查网络或更换图库';
    } finally {
      if(mounted && ticket==revision) setState(()=>busy=false);
    }
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(category=='每日一图'?'必应每日一图':'Wallhaven · '+category),
      actions:[IconButton(tooltip:'重新加载',onPressed:busy?null:()=>_load(replace:true),icon:const Icon(Icons.refresh))]),
    body:SafeArea(child:Column(children:[
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        for(final tab in _tabs) Padding(padding:const EdgeInsets.symmetric(horizontal:4),
          child:ChoiceChip(label:Text(tab),selected:category==tab,autofocus:tab==_tabs.first,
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
              Image.network(item.preview.toString(),cacheWidth:420,fit:BoxFit.cover,
                excludeFromSemantics:true,errorBuilder:(_,_,_)=>const Center(
                  child:Text('缩略图失败，仍可预览原图',textAlign:TextAlign.center))),
              Align(alignment:Alignment.bottomLeft,child:Container(color:Colors.black54,width:double.infinity,
                padding:const EdgeInsets.all(7),child:Text(item.title,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:Colors.white,fontSize:12)))),
              Material(color:Colors.transparent,child:InkWell(
                focusColor:Theme.of(context).colorScheme.primary.withValues(alpha:.48),
                onTap:()=>Navigator.pop(context,item))),
            ]));
        })),
      if(busy) const LinearProgressIndicator() else if(error!=null || more || items.isEmpty)
        TextButton(onPressed:()=>_load(replace:items.isEmpty),child:Text(
          error!=null?error!+' · 重试':items.isEmpty?'暂无图片 · 重新加载':'加载更多')),
    ])),
  );
}
