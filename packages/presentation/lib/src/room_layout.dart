part of '../astra_presentation.dart';

const _orientationPolicies={'followSource':'跟随画面','followSystem':'跟随系统','landscape':'始终横屏'};
const _portraitLayouts={'balanced':'均衡','immersive':'沉浸','compatibility':'兼容'};
const _pictureModes={'complete':'完整显示','ambient':'氛围背景','balanced':'适度裁剪','cover':'铺满画面'};

Future<void> _portraitChoices(BuildContext context,Services s) async {
  await Navigator.push(context,MaterialPageRoute<void>(builder:(ctx)=>StatefulBuilder(builder:(ctx,redraw){
    final store=s.library;
    void write(String key,Object value)=>redraw(()=>store.setPreference(key,value));
    Widget flag(String key,String title) {
      final checked=preferenceRules[key]!.normalize(store.preference(key))==true;
      return _systemLine(false,title,()=>write(key,!checked),toggle:checked);
    }
    Widget choices(String key,String title,Map<String,String> options) {
      final name=preferenceRules[key]!.normalize(store.preference(key));
      return _systemLine(false,title,() async {
        final picked=await _systemChoice(ctx,false,title,options.values.toList());
        if (picked!=null && ctx.mounted) write(key,options.keys.elementAt(picked));
      },value:options[name]??options.values.first);
    }
    return _systemPanel(ctx,false,'竖屏直播和全屏方向',[
      choices('portraitFullscreenPolicy','全屏方向',_orientationPolicies),
      flag('enablePortraitStreamAdaptation','自动识别竖屏直播'),
      flag('portraitAdaptiveHeight','视频高度随画面调整'),
      choices('portraitLayoutMode','聊天区域布局',_portraitLayouts),
      choices('portraitFullscreenDisplayMode','竖屏全屏画面',_pictureModes),
      choices('portraitFullscreenDanmakuLayout','竖屏全屏弹幕',const {'rolling':'横向滚动','stacked':'左下向上滚动'}),
      flag('portraitFullscreenSwipeSwitch','竖屏全屏中央上下滑动换台'),
      const Padding(padding:EdgeInsets.all(14),child:Text('开启后，在中间三分之一上下滑动切换直播间。两侧仍可调整亮度和音量。')),
    ]);
  })));
}

extension _ResponsiveRoom on _Playing {
  void _setFull(bool next) {
    if (!mounted || full==next) return;
    if (next) _wasWide=MediaQuery.orientationOf(context)==Orientation.landscape;
    setState((){full=next;controls=true;});
    _input.resetLens();
    if (next) {
      _applyRotation();
    } else {
      unawaited(widget.s.screen?.leaveVideo(this));
    }
    _armHide();
  }
  void _applyRotation() {
    final screen=widget.s.screen;
    if (screen==null || !full || floating || widget.s.televisionLayout) return;
    final orientation=switch(widget.s.library.preference('portraitFullscreenPolicy')) {
      'followSystem'=>'system','landscape'=>'landscape',_=>_upright?'portrait':'landscape',
    };
    unawaited(screen.enterVideo(this,wasWide:_wasWide,target:orientation));
  }

  bool get _swipeRooms=>full && _upright && !seekable && widget.s.screen!=null &&
      widget.s.library.preference('portraitFullscreenSwipeSwitch')==true &&
      MediaQuery.orientationOf(context)==Orientation.portrait;

