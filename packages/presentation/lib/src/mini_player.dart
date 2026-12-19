part of '../astra_presentation.dart';

enum _Edge { left,right }

final class _MiniBounds {
  _MiniBounds(this.area,this.ratio,String size) {
    final scale=switch(size) {'small'=>.8,'large'=>1.25,_=>1.0};
    final base=area.shortestSide*.56;
    final nominal=base.clamp(220.0,360.0)*scale;
    unit=ratio>=1?nominal:math.max(120.0,nominal*1.2*ratio);
    maxWidth=math.max(0.0,math.min(area.width-16,(area.height-16)*ratio));
    minWidth=math.min(maxWidth,ratio>=1?160.0:120.0);
  }
  final Size area;
  final double ratio;
  late final double minWidth,maxWidth,unit;
  Size fit(double scale) {
    final w=(unit*scale).clamp(minWidth,maxWidth).toDouble();
    return Size(w,w/ratio);
  }
  Offset inside(Offset point,Size size) => Offset(
      point.dx.clamp(8.0,math.max(8.0,area.width-size.width-8)).toDouble(),
      point.dy.clamp(8.0,math.max(8.0,area.height-size.height-8)).toDouble());
}

class _MiniPlayer extends StatefulWidget {
  const _MiniPlayer({required this.revision,required this.library,required this.ratio,required this.label,
    required this.playing,required this.muted,required this.failed,
    required this.play,required this.volume,required this.close,required this.restore,
    required this.child});
  final Library library;
  final int revision;
  final double ratio;
  final String label;
  final bool playing,muted,failed;
  final VoidCallback play,volume,close,restore;
  final Widget child;
  @override
  State<_MiniPlayer> createState()=>_MiniPlayerState();
}

class _MiniPlayerState extends State<_MiniPlayer> {
  Offset? _saved,_gestureOrigin;
  Offset _initialFocal=Offset.zero;
  Size _initialSize=Size.zero;
  late double _factor;
  late String _preset;
  double? _gestureRatio;
  _Edge? _edge;
  bool _controls=true;
  Timer? _hide;
  String get _scaleKey=>widget.ratio<1?'floatWindowPortraitScale':'floatWindowLandscapeScale';
  double _readFactor()=>(preferenceRules[_scaleKey]!.normalize(widget.library.preference(_scaleKey)) as num).toDouble();

  @override
  void initState(){
    super.initState();
    _readSettings();
    _delay();
  }

  void _readSettings(){
    _edge=null;
    _saved=null;
    _factor=_readFactor();
    _preset=preferenceRules['floatWindowSize']!.normalize(widget.library.preference('floatWindowSize')) as String;
    final value=widget.library.preference('floatWindowPosition');
    if (value is String && value.length<80) {
      final parts=value.split(',');
      if (parts.length==2) {
        final x=double.tryParse(parts.first),y=double.tryParse(parts.last);
        final side=_Edge.values.asNameMap()[parts.first];
        if (y!=null && y.isFinite && (side!=null || x!=null && x.isFinite)) {
          _edge=side;
          _saved=Offset(x??(side==_Edge.left?0:1),y);
        }
      }
    }
  }
  @override
  void didUpdateWidget(_MiniPlayer previous) {
    super.didUpdateWidget(previous);
    if (previous.revision!=widget.revision) _readSettings();
    if ((previous.ratio<1)!=(widget.ratio<1)) {
      _factor=_readFactor();
      _gestureOrigin=null;
    }
    if (previous.playing!=widget.playing || previous.failed!=widget.failed) {
      _controls=true;
      _delay();
    }
  }
  void _delay(){
    _hide?.cancel();
    if (widget.playing && _controls) _hide=Timer(const Duration(seconds:4),(){
      if (mounted && !MediaQuery.accessibleNavigationOf(context)) setState(()=>_controls=false);
    });
  }
  @override
  void dispose(){_hide?.cancel();super.dispose();}

  void _write() {
    final value=_saved;
    if (value==null) return;
    final data=<String,Object>{
      _scaleKey:_factor,
      'floatWindowPosition':(_edge?.name??value.dx.toStringAsFixed(4))+','+value.dy.toStringAsFixed(4),
    };
    try {
      final store=widget.library;
      if (store is PreferenceBatch) {
        (store as PreferenceBatch).setPreferences(data);
      } else {
        data.forEach(store.setPreference);
      }
    } catch (_) { /* Keep the current placement for this room. */ }
  }
  void _place(Offset point,Size area){
    if (!area.isEmpty) _saved=Offset(point.dx/area.width,point.dy/area.height);
  }
  void _toggleEdge(_Edge? side) {
    setState((){
      _edge=side;
      _controls=true;
      if (_saved!=null && side!=null) _saved=Offset(side==_Edge.left?0:1,_saved!.dy);
    });
    _write();
    _delay();
  }

