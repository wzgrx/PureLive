part of '../astra_presentation.dart';

// Kila questions and Douyu paid messages may carry a sender portrait.
// Use the same bounded, visibility-aware image pool as the room header.
Widget? _questionPortrait(Covers? covers,ChatEvent event,double size) {
  final icon=event.gift?.icon;
  if (covers==null || event.kind!=ChatKind.highlight || event.author.trim().isEmpty ||
      icon==null || icon.scheme!='https' || icon.host.isEmpty || icon.userInfo.isNotEmpty ||
      icon.hasPort || icon.hasFragment) return null;
  return ExcludeSemantics(child:_portraitImage(covers,icon,size));
}

class _HighlightPanel extends StatefulWidget {
  const _HighlightPanel(this.chat,{super.key,required this.history,required this.showNames,this.questionCovers});
  final bool showNames;
  final Covers? questionCovers;
  final ChatSession chat;
  final bool history;

  @override
  State<_HighlightPanel> createState()=>_HighlightPanelState();
}

class _HighlightPanelState extends State<_HighlightPanel> {
  final search=TextEditingController();
  String query='';
  late int scope=widget.history?2:0;
  int category=0;
  HighlightTier? tier;
  bool expanded=true;
  List<HighlightRow> rows=[];
  List<HighlightRow> matches=[];
  Map<String,int> positions={};
  Map<HighlightTier,int> tiers={};
  late HighlightReport report;
  Object? _selection;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  // The parent ticks once per second. Reuse the parsed prices and sender
  // ranking until the visible set, read state or an expiry actually changes.
  void _sync() {
    final chat=widget.chat,now=DateTime.now();
    final next=(scope,category,tier,query,widget.showNames);
    var changed=rows.length!=chat.highlights.length;
    if (!changed) {
      var pos=rows.length;
      for (final item in chat.highlights.entries) {
        final prior=rows[--pos];
        if (prior.key!=item.key || !identical(prior.event,item.value) ||
            prior.current!=chat.isCurrentCard(item.value,now) ||
            prior.read!=chat.readHighlights.contains(item.key)) {
          changed=true;
          break;
        }
      }
    }
    if (changed) {
      rows=[for (final item in chat.highlights.entries)
        HighlightRow(item.key,item.value,chat.isCurrentCard(item.value,now),
            chat.readHighlights.contains(item.key))].reversed.toList(growable:false);
    } else if (next==_selection) {
      return;
    }
    _selection=next;
    tiers={};
    matches=[];
    positions={};
    for (final row in rows) {
      final event=row.event;
      if (scope==1 && !row.current || scope==2 && row.current || scope==3 && row.read) continue;
      if (category==1 && event.membership || category==2 && !event.membership) continue;
      if (query.isNotEmpty && (!widget.showNames || !event.author.toLowerCase().contains(query)) &&
          !event.text.toLowerCase().contains(query)) continue;
      if (!event.membership) tiers.update(row.tier,(n)=>n+1,ifAbsent:()=>1);
      if (tier!=null && (event.membership || row.tier!=tier)) continue;
      positions[row.key]=matches.length+1;
      matches.add(row);
    }
    report=HighlightReport(matches);
  }

  String _word(String value)=>ClientWords.of(context,value);

  String _tier(HighlightTier value) {
    if (value==HighlightTier.other || value==HighlightTier.missing) return _word(value.title);
    if (Localizations.localeOf(context).languageCode=='zh') return value.title;
    return switch (value) {
      HighlightTier.below50=>'CNY < 50',
      HighlightTier.from50=>'CNY 50 – < 100',
      HighlightTier.from100=>'CNY 100 – < 500',
      HighlightTier.from500=>'CNY 500 – < 1 000',
      HighlightTier.from1000=>'CNY 1 000 – < 2 000',
      HighlightTier.from2000=>'CNY ≥ 2 000',
      _=>_word(value.title),
    };
  }

