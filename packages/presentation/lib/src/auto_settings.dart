part of '../astra_presentation.dart';

Future<void> _autoSettings(BuildContext context,Services services) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder:(_) => _AutoSettings(services)));

class _AutoSettings extends StatefulWidget {
  const _AutoSettings(this.s);
  final Services s;
  @override
  State<_AutoSettings> createState() => _AutoSettingsState();
}

class _AutoSettingsState extends State<_AutoSettings> {
  Library get store => widget.s.library;
  Object read(String key) => preferenceRules[key]!.normalize(store.preference(key));
  void save(String key, Object value) => setState(() => store.setPreference(key,value));
  Future<void> fallback() async {
    final popular = widget.s.catalog.all.where((s) => s.capabilities.contains(Capability.directory) &&
        !['iptv','replay','direct'].contains(s.id));
    final areas = _AreaShelf(widget.s).read();
    final result = await showModalBottomSheet<Json>(context:context,useSafeArea:true,showDragHandle:true,
      builder:(ctx) => ListView(children:[
        ListTile(title:const Text('停止换台'),onTap:() => Navigator.pop(ctx,{'mode':'stop'})),
        ListTile(title:const Text('独立轮播列表'),onTap:() => Navigator.pop(ctx,{'mode':'queue'})),
        if(areas.isNotEmpty) const ListTile(title:AstraText('关注的分区')),
        for (final entry in areas)
          ListTile(leading:_SiteBadge(entry.site),title:Text(entry.title),subtitle:Text(entry.site.title),
            onTap:() => Navigator.pop(ctx,<String,Object?>{
              'mode':'category','platform':entry.site.id,
              'area':{'platform':entry.site.id,'areaId':entry.code,'areaName':entry.title},
            })),
        const ListTile(title:Text('平台热门')),
        for (final item in popular)
          ListTile(leading:_SiteBadge(item),title:Text(item.title),
            onTap:() => Navigator.pop(ctx,{'mode':'popular','platform':item.id})),
      ]));
    if (mounted && result != null) save('autoSwitchFallback',result);
  }

  @override
  Widget build(BuildContext context) {
    final on = read('autoSwitchLiveFollows') == true;
    final limit = read('autoSwitchCandidateLimit') as int;
    final source = read('autoSwitchFallback') as Json;
    final selected = widget.s.catalog.all.where((s) => s.id == source['platform']).firstOrNull;
    final area = source['area'];
    final next = switch (source['mode']) {
      'category' when area is Json && selected != null =>
          selected.title + ' · ' + (area['areaName'] ?? area['areaId']).toString(),
      'popular' when selected != null => selected.title + ' · 热门',
      'queue' => '独立轮播列表',
      _ => '停止换台',
    };
    return Scaffold(
      appBar:AppBar(title:const Text('自动换台与轮播')),
      body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:700),
        child:ListView(padding:const EdgeInsets.fromLTRB(12,8,12,32),children:[
          SwitchListTile(autofocus:true,title:const AstraText('关注列表自动换台'),
            subtitle:const Text('下播或恢复失败后复查原房间两次，仍未恢复时寻找在播关注'),
            value:on,onChanged:(v) => save('autoSwitchLiveFollows',v)),
          SwitchListTile(title:const Text('检查全部关注'),
            subtitle:const Text('同时检查上次未开播或状态未知的主播，可能增加等待时间'),
            value:read('autoSwitchProbeAllFollows') == true,
            onChanged:on ? (v) => save('autoSwitchProbeAllFollows',v) : null),
          ListTile(title:const AstraText('每轮检查数量'),enabled:on,
            trailing:Text(limit == 0 ? '不限' : '$limit 间'),
            onTap:on ? () async {
              final value = await ask(context,'每轮检查上限','0 至 10000，0 表示不限',initial:'$limit');
              if (!mounted || value == null) return;
              final n = int.tryParse(value);
              if (n == null || n < 0 || n > 10000) { notice(context,'请输入 0 至 10000 的整数'); return; }
              save('autoSwitchCandidateLimit',n);
            } : null),
          for (final alternate in [false,true])
            ListTile(title:Text(alternate?'备用来源优先级':'关注优先级'),
              subtitle:const Text('特别关注、标签和关键词'),trailing:const Icon(Icons.sort),
              onTap:() async {
                if(await _priorityEditor(context,widget.s,alternate) && mounted) setState((){});
              }),
          ListTile(title:const Text('没有可用关注时'),subtitle:Text(next),onTap:on ? fallback : null,
            trailing:const Icon(Icons.chevron_right)),
          const Divider(),
          ListTile(title:const Text('轮播列表'),subtitle:Text(RoomQueue(store).read().length.toString() + ' 间 · 独立于关注'),
            trailing:const Icon(Icons.chevron_right),onTap:() async {
              await Navigator.push(context,MaterialPageRoute<void>(builder:(_) => _QueueEditor(widget.s)));
              if (mounted) setState(() {});
            }),
          SwitchListTile(title:const Text('随机轮播'),subtitle:const Text('关闭后按列表顺序循环'),
            value:read('roomRotationOrder') == 'shuffled',
            onChanged:(v) => save('roomRotationOrder',v ? 'shuffled' : 'ordered')),
          ListTile(title:const Text('单间轮播间隔'),
            trailing:Text(read('roomRotationSeconds').toString() + ' 秒'),
            onTap:() async {
              final raw = await ask(context,'每间播放秒数','5 至 86400',initial:read('roomRotationSeconds').toString());
              if (!mounted || raw == null) return;
              final value = int.tryParse(raw);
              if (value == null || value < 5 || value > 86400) { notice(context,'请输入 5 至 86400 的整数'); return; }
              save('roomRotationSeconds',value);
            }),
          const Padding(padding:EdgeInsets.all(16),child:Text('在直播间的播放设置中启动或结束轮播。多画面可单独选择要轮播的格子。')),
        ]))));
  }
}

