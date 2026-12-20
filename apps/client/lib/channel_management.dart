part of 'main.dart';

extension ChannelManagement on Host {
  Future<void> _interval(BuildContext context,StateSetter refresh) async {
    final initial=guide.syncHours;
    const intervals=[2,6,12,24,48,72];
    final value = await showDialog<int>(context:context,builder:(ctx) {
      final current=intervals.contains(initial)?initial:intervals.first;
      final tv=TelevisionSettings.active(ctx);
      final items=<Widget>[
        for(final hours in intervals)
          if(tv)
            TelevisionSettings.row(hours.toString()+' '+ClientWords.of(ctx,'小时'),
              ()=>Navigator.pop(ctx,hours),key:ValueKey('iptv-interval-'+hours.toString()),
              selected:hours==initial,autofocus:hours==current,
              leading:Icon(hours==initial?Icons.radio_button_checked:Icons.radio_button_off,color:Colors.white))
          else
            ListTile(key:ValueKey('iptv-interval-'+hours.toString()),title:Text(hours.toString() + ' 小时'),
              selected:initial==hours,autofocus:current==hours,
              trailing:initial==hours?const Icon(Icons.check):null,onTap:()=>Navigator.pop(ctx,hours)),
      ];
      return tv?TelevisionSettings.options(ctx,'自动同步间隔',items):
          SimpleDialog(title:const AstraText('自动同步间隔'),children:items);
    });
    if (!context.mounted || value==null || value==initial) return;
    if (guide.syncHours!=initial) {
      notice(context,ClientWords.of(context,'同步设置已更改，请重新打开'));
      return;
    }
    refresh(() => store.setPreference('autoSyncHoursInterval',value));
  }

