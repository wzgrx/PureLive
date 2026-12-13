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
    setState(() {
      _readLook();
      _masterChat=_chatEnabled(store);
      chat=_onPicture(store);
      showNames=store.preference('showChatNames')!=false;
      _listChat=store.preference('danmakuListEnabled')==true;
    });
    if (!chat) {
      conversation.clearFlyingGifts();
      _dropPress();
    }
    if (!_masterChat) {
      conversation.suspend();
    } else {
      conversation.filter?.reload();
      if (!wasConnected) bindChat();
    }
    _flight.currentState?.configure();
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
        Icons.subtitles_outlined,inverse:true,available:enabled,
        note:enabled?'关闭后仍可在聊天列表查看消息':'请先开启显示弹幕'),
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
  Widget value(String key,String title,List<int> options,String suffix,{String? tvKey,int? fallback}) {
    final alternate=tv?tvKey:null;
    final percent=suffix=='%';
    final saved=alternate!=null?(int.tryParse(store.preference(alternate).toString())??fallback!):
        (DanmakuLook.readMetric(store,key)*(percent?100:1)).round();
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
      _writeChat(context,store,{name:alternate!=null?next.toString():next/(percent?100:1)},changed);
    }
    if (tv) return _TvRow(label,choose,value:format(saved));
    return ListTile(title:AstraText(title),subtitle:Text(format(saved)),onTap:choose,
        leading:const Icon(Icons.tune),trailing:const Icon(Icons.chevron_right));
  }
  final outline=store.preference('enableDanmakuStroke')!=false;
  const steps=[0,10,20,25,30,40,50,60,70,75,80,90,100];
  return [
    value('danmakuArea','显示区域',steps,'%'),
    value('danmakuOpacity','弹幕透明度',steps,'%'),
    value('danmakuFontSize','弹幕字号',[10,12,14,16,18,20,22,24,28,32,36,40,48,56,60],' sp',
        tvKey:'tvFont',fallback:20),
    value('danmakuSpeed','弹幕速度',[20,40,60,80,95,100,120,130,150,170,210,250,300,350,400],' px/s',
        tvKey:'tvSpeed',fallback:95),
    if (tv) _TvRow(ClientWords.of(context,'弹幕描边'),
      ()=>_writeChat(context,store,{'enableDanmakuStroke':!outline},changed),toggled:outline)
    else SwitchListTile(title:const AstraText('弹幕描边'),secondary:const Icon(Icons.format_color_text),
        value:outline,onChanged:(v)=>_writeChat(context,store,{'enableDanmakuStroke':v},changed)),
  ];
}

class _ChatSample extends StatefulWidget {
  const _ChatSample(this.s,{this.tv=false});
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
      input.add((ChatEvent(ChatKind.text,ClientWords.of(context,'弹幕预览')),null));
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
    final enabled=_onPicture(store);
    final visible=TickerMode.of(context) && enabled && !MediaQuery.disableAnimationsOf(context);
    final size=widget.tv?(double.tryParse(store.preference('tvFont').toString())??20.0):
        DanmakuLook.readMetric(store,'danmakuFontSize');
    final speed=widget.tv?(double.tryParse(store.preference('tvSpeed').toString())??95.0):
        DanmakuLook.readMetric(store,'danmakuSpeed');
    final opacity=DanmakuLook.readMetric(store,'danmakuOpacity');
    final area=DanmakuLook.readMetric(store,'danmakuArea');
    final config=(visible,size,speed,area,opacity,Localizations.localeOf(context),
        store.preference('danmakuScrollEnabled'),store.preference('danmakuTopEnabled'),
        store.preference('danmakuBottomEnabled'),store.preference('danmakuFixedSeconds'),
        store.preference('enableDanmakuStroke'),widget.s.activeFont(true));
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
    return Semantics(label:ClientWords.of(context,'弹幕预览'),child:Container(
      height:115,clipBehavior:Clip.antiAlias,margin:const EdgeInsets.only(bottom:10),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
        gradient:const LinearGradient(colors:[Color(0xff263858),Color(0xff111722)])),
      child:Stack(fit:StackFit.expand,children:[
        if (visible)
          ExcludeSemantics(child:_FlightCanvas(key:ValueKey(version),input:input.stream,
            size:size.clamp(10.0,60.0).toDouble(),speed:speed.clamp(20.0,400.0).toDouble(),
            covers:widget.s.covers,preferences:store,running:true,floating:false,
            family:widget.s.activeFont(true),areaLimit:1))
        else Center(child:AstraText(enabled?'弹幕预览':
            _chatEnabled(store)?'画面弹幕已隐藏':'弹幕连接已关闭',
          style:TextStyle(color:Colors.white.withValues(alpha:enabled?opacity:1.0),
            fontSize:enabled?size.clamp(10.0,60.0).toDouble():15))),
        Align(alignment:Alignment.bottomLeft,child:Padding(padding:const EdgeInsets.all(10),
          child:Text(size.round().toString()+' sp   ·   '+(area*100).round().toString()+'%   ·   '+
            (opacity*100).round().toString()+'%',style:const TextStyle(fontSize:12,color:Colors.white70)))),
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
