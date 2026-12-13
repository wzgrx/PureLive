import 'dart:async';
import 'package:astra_contracts/astra_contracts.dart';
import 'follows.dart';

/// A named filter can track tag membership dynamically. Explicit room
/// selections (including a snapshot of the current page) stay fixed.
final class FollowScope {
  const FollowScope({this.keys=const {},this.tags=const {},this.query='',this.platform='',this.every=false,this.missingTag=false});
  final Set<String> keys,tags;
  final String query,platform;
  final bool every,missingTag;
  bool get valid=>missingTag || every || keys.isNotEmpty || tags.isNotEmpty || query.isNotEmpty || platform.isNotEmpty;
  Json toJson()=>{'keys':keys.toList(),'tags':tags.toList(),'query':query,'site':platform,'all':every,if(missingTag) 'missingTag':true};
  static FollowScope? from(Object? raw) {
    if (raw is! Json) return null;
    Set<String> strings(String key)=>raw[key] is List
        ?(raw[key] as List).whereType<String>().where((s)=>s.isNotEmpty).toSet():{};
    final scope=FollowScope(keys:strings('keys'),tags:strings('tags'),
        query:raw['query'] as String? ?? '',platform:raw['site'] as String? ?? '',every:raw['all']==true,missingTag:raw['missingTag']==true);
    return scope.valid?scope:null;
  }

  Set<RoomId> resolve(Library store) {
    if(missingTag) return <RoomId>{};
    final all=store.favorites;
    if (every) return all.map((r)=>r.id).toSet();
    if (!valid) return {};
    final meta=(query.isNotEmpty || tags.isNotEmpty) && store is FollowNotes?
        (store as FollowNotes).loadFollowNotes():null;
    final needle=query.toLowerCase();
    final picked=<RoomId>{};
    for (final room in all) {
      final key=room.id.key;
      if (keys.isNotEmpty && !keys.contains(key) || platform.isNotEmpty && room.id.source!=platform) continue;
      final labels=meta?.labels[key]??const <String>[];
      if (tags.isNotEmpty && !labels.any(tags.contains)) continue;
      if (needle.isNotEmpty && ![room.title,room.name,key,...labels,meta?.notes[key]??'']
          .any((term)=>term.toLowerCase().contains(needle))) continue;
      picked.add(room.id);
    }
    return picked;
  }
}

final class RefreshPlan {
  const RefreshPlan(this.id,this.name,this.scope,this.at,{this.minutes=0,this.result=''});
  final int id,minutes;
  final String name,result;
  final FollowScope scope;
  final DateTime? at;
  Json toJson()=>{'id':id,'name':name,'scope':scope.toJson(),'at':at?.millisecondsSinceEpoch,
      'minutes':minutes,'result':result};
}

final class FollowWork {
  FollowWork(this.store,this.refresh,{required this.change,required this.observed,required this.message}) {
    final data=store.preference(_dataKey);
    if (data is Json) {
      final filters=data['views'];
      if (filters is Map) {
        for(final entry in filters.entries.take(100)) {
          try {
            final scope=FollowScope.from(entry.value);
            if (scope!=null) views[entry.key as String]=scope;
          } catch (_) {continue;}
        }
      }
      final jobs=data['plans'];
      if (jobs is List) {
        for(final value in jobs.whereType<Json>().take(100)) {
          try {
            final scope=FollowScope.from(value['scope']);
            final stamp=value['at'];
            final repeat=value['minutes'] as int? ?? 0;
            if (scope==null || repeat!=0 && (repeat<5 || repeat>10080)) continue;
            plans.add(RefreshPlan(value['id'] as int,value['name'] as String,scope,
                stamp is int?DateTime.fromMillisecondsSinceEpoch(stamp):null,
                minutes:repeat,result:value['result']=='等待刷新'?'上次刷新中断':value['result'] as String? ?? ''));
          } catch (_) {continue;}
        }
      }
    }
  }
  final Library store;
  final FollowRefresh refresh;
  final void Function() change;
  final void Function(Room) Function(bool quiet) observed;
  final void Function(String) message;
  static const _dataKey='follow.refresh.jobs.v1';
  final views=<String,FollowScope>{};
  final plans=<RefreshPlan>[];
  Timer? _timer;
  DateTime? _automatic,_left;
  bool _started=false,_front=false,_closed=false;
  bool running=false;
  bool _all=false,_visible=false;
  final pending=<RoomId>{};
  final _jobs=<int>{};
  Future<void>? _flight;
  void _save()=>store.setPreference(_dataKey,{
    'views':{for(final e in views.entries)e.key:e.value.toJson()},
    'plans':[for(final job in plans)job.toJson()],
  });

