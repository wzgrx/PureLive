part of '../astra_presentation.dart';

/// Connection, video overlay and the chat transcript have different lifetimes.
/// localOverlay is the existing storage alias for enableDanmakuDisplay.
bool _chatEnabled(Library store)=>store.preference('localOverlay')!=false;
bool _onPicture(Library store)=>_chatEnabled(store) && store.preference('hideDanmaku')!=true;

bool _writeChat(BuildContext ctx,Library store,Json changes,VoidCallback refresh) {
  try {
    if (store is PreferenceBatch) {
      (store as PreferenceBatch).setPreferences(changes);
    } else {
      changes.forEach(store.setPreference);
    }
  } catch (_) {
    notice(ctx,ClientWords.of(ctx,'保存失败'));
    return false;
  }
  refresh();
  return true;
}

extension _ChatSwitches on _Playing {
  void _syncChatOptions() {
    if (!mounted || leaving) return;
    final store=widget.s.library;
    final wasConnected=_masterChat;
    _updateView(() {
      _readLook();
      _masterChat=_chatEnabled(store);
      chat=_onPicture(store);
      showNames=store.preference('showChatNames')!=false;
      _gifts=_GiftDisplay(store);
      _listChat=store.preference('danmakuListEnabled')==true;
      _stacked=store.preference('portraitFullscreenDanmakuLayout')=='stacked';
    });
    if (floating) {
      _overlayRelay?.close(reset:true);
      _overlayRelay=_OverlayRelay.connect(this);
    }
    if (!chat || !_gifts.fly) conversation.clearFlyingGifts();
    if (!chat) _dropPress();
    if (!_masterChat) {
      conversation.suspend();
    } else {
      conversation.filter?.reload();
      if (!wasConnected) bindChat();
    }
    _flight.currentState?.configure();
    _syncVideoText();
    revision.value++;
  }

  void _switchFlights() {
    final store=widget.s.library;
    _writeChat(context,store,{
      if (!_chatEnabled(store)) 'localOverlay':true,
      'hideDanmaku':_onPicture(store),
    },_syncChatOptions);
  }
}

// Keep the selected value visible on a narrow phone. The full row
// opens the choice in room settings, display settings and the chat page.
Widget _portraitChatChoice(BuildContext ctx,Library store,VoidCallback refresh,{bool inRoom=false}) {
  const key='portraitFullscreenDanmakuLayout';
  const values=['rolling','stacked'];
  const labels=['横向滚动','左下向上滚动'];
  final selected=store.preference(key)=='stacked'?1:0;
  return ListTile(
    leading:inRoom?null:const Icon(Icons.vertical_align_bottom),
    title:const AstraText('竖屏全屏弹幕布局'),
    subtitle:AstraText(labels[selected]),
    trailing:const Icon(Icons.chevron_right),
    onTap:() async {
      final choice=await _systemChoice(ctx,false,ClientWords.of(ctx,'竖屏全屏弹幕布局'),
          [for (final label in labels) ClientWords.of(ctx,label)],selected:selected);
      if (!ctx.mounted || choice==null || choice==selected) return;
      _writeChat(ctx,store,{key:values[choice]},refresh);
    });
}

