import 'dart:async';
import 'package:astra_contracts/astra_contracts.dart';
import 'follows.dart';
import 'live_alerts.dart';

part 'refresh_plans.dart';

/// A named filter can track tag membership dynamically. Explicit room
/// selections (including a snapshot of the current page) stay fixed.
final class FollowScope {
  const FollowScope({this.keys=const {},this.tags=const {},this.query='',this.platform='',this.every=false,this.missingTag=false,this.disabled=false});
  final Set<String> keys,tags;
  final String query,platform;
  final bool every,missingTag,disabled;
  FollowScope withDisabled(bool value)=>FollowScope(keys:keys,tags:tags,query:query,
      platform:platform,every:every,missingTag:missingTag,disabled:value);
  bool get valid=>missingTag || every || keys.isNotEmpty || tags.isNotEmpty || query.isNotEmpty || platform.isNotEmpty;
  Json toJson()=>{'keys':keys.toList(),'tags':tags.toList(),'query':query,'site':platform,'all':every,if(missingTag) 'missingTag':true,if(disabled) 'disabled':true};
  static FollowScope? from(Object? raw) {
    if (raw is! Json || raw['all'] is! bool ||
        raw['query'] is! String || raw['site'] is! String ||
        raw.containsKey('missingTag') && raw['missingTag'] is! bool ||
        raw.containsKey('disabled') && raw['disabled'] is! bool) return null;
    for (final field in ['keys','tags']) {
      final list=raw[field];
      if (list is! List || list.any((x)=>x is! String || x.trim().isEmpty)) return null;
    }
    Set<String> strings(String key)=>raw[key] is List
        ?(raw[key] as List).whereType<String>().where((s)=>s.isNotEmpty).toSet():{};
    final scope=FollowScope(keys:strings('keys'),tags:strings('tags'),
        query:raw['query'] as String? ?? '',platform:raw['site'] as String? ?? '',every:raw['all']==true,missingTag:raw['missingTag']==true,
        disabled:raw['disabled']==true);
    if (scope.every && (scope.missingTag || scope.keys.isNotEmpty || scope.tags.isNotEmpty ||
        scope.query.isNotEmpty || scope.platform.isNotEmpty)) return null;
    return scope.valid?scope:null;
  }

  Set<RoomId> resolve(Library store) {
    if(missingTag || disabled) return <RoomId>{};
    final all=keys.isNotEmpty && store is FollowSubset?
        (store as FollowSubset).selectedFollows(keys):store.favorites;
    final meta=(query.isNotEmpty || tags.isNotEmpty) && store is FollowNotes?
        (store as FollowNotes).loadFollowNotes():null;
    return resolveFrom(all,meta);
  }

