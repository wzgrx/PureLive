part of '../astra_presentation.dart';

// Both the local editor and a visible chat message save to the same list.
// A repeated phrase moves to the front, even when all 20 slots are taken.
String? _rememberLocalPhrase(LocalInteraction local,String raw) {
  final value=raw.trim();
  if (value.isEmpty) return '保存失败';
  try {
    final previous=local.phrases.where((entry)=>entry!=value).toList();
    if (value.characters.length>120 || previous.length>=20) {
      return '最多 20 条常用语，每条最多 120 个字';
    }
    local.configure({'phrases':[value,...previous]});
    return null;
  } on Failure catch (error) {
    return error.description;
  } catch (_) {
    return '保存失败';
  }
}

Future<void> _localTools(BuildContext context,Services services,{
  LocalInteraction? local,Room? room,ValueChanged<InteractionRecord>? display,
}) async {
  if (room==null && services.televisionLayout) {
    await Navigator.push<void>(context,MaterialPageRoute<void>(
      builder:(_)=>_LocalTools(services,local??LocalInteraction(services.library),null,null)));
    return;
  }
  await showModalBottomSheet<void>(
  context:context,useSafeArea:true,isScrollControlled:true,
  constraints:const BoxConstraints(maxWidth:680),
  builder:(ctx) => FractionallySizedBox(heightFactor:room != null && MediaQuery.sizeOf(ctx).height >= 640 ? .53 : .86,child:SafeArea(
    child:_LocalTools(services,local ?? LocalInteraction(services.library),room,display),
  )),
  );
}

class _LocalTools extends StatefulWidget {
  const _LocalTools(this.s,this.local,this.room,this.display,{this.detail});
  final String? detail;
  final Services s;
  final LocalInteraction local;
  final Room? room;
  final ValueChanged<InteractionRecord>? display;
  @override
  State<_LocalTools> createState() => _LocalToolsState();
}

class _LocalToolsState extends State<_LocalTools> {
  LocalInteraction get local => widget.local;
  Room? get room => widget.room;
  String get source => room?.id.source ?? local.read('previewPlatform').toString();
  late String tab = room == null || !local.enabled ? '设置' : '本地礼物';
  String category = '全部';
  String? error;
  List<InteractionRecord>? _records;

  void run(VoidCallback op) {
    if (!mounted) return;
    setState(() {
      error = null;
      try {
        op();
        _records = null;
      } on Failure catch (e) {
        error = e.description;
      } catch (_) {
        error = '本机存储出错，请检查可用空间';
      }
    });
  }
  void save(String key,Object value) => run(() => local.configure({key:value}));

