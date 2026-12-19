part of '../astra_presentation.dart';

typedef TvSourceCounts=({int lists,int channels,int programmes});
typedef TvSourceEntry=({String key,String title,String detail,bool guide,
    bool current,VoidCallback manage});
typedef TvSourceChoice=({String id,String title,IconData icon,bool? active});

/// The counts stay outside both scroll surfaces. On a narrow or enlarged
/// screen the number takes precedence, with the complete label for readers.
class TvSourceSummary extends StatelessWidget {
  const TvSourceSummary(this.counts,{super.key,this.busy=false,this.progress,this.television=false});
  final TvSourceCounts counts;
  final bool busy,television;
  final ValueNotifier<({int current,int total})?>? progress;

  // A pinned summary has to fit at exactly the same scale as the menu.
  // Otherwise it belongs in the first scrollable pane, where Up from
  // the first import action can expose its entire contents.
  bool fitsHeader(BuildContext context,double width,double height) {
    if (!television || width<=8 || height<=16) return false;
    final style=_tvMenuText(context);
    final scale=MediaQuery.textScalerOf(context);
    final direction=Directionality.of(context);
    bool fits(String label,double space) {
      if (space<=0) return false;
      final probe=TextPainter(text:TextSpan(text:label,style:style),
          textDirection:direction,textScaler:scale,locale:Localizations.maybeLocaleOf(context),
          maxLines:1,ellipsis:'…');
      try {
        probe.layout(maxWidth:space);
        return !probe.didExceedMaxLines && probe.height.ceil()+18<=height;
      } finally {probe.dispose();}
    }
    final cell=(width-8)/3-28;
    for (final count in [counts.lists,counts.channels,counts.programmes]) {
      if (!fits(count.toString(),cell)) return false;
    }
    // Reserve room for either state from the start. A progress tick
    // must not move a focused action to a different scrollable.
    return progress==null || fits(ClientWords.of(context,'正在同步网络来源 {current} / {total}',
        args:const {'current':888888,'total':888888}),width-8);
  }

  Widget _tvTotals(BuildContext context,ColorScheme colors) {
    final style=_tvMenuText(context).copyWith(color:colors.onSurface);
    final secondary=_tvMenuDetail(context).copyWith(color:colors.onSurfaceVariant);
    final scale=MediaQuery.textScalerOf(context);
    final direction=Directionality.of(context);
    double width(String value,TextStyle font) {
      final painter=TextPainter(text:TextSpan(text:value,style:font),
          textDirection:direction,textScaler:scale,maxLines:1);
      try {
        painter.layout();
        return painter.width.ceilToDouble();
      } finally { painter.dispose(); }
    }
    final values=[
      (Icons.playlist_play,ClientWords.of(context,'播放列表'),counts.lists.toString()),
      (Icons.live_tv,ClientWords.of(context,'频道'),counts.channels.toString()),
      (Icons.event_note,ClientWords.of(context,'节目'),counts.programmes.toString()),
    ];
    final widest=values.map((v)=>width(v.$3,style)).reduce(math.max);
    // All three counts use the same text scale. Give up the caption or
    // move the whole metric to a new line before shrinking a single value.
    return LayoutBuilder(builder:(_,box) {
      final columns=box.maxWidth>=3*(widest+28)?3:box.maxWidth>=2*(widest+28)?2:1;
      final slot=box.maxWidth/columns;
      final label=values.every((v)=>width(v.$2,secondary)+widest+34<=slot);
      return Wrap(alignment:WrapAlignment.center,runSpacing:4,children:[
        for (final (icon,word,count) in values)
          SizedBox(width:slot,child:Semantics(label:word+' · '+count,excludeSemantics:true,
            child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              if (slot>=24) ...[
                Icon(icon,size:18,color:colors.primary),const SizedBox(width:6),
              ],
              if (label) ...[
                Text(word,style:secondary,maxLines:1),const SizedBox(width:6),
              ],
              Flexible(child:Text(count,style:style,textAlign:TextAlign.center)),
            ]))),
      ]);
    });
  }

  @override Widget build(BuildContext context) {
    final theme=Theme.of(context);
    Widget total(IconData icon,String label,int count) {
      final word=ClientWords.of(context,label);
      return Expanded(child:LayoutBuilder(builder:(context,box) {
        final normal=MediaQuery.textScalerOf(context).scale(theme.textTheme.bodyMedium?.fontSize??14);
        final name=word+' · '+count.toString();
        return Semantics(label:name,child:ExcludeSemantics(child:Tooltip(message:name,
          child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
            if(box.maxWidth>normal*3.8) ...[
              Icon(icon,size:18,color:theme.colorScheme.primary),
              const SizedBox(width:6),
            ],
            if(box.maxWidth>normal*7)
              Flexible(child:Padding(padding:const EdgeInsetsDirectional.only(end:6),
                child:Text(word,maxLines:1,overflow:TextOverflow.ellipsis))),
            Flexible(child:FittedBox(fit:BoxFit.scaleDown,
              child:Text(count.toString(),maxLines:1,style:theme.textTheme.titleMedium))),
          ]))));
      }));
    }
    final summary=Padding(key:const ValueKey('iptv-stats'),padding:const EdgeInsets.fromLTRB(4,2,4,6),child:Column(
        mainAxisSize:MainAxisSize.min,children:[
      if (television) _tvTotals(context,theme.colorScheme) else Row(children:[
        total(Icons.playlist_play,'播放列表',counts.lists),
        total(Icons.live_tv,'频道',counts.channels),
        total(Icons.event_note,'节目',counts.programmes),
      ]),
      const SizedBox(height:5),
      SizedBox(height:3,child:busy?const LinearProgressIndicator():const Divider(height:1)),
    ]));
    final notifier=progress;
    if (notifier==null) return summary;
    return ValueListenableBuilder(valueListenable:notifier,child:summary,builder:(ctx,state,child) {
      if (state==null || state.total<=0) return child!;
      return Semantics(key:const ValueKey('iptv-sync-progress'),liveRegion:true,
          child:Padding(padding:const EdgeInsets.fromLTRB(4,2,4,6),
            child:Column(mainAxisSize:MainAxisSize.min,children:[
              AstraText('正在同步网络来源 {current} / {total}',
                  args:{'current':state.current,'total':state.total},textAlign:TextAlign.center,
                  style:television?_tvMenuText(ctx).copyWith(color:theme.colorScheme.onSurface):null),
              const SizedBox(height:5),
              LinearProgressIndicator(value:(state.current-1)/state.total),
            ])));
    });
  }
}