  /// An open follow tab already owns both reads. Do not reread SQLite
  /// halfway through a filter or build a second collection of rooms.
  Set<RoomId> resolveFrom(Iterable<Room> all,RoomNotes? meta) {
    if (missingTag || disabled || !valid) return <RoomId>{};
    if (every) return all.map((r)=>r.id).toSet();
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

final class FollowWork {
  FollowWork(this.store,this.refresh,{required this.change,required this.observed,required this.message,this.alerts,this.describeCounts,this.progress})
      :_book=_RefreshBook(store);
  final _RefreshBook _book;
  final Library store;
  final FollowRefresh refresh;
  final void Function() change;
  final void Function(int completed,int total)? progress;
  static const automaticKey='allowAutomaticFullRefresh';
  static bool automaticAllowed(Library store) {
    // Preserve the old first-launch policy when the user has never touched
    // refresh controls. An explicitly disabled periodic option in an older
    // profile starts with background full scans off, without deleting rules.
    final value=store.preference(automaticKey);
    return value is bool?value:store.preference('autoRefreshFavorite')!=false;
  }

  String? _queuedTrigger,_activeTrigger;
  bool _wholeInProgress=false,_automaticOnly=false;
  bool _permits(String key)=>automaticAllowed(store) &&
      (key=='autoRefreshFavorite'?store.preference(key)==true:store.preference(key)!=false);

  void _scheduleAll(String key) {
    // A long TV pass can span several timer intervals. Do not schedule an
    // immediate second scan on each tick or each repeated tab activation.
    if (_closed || !_front || _wholeInProgress || _all ||
        _currentPage!=null || _nextPage!=null || !_permits(key)) return;
    _queuedTrigger=key;
  }

  void reselect() {
    _scheduleAll('refreshFavoriteOnReselect');
    if (_queuedTrigger!=null) unawaited(_enqueue());
  }

  void _retireAutomatic() {
    _queuedTrigger=null;
    if (_activeTrigger==null) return;
    _activeTrigger=null;
    _wholeInProgress=false;
    // A mixed run still owns explicit subsets, alerts or scheduled work.
    // Its wanted callback will drop only the other rooms.
    if (_automaticOnly) refresh.cancel();
    progress?.call(0,0);
  }
  final void Function(Room,DateTime) Function(bool quiet) observed;
  final void Function(String) message;
  final String Function(int updated,int kept)? describeCounts;
  Map<String,FollowScope> get views=>_book.views;
  List<RefreshPlan> get plans=>_book.plans;
  Timer? _timer;
  DateTime? _automatic,_left,_alertAt;
  final AlertScopeEvents? alerts;
  static const _alertInterval=Duration(minutes:15);
  final _silent=<RoomId>{};
  bool _silentAll=false,_checkAlerts=false;
  bool get _pendingWork=>_all || _queuedTrigger!=null || _nextPage!=null || pending.isNotEmpty || _checkAlerts || _jobs.isNotEmpty;

  void configureAlerts() {
    if (_closed) return;
    final enabled=alerts?.selected.isNotEmpty==true &&
        store.preference('liveAlertEnabled')==true && _automatic==null;
    if (enabled) {
      _alertAt??=DateTime.now().add(_alertInterval);
    } else {
      _alertAt=null;
      _checkAlerts=false;
    }
    _arm();
  }
  bool _started=false,_front=false,_closed=false;
  bool running=false;
  bool _all=false,_visible=false;
  final pending=<RoomId>{};
  // The viewport is replaceable. Explicitly chosen rooms stay in pending
  // even when the user moves to another page during a network request.
  Set<RoomId>? _nextPage,_currentPage;
  bool _pageOnly=false;

  void _retirePage() {
    _nextPage=null;
    if (_currentPage==null) return;
    _currentPage=null;
    if (_pageOnly) refresh.cancel();
    progress?.call(0,0);
  }

  Future<void> requestPage(Set<RoomId> rooms) {
    if (_closed || !_front) return Future.value();
    _retirePage();
    if (rooms.isEmpty) return Future.value();
    _retireAutomatic();
    _nextPage=Set<RoomId>.of(rooms);
    return _enqueue();
  }
  final _jobs=<int,int>{},_owned=<int,int>{};
  Future<void>? _flight;

  /// Renaming a label updates every saved filter. Removing the last
  /// inclusive label leaves an empty filter instead of widening it to all.
  void commitLabel({required String? before,required String? after,
      required Map<String,String> directory,Set<String> add=const {},Set<String> remove=const {}}) {
    final db=store;
    if(db is! TagLibrary) throw const Failure(Problem.unsupported,'此存储不支持管理标签');
    if(directory.length>10000) throw const Failure(Problem.unavailable,'标签数量已达上限');
    final settings=<String,Object?>{TagDirectory.key:TagDirectory.encode(directory)};
    _book.sync();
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
            every:old.every,missingTag:tags.isEmpty,disabled:old.disabled);
      }
      nextViews.updateAll((_,scope)=>rewrite(scope));
      for(final (i,job) in plans.indexed) {
        final scope=rewrite(job.scope);
        if(identical(scope,job.scope)) continue;
        nextPlans[i]=job.retag(scope);
      }
      settings.addAll(_book.changes(nextViews,nextPlans,editViews:true));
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
      final generation=db.preference('watchAgendaGeneration');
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
        settings['watchAgendaGeneration']=generation is int && generation>=0?generation+1:1;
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
    if (settings.containsKey(_RefreshBook.key)) _book.accept(settings,nextViews,nextPlans);
    _arm();
    change();
  }

  int get viewRevision=>_book.viewRevision;
  void synchronize() {
    if (!_closed && _book.sync()) {
      _arm();
      change();
    }
  }

  void checkView(int expected) {
    synchronize();
    if (_closed || expected!=viewRevision) throw _RefreshBook.conflict;
  }

  void _commit(List<RefreshPlan> jobs,{Map<String,FollowScope>? filters}) {
    if (_closed || !_book.replace(jobs,filters:filters)) throw _RefreshBook.conflict;
    _arm();
    change();
  }

