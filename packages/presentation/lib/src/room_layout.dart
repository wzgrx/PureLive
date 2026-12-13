part of '../astra_presentation.dart';

String _fullDirection(Library store) {
  final value=store.preference('portraitFullscreenPolicy');
  if (_orientationPolicies.containsKey(value)) return value as String;
  return store.preference('enableRotateScreen')==true ? 'followSystem' : 'followSource';
}

const _orientationPolicies={'followSource':'跟随画面','followSystem':'跟随系统','landscape':'始终横屏'};
const _portraitLayouts={'balanced':'均衡','immersive':'沉浸','compatibility':'兼容'};
const _pictureModes={'complete':'完整显示','ambient':'氛围背景','balanced':'适度裁剪','cover':'铺满画面'};

Future<void> _portraitChoices(BuildContext context,Services s,{RoomPicture? current}) async {
  await Navigator.push(context,MaterialPageRoute<void>(builder:(ctx)=>StatefulBuilder(builder:(ctx,redraw){
    final store=s.library;
    void write(String key,Object value) {
      try {
        if (key=='rememberPortraitRoomOverride' && current!=null && current.portable) {
          current.choose(current.choice,keep:value==true);
        } else {
          store.setPreference(key,value);
        }
        redraw((){});
      } catch (_) {
        notice(ctx,'方向设置保存失败');
      }
    }
    Widget flag(String key,String title) {
      final checked=preferenceRules[key]!.normalize(store.preference(key))==true;
      return _systemLine(false,title,()=>write(key,!checked),toggle:checked);
    }
    Widget choices(String key,String title,Map<String,String> options) {
      final name=key=='portraitFullscreenPolicy' ? _fullDirection(store) :
          preferenceRules[key]!.normalize(store.preference(key));
      return _systemLine(false,title,() async {
        final picked=await _systemChoice(ctx,false,title,options.values.toList());
        if (picked!=null && ctx.mounted) write(key,options.keys.elementAt(picked));
      },value:options[name]??options.values.first);
    }
    return _systemPanel(ctx,false,'竖屏直播和全屏方向',[
      choices('portraitFullscreenPolicy','全屏方向',_orientationPolicies),
      flag('enablePortraitStreamAdaptation','自动识别竖屏直播'),
      flag('portraitAdaptiveHeight','视频高度随画面调整'),
      flag('portraitPipFollowSource','小窗比例跟随竖屏画面'),
      flag('rememberPortraitRoomOverride','记住房间画面方向'),
      flag('showPortraitDiagnostics','显示画面识别信息'),
      _systemLine(false,'重置所有房间方向',() async {
        final result=await _systemChoice(ctx,false,'清除已记住和本次使用的房间方向？',['取消','重置为自动识别']);
        if (result!=1 || !ctx.mounted) return;
        try {
          RoomPicture.reset(store);
        } catch (_) {
          notice(ctx,'房间方向重置失败');
          return;
        }
        if (current!=null) current.choice=RoomAxis.automatic;
        redraw((){});
        notice(ctx,'已重置房间画面方向');
      },icon:Icons.restart_alt),
      choices('portraitLayoutMode','聊天区域布局',_portraitLayouts),
      choices('portraitFullscreenDisplayMode','竖屏全屏画面',_pictureModes),
      choices('portraitFullscreenDanmakuLayout','竖屏全屏弹幕',const {'rolling':'横向滚动','stacked':'左下向上滚动'}),
      flag('portraitFullscreenSwipeSwitch','竖屏全屏中央上下滑动换台'),
      const Padding(padding:EdgeInsets.all(14),child:Text('开启后，在中间三分之一上下滑动切换直播间。两侧仍可调整亮度和音量。')),
    ]);
  })));
}

extension _ResponsiveRoom on _Playing {
  String get _axisDescription {
    final measured=_videoW>1 && _videoH>1;
    final label=measured?_videoW.toString()+' × '+_videoH.toString():'等待画面尺寸';
    final auto=_roomPicture.choice==RoomAxis.automatic;
    if (!measured && auto) return label;
    return label+' · '+(auto?'自动':'指定')+(_upright?'竖屏':'横屏');
  }