  Future<void> _agent(BuildContext context,StateSetter refresh) async {
    const key='customIptvUserAgent';
    final initial=store.preference(key);
    var draft=initial is String?initial:'';
    int revision=0;
    String? error;
    final value=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,update) {
        void submit() {
          final text=draft.trim();
          if (text.length>512 || !RegExp(r'^[\x20-\x7e]*$').hasMatch(text)) {
            update(()=>error=ClientWords.of(ctx,'请使用单行英文、数字和常用符号，最长 512 字符'));
            return;
          }
          if (ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,text);
        }
        return AlertDialog(scrollable:true,title:const AstraText('IPTV 用户代理'),
          content:SizedBox(width:480,child:KeyedSubtree(key:ValueKey(revision),child:TextFormField(
            key:const ValueKey('iptv-user-agent'),initialValue:draft,autofocus:true,
            autocorrect:false,enableSuggestions:false,onFieldSubmitted:(_)=>submit(),
            onChanged:(v) {draft=v;if (error!=null) update(()=>error=null);},
            decoration:InputDecoration(hintText:ClientWords.of(ctx,'留空恢复默认'),
              errorText:error,errorMaxLines:3)))),
          actions:[
            TextButton(key:const ValueKey('iptv-user-agent-clear'),onPressed:()=>update((){
              draft='';error=null;revision++;
            }),child:const AstraText('清空')),
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(key:const ValueKey('iptv-user-agent-save'),onPressed:submit,child:const AstraText('保存')),
          ]);
      }));
    if (!context.mounted || value==null) return;
    if (store.preference(key)!=initial) {
      notice(context,ClientWords.of(context,'同步设置已更改，请重新打开'));
      return;
    }
    refresh(()=>store.setPreference(key,value));
  }

  Future<void> _importText(BuildContext context,StateSetter refresh) async {
    var raw = '';
    String? issue;
    final data = await showDialog<String>(context:context,builder:(ctx) => StatefulBuilder(
      builder:(ctx,update)=>AlertDialog(
      scrollable:true,title:const AstraText('粘贴播放列表'),
      content:SizedBox(width:560,child:TextField(key:const ValueKey('iptv-import-text'),
        minLines:3,maxLines:10,autofocus:true,autocorrect:false,enableSuggestions:false,
        onChanged:(value) {
          raw=value;
          if (issue!=null) update(()=>issue=null);
        },decoration:InputDecoration(hintText:'粘贴 M3U 或每行填写频道名称和地址',errorText:issue))),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:() {
          final text=raw.trim();
          if (text.isEmpty || text.length>16*1024*1024) {
            update(()=>issue=ClientWords.of(ctx,text.isEmpty?'请粘贴播放列表':'播放列表超过 16 MB'));
            return;
          }
          Navigator.pop(ctx,text);
        },child:const AstraText('下一步')),
      ],
    )));
    if (data == null || data.isEmpty || !context.mounted) return;
    await addChannels(context,refresh,false,pasted:data);
  }

  Future<void> _stations(BuildContext context,StateSetter refresh,{String? scope}) async {
    final list=scope??guide.current;
    final original=store.playlistRevision(list);
    if (original==null) {
      notice(context,ClientWords.of(context,'同步设置已更改，请重新打开'));
      return;
    }
    final all = store.channels(list,includeHidden:true);
    final initial=<String,StationOptions>{for (final item in all) item.id.key:
        (hidden:item.station.hidden,automatic:item.station.autoUpdate)};
    final pending=Map<String,StationOptions>.of(initial);
    String draft='',query='',group='';
    bool hiddenOnly=false,lockedOnly=false;
    const hiddenKey=ValueKey('iptv-hidden-only'),lockedKey=ValueKey('iptv-locked-only');
    final labels={for (final r in all) r.id.key:
        [r.name,r.group,r.station.number?.toString()??'',r.programmeId,r.station.alias].join(' ').toLowerCase()};
    void visibility(Room row,bool hidden) {
      final key=row.id.key;
      pending[key]=(hidden:hidden,automatic:pending[key]!.automatic);
    }
    final groups = {'',for (final room in all) if (room.group.isNotEmpty) room.group}.toList(growable:false);
    final result = await showDialog<bool>(context:context,builder:(ctx) => StatefulBuilder(
      builder:(ctx,update) {
        final tv=TelevisionSettings.active(ctx);
        String label(String key)=>ClientWords.of(ctx,key);
        final rows=all.where((r) {
          final item=pending[r.id.key]!;
          return (!hiddenOnly || item.hidden) && (!lockedOnly || !item.automatic) &&
              (group.isEmpty || r.group==group) && labels[r.id.key]!.contains(query);
        }).toList(growable:false);
        return AlertDialog(
          title:Text(ClientWords.of(ctx,'频道管理')+' · '+original.label+' · '+rows.length.toString()+
              ' / '+all.length.toString(),maxLines:2,overflow:TextOverflow.ellipsis),
          insetPadding:const EdgeInsets.all(12),
          contentPadding:const EdgeInsets.fromLTRB(16,6,16,0),
          content:SizedBox(width:640,height:520,child:ListView.builder(itemCount:rows.length+1,itemBuilder:(_,i) {
            if (i == 0) return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              TextFormField(key:const ValueKey('iptv-channel-filter'),initialValue:draft,
                decoration:InputDecoration(hintText:label('搜索频道、分组或频道号'),prefixIcon:const Icon(AstraIcons.search)),
                onChanged:(v) => update(() {draft=v;query=v.trim().toLowerCase();})),
              SizedBox(height:MediaQuery.textScalerOf(ctx).scale(tv?22:18)+40,child:ListView.builder(
                primary:false,scrollDirection:Axis.horizontal,itemCount:groups.length,itemBuilder:(_,index) {
                  final name=groups[index];
                  return Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(
                    label:Text(name.isEmpty?label('全部频道'):name,style:tv?Theme.of(ctx).textTheme.titleMedium:null),selected:name==group,
                    onSelected:(_)=>update(()=>group=name)));
                })),
              if (tv) TelevisionSettings.rowGroup([
                TelevisionSettings.row(label('只看隐藏'),()=>update(()=>hiddenOnly=!hiddenOnly),
                    key:hiddenKey,checked:hiddenOnly),
                TelevisionSettings.row(label('只看锁定'),()=>update(()=>lockedOnly=!lockedOnly),
                    key:lockedKey,checked:lockedOnly),
                if (rows.isNotEmpty)
                  for (final hide in [true,false])
                    TelevisionSettings.row(label(hide?'隐藏当前结果':'显示当前结果'),()=>update(() {
                      for (final row in rows) { visibility(row,hide); }
                    }),value:rows.length.toString()),
              ]) else Wrap(spacing:8,children:[
                FilterChip(key:hiddenKey,label:const AstraText('只看隐藏'),
                    selected:hiddenOnly,onSelected:(v) => update(() => hiddenOnly = v)),
                FilterChip(key:lockedKey,label:const AstraText('只看锁定'),
                    selected:lockedOnly,onSelected:(v)=>update(()=>lockedOnly=v)),
                for (final hide in [true,false]) TextButton(onPressed:rows.isEmpty?null:() => update(() {
                  for (final row in rows) { visibility(row,hide); }
                }),child:Text(label(hide ? '隐藏当前结果' : '显示当前结果'))),
              ]),
              const AstraText('勾选的频道在列表中显示，隐藏不影响已关注的频道。'),
              const AstraText('锁定后，同步列表时保留该频道的现有信息。'),
              if (rows.isEmpty) const Padding(padding:EdgeInsets.symmetric(vertical:20),
                child:AstraText('没有匹配的频道')),
            ]);
            final r = rows[i-1];
            final value=pending[r.id.key]!;
            final updateKey=ValueKey('iptv-update-'+r.id.value);
            final details=[if(r.station.number != null) r.station.number.toString(),
                if(r.group.isNotEmpty) r.group,r.programmeId].where((t)=>t.isNotEmpty).join(' · ');
            void toggleLock()=>update(() {
              final latest=pending[r.id.key]!;
              pending[r.id.key]=(hidden:latest.hidden,automatic:!latest.automatic);
            });
            if (tv) return Padding(key:ValueKey(r.id),padding:const EdgeInsets.only(top:10),
              child:TelevisionSettings.rowGroup([
                TelevisionSettings.row(r.name,()=>update(()=>visibility(r,!pending[r.id.key]!.hidden)),
                    value:details,checked:!value.hidden),
                TelevisionSettings.row(label(value.automatic?'锁定频道信息':'恢复频道自动更新'),toggleLock,
                    key:updateKey,
                    icon:value.automatic?Icons.lock_open_outlined:Icons.lock_outline),
              ]));
            return Row(key:ValueKey(r.id),children:[
              Expanded(child:CheckboxListTile(contentPadding:EdgeInsets.zero,
                title:Text(r.name,maxLines:2,overflow:TextOverflow.ellipsis),
                subtitle:Text(details,
                  maxLines:2,overflow:TextOverflow.ellipsis),
                value:!value.hidden,onChanged:(v)=>update(()=>visibility(r,v!=true)))),
              IconButton(key:updateKey,
                tooltip:ClientWords.of(ctx,value.automatic?'锁定频道信息':'恢复频道自动更新'),
                icon:Icon(value.automatic?Icons.lock_open_outlined:Icons.lock_outline),
                onPressed:toggleLock),
            ]);
          })),
          actions:[
            TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('应用')),
          ],
        );
      },
    ));
    if(result!=true || !context.mounted)return;
    final changed={for(final item in pending.entries)
      if(item.value!=initial[item.key]) item.key:(before:initial[item.key]!,after:item.value)};
    if (changed.isEmpty) return;
    try {
      if (!guide.editStations(original,changed,activeOnly:scope==null)) {
        notice(context,ClientWords.of(context,'同步设置已更改，请重新打开'));
      }
      refresh((){});
    } catch (_) {
      if (context.mounted) notice(context,ClientWords.of(context,'操作未完成，请稍后重试'));
    }
  }

  Future<String?> _pickScope(BuildContext context,String title,String hint,
      Map<String,String> choices,String? active) => showDialog<String>(context:context,builder:(ctx) {
    final current=choices.containsKey(active)?active:choices.keys.firstOrNull;
    if (TelevisionSettings.active(ctx)) {
      return TelevisionSettings.options(ctx,title,[
        for(final entry in choices.entries)
          TelevisionSettings.row(entry.value,()=>Navigator.pop(ctx,entry.key),
              key:ValueKey(('iptv-scope',entry.key)),selected:entry.key==active,autofocus:entry.key==current,
              leading:Icon(entry.key==active?Icons.radio_button_checked:Icons.radio_button_off,color:Colors.white)),
      ],hint:hint);
    }
    return SimpleDialog(title:Text(ClientWords.of(ctx,title)),children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:24,vertical:8),
          child:Text(ClientWords.of(ctx,hint),style:Theme.of(ctx).textTheme.bodySmall)),
      for (final item in choices.entries)
        ListTile(title:Text(item.value,maxLines:2,overflow:TextOverflow.ellipsis),
          autofocus:item.key==current,selected:item.key==active,
          trailing:item.key==active?const Icon(Icons.check):null,
          onTap:()=>Navigator.pop(ctx,item.key)),
      SimpleDialogOption(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
    ]);
  });

  Future<void> _popularScope(BuildContext context,StateSetter refresh) async {
    final initial=guide.popular;
    final lists=store.playlists;
    final selected=await _pickScope(context,'热门页显示',
      '只切换热门和搜索中的网络电视列表，保留频道管理与电视侧栏的选择。',lists,initial);
    if (!context.mounted || selected==null) return;
    if (initial!=guide.popular || store.playlists[selected]!=lists[selected]) {
      notice(context,ClientWords.of(context,'同步设置已更改，请重新打开'));
      return;
    }
    refresh(()=>guide.showPopular(selected));
  }

  Future<void> _defaultSource(BuildContext context,StateSetter refresh) async {
    final initial=store.defaultGuide;
    final options=store.importedGuides;
    final selected=await _pickScope(context,'默认节目源',
      '未指定节目源的列表会优先使用此来源，手动绑定的频道保持原样。',options,initial);
    if (!context.mounted || selected==null) return;
    if (store.defaultGuide!=initial || store.importedGuides[selected]!=options[selected]) {
      notice(context,ClientWords.of(context,'同步设置已更改，请重新打开'));
      return;
    }
    refresh(()=>guide.prefer(selected));
  }

  Future<void> _guideSources(BuildContext context,StateSetter refresh) async {
    final key = guide.current;
    if (key.isEmpty) return;
    String? busy;
    await showDialog<void>(context:context,builder:(ctx) => StatefulBuilder(builder:(ctx,update) {
      final saved=store.preference('selectedGuide.'+key);
      final active=saved is String && (saved.isEmpty || store.importedGuides.containsKey(saved))?saved:null;
      final choices = store.importedGuides;
      void choose(String? scope) {
        if (guide.current!=key || store.preference('selectedGuide.'+key)!=saved ||
            scope!=null && scope.isNotEmpty && store.importedGuides[scope]!=choices[scope]) {
          notice(ctx,ClientWords.of(ctx,'同步设置已更改，请重新打开'));
          Navigator.pop(ctx);
          return;
        }
        guide.forList(key,scope);
        Navigator.pop(ctx);
      }
      Future<void> sync(MapEntry<String,String> pair) async {
        if (busy!=null || !ctx.mounted || guide.current!=key ||
            store.importedGuides[pair.key]!=pair.value) return;
        update(() => busy = pair.key);
        try {
          await guide.syncGuide(pair.key);
        } catch (_) {
          if (ctx.mounted) notice(ctx,ClientWords.of(ctx,'操作未完成，请稍后重试'));
        } finally {
          if (ctx.mounted) update(() => busy = null);
        }
      }
      Future<void> remove(MapEntry<String,String> pair) async {
        if (busy!=null || !ctx.mounted) return;
        final current=store.sourceGuard(pair.key,guide:true);
        final source=store.defaultGuide;
        if (await confirm(ctx,'移除此节目源？','仅移除本机节目单和关联的频道匹配，保留播放列表。') && ctx.mounted) {
          if (store.defaultGuide!=source || store.preference('selectedGuide.'+key)!=saved ||
              store.importedGuides[pair.key]!=pair.value ||
              !current() || guide.current!=key) {
            notice(ctx,ClientWords.of(ctx,'同步设置已更改，请重新打开'));
            update((){});
            return;
          }
          try {
            guide.removeGuide(pair.key,current:current);
          } catch (e) {
            notice(ctx,ClientWords.of(ctx,e is Failure?e.description:'操作未完成，请稍后重试'));
          }
          if (ctx.mounted) update((){});
        }
      }
      if (TelevisionSettings.active(ctx)) {
        String label(String word)=>ClientWords.of(ctx,word);
        Widget choice(String name,String? id,String subtitle)=>TelevisionSettings.row(name,()=>choose(id),
            key:ValueKey(('guide-priority',id)),value:subtitle,autofocus:active==id,selected:active==id,
            leading:Icon(active==id?Icons.radio_button_checked:Icons.radio_button_off,color:Colors.white),
            busy:busy!=null);
        return TelevisionSettings.options(ctx,'节目单优先顺序',[
          choice(label('跟随默认节目源'),null,choices[store.defaultGuide]??label('自动匹配')),
          choice(label('优先使用本列表节目单'),'',label('手动绑定的频道始终优先')),
          for(final pair in choices.entries) ...[
            choice(pair.value,pair.key,label('节目')+' '+(store.preference('guideCount.'+pair.key)??0).toString()),
            if (store.guideFeed(pair.key)!=null)
              TelevisionSettings.row(label('刷新此节目源'),()=>sync(pair),key:ValueKey(('refresh-guide',pair.key)),
                  icon:AstraIcons.refresh,busy:busy!=null,value:pair.value),
            TelevisionSettings.row(label('移除节目源'),()=>remove(pair),key:ValueKey(('remove-guide',pair.key)),
                icon:Icons.delete_outline,busy:busy!=null,value:pair.value),
          ],
          if (busy!=null) const LinearProgressIndicator(),
          if (guide.error!=null) Semantics(liveRegion:true,child:Text(ClientWords.of(ctx,guide.error!))),
        ]);
      }
      return SimpleDialog(
        title:const AstraText('节目单优先顺序'),
        children:[
          ListTile(autofocus:active==null,selected:active==null,title:const AstraText('跟随默认节目源'),
            subtitle:Text(choices[store.defaultGuide]??'自动匹配'),trailing:active==null?const Icon(Icons.check):null,
            onTap:busy==null?()=>choose(null):null),
          ListTile(autofocus:active=='',selected:active=='',title:const AstraText('优先使用本列表节目单'),
            subtitle:const AstraText('手动绑定的频道始终优先'),trailing:active==''?const Icon(Icons.check):null,
            onTap:busy==null?()=>choose(''):null),
          for (final pair in choices.entries) ListTile(
            title:Text(pair.value),selected:active == pair.key,autofocus:active==pair.key,
            subtitle:Text('节目 ' + (store.preference('guideCount.' + pair.key) ?? 0).toString() +
                (active == pair.key ? ' · 当前优先' : '')),
            onTap:busy == null ? () => choose(pair.key) : null,
            trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              if (store.guideFeed(pair.key) != null)
                IconButton(tooltip:ClientWords.of(ctx,'刷新此节目源'),icon:const Icon(AstraIcons.refresh),onPressed:busy != null ? null : () => sync(pair)),
              IconButton(tooltip:ClientWords.of(ctx,'移除节目源'),icon:const Icon(Icons.delete_outline),onPressed:busy != null ? null : () => remove(pair)),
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