  void saveView(String name,FollowScope scope,{required int expected}) {
    checkView(expected);
    if (views.length>=100 && !views.containsKey(name)) throw const Failure(Problem.unavailable,'最多保留 100 个视图');
    if (!scope.valid || scope.missingTag) throw const Failure(Problem.malformed,'请选择至少一个房间或标签');
    _commit(plans,filters:{...views,name:scope});
  }
  void renameView(String previous,String input,{required int expected}) {
    checkView(expected);
    final name=input.trim();
    if (name==previous) return;
    if (!views.containsKey(previous) || name.isEmpty || name.contains('\u0000') || views.containsKey(name)) {
      throw const Failure(Problem.malformed,'名称已存在或原列表已变化');
    }
    _commit(plans,filters:{for(final e in views.entries)(e.key==previous?name:e.key):e.value});
  }
  void removeView(String name,{required int expected}) {
    checkView(expected);
    _commit(plans,filters:{...views}..remove(name));
  }

  RefreshPlan checked(RefreshPlan original) {
    synchronize();
    final job=_book.match(original.id);
    if (_closed || job==null || job.revision!=original.revision || job.ticket!=original.ticket ||
        job.at!=original.at || job.paused!=original.paused) throw _RefreshBook.conflict;
    return job;
  }

  void schedule(String name,FollowScope scope,DateTime instant,int interval,
      {int seconds=0,RefreshPlan? editing,int? view}) {
    synchronize();
    if (view!=null) checkView(view);
    if (editing!=null) checked(editing);
    if (editing==null && plans.length>=100) throw const Failure(Problem.unavailable,'最多保留 100 个计划');
    if (!scope.valid || scope.disabled || scope.missingTag || name.trim().isEmpty ||
        interval!=0 && (interval<5 || interval>10080 || seconds!=0) ||
        seconds<0 || seconds>604800 || !instant.isAfter(DateTime.now())) {
      throw const Failure(Problem.malformed,'请检查刷新范围和时间');
    }
    var id=editing?.id??DateTime.now().microsecondsSinceEpoch;
    while (editing==null && _book.match(id)!=null) {id++;}
    final next=RefreshPlan(id,name.trim(),scope,instant,minutes:interval,seconds:seconds,
        revision:_book.next);
    _commit([for (final job in plans) if (job.id!=id) job else next,if (editing==null) next]);
  }

  void revisePlan(RefreshPlan original,String name,FollowScope scope) {
    final job=checked(original);
    if (!scope.valid || scope.disabled || scope.missingTag || name.trim().isEmpty) {
      throw const Failure(Problem.malformed,'请检查刷新范围和时间');
    }
    final pause=job.paused || job.claimed || job.at?.isAfter(DateTime.now())!=true;
    _commit([for (final row in plans) if (row.id!=job.id) row else
      RefreshPlan(job.id,name,scope,job.at,minutes:job.minutes,seconds:job.seconds,
        revision:_book.next,paused:pause,result:pause?'已暂停':'')]);
  }

  void setPlanEnabled(RefreshPlan original,bool enabled) {
    final job=checked(original);
    if (job.enabled==enabled) return;
    final now=DateTime.now();
    var at=job.at;
    if (enabled) {
      if (job.scope.missingTag) throw const Failure(Problem.cancelled,'已暂停，原标签已删除');
      if (job.repeat) {
        at=now.add(Duration(minutes:job.minutes));
      } else if (job.seconds>0) {
        at=now.add(Duration(seconds:job.seconds));
      } else if (at==null || !at.isAfter(now)) {
        throw const Failure(Problem.malformed,'请选择将来的时间');
      }
    }
    _commit([for (final row in plans) if (row.id!=job.id) row else
      RefreshPlan(job.id,job.name,job.scope,at,minutes:job.minutes,seconds:job.seconds,
        revision:_book.next,paused:!enabled,result:enabled?'':'已暂停')]);
  }

  void removePlan(RefreshPlan original) {
    final job=checked(original);
    _commit([for (final row in plans) if (row.id!=job.id) row]);
  }

