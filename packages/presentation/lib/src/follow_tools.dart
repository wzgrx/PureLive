part of '../astra_presentation.dart';

String _refreshCounts(BuildContext context,int updated,int kept)=>ClientWords.of(context,
    kept==0?'已更新 {count} 个房间':'更新 {count} 个，保留 {kept} 个原状态',
    args:{'count':updated.toString(),'kept':kept.toString()});

/// One snapshot for the currently mounted follow page. It contains no
/// widgets, BuildContexts, covers or per-frame elapsed-time labels.
typedef _FollowListData=({
  List<Room> rooms,Map<String,Room> byKey,List<FollowRoom> rows,
  RoomNotes? annotations,RoomOrdering order,
});

final class _FollowListCache {
  (Services,Library,Object?)? _stamp;
  _FollowListData? _data;
  (FollowScope?,bool,KeywordScope,String)? _filter;
  Set<String>? _keys;

  void clear() {
    _stamp=null;
    _data=null;
    _filter=null;
    _keys=null;
  }

  _FollowListData read(Services services,
      FollowRoom Function(Room,Map<String,String>) row) {
    final store=services.library;
    final version=store is FollowListRevision?(store as FollowListRevision).followListRevision:null;
    final stamp=(services,store,version);
    final cached=_data;
    if (version!=null && cached!=null && stamp==_stamp) return cached;
    clear();
    final order=RoomOrdering.read(store);
    final all=store.favorites;
    final annotations=store is FollowNotes && all.isNotEmpty?
        (store as FollowNotes).loadFollowNotes():null;
    final rooms=order.sorted(store,'favorites',all,followNotes:annotations);
    final platforms={for (final site in services.catalog.all) site.id:site.title};
    final data=(
      rooms:rooms,byKey:{for (final room in rooms) room.id.key:room},
      rows:List<FollowRoom>.generate(rooms.length,(i)=>row(rooms[i],platforms),growable:false),
      annotations:annotations,order:order,
    );
    // A second window can commit while the SQL rows are being decoded.
    // Do not cache across that boundary or cache an unversioned store.
    if (version!=null && version==(store as FollowListRevision).followListRevision) {
      _stamp=stamp;
      _data=data;
    }
    return data;
  }

  Set<String>? filter(_FollowListData data,FollowScope? scope,bool specialOnly,
      KeywordScope field,String query) {
    final next=(scope,specialOnly,field,query);
    if (_filter==next) return _keys;
    final group=scope?.resolveFrom(data.rooms,data.annotations);
    final tags=data.annotations?.labels;
    bool matches(Room room) {
      if (group!=null && !group.contains(room.id)) return false;
      final key=room.id.key;
      final labels=tags?[key]??const <String>[];
      if (specialOnly && !labels.contains(data.order.special)) return false;
      return query.isEmpty || field.text(room,extra:[...labels,data.annotations?.notes[key]??'']).contains(query);
    }
    final result=group==null && !specialOnly && query.isEmpty?null:
        {for (final room in data.rooms) if (matches(room)) room.id.key};
    _keys=result;
    _filter=next;
    return result;
  }
}

const _desktopCardWidths={
  'smaller':136.0,'small':160.0,'standard':200.0,'large':235.0,'xlarge':280.0,'xxlarge':340.0,
};

double? _sizeWidth(bool mobile,Object? size) => mobile
    ? (size=='large'?255.0:null)
    : _desktopCardWidths[size]??200.0;

double? _followWidth(bool mobile,Object? size,bool dense) {
  final target=_sizeWidth(mobile,size);
  return dense?target:math.max(268.0,target??0.0);
}

double? _targetCardWidth(BuildContext context,Services services) {
  final mobile=_phoneCards(context,services);
  return _sizeWidth(mobile,services.library.preference(mobile?'room_card_mobile_size':'room_card_size'));
}

bool _desktopPages(BuildContext context,Services s)=>s.desktop!=null &&
    !s.televisionLayout && MediaQuery.sizeOf(context).width>680;

List<int> _pageOptions(Library store,BuildContext context) {
  final text=store.preference('page_size_options_raw')?.toString()??'';
  final values=text.split(RegExp(r'[,，\s]+')).map(int.tryParse).whereType<int>()
      .where((v)=>v>=1 && v<=100).toSet().take(10).toList()..sort();
  if(values.isNotEmpty) return values;
  return MediaQuery.sizeOf(context).width>960?const [20,40,60,80]:const [12,24,36,48];
}