  /// Renaming a label updates every saved filter. Removing the last
  /// inclusive label leaves an empty filter instead of widening it to all.
  void commitLabel({required String? before,required String? after,
      required Map<String,String> directory,Set<String> add=const {},Set<String> remove=const {}}) {
    final db=store;
    if(db is! TagLibrary) throw const Failure(Problem.unsupported,'此存储不支持管理标签');
    if(directory.length>10000) throw const Failure(Problem.unavailable,'标签数量已达上限');
    final settings=<String,Object?>{TagDirectory.key:TagDirectory.encode(directory)};
    final nextViews={...views};
    final nextPlans=[...plans];
    if(before!=null && before!=after) {
      List<String> remap(Iterable<String> labels)=>[
        for(final label in labels) if(label!=before) label else if(after!=null) after,
      ];
      FollowScope rewrite(FollowScope old) {
        if(!old.tags.contains(before)) return old;
        final tags=remap(old.tags).toSet();
        return FollowScope(keys:old.keys,tags:tags,query:old.query,platform:old.platform,
            every:old.every,missingTag:tags.isEmpty);
      }
      nextViews.updateAll((_,scope)=>rewrite(scope));
      for(final (i,job) in plans.indexed) {
        final scope=rewrite(job.scope);
        if(identical(scope,job.scope)) continue;
        nextPlans[i]=RefreshPlan(job.id,job.name,scope,scope.missingTag?null:job.at,
            minutes:job.minutes,result:scope.missingTag?'已暂停，原标签已删除':job.result);
      }
      settings[_dataKey]={
        'views':{for(final e in nextViews.entries)e.key:e.value.toJson()},
        'plans':[for(final job in nextPlans)job.toJson()],
      };
      final alerts=db.preference('liveAlertTagIds');
      if(alerts is List && alerts.contains(before)) {
        final updated=remap(alerts.whereType<String>());
        settings['liveAlertTagIds']=updated;
        final ids=db.preference('liveAlertRoomKeys');
        if(updated.isEmpty && (ids is! List || ids.isEmpty)) settings['liveAlertEnabled']=false;
      }
      final playback=db.preference('roomLiveOpenPolicy');
      if(playback is Json && playback['priorityTag']==before) {
        settings['roomLiveOpenPolicy']={...playback,'priorityTag':after??''};
      }
      final rules=db.preference('watchAgenda');
      if(rules is List) {
        final kept=<Object?>[];
        for(final rule in rules) {
          if(rule is Json && rule['kind']=='tag' && rule['tagName']==before) {
            if(after!=null) kept.add({...rule,'tagName':after});
          } else {
            kept.add(rule);
          }
        }
        settings['watchAgenda']=kept;
        if(!kept.whereType<Json>().any((rule)=>rule['kind']=='tag')) settings['watchTagClaims']=<String,Object?>{};
      }
      final order=RoomOrdering.read(db);
      Json update(SwitchRanking ranking)=>{...ranking.encode(),'tagIds':remap(ranking.labels)};
      settings[RoomOrdering.key]={
        ...order.encode(),'primary':update(order.primary),'secondary':update(order.secondary),
        if(order.special==before) 'specialTagId':after??'特别关注',
      };
    }
    (db as TagLibrary).commitTag(previous:before,next:after,settings:settings,add:add,remove:remove);
    views..clear()..addAll(nextViews);
    plans..clear()..addAll(nextPlans);
    _arm();
    change();
  }

  void saveView(String name,FollowScope scope) {
    if (views.length>=100 && !views.containsKey(name)) throw const Failure(Problem.unavailable,'最多保留 100 个视图');
    if (!scope.valid) throw const Failure(Problem.malformed,'请选择至少一个房间或标签');
    views[name]=scope;
    _save();
  }
  void removeView(String name){ views.remove(name); _save(); }
  void schedule(String name,FollowScope scope,DateTime instant,int interval) {
    if (plans.length>=100) throw const Failure(Problem.unavailable,'最多保留 100 个计划');
    if (!scope.valid || interval!=0 && (interval<5 || interval>10080)) {
      throw const Failure(Problem.malformed,'请检查刷新范围和时间');
    }
    plans.add(RefreshPlan(DateTime.now().microsecondsSinceEpoch,name,scope,instant,minutes:interval));
    _save();
    _arm();
  }
  void removePlan(int id) {
    plans.removeWhere((job)=>job.id==id);
    _jobs.remove(id);
    _save();
    _arm();
  }

