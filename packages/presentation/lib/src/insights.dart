part of '../astra_presentation.dart';

String _stamp(DateTime? time) => time == null ? '暂无' :
    time.toLocal().toString().split(' ').last.substring(0,8);
String _paidLabel(int cents) => '¥' + (cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2);

class _Insights extends StatefulWidget {
  const _Insights(this.chat,this.store,this.source,{this.section = 0});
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
  Library get store => widget.store;
  String filter = '全部',query = '';
  final text = TextEditingController();
  bool timed = false;
  late TimeOfDay start = TimeOfDay.now();
  late TimeOfDay end = TimeOfDay.fromDateTime(DateTime.now().add(const Duration(hours:1)));
  int seconds = 60;

  @override
  void initState() {
    super.initState();
    tick = Timer.periodic(const Duration(seconds:1),(_) { if (mounted) setState(() {}); });
  }
  @override
  void dispose() {
    text.dispose();
    tick?.cancel();
    super.dispose();
  }

  Object value(String key) => preferenceRules[key]?.normalize(store.preference(key)) ??
      store.preference(key) ?? (key == 'chat.quietSeconds' ? 180 : false);

  void apply(String key,Object data) {
    store.setPreference(key,data);
    chat.refreshPolicy(key);
    setState(() {});
  }
  Future<void> number(String title,int initial,int min,int max,ValueChanged<int> change) async {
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
          TextFormField(key:ValueKey(reset),initialValue:raw,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
            decoration:InputDecoration(helperText:min.toString() + ' 至 ' + max.toString()),
            onChanged:(v) => update(() => raw = v)),
        ]),actions:[
          TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:valid ? () => Navigator.pop(ctx,n) : null,child:const AstraText('应用')),
        ]);
      }));
    if (result != null && mounted) change(result);
  }

  Future<TimeOfDay?> chooseTime(TimeOfDay current) => showTimePicker(
    context:context,initialTime:current,builder:(ctx,child) => MediaQuery(
      data:MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat:true),child:child!));

  void measure() {
    final now = DateTime.now();
    var from = now,until = now.add(Duration(seconds:seconds));
    if (timed) {
      from = DateTime(now.year,now.month,now.day,start.hour,start.minute);
      until = DateTime(now.year,now.month,now.day,end.hour,end.minute);
      if (!until.isAfter(from)) until = DateTime(now.year,now.month,now.day+1,end.hour,end.minute);
      if (!until.isAfter(now)) {
        from = DateTime(now.year,now.month,now.day+1,start.hour,start.minute);
        until = DateTime(now.year,now.month,now.day+1,end.hour,end.minute);
      }
      if (from.isBefore(now)) from = now;
    }
    setState(() => chat.measuring = MessageCount(from,end:until,keyword:text.text));
  }

  Widget _counts(MessageCount row,String label) => Card(child:Padding(
    padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:Theme.of(context).textTheme.titleSmall),
      if (row.filter.isNotEmpty) Text('匹配「' + row.filter + '」'),
      Text(_stamp(row.start) + ' — ' + (row.end == null ? '现在' : _stamp(row.end))),
      const SizedBox(height:10),
      Wrap(spacing:16,runSpacing:10,children:[
        for (final item in {
          if (identical(row,chat.sessionCount)) ...chat.audience,
          '收到':row.arrived,'进入列表':row.admitted,'屏蔽':row.blocked,
          '普通弹幕':row.byKind[ChatKind.text] ?? 0,'醒目留言':row.byKind[ChatKind.highlight] ?? 0,
          '礼物消息':row.byKind[ChatKind.gift] ?? 0,
        }.entries) SizedBox(width:104,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(item.value.toString(),style:Theme.of(context).textTheme.titleLarge),
          Text(item.key,style:Theme.of(context).textTheme.bodySmall),
        ])),
      ]),
    ])));

  List<Widget> stats() {
    final now = DateTime.now();
    final row = chat.measuring;
    return [
      _counts(chat.sessionCount,'本次观看'),
      const Padding(padding:EdgeInsets.all(10),child:Text('统计去重后的直播消息，排除本地互动和系统提示。列表计数包含被显示选项隐藏的礼物。')),
      if (row != null) ...[
        _counts(row,now.isBefore(row.start) ? '等待开始' : row.within(now) ?
          '统计中 · 剩余 ' + row.end!.difference(now).inSeconds.toString() + ' 秒' : '统计已结束'),
        if (now.isBefore(row.end!))
          TextButton(onPressed:() => setState(() {
            if (now.isBefore(row.start)) { chat.measuring = null; } else { row.end = now; }
          }),child:Text(now.isBefore(row.start) ? '取消计划' : '提前结束')),
      ],
      const Divider(),
      TextField(controller:text,decoration:const InputDecoration(labelText:'关键词（可选）',hintText:'匹配消息或发送者')),
      Wrap(spacing:8,children:[
        ChoiceChip(label:const AstraText('倒计时'),selected:!timed,onSelected:(_) => setState(() => timed=false)),
        ChoiceChip(label:const Text('起止时间'),selected:timed,onSelected:(_) => setState(() => timed=true)),
      ]),
      if (timed) ...[
        ListTile(title:const AstraText('开始'),trailing:Text(start.format(context)),onTap:() async {
          final v = await chooseTime(start);
          if (mounted && v != null) setState(() => start = v);
        }),
        ListTile(title:const Text('结束'),trailing:Text(end.format(context)),onTap:() async {
          final v = await chooseTime(end);
          if (mounted && v != null) setState(() => end = v);
        }),
        const Text('按本地时间统计，支持跨午夜。只统计设置之后实际收到的消息。'),
      ] else
        ListTile(title:const Text('统计时长'),trailing:Text(seconds.toString() + ' 秒'),
          onTap:() => number('统计秒数',seconds,1,86400,(n) => setState(() => seconds=n))),
      FilledButton(onPressed:row != null && now.isBefore(row.end!) ? null : measure,
          child:Text(timed ? '安排统计' : '开始统计')),
    ];
  }

  List<Widget> options() {
    const prefix = 'danmakuConnection';
    Widget toggle(String key,String label,{String? sub}) => SwitchListTile(
        title:Text(label),subtitle:sub == null ? null : Text(sub),value:value(key) == true,onChanged:(v) => apply(key,v));
    Widget interval(String key,String title,{String unit = '秒'}) {
      final rule = preferenceRules[key];
      final current = value(key) as int;
      return ListTile(title:Text(title),trailing:Text(current.toString() + ' ' + unit),
        onTap:() => number(title,current,rule?.low?.toInt() ?? 60,rule?.high?.toInt() ?? 1800,(n) => apply(key,n)));
    }
    final policy = chat.policy;
    final daily = value(prefix + 'DailyMinute') as int;
    return [
      ListTile(title:Text(widget.source),subtitle:Text(chat.reason ?? switch (chat.state) {
        ChatStatus.active => '已连接',ChatStatus.idle => '未连接',ChatStatus.reconnecting => '等待重连',
        ChatStatus.starting => '连接中',ChatStatus.unavailable => '已断开',
      }),trailing:TextButton(onPressed:chat.state == ChatStatus.idle ? null : chat.connect,child:const AstraText('立即重连'))),
      ListTile(title:const Text('最近消息'),trailing:Text(_stamp(chat.lastEvent))),
      ListTile(title:const Text('重试次数'),trailing:Text(chat.attempts.toString() + ' / ' + policy.tries.toString())),
      ListTile(title:const Text('下次计划'),trailing:Text(_stamp(chat.nextPlan))),
      const Divider(),
      toggle(prefix + 'Managed','使用自定义重连计划',sub:'关闭时沿用默认断线恢复策略。开启后按下方设置执行。'),
      if (policy.managed) ...[
        toggle(prefix + 'RetryEnabled','失败后重试'),
        if (policy.auto) ...[
          interval(prefix + 'RetryCount','最大重试次数',unit:'次'),
          interval(prefix + 'RetrySeconds','重试间隔'),
          toggle('chat.checkQuiet','无消息时重连',sub:'安静的直播间也可能触发，默认关闭'),
          if (policy.idle > 0) interval('chat.quietSeconds','无消息时长'),
        ],
        toggle(prefix + 'PeriodicEnabled','周期重连'),
        if (policy.periodic != null) interval(prefix + 'PeriodicSeconds','周期间隔'),
        toggle(prefix + 'CountdownEnabled','本场倒计时重连'),
        if (policy.countdown != null) interval(prefix + 'CountdownSeconds','倒计时时长'),
        toggle(prefix + 'DailyEnabled','每日定时重连'),
        if (policy.daily != null)
          ListTile(title:const Text('每日重连时间'),trailing:Text(_clockText(daily)),onTap:() async {
            final v = await chooseTime(TimeOfDay(hour:daily ~/ 60,minute:daily%60));
            if (mounted && v != null) apply(prefix + 'DailyMinute',v.hour*60+v.minute);
          }),
      ],
    ];
  }

  Widget paid() {
    final all = chat.highlights.entries.toList().reversed.toList();
    final now = DateTime.now();
    final matching = all.where((r) {
      final event = r.value;
      if (query.isNotEmpty && !(event.author + ' ' + event.text).toLowerCase().contains(query)) return false;
      return switch (filter) {
        '当前' => event.expiresAt?.isAfter(now) ?? true,
        '未读' => !chat.readHighlights.contains(r.key),
        '低于 30' => event.cents > 0 && event.cents < 3000,
        '30 至 99' => event.cents >= 3000 && event.cents < 10000,
        '100 及以上' => event.cents >= 10000,
        _ => true,
      };
    }).toList();
    final total = matching.fold<int>(0,(a,r) => a+r.value.cents);
    final foreign = <String,int>{};
    for (final row in matching) {
      final gift = row.value.gift;
      if (gift != null && gift.currency.isNotEmpty && gift.total != null && row.value.cents == 0) {
        foreign.update(gift.currency,(v) => v + gift.total!,ifAbsent:() => gift.total!);
      }
    }
    final users = matching.map((v) => v.value.senderId.isEmpty ? v.value.author : v.value.senderId)
      .where((s) => s.isNotEmpty).toSet();
    return ListView.builder(itemCount:matching.length+1,itemBuilder:(ctx,index) {
      if (index == 0) return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('本次观看 · ' + matching.length.toString() + ' 条 · ' + users.length.toString() + ' 位发送者',
          style:Theme.of(context).textTheme.titleSmall),
        if (total > 0 || foreign.isEmpty)
          Text(_paidLabel(total),style:Theme.of(context).textTheme.headlineMedium),
        for (final amount in foreign.entries)
          Text(amount.value.toString() + ' ' + amount.key,style:Theme.of(context).textTheme.headlineSmall),
        const Text('按已收到的留言统计，离开房间清空。无金额的留言不计入合计。'),
        TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'昵称或留言关键词'),
          onChanged:(v) => setState(() => query=v.trim().toLowerCase())),
        Wrap(spacing:6,children:[
          for (final label in const ['全部','当前','未读','低于 30','30 至 99','100 及以上'])
            ChoiceChip(label:Text(label),selected:filter==label,onSelected:(_) => setState(() => filter=label)),
          if (matching.isNotEmpty) TextButton(onPressed:() => setState(() {
            chat.readHighlights.addAll(matching.map((e) => e.key));
          }),child:const Text('所选标为已读')),
        ]),
        if (matching.isEmpty) const Padding(padding:EdgeInsets.all(20),child:Text('暂无符合条件的醒目留言')),
      ]);
      final item = matching[index-1];
      final event = item.value;
      final read = chat.readHighlights.contains(item.key);
      return Card(key:ValueKey(item.key),color:read ? null : Theme.of(ctx).colorScheme.secondaryContainer,
        child:ListTile(
          title:Text(event.author.isEmpty ? '匿名用户' : event.author),
          subtitle:Text(event.text),
          trailing:Text(event.cents > 0 ? _paidLabel(event.cents) : event.gift?.displayValue(asYuan:false) ?? '—'),
          onTap:() => setState(() {
            if (read) { chat.readHighlights.remove(item.key); } else { chat.readHighlights.add(item.key); }
          }),
        ));
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(child:Padding(padding:const EdgeInsets.symmetric(horizontal:14),
    child:Column(children:[
      Row(children:[
        Expanded(child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for (final name in const ['统计','醒目留言','连接'].indexed)
            TextButton(autofocus:name.$1 == tab,onPressed:() => setState(() => tab = name.$1),
              child:Text(name.$2,style:TextStyle(fontWeight:tab == name.$1 ? FontWeight.w800 : FontWeight.w400,
                color:tab == name.$1 ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface))),
        ]))),
        IconButton(tooltip:'关闭',onPressed:() => Navigator.pop(context),icon:const Icon(Icons.close)),
      ]),
      Expanded(child:tab == 1 ? paid() : ListView(
        key:ValueKey(tab),padding:const EdgeInsets.only(bottom:28),children:tab == 0 ? stats() : options())),
    ])));
}