  Widget _actions(double width) {
    Widget action(String label,IconData icon,VoidCallback tap) =>
        Expanded(child:IconButton(tooltip:ClientWords.of(context,label),onPressed:(){
          tap();
          if (mounted) _delay();
        },padding:EdgeInsets.zero,visualDensity:VisualDensity.compact,
        icon:Icon(icon,color:Colors.white,size:20)));
    final expand=action('恢复直播间',AstraIcons.full,widget.restore);
    final play=action(widget.failed?'重试':widget.playing?'暂停':'播放',
        widget.failed?AstraIcons.refresh:widget.playing?AstraIcons.playActive:AstraIcons.play,widget.play);
    final volume=action(widget.muted?'取消静音':'静音',
        widget.muted?AstraIcons.sound:AstraIcons.soundActive,widget.volume);
    final close=action('关闭小窗',Icons.close,widget.close);
    return Material(color:const Color(0xc011151e),child:width<154?
      Column(mainAxisSize:MainAxisSize.min,children:[
        SizedBox(height:37,child:Row(children:[play,volume])),
        SizedBox(height:37,child:Row(children:[expand,close])),
      ]): SizedBox(height:40,child:Row(children:[expand,play,volume,close])));
  }

  Widget _content(_MiniBounds bounds) {
    final area=bounds.area,size=bounds.fit(_factor);
    final frac=_saved;
    final position=bounds.inside(frac==null?
        Offset(area.width-size.width-12,area.height-size.height-12):Offset(frac.dx*area.width,frac.dy*area.height),size);
    final side=_edge;
    final collapsed=side!=null || size.width<112 || size.height<76;
    final left=(side??_Edge.right)==_Edge.left;
    final handle=math.min(44.0,area.width);
    final handleTop=position.dy.clamp(0.0,math.max(0.0,area.height-58)).toDouble();
    // Keep the platform view attached while tucked against an edge. Ticker
    // suspension alone is safe for the decoder, offstaging a SurfaceView is not.
    return Stack(clipBehavior:Clip.hardEdge,children:[
      Positioned(left:collapsed?(left?-size.width-10:area.width+10):position.dx,top:position.dy,
        width:size.width,height:size.height,child:ExcludeSemantics(excluding:collapsed,
          child:TickerMode(enabled:!collapsed,child:RepaintBoundary(child:Material(
            elevation:7,color:Colors.black,shadowColor:Colors.black87,
            borderRadius:BorderRadius.circular(15),clipBehavior:Clip.antiAlias,
            child:GestureDetector(behavior:HitTestBehavior.opaque,
              onTap:(){
                setState(()=>_controls=!_controls);
                _delay();
              },
              onDoubleTap:widget.restore,
              onLongPress:(){
                _place(position,area);
                _toggleEdge(position.dx+size.width/2<area.width/2?_Edge.left:_Edge.right);
              },
              onScaleStart:(event) {
                _hide?.cancel();
                _initialFocal=event.focalPoint;
                _initialSize=size;
                _gestureOrigin=position;
                _gestureRatio=widget.ratio;
              },
              onScaleUpdate:(event) {
                final start=_gestureOrigin;
                if (start==null || _gestureRatio!=widget.ratio || !event.scale.isFinite) return;
                final next=bounds.fit(_initialSize.width/bounds.unit*event.scale);
                final center=start+event.focalPoint-_initialFocal+
                  Offset((_initialSize.width-next.width)/2,(_initialSize.height-next.height)/2);
                setState((){
                  if ((event.scale-1).abs()>.005) _factor=(next.width/bounds.unit).clamp(.25,4).toDouble();
                  _place(bounds.inside(center,next),area);
                });
              },
              onScaleEnd:(event) {
                if (_gestureOrigin==null || _gestureRatio!=widget.ratio) return;
                _gestureOrigin=null;
                final point=_saved;
                if (point!=null) {
                  final speed=event.velocity.pixelsPerSecond.dx;
                  if (speed.abs()>740 && (speed<0 && point.dx*area.width<20 ||
                      speed>0 && point.dx*area.width+bounds.fit(_factor).width>area.width-20)) {
                    _toggleEdge(speed<0?_Edge.left:_Edge.right);
                    return;
                  }
                  _write();
                }
                _delay();
              },
              child:Stack(fit:StackFit.expand,children:[
                widget.child,
                if (_controls && widget.label.isNotEmpty && size.height>=128)
                  Positioned(left:0,top:0,right:0,child:IgnorePointer(child:DecoratedBox(
                    decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,
                      end:Alignment.bottomCenter,colors:[Colors.black87,Colors.transparent])),
                    child:Padding(padding:const EdgeInsets.all(9),child:Text(widget.label,maxLines:1,
                      overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,color:Colors.white)))))),
                if (_controls || !widget.playing)
                  Align(alignment:Alignment.bottomCenter,child:_actions(size.width)),
              ]))))))),
      if (collapsed) Positioned(left:left?0:area.width-handle,top:handleTop,
        width:handle,height:math.min(58.0,area.height),child:Material(
          color:const Color(0xf0222a39),borderRadius:BorderRadius.horizontal(
              left:Radius.circular(left?0:14),right:Radius.circular(left?14:0)),
          child:GestureDetector(onVerticalDragUpdate:(event){
            final top=(handleTop+event.delta.dy).clamp(0.0,math.max(0.0,area.height-58)).toDouble();
            setState(()=>_place(Offset(left?0:area.width,top),area));
          },onVerticalDragEnd:(_)=>_write(),
          child:IconButton(tooltip:ClientWords.of(context,'展开小窗'),onPressed:(){
            if (side==null) {widget.restore();return;}
            _toggleEdge(null);
          },icon:Icon(left?Icons.chevron_right:Icons.chevron_left,color:Colors.white))))),
    ]);
  }
  @override
  Widget build(BuildContext context){
    final media=MediaQuery.of(context);
    final inset=math.max(media.viewInsets.bottom,media.viewPadding.bottom+68);
    return SafeArea(bottom:false,child:Padding(padding:EdgeInsets.only(bottom:inset),
        child:LayoutBuilder(builder:(_,box)=>_content(_MiniBounds(box.biggest,widget.ratio,_preset)))));
  }
}

