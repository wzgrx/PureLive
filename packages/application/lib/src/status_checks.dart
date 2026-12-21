import 'dart:async';
import 'dart:collection';
import 'dart:math' show min;

import 'package:astra_contracts/astra_contracts.dart';

typedef _Page = ({StatusSource provider,List<Room> rooms});
typedef _Key = ({RoomId id,String host,String anchor,String channel,String occurrence,Uri? link,
    DateTime? started,Broadcast state,ListingNotice? notice,int account,bool checkedHost,
    bool savedChannel,bool liveOnly,bool lookup,bool archive});
typedef _Pending = ({Future<_Reply> read,bool batch});
typedef _Reply = ({Room? room,Problem? error,bool batch,DateTime requested});
typedef _Result = void Function(Room input,Room? verified,bool retryable,DateTime? requested);

/// Keep the physical request budget across consecutive follow scans. A page
/// can replace the previous scan before its slowest request has returned.
final class StatusRefreshPool {
  int _active=0,_batches=0;
  Completer<void>? _changed,_retired;

  void _wake() {
    final waiting=_changed;
    _changed=null;
    waiting?.complete();
  }

  /// The owner invalidates its current() predicate before retiring a pass.
  /// In-flight reads may still serve another consumer, so their slots stay
  /// reserved until the worker actually leaves its request.
  void retire() {
    final previous=_retired;
    _retired=null;
    previous?.complete();
    _wake();
  }

  Future<void> _run(Future<void> Function() start) async {
    final retired=_retired=Completer<void>();
    try {
      await Future.any([start(),retired.future]);
    } finally {
      if (identical(_retired,retired)) _retired=null;
    }
  }
}

/// One catalog owns outstanding reads only. Never reuse a completed status
/// for a later refresh. Refreshing cards and scheduling interruptions have
/// independent owners, acceptance checks, cancellation and write policies.
final class RoomStatusChecks {
  RoomStatusChecks(Iterable<Source> sites,{this.profileRevision}) : _sites={
    for(final site in sites)
      if(site is StatusSource) site.id:site as StatusSource,
  };

  final Map<String,StatusSource> _sites;
  final int Function(String)? profileRevision;
  int _revision(String id)=>profileRevision?.call(id)??0;
  final _pending=<_Key,_Pending>{};
  int _limit(StatusSource site,int remaining,{required bool monitor}) {
    // checkLive accepts exactly one target, even on a provider that
    // also supports full-profile batches for ordinary refreshes.
    if (monitor && site is LiveCheckSource) return 1;
    return site is AccountSnapshotSource?remaining:site is BatchStatusSource?20:1;
  }
  bool supports(Room room)=>_sites.containsKey(room.id.source);

  // Losing a subscription or leaving the foreground must also prevent a
  // future subscription from adopting a read started by the old one.
  void detach()=>_pending.clear();

  _Key _key(Room item,bool liveOnly)=>(liveOnly:liveOnly,id:item.id,host:item.userId,
      // A public name may refer to a new owner. Incomplete search cards,
      // archive rows and restricted broadcasts require their own checks.
      anchor:item.facts?.anchorId??'',channel:item.facts?.channel??'',
      lookup:item.lookupHint,archive:item.fromArchive,notice:item.listingNotice,
      occurrence:item.broadcastId,link:item.link,
      started:item.started,state:item.status,account:_revision(item.id.source),checkedHost:item.redHostVerified,
      // A YouTube library status refresh checks the channel. Clicking the
      // very same card explicitly checks the selected broadcast instead.
      savedChannel:item.id.source=='youtube' && item.libraryTimeMs!=null);

  static bool _terminal(Problem? problem)=>problem==Problem.throttled ||
      problem==Problem.cancelled || problem==Problem.login;
  static bool _retry(Problem? problem)=>!_terminal(problem) && problem!=Problem.unsupported;