class _QueueEditor extends StatefulWidget {
  const _QueueEditor(this.s);
  final Services s;
  @override
  State<_QueueEditor> createState() => _QueueState();
}

class _QueueState extends State<_QueueEditor> {
  late final queue = RoomQueue(widget.s.library);
  late List<Room> items = queue.read();
  void save() {
    queue.replace(items);
    setState(() => items = queue.read());
  }

  Future<void> _import(String from) async {
    if (from == 'link') {
      final text = await ask(context,'添加直播间','请输入直播间链接或分享文字');
      if (text == null || !mounted) return;
      try {
        final room = await widget.s.catalog.locate(text);
        if (!mounted) return;
        if (room == null || !RoomQueue.eligible(room)) { notice(context,'未找到可轮播的直播间'); return; }
        items.add(room);
        save();
      } catch (_) { if (mounted) notice(context,'链接解析失败'); }
      return;
    }
    final candidates = from == 'follows' ? widget.s.library.favorites : widget.s.library.history;
    final seen = items.map((r) => r.id).toSet();
    final list = candidates.where((r) => RoomQueue.eligible(r) && !seen.contains(r.id)).toList();
    if (list.isEmpty) { notice(context,'没有可加入的直播间'); return; }
    final chosen = <RoomId>{};
    String query = '';
    final confirmed = await showModalBottomSheet<bool>(context:context,isScrollControlled:true,useSafeArea:true,
        showDragHandle:true,builder:(ctx) => StatefulBuilder(builder:(ctx,redraw) {
      final visible = list.where((r) => [r.id.value,r.name,r.title].any((s) => s.toLowerCase().contains(query))).toList();
      return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:FractionallySizedBox(heightFactor:.85,child:Column(children:[
          Row(children:[
            Expanded(child:TextField(decoration:const InputDecoration(hintText:'搜索主播或房间',prefixIcon:Icon(Icons.search)),
              onChanged:(s) => redraw(() => query=s.trim().toLowerCase()))),
            TextButton(onPressed:() => redraw(() => chosen.addAll(visible.map((r) => r.id))),child:const AstraText('全选')),
          ]),
          Expanded(child:ListView.builder(itemCount:visible.length,itemBuilder:(_,index) {
            final room = visible[index];
            return CheckboxListTile(value:chosen.contains(room.id),title:Text(room.name),
              subtitle:Text(room.id.key),onChanged:(v) => redraw(() {
                if (v == true) { chosen.add(room.id); } else { chosen.remove(room.id); }
              }));
          })),
          FilledButton(onPressed:chosen.isEmpty ? null : () => Navigator.pop(ctx,true),
            child:Text('添加 ' + chosen.length.toString() + ' 间')),
        ])));
    }));
    if (mounted && confirmed == true) {
      items.addAll(list.where((r) => chosen.contains(r.id)));
      save();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:const Text('轮播列表'),actions:[
      PopupMenuButton<String>(tooltip:'添加直播间',icon:const Icon(Icons.add),onSelected:_import,
        itemBuilder:(_) => const [
          PopupMenuItem(value:'follows',child:Text('从关注添加')),
          PopupMenuItem(value:'history',child:Text('从历史添加')),
          PopupMenuItem(value:'link',child:Text('粘贴直播间链接')),
        ]),
    ]),
    body:items.isEmpty ? const Center(child:Text('点右上角添加直播间，或从热门与分区长按卡片添加'))
      : ListView.builder(itemCount:items.length,itemBuilder:(ctx,index) {
        final room = items[index];
        return ListTile(key:ValueKey(room.id.key),title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
          subtitle:Text(room.id.key),trailing:PopupMenuButton<String>(tooltip:'管理房间',
            onSelected:(action) {
              items.removeAt(index);
              if (action == 'up') items.insert(index-1,room);
              if (action == 'down') items.insert(index+1,room);
              save();
            },itemBuilder:(_) => [
              if (index > 0) const PopupMenuItem(value:'up',child:AstraText('上移')),
              if (index + 1 < items.length) const PopupMenuItem(value:'down',child:AstraText('下移')),
              const PopupMenuItem(value:'delete',child:Text('从列表移除')),
            ])));
      }),
  );
}
