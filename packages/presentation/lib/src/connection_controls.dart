part of '../astra_presentation.dart';

Future<void> _connectionPanel(BuildContext context,Library store,{bool tv=false,
    ChatSession? selected,String? source}) async {
  final title=ClientWords.of(context,'弹幕连接与重连');
  final panel=_ConnectionControls(store,tv:tv,selected:selected,source:source);
  if(tv) {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder:(_)=>_TvLayout(title,panel)));
    return;
  }
  await showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
    showDragHandle:true,constraints:const BoxConstraints(maxWidth:660),
    builder:(ctx)=>FractionallySizedBox(heightFactor:.85,child:SafeArea(child:Column(children:[
      Padding(padding:const EdgeInsetsDirectional.only(start:20,end:6),child:Row(children:[
        Expanded(child:Text(title,style:Theme.of(ctx).textTheme.titleLarge)),
        IconButton(tooltip:ClientWords.of(ctx,'关闭'),onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
      ])),
      Expanded(child:panel),
    ]))));
}

class _ConnectionControls extends StatefulWidget {
  const _ConnectionControls(this.store,{this.tv=false,this.selected,this.source});
  final Library store;
  final bool tv;
  final ChatSession? selected;
  final String? source;
  @override State<_ConnectionControls> createState()=>_ConnectionControlsState();
}

class _ConnectionControlsState extends State<_ConnectionControls> {
  Library get store=>widget.store;
  String word(String key)=>ClientWords.of(context,key);
  Object value(String key) {
    final raw=store.preference(key);
    if(key=='chat.quietSeconds')return raw is int?raw.clamp(60,1800):180;
    return preferenceRules[key]?.normalize(raw)??raw??false;
  }

  void apply(String key,Object data) {
    if(!mounted || value(key)==data)return;
    _writeChat(context,store,{key:data},(){
      ChatConnections.of(store).preferencesChanged(key);
      if(mounted)setState((){});
    });
  }

  Future<void> clock(int minute) async {
    final key='danmakuConnectionDailyMinute';
    if(widget.tv) {
      String two(int n)=>n.toString().padLeft(2,'0');
      final hour=await _systemChoice(context,true,word('每日定时重连'),
          [for(int n=0;n<24;n++) two(n)+':00'],selected:minute~/60);
      if(!mounted || hour==null)return;
      final part=await _systemChoice(context,true,word('每日定时重连'),
          [for(int n=0;n<60;n++) two(hour)+':'+two(n)],selected:minute%60);
      if(part!=null) apply(key,hour*60+part);
      return;
    }
    final next=await showTimePicker(context:context,
      initialTime:TimeOfDay(hour:minute~/60,minute:minute%60),
      builder:(ctx,child)=>MediaQuery(data:MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat:true),child:child!));
    if(next!=null)apply(key,next.hour*60+next.minute);
  }

  @override Widget build(BuildContext context) {
    final policy=ChatPolicy(store)..reload();
    const prefix='danmakuConnection';
    Widget toggle(String key,String label,{String? detail,bool first=false}) {
      final enabled=value(key)==true;
      if(widget.tv)return _TvRow(word(label),()=>apply(key,!enabled),key:ValueKey(key),
          toggled:enabled,autofocus:first && ChatConnections.of(store).active.isEmpty);
      return SwitchListTile(key:ValueKey(key),title:AstraText(label),
          subtitle:detail==null?null:AstraText(detail),value:enabled,onChanged:(v)=>apply(key,v));
    }
    Widget interval(String key,String label,{bool seconds=true}) {
      final rule=preferenceRules[key];
      final current=value(key) as int;
      final unit=seconds?' s':'';
      void edit()=>_editChatNumber(context,word(label)+(seconds?' (s)':''),current,
          rule?.low?.toInt()??60,rule?.high?.toInt()??1800,(n)=>apply(key,n));
      if(widget.tv)return _TvRow(word(label),edit,key:ValueKey(key),value:'$current$unit');
      return ListTile(key:ValueKey(key),title:AstraText(label),trailing:Text('$current$unit'),onTap:edit);
    }
    final daily=policy.daily;
    final body=<Widget>[
      _ConnectionCards(store,selected:widget.selected,source:widget.source,tv:widget.tv),
      const Divider(),
      toggle(prefix+'Managed','自定义重连计划',first:true,detail:'关闭后使用默认断线恢复策略'),
      if(widget.tv)const Padding(padding:EdgeInsets.symmetric(horizontal:16),
        child:AstraText('关闭后使用默认断线恢复策略')),
      if(policy.managed)...[
        toggle(prefix+'RetryEnabled','自动断线重连'),
        if(policy.auto)...[
          interval(prefix+'RetryCount','额外重试次数',seconds:false),
          interval(prefix+'RetrySeconds','重连间隔时间'),
          toggle('chat.checkQuiet','无消息时重连',detail:'安静的直播间也可能触发'),
          if(widget.tv)const Padding(padding:EdgeInsets.symmetric(horizontal:16),
              child:AstraText('安静的直播间也可能触发')),
          if(policy.idle>0)interval('chat.quietSeconds','无消息时长'),
        ],
        toggle(prefix+'PeriodicEnabled','周期重连'),
        if(policy.periodic!=null) interval(prefix+'PeriodicSeconds','周期间隔'),
        toggle(prefix+'CountdownEnabled','本场倒计时重连'),
        if(policy.countdown!=null) interval(prefix+'CountdownSeconds','倒计时时长'),
        toggle(prefix+'DailyEnabled','每日定时重连'),
        if(daily!=null)
          widget.tv?_TvRow(word('每日定时'),()=>clock(daily),value:_clockText(daily)):
            ListTile(title:const AstraText('每日定时'),trailing:Text(_clockText(daily)),onTap:()=>clock(daily)),
      ],
    ];
    return ListView(primary:false,padding:const EdgeInsets.only(bottom:28),children:body);
  }
}

