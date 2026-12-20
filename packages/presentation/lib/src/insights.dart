part of '../astra_presentation.dart';

String _stamp(DateTime? time) => time == null ? '暂无' :
    time.toLocal().toString().split(' ').last.substring(0,8);
String _paidLabel(int cents) => '¥' + (cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2);

class _Insights extends StatefulWidget {
  const _Insights(this.chat,this.store,this.source,{this.section = 0, this.history = false,this.tv=false,required this.showNames,this.questionCovers});
  final bool showNames;
  final Covers? questionCovers;
  final bool history,tv;
  final ChatSession chat;
  final Library store;
  final String source;
  final int section;
  @override
  State<_Insights> createState() => _InsightsState();
}

class _InsightsState extends State<_Insights> {
  late int tab = widget.section;
  Timer? tick;
  ChatSession get chat => widget.chat;
  final text = TextEditingController();
  bool timed = false;
  late TimeOfDay start = TimeOfDay.now();
  late TimeOfDay end = TimeOfDay.fromDateTime(DateTime.now().add(const Duration(hours:1)));
  int seconds = 60;

  @override
  void initState() {
    super.initState();
    _syncClock();
  }
  void _syncClock() {
    tick?.cancel();
    if(tab!=2) tick=Timer.periodic(const Duration(seconds:1),(_) {
      if(mounted && TickerMode.valuesOf(context).enabled)setState((){});
    });
  }
  @override
  void dispose() {
    text.dispose();
    tick?.cancel();
    super.dispose();
  }

  Future<TimeOfDay?> chooseTime(TimeOfDay current) => showTimePicker(
    context:context,initialTime:current,builder:(ctx,child) => MediaQuery(
      data:MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat:true),child:child!));

  void measure(MessageCount scope) {
    if (!identical(scope,chat.sessionCount)) return;
    final now = DateTime.now();
    if (chat.measuring?.end?.isAfter(now)==true) return;
    final next=timed ? MessageCount.interval(now,
        startMinute:start.hour*60+start.minute,endMinute:end.hour*60+end.minute,keyword:text.text):
        MessageCount(now,end:now.add(Duration(seconds:seconds)),keyword:text.text);
    setState(()=>chat.measuring=next);
  }

  String _rangeStamp(DateTime when) {
    final at=when.toLocal();
    return at.month.toString()+'/'+at.day.toString()+' '+_stamp(at);
  }

  Widget _counts(MessageCount row,String label) => Card(child:Padding(
    padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:Theme.of(context).textTheme.titleSmall),
      if (row.filter.isNotEmpty) AstraText('匹配「{query}」',args:{'query':row.filter}),
      Text(_rangeStamp(row.start) + ' — ' + (row.end == null ? ClientWords.of(context,'现在') : _rangeStamp(row.end!))),
      const SizedBox(height:10),
      Wrap(spacing:16,runSpacing:10,children:[
        for (final item in {
          if (identical(row,chat.sessionCount)) ...chat.audience,
          '收到':row.arrived,'进入列表':row.admitted,'屏蔽':row.blocked,
          '队列溢出':row.queueOverflow,'飞行弹幕限流':row.burstTrimmed,
          '礼物列表限流':row.giftThrottled,
          '普通弹幕':row.byKind[ChatKind.text] ?? 0,'醒目留言':row.byKind[ChatKind.highlight] ?? 0,
          '礼物消息':row.byKind[ChatKind.gift] ?? 0,
        }.entries) SizedBox(width:104,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(item.value.toString(),style:Theme.of(context).textTheme.titleLarge),
          AstraText(item.key,style:Theme.of(context).textTheme.bodySmall),
        ])),
      ]),
    ])));

  List<Widget> stats() {
    final now = DateTime.now();
    final row = chat.measuring,scope=chat.sessionCount;
    String word(String key)=>ClientWords.of(context,key);
    return [
      _counts(scope,word('本次观看')),
      const Padding(padding:EdgeInsets.all(10),child:AstraText('收到的消息已去重，不含历史、本地消息和系统提示。隐藏的礼物不计入列表。')),
      if (row != null) ...[
        _counts(row,now.isBefore(row.start) ? word('等待开始') : row.within(now) ?
          ClientWords.of(context,'统计中 · 剩余 {seconds} 秒',
              args:{'seconds':(row.end!.difference(now).inMicroseconds+999999)~/1000000}) : word('统计已结束')),
        if (now.isBefore(row.end!))
          TextButton(onPressed:() {
            final at=DateTime.now();
            if (!identical(chat.measuring,row) || !at.isBefore(row.end!)) return;
            // A tap on cancel must never stop a measurement that just began.
            if (now.isBefore(row.start)!=at.isBefore(row.start)) {
              setState((){});
              return;
            }
            setState(() {
              if (at.isBefore(row.start)) { chat.measuring = null; } else { row.end = at; }
            });
          },child:AstraText(now.isBefore(row.start) ? '取消计划' : '提前结束')),
      ],
      const Divider(),
      TextField(controller:text,decoration:InputDecoration(labelText:word('关键词（可选）'),hintText:word('匹配消息或发送者'))),
      Wrap(spacing:8,children:[
        ChoiceChip(label:const AstraText('倒计时'),selected:!timed,onSelected:(_) => setState(() => timed=false)),
        ChoiceChip(label:const AstraText('起止时间'),selected:timed,onSelected:(_) => setState(() => timed=true)),
      ]),
      if (timed) ...[
        ListTile(title:const AstraText('开始'),trailing:Text(start.format(context)),onTap:() async {
          final v = await chooseTime(start);
          if (mounted && v != null) setState(() => start = v);
        }),
        ListTile(title:const AstraText('结束'),trailing:Text(end.format(context)),onTap:() async {
          final v = await chooseTime(end);
          if (mounted && v != null) setState(() => end = v);
        }),
        const AstraText('按本地时间统计，支持跨午夜。只统计设置之后实际收到的消息。'),
      ] else
        ListTile(title:const AstraText('统计时长'),trailing:AstraText('{seconds} 秒',args:{'seconds':seconds}),
          onTap:() => _editChatNumber(context,word('统计秒数'),seconds,1,86400,(n) => setState(() => seconds=n))),
      FilledButton(onPressed:row != null && now.isBefore(row.end!) ? null : ()=>measure(scope),
          child:AstraText(timed ? '安排统计' : '开始统计')),
    ];
  }

  Widget paid()=>_HighlightPanel(chat,key:ObjectKey(chat.sessionCount),history:widget.history,showNames:widget.showNames,
      questionCovers:widget.questionCovers);

  @override
  Widget build(BuildContext context) => SafeArea(child:Padding(padding:const EdgeInsets.symmetric(horizontal:14),
    child:Column(children:[
      Row(children:[
        Expanded(child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for (final name in const ['统计','醒目留言','连接'].indexed)
            TextButton(autofocus:name.$1 == tab,onPressed:() { setState(()=>tab=name.$1);_syncClock(); },
              child:AstraText(name.$2,style:TextStyle(fontWeight:tab == name.$1 ? FontWeight.w800 : FontWeight.w400,
                color:tab == name.$1 ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface))),
        ]))),
        IconButton(tooltip:ClientWords.of(context,'关闭'),onPressed:() => Navigator.pop(context),icon:const Icon(Icons.close)),
      ]),
      Expanded(child:tab==1?paid():tab==2?
          _ConnectionControls(widget.store,selected:chat,source:widget.source,tv:widget.tv):
          ListView(padding:const EdgeInsets.only(bottom:28),children:stats())),
    ])));
}