// Preserve the legacy defaults until the user chooses an explicit rule.
// A page count takes precedence over a size, and size-based mode restores the fixed-size layout.
const _roomLists = {'favorite':'关注','popular':'热门','category':'分区','history':'观看历史'};

class _PagePolicy {
  const _PagePolicy(this.mode, this.count, this.size);
  final String mode;
  final int count, size;

  factory _PagePolicy.read(Library store, String area) {
    int number(String key) {
      final n = store.preference(key);
      return n is int && n > 0 && n <= 1000 ? n : 0;
    }
    final mode = store.preference('${area}PagingMode');
    return _PagePolicy(
      store.preference('roomPagingEnabled') == false ? 'off' :
          mode == 'on' ? 'on' : mode == 'off' ? 'off' : 'auto',
      number('${area}PageCount'), number('${area}PageSize'),
    );
  }

  bool enabled(bool defaultOn) =>
      mode == 'on' || mode == 'auto' && (count > 0 || size > 0 || defaultOn);

  RoomDivision division(Library store, {required bool defaultOn, int automatic = 40}) {
    if (!enabled(defaultOn)) return const RoomDivision();
    if (count > 0) return RoomDivision(count: count);
    final global = preferenceRules['page_default_size']!.normalize(store.preference('page_default_size')) as int;
    return RoomDivision(size: size > 0 ? size : global > 0 ? global : automatic);
  }
}

PageNumberPicker? _remotePage(Services s) {
  if (!s.televisionLayout) return null;
  return (context,page,pages) async {
    final result = await _TvEditor.of(s).askFor(context,s,'跳转到指定页','1 至 $pages',
        initial:(page+1).toString(),limit:8);
    if (!context.mounted || result == null) return null;
    final number = int.tryParse(result.trim());
    if (number == null || number < 1 || number > pages) {
      notice(context,'请输入 1 至 $pages 的页码');
      return null;
    }
    return number-1;
  };
}

extension _FollowTools on _ClientState {
  double? _cardWidth(BuildContext ctx) {
    final mobile=_phoneCards(ctx,s);
    return _followWidth(mobile,store.preference(mobile?'room_card_mobile_size':'room_card_size'),
        store.preference('enableDenseFavorites')!=false);
  }
  Widget _cardEntry(BuildContext ctx)=>ListTile(leading:const Icon(AstraIcons.area),
    title:const AstraText('房间卡片'),subtitle:const AstraText('大小、布局、主播名、已播时长与文字滚动'),
    onTap:()=>_cardSettings(ctx));
  Future<void> _cardSettings(BuildContext ctx) async {
    if (await _editCards(ctx,s) && mounted) _updateView((){});
  }

  RoomDivision _followPages(BuildContext context) {
    final policy=_PagePolicy.read(store,'favorite');
    // Legacy mobile and TV profiles use one scrolling list. An explicit
    // fixed count or size remains effective on every client.
    return policy.division(store,defaultOn:_desktopPages(context,s),automatic:tv?20:-1);
  }