  /// CAS before enqueuing. Two windows can see the same due time but only
  /// the one that actually committed this claim is allowed to use it.
  void _claim(DateTime now,{required bool returning}) {
    final external=_book.sync();
    if (!_book._valid) return;
    final ms=now.millisecondsSinceEpoch;
    final deadline=ms+_RefreshBook.lease.inMilliseconds;
    final jobs=plans.toList();
    final claims=<int,int>{};
    var dirty=false;
    for (final (i,job) in jobs.indexed) {
      if (!job.enabled) continue;
      if (job.claimed) {
        if (job.until<=ms) {
          jobs[i]=job.finish(now,'上次刷新中断',interrupt:true);
        } else if (_owned[job.id]==job.ticket && job.until-ms<=90000 && _front) {
          jobs[i]=job.reserve(job.ticket,deadline);
        } else {
          continue;
        }
      } else {
        if (job.at!.isAfter(now)) continue;
        if (returning && job.at!.isBefore(now)) {
          jobs[i]=job.finish(now,'已错过');
        } else {
          final ticket=_book.next;
          jobs[i]=job.reserve(ticket,deadline);
          claims[job.id]=ticket;
        }
      }
      dirty=true;
    }
    if (dirty && _book.replace(jobs)) {
      _jobs.addAll(claims);
      _owned.addAll(claims);
    }
    _owned.removeWhere((id,token)=>!_book.owns(id,token,ms));
    _jobs.removeWhere((id,token)=>_owned[id]!=token);
    if (external || dirty) change();
  }

  void _complete(Map<int,_RefreshPass> passes,{required bool failed}) {
    if (passes.isEmpty) return;
    for (var attempt=0;attempt<3;attempt++) {
      _book.sync();
      final now=DateTime.now();
      final jobs=plans.toList();
      var dirty=false;
      for (final (i,job) in jobs.indexed) {
        final pass=passes[job.id];
        if (pass==null || !_book.owns(job.id,pass.plan.ticket,now.millisecondsSinceEpoch)) continue;
        final interrupted=!_front && pass.updated+pass.failed<pass.keys.length;
        jobs[i]=job.finish(now,interrupted?'上次刷新中断':
            failed?'刷新未完成，已保留未确认的状态':pass.summary,interrupt:interrupted,
            changed:pass.updated,retained:pass.failed);
        dirty=true;
      }
      if (!dirty || _book.replace(jobs)) break;
    }
    _arm();
  }

  void configure() {
    final active=_activeTrigger,queued=_queuedTrigger;
    if (active!=null && !_permits(active)) _retireAutomatic();
    if (queued!=null && !_permits(queued)) _queuedTrigger=null;
    _automatic=_permits('autoRefreshFavorite') ?
        DateTime.now().add(Duration(minutes:preferenceRules['autoRefreshInterval']!
          .normalize(store.preference('autoRefreshInterval')) as int)):null;
    configureAlerts();
  }
  // Stop only this window's occurrences. Closing after another window
  // resumed or edited a plan must leave its new ownership untouched.
  void _releasePlans() {
    if (_owned.isEmpty) return;
    try {
      for (var attempt=0;attempt<3;attempt++) {
        _book.sync();
        final now=DateTime.now();
        final rows=plans.toList();
        var dirty=false;
        for (final (i,job) in rows.indexed) {
          if (!job.claimed || _owned[job.id]!=job.ticket) continue;
          rows[i]=job.finish(now,'上次刷新中断',interrupt:true);
          dirty=true;
        }
        if (!dirty || _book.replace(rows)) break;
      }
    } catch (_) {
      // Storage can close before the window. The lease then expires and
      // the next foreground pass marks the interruption without replay.
    } finally {
      _owned.clear();
      _jobs.clear();
    }
  }

  void foreground(bool active) {
    if (_closed || _front==active) return;
    _front=active;
    if (!active) {
      _left=DateTime.now();
      _retirePage();
      _releasePlans();
      _checkAlerts=false;
      _timer?.cancel();
      return;
    }
    final initial=!_started;
    if (initial) {
      _started=true;
      configure();
    }
    if (initial) {
      _scheduleAll('refreshFavoriteOnStart');
    } else if (_left!=null && DateTime.now().difference(_left!)>=const Duration(seconds:30)) {
      _scheduleAll('refreshFavoriteOnResume');
    }
    _tick(returning:true);
  }
  void _arm() {
    _timer?.cancel();
    if (!_front || _closed) return;
    final now=DateTime.now();
    // Read only the generation between edits, including when another
    // window has added the first plan since this window was opened.
    var wake=now.add(const Duration(minutes:1));
    void consider(DateTime? at) {
      if (at!=null && at.isBefore(wake)) wake=at;
    }
    consider(_automatic);
    consider(_alertAt);
    if (_book._valid) {
      for (final job in plans) {
        if (!job.enabled) continue;
        if (!job.claimed) {
          consider(job.at);
        } else {
          final mine=_owned[job.id]==job.ticket;
          consider(DateTime.fromMillisecondsSinceEpoch(job.until-(mine?90000:0)));
        }
      }
    }
    final delay=wake.difference(now);
    _timer=Timer(delay.isNegative?Duration.zero:delay,_tick);
  }
  void _tick({bool returning=false}) {
    if (!_front || _closed) return;
    final now=DateTime.now();
    if (_alertAt!=null && !now.isBefore(_alertAt!)) {
      _alertAt=now.add(_alertInterval);
      _checkAlerts=alerts?.selected.isNotEmpty==true && store.preference('liveAlertEnabled')==true;
    }
    if (_automatic!=null && !now.isBefore(_automatic!)) {
      if (!_visible && pending.isEmpty) _scheduleAll('autoRefreshFavorite');
      configure();
    }
    var retry=false;
    try {
      _claim(now,returning:returning);
    } catch (_) {
      retry=true;
    }
    if (_pendingWork) unawaited(_enqueue());
    if (retry) {
      _timer?.cancel();
      if (_front && !_closed) _timer=Timer(const Duration(seconds:15),_tick);
    } else {
      _arm();
    }
  }

