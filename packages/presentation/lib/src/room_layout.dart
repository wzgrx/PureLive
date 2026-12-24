part of '../astra_presentation.dart';

enum _DiscussionBand { heading, messages, retry, input }

/// In a short window the draft has priority. Both it and the status header
/// can scroll independently when enlarged text leaves no space for the list.
class _DiscussionBands extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    double top=0,bottom=size.height;
    Size measure(_DiscussionBand slot,{bool fill=false}) {
      final height=math.max(0.0,bottom-top);
      return layoutChild(slot,BoxConstraints(minWidth:size.width,maxWidth:size.width,
          minHeight:fill?height:0,maxHeight:height));
    }
    for (final slot in const [_DiscussionBand.input,_DiscussionBand.retry]) {
      if (!hasChild(slot)) continue;
      bottom-=measure(slot).height;
      positionChild(slot,Offset(0,bottom));
    }
    top=measure(_DiscussionBand.heading).height;
    positionChild(_DiscussionBand.heading,Offset.zero);
    measure(_DiscussionBand.messages,fill:true);
    positionChild(_DiscussionBand.messages,Offset(0,top));
  }

  @override
  bool shouldRelayout(_DiscussionBands oldDelegate)=>false;
}

/// The keyboard can leave less than one line between the tabs and the
/// composer. Keep the audience label in the field and omit a partial hint.
class _DiscussionHint extends StatelessWidget {
  const _DiscussionHint(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    final text=ClientWords.of(context,message);
    final style=DefaultTextStyle.of(context).style.copyWith(
      color:Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight:MediaQuery.boldTextOf(context)?FontWeight.bold:null,
    );
    final scale=MediaQuery.textScalerOf(context);
    return Padding(padding:const EdgeInsets.symmetric(horizontal:12),
      child:LayoutBuilder(builder:(ctx,box) {
        if (box.biggest.isEmpty) return const SizedBox.shrink();
        final lines=TextPainter(text:TextSpan(text:text,style:style),
          textAlign:TextAlign.center,textDirection:Directionality.of(ctx),
          locale:Localizations.maybeLocaleOf(ctx),textScaler:scale);
        try {
          lines.layout(maxWidth:box.maxWidth);
          if (lines.height>box.maxHeight) return const SizedBox.shrink();
        } finally {
          lines.dispose();
        }
        return Text(text,style:style,textAlign:TextAlign.center);
      }),
    );
  }
}

enum _PlayerBand { header, transport, captions }

/// Same viewport, different space for text when the seek preview grows.
/// Include the controls in equality so LayoutBuilder also sees those changes.
final class _CaptionBounds extends BoxConstraints {
  _CaptionBounds(Size size,this.header,this.transport):super.tight(size);
  final Rect? header,transport;

  @override
  bool operator ==(Object other)=>other is _CaptionBounds && super==other &&
      header==other.header && transport==other.transport;
  @override
  int get hashCode=>Object.hash(super.hashCode,header,transport);
}

