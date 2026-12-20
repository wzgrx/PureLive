import 'words.dart' show AstraText,ClientWords;
import 'package:material_ui/material_ui.dart';

typedef AstraCountEntry=({String platform,String group});

/// Snapshot of a collection the user is looking at, not a remote total.
/// Build it on demand only. No identifiers or event text enter the report.
final class AstraCountScope {
  AstraCountScope(this.title,Iterable<AstraCountEntry> rows,{this.unit='间',this.hint=''}) {
    for (final row in rows) {
      final name=row.platform.trim().isEmpty?'其他':row.platform;
      final detail=platforms.putIfAbsent(name,()=>{});
      if (row.group.isNotEmpty) {
        detail.update(row.group,(n)=>n+1,ifAbsent:()=>1);
        groups.update(row.group,(n)=>n+1,ifAbsent:()=>1);
      }
      counts.update(name,(n)=>n+1,ifAbsent:()=>1);
      total++;
    }
  }

  final String title,unit,hint;
  int total=0;
  final groups=<String,int>{};
  final counts=<String,int>{};
  final platforms=<String,Map<String,int>>{};
  List<String> get sorted=>counts.keys.toList()..sort((a,b) {
    final bySize=counts[b]!.compareTo(counts[a]!);
    return bySize!=0?bySize:a.compareTo(b);
  });
}

Future<void> showAstraCounts(BuildContext context,String title,List<AstraCountScope> scopes) async {
  if (scopes.isEmpty) return;
  var selected=0;
  String? open;
  await showDialog<void>(context:context,builder:(dialog)=>StatefulBuilder(builder:(ctx,draw) {
    final theme=Theme.of(ctx),colors=theme.colorScheme;
    final scope=scopes[selected],sites=scope.sorted;
    final unit=ClientWords.of(ctx,scope.unit);
    String line(Map<String,int> parts)=>parts.entries.map((e)=>e.key+' '+e.value.toString()).join(' · ');
    Widget distribution(String name) {
      final amount=scope.counts[name]!,expanded=name==open;
      final breakdown=scope.platforms[name]!;
      final fraction=scope.total>0?amount/scope.total:0.0;
      final share=(fraction*100).toStringAsFixed(fraction==1?0:1)+'%';
      return Semantics(expanded:breakdown.isEmpty?null:expanded,child:InkWell(
        borderRadius:BorderRadius.circular(10),
        onTap:breakdown.isEmpty?null:()=>draw(()=>open=expanded?null:name),
        child:Padding(padding:const EdgeInsets.symmetric(vertical:10,horizontal:5),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              Expanded(child:Text(name,maxLines:expanded?null:1,overflow:expanded?null:TextOverflow.ellipsis,
                  style:theme.textTheme.titleSmall)),
              const SizedBox(width:8),
              Flexible(child:Text(amount.toString()+' '+unit,style:theme.textTheme.titleSmall)),
              if (breakdown.isNotEmpty) Icon(expanded?Icons.expand_less:Icons.expand_more,size:19),
            ]),
            const SizedBox(height:7),
            ClipRRect(borderRadius:BorderRadius.circular(4),
              child:LinearProgressIndicator(value:fraction,minHeight:5,color:colors.primary,
                backgroundColor:colors.surfaceContainerHighest,semanticsLabel:name,semanticsValue:share)),
            if (expanded) Padding(padding:const EdgeInsets.only(top:7),
                child:Text(share+' · '+line(breakdown),style:theme.textTheme.bodyMedium)),
          ]))));
    }
    return AlertDialog(scrollable:true,insetPadding:const EdgeInsets.symmetric(horizontal:16,vertical:20),
      title:AstraText(title),content:SizedBox(width:440,child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if (scopes.length>1) Wrap(spacing:7,runSpacing:2,children:[
          for (final (index,item) in scopes.indexed)
            ChoiceChip(label:AstraText(item.title),selected:index==selected,showCheckmark:false,
                onSelected:(_)=>draw((){selected=index;open=null;})),
        ]),
        const SizedBox(height:10),
        Text(scope.total.toString()+' '+unit+' · '+
            ClientWords.of(ctx,'{count} 个来源',args:{'count':sites.length}),
            style:theme.textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w700)),
        if (scope.groups.isNotEmpty) Padding(padding:const EdgeInsets.only(top:6),child:Text(line(scope.groups))),
        if (scope.hint.isNotEmpty) Padding(padding:const EdgeInsets.only(top:6),
            child:Text(scope.hint,style:theme.textTheme.bodySmall)),
        const Divider(height:22),
        if (sites.isEmpty) const AstraText('当前范围没有记录'),
        for (final name in sites) distribution(name),
      ])),actions:[
        TextButton(onPressed:()=>Navigator.pop(dialog),child:const AstraText('关闭')),
      ]);
  }));
}