  Future<void> credit() async {
    if (widget.s.televisionLayout) {
      const options=[500,2000,10000];
      final choice=await _systemChoice(context,true,'增加本地余额',
          [for (final n in options) '＋ $n 本地币'],info:'仅供本机模拟使用，无需付款。');
      if (mounted && choice!=null) run(()=>local.addCredit(options[choice]));
      return;
    }
    var selected=500;
    final value=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,draw)=>AlertDialog(title:const AstraText('增加本地余额'),scrollable:true,
        content:SizedBox(width:390,child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('仅用于本机模拟礼物，无需支付。'),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:6,children:[
              for(final amount in [500,2000,10000]) ChoiceChip(
                selected:amount==selected,label:Text('＋'+amount.toString()),
                onSelected:(_)=>draw(()=>selected=amount)),
            ]),
            const SizedBox(height:10),
            Text('增加后余额 '+(local.coins+selected).toString()+' 本地币',
              style:Theme.of(ctx).textTheme.bodyMedium),
          ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,selected),child:const Text('增加余额')),
        ])));
    if (value != null && mounted) run(() => local.addCredit(value));
  }

  void gift(LocalItem item,int count) {
    final target = room;
    if (target == null || widget.display == null) return;
    run(() => widget.display!(local.sendGift(target,item,count)));
  }

  Future<void> choose(LocalItem item) async {
    var count = 1;
    final result = await showModalBottomSheet<int>(
      context:context,useSafeArea:true,isScrollControlled:true,
      constraints:const BoxConstraints(maxWidth:540),
      builder:(ctx) => StatefulBuilder(builder:(context,refresh) => SafeArea(
        child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(item.caption + ' · 选择数量',style:Theme.of(context).textTheme.titleLarge),
            Padding(padding:const EdgeInsets.symmetric(vertical:12),
              child:Text('本地余额 ' + local.coins.toString() + ' · 仅本机可见')),
            LayoutBuilder(builder:(_,box) => Wrap(spacing:8,runSpacing:8,children:[
              for (final amount in const [1,10,66,520])
                SizedBox(width:box.maxWidth < 260 ? box.maxWidth : (box.maxWidth - 8) / 2,
                  child:ChoiceChip(
                    label:Text(amount.toString() + '\n' + (item.cost * amount).toString() + ' 本地币',textAlign:TextAlign.center),
                    selected:count == amount,onSelected:(_) => refresh(() => count = amount),
                  )),
            ])),
            const SizedBox(height:16),
            OverflowBar(alignment:MainAxisAlignment.end,spacing:8,children:[
              TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
              FilledButton(onPressed:() => Navigator.pop(ctx,count * item.cost <= local.coins ? count : 0),
                child:Text(count * item.cost <= local.coins ? '发送礼物' : '增加余额')),
            ]),
          ],
        )),
      )),
    );
    if (!mounted || result == null) return;
    if (result == 0) { await credit(); return; }
    gift(item,result);
  }

  Future<void> phrases() async {
    final raw=widget.s.televisionLayout?
        await _TvEditor.of(widget.s).askFor(context,widget.s,'新增常用语','最多 120 个字',limit:120):
        await _newPhrase(context);
    if (!mounted || raw == null || raw.isEmpty) return;
    final result=_rememberLocalPhrase(local,raw);
    if(result!=null) setState(()=>error=ClientWords.of(context,result));
    else setState(()=>error=null);
  }

  void say(String text) {
    final target = room;
    if (target == null || widget.display == null || !local.enabled) return;
    run(() => widget.display!(local.chat(target,text)));
    if (error == null) Navigator.pop(context);
  }

  Future<void> clear() async {
    final confirmed = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:const Text('清空所有本地互动记录？'),
      content:const Text('此操作会永久清除互动记录。余额、等级、常用语和观看历史会保留。'),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const Text('保留')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('清空')),
      ],
    ));
    if (confirmed == true && mounted) run(local.clear);
  }

  Future<void> _exportRecords() async {
    try {
      final saved = await widget.s.saveInteractions(local.exportRecords());
      if (saved && mounted) notice(context,'已导出本地互动记录');
    } catch (_) {
      if (mounted) setState(() => error = '导出失败，请检查目标文件夹');
    }
  }

  Widget history() {
    final records = _records ??= local.journal.records();
    final filtered = _filteredRecords(records);
    return ListView.builder(padding:const EdgeInsets.only(bottom:16),itemCount:filtered.length + 1,itemBuilder:(_,i) {
      if (i == 0) return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Wrap(spacing:6,children:[for (final value in const ['全部','弹幕','礼物','其他'])
          ChoiceChip(selected:category == value,label:Text(value),onSelected:(_) => setState(() => category = value))]),
        Wrap(spacing:8,children:[
          TextButton(onPressed:records.isEmpty ? null : clear,child:const AstraText('清空全部')),
          TextButton(onPressed:records.isEmpty ? null : _exportRecords,child:const AstraText('导出全部记录')),
        ]),
        if (filtered.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('暂无记录')),
      ]);
      final r = filtered[i-1];
      final time = _recordTime(r);
      return ListTile(contentPadding:EdgeInsets.zero,title:Text(local.description(r),maxLines:3,overflow:TextOverflow.ellipsis),
        subtitle:Text(time + (r.label.isEmpty ? '' : ' · ' + r.label)),
        trailing:room != null && local.enabled && widget.display != null &&
            [InteractionType.chat,InteractionType.gift].contains(r.type) ?
          TextButton(onPressed:() {
            widget.display!(r);
            Navigator.pop(context);
          },child:const Text('重放')) : null,
      );
    });
  }

  Future<void> _editNickname() async {
    final value=await _TvEditor.of(widget.s).askFor(context,widget.s,
        '本地昵称','最多 24 个字',initial:local.nickname,limit:24);
    if (!mounted || value==null || value.trim().isEmpty) return;
    save('userName',value.trim().characters.take(24).toString());
  }

  Future<void> _choosePreview() async {
    final sites=widget.s.catalog.all.where((site)=>LocalItem.platforms.contains(site.id)).toList();
    final selected=sites.indexWhere((site)=>site.id==source)+1;
    final choice=await _systemChoice(context,true,'选择预览平台',
        ['通用',for(final site in sites) site.title],selected:selected);
    if (mounted && choice!=null) save('previewPlatform',choice==0?'generic':sites[choice-1].id);
  }

  Widget _tvSettings() {
    Widget flag(String key,String label,{bool first=false}) {
      final enabled=local.read(key)==true;
      return _systemLine(true,label,()=>save(key,!enabled),toggle:enabled,first:first);
    }
    Widget pick(String key,String title,Map<String,String> items) {
      final selected=local.read(key);
      return _systemLine(true,title,() async {
        final index=await _systemChoice(context,true,title,items.values.toList(),
          selected:items.keys.toList().indexWhere((v)=>v==selected));
        if (mounted && index!=null) save(key,items.keys.elementAt(index));
      },value:items[selected]??items.values.first);
    }
    final today=local.today;
    return _systemPanel(context,true,ClientWords.of(context,'本地互动'),[
      flag('enabled','启用本地互动',first:true),
      if (error!=null) Padding(padding:const EdgeInsets.all(12),child:Text(error!)),
      if (local.enabled) ...[
        _systemLine(true,'本地昵称',_editNickname,value:local.nickname),
        pick('title',ClientWords.of(context,'本地称号'),
          LocalInteraction.titles.map((key,value)=>MapEntry(key,ClientWords.of(context,value)))),
        _systemLine(true,'礼物预览平台',_choosePreview,
          value:widget.s.catalog.all.where((v)=>v.id==source).firstOrNull?.title??'通用'),
        _systemLine(true,'增加本地余额',credit,value:local.coins.toString()+'  ·  仅用于本机模拟'),
        _systemLine(true,'本地礼物',()=>_tvLocalPage('本地礼物')),
        _systemLine(true,'常用语',()=>_tvLocalPage('常用语')),
        _systemLine(true,'本地弹幕样式',()=>_editStyle(context,local),icon:AstraIcons.tune),
        flag('growthEnabled','观看和本地弹幕增加经验'),
        Padding(padding:const EdgeInsets.all(12),child:Text(
          'Lv.${local.level}   ${local.xp%500} / 500   今日观看 ${today['watchExp']} / 300   弹幕 ${today['chatExp']} / 50')),
        flag('showAsDanmaku','本地消息显示在画面上'),
        flag('showLevelBadge','显示本地等级'),
        flag('showPlatformBadge','显示本地徽章'),
        flag('replayOnEnter','重进房间显示最近一天的本地弹幕'),
        flag('enableGiftEffects','本地礼物特效'),
        if (local.read('enableGiftEffects') == true)
          pick('giftEffectLevel','礼物特效范围',const {'all':'全部','bigOnly':'仅大型','off':'关闭'}),
      ],
      _systemLine(true,'互动记录',()=>_tvLocalPage('互动记录'),icon:AstraIcons.recent),
    ]);
  }

  Future<void> _tvLocalPage(String title) async {
    await Navigator.push<void>(context,MaterialPageRoute<void>(
      builder:(_)=>_LocalTools(widget.s,local,null,null,detail:title)));
    if (mounted) setState(()=>_records=null);
  }

  Widget _tvDetail(String detail) {
    if (detail=='本地礼物') {
      return _systemPanel(context,true,detail,[
        _systemLine(true,'预览平台',_choosePreview,first:true,
            value:widget.s.catalog.all.where((v)=>v.id==source).firstOrNull?.title??'通用'),
        for(final item in LocalItem.forSource(source))
          Padding(padding:const EdgeInsets.all(14),child:Text(
            '${item.picture}　${item.name}　${item.cost} 本地币 / 个')),
      ]);
    }
    if (detail=='常用语') {
      return _systemPanel(context,true,detail,[
        _systemLine(true,'新增常用语',phrases,first:true,icon:Icons.add),
        if(error!=null) Text(error!),
        for(final phrase in local.phrases)
          _TvRow(phrase,() async {
            final action=await _systemChoice(context,true,'移除常用语？',['保留','移除'],info:phrase);
            if(mounted && action==1) save('phrases',local.phrases..remove(phrase));
          },key:ValueKey(phrase),value:'移除'),
      ]);
    }
    final records=_records??=local.journal.records();
    final filtered=_filteredRecords(records);
    const types=['全部','弹幕','礼物','其他'];
    return _TvLayout(detail,ListView.builder(
      padding:const EdgeInsets.symmetric(horizontal:12),itemCount:filtered.length+1,
      itemBuilder:(ctx,i) {
        if (i==0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          _systemLine(true,'记录类型',() async {
            final index=await _systemChoice(ctx,true,'记录类型',types,selected:types.indexOf(category));
            if(mounted && index!=null) setState(()=>category=types[index]);
          },first:true,value:category),
          if (records.isNotEmpty) ...[
            _systemLine(true,'导出全部记录',_exportRecords),
            _systemLine(true,'清空全部',clear),
          ],
          if (error!=null) Text(error!),
          if (filtered.isEmpty) const Text('暂无记录'),
        ]);
        final row=filtered[i-1];
        final time=_recordTime(row);
        return _TvRow(local.description(row),()=>_systemChoice(context,true,time,
          const ['关闭'],info:local.description(row)),value:time);
      },
    ));
  }

  String _recordTime(InteractionRecord r) => r.type==InteractionType.legacy
      ? '旧版文字记录 · 日期未知'
      : LocalInteraction.day(r.at)+' '+_clockText(r.at.hour*60+r.at.minute);

  List<InteractionRecord> _filteredRecords(List<InteractionRecord> records) =>
      records.where((r) => switch (category) {
        '弹幕' => r.type == InteractionType.chat,
        '礼物' => r.type == InteractionType.gift,
        '其他' => r.type != InteractionType.chat && r.type != InteractionType.gift,
        _ => true,
      }).toList();

  Widget settings() {
    Widget toggle(String key,String title) => SwitchListTile(contentPadding:EdgeInsets.zero,
      title:Text(title),value:local.read(key) == true,onChanged:(v) => save(key,v));
    final today = local.today;
    return ListView(padding:const EdgeInsets.only(bottom:24),children:[
      toggle('enabled','启用本地互动'),
      if (local.enabled) ...[
        ListTile(contentPadding:EdgeInsets.zero,title:const AstraText('本地昵称'),subtitle:Text(local.nickname),
          trailing:const Icon(Icons.edit_outlined),onTap:_editNickname),
        const AstraText('本地称号'),
        Wrap(spacing:6,children:[for(final pair in LocalInteraction.titles.entries)
          ChoiceChip(label:AstraText(pair.value),selected:local.read('title') == pair.key,onSelected:(_) => save('title',pair.key))]),
        const Divider(),
        Text('Lv.' + local.level.toString() + '    ' + (local.xp % 500).toString() + ' / 500'),
        Padding(padding:const EdgeInsets.symmetric(vertical:8),child:LinearProgressIndicator(value:(local.xp % 500) / 500)),
        Text('今日观看经验 ' + today['watchExp'].toString() + ' / 300    弹幕 ' + today['chatExp'].toString() + ' / 50'),
        toggle('growthEnabled','观看和本地弹幕增加经验'),
        toggle('showAsDanmaku','本地消息显示在画面上'),
        toggle('showLevelBadge','显示本地等级'),
        toggle('showPlatformBadge','显示本地徽章'),
        toggle('replayOnEnter','重进房间显示最近一天的本地弹幕'),
        toggle('enableGiftEffects','本地礼物特效'),
        if (local.read('enableGiftEffects') == true)
          Wrap(spacing:6,children:[for (final p in const {'all':'全部','bigOnly':'仅大型','off':'关闭'}.entries)
            ChoiceChip(label:Text(p.value),selected:local.read('giftEffectLevel') == p.key,
              onSelected:(_) => save('giftEffectLevel',p.key))]),
        ListTile(contentPadding:EdgeInsets.zero,title:const AstraText('本地弹幕样式'),
          trailing:const Icon(AstraIcons.adjust),onTap:() => _editStyle(context,local)),
      ],
    ]);
  }

  Widget gifts() => ListView(padding:const EdgeInsets.only(bottom:12),children:[
    if (room == null)
      ListTile(contentPadding:EdgeInsets.zero,title:const AstraText('礼物预览平台'),
        subtitle:Text(widget.s.catalog.all.where((p) => p.id == source).firstOrNull?.title ?? '通用'),
        trailing:const Icon(Icons.expand_more),onTap:() async {
          final result = await showDialog<String>(context:context,builder:(ctx) => SimpleDialog(
            title:const Text('选择预览平台'),children:[
              SimpleDialogOption(onPressed:() => Navigator.pop(ctx,'generic'),child:const AstraText('通用')),
              for (final p in widget.s.catalog.all.where((p) => LocalItem.platforms.contains(p.id)))
                SimpleDialogOption(onPressed:() => Navigator.pop(ctx,p.id),child:Text(p.title)),
            ]));
          if (mounted && result != null) save('previewPlatform',result);
        }),
    ListTile(contentPadding:EdgeInsets.zero,title:Text('本地余额  ' + local.coins.toString()),
      subtitle:Text('仅模拟使用 · ' + LocalItem.unit(source)),
      trailing:TextButton(onPressed:credit,child:const Text('增加余额'))),
    if (room != null) const Text('轻点赠送一个，长按选择数量，3 秒内同礼物连送'),
    for (final item in LocalItem.forSource(source))
      ListTile(contentPadding:EdgeInsets.zero,leading:CircleAvatar(
        backgroundColor:Color(item.argb).withValues(alpha:.12),child:Text(item.picture)),
        title:Text(item.name),subtitle:Text(item.cost.toString() + ' 本地币 / 个'),
        onTap:room == null ? null : () => gift(item,1),
        onLongPress:room == null ? null : () => choose(item),
        trailing:room == null ? null : TextButton(onPressed:() => choose(item),child:const AstraText('选择数量')),
      ),
  ]);

  Widget words() {
    final recent = local.recent;
    return ListView(children:[
      if (room != null && recent.isNotEmpty) ...[
        const Text('最近使用'),
        Wrap(spacing:6,children:[for (final text in recent) ActionChip(label:Text(text),onPressed:() => say(text))]),
      ],
      ListTile(contentPadding:EdgeInsets.zero,title:const AstraText('常用语'),trailing:IconButton(
        tooltip:'新增常用语',onPressed:phrases,icon:const Icon(Icons.add))),
      for (final text in local.phrases)
        ListTile(contentPadding:EdgeInsets.zero,title:Text(text),
          onTap:room == null ? null : () => say(text),
          trailing:IconButton(tooltip:'移除',onPressed:() => save('phrases',local.phrases..remove(text)),icon:const Icon(Icons.close))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (room==null && widget.s.televisionLayout) {
      final detail=widget.detail;
      return detail==null ? _tvSettings() : _tvDetail(detail);
    }
    return Padding(padding:const EdgeInsets.symmetric(horizontal:18),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:AstraText('本地互动',style:Theme.of(context).textTheme.titleLarge)),
        IconButton(tooltip:'关闭',onPressed:() => Navigator.pop(context),icon:const Icon(Icons.close)),
      ]),
      if (error != null || MediaQuery.sizeOf(context).height >= 380)
        Text(error ?? '所有互动仅在当前设备可见',style:TextStyle(
          color:error == null ? Theme.of(context).colorScheme.onSurfaceVariant : Theme.of(context).colorScheme.error)),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        for (final name in [if (local.enabled) ...['本地礼物','常用语','弹幕样式'],'互动记录','设置'])
          Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(
            label:Text(name),autofocus:name == tab,selected:tab == name,
            onSelected:(_) {
              if (name == '弹幕样式') { _editStyle(context,local); return; }
              setState(() { error = null; tab = name; });
            })),
      ])),
      Expanded(child:switch (tab) {
        '互动记录' => history(),
        '常用语' => words(),
        '本地礼物' => gifts(),
        _ => settings(),
      }),
    ]),
    );
  }
}

