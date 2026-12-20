part of '../astra_presentation.dart';

String _languageCaption(Library store,{BuildContext? context}) {
  final selected = selectedBroadcastLanguages(store);
  if (selected.isEmpty) return context==null?'全部语言':ClientWords.of(context,'全部语言');
  if (selected.length > 3) {
    if (context!=null) return ClientWords.of(context,'已选 {count} 种语言',args:{'count':selected.length});
    return '已选 '+selected.length.toString()+' 种语言';
  }
  return selected.map((key)=>broadcastLanguages[key]!).join('、');
}

Future<void> _twitchFilter(BuildContext context,Library store,VoidCallback changed,
    {bool tv=false}) async {
  final draft = selectedBroadcastLanguages(store).toSet();
  final saved = await showDialog<List<String>>(context:context,builder:(dialog)=>StatefulBuilder(
    builder:(ctx,update) {
      final legacy = draft.length == 2 && draft.containsAll(const ['zh','ko']);
      Widget option(String text,bool on,VoidCallback select,{bool first=false}) {
        if (tv) return _TvRow(text,select,selected:on,autofocus:first);
        return FilterChip(label:Text(text),selected:on,onSelected:(_)=>select());
      }
      final choices = [
        option('全部语言',draft.isEmpty,()=>update(draft.clear),first:true),
        option('中文＋韩语（旧版）',legacy,()=>update(() {
          draft..clear()..addAll(const ['zh','ko']);
        })),
        for (final entry in broadcastLanguages.entries)
          option(entry.value,draft.contains(entry.key),()=>update(() {
            if (!draft.remove(entry.key)) draft.add(entry.key);
          })),
      ];
      return AlertDialog(
        scrollable:true,backgroundColor:tv ? _tvPanel : null,
        title:Text('Twitch 直播语言',style:tv ? const TextStyle(color:_tvInk) : null),
        content:ConstrainedBox(constraints:const BoxConstraints(maxWidth:470),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('仅用于 Twitch 热门与分区，刷新后生效。',style:tv ? const TextStyle(color:_tvSoft) : null),
            const SizedBox(height:12),
            if (tv) ...choices else Wrap(spacing:8,runSpacing:4,children:choices),
          ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialog),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(dialog,broadcastLanguages.keys.where(draft.contains).toList()),
              child:const AstraText('保存')),
        ],
      );
    },
  ));
  if (saved == null || !context.mounted) return;
  store.setPreference('twitchLanguages',saved);
  _broadcastVersion(store).value++;
  changed();
}