  Future<void> _load(StatusSource provider,List<Room> inputs,bool batch,
      Map<_Key,Completer<_Reply>> reservations) async {
    // All consumers of a coalesced read must see the original issue time,
    // including the independent retry of a missing batch entry.
    final requested=DateTime.now();
    Map<RoomId,Room> values=const {};
    Problem? error;
    try {
      if(batch) {
        values=await (provider as BatchStatusSource).statusBatch(inputs).timeout(const Duration(seconds:5));
      } else {
        final liveOnly=reservations.keys.first.liveOnly;
        final request=liveOnly && provider is LiveCheckSource
            ?provider.checkLive(inputs.single):provider.status(inputs.single);
        final fresh=await request.timeout(const Duration(seconds:9));
        values={fresh.id:fresh};
      }
    } on Failure catch (e) {
      error=e.kind;
    } catch (_) {
      error=Problem.transport;
    }
    for(final entry in reservations.entries) {
      final key=entry.key,slot=entry.value;
      if(identical(_pending[key]?.read,slot.future)) _pending.remove(key);
      // A provider may be disposed while its last page is in flight. A bad
      // row or unavailable profile must not strand the other waiters.
      Room? verified;
      var problem=error;
      try {
        if(key.account!=_revision(key.id.source)) {
          problem=Problem.cancelled;
        } else {
          final room=values[key.id];
          if(room!=null && room.id==key.id && room.status!=Broadcast.unknown &&
              !room.lookupHint) verified=room;
        }
      } catch (_) {
        problem=Problem.cancelled;
      }
      slot.complete((room:verified,error:problem,batch:batch,requested:requested));
    }
  }

  // Reserve all missing rooms before the first await. Joining a batch is
  // safe for a single-room caller: an omitted entry still gets a direct read.
  List<Future<_Reply>> _request(StatusSource site,List<Room> rooms,{
    required bool group,required bool monitor,bool forceSingle=false,
  }) {
    // Do not let the result of a cheap live-only probe satisfy a foreground
    // refresh which must distinguish an unknown presenter from an idle one.
    final liveOnly=monitor && site is LiveCheckSource;
    final reservations=<_Key,Completer<_Reply>>{};
    final missing=<Room>[];
    final result=<Future<_Reply>>[];
    for(final room in rooms) {
      final key=_key(room,liveOnly);
      final pending=_pending[key];
      if (pending!=null && (!forceSingle || !pending.batch)) {
        result.add(pending.read);
      } else {
        final slot=reservations.putIfAbsent(key,() {
          missing.add(room);
          return Completer<_Reply>();
        });
        result.add(slot.future);
      }
    }
    if (missing.isNotEmpty) {
      final batch=!liveOnly && group && site is BatchStatusSource && missing.length>1;
      for (final entry in reservations.entries) {
        _pending[entry.key]=(read:entry.value.future,batch:batch);
      }
      unawaited(_load(site,missing,batch,reservations));
    }
    return result;
  }

  Future<_Reply> _direct(StatusSource site,Room room,{required bool monitor})=>
      _request(site,[room],group:false,forceSingle:true,monitor:monitor).single;

  static bool _outage(_Reply reply)=>
      reply.error==Problem.malformed || reply.error==Problem.transport;

  /// Resolve in user order. A later fast response cannot displace the
  /// preferred channel. Do not start the next platform until it is needed.
  Stream<Room> ranked(Iterable<Room> candidates,{
    int maximum=0,
    bool Function(String source)? hasAlternative,
    required bool Function() current,
    required bool Function(Room) wanted,
    required Set<String> blocked,
    void Function(RoomId)? checked,
  }) async* {
    final broken=<String,int>{};
    final rows=candidates.iterator;
    var remaining=maximum;
    while (current()) {
      final window=<Room>[];
      while ((maximum==0 || window.length<remaining) && rows.moveNext()) {
        if (!blocked.contains(rows.current.id.source)) window.add(rows.current);
      }
      if (window.isEmpty) return;
      final last=maximum==0 || window.length<remaining;
      final source=window.first.id.source;
      final reserve=!last && remaining>=3 && _sites[source] is BatchStatusSource &&
          window.every((room)=>room.id.source==source) && (hasAlternative?.call(source)??true);
      yield* _rankedWindow(window,current:current,wanted:wanted,blocked:blocked,
          broken:broken,checked:checked,reserve:reserve,issued:(count)=>remaining-=count);
      if (last || remaining<=0) return;
    }
  }