  void _moveRoom(bool forward) {
    if (!_swipeRooms || !mounted || !interruptible) return;
    final queue=RoomQueue(widget.s.library).read();
    final choices=queue.isNotEmpty?queue:widget.s.library.favorites.where((r)=>r.status==Broadcast.live).toList();
    if(choices.isEmpty || (choices.length==1 && choices.first.id==room.id)){
      notice(context,'暂无其他在播房间');
      return;
    }
    final i=choices.indexWhere((r)=>r.id==room.id);
    final index=i<0?(forward?0:choices.length-1):(i+(forward?1:-1))%choices.length;
    unawaited(switchTo(choices[index]));
  }
  Widget _videoFit(Decoder player,bool portrait) {
    if (!portrait || !_upright || widget.s.screen==null) return widget.s.display(player,fit);
    final mode=widget.s.library.preference('portraitFullscreenDisplayMode');
    final cover=room.cover;
    if (mode=='cover') return widget.s.display(player,BoxFit.cover);
    if (mode=='balanced') {
      final media=MediaQuery.sizeOf(context);
      final ratio=(_videoW/_videoH)/media.aspectRatio;
      return widget.s.display(player,ratio>.82 && ratio<1.22 ? BoxFit.cover:BoxFit.contain);
    }
    if (mode=='complete' || cover==null || MediaQuery.disableAnimationsOf(context)) {
      return widget.s.display(player,BoxFit.contain);
    }
    return Stack(fit:StackFit.expand,children:[
      RepaintBoundary(child:ImageFiltered(imageFilter:ui.ImageFilter.blur(sigmaX:18,sigmaY:18),
        child:_VisibleCover(widget.s.covers,cover,160))),
      const ColoredBox(color:Colors.black54),
      widget.s.display(player,BoxFit.contain),
    ]);
  }

  Widget _phoneLayout()=>LayoutBuilder(builder:(context,c) {
    final available=c.maxHeight-154;
    final store=widget.s.library;
    final mode=store.preference('portraitLayoutMode');
    final adapt=_upright && store.preference('portraitAdaptiveHeight')!=false &&
        mode!='compatibility' && c.maxHeight>400 && c.maxWidth<c.maxHeight;
    if (!adapt) {
      return Column(children:[
        if (available>84) SizedBox(height:math.min(available,c.maxWidth*9/16),child:video(false)),
        Expanded(child:panel()),
      ]);
    }
    final low=math.min(250.0,c.maxHeight-140);
    final high=(c.maxHeight*.68).clamp(low,c.maxHeight-120).toDouble();
    final middle=(c.maxHeight*.44).clamp(low,high).toDouble();
    final opened=_chatShare==null?(mode=='immersive'?low:middle):
        (c.maxHeight*_chatShare!).clamp(low,high).toDouble();
    void move(double next)=>setState(()=>_chatShare=next.clamp(low,high)/c.maxHeight);
    void snap(double v) {
      final positions=[low,middle,high];
      final actual=(_chatShare??(opened/c.maxHeight))*c.maxHeight;
      if(v.abs()>480) {
        move(v>0?(actual>middle+5?middle:low):(actual<middle-5?middle:high));
        return;
      }
      move(positions.reduce((a,b)=>(actual-a).abs()<(actual-b).abs()?a:b));
    }
    return Column(children:[
      Expanded(child:video(false)),
      Semantics(label:'调整聊天区域',onIncrease:()=>move(high),onDecrease:()=>move(low),
        child:GestureDetector(behavior:HitTestBehavior.opaque,
          onVerticalDragUpdate:(e)=>move((_chatShare??(opened/c.maxHeight))*c.maxHeight-e.delta.dy),
          onVerticalDragEnd:(e)=>snap(e.primaryVelocity??0),
          onTap:()=>move(opened>=middle-1?low:middle),
          child:SizedBox(height:32,child:Center(child:Container(height:4,width:44,
            decoration:BoxDecoration(color:Theme.of(context).colorScheme.outlineVariant,
              borderRadius:BorderRadius.circular(8))))))),
      SizedBox(height:opened-32,child:panel()),
    ]);
  });

