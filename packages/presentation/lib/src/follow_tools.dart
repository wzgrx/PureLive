part of '../astra_presentation.dart';

const _desktopCardWidths={
  'smaller':136.0,'small':160.0,'standard':200.0,'large':235.0,'xlarge':280.0,'xxlarge':340.0,
};

double? _targetCardWidth(BuildContext context,Services services) {
  final library=services.library;
  if(!services.televisionLayout &&
      const {TargetPlatform.android,TargetPlatform.iOS}.contains(Theme.of(context).platform)) {
    return library.preference('room_card_mobile_size')=='large'?255:null;
  }
  return _desktopCardWidths[library.preference('room_card_size')]??200.0;
}

List<int> _pageOptions(Library store) {
  final text=store.preference('page_size_options_raw')?.toString()??'';
  final values=text.split(RegExp(r'[,，\s]+')).map(int.tryParse).whereType<int>()
      .where((v)=>v>=1 && v<=100).toSet().take(10).toList()..sort();
  return values.isEmpty?const [20,40,60,80]:values;
}

extension _FollowTools on _ClientState {
  bool _mobileCards(BuildContext ctx)=>const {TargetPlatform.android,TargetPlatform.iOS}
      .contains(Theme.of(ctx).platform) && !tv;
  double? _cardWidth(BuildContext ctx)=>_targetCardWidth(ctx,s);
  Widget _cardEntry(BuildContext ctx)=>ListTile(leading:const Icon(Icons.grid_view),
    title:const Text('直播间卡片大小'),subtitle:const Text('手机、平板与桌面分别设置'),
    onTap:()=>_cardSettings(ctx));
  Future<void> _cardSettings(BuildContext ctx) async {
    final mobile=_mobileCards(ctx);
    final field=mobile?'room_card_mobile_size':'room_card_size';
    final list=mobile?const {'standard':'标准','large':'大卡片'}:
        const {'smaller':'最小','small':'小','standard':'标准','large':'大','xlarge':'更大','xxlarge':'最大'};
    String choice=store.preference(field) as String? ?? 'standard';
    if (!list.containsKey(choice)) choice='standard';
    final result=await showDialog<String>(context:ctx,builder:(d)=>StatefulBuilder(
      builder:(d,update){
        final scale=MediaQuery.textScalerOf(d);
        final width=mobile?(choice=='large'?255.0:160.0):_desktopCardWidths[choice]!;
        final time=store.preference('showElapsed')==true;
        return AlertDialog(scrollable:true,title:Text(mobile?'手机与平板卡片':'桌面与电视卡片'),
          content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,children:[
            Center(child:SizedBox(width:width,height:width*9/16+26+
              (scale.scale(14)+scale.scale(12)*(time?2:1))*1.53,
              child:ExcludeFocus(child:IgnorePointer(child:FollowRoomCard(
                room:const FollowRoom(id:'preview',host:'长昵称与已播时长各占一行',title:'正在直播',
                  platform:'预览',lane:FollowLane.live,elapsed:Duration(hours:1,minutes:12)),
                onTap:(){},showElapsed:time,scrollHost:store.preference('scrollHost')==true))))),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:6,children:[
              for(final item in list.entries) ChoiceChip(label:Text(item.value),
                autofocus:choice==item.key,selected:choice==item.key,onSelected:(_)=>update(()=>choice=item.key)),
            ]),
            const Text('实际列数会根据窗口宽度、文字缩放及间距调整。'),
          ])),actions:[
            TextButton(onPressed:()=>Navigator.pop(d),child:const Text('取消')),
            FilledButton(onPressed:()=>Navigator.pop(d,choice),child:const Text('应用')),
          ]);
      }));
    if (result!=null && mounted) setState(()=>store.setPreference(field,result));
  }

  int _followPageSize(int count) {
    final mode=store.preference('favoritePagingMode');
    if (mode=='off') return 0;
    final n=preferenceRules['favoritePageSize']!.normalize(store.preference('favoritePageSize')) as int;
    final global=preferenceRules['page_default_size']!.normalize(store.preference('page_default_size')) as int;
    if(n==0 && global==0 && s.desktop!=null && !tv) return -1;
    final size=n>0?n:global>0?global:40;
    return mode=='on' || count>size?size:0;
  }

  Future<void> _followSettings(BuildContext context) async {
    await Navigator.push(context,MaterialPageRoute<void>(builder:(ctx)=>StatefulBuilder(
      builder:(ctx,redraw) {
        void save(String key,Object value) {
          store.setPreference(key,value);
          if (key=='autoRefreshFavorite' || key=='autoRefreshInterval') work.configure();
          if (mounted) setState((){});
          if (ctx.mounted) redraw((){});
        }
        Widget flag(String key,String title){
          final current=preferenceRules[key]!.normalize(store.preference(key))==true;
          return _systemLine(tv,title,()=>save(key,!current),toggle:current);
        }
        Widget number(String key,String title,int lo,int hi) {
          final n=preferenceRules[key]!.normalize(store.preference(key));
          return _systemLine(tv,title,() async {
            final answer=await ask(ctx,title,'$lo 至 $hi',initial:n.toString());
            if(answer==null || !ctx.mounted) return;
            final value=int.tryParse(answer);
            if(value==null || value<lo || value>hi) {notice(ctx,'请输入 $lo 至 $hi 的整数');return;}
            save(key,value);
          },value:n==0?'自动':n.toString());
        }
        const modes={'auto':'自动','on':'开启','off':'关闭'};
        return _systemPanel(ctx,tv,'关注分页与刷新',[
          _systemLine(tv,'分页方式',() async {
            final which=await _systemChoice(ctx,tv,'分页方式',modes.values.toList());
            if (which!=null && ctx.mounted) save('favoritePagingMode',modes.keys.elementAt(which));
          },first:true,value:modes[store.preference('favoritePagingMode')]??'自动'),
          number('favoritePageSize','关注每页房间数（0 跟随通用设置）',0,1000),
          number('page_default_size','通用每页数量（0 为自动）',0,100),
          flag('page_show_size_selector','显示每页数量选择'),
          flag('page_show_goto_button','允许点击页码跳转'),
          _systemLine(tv,'每页数量选项',() async {
            final text=await ask(ctx,'每页数量选项','输入 1 至 100，用逗号分隔',
                initial:_pageOptions(store).join(','));
            if(text==null || !ctx.mounted) return;
            final items=text.trim().split(RegExp(r'[,，\s]+')).map(int.tryParse).toList();
            if(text.trim().isNotEmpty && (items.length>10 || items.any((n)=>n==null || n<1 || n>100))) {
              notice(ctx,'请输入最多 10 个数量，每个为 1 至 100 的整数');
              return;
            }
            save('page_size_options_raw',text.trim().isEmpty?'':items.toSet().join(','));
          },value:_pageOptions(store).join('、')),
          flag('autoRefreshFavorite','定期刷新全部关注'),
          number('autoRefreshInterval','刷新间隔（分钟）',5,360),
          number('maxConcurrentRefresh','最多同时查询的房间数',1,20),
          flag('refreshFavoriteOnStart','启动时刷新'),
          flag('refreshFavoriteOnResume','离开 30 秒后返回时刷新'),
          flag('refreshFavoriteOnReselect','重新点击关注时刷新'),
          flag('refreshFavoriteOnPageChange','翻页时刷新本页'),
          flag('refreshFavoriteOnCategoryChange','切换分类时刷新本页'),
        ]);
      })));
  }

  Future<FollowScope?> _rangeChoice(BuildContext ctx,Set<String> page,Set<String> current) async {
    final choice=await _systemChoice(ctx,tv,'刷新范围',[
      '当前页（固定房间）','当前列表（固定房间）','全部关注','按标签','按搜索条件','按平台','勾选房间',
    ]);
    if (choice==null || !ctx.mounted) return null;
    switch (choice) {
      case 0:return page.isEmpty?null:FollowScope(keys:page);
      case 1:return current.isEmpty?null:FollowScope(keys:current);
      case 2:return const FollowScope(every:true);
      case 3:
        final labels=(store as FollowNotes).loadFollowNotes().labels.values.expand((e)=>e).toSet().toList()..sort();
        if (labels.isEmpty) {notice(ctx,'请先在整理中添加标签');return null;}
        final tags=await _chooseKeys(ctx,'选择一个或多个标签',{for(final t in labels)t:t});
        return tags==null?null:FollowScope(tags:tags);
      case 4:
        final text=await ask(ctx,'搜索条件','主播昵称、房号、标题、标签或备注');
        return text==null || text.isEmpty?null:FollowScope(query:text);
      case 5:
        final ids=store.favorites.map((r)=>r.id.source).toSet().toList();
        final i=await _systemChoice(ctx,tv,'选择平台',[for(final id in ids)_siteTitle(s,id)]);
        return i==null?null:FollowScope(platform:ids[i]);
      case 6:
        final ids=await _chooseKeys(ctx,'指定房间',{
          for(final room in store.favorites)room.id.key:room.name+' · '+room.id.key,
        });
        return ids==null?null:FollowScope(keys:ids);
    }
    return null;
  }

  Future<Set<String>?> _chooseKeys(BuildContext ctx,String title,Map<String,String> options) async {
    final selected=<String>{};
    String filter='';
    return showDialog<Set<String>>(context:ctx,builder:(d)=>StatefulBuilder(builder:(d,redraw){
      final rows=options.entries.where((r)=>r.value.toLowerCase().contains(filter)).toList();
      return AlertDialog(title:Text(title),content:SizedBox(width:470,height:380,child:Column(children:[
        TextField(autofocus:!tv,decoration:const InputDecoration(hintText:'搜索'),onChanged:(q)=>redraw(()=>filter=q.toLowerCase())),
        Expanded(child:ListView.builder(itemCount:rows.length,itemBuilder:(_,i){
          final row=rows[i];
          return CheckboxListTile(autofocus:tv && i==0,title:Text(row.value,maxLines:2,overflow:TextOverflow.ellipsis),
            value:selected.contains(row.key),onChanged:(checked)=>redraw((){
              if (checked==true){selected.add(row.key);} else { selected.remove(row.key); }
            }));
        })),
      ])),actions:[
        TextButton(onPressed:()=>Navigator.pop(d),child:const Text('取消')),
        FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(d,selected),
          child:Text('选择 '+selected.length.toString()+' 项')),
      ]);
    }));
  }

  Future<void> _newPlan(BuildContext ctx,FollowScope scope,String name) async {
    final kind=await _systemChoice(ctx,tv,'计划时间',['倒计时','指定日期和时间','按间隔重复'],
        info:'应用在前台时运行，重新打开时合并补做错过的刷新。');
    if (kind==null || !ctx.mounted) return;
    DateTime target;
    int interval=0;
    if (kind==1) {
      final now=DateTime.now();
      final date=await showDatePicker(context:ctx,initialDate:now,firstDate:DateUtils.dateOnly(now),
          lastDate:now.add(const Duration(days:365)));
      if (date==null || !ctx.mounted) return;
      final time=await showTimePicker(context:ctx,initialTime:TimeOfDay.now());
      if(time==null || !ctx.mounted) return;
      target=DateTime(date.year,date.month,date.day,time.hour,time.minute);
      if (!target.isAfter(DateTime.now())) {notice(ctx,'请选择将来的时间');return;}
    } else {
      final lo=kind==0?1:5;
      final raw=await ask(ctx,'间隔分钟数','$lo 至 10080',initial:'30');
      if (raw==null || !ctx.mounted) return;
      final n=int.tryParse(raw);
      if(n==null || n<lo || n>10080) {notice(ctx,'分钟数超出范围');return;}
      if (kind==2) interval=n;
      target=DateTime.now().add(Duration(minutes:n));
    }
    work.schedule(name,scope,target,interval);
    notice(ctx,'已安排刷新 · '+target.toString().split('.').first);
  }

  Future<void> _openRefresh(Set<String> page,Set<String> current) async {
    final ctx=navigator.currentState?.overlay?.context;
    if (ctx==null || !ctx.mounted) return;
    try {
      final choice=await _systemChoice(ctx,tv,'分类与刷新',[
        '刷新当前页 · '+page.length.toString(),'刷新当前列表 · '+current.length.toString(),
        '刷新全部关注','选择刷新范围','保存分类视图','分类视图','新建刷新计划','管理刷新计划','分页与刷新设置',
        if (_activeView.isNotEmpty) '退出分类视图',
      ]);
      if (choice==null || !ctx.mounted) return;
      if (choice==8) {await _followSettings(ctx);return;}
      if (choice==9) { setState(()=>_activeView='');return; }
      if (choice==7) {
        final plans=work.plans.toList();
        if (plans.isEmpty) {notice(ctx,'暂无刷新计划');return;}
        final which=await _systemChoice(ctx,tv,'选择计划',[
          for(final p in plans) p.name+' · '+(p.at?.toString().split('.').first??'已完成'),
        ]);
        if (which==null || !ctx.mounted) return;
        final plan=plans[which];
        final action=await _systemChoice(ctx,tv,plan.name,['立即刷新','删除计划'],
            info:[if(plan.minutes!=0)'每 '+plan.minutes.toString()+' 分钟',plan.result].join('  '));
        if (action==0) await work.request(only:plan.scope.resolve(store));
        if (action==1 && ctx.mounted &&
            await _systemChoice(ctx,tv,'删除此计划？',['取消','删除'])==1) work.removePlan(plan.id);
        return;
      }
      if (choice==5) {
        if (work.views.isEmpty) {notice(ctx,'先保存一个分类视图');return;}
        final keys=work.views.keys.toList();
        final which=await _systemChoice(ctx,tv,'分类视图',keys);
        if (which==null || !ctx.mounted) return;
        final name=keys[which],scope=work.views[name]!;
        final action=await _systemChoice(ctx,tv,name,['查看分类','立即刷新','安排刷新','删除视图']);
        if (action==0 && mounted) setState(()=>_activeView=name);
        if (action==1) await work.request(only:scope.resolve(store));
        if (action==2 && ctx.mounted) await _newPlan(ctx,scope,name);
        if (action==3 && ctx.mounted &&
            await _systemChoice(ctx,tv,'删除此视图？已建计划保留其原范围。',['取消','删除'])==1) {
          work.removeView(name);
          if (mounted && _activeView==name) setState(()=>_activeView='');
        }
        return;
      }
      if (choice==2) {await work.request();return;}
      if (choice==0 || choice==1) {
        final keys=choice==0?page:current;
        await work.request(only:keys.isEmpty?<RoomId>{}:FollowScope(keys:keys).resolve(store));
        return;
      }
      final scope=await _rangeChoice(ctx,page,current);
      if (scope==null || !ctx.mounted) return;
      if (choice==3) { await work.request(only:scope.resolve(store));return; }
      final name=await ask(ctx,choice==4?'分类视图名称':'刷新计划名称','输入名称');
      if (name==null || name.isEmpty || !ctx.mounted) return;
      if (name.characters.length>60) {notice(ctx,'名称最多 60 个字符');return;}
      if (choice==4) {
        if (work.views.containsKey(name) &&
            await _systemChoice(ctx,tv,'替换同名视图？',['取消','替换'])!=1) return;
        work.saveView(name,scope);
        if (mounted) setState(()=>_activeView=name);
      } else if (ctx.mounted) {
        await _newPlan(ctx,scope,name);
      }
    } catch (e) {
      if (ctx.mounted) notice(ctx,e is Failure?e.description:'刷新操作未完成');
    }
  }
}