  Stream<Room> _rankedWindow(List<Room> candidates,{
    required bool Function() current,
    required bool Function(Room) wanted,
    required Set<String> blocked,
    required Map<String,int> broken,
    required void Function(RoomId)? checked,
    required bool reserve,
    required void Function(int) issued,
  }) async* {
    final replies=<RoomId,_Reply>{};
    final groups=<String,Queue<Room>>{};
    for(final room in candidates) {
      (groups[room.id.source]??=Queue<Room>()).add(room);
    }
    final accounts={for(final id in groups.keys) id:_revision(id)};
    bool eligible(Room room)=>!blocked.contains(room.id.source) && wanted(room);
    for(final room in candidates) {
      if(!current()) return;
      final source=room.id.source;
      final site=_sites[source];
      if (accounts[source]!=_revision(source)) throw const Failure(Problem.cancelled,'来源已切换');
      if(site==null || !eligible(room)) continue;
      final todo=groups[source]!;
      if(!replies.containsKey(room.id)) {
        while(todo.isNotEmpty && todo.first.id!=room.id) { todo.removeFirst(); }
        final batch=<Room>[];
        // A full first batch on one platform must leave a slot for
        // failover. If healthy, the last room still keeps its priority.
        final cap=reserve && todo.length==candidates.length ? todo.length-1 : todo.length;
        final limit=min(cap,_limit(site,todo.length,monitor:true));
        while(todo.isNotEmpty && batch.length<limit) {
          final next=todo.removeFirst();
          if(eligible(next)) batch.add(next);
        }
        if(batch.isNotEmpty) {
          issued(batch.length);
          final all=await Future.wait(_request(site,batch,group:batch.length>1,monitor:true));
          if(!current()) return;
          // A failed batch followed by a failed independent lookup is
          // sufficient evidence. Missing rows in a valid batch are not.
          if (all.every((r)=>r.batch && _outage(r))) broken[source]=1;
          for(var i=0;i<batch.length;i++) {
            final response=all[i];
            if(response.error==Problem.cancelled) throw const Failure(Problem.cancelled,'来源已切换');
            if(response.error==Problem.throttled) blocked.add(source);
            replies[batch[i].id]=response;
          }
        }
      }
      if(!current() || !eligible(room)) continue;
      var answer=replies.remove(room.id);
      if ((broken[source]??0)>=2 && answer?.batch==true && answer?.room==null) {
        // Skip further omissions until the next verified row in this batch.
        checked?.call(room.id);
        continue;
      }
      // A shared read might have started well before this worker joined.
      // Waiting for the rest of a batch must not renew that answer's age.
      final age=answer==null?null:DateTime.now().difference(answer.requested);
      if(answer==null || age==null || age.isNegative || age>const Duration(seconds:12) ||
          answer.batch && answer.room==null && !_terminal(answer.error)) {
        answer=await _direct(site,room,monitor:true);
      }
      if(!current()) return;
      if(accounts[source]!=_revision(source) || answer.error==Problem.cancelled) throw const Failure(Problem.cancelled,'来源已切换');
      if(answer.error==Problem.throttled) blocked.add(source);
      // Only consecutive failed confirmations count. A batch omission,
      // an offline room or a private room is not a platform outage.
      if (!answer.batch && _outage(answer)) {
        if (broken.update(source,(n)=>n+1,ifAbsent:()=>1)>=2) {
          // Do not throw away a healthy result already in this same batch.
          if (!replies.entries.any((e)=>e.key.source==source && e.value.room!=null)) {
            blocked.add(source);
          }
        }
      } else {
        broken.remove(source);
      }
      // Only a candidate actually reached in rank order counts. A later
      // entry merely prefetched in the same provider batch remains eligible.
      if (wanted(room)) checked?.call(room.id);
      final verified=answer.room;
      if(verified!=null && eligible(room)) yield verified;
    }
  }

  /// A platform gets one turn per round. A long list on one platform should
  /// not delay the first available batch on the other platforms.
  Iterable<_Page> _pages(Map<String,List<Room>> groups,{required bool monitor}) sync* {
    final sources=Queue<String>.of(groups.keys);
    final offsets=<String,int>{};
    while(sources.isNotEmpty) {
      final id=sources.removeFirst();
      final items=groups[id]!,site=_sites[id]!;
      final start=offsets[id]??0;
      final end=min(items.length,start+_limit(site,items.length-start,monitor:monitor));
      if(end<items.length) {
        offsets[id]=end;
        sources.addLast(id);
      }
      yield (provider:site,rooms:items.sublist(start,end));
    }
  }