/// The selected action is independent of the displayed (translated) caption.
/// Scroll the header together with long details in short horizontal windows.
Future<String?> showTvSourceChoices(BuildContext context,{
  required bool television,required String title,required String detail,
  required List<TvSourceChoice> choices,
})=>showDialog<String>(context:context,builder:(ctx){
  void choose(String? key) {
    if (ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,key);
  }
  return Dialog(insetPadding:const EdgeInsets.all(16),
    backgroundColor:television?_tvPanel:null,
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:570),
      child:SingleChildScrollView(primary:false,padding:const EdgeInsets.all(14),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
          Padding(padding:const EdgeInsets.fromLTRB(8,4,8,12),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(title,style:television?_tvMenuHeading(ctx):Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height:6),
              Text(detail,style:television?_tvMenuDetail(ctx):Theme.of(ctx).textTheme.bodyMedium),
            ])),
          for(final (i,choice) in choices.indexed)
            if(television)
              _TvRow(choice.title,()=>choose(choice.id),key:ValueKey(choice.id),
                  icon:choice.icon,toggled:choice.active,firstInPane:i==0,autofocus:i==0,wrapTitle:true)
            else
              Semantics(toggled:choice.active,child:ListTile(key:ValueKey(choice.id),leading:Icon(choice.icon),
                title:Text(choice.title),onTap:()=>choose(choice.id),
                trailing:choice.active==null?null:Icon(choice.active!?Icons.toggle_on:Icons.toggle_off,
                    size:32,color:choice.active!?Theme.of(ctx).colorScheme.primary:null))),
          if(television)
              _TvRow('取消',()=>choose(null),translate:true,icon:Icons.close,
                  firstInPane:choices.isEmpty,autofocus:choices.isEmpty)
          else
            Align(alignment:AlignmentDirectional.centerEnd,
              child:TextButton(onPressed:()=>choose(null),child:const AstraText('取消'))),
        ]))));
});

/// One focus stop per source action. A long press or secondary click on
/// the playlist title opens the same menu as the visible More button.
class _TvSourceLine extends StatelessWidget {
  const _TvSourceLine(this.source,{required this.first,required this.busy,required this.select,super.key});
  final TvSourceEntry source;
  final bool first,busy;
  final ValueChanged<String> select;

  @override Widget build(BuildContext context) {
    final open=source.manage;
    if(source.guide) {
      return GestureDetector(onSecondaryTap:busy?null:open,child:
        _TvRow(source.title,open,icon:Icons.event_note,firstInPane:first,wrapTitle:true,
          enabled:!busy,value:source.detail));
    }
    return Row(children:[
      Expanded(child:Semantics(selected:source.current,child:GestureDetector(onSecondaryTap:busy?null:open,child:
        _TvRow(source.title,()=>select(source.key),held:open,enabled:!busy,
          selected:source.current,firstInPane:first,wrapTitle:true,value:source.detail)))),
      SizedBox(width:64,child:_TvRow('更多',open,translate:true,enabled:!busy,
          icon:Icons.more_horiz,compact:true,firstInPane:first)),
    ]);
  }
}