  Future<void> _followSettings(BuildContext context) async {
    await Navigator.push(context,MaterialPageRoute<void>(builder:(ctx)=>StatefulBuilder(
      builder:(ctx,redraw) {
        void save(String key,Object value) {
          // Freeze the inherited master value before the first independent
          // change to the periodic switch in a migrated profile.
          if (key=='autoRefreshFavorite' && store.preference(FollowWork.automaticKey) is! bool) {
            store.setPreference(FollowWork.automaticKey,FollowWork.automaticAllowed(store));
          }
          store.setPreference(key,value);
          if (key==FollowWork.automaticKey || key=='autoRefreshFavorite' ||
              key=='autoRefreshInterval' || key.startsWith('refreshFavoriteOn')) work.configure();
          if (key=='autoRefreshThumbnails' || key=='thumbnailRefreshInterval') _scheduleCovers();
          if (mounted) _updateView((){});
          if (ctx.mounted) redraw((){});
        }
        Widget flag(String key,String title){
          final current=preferenceRules[key]!.normalize(store.preference(key))==true;
          return _systemLine(tv,title,()=>save(key,!current),toggle:current);
        }
        Widget number(String key,String title,int lo,int hi) {
          final n=preferenceRules[key]!.normalize(store.preference(key));
          return _systemLine(tv,title,() async {
            final answer=await _TvEditor.of(s).askFor(ctx,s,title,'$lo 至 $hi',initial:n.toString());
            if(answer==null || !ctx.mounted) return;
            final value=int.tryParse(answer);
            if(value==null || value<lo || value>hi) {notice(ctx,'请输入 $lo 至 $hi 的整数');return;}
            save(key,value);
          },value:n==0?'自动':n.toString());
        }
        Widget listPolicy(String area, String title) {
          final rule = _PagePolicy.read(store,area);
          final label = rule.mode == 'off' ? '关闭' :
              rule.count > 0 ? '固定 ${rule.count} 页' :
              rule.size > 0 ? '每页 ${rule.size} 个' : rule.mode == 'on' ? '跟随通用数量' : '自动';
          return _systemLine(tv,title,() async {
            const actions = ['自动','关闭分页','跟随通用数量','固定页数','固定每页数量'];
            final option = await _systemChoice(ctx,tv,title+'分页',actions);
            if (option == null || !ctx.mounted) return;
            int amount = 0;
            if (option >= 3) {
              final previous = option == 3 ? rule.count : rule.size;
              final value = await _TvEditor.of(s).askFor(ctx,s,actions[option],
                option == 3 ? '1 至 1000 页，按筛选后的房间均分' : '每页 1 至 1000 个房间',
                initial: previous > 0 ? previous.toString() : option == 3 ? '3' : '20');
              if (!ctx.mounted || value == null) return;
              amount = int.tryParse(value.trim()) ?? 0;
              if (amount < 1 || amount > 1000) {
                notice(ctx,'请输入 1 至 1000 的整数');
                return;
              }
            }
            final changes = <String,Object>{
              '${area}PagingMode':option == 0 ? 'auto' : option == 1 ? 'off' : 'on',
              if (option != 1) '${area}PageCount':option == 3 ? amount : 0,
              if (option != 1) '${area}PageSize':option == 4 ? amount : 0,
            };
            savePreferenceGroup(store,changes);
            if (mounted) _updateView(() {});
            if (ctx.mounted) redraw(() {});
          },value:label);
        }
        final enabled = store.preference('roomPagingEnabled') != false;
        return _systemPanel(ctx,tv,ClientWords.of(ctx,'关注分页与刷新'),[
          _systemLine(tv,'启用列表分页',()=>save('roomPagingEnabled',!enabled),
              first:true,toggle:enabled),
          if (enabled) ...[
            for (final area in _roomLists.entries)
              listPolicy(area.key,area.value),
            const Padding(padding:EdgeInsets.symmetric(horizontal:16,vertical:8),
              child:Text('固定页数按筛选结果均分。热门和分区按已加载内容分页，可继续加载。')),
          ],
          number('page_default_size','通用每页数量（0 为自动）',0,100),
          flag('page_show_size_selector','显示每页数量选择'),
          flag('page_show_goto_button','允许点击页码跳转'),
          _systemLine(tv,'每页数量选项',() async {
            final text=await _TvEditor.of(s).askFor(ctx,s,'每页数量选项','输入 1 至 100，用逗号分隔',
                initial:_pageOptions(store,ctx).join(','));
            if(text==null || !ctx.mounted) return;
            final items=text.trim().split(RegExp(r'[,，\s]+')).map(int.tryParse).toList();
            if(text.trim().isNotEmpty && (items.length>10 || items.any((n)=>n==null || n<1 || n>100))) {
              notice(ctx,'请输入最多 10 个数量，每个为 1 至 100 的整数');
              return;
            }
            save('page_size_options_raw',text.trim().isEmpty?'':items.toSet().join(','));
          },value:_pageOptions(store,ctx).join('、')),
          if (s.covers case final RefreshableCovers pool)
            _systemLine(tv,'立即更新直播封面',(){
              pool.refreshVisible(manual:true);
              notice(ctx,'返回直播列表后更新封面');
            }),
          flag('autoRefreshThumbnails','自动更新可见的直播封面'),
          number('thumbnailRefreshInterval','封面刷新间隔（分钟）',5,360),
          _systemLine(tv,'允许自动刷新全部关注',
              ()=>save(FollowWork.automaticKey,!FollowWork.automaticAllowed(store)),
              toggle:FollowWork.automaticAllowed(store)),
          if (!FollowWork.automaticAllowed(store))
            Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),
                child:AstraText('关闭后仍可手动刷新，分页、分类、提醒和刷新计划独立生效。',
                  style:tv?_tvMenuDetail(ctx):Theme.of(ctx).textTheme.bodySmall)),
          if (FollowWork.automaticAllowed(store)) ...[
            flag('autoRefreshFavorite','定期刷新全部关注'),
            if(store.preference('autoRefreshFavorite')==true)
              number('autoRefreshInterval','刷新间隔（分钟）',5,360),
            flag('refreshFavoriteOnStart','启动时刷新'),
            flag('refreshFavoriteOnResume','离开 30 秒后返回时刷新'),
            flag('refreshFavoriteOnReselect','重新点击关注时刷新'),
          ],
          number('maxConcurrentRefresh','最多同时查询的房间数',1,20),
          flag('refreshFavoriteOnPageChange','翻页时刷新本页'),
          flag('refreshFavoriteOnCategoryChange','切换分类时刷新本页'),
        ]);
      })));
  }

  Future<FollowScope?> _rangeChoice(BuildContext ctx,Set<String> page,Set<String> current) async {
    final choice=await _systemChoice(ctx,tv,ClientWords.of(ctx,'刷新范围'),[
      '当前页（固定房间）','当前列表（固定房间）','全部关注','按标签','按搜索条件','按平台','勾选房间',
    ]);
    if (choice==null || !ctx.mounted) return null;
    late final data=_followList.read(s,_followItem);
    switch (choice) {
      case 0:return page.isEmpty?null:FollowScope(keys:page);
      case 1:return current.isEmpty?null:FollowScope(keys:current);
      case 2:return const FollowScope(every:true);
      case 3:
        final map=data.annotations?.labels??RoomOrdering.labels(store);
        final totals=_tagCounts(data.rooms,map);
        final labels=_knownTags(store,map).keys.where(totals.containsKey);
        if (labels.isEmpty) {notice(ctx,'请先在整理中添加标签');return null;}
        final tags=await _chooseKeys(ctx,'选择一个或多个标签',{
          for(final t in labels) t:t+' · '+totals[t].toString()+' 间',
        });
        return tags==null?null:FollowScope(tags:tags);
      case 4:
        final text=await _TvEditor.of(s).askFor(ctx,s,'搜索条件','主播昵称、房号、标题、标签或备注');
        return text==null || text.isEmpty?null:FollowScope(query:text);
      case 5:
        final ids=data.rooms.map((r)=>r.id.source).toSet().toList();
        final i=await _systemChoice(ctx,tv,ClientWords.of(ctx,'选择平台'),[for(final id in ids)_siteTitle(s,id)]);
        return i==null?null:FollowScope(platform:ids[i]);
      case 6:
        final ids=await _chooseKeys(ctx,'指定房间',{
          for(final room in data.rooms)room.id.key:room.name+' · '+room.id.key,
        });
        return ids==null?null:FollowScope(keys:ids);
    }
    return null;
  }

  Future<Set<String>?> _chooseKeys(BuildContext ctx,String title,Map<String,String> options) async {
    final selected=<String>{};
    final all=options.entries.toList(growable:false);
    var rows=all;
    final folded=<String,String>{};
    String filter='';
    void narrow(String input) {
      final next=input.trim().toLowerCase();
      if (next==filter) return;
      final base=next.startsWith(filter)?rows:all;
      filter=next;
      rows=filter.isEmpty?all:base.where((row)=>
          folded.putIfAbsent(row.key,()=>row.value.toLowerCase()).contains(filter)).toList(growable:false);
    }
    return showDialog<Set<String>>(context:ctx,builder:(d)=>StatefulBuilder(builder:(d,redraw){
      return AlertDialog(title:Text(title),content:SizedBox(width:470,height:380,child:Column(children:[
        TextField(autofocus:!tv,decoration:InputDecoration(hintText:ClientWords.of(d,'搜索')),onChanged:(q)=>redraw(()=>narrow(q))),
        Wrap(spacing:8,children:[
          TextButton(onPressed:rows.isEmpty?null:()=>redraw(()=>selected.addAll(rows.map((r)=>r.key))),
              child:const AstraText('全选')),
          TextButton(onPressed:rows.isEmpty?null:()=>redraw((){
            for (final row in rows) {
              if (!selected.remove(row.key)) selected.add(row.key);
            }
          }),child:const AstraText('反选')),
        ]),
        Expanded(child:ListView.builder(itemCount:rows.length,itemBuilder:(_,i){
          final row=rows[i];
          return CheckboxListTile(key:ValueKey(row.key),autofocus:tv && i==0,title:Text(row.value,maxLines:2,overflow:TextOverflow.ellipsis),
            value:selected.contains(row.key),onChanged:(checked)=>redraw((){
              if (checked==true){selected.add(row.key);} else { selected.remove(row.key); }
            }));
        })),
      ])),actions:[
        TextButton(onPressed:()=>Navigator.pop(d),child:const AstraText('取消')),
        FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(d,selected),
          child:Text(ClientWords.of(ctx,'已选择 {count} 项',args:{'count':selected.length.toString()}))),
      ]);
    }));
  }

  Future<void> _newPlan(BuildContext ctx,FollowScope scope,String name,
      {RefreshPlan? editing,int? view}) async {
    String tx(String key)=>ClientWords.of(ctx,key);
    final kind=await _systemChoice(ctx,tv,editing==null?tx('新建刷新计划'):tx('重新设置时间'),[
      tx('倒计时')+' · '+tx('分钟'),tx('指定日期和时间'),tx('按间隔重复'),tx('倒计时')+' · '+tx('秒'),
    ],info:tx('仅在前台运行。错过的单次计划暂停，重复计划从下个间隔继续。'));
    if (kind==null || !ctx.mounted) return;
    DateTime target;
    int interval=0,seconds=0;
    if (kind==1) {
      final now=DateTime.now();
      final date=await showDatePicker(context:ctx,initialDate:now,firstDate:DateUtils.dateOnly(now),
          lastDate:now.add(const Duration(days:365)));
      if (date==null || !ctx.mounted) return;
      final time=await showTimePicker(context:ctx,initialTime:TimeOfDay.now());
      if(time==null || !ctx.mounted) return;
      target=DateTime(date.year,date.month,date.day,time.hour,time.minute);
      if (!target.isAfter(DateTime.now())) {notice(ctx,tx('请选择将来的时间'));return;}
    } else {
      final lo=kind==2?5:1,hi=kind==3?604800:10080;
      final initial=switch(kind) {
        2 when editing!=null && editing.repeat=>editing.minutes,
        3 when editing!=null && editing.seconds>0=>editing.seconds,
        0 when editing!=null && editing.seconds>=60=>editing.seconds~/60,
        _=>30,
      };
      final raw=await _TvEditor.of(s).askFor(ctx,s,kind==2?tx('刷新间隔时间'):tx('倒计时时长'),
          '$lo – $hi '+tx(kind==3?'秒':'分钟'),initial:initial.toString());
      if (raw==null || !ctx.mounted) return;
      final n=int.tryParse(raw.trim());
      if(n==null || n<lo || n>hi) {notice(ctx,'$lo – $hi '+tx(kind==3?'秒':'分钟'));return;}
      if (kind==2) {interval=n;} else {seconds=kind==3?n:n*60;}
      target=DateTime.now().add(Duration(minutes:interval,seconds:seconds));
    }
    work.schedule(name,scope,target,interval,seconds:seconds,editing:editing,view:view);
    notice(ctx,tx('已启用')+' · '+target.toLocal().toString().split('.').first);
  }

  Future<void> _manageRefresh(BuildContext ctx,Set<String> page,Set<String> current) async {
    String tx(String key)=>ClientWords.of(ctx,key);
    work.synchronize();
    final plans=work.plans.toList();
    if (plans.isEmpty) {notice(ctx,tx('暂无刷新计划'));return;}
    String describe(RefreshPlan plan) {
      if (plan.claimed) return tx('正在刷新');
      if (!plan.enabled) {
        if (const {'上次刷新中断','已错过','无匹配房间','未执行刷新'}.contains(plan.result)) return tx(plan.result);
        return tx(plan.result.isNotEmpty && !plan.repeat && !plan.scope.missingTag &&
            plan.result!='已暂停' && !plan.result.startsWith('刷新未完成')?'已完成':'已暂停');
      }
      return plan.at!.toLocal().toString().split('.').first;
    }
    final which=await _systemChoice(ctx,tv,tx('管理刷新计划'),[
      for(final p in plans) p.name+' · '+describe(p),
    ]);
    if (which==null || !ctx.mounted) return;
    final plan=work.checked(plans[which]);
    final scope=plan.scope;
    final actions=<String>[
      if (!plan.claimed && !scope.missingTag) '立即刷新',
      '编辑刷新计划',
      if (!scope.missingTag) '重新设置时间',
      if (!scope.missingTag) plan.enabled?'暂停计划':'启用计划',
      '删除计划',
    ];
    final action=await _systemChoice(ctx,tv,plan.name,actions.map(tx).toList(),danger:actions.length-1,
        info:[
          describe(plan),
          if (plan.repeat) plan.minutes.toString()+' '+tx('分钟'),
          if (plan.seconds>0) ClientWords.of(ctx,'{seconds} 秒',args:{'seconds':plan.seconds.toString()}),
          tx('刷新范围')+' · '+(scope.every?tx('全部关注'):[
            if (scope.keys.isNotEmpty) scope.keys.length.toString(),
            if (scope.platform.isNotEmpty) _siteTitle(s,scope.platform),
            if (scope.tags.isNotEmpty) scope.tags.join('、'),if (scope.query.isNotEmpty) scope.query,
          ].join(' · ')),
          if (plan.result.isNotEmpty && tx(plan.result)!=describe(plan)) tx(plan.result),
          if (plan.updated+plan.kept>0) _refreshCounts(ctx,plan.updated,plan.kept),
        ].join('\n'));
    if (action==null || !ctx.mounted) return;
    work.checked(plan);
    switch(actions[action]) {
      case '立即刷新':
        await work.request(only:scope.resolve(store));
      case '编辑刷新计划':
        final name=await _TvEditor.of(s).askFor(ctx,s,tx('刷新计划名称'),tx('名称'),initial:plan.name);
        if (name==null || name.trim().isEmpty || !ctx.mounted) return;
        if (name.characters.length>60) {notice(ctx,'名称最多 60 个字符');return;}
        final next=await _rangeChoice(ctx,page,current);
        if (next==null || !ctx.mounted) return;
        work.revisePlan(plan,name.trim(),next);
        notice(ctx,tx('已保存'));
      case '重新设置时间':
        await _newPlan(ctx,scope,plan.name,editing:plan);
      case '暂停计划':
        work.setPlanEnabled(plan,false);
        notice(ctx,tx('已暂停'));
      case '启用计划':
        if (!plan.repeat && plan.seconds==0 && plan.at?.isAfter(DateTime.now())!=true) {
          await _newPlan(ctx,scope,plan.name,editing:plan);
        } else {
          work.setPlanEnabled(plan,true);
          notice(ctx,tx('已启用'));
        }
      case '删除计划':
        if (await _systemChoice(ctx,tv,tx('删除此计划？'),[tx('取消'),tx('删除')],
            selected:0,danger:1,info:plan.name)==1 && ctx.mounted) work.removePlan(plan);
    }
  }

  Future<void> _openRefresh(Set<String> page,Set<String> current) async {
    final ctx=navigator.currentState?.overlay?.context;
    if (ctx==null || !ctx.mounted) return;
    try {
      final choice=await _systemChoice(ctx,tv,ClientWords.of(ctx,'分类与刷新'),[
        '刷新当前页 · '+page.length.toString(),'刷新当前列表 · '+current.length.toString(),
        '刷新全部关注','选择刷新范围','保存分类视图','分类视图',ClientWords.of(ctx,'新建刷新计划'),ClientWords.of(ctx,'管理刷新计划'),'分页与刷新设置',
        if (_activeView.isNotEmpty) '退出分类视图',
      ]);
      if (choice==null || !ctx.mounted) return;
      if (choice==8) {await _followSettings(ctx);return;}
      if (choice==9) { _updateView(()=>_activeView='');return; }
      if (choice==7) {await _manageRefresh(ctx,page,current);return;}
      work.synchronize();
      final revision=work.viewRevision;
      if (choice==5) {
        if (work.views.isEmpty) {notice(ctx,'先保存一个分类视图');return;}
        final keys=work.views.keys.toList();
        final which=await _systemChoice(ctx,tv,'分类视图',[
          for(final name in keys) work.views[name]!.disabled?name+' · '+ClientWords.of(ctx,'已暂停'):name,
        ]);
        if (which==null || !ctx.mounted) return;
        work.checkView(revision);
        final name=keys[which],scope=work.views[name]!;
        final actions=<int,String>{
          if (!scope.disabled && !scope.missingTag) ...{0:'查看分类',1:'立即刷新',2:'安排刷新'},
          5:'编辑',4:'重命名房间列表',
          if (!scope.missingTag) 6:scope.disabled?'启用':'暂停',
          3:'删除视图',
        };
        final pick=await _systemChoice(ctx,tv,name,[for(final label in actions.values) ClientWords.of(ctx,label)],
            danger:actions.length-1,info:scope.missingTag?ClientWords.of(ctx,'已暂停，原标签已删除'):null);
        if (pick==null || !ctx.mounted) return;
        work.checkView(revision);
        final action=actions.keys.elementAt(pick);
        if (action==5) {
          final replacement=await _rangeChoice(ctx,page,current);
          if (!ctx.mounted || replacement==null) return;
          work.saveView(name,replacement.withDisabled(scope.disabled),expected:revision);
          notice(ctx,ClientWords.of(ctx,'已保存'));
        }
        if (action==6) {
          work.saveView(name,scope.withDisabled(!scope.disabled),expected:revision);
          if (mounted && !scope.disabled && _activeView==name) _updateView(()=>_activeView='');
          notice(ctx,ClientWords.of(ctx,scope.disabled?'已启用':'已暂停'));
        }
        if (action==0 && mounted) _updateView(()=>_activeView=name);
        if (action==1) await work.request(only:scope.resolve(store));
        if (action==2 && ctx.mounted) await _newPlan(ctx,scope,name,view:revision);
        if (action==4 && ctx.mounted) {
          final updated=await _roomListName(ctx,s,initial:name);
          if (!mounted || updated==null || updated==name) return;
          work.renameView(name,updated,expected:revision);
          _updateView(() { if (_activeView==name) _activeView=updated; });
        }
        if (action==3 && ctx.mounted &&
            await _systemChoice(ctx,tv,'删除此视图？已建计划保留其原范围。',['取消','删除'])==1) {
          work.removeView(name,expected:revision);
          if (mounted && _activeView==name) _updateView(()=>_activeView='');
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
      final name=choice==4?await _roomListName(ctx,s):await _TvEditor.of(s).askFor(ctx,s,'刷新计划名称','输入名称');
      if (name==null || name.isEmpty || !ctx.mounted) return;
      if (name.characters.length>60) {notice(ctx,'名称最多 60 个字符');return;}
      if (choice==4) {
        if (work.views.containsKey(name) &&
            await _systemChoice(ctx,tv,'替换同名视图？',['取消','替换'])!=1) return;
        work.saveView(name,scope,expected:revision);
        if (mounted) _updateView(()=>_activeView=name);
      } else if (ctx.mounted) {
        await _newPlan(ctx,scope,name);
      }
    } catch (e) {
      if (ctx.mounted) notice(ctx,ClientWords.of(ctx,e is Failure?e.description:'刷新操作未完成'));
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
                if (mounted) _updateView((){});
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
                  onPressed:()=>Navigator.pop(ctx),child:const AstraText('返回'))),
            ]))));
    }));
  }
}