extension _QuickSourceFilter on _ClientState {
  Future<String?> _favoritePlatforms(String? current,Map<String,int> counts) async {
    final host=navigator.currentState?.overlay?.context;
    if (host==null || !host.mounted) return null;
    var hide=store.preference('hideEmptyFavoritePlatforms')==true;
    final order=store.preference('hotAreasList');
    final rank=(order is List?order:preferenceRules['hotAreasList']!.fallback as List).whereType<String>().toList();
    final sites={for(final item in s.catalog.all) item.title:item};
    int score(String label) {
      final n=rank.indexOf(sites[label]?.id??'');
      return n<0?rank.length:n;
    }
    final labels=counts.keys.toList()..sort((a,b)=>score(a).compareTo(score(b)));
    final total=counts.values.fold<int>(0,(n,c)=>n+c);
    return showDialog<String>(context:host,builder:(dialog)=>StatefulBuilder(builder:(ctx,update){
      final shown=['',for(final label in labels) if(!hide || counts[label]!>0 || current==label) label];
      final palette=Theme.of(ctx).colorScheme;
      return Dialog(backgroundColor:tv?const Color(0xff121824):palette.surface,
        insetPadding:const EdgeInsets.all(18),child:ConstrainedBox(
          constraints:BoxConstraints(maxWidth:tv?880:560,maxHeight:620),
          child:Padding(padding:const EdgeInsets.all(16),child:Column(
            mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('快捷筛选平台',style:TextStyle(fontSize:20,color:tv?_tvInk:palette.onSurface,
                  fontWeight:FontWeight.w700)),
              const SizedBox(height:8),
              _systemLine(tv,'隐藏当前分类为空的平台',(){
                store.setPreference('hideEmptyFavoritePlatforms',!hide);
                update(()=>hide=!hide);
                if (mounted) setState((){});
              },toggle:hide),
              Flexible(child:LayoutBuilder(builder:(context,bounds){
                final scale=MediaQuery.textScalerOf(context).scale(16)/16;
                final columns=(bounds.maxWidth/((tv?245:195)*scale)).floor().clamp(1,3);
                return GridView.builder(shrinkWrap:true,itemCount:shown.length,
                    gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount:columns,mainAxisExtent:math.max(tv?76.0:60.0,44*scale+28),
                      crossAxisSpacing:6,mainAxisSpacing:5),
                    itemBuilder:(_,i){
                      final key=shown[i];
                      final selected=key==(current??'');
                      final name=key.isEmpty?'全部平台':key;
                      final count=key.isEmpty?total:counts[key]!;
                      final item=sites[key];
                      final badge=item==null?Icon(Icons.apps,size:20,color:tv?_tvInk:null):_SiteBadge(item);
                      if (tv) return _TvRow(name+' · $count',()=>Navigator.pop(ctx,key),
                        autofocus:i==0,selected:selected,leading:badge);
                      return Material(color:selected?palette.secondaryContainer:palette.surfaceContainerLow,
                        clipBehavior:Clip.antiAlias,borderRadius:BorderRadius.circular(14),child:InkWell(
                          onTap:()=>Navigator.pop(ctx,key),child:Padding(padding:const EdgeInsets.all(10),
                            child:Row(children:[badge,const SizedBox(width:8),
                              Expanded(child:Text(name,maxLines:2,overflow:TextOverflow.ellipsis)),
                              if(selected) Icon(Icons.check,size:16,color:palette.primary),
                              const SizedBox(width:6),Text(count.toString()),
                            ]))));
                    });
              })),
              if (!tv) Align(alignment:Alignment.centerRight,child:TextButton(
                  onPressed:()=>Navigator.pop(ctx),child:const Text('返回'))),
            ]))));
    }));
  }
}
