part of '../astra_presentation.dart';

Future<void> _audienceOptions(BuildContext context,Services s,VoidCallback changed) async {
  final store=s.library;
  final targets=AudienceDisplay(store);
  final selected=targets.selected;
  var online=targets.preferOnline;
  final sites={for(final source in s.catalog.all) source.id:source};
  final groups=<ViewerSource,List<Source>>{
    for (final scope in ViewerSource.values) scope:[
      for (final site in sites.values)
        if (audienceMetrics[site.id]?.source==scope) site,
    ],
  };
  final saved=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(ctx)=>StatefulBuilder(
    builder:(c,draw)=>Scaffold(
      appBar:AppBar(title:const AstraText('观看数据与排行口径'),actions:[
        TextButton(onPressed:()=>Navigator.pop(c,true),child:const AstraText('保存')),
      ]),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),
        child:ListView(padding:const EdgeInsets.fromLTRB(12,12,12,24),children:[
          const ListTile(title:Text('排行指标'),subtitle:Text('在线人数表示当前观众数。热度是平台自己的指标，不等同于人数。')),
          for (final prefer in [false,true])
            ListTile(autofocus:prefer==online,selected:prefer==online,
              title:Text(prefer?'在线人数优先':'平台热度优先'),
              trailing:Icon(prefer==online?Icons.radio_button_checked:Icons.radio_button_off),
              onTap:()=>draw(()=>online=prefer)),
          const Divider(),
          ListTile(title:const Text('优先显示在线人数的平台'),
            subtitle:Text(online?'同时有热度和人数时，勾选的平台优先显示人数。只有一项时显示已有数据。'
              :'选择「在线人数优先」后可调整下列平台。已勾选的项目会保留。')),
          for (final scope in ViewerSource.values)
            if (groups[scope]!.isNotEmpty) ...[
              Padding(padding:const EdgeInsets.fromLTRB(16,12,16,4),
                child:Semantics(header:true,child:Text(switch(scope){
                  ViewerSource.directory=>'直播列表',
                  ViewerSource.room=>'进入房间后',
                  ViewerSource.none=>'仅热度或累计观看',
                },style:Theme.of(c).textTheme.titleSmall))),
              for (final site in groups[scope]!)
                if (scope==ViewerSource.none)
                  ListTile(leading:_SiteBadge(site),title:Text(site.title),
                    subtitle:Text(audienceMetrics[site.id]!.description(site.id)))
                else
                  SwitchListTile(key:ValueKey('settings-audience-'+site.id),
                    secondary:_SiteBadge(site),title:Text(site.title),
                    subtitle:Text(audienceMetrics[site.id]!.description(site.id)),
                    value:selected.contains(site.id),
                    onChanged:online?(v)=>draw((){
                      if(v) {selected.add(site.id);} else {selected.remove(site.id);}
                    }):null),
              const Divider(),
            ],
          const ListTile(title:Text('数据更新'),subtitle:Text('关注页显示上次刷新的数值，历史页保留当时记录。按人数或热度排序时，只比较所选指标。缺少数据的房间排在最后。')),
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
