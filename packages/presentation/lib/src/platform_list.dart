part of '../astra_presentation.dart';

final class _SiteOrder {
  _SiteOrder(Services s) : store=s.library {
    final ids=preferenceRules['hotAreasList']!.fallback as List;
    final pool={for(final site in s.catalog.all)
      if (site.capabilities.contains(Capability.directory)) site.id:site};
    sites={
      for (final key in ids.whereType<String>())
        if (pool.remove(key) case final site?) key:site,
      ...pool,
    };
    final raw=store.preference('hotAreasList');
    if (raw is List) shown.addAll(raw.whereType<String>().where(sites.containsKey).toSet());
    if (shown.isEmpty) shown.addAll(sites.keys);
    final saved=store.preference('defaultSource');
    preferred=saved is String && shown.contains(saved) ? saved : shown.firstOrNull??'';
  }
  final Library store;
  late final Map<String,Source> sites;
  late String preferred;
  final shown=<String>[];
  List<Source> get visible=>[for(final id in shown) sites[id]!];

  void save(List<String> ids,String first) {
    final next=ids.where(sites.containsKey).toSet().toList();
    if (next.isEmpty) return;
    final selected=next.contains(first)?first:next.first;
    final values={'hotAreasList':next,'defaultSource':selected};
    final db=store;
    if (db is PreferenceBatch) {
      (db as PreferenceBatch).setPreferences(values);
    } else {
      values.forEach(store.setPreference);
    }
    shown..clear()..addAll(next);
    preferred=selected;
  }
}

Future<void> _platformList(BuildContext context,Services s) async {
  final order=_SiteOrder(s);
  if (order.sites.isEmpty) return;
  final tv=s.televisionLayout;
  await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>StatefulBuilder(builder:(ctx,draw){
    void commit(List<String> items,String preferred) {
      try {
        order.save(items,preferred);
        if (tv) draw((){});
      } catch (_) {
        notice(ctx,'平台列表保存失败，已保留原设置');
        if (!tv) Navigator.pop(ctx);
      }
    }

    if (!tv) {
      return Scaffold(body:SafeArea(child:PlatformOrderPanel(
        sites:[for(final site in order.sites.values)
          (id:site.id,name:site.title,icon:_SiteBadge.image(site.id))],
        visible:order.shown,preferred:order.preferred,onUpdate:commit,
        onBack:()=>Navigator.pop(ctx))));
    }

    Future<void> change(String id) async {
      final rows=order.shown.toList();
      final i=rows.indexOf(id);
      final choices=<String>[
        if (i<0) '显示平台' else ...[
          if (id!=order.preferred) '设为首选',
          if (i>0) '移至顶部',
          if (i>0) '上移',
          if (i+1<rows.length) '下移',
          if (rows.length>1) '隐藏平台',
        ],
      ];
      if (choices.isEmpty) {
        notice(ctx,'至少保留一个平台');
        return;
      }
      final picked=await _systemChoice(ctx,true,order.sites[id]!.title,choices);
      if (!ctx.mounted || picked==null) return;
      var first=order.preferred;
      switch(choices[picked]) {
        case '设为首选': first=id;
        case '显示平台': rows.add(id);
        case '隐藏平台': rows.remove(id);
        case '移至顶部': rows.insert(0,rows.removeAt(i));
        case '上移': rows.insert(i-1,rows.removeAt(i));
        case '下移': rows.insert(i+1,rows.removeAt(i));
      }
      commit(rows,first);
    }
    return _systemPanel(ctx,true,'平台显示与排序',[
      for(final id in [...order.shown,...order.sites.keys.where((x)=>!order.shown.contains(x))])
        _TvRow(order.sites[id]!.title,()=>change(id),key:ValueKey(id),
          leading:_SiteBadge(order.sites[id]!),autofocus:id==order.shown.first,
          value:order.preferred==id ? '首选' : order.shown.contains(id)?'显示':'隐藏'),
      _TvRow('恢复默认顺序和显示',() async {
        final action=await _systemChoice(ctx,true,'重新显示全部平台并恢复默认顺序？',['取消','恢复默认']);
        if(ctx.mounted && action==1) commit(order.sites.keys.toList(),order.preferred);
      }),
    ]);
  })));
}