bool _usesSystemPip(Library store)=>
    (store.preference('useSystemPip')??store.preference('autoPip'))==true;

Widget _miniSettings(BuildContext context,Services s,VoidCallback changed) {
  const sizes={'small':'小','medium':'中','large':'大'};
  final library=s.library;
  final android=s.operatingSystem=='android' && s.window is OverlayOptions;
  final apple=s.operatingSystem=='ios' && s.window.canFloat;
  final supportsSystem=android || apple;
  return ListTile(leading:Icon(supportsSystem && _usesSystemPip(library)
        ? AstraIcons.pipActive : AstraIcons.pip),
    title:const AstraText('小窗大小与位置'),
    subtitle:Text(ClientWords.of(context,sizes[library.preference('floatWindowSize')]??'中')+' · '+
        ClientWords.of(context,supportsSystem && _usesSystemPip(library)?'系统画中画':'应用内小窗')),
    onTap:() async {
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(page)=>StatefulBuilder(
        builder:(page,redraw){
          void save(String key,Object value) {
            library.setPreference(key,value);
            redraw((){});
          }
          String word(String label)=>ClientWords.of(page,label);
          final adapter=s.window;
          final system=supportsSystem && _usesSystemPip(library);
          return _systemPanel(page,false,ClientWords.of(page,'小窗播放'),[
            _systemLine(false,'应用内小窗大小',() async {
              final index=await _systemChoice(page,false,word('小窗大小'),sizes.values.map(word).toList());
              if (index!=null && page.mounted) {
                save('floatWindowSize',sizes.keys.elementAt(index));
                save('floatWindowLandscapeScale',1.0);
                save('floatWindowPortraitScale',1.0);
              }
            },value:word(sizes[library.preference('floatWindowSize')]??'中')),
            _systemLine(false,'重置小窗位置与缩放',(){
              save('floatWindowPosition','');
              save('floatWindowLandscapeScale',1.0);
              save('floatWindowPortraitScale',1.0);
              notice(page,word('下次进入小窗时使用默认位置和缩放'));
            },value:word('拖动移位，双指缩放，长按收至屏幕边缘。')),
            if (supportsSystem) ...[
              _systemLine(false,'优先使用系统画中画',(){
                if (apple && system) save('autoPip',false);
                save('useSystemPip',!system);
              },toggle:system,value:apple
                  ?word('下次进房或换线后生效。系统画中画仅显示视频，应用内小窗保留弹幕。')
                  :word('离开直播间时仍可使用应用内小窗。')),
              if (android && adapter is OverlayOptions && !system)
                _systemLine(false,'跨应用悬浮窗',() async {
                  final enabled=await (adapter as OverlayOptions).allowed();
                  if (!page.mounted) return;
                  final choice=await _systemChoice(page,false,word(enabled?'已允许悬浮窗':'悬浮窗权限'),
                      [word('取消'),word('打开系统设置')],info:library.preference('floatOverlayTipShown')==true
                              ?word('可在系统设置中允许或关闭跨应用悬浮窗。')
                              :word('仅在开启离开应用时进入小窗后，才会在其他应用上方显示视频。未授权时优先尝试系统画中画。'));
                  if (choice==1 && page.mounted) {
                    library.setPreference('floatOverlayTipShown',true);
                    if (!await (adapter as OverlayOptions).manage() && page.mounted) {
                      notice(page,word('请在系统应用设置中管理悬浮窗权限'));
                    }
                  }
                },value:word('仅播放视频，返回应用后收回悬浮窗。')),
            ],
          ]);
        })));
      if (context.mounted) changed();
    });
}