/// Reserve the actual transport height first. With the keyboard open a
/// short video can still show transport controls but not two hit regions.
class _PlayerBands extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    Rect? top,bottom;
    var remaining=size.height;
    if (hasChild(_PlayerBand.transport)) {
      final transport=layoutChild(_PlayerBand.transport,BoxConstraints(
        minWidth:size.width,maxWidth:size.width,maxHeight:math.max(size.height,96.0)));
      remaining=size.height-transport.height;
      final offset=Offset(0,remaining);
      positionChild(_PlayerBand.transport,offset);
      if (!transport.isEmpty) bottom=offset & transport;
    }
    if (hasChild(_PlayerBand.header)) {
      final header=layoutChild(_PlayerBand.header,BoxConstraints(minWidth:size.width,maxWidth:size.width,
          maxHeight:math.max(0.0,remaining)));
      positionChild(_PlayerBand.header,Offset.zero);
      if (!header.isEmpty) top=Offset.zero & header;
    }
    if (hasChild(_PlayerBand.captions)) {
      layoutChild(_PlayerBand.captions,_CaptionBounds(size,top,bottom));
      positionChild(_PlayerBand.captions,Offset.zero);
    }
  }
  @override
  bool shouldRelayout(_PlayerBands oldDelegate)=>false;
}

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
      },value:options[name]??options.values.first,
          icon:key=='portraitFullscreenDisplayMode'
              ? (name=='cover' ? AstraIcons.fitActive : AstraIcons.fit)
              : key=='portraitFullscreenPolicy'
                ? (name=='followSource'?AstraIcons.orientation:AstraIcons.orientationActive)
                : null);
    }
    return _systemPanel(ctx,false,ClientWords.of(ctx,'竖屏直播和全屏方向'),[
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
      _portraitChatChoice(ctx,store,()=>redraw((){})),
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
        _updateView((){ _chatShare=null; });
        this._syncVideoText();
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
            leading:RotatedBox(quarterTurns:value==RoomAxis.landscape?1:0,
              child:Icon(value==RoomAxis.automatic
                ? (value==picture.choice?AstraIcons.frameScanActive:AstraIcons.frameScan)
                : (value==picture.choice?AstraIcons.orientationActive:AstraIcons.orientation),size:20)),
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
    _portraitHint(next);
    _updateView((){full=next;controls=true;});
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

  bool get _mayRestoreChat=>mounted && full && !locked && !floating && !leaving &&
      !seekable && widget.s.screen!=null && !widget.s.televisionLayout && !_swipeRooms &&
      room.id.source!='iptv' && MediaQuery.orientationOf(context)==Orientation.portrait &&
      MediaQuery.sizeOf(context).height>=440 && MediaQuery.sizeOf(context).width<780;

  void _restoreChat() {
    if (!_mayRestoreChat || ModalRoute.of(context)?.isCurrent!=true) return;
    _chatShare=null;
    _setFull(false);
  }

  bool get _swipeRooms=>full && _upright && !seekable && widget.s.screen!=null &&
      widget.s.library.preference('portraitFullscreenSwipeSwitch')==true &&
      MediaQuery.orientationOf(context)==Orientation.portrait;

  void _adjacentLiveRoom(bool forward) {
    if (!interruptible) return;
    final current=room;
    final store=widget.s.library;
    final queue=RoomQueue(store);
    Room? next(List<Room> items)=>queue.adjacentLive(current,forward:forward,group:items);
    final group=_activeGroup;
    final page=_advance.page;
    final target=page!=null?next(page.rooms):(group==null?null:next(group)) ??
        next(queue.read()) ??
        (widget.related?null:next(widget.origin)) ??
        queue.adjacentLive(current,forward:forward);
    if (target==null) {
      notice(context,ClientWords.of(context,'暂无其他在播房间'));
      return;
    }
    unawaited(switchTo(target));
  }

  void _moveRoom(bool forward) {
    if (!_swipeRooms || !mounted || !interruptible) return;
    if (_advance.page!=null) { _adjacentLiveRoom(forward);return; }
    final queue=RoomQueue(widget.s.library).read();
    final choices=_activeGroup??(queue.isNotEmpty?queue:
        widget.s.library.liveFavorites());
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

  // Keep the time bar and the outer strip mutually exclusive. A finite
  // room recording can offer multiple qualities without being an episode.
  bool get _timelineChoices {
    if (room.id.source=='replay') return true;
    final media=session.info;
    return room.roomRecording && media!=null &&
        (media.lines.length>1 || media.levels.length>1 || media.routes.length>1);
  }

  bool get _outerPickers=>!_pickInVideo && (!seekable || _timelineChoices);

  Widget _streamStrip() {
    final (:quality,:line,:ready)=_streamLabels;
    final picker=_outerPickers;
    return Material(color:Theme.of(context).colorScheme.surfaceContainerLow,
      child:SizedBox(height:48,child:LayoutBuilder(builder:(ctx,box) {
        Widget action(String title,RoomAction command)=>ConstrainedBox(
          constraints:BoxConstraints(maxWidth:box.maxWidth*.45),
          child:Tooltip(message:title,child:TextButton(
            onPressed:ready?()=>menu(command):null,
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
    if (_outerPickers) _streamStrip(),
    Expanded(child:panel()),
  ]);

  Widget _chatDivider({
    required String label,required double current,required double larger,required double smaller,
    required ValueChanged<double> change,required Widget child,
  }) {
    String value(double size)=>size.round().toString();
    final canGrow=larger.round()>current.round(),canShrink=smaller.round()<current.round();
    return Semantics(
      container:true,slider:true,label:ClientWords.of(context,label),value:value(current),
      increasedValue:canGrow?value(larger):null,decreasedValue:canShrink?value(smaller):null,
      onIncrease:canGrow?()=>change(larger):null,onDecrease:canShrink?()=>change(smaller):null,
      child:child,
    );
  }

  Widget _phoneLayout()=>LayoutBuilder(builder:(context,c) {
    final reserved=_outerPickers?48.0:0.0;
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
    void move(double next)=>_updateView(()=>_chatShare=next.clamp(low,high)/c.maxHeight);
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
      _chatDivider(label:'聊天区高度',current:opened,larger:high,smaller:low,change:move,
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

  Rect? _playerHinge(BuildContext context) {
    final insets=MediaQuery.paddingOf(context),size=MediaQuery.sizeOf(context);
    for (final feature in MediaQuery.displayFeaturesOf(context)) {
      if (feature.type!=ui.DisplayFeatureType.fold && feature.type!=ui.DisplayFeatureType.hinge) continue;
      final hinge=feature.bounds.shift(Offset(-insets.left,0));
      if (hinge.height>=size.height*.5 && hinge.width<hinge.height && hinge.left>=280 &&
          size.width-insets.horizontal-hinge.right>=260) return hinge;
    }
    return null;
  }

  Widget _wideLayout(Rect? hinge)=>LayoutBuilder(builder:(context,bounds){
    final dual=hinge!=null && bounds.maxWidth-hinge.right>=260;
    final collapsed=_collapsed && !dual;
    final bottom=widget.s.library.preference('livePlayWideFooter')!=false;
    final strip=seekable && !_outerPickers?const SizedBox.shrink():_streamStrip();
    final maxWidth=math.max(288.0,math.min(680.0,bounds.maxWidth-390));
    final defaultWidth=(bounds.maxWidth*.3).clamp(306.0,448.0).toDouble();
    final chatWidth=dual?bounds.maxWidth-hinge.right:
        (_chatPanelWidth??defaultWidth).clamp(288.0,maxWidth).toDouble();
    double target(double width)=>width.clamp(288.0,maxWidth).toDouble();
    void resize(double width)=>_updateView(()=>_chatPanelWidth=target(width));
    final handle=_chatDivider(label:'聊天区宽度',current:chatWidth,
      larger:target(chatWidth+32),smaller:target(chatWidth-32),change:resize,
      child:MouseRegion(cursor:SystemMouseCursors.resizeColumn,child:GestureDetector(
        behavior:HitTestBehavior.opaque,onDoubleTap:()=>_updateView(()=>_chatPanelWidth=null),
        onHorizontalDragUpdate:(e)=>resize(target(_chatPanelWidth??chatWidth)-e.delta.dx),
        child:SizedBox(width:16,child:Center(child:Container(height:52,width:4,
          decoration:BoxDecoration(color:Theme.of(context).colorScheme.outlineVariant,
            borderRadius:BorderRadius.circular(6))))))));
    return Row(textDirection:TextDirection.ltr,children:[
      Expanded(child:Column(children:[
        Expanded(child:Stack(fit:StackFit.expand,children:[
          video(false),
          if(controls && !dual) Align(alignment:const Alignment(1,.45),child:Material(
            color:Colors.black54,borderRadius:BorderRadius.circular(16),
            child:IconButton(color:Colors.white,tooltip:collapsed?'展开聊天':'收起聊天',
              icon:Icon(collapsed?Icons.chevron_left:Icons.chevron_right),
              onPressed:() {
                _updateView(()=>_collapsed=!_collapsed);
                widget.s.library.setPreference('livePlayChatCollapsed',_collapsed);
              }))),
        ])),
        if (bottom) strip,
      ])),
      if (!collapsed) ...[
        if (dual) SizedBox(width:hinge.width) else handle,
        SizedBox(width:chatWidth,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(!bottom) strip,Expanded(child:panel()),
        ])),
      ],
    ]);
  });
}

class _AudienceLine extends StatefulWidget {
  const _AudienceLine(this.chat,this.room,{this.showFollowers=false});
  final bool showFollowers;
  final ChatSession? chat;
  final Room room;
  @override
  State<_AudienceLine> createState()=>_AudienceLineState();
}
class _AudienceLineState extends State<_AudienceLine> {
  Timer? timer;
  String _value() {
    final room=widget.room;
    String label(String source)=>ClientWords.of(context,source);
    if (room.finitePlayback) {
      // A recording has no concurrent audience. The details panel can
      // still report the platform's own lifetime view count.
      final views=room.facts?.totalViewers;
      if (!widget.showFollowers || !room.roomRecording || views==null) return '';
      return label('累计看过')+' '+views.toString();
    }
    if (room.listingNotice==ListingNotice.carousel) return label('轮播');
    final start=room.started;
    final elapsed=start==null?null:DateTime.now().difference(start);
    final current=widget.chat?.audienceFor(room.chatRoom)??const <String,int>{};
    // Once a live metric disappears, falling back to the directory
    // value would show an even older number for the rest of this visit.
    bool expired(String key)=>widget.chat?.metricExpired(room.chatRoom,key)==true;
    final live=current['在线观众']??current['在线听众']??current['在线']??
        (expired('在线观众') || expired('在线听众') || expired('在线')?null:room.online);
    final heat=current['热度']??(expired('热度')?null:room.popularity);
    final total=current['累计看过']??current['累计观看'];
    final shown=total?.toString()??(expired('累计看过') || expired('累计观看')?'':
        room.facts?.totalViewers?.toString()??room.facts?.displayedViews??'');
    final preview=widget.chat?.bulletin(room.chatRoom,BulletinField.schedule)??'';
    return [
      if (current['贵宾'] case final vip?) label('贵宾')+' '+vip.toString(),
      if (live!=null) label(room.id.source=='missevan'?'在线听众':'在线')+' '+live.toString(),
      if (shown.isNotEmpty) label('累计看过')+' '+shown,
      if (heat!=null) label(room.id.source=='bilibili'?'人气':'热度')+' '+heat.toString(),
      for(final metric in current.entries)
        if(!const {'贵宾','在线','在线观众','在线听众','热度','累计看过','累计观看'}.contains(metric.key)) label(metric.key)+' '+metric.value.toString(),
      if (elapsed!=null && !elapsed.isNegative) label('已播')+' '+FollowRoomCard.elapsed(elapsed),
      if (preview.isNotEmpty) label('开播预告')+' '+preview.replaceAll(RegExp(r'\s+'),' '),
    ].join('   ');
  }
  String text='';
  bool _onstage=false;
  @override
  void didChangeDependencies(){
    super.didChangeDependencies();
    _onstage=TickerMode.valuesOf(context).enabled;
    text=_value();
    _syncTimer();
  }
  void _syncTimer() {
    if (!_onstage || widget.room.finitePlayback ||
        (widget.room.started==null && widget.chat==null)) {
      timer?.cancel();
      timer=null;
      return;
    }
    timer??=Timer.periodic(const Duration(seconds:1),(_){
      if (!mounted) return;
      final next=_value();
      if (text!=next) setState(()=>text=next);
    });
  }
  @override
  void didUpdateWidget(_AudienceLine old){
    super.didUpdateWidget(old);
    if(identical(widget.chat,old.chat) && identical(widget.room,old.room) &&
        widget.showFollowers==old.showFollowers) return;
    _syncTimer();
    text=_value();
  }
  @override
  void dispose(){timer?.cancel();super.dispose();}
  @override
  Widget build(BuildContext context) {
    // Followers describe the host, including off-air rooms. Do not use this
    // value for live ranking or crowd the narrow player controls.
    final followers=widget.showFollowers?widget.room.facts?.followers:null;
    final caption=[
      if (text.isNotEmpty) text,
      if (followers!=null) ClientWords.of(context,'粉丝 {count}',args:{'count':followers}),
    ].join('   ');
    if (caption.isEmpty) return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.symmetric(horizontal:8),child:Text(caption,
        style:Theme.of(context).textTheme.bodySmall));
  }
}