  Future<void> request({Set<RoomId>? only,bool visible=true}) {
    if (_closed) return Future.value();
    if (only==null) {
      _queuedTrigger=null;
      _all=true;
    } else if (only.isEmpty) {
      if (visible) message('所选范围没有可刷新的房间');
      return Future.value();
    } else {
      // A page explicitly selected by the user must not wait behind a
      // half-hour, automatically started scan of the entire library.
      _retireAutomatic();
      pending.addAll(only);
    }
    if (visible) {
      if (only==null) { _silentAll=true; } else { _silent.addAll(only); }
    }
    _visible=_visible || visible;
    return _enqueue();
  }
  Future<void> _enqueue() => _flight??=_run().whenComplete((){
    _flight=null;
    if (!_closed && _pendingWork) unawaited(_enqueue());
  });
  static String summary(int updated,int pending)=>pending==0?'已更新 '+updated.toString()+' 个房间':
      '更新 '+updated.toString()+' 个，保留 '+pending.toString()+' 个原状态';

  Future<void> _run() async {
    running=true;
    try {
      while (!_closed && _pendingWork) {
        final scope=alerts;
        final trigger=_queuedTrigger;
        _queuedTrigger=null;
        _activeTrigger=!_all && trigger!=null && _front && _permits(trigger)?trigger:null;
        final regular=_all?null:Set<RoomId>.of(pending);
        final page=_all?null:_nextPage;
        _nextPage=null;
        _currentPage=page;
        final includedAutomatic=_activeTrigger!=null;
        _wholeInProgress=regular==null || includedAutomatic;
        final watched=_checkAlerts && _front?scope?.selected:null;
        _checkAlerts=false;
        final quietAll=_silentAll,quietKeys=Set<RoomId>.of(_silent);
        _silentAll=false;
        _silent.clear();
        final interactive=_visible;
        final jobs=Map<int,int>.of(_jobs);
        _jobs.clear();
        _visible=false;
        _all=false;
        pending.clear();
        String status='刷新失败';
        final passes=<int,_RefreshPass>{};
        var failed=true;
        try {
          if (jobs.isNotEmpty) _book.sync();
          final byRoom=<RoomId,List<_RefreshPass>>{};
          // Jobs due together must see the same follows and notes. Avoid
          // decoding a large library per plan, and keep the common manual
          // and page-only paths free of any extra full-library reads.
          final metadata=store;
          final due=<RefreshPlan>[];
          for (final entry in jobs.entries) {
            if (_book.owns(entry.key,entry.value,DateTime.now().millisecondsSinceEpoch)) {
              due.add(_book.match(entry.key)!);
            }
          }
          late final members=metadata is FollowSubset && due.every((job)=>job.scope.keys.isNotEmpty)
              ?(metadata as FollowSubset).selectedFollows({for (final job in due) ...job.scope.keys}).toList(growable:false)
              :metadata.favorites;
          late final notes=metadata is FollowNotes?(metadata as FollowNotes).loadFollowNotes():null;
          for (final job in due) {
            final selection=job.scope;
            final needsNotes=selection.tags.isNotEmpty || selection.query.isNotEmpty;
            final pass=_RefreshPass(job,selection.resolveFrom(members,needsNotes?notes:null));
            passes[job.id]=pass;
            for (final id in pass.keys) {
              (byRoom[id]??=[]).add(pass);
            }
          }
          final filter=_wholeInProgress?null:<RoomId>{...?regular,...?page,...?watched,...byRoom.keys};
          final independent=regular?.isEmpty==true && (watched==null || watched.isEmpty) && byRoom.isEmpty;
          _automaticOnly=includedAutomatic && independent;
          _pageOnly=page!=null && independent;
          final quiet=observed(true),normal=observed(false);
          final repaint=Stopwatch()..start();
          var livePresented=false;
          void report() {
            // Retired full scans drain their alert and plan subsets silently.
            // The skipped tail is not a completed full-library inspection.
            if (_closed || includedAutomatic && _activeTrigger==null ||
                page!=null && !identical(page,_currentPage)) return;
            final completed=refresh.completed,total=refresh.total;
            progress?.call(completed,total);
            // Keep focus and scroll stable. A 10k-room scan should only
            // repaint the small progress row between list snapshots.
            if (progress==null || completed==0 || total<=200 ||
                !livePresented && refresh.hasLive ||
                repaint.elapsed>=Duration(seconds:total>=2000?20:3)) {
              livePresented=refresh.hasLive;
              repaint.reset();
              change();
            }
          }
          // Opening a snapshot may consult the predicate thousands of times
          // synchronously. Read the lease generation once per event turn and
          // recheck the ticket and expiry for each individual room.
          var bookRead=false,permissionsRead=false;
          final result=await refresh.run(only:filter,changed:report,
            wanted:(id) {
              // Another window can disable a running automatic pass. Check
              // before dispatch and again after an await, once per sync slice.
              final active=_activeTrigger;
              if (active!=null && !permissionsRead) {
                permissionsRead=true;
                scheduleMicrotask(()=>permissionsRead=false);
                if (!_permits(active)) _retireAutomatic();
              }
              if (regular==null || regular.contains(id) || _activeTrigger!=null) return true;
              if (!_front) return false;
              if (page!=null && identical(page,_currentPage) && page.contains(id)) return true;
              if (watched!=null && _alertAt!=null && watched.contains(id) &&
                  scope!=null && scope.selected.contains(id)) return true;
              final scheduled=byRoom[id];
              if (scheduled==null) return false;
              if(!bookRead) {
                _book.sync();
                bookRead=true;
                scheduleMicrotask(()=>bookRead=false);
              }
              final now=DateTime.now().millisecondsSinceEpoch;
              return scheduled.any((item)=>_owned[item.plan.id]==item.plan.ticket &&
                  _book.owns(item.plan.id,item.plan.ticket,now));
            },
            // The one physical read can serve several overlapping plans.
            // A plan's counters include only rooms in that specific scope.
            settled:(id,success) {
              final jobs=byRoom[id];
              if (jobs==null) return;
              for (final item in jobs) {
                if (success) {item.updated++;} else {item.failed++;}
              }
            },
            sample:(room,requested) {
              final muted=quietAll || quietKeys.contains(room.id);
              (muted?quiet:normal)(room,requested);
            });
          status=(describeCounts??summary)(result.updated,result.pending);
          failed=false;
        } catch (_) {
          status='刷新未完成，已保留未确认的状态';
        }
        _wholeInProgress=false;
        _automaticOnly=false;
        _currentPage=null;
        _pageOnly=false;
        _activeTrigger=null;
        // A foreground loss revokes this pass even if storage was already
        // closing. Never renew or complete a ticket that has been released.
        passes.removeWhere((id,pass)=>_owned[id]!=pass.plan.ticket);
        for (final entry in jobs.entries) {
          if (_owned[entry.key]==entry.value) _owned.remove(entry.key);
        }
        if (_closed) break;
        try {
          _complete(passes,failed:failed);
        } catch (_) {
          // A failed commit leaves a bounded lease. Never claim another
          // window's work, replay its requests or mark it completed.
          message('刷新计划读取失败，已保留原记录');
        }
        if (_pendingWork) change();
        if (interactive) message(status);
      }
    } finally {
      running=false;
      _wholeInProgress=false;
      _activeTrigger=null;
      _automaticOnly=false;
      _currentPage=null;
      _pageOnly=false;
      if (!_closed) change();
    }
  }
  void retryFailures() {
    if (running || _closed) return;
    final rows=refresh.retryable.where(store.follows).toSet();
    if (rows.isEmpty) { dismissFailures();return; }
    unawaited(request(only:rows));
  }
  void dismissFailures() {
    refresh.dismissFailures();
    if (!_closed) change();
  }
  void dispose(){
    _closed=true;
    _timer?.cancel();
    _releasePlans();
    refresh.cancel();
  }
}
