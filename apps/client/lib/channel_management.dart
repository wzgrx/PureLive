part of 'main.dart';

extension ChannelManagement on Host {
  Future<void> _interval(BuildContext context,StateSetter refresh) async {
    final value = await showDialog<int>(
      context:context,builder:(ctx) => SimpleDialog(title:const AstraText('自动同步间隔'),children:[
        for (final hours in const [2,6,12,24,48,72])
          ListTile(title:Text(hours.toString() + ' 小时'),
            selected:guide.syncHours == hours,autofocus:guide.syncHours == hours,
            trailing:guide.syncHours == hours ? const Icon(Icons.check) : null,
            onTap:() => Navigator.pop(ctx,hours)),
      ]),
    );
    if (context.mounted && value != null) refresh(() => store.setPreference('autoSyncHoursInterval',value));
  }

  Future<void> _agent(BuildContext context,StateSetter refresh) async {
    final value = await ask(context,'IPTV 用户代理','留空恢复默认',
      initial:store.preference('customIptvUserAgent') as String? ?? '');
    if (!context.mounted || value == null) return;
    if (value.isNotEmpty && (value.length > 512 || !RegExp(r'^[\x20-\x7e]+$').hasMatch(value))) {
      notice(context,'请使用单行英文、数字和常用符号，最长 512 字符');
      return;
    }
    refresh(() => store.setPreference('customIptvUserAgent',value));
  }