  Widget _wideLayout()=>LayoutBuilder(builder:(context,bounds){
    final bottom=widget.s.library.preference('livePlayWideFooter')!=false;
    final current=session.info;
    final route=current?.routes.keys.toList().indexOf(current.currentRoute)??-1;
    final quality=current!=null && session.selected<current.lines.length && session.selected>=0?
        current.lines[session.selected].quality:'画质';
    final strip=Material(color:Theme.of(context).colorScheme.surfaceContainerLow,
      child:SizedBox(height:52,child:SingleChildScrollView(scrollDirection:Axis.horizontal,
        padding:const EdgeInsets.symmetric(horizontal:8),child:Row(children:[
          _AudienceLine(conversation,room.started),
          TextButton(onPressed:()=>menu(RoomAction.quality),child:Text(quality)),
          TextButton(onPressed:()=>menu(RoomAction.lines),child:Text('线路 '+(route<0?
              session.selected+1:route+1).toString())),
        ]))));
    return Row(children:[
      Expanded(child:Column(children:[
        Expanded(child:Stack(fit:StackFit.expand,children:[
          video(false),
          if(controls) Align(alignment:const Alignment(1,.45),child:Material(
            color:Colors.black54,borderRadius:BorderRadius.circular(16),
            child:IconButton(color:Colors.white,tooltip:_collapsed?'展开聊天':'收起聊天',
              icon:Icon(_collapsed?Icons.chevron_left:Icons.chevron_right),
              onPressed:()=>setState(()=>_collapsed=!_collapsed)))),
        ])),
        if (bottom) strip,
      ])),
      if (!_collapsed) SizedBox(width:(bounds.maxWidth*.3).clamp(306.0,448.0).toDouble(),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(!bottom) strip,Expanded(child:panel()),
        ])),
    ]);
  });

  Widget _desktopVolume()=>SizedBox(width:211,child:Row(children:[
    IconButton(icon:Icon(muted?Icons.volume_off:Icons.volume_up,color:Colors.white),
      tooltip:muted?'取消静音':'静音',onPressed:(){
        setState(()=>muted=!muted);
        unawaited(applyVolume());
        _armHide();
      }),
    Expanded(child:Slider(value:muted?0.0:volume,max:150,activeColor:Colors.white,
      inactiveColor:Colors.white38,
      onChangeStart:(_){dragging=true;_hide?.cancel();},
      onChanged:(v){
        setState((){volume=v;muted=false;});
        unawaited(applyVolume());
      },
      onChangeEnd:(_){dragging=false;rememberVolume();_armHide();})),
    SizedBox(width:46,child:FittedBox(fit:BoxFit.scaleDown,
        child:Text((muted?0:volume.round()).toString()+'%',style:const TextStyle(color:Colors.white,fontSize:13)))),
  ]));
}

class _AudienceLine extends StatefulWidget {
  const _AudienceLine(this.chat,this.start);
  final ChatSession chat;
  final DateTime? start;
  @override
  State<_AudienceLine> createState()=>_AudienceLineState();
}
class _AudienceLineState extends State<_AudienceLine> {
  late final Timer timer;
  String _value() {
    final start=widget.start;
    final elapsed=start==null?null:DateTime.now().difference(start);
    return [
      for(final metric in widget.chat.audience.entries) metric.key+' '+metric.value.toString(),
      if (elapsed!=null && !elapsed.isNegative) '已播 '+FollowRoomCard.elapsed(elapsed),
    ].join('   ');
  }
  late String text=_value();
  @override
  void initState(){
    super.initState();
    timer=Timer.periodic(const Duration(seconds:1),(_){
      final next=_value();
      if (mounted && text!=next) setState(()=>text=next);
    });
  }
  @override
  void didUpdateWidget(_AudienceLine old){
    super.didUpdateWidget(old);
    text=_value();
  }
  @override
  void dispose(){timer.cancel();super.dispose();}
  @override
  Widget build(BuildContext context)=>text.isEmpty?const SizedBox.shrink():
    Padding(padding:const EdgeInsets.symmetric(horizontal:8),child:Text(text,
      style:Theme.of(context).textTheme.bodySmall));
}