/// Phone, desktop and television share the same keys and dependency rules.
/// Show the selected time on TV so D-pad users can choose exact values.
List<Widget> _chatControls(BuildContext ctx,Library store,VoidCallback refresh,
    {bool tv=false,bool inRoom=false,FocusNode? initial}) {
  bool flag(String key)=>preferenceRules[key]!.normalize(store.preference(key))==true;
  final enabled=_chatEnabled(store);
  final video=_onPicture(store);
  final top=flag('danmakuTopEnabled'),bottom=flag('danmakuBottomEnabled');
  final repeat=flag('collapseRepeatedDanmaku');
  Widget option(String key,String title,bool selected,IconData icon,{String? note,
      bool inverse=false,bool available=true,bool first=false}) {
    void apply(bool value)=>_writeChat(ctx,store,{key:inverse ? !value : value},refresh);
    if (tv) return _TvRow(ClientWords.of(ctx,title),()=>apply(!selected),
        icon:icon,toggled:selected,focus:first?initial:null,autofocus:first && initial==null);
    return SwitchListTile(title:AstraText(title),
      secondary:inRoom?null:Icon(icon),
      subtitle:note==null?null:AstraText(note),value:selected,
      onChanged:available?apply:null);
  }
  Widget seconds(String key,String label,int minimum,int maximum) {
    final value=preferenceRules[key]!.normalize(store.preference(key)) as int;
    String unit(int v)=>v.toString()+' s';
    Future<void> edit() async {
      final items=[for(int n=minimum;n<=maximum;n++) n];
      final result=await _systemChoice(ctx,tv,ClientWords.of(ctx,label),
        [for (final n in items) unit(n)],selected:items.indexOf(value));
      if (result==null || !ctx.mounted || value==items[result]) return;
      _writeChat(ctx,store,{key:items[result]},refresh);
    }
    if (tv) return _TvRow(ClientWords.of(ctx,label),edit,value:unit(value),icon:Icons.timer_outlined);
    return ListTile(title:AstraText(label),trailing:Text(unit(value)),onTap:edit,
      leading:inRoom?null:const Icon(Icons.timer_outlined));
  }
  return [
    option('localOverlay','显示弹幕',enabled,Icons.forum_outlined,first:true,
      note:'控制直播间弹幕连接和列表，关闭后保留当前会话的记录'),
    if (!tv || enabled)
      option('hideDanmaku','在画面上显示飞行弹幕',store.preference('hideDanmaku')!=true,
        AstraIcons.danActive,inverse:true,available:enabled,
        note:enabled?'关闭后仍可在聊天列表查看消息':'请先开启显示弹幕'),
    if (!inRoom && !tv) _portraitChatChoice(ctx,store,refresh),
    if (!inRoom && tv)
      _TvRow(ClientWords.of(ctx,'弹幕连接与重连'),
        ()=>_connectionPanel(ctx,store,tv:true),icon:Icons.sync)
    else if(!inRoom)
      ListTile(leading:const Icon(Icons.sync),
        title:const AstraText('弹幕连接与重连'),trailing:const Icon(Icons.chevron_right),
        onTap:()=>_connectionPanel(ctx,store)),
    if (video || !tv) ...[
      option('danmakuScrollEnabled','滚动弹幕',flag('danmakuScrollEnabled'),Icons.swipe_left_outlined,available:video),
      option('danmakuTopEnabled','顶部固定弹幕',top,Icons.vertical_align_top,available:video),
      option('danmakuBottomEnabled','底部固定弹幕',bottom,Icons.vertical_align_bottom,available:video),
      if (video && (top || bottom)) seconds('danmakuFixedSeconds','固定弹幕停留时间',3,15),
      option('danmakuListEnabled','全屏右侧弹幕列表',flag('danmakuListEnabled'),Icons.view_sidebar_outlined,available:video),
    ],
    if (!tv || enabled) ...[
      option('showChatNames','在聊天列表显示昵称',flag('showChatNames'),Icons.person_outline,available:enabled),
      option('collapseRepeatedDanmaku','合并重复文字',repeat,Icons.filter_list,available:enabled),
      if (repeat && enabled) seconds('repeatedDanmakuWindowSeconds','重复弹幕判定时间',1,30),
    ],
  ];
}

List<Widget> _renderOptions(BuildContext context,Services s,VoidCallback changed,{required bool tv}) {
  final store=s.library;
  Widget value(String key,String title,List<int> options,String suffix,{String? tvKey}) {
    final alternate=tv?tvKey:null;
    final percent=suffix=='%';
    final saved=(DanmakuLook.readMetric(store,key,tv:tv)*(percent?100:1)).round();
    final values={...options,saved}.toList()..sort();
    final label=ClientWords.of(context,title);
    String format(int n)=>n.toString()+suffix;
    Future<void> choose() async {
      final selected=await _systemChoice(context,tv,label,[
        for (final n in values) format(n),
      ],selected:values.indexOf(saved));
      if (selected==null || !context.mounted) return;
      final next=values[selected];
      final name=alternate??preferenceRules[key]!.client??key;
      _writeChat(context,store,{name:next/(percent?100:1)},changed);
    }
    if (tv) return _TvRow(label,choose,value:format(saved));
    return ListTile(title:AstraText(title),subtitle:Text(format(saved)),onTap:choose,
        leading:const Icon(AstraIcons.tune),trailing:const Icon(Icons.chevron_right));
  }
  final outline=store.preference('enableDanmakuStroke')!=false;
  const steps=[0,10,20,25,30,40,50,60,70,75,80,90,100];
  return [
    value('danmakuArea','显示区域',steps,'%'),
    value('danmakuOpacity','弹幕透明度',steps,'%'),
    value('danmakuFontSize','弹幕字号',[10,12,14,16,18,20,22,24,28,32,36,40,48,56,60],' sp',
        tvKey:'tvFont'),
    value('danmakuSpeed','弹幕速度',[20,40,60,80,95,100,120,130,150,170,210,250,300,350,400],' px/s',
        tvKey:'tvSpeed'),
    if (tv) _TvRow(ClientWords.of(context,'弹幕描边'),
      ()=>_writeChat(context,store,{'enableDanmakuStroke':!outline},changed),toggled:outline)
    else SwitchListTile(title:const AstraText('弹幕描边'),secondary:const Icon(Icons.format_color_text),
        value:outline,onChanged:(v)=>_writeChat(context,store,{'enableDanmakuStroke':v},changed)),
  ];
}