Future<String?> _roomListName(BuildContext context,Services s,{String initial=''}) async {
  final title=initial.isEmpty?'保存房间列表':'重命名房间列表';
  if (s.televisionLayout) {
    var value=initial;
    while (context.mounted) {
      final draft=await _TvEditor.of(s).askFor(context,s,title,'列表名称',initial:value,limit:60);
      if(!context.mounted || draft==null) return null;
      value=draft.trim();
      if (value.isNotEmpty && value.characters.length<=60) return value;
      if (await _systemChoice(context,true,'请输入 1 至 60 字的列表名称',['取消','重新填写'],selected:1)!=1) break;
    }
    return null;
  }
  return showDialog<String>(context:context,builder:(ctx) {
    var raw=initial;
    return StatefulBuilder(builder:(ctx,draw) {
      final value=raw.trim();
      void save(){if (value.isNotEmpty) Navigator.pop(ctx,value);}
      return AlertDialog(title:Text(title),scrollable:true,content:TextFormField(
        initialValue:initial,autofocus:true,maxLength:60,
        decoration:const InputDecoration(labelText:'列表名称',floatingLabelBehavior:FloatingLabelBehavior.always,
          hintText:'输入名称'),onChanged:(text)=>draw(()=>raw=text),onFieldSubmitted:(_)=>save()),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:value.isEmpty?null:save,child:const AstraText('保存')),
        ]);
    });
  });
}