  Future<void> refresh(Iterable<Room> rooms,{
    bool monitor=false,
    StatusRefreshPool? pool,
    required int parallel,
    required bool Function() current,
    required bool Function(Room) wanted,
    required _Result result,
    // Never suspend between staging verified responses and the corresponding
    // commit. Every worker runs one synchronous slice on the same isolate.
    void Function()? flushResults,
    bool Function(Room)? needsRead,
    void Function(Room)? skipped,
    Set<String>? blockedSources,
  }) async {
    final groups=<String,List<Room>>{};
    final unique=<RoomId>{};
    for(final room in rooms) {
      if(!current()) return;
      if(!unique.add(room.id)) {
        skipped?.call(room);
      } else if(!supports(room)) {
        result(room,null,false,null);
      } else {
        (groups[room.id.source]??=[]).add(room);
      }
    }
    final count=parallel.clamp(1,20);
    final blocked=blockedSources??<String>{};
    final accounts={for (final id in groups.keys) id:_revision(id)};
    final queues=<String,Queue<_Page>>{};
    for (final page in _pages(groups,monitor:monitor)) {
      (queues[page.rooms.first.id.source]??=Queue<_Page>()).add(page);
    }
    final turns=Queue<String>.of(queues.keys);
    final slots=pool??StatusRefreshPool();
    var active=0;

    // A batch occupies one worker and temporarily withdraws its platform.
    // Other platforms and previous omissions can start without waiting for
    // the slowest batch. At most two batch calls share the user limit.
    _Page? take() {
      if (slots._active>=count) return null;
      for (int left=turns.length;left>0;left--) {
        final id=turns.removeFirst();
        final queue=queues[id]!;
        if (queue.first.rooms.length>1 && slots._batches>=2) {
          turns.addLast(id);
          continue;
        }
        return queue.removeFirst();
      }
      return null;
    }

    bool needed(Room room) {
      // A scheduled probe may become unnecessary before dispatch. Once
      // issued, the receiver compares request starts, not completion order.
      if (!wanted(room) || needsRead?.call(room)==false) {
        skipped?.call(room);
        return false;
      }
      final id=room.id.source;
      if (accounts[id]!=_revision(id)) blocked.add(id);
      if (blocked.contains(id)) {
        result(room,null,false,null);
        return false;
      }
      return true;
    }

    var aborted=false;
    bool running()=>!aborted && current();
    Future<void> drain() async {
      final slice=Stopwatch()..start();
      int visited=0;
      Future<void> yieldFrame() async {
        await Future<void>.delayed(Duration.zero);
        slice.reset();
      }
      while (running()) {
        // Throttled sources can have thousands of queued single-room
        // requests. Draining them has no network await to return to the UI.
        if (++visited%32==0 && slice.elapsedMilliseconds>=8) {
          await yieldFrame();
          if (!running()) return;
        }
        final page=take();
        if (page==null) {
          if (active==0 && turns.isEmpty) return;
          await (slots._changed??=Completer<void>()).future;
          continue;
        }
        final id=page.rooms.first.id.source,queue=queues[id]!;
        final items=page.rooms.where(needed).toList();
        if (!running()) { slots._wake(); return; }
        if (items.isEmpty) {
          if (queue.isNotEmpty) turns.addLast(id);
          continue;
        }
        final group=items.length>1;
        if (group) {
          slots._batches++;
        } else if (queue.isNotEmpty) {
          turns.addLast(id);
        }
        active++;
        slots._active++;
        try {
          final replies=await Future.wait(_request(page.provider,items,group:group,monitor:monitor));
          if (!running()) return;
          final missing=<Room>[];
          for (var i=0;i<items.length && running();i++) {
            if (i>0 && i%16==0) {
              flushResults?.call();
              if (!running()) return;
              if (slice.elapsedMilliseconds>=8) {
                await yieldFrame();
                if (!running()) return;
              }
            }
            final room=items[i];
            var answer=replies[i];
            if (!group && answer.batch && answer.room==null && !_terminal(answer.error)) {
              // A single can have joined a batch owned by another feature.
              // Never turn an omission into a negative or keep joining batches.
              if (!needed(room)) continue;
              answer=await _direct(page.provider,room,monitor:monitor);
              if (!running()) return;
            }
            final obsolete=accounts[id]!=_revision(id);
            if (obsolete || answer.error==Problem.throttled || answer.error==Problem.cancelled ||
                answer.batch && answer.error==Problem.login) blocked.add(id);
            if (!wanted(room)) {
              skipped?.call(room);
            } else if (obsolete) {
              result(room,null,false,null);
            } else if (group && answer.batch && answer.room==null && !_terminal(answer.error)) {
              missing.add(room);
            } else {
              result(room,answer.room,answer.room==null && _retry(answer.error),answer.requested);
            }
          }
          flushResults?.call();
          for (final room in missing.reversed) {
            queue.addFirst((provider:page.provider,rooms:[room]));
          }
        } finally {
          active--;
          slots._active--;
          if (group) {
            slots._batches--;
            if (queue.isNotEmpty) turns.addLast(id);
          }
          slots._wake();
        }
      }
    }

    Future<void> worker() async {
      try {
        await drain();
      } catch (_) {
        // A consumer or storage failure retires the entire pass. No other
        // worker may publish a partially staged slice from this pass.
        aborted=true;
        slots._wake();
        rethrow;
      }
    }

    Future<void> start() async {
      await Future.wait([for (int n=0;n<min(count,unique.length);n++) worker()]);
    }
    if (pool==null) {
      await start();
    } else {
      await pool._run(start);
    }
  }
}