class _ChatSample extends StatefulWidget {
  const _ChatSample(this.s,{this.tv=false,this.sampleSize,this.sampleSpeed,this.sampleOpacity,this.sampleArea,this.compact=false});
  final bool compact;
  final double? sampleSize,sampleSpeed,sampleOpacity,sampleArea;
  final Services s;
  final bool tv;
  @override
  State<_ChatSample> createState()=>_ChatSampleState();
}

class _ChatSampleState extends State<_ChatSample> {
  final input=StreamController<_ChatPaint>.broadcast();
  Timer? timer;
  int version=0;
  Object? _configuration;
  void _emit() {
    if (mounted && input.hasListener) {
      input.add(_ChatPaint(ChatEvent(ChatKind.text,ClientWords.of(context,'弹幕预览')),null));
    }
  }
  @override
  void dispose() {
    timer?.cancel();
    unawaited(input.close());
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final store=widget.s.library;
    bool active(String key)=>preferenceRules[key]!.normalize(store.preference(key))==true;
    final scrolling=active('danmakuScrollEnabled');
    final upper=active('danmakuTopEnabled'),lower=active('danmakuBottomEnabled');
    final copies=(scrolling?1:0)+(upper?1:0)+(lower?1:0);
    final enabled=_onPicture(store) && copies>0;
    final card=store.preference('danmakuListStyle')=='card';
    final listSize=preferenceRules['danmakuListFontSize']!.normalize(
        store.preference('danmakuListFontSize')) as int;
    final size=widget.sampleSize??DanmakuLook.readMetric(store,'danmakuFontSize',tv:widget.tv);
    final speed=widget.sampleSpeed??DanmakuLook.readMetric(store,'danmakuSpeed',tv:widget.tv);
    final opacity=widget.sampleOpacity??DanmakuLook.readMetric(store,'danmakuOpacity');
    final area=widget.sampleArea??DanmakuLook.readMetric(store,'danmakuArea');
    final listPreview=_onPicture(store) && area>0 && opacity>0 && active('danmakuListEnabled');
    final shown=enabled && area>0 && opacity>0;
    final visible=TickerMode.valuesOf(context).enabled && shown && !MediaQuery.disableAnimationsOf(context);
    final config=(visible,size,speed,area,opacity,Localizations.localeOf(context),
        store.preference('danmakuScrollEnabled'),store.preference('danmakuTopEnabled'),
        store.preference('danmakuBottomEnabled'),store.preference('danmakuFixedSeconds'),
        store.preference('enableDanmakuStroke'),store.preference('danmakuFontBorder'),
        store.preference('danmakuFontWeight'),store.preference('danmakuReverse'),widget.s.activeFont(true));
    if (_configuration!=config) {
      _configuration=config;
      final token=++version;
      timer?.cancel();
      if (visible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || version!=token) return;
          _emit();
          timer=Timer.periodic(const Duration(seconds:4),(_)=>_emit());
        });
      }
    }
    // The metrics belong below the canvas. A bottom pin can fill its own
    // band without covering the user's font, area or opacity settings.
    final font=size.clamp(10.0,60.0).toDouble();
    // A preview is shorter than the player. Fit a representative row for
    // each enabled placement, and report the actual area below the sample.
    final unit=math.max(font*1.8+8,font*1.5+18);
    final listHeight=listPreview?math.max(26.0,listSize*1.45+(card?12:6)):0.0;
    final flightHeight=shown?unit*copies+16:listPreview?0.0:50.0;
    final sceneHeight=math.max(85.0,flightHeight+listHeight);
    final sampleHeight=math.min(176.0,sceneHeight);
    Widget still()=>FittedBox(fit:BoxFit.scaleDown,child:AstraText(shown?'弹幕预览':
        _chatEnabled(store)?'画面弹幕已隐藏':'弹幕连接已关闭',
        style:TextStyle(color:Colors.white.withValues(alpha:shown?opacity:1.0),
            fontSize:shown?font:15)));
    final canvas=visible
        ? ExcludeSemantics(child:_FlightCanvas(key:ValueKey(version),input:input.stream,
            size:font,speed:speed.clamp(20.0,400.0).toDouble(),
            covers:widget.s.covers,preferences:store,running:true,floating:false,
            family:widget.s.activeFont(true),areaLimit:1,opacityOverride:opacity,previewArea:1))
        : !shown?Center(child:still()):Column(children:[
            if (upper) Expanded(child:Center(child:still())),
            if (scrolling) Expanded(child:Align(
                alignment:active('danmakuReverse')?Alignment.centerRight:Alignment.centerLeft,child:still())),
            if (lower) Expanded(child:Center(child:still())),
          ]);
    // Only a single transcript entry belongs to this sample message,
    // irrespective of how many placements are active on the video.
    final sample=!listPreview?canvas:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (shown) Expanded(child:canvas) else const Spacer(),
      SizedBox(height:listHeight,child:Align(alignment:Alignment.centerRight,child:Padding(
        padding:const EdgeInsets.only(right:9,bottom:4),
        child:FittedBox(fit:BoxFit.scaleDown,child:DecoratedBox(
          decoration:BoxDecoration(color:Colors.black.withValues(alpha:card ? .58 : .36),
            borderRadius:BorderRadius.circular(7)),
          child:Padding(padding:EdgeInsets.symmetric(horizontal:7,vertical:card?3:0),
            child:AstraText('弹幕预览',maxLines:1,style:TextStyle(
              color:Colors.white,fontSize:listSize==0?13.0:listSize.toDouble(),height:1.25)))))))),
    ]);
    return Semantics(label:ClientWords.of(context,'弹幕预览'),child:Container(
      height:widget.compact?72.0:sampleHeight+30,clipBehavior:Clip.antiAlias,
      margin:const EdgeInsets.only(bottom:10),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
        gradient:const LinearGradient(colors:[Color(0xff263858),Color(0xff111722)])),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Expanded(child:LayoutBuilder(builder:(_,box) {
          if (box.maxHeight<=0 || box.maxWidth<=0) return const SizedBox.shrink();
          if (box.maxHeight>=sceneHeight) return sample;
          final factor=box.maxHeight/sceneHeight;
          return FittedBox(fit:BoxFit.contain,child:SizedBox(
            width:box.maxWidth/factor,height:sceneHeight,child:sample));
        })),
        if (!widget.compact) SizedBox(height:30,child:Padding(
          padding:const EdgeInsets.fromLTRB(10,0,10,7),
          child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
            child:Text(size.round().toString()+' sp   ·   '+(area*100).round().toString()+'%   ·   '+
              (opacity*100).round().toString()+'%',maxLines:1,style:const TextStyle(fontSize:12,color:Colors.white70))))),
      ])));
  }
}

class _TvChatDrawing extends StatefulWidget {
  const _TvChatDrawing(this.s);
  final Services s;
  @override
  State<_TvChatDrawing> createState()=>_TvChatDrawingState();
}
class _TvChatDrawingState extends State<_TvChatDrawing> {
  @override
  Widget build(BuildContext context) {
    final store=widget.s.library;
    void refresh()=>setState((){});
    return _TvLayout(ClientWords.of(context,'弹幕设置'),ListView(children:[
      _ChatSample(widget.s,tv:true),
      ..._chatControls(context,store,refresh,tv:true).take(2),
      ..._renderOptions(context,widget.s,refresh,tv:true),
    ]));
  }
}