/// A single low-frequency clock lives only while this list is visible. High
/// volume rooms never trigger per-message rebuilds of the editors or player.
class _ConnectionCards extends StatefulWidget {
  const _ConnectionCards(this.store,{this.selected,this.source,required this.tv});
  final Library store;
  final ChatSession? selected;
  final String? source;
  final bool tv;
  @override State<_ConnectionCards> createState()=>_ConnectionCardsState();
}

class _ConnectionCardsState extends State<_ConnectionCards> {
  Timer? timer;
  @override void didChangeDependencies(){
    super.didChangeDependencies();
    timer?.cancel();
    if(TickerMode.valuesOf(context).enabled) {
      timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState((){});});
    }
  }
  @override void dispose(){timer?.cancel();super.dispose();}
  String word(String key)=>ClientWords.of(context,key);

  Widget _summary(ChatConnection row,DateTime now,bool primary) {
    final selected=widget.selected?.connection==row;
    final sites=context.findAncestorStateOfType<_ClientState>()?.s.catalog.all;
    final platform=selected && widget.source!=null?widget.source!:
        sites?.where((site)=>site.id==row.platform).firstOrNull?.title??row.platform;
    final pending=row.next;
    final detail=selected?widget.selected?.reason:null;
    final status=switch(row.status) {
      ChatStatus.active=>'已连接',ChatStatus.idle=>'弹幕连接已关闭',
      ChatStatus.starting=>'正在连接',ChatStatus.reconnecting=>'重连中',
      ChatStatus.unavailable=>'弹幕连接已断开',
    };
    String stamp(DateTime? at) {
      if(at==null)return '—';
      final local=at.toLocal();
      final today=local.year==now.year && local.month==now.month && local.day==now.day;
      return (today?'':'${local.month}/${local.day} ')+_stamp(local);
    }
    Widget field(String key,String text)=>Text(word(key)+'  '+text);
    String plan(ChatPlan item) {
      final action=switch(item.action) {
        ChatAction.retry=>'重试',ChatAction.periodic=>'周期重连',
        ChatAction.daily=>'每日定时重连',ChatAction.countdown=>'本场倒计时重连',
        ChatAction.manual=>'立即重连',
      };
      final left=math.max(0,(item.at.difference(now).inMilliseconds/1000).ceil());
      return word(action)+' · '+stamp(item.at)+' · '+left.toString()+' s';
    }
    return Card(key:ObjectKey(row),child:Padding(padding:const EdgeInsets.all(14),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Wrap(spacing:10,runSpacing:4,crossAxisAlignment:WrapCrossAlignment.center,children:[
          Text(platform+'  #'+row.number.toString(),style:Theme.of(context).textTheme.titleMedium),
          Semantics(liveRegion:true,child:Text(word(status))),
        ]),
        const SizedBox(height:8),
        Wrap(spacing:16,runSpacing:4,children:[
          field('最近消息',stamp(row.messageAt)),field('最近连接活动',stamp(row.activityAt)),
          field('额外重试次数','${row.attempts} / ${row.limit}'),
        ]),
        const SizedBox(height:6),
        Wrap(spacing:14,runSpacing:4,children:[
          field('收到',row.received.toString()),field('进入列表',row.listed.toString()),
          field('屏蔽',row.blocked.toString()),
          if(row.overflow>0) field('队列溢出',row.overflow.toString()),
          if(row.trimmed>0) field('飞行弹幕限流',row.trimmed.toString()),
          if(row.giftLimited>0) field('礼物列表限流',row.giftLimited.toString()),
        ]),
        if(detail!=null && detail.isNotEmpty && detail!=word(status))
          Text(ClientWords.of(context,detail),maxLines:3,overflow:TextOverflow.ellipsis),
        if(row.paused)const Padding(padding:EdgeInsets.only(top:6),
          child:AstraText('自动计划已暂停，请手动重连')),
        if(pending!=null)Padding(padding:const EdgeInsets.only(top:6),child:field('下次动作',plan(pending))),
        const SizedBox(height:6),
        Wrap(spacing:8,runSpacing:4,children:[
          OutlinedButton(autofocus:widget.tv && primary,
              onPressed:pending?.action==ChatAction.manual?null:row.reconnect,
              child:const AstraText('立即重连')),
          if(pending!=null)TextButton(onPressed:()=>row.cancel(pending),child:const AstraText('取消下一次')),
        ]),
      ])));
  }

  @override Widget build(BuildContext context) {
    final selected=widget.selected;
    final entries=selected==null?ChatConnections.of(widget.store).active:<ChatConnection>[?selected.connection];
    if(entries.isEmpty)return const Padding(padding:EdgeInsets.all(16),
        child:AstraText('当前没有弹幕连接'));
    final now=DateTime.now();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(final (index,entry) in entries.indexed)_summary(entry,now,index==0),
      Padding(padding:const EdgeInsets.fromLTRB(14,6,14,10),
          child:AstraText('计数仅反映本机处理情况，不能用于推算网络丢包。',style:Theme.of(context).textTheme.bodySmall)),
    ]);
  }
}

Future<void> _editChatNumber(BuildContext context,String title,int initial,int min,int max,ValueChanged<int> change) async {
    var raw = initial.toString();
    int reset = 0;
    final result = await showDialog<int>(context:context,builder:(ctx) => StatefulBuilder(
      builder:(ctx,update) {
        final n = int.tryParse(raw);
        final valid = n != null && n >= min && n <= max;
        return AlertDialog(title:Text(title),scrollable:true,content:Column(mainAxisSize:MainAxisSize.min,children:[
          Wrap(spacing:5,children:[
            for (final x in const [1,3,5,10,15,30,60,120,300,600,1800,3600])
              if (x >= min && x <= max)
                ChoiceChip(label:Text(x.toString()),selected:n == x,onSelected:(_) => update(() { raw=x.toString(); reset++; })),
          ]),
          TextFormField(key:ValueKey(reset),initialValue:raw,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(max.toString().length)],
            decoration:InputDecoration(helperText:min.toString() + ' – ' + max.toString()),
            onChanged:(v) => update(() => raw = v)),
        ]),actions:[
          TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:valid ? () => Navigator.pop(ctx,n) : null,child:const AstraText('应用')),
        ]);
      }));
    if (result != null && context.mounted) change(result);
  }