  void configure() {
    _automatic=store.preference('autoRefreshFavorite')==true ?
        DateTime.now().add(Duration(minutes:preferenceRules['autoRefreshInterval']!
          .normalize(store.preference('autoRefreshInterval')) as int)):null;
    _arm();
  }
  void foreground(bool active) {
    if (_closed || _front==active) return;
    _front=active;
    if (!active) {
      _left=DateTime.now();
      _timer?.cancel();
      return;
    }
    final initial=!_started;
    if (initial) {
      _started=true;
      configure();
    }
    if ((initial && store.preference('refreshFavoriteOnStart')!=false) ||
        (!initial && store.preference('refreshFavoriteOnResume')!=false &&
         _left!=null && DateTime.now().difference(_left!)>=const Duration(seconds:30))) {
      _all=true;
    }
    _tick();
  }
  void _arm() {
    _timer?.cancel();
    if (!_front || _closed) return;
    final dates=[if (_automatic!=null) _automatic!,for(final job in plans) if(job.at!=null) job.at!]..sort();
    if (dates.isEmpty) return;
    final delay=dates.first.difference(DateTime.now());
    _timer=Timer(delay>const Duration(minutes:1)?const Duration(minutes:1):
        delay.isNegative?Duration.zero:delay,_tick);
  }
  void _tick() {
    if (!_front || _closed) return;
    final now=DateTime.now();
    if (_automatic!=null && !now.isBefore(_automatic!)) {
      _all=true;
      configure();
    }
    var dirty=false;
    for(int i=0;i<plans.length;i++) {
      final job=plans[i];
      final at=job.at;
      if (at==null || now.isBefore(at)) continue;
      DateTime? next;
      if (job.minutes>0) {
        final periods=now.difference(at).inMinutes~/job.minutes+1;
        next=at.add(Duration(minutes:periods*job.minutes));
      }
      final keys=job.scope.resolve(store);
      if (keys.isNotEmpty) {
        pending.addAll(keys);
        _jobs.add(job.id);
      }
      plans[i]=RefreshPlan(job.id,job.name,job.scope,next,minutes:job.minutes,
          result:keys.isEmpty?'无匹配房间':'等待刷新');
      dirty=true;
    }
    if(dirty) _save();
    if (_all || pending.isNotEmpty) unawaited(_enqueue());
    _arm();
  }

  Future<void> request({Set<RoomId>? only,bool visible=true}) {
    if (_closed) return Future.value();
    if (only==null) {
      _all=true;
    } else if (only.isEmpty) {
      if (visible) message('所选范围没有可刷新的房间');
      return Future.value();
    } else {
      pending.addAll(only);
    }
    _visible=_visible || visible;
    return _enqueue();
  }
  Future<void> _enqueue() => _flight??=_run().whenComplete((){
    _flight=null;
    if (!_closed && (_all || pending.isNotEmpty)) unawaited(_enqueue());
  });
  Future<void> _run() async {
    running=true;
    try {
      while (!_closed && (_all || pending.isNotEmpty)) {
        final filter=_all?null:Set<RoomId>.of(pending);
        final interactive=_visible;
        final jobs=_jobs.toSet();
        _jobs.clear();
        _visible=false;
        _all=false;
        pending.clear();
        String status='刷新失败';
        try {
          final result=await refresh.run(only:filter,changed:change,observed:observed(interactive));
          status=result.pending==0?'已更新 '+result.updated.toString()+' 个房间':
              '更新 '+result.updated.toString()+' 个，保留 '+result.pending.toString()+' 个原状态';
        } catch (_) {
          status='刷新未完成，已保留未确认的状态';
        }
        if (_closed) break;
        if (jobs.isNotEmpty) {
          for(int i=0;i<plans.length;i++) {
            final j=plans[i];
            if (jobs.contains(j.id)) plans[i]=RefreshPlan(j.id,j.name,j.scope,j.at,
              minutes:j.minutes,result:'本轮'+status);
          }
          _save();
        }
        change();
        if (interactive) message(status);
      }
    } finally {
      running=false;
    }
  }
  void dispose(){
    _closed=true;
    _timer?.cancel();
    refresh.cancel();
  }
}