  Widget _summary(BuildContext context) {
    final theme=Theme.of(context);
    final amounts=report.prices.totals.toList();
    return Card(clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Semantics(expanded:expanded,child:ListTile(
        contentPadding:const EdgeInsetsDirectional.only(start:16,end:10),
        title:Text(_word('筛选结果')+' · '+report.count.toString()+' / '+rows.length.toString()),
        subtitle:Text([_word('发送者')+' '+report.senderCount.toString(),
          _word('生效中')+' '+report.active.toString(),
          _word('已结束')+' '+(report.count-report.active).toString()].join(' · ')),
        trailing:Icon(expanded?Icons.expand_less:Icons.expand_more),
        onTap:()=>setState(()=>expanded=!expanded))),
      if (expanded) Padding(padding:const EdgeInsets.fromLTRB(16,0,16,14),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text([_word('醒目留言')+' '+(report.count-report.members).toString(),
            _word('舰长及会员')+' '+report.members.toString(),_word('未读')+' '+report.unread.toString()].join(' · ')),
          if (amounts.isNotEmpty) ...[
            const SizedBox(height:12),
            Wrap(spacing:18,runSpacing:6,children:[
              for (final price in amounts)
                Text(price.display,style:theme.textTheme.titleMedium?.copyWith(
                  color:theme.colorScheme.primary,fontWeight:FontWeight.w700)),
            ]),
          ],
          if (report.unpriced>0) Text(_word('无明确金额')+' '+report.unpriced.toString()+' · '+_word('未计入合计'),
              style:theme.textTheme.bodySmall),
          if (widget.showNames && report.top.isNotEmpty) ...[
            const Divider(height:24),
            AstraText('主要发送者 · 前五名',style:theme.textTheme.titleSmall),
            for (final (i,item) in report.top.indexed)
              Padding(padding:const EdgeInsets.only(top:7),child:Row(
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                  SizedBox(width:23,child:Text((i+1).toString(),style:theme.textTheme.labelLarge)),
                  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(item.name,maxLines:1,overflow:TextOverflow.ellipsis),
                    if (item.prices.totals.isNotEmpty)
                      Text(item.prices.totals.map((p)=>p.display).join(' · '),style:theme.textTheme.bodySmall),
                  ])),
                  const SizedBox(width:8),
                  Text('×'+item.count.toString()),
                ])),
            const SizedBox(height:10),
            AstraText('按单一单位的最高合计排序，同额再看条数。各币种和平台单位分列，未换算。',
                style:theme.textTheme.bodySmall),
          ],
        ])),
    ]));
  }

  Widget _chips(List<String> options,int selected,ValueChanged<int> update) =>
      Wrap(spacing:6,runSpacing:2,children:[
        for (final (i,label) in options.indexed)
          ChoiceChip(label:AstraText(label),showCheckmark:false,selected:selected==i,
              onSelected:(_)=>setState(()=>update(i))),
      ]);

  Widget _controls() => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    TextField(controller:search,decoration:InputDecoration(prefixIcon:const Icon(AstraIcons.search),
        hintText:_word(widget.showNames?'昵称或留言关键词':'输入关键词'),suffixIcon:search.text.isEmpty?null:IconButton(
          onPressed:(){search.clear();setState(()=>query='');},tooltip:_word('清空搜索'),icon:const Icon(Icons.close))),
      onChanged:(v)=>setState(()=>query=v.trim().toLowerCase())),
    const SizedBox(height:8),
    _chips(const ['全部状态','当前','本次观看历史','未读'],scope,(i)=>scope=i),
    _chips(const ['全部类型','醒目留言','舰长及会员'],category,(i){category=i;tier=null;}),
    if (tiers.isNotEmpty || tier!=null) Wrap(spacing:6,runSpacing:2,children:[
      for (final level in HighlightTier.values)
        if (tiers.containsKey(level) || tier==level)
          FilterChip(label:Text(_tier(level)+' · '+(tiers[level]??0).toString()),
              selected:tier==level,showCheckmark:false,onSelected:(enabled)=>setState(()=>tier=enabled?level:null)),
    ]),
    _summary(context),
    Wrap(spacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
      AstraText('本场保留 {n} / {limit} 条，离开房间清空。',args:{'n':rows.length,'limit':ChatSession.highlightLimit},
          style:Theme.of(context).textTheme.bodySmall),
      if (report.unread>0)
        TextButton(onPressed:(){
          widget.chat.markCards(matches.map((e)=>(e.key,e.event)),read:true);
          if (mounted) setState((){});
        },child:const AstraText('所选标为已读')),
      if (scope!=0 || category!=0 || tier!=null || search.text.isNotEmpty)
        TextButton(onPressed:()=>setState((){
          scope=0;category=0;tier=null;query='';search.clear();
        }),child:const AstraText('清除筛选')),
    ]),
    if (rows.length==ChatSession.highlightLimit)
      const AstraText('已达到保留上限，仅统计最近 {limit} 条。',args:{'limit':ChatSession.highlightLimit}),
    if (matches.isEmpty)
      const Padding(padding:EdgeInsets.symmetric(vertical:20),child:AstraText('暂无符合条件的醒目留言')),
  ]);

  @override
  Widget build(BuildContext context) {
    _sync();
    return ListView.builder(padding:const EdgeInsets.only(bottom:28),
      // Preserve TV and keyboard focus when the newest row is inserted
      // above the current selection or another message expires.
      findChildIndexCallback:(key)=>key is ValueKey<String>?positions[key.value]:null,
      itemCount:matches.length+1,itemBuilder:(ctx,index){
        if (index==0) return _controls();
        final row=matches[index-1],event=row.event;
        return Card(key:ValueKey(row.key),color:row.read?null:Theme.of(ctx).colorScheme.secondaryContainer,
          child:ListTile(
            leading:widget.showNames?_questionPortrait(widget.questionCovers,event,32):null,
            title:Text(widget.showNames?(event.author.trim().isEmpty?_word('匿名用户'):event.author):event.text),
            subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              if (widget.showNames) Text(event.text),
              const SizedBox(height:4),
              Text([if (event.membership) _word('舰长及会员'),_word(row.current?'生效中':'已结束'),
                if (!row.read) _word('未读'),
                if (event.priceLabel.trim().isNotEmpty) event.priceLabel
                else if (row.price!=null) row.caption].join(' · '),
                style:Theme.of(ctx).textTheme.labelMedium),
            ]),
            onTap:(){
              widget.chat.markCards([(row.key,event)],read:!row.read);
              if (mounted) setState((){});
            }));
      });
  }
}
