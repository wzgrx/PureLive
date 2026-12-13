part of '../astra_presentation.dart';

Future<void> _audienceOptions(BuildContext context,Services s,VoidCallback changed) async {
  final store=s.library;
  final targets=AudienceDisplay(store);
  final selected=targets.selected;
  var online=targets.preferOnline;
  const real={'douyin','kuaishou','cc','twitch','soop','acfun','picarto','twitcasting'};
  const heat={'bilibili','douyu','huya','cc'};
  final sites={for(final source in s.catalog.all) source.id:source.title};
  final saved=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(ctx)=>StatefulBuilder(
    builder:(c,draw)=>Scaffold(
      appBar:AppBar(title:const AstraText('观看数据与排行口径'),actions:[
        TextButton(onPressed:()=>Navigator.pop(c,true),child:const AstraText('保存')),
      ]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),
        child:ListView(padding:const EdgeInsets.fromLTRB(12,12,12,24),children:[
          const ListTile(title:Text('排行指标'),subtitle:Text('在线人数表示当前观众数。热度是平台自己的指标，不等同于人数。')),
          for (final prefer in [false,true])
            ListTile(autofocus:!prefer,selected:prefer==online,
              title:Text(prefer?'在线人数优先':'平台热度优先'),
              trailing:Icon(prefer==online?Icons.radio_button_checked:Icons.radio_button_off),
              onTap:()=>draw(()=>online=prefer)),
          const Divider(),
          const ListTile(title:Text('优先显示在线人数的平台'),
            subtitle:Text('仅有一项时显示平台返回的那一项。按人数或热度排序时只展示所选指标。')),
          for (final key in real)
            SwitchListTile(title:Text(sites[key]??key),value:selected.contains(key),
              onChanged:online?(v)=>draw((){
                if(v) {selected.add(key);} else {selected.remove(key);}
              }):null),
          const Divider(),
          ListTile(title:const Text('仅返回热度的平台'),
            subtitle:Text(heat.difference(real).map((k)=>sites[k]??k).join('、'))),
          const ListTile(title:Text('数据更新'),subtitle:Text('关注页显示上次刷新时的值，历史页显示当时记录。缺少数据的房间排在最后。')),
        ])))),
    ))));
  if(saved!=true || !context.mounted) return;
  final updated=<String,Object?>{'preferRealOnlineCounts':online,'realOnlinePlatforms':selected.toList()};
  if (store is PreferenceBatch) {
    (store as PreferenceBatch).setPreferences(updated);
  } else {
    updated.forEach(store.setPreference);
  }
  changed();
}