  Future<void> _selectRoomAxis(BuildContext parent) async {
    final picture=_roomPicture;
    await _roomSheet<void>(parent,StatefulBuilder(builder:(ctx,redraw) {
      void apply(RoomAxis value,{bool? remember}) {
        if (!mounted || room.id!=picture.id || !ctx.mounted) return;
        try {
          picture.choose(value,keep:remember);
        } catch (e) {
          notice(ctx,e is Failure?e.description:'房间设置保存失败');
          return;
        }
        setState((){ _chatShare=null; });
        _publishPlayback();
        if (full) _applyRotation();
        if (remember==null) {
          Navigator.pop(ctx);
        } else {
          redraw((){});
        }
      }
      return SingleChildScrollView(padding:const EdgeInsets.all(12),child:Column(children:[
        Row(children:[
          Expanded(child:Text('画面识别',style:Theme.of(ctx).textTheme.titleMedium)),
          IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
        ]),
        Align(alignment:Alignment.centerLeft,child:Text(_axisDescription,
          style:Theme.of(ctx).textTheme.bodySmall)),
        for (final value in RoomAxis.values)
          ListTile(dense:true,selected:value==picture.choice,autofocus:value==picture.choice,
            title:Text(value.title),onTap:()=>apply(value),
            trailing:value==picture.choice?const Icon(Icons.check):null),
        if (picture.portable) SwitchListTile(title:const Text('记住这个房间'),
          value:picture.remember,onChanged:(v)=>apply(picture.choice,remember:v)),
      ]));
    }),width:370,label:'关闭画面识别');
  }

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
    final orientation=switch(_fullDirection(widget.s.library)) {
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
    final choices=_activeGroup??(queue.isNotEmpty?queue:
        widget.s.library.favorites.where((r)=>r.status==Broadcast.live).toList());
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

  bool get _pickInVideo=>widget.s.library.preference('livePlayPickersInVideo')==true ||
      MediaQuery.sizeOf(context).width>=780 && _collapsed &&
      widget.s.library.preference('livePlayWideFooter')==false;

  Widget _streamStrip() {
    final data=session.info;
    final route=data?.routes.keys.toList().indexOf(data.currentRoute)??-1;
    final quality=data!=null && session.selected>=0 && session.selected<data.lines.length
        ?data.lines[session.selected].quality:'画质';
    final line='线路 '+(route<0?session.selected+1:route+1).toString();
    final picker=!_pickInVideo && (!seekable || room.id.source=='replay');
    return Material(color:Theme.of(context).colorScheme.surfaceContainerLow,
      child:SizedBox(height:48,child:LayoutBuilder(builder:(ctx,box) {
        Widget action(String title,RoomAction command)=>ConstrainedBox(
          constraints:BoxConstraints(maxWidth:box.maxWidth*.45),
          child:Tooltip(message:title,child:TextButton(
            onPressed:data==null?null:()=>menu(command),
            child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis))));
        return Row(children:[
          Expanded(child:SingleChildScrollView(scrollDirection:Axis.horizontal,
            child:_AudienceLine(conversation,room))),
          if(picker && !_splitPickers)
            SizedBox(width:math.min(234.0,box.maxWidth*.74),child:_mergedStream(quality,line,onVideo:false))
          else if(picker)...[action(quality,RoomAction.quality),action(line,RoomAction.lines)],
        ]);
      })));
  }

  Widget _phonePanel()=>Column(children:[
    if(!_pickInVideo && (!seekable || room.id.source=='replay')) _streamStrip(),
    Expanded(child:panel()),
  ]);

  Widget _phoneLayout()=>LayoutBuilder(builder:(context,c) {
    final reserved=!_pickInVideo && (!seekable || room.id.source=='replay')?48.0:0.0;
    final available=c.maxHeight-154-reserved;
    final store=widget.s.library;
    final mode=store.preference('portraitLayoutMode');
    final adapt=_upright && store.preference('portraitAdaptiveHeight')!=false &&
        mode!='compatibility' && c.maxHeight>400 && c.maxWidth<c.maxHeight;
    if (!adapt) {
      return Column(children:[
        if (available>84) SizedBox(height:math.min(available,c.maxWidth*9/16),child:video(false)),
        Expanded(child:_phonePanel()),
      ]);
    }
    final low=math.min(250.0+reserved,c.maxHeight-140);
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
      SizedBox(height:opened-32,child:_phonePanel()),
    ]);
  });

  Widget _wideLayout()=>LayoutBuilder(builder:(context,bounds){
    final bottom=widget.s.library.preference('livePlayWideFooter')!=false;
    final strip=_streamStrip();
    return Row(children:[
      Expanded(child:Column(children:[
        Expanded(child:Stack(fit:StackFit.expand,children:[
          video(false),
          if(controls) Align(alignment:const Alignment(1,.45),child:Material(
            color:Colors.black54,borderRadius:BorderRadius.circular(16),
            child:IconButton(color:Colors.white,tooltip:_collapsed?'展开聊天':'收起聊天',
              icon:Icon(_collapsed?Icons.chevron_left:Icons.chevron_right),
              onPressed:() {
                setState(()=>_collapsed=!_collapsed);
                widget.s.library.setPreference('livePlayChatCollapsed',_collapsed);
              }))),
        ])),
        if (bottom) strip,
      ])),
      if (!_collapsed) SizedBox(width:(bounds.maxWidth*.3).clamp(306.0,448.0).toDouble(),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(!bottom) strip,Expanded(child:panel()),
        ])),
    ]);
  });
}

class _AudienceLine extends StatefulWidget {
  const _AudienceLine(this.chat,this.room);
  final ChatSession chat;
  final Room room;
  @override
  State<_AudienceLine> createState()=>_AudienceLineState();
}
class _AudienceLineState extends State<_AudienceLine> {
  late final Timer timer;
  String _value() {
    final room=widget.room;
    if (room.finitePlayback) return '';
    final start=room.started;
    final elapsed=start==null?null:DateTime.now().difference(start);
    final current=widget.chat.audienceFor(room.chatRoom);
    final live=current['在线观众']??current['在线']??room.online;
    final heat=current['热度']??room.popularity;
    final preview=widget.chat.bulletin(room.chatRoom,BulletinField.schedule);
    return [
      if (current['贵宾'] case final vip?) '贵宾 '+vip.toString(),
      if (live!=null) '在线 '+live.toString(),
      if (heat!=null) '热度 '+heat.toString(),
      for(final metric in current.entries)
        if(!const {'贵宾','在线','在线观众','热度'}.contains(metric.key)) metric.key+' '+metric.value.toString(),
      if (elapsed!=null && !elapsed.isNegative) '已播 '+FollowRoomCard.elapsed(elapsed),
      if (preview.isNotEmpty) '预告 '+preview.replaceAll(RegExp(r'\s+'),' '),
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