  Future<void> _importText(BuildContext context,StateSetter refresh) async {
    var raw = '';
    final data = await showDialog<String>(context:context,builder:(ctx) => AlertDialog(
      scrollable:true,title:const Text('粘贴播放列表'),
      content:SizedBox(width:560,child:TextField(minLines:3,maxLines:10,autofocus:true,
        onChanged:(v) => raw = v,decoration:const InputDecoration(hintText:'粘贴 M3U 或每行填写频道名称和地址'))),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:() => Navigator.pop(ctx,raw.trim()),child:const Text('下一步')),
      ],
    ));
    if (data == null || data.isEmpty || !context.mounted) return;
    await addChannels(context,refresh,false,pasted:data);
  }

  Future<void> _stations(BuildContext context,StateSetter refresh) async {
    final list = guide.current;
    final all = store.channels(list,includeHidden:true);
    final pending = {for (final item in all) item.id.key:item.station.hidden};
    String query = '',group = '';
    bool hiddenOnly = false;
    final groups = {for (final room in all) if (room.group.isNotEmpty) room.group};
    final result = await showDialog<bool>(context:context,builder:(ctx) => StatefulBuilder(
      builder:(ctx,update) {
        final rows = all.where((r) => (!hiddenOnly || pending[r.id.key] == true) &&
            (group.isEmpty || r.group == group) &&
            (r.name + ' ' + r.group + ' ' + (r.station.number?.toString() ?? '')).toLowerCase().contains(query)).toList();
        return AlertDialog(
          title:Text('频道管理 · ' + rows.length.toString()),
          insetPadding:const EdgeInsets.all(12),
          contentPadding:const EdgeInsets.fromLTRB(16,6,16,0),
          content:SizedBox(width:640,height:520,child:ListView.builder(itemCount:rows.length+1,itemBuilder:(_,i) {
            if (i == 0) return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              TextField(decoration:const InputDecoration(hintText:'搜索频道、分组或频道号',prefixIcon:Icon(Icons.search)),
                onChanged:(v) => update(() => query = v.trim().toLowerCase())),
              SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
                for (final name in ['',...groups])
                  Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(
                    label:Text(name.isEmpty ? '全部频道' : name),selected:name == group,
                    onSelected:(_) => update(() => group = name))),
              ])),
              Wrap(spacing:8,children:[
                FilterChip(label:const Text('只看隐藏'),selected:hiddenOnly,onSelected:(v) => update(() => hiddenOnly = v)),
                for (final hide in [true,false]) TextButton(onPressed:() => update(() {
                  for (final row in rows) { pending[row.id.key] = hide; }
                }),child:Text(hide ? '隐藏当前结果' : '显示当前结果')),
              ]),
              const Text('勾选的频道在列表中显示，隐藏不影响已关注的频道。'),
            ]);
            final r = rows[i-1];
            return CheckboxListTile(key:ValueKey(r.id),contentPadding:EdgeInsets.zero,
              title:Text(r.name),subtitle:Text([if(r.station.number != null) r.station.number.toString(),
                if(r.group.isNotEmpty) r.group,r.programmeId].where((t) => t.isNotEmpty).join(' · ')),
              value:pending[r.id.key] != true,onChanged:(v) => update(() => pending[r.id.key] = v != true));
          })),
          actions:[
            TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('应用')),
          ],
        );
      },
    ));
    if (result == true && context.mounted && guide.current == list) {
      refresh(() => store.editStations(list,pending));
    }
  }

  Future<String?> _pickScope(BuildContext context,String title,String hint,
      Map<String,String> choices,String? active) => showDialog<String>(context:context,
    builder:(ctx)=>SimpleDialog(title:Text(title),children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:24,vertical:8),
          child:Text(hint,style:Theme.of(ctx).textTheme.bodySmall)),
      for (final item in choices.entries)
        ListTile(title:Text(item.value,maxLines:2,overflow:TextOverflow.ellipsis),
          autofocus:item.key==active,selected:item.key==active,
          trailing:item.key==active?const Icon(Icons.check):null,
          onTap:()=>Navigator.pop(ctx,item.key)),
      SimpleDialogOption(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
    ]));

  Future<void> _popularScope(BuildContext context,StateSetter refresh) async {
    final selected=await _pickScope(context,'热门页显示',
      '只切换热门和搜索中的网络电视列表，保留频道管理与电视侧栏的选择。',store.playlists,guide.popular);
    if (!context.mounted || selected==null || !store.playlists.containsKey(selected)) return;
    refresh(()=>guide.showPopular(selected));
  }

  Future<void> _defaultSource(BuildContext context,StateSetter refresh) async {
    final selected=await _pickScope(context,'默认节目源',
      '未指定节目源的列表会优先使用此来源，手动绑定的频道保持原样。',store.importedGuides,store.defaultGuide);
    if (!context.mounted || selected==null || !store.importedGuides.containsKey(selected)) return;
    refresh(()=>guide.prefer(selected));
  }

  Future<void> _guideSources(BuildContext context,StateSetter refresh) async {
    final key = guide.current;
    String? busy;
    await showDialog<void>(context:context,builder:(ctx) => StatefulBuilder(builder:(ctx,update) {
      final saved=store.preference('selectedGuide.'+key);
      final active=saved is String && (saved.isEmpty || store.importedGuides.containsKey(saved))?saved:null;
      final choices = store.importedGuides;
      void choose(String? scope) {
        guide.forList(key,scope);
        Navigator.pop(ctx);
      }
      return SimpleDialog(
        title:const Text('节目单优先顺序'),
        children:[
          ListTile(autofocus:active==null,selected:active==null,title:const Text('跟随默认节目源'),
            subtitle:Text(choices[store.defaultGuide]??'自动匹配'),trailing:active==null?const Icon(Icons.check):null,
            onTap:busy==null?()=>choose(null):null),
          ListTile(autofocus:active=='',selected:active=='',title:const Text('优先使用本列表节目单'),
            subtitle:const Text('手动绑定的频道始终优先'),trailing:active==''?const Icon(Icons.check):null,
            onTap:busy==null?()=>choose(''):null),
          for (final pair in choices.entries) ListTile(
            title:Text(pair.value),selected:active == pair.key,
            subtitle:Text('节目 ' + (store.preference('guideCount.' + pair.key) ?? 0).toString() +
                (active == pair.key ? ' · 当前优先' : '')),
            onTap:busy == null ? () => choose(pair.key) : null,
            trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              if (store.guideFeed(pair.key) != null)
                IconButton(tooltip:'刷新此节目源',icon:const Icon(Icons.refresh),onPressed:busy != null ? null : () async {
                  update(() => busy = pair.key);
                  await guide.syncGuide(pair.key);
                  if (ctx.mounted) update(() => busy = null);
                }),
              IconButton(tooltip:'移除节目源',icon:const Icon(Icons.delete_outline),onPressed:busy != null ? null : () async {
                if (await confirm(ctx,'移除此节目源？','仅移除本机节目单和关联的频道匹配，保留播放列表。') && ctx.mounted) {
                  update(() => guide.removeGuide(pair.key));
                }
              }),
            ]),
          ),
          if (busy != null) const LinearProgressIndicator(),
          if (guide.error != null) Padding(padding:const EdgeInsets.all(12),child:Text(guide.error!)),
        ],
      );
    }));
    if (context.mounted) refresh(() {});
  }
}
