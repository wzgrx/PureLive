part of 'follow_work.dart';

/// Local refresh plans. Epoch timestamps survive timezone changes. A paused
/// countdown remembers its length, whereas a clock alarm retains its date.
final class RefreshPlan {
  const RefreshPlan(this.id,this.name,this.scope,this.at,{this.minutes=0,this.seconds=0,
    this.paused=false,this.revision=0,this.result='',this.ticket=0,this.until=0,
    this.updated=0,this.kept=0});
  final int id,minutes,seconds,revision,ticket,until,updated,kept;
  final String name,result;
  final FollowScope scope;
  final DateTime? at;
  final bool paused;
  bool get claimed=>ticket>0;
  bool get enabled=>!paused && at!=null && !scope.missingTag;
  bool get repeat=>minutes>0;

  Json toJson()=>{'id':id,'name':name,'scope':scope.toJson(),'at':at?.millisecondsSinceEpoch,
    'minutes':minutes,'seconds':seconds,'paused':paused,'revision':revision,'result':result,
    if (updated+kept>0) ...{'updated':updated,'kept':kept},
    if (claimed) ...{'ticket':ticket,'until':until}};

  static RefreshPlan? parse(Json value) {
    final scope=FollowScope.from(value['scope']);
    final stamp=value['at'];
    final id=value['id'],name=value['name'];
    final minutes=value['minutes'] as int? ?? 0,seconds=value['seconds'] as int? ?? 0;
    final ticket=value['ticket'] as int? ?? 0,until=value['until'] as int? ?? 0;
    if (scope==null || scope.disabled || id is! int || id<=0 || name is! String || name.trim().isEmpty ||
        minutes!=0 && (minutes<5 || minutes>10080 || seconds!=0) ||
        seconds<0 || seconds>604800 || stamp!=null && stamp is! int ||
        ticket<0 || ticket!=0 && until<=0) return null;
    final result=value['result'] as String? ?? '';
    final interrupted=ticket==0 && result=='等待刷新';
    return RefreshPlan(id,name,scope,stamp is int?DateTime.fromMillisecondsSinceEpoch(stamp):null,
      minutes:minutes,seconds:seconds,paused:scope.missingTag || interrupted || value['paused']==true,
      revision:value['revision'] as int? ?? 0,result:interrupted?'上次刷新中断':result,
      updated:value['updated'] as int? ?? 0,kept:value['kept'] as int? ?? 0,
      ticket:ticket,until:until);
  }

  RefreshPlan reserve(int token,int deadline)=>RefreshPlan(id,name,scope,at,
    minutes:minutes,seconds:seconds,revision:revision,ticket:token,until:deadline,result:result,
    updated:updated,kept:kept);

  RefreshPlan finish(DateTime now,String summary,{bool interrupt=false,int changed=0,int retained=0})=>
    RefreshPlan(id,name,scope,repeat && !interrupt?now.add(Duration(minutes:minutes)):at,
        minutes:minutes,seconds:seconds,revision:revision,result:summary,paused:interrupt || !repeat,
        updated:changed,kept:retained);

  RefreshPlan retag(FollowScope next)=>RefreshPlan(id,name,next,at,
    minutes:minutes,seconds:seconds,revision:revision+1,
    paused:paused || next.missingTag || claimed,
    result:next.missingTag?'已暂停，原标签已删除':claimed?'上次刷新中断':result);
}

final class _RefreshPass {
  _RefreshPass(this.plan,this.keys);
  final RefreshPlan plan;
  final Set<RoomId> keys;
  int updated=0,failed=0;
  String get summary=>keys.isEmpty?'无匹配房间':
      updated+failed==0?'未执行刷新':'已完成';
}

/// The raw snapshot participates in the same SQLite transaction as its
/// revision. A losing window never dispatches an uncommitted occurrence.
final class _RefreshBook {
  _RefreshBook(this.store) { reload(); }
  final Library store;
  static const key='follow.refresh.jobs.v1',generation='follow.refresh.generation';
  static const lease=Duration(minutes:2);
  static const conflict=Failure(Problem.cancelled,'刷新计划已更新，请重新打开');
  final views=<String,FollowScope>{};
  final plans=<RefreshPlan>[];
  Object? _before,_generation;
  int viewRevision=0;
  bool _valid=true;
  int get next=>(_generation as int? ?? 0)+1;

  void reload() {
    final marker=store.preference(generation);
    final raw=store.preference(key);
    _before=raw;
    _generation=marker;
    _valid=marker==null || marker is int && marker>=0;
    views.clear();
    plans.clear();
    viewRevision=0;
    if (raw==null) return;
    if (raw is! Json || raw['views'] is! Json || raw['plans'] is! List) {
      _valid=false;
      return;
    }
    final names=raw['views'] as Json,items=raw['plans'] as List;
    if (names.length>100 || items.length>100) _valid=false;
    final rev=raw['viewRevision'];
    if (rev is int && rev>=0) viewRevision=rev;
    final seen=<int>{};
    for (final entry in names.entries.take(100)) {
      try {
        final scope=FollowScope.from(entry.value);
        if (scope==null || entry.key.trim().isEmpty) { _valid=false;continue; }
        views[entry.key]=scope;
      } on Object { _valid=false; }
    }
    for (final value in items.take(100)) {
      try {
        final item=value is Json?RefreshPlan.parse(value):null;
        if (item==null || !seen.add(item.id)) { _valid=false;continue; }
        plans.add(item);
      } on Object { _valid=false; }
    }
  }

  bool sync() {
    if (store.preference(generation)==_generation) return false;
    reload();
    return true;
  }

  Json changes(Map<String,FollowScope> filters,List<RefreshPlan> jobs,{bool editViews=false}) {
    if (!_valid) throw const Failure(Problem.malformed,'刷新计划读取失败，已保留原记录');
    return {generation:next,key:{
      'viewRevision':editViews?next:viewRevision,
      'views':{for(final e in filters.entries)e.key:e.value.toJson()},
      'plans':[for(final job in jobs)job.toJson()],
    }};
  }

  void accept(Json data,Map<String,FollowScope> filters,List<RefreshPlan> jobs) {
    _before=data[key];
    _generation=data[generation];
    viewRevision=(_before as Json)['viewRevision'] as int;
    if (!identical(filters,views)) views..clear()..addAll(filters);
    if (!identical(jobs,plans)) plans..clear()..addAll(jobs);
  }

  bool replace(List<RefreshPlan> jobs,{Map<String,FollowScope>? filters}) {
    final updated=filters??views;
    final data=changes(updated,jobs,editViews:filters!=null);
    if (!replacePreferenceGroup(store,{generation:_generation,key:_before},data)) {
      reload();
      return false;
    }
    accept(data,updated,jobs);
    return true;
  }

  RefreshPlan? match(int id)=>plans.where((job)=>job.id==id).firstOrNull;
  bool owns(int id,int token,int now) {
    final job=match(id);
    return job!=null && job.enabled && job.ticket==token && token>0 && job.until>now;
  }
}