typedef _GiftNotice = ({InteractionRecord record,LocalItem gift,String name});

class _GiftEffects extends StatefulWidget {
  const _GiftEffects({super.key});
  @override
  State<_GiftEffects> createState() => _GiftEffectsState();
}

class _GiftEffectsState extends State<_GiftEffects> with SingleTickerProviderStateMixin {
  final _items = <_GiftNotice>[];
  late final AnimationController animation = AnimationController(vsync:this,duration:const Duration(seconds:3))
    ..addStatusListener((s) {
      if (s != AnimationStatus.completed || !mounted || _items.isEmpty) return;
      setState(() => _items.removeAt(0));
      if (_items.isNotEmpty) animation.forward(from:0);
    });

  void show(InteractionRecord record,LocalItem gift,String name) {
    final index = _items.indexWhere((e) => e.record.key == record.key);
    final notice = (record:record,gift:gift,name:name);
    if (index == -1 && _items.length >= 5) return;
    setState(() {
      if (index == -1) {
        _items.add(notice);
      } else {
        _items[index] = notice;
      }
    });
    if (index == 0 || _items.length == 1) animation.forward(from:index == 0 ? .18 : 0);
  }

  void clear() {
    animation.stop();
    setState(_items.clear);
  }
  @override
  void dispose() { animation.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final current = _items.first;
    final quiet = MediaQuery.disableAnimationsOf(context);
    final large = current.gift.cost >= 1000;
    final small = current.gift.cost < 100;
    final color = Color(current.gift.argb);
    return RepaintBoundary(child:AnimatedBuilder(
      animation:animation,
      builder:(_,child) {
        final t = animation.value;
        final alpha = math.min(1.0,math.min(t*8,(1-t)*7)).clamp(0.0,1.0);
        final move = quiet ? 0.0 : small ? .8-t*1.6 : -.18*(1-alpha);
        return Align(alignment:Alignment(move,small ? -.47 : .28),
          child:Opacity(opacity:quiet ? 1 : alpha,child:child));
      },
      child:Container(
        margin:const EdgeInsets.symmetric(horizontal:14),
        padding:EdgeInsets.symmetric(horizontal:large ? 18 : 12,vertical:large ? 12 : 7),
        constraints:const BoxConstraints(maxWidth:340),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(32),
          gradient:LinearGradient(colors:[const Color(0xe925194a),Color.lerp(color,Colors.black,.48)!.withValues(alpha:.92)]),
          border:Border.all(color:color.withValues(alpha:.65)),
          boxShadow:large ? [BoxShadow(blurRadius:14,color:color.withValues(alpha:.26))] : null),
        child:Row(mainAxisSize:MainAxisSize.min,children:[
          Text(current.gift.picture,style:TextStyle(fontSize:large ? 28 : 20)),
          const SizedBox(width:8),
          Flexible(child:Text(current.name + ' · ' + current.gift.name,maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w600))),
          const SizedBox(width:8),
          Text('×' + current.record.quantity.toString(),style:const TextStyle(
            fontWeight:FontWeight.w800,color:Colors.white,fontSize:17)),
        ]),
      ),
    ));
  }
}

Future<String?> _newPhrase(BuildContext context) {
  var text='';
  return showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,draw) {
    final trimmed=text.trim();
    void save(){ if (trimmed.isNotEmpty) Navigator.pop(ctx,trimmed); }
    return AlertDialog(title:const AstraText('新增常用语'),scrollable:true,content:TextField(
      autofocus:true,maxLength:120,maxLines:1,textInputAction:TextInputAction.done,
      onChanged:(value)=>draw(()=>text=value),onSubmitted:(_)=>save(),
      decoration:InputDecoration(hintText:'输入一条本地弹幕',counterText:'还可输入 '+(120-text.characters.length).toString()+' 字')),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:trimmed.isEmpty?null:save,child:const AstraText('保存')),
      ]);
  }));
}
