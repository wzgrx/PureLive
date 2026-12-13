import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import '../astra_application.dart' show Catalog,normalizedCodec;

part 'record_policy.dart';

class RecordTask {
  RecordTask(this.room);
  Room room;
  bool automatic=false,queued=false,suspended=false,_checkingLive=false;
  String? quality,actualQuality;
  bool? recordMessages;
  DateTime? nextCheck;
  int retries=0,_misses=0;
  bool get cancellable=>running || queued || nextCheck!=null && retries>0;
  RecordPhase phase = RecordPhase.idle;
  String? note;
  Problem? lastFailure;
  DateTime? failedAt;
  String? failureDetail;
  DateTime? started;
  String? lastFile;
  CaptureHandle? _handle;
  int _ticket = 0;
  int get bytes => _handle?.bytes ?? 0;
  bool get running =>
      phase == RecordPhase.starting ||
      phase == RecordPhase.recording ||
      phase == RecordPhase.stopping;
}

/// Recording is scoped to the application. Leaving or rearranging a room
/// doesn't transfer ownership of its capture or its optional chat subscription.
final class Recorder {
  Recorder(this.catalog, this.library, this.archive, this.chat,{this.owner=true});
  /// The main process alone owns capture tasks, cleanup and recovery.
  final bool owner;
  final Catalog catalog;
  final Library library;
  late final RecordingPolicy policy=RecordingPolicy(library);
  String? storageWarning,backgroundWarning;
  void reportBackground(String? message) {
    if(backgroundWarning==message || _disposed) return;
    backgroundWarning=message;
    _changed();
  }
  void stopAll() {
    if(_disposed || _draining) return;
    for(final task in tasks.toList()) {
      if(task.running || task.queued || task.nextCheck!=null) stop(task,notify:false);
    }
    _save();
    _wake();
  }
  final ArchivePort archive;
  void Function(Room)? observed;
  final Map<String, LiveChat> chat;
  final _updates = StreamController<void>.broadcast();
  Stream<void> get changes => _updates.stream;
  final _tasks = <RoomId, RecordTask>{};
  Iterable<RecordTask> get tasks => _tasks.values;
  RecordTask? operator [](RoomId id) => _tasks[id];
  List<CapturedFile> files = [];
  /// A remux and its original share a take. Keep the selected encoding,
  /// prefer completed MP4 for neighbours and never mix unidentified rooms.
  List<CapturedFile> related(String id) {
    final active=files.where((item)=>item.id==id).firstOrNull;
    if(active==null) return const [];
    if(active.roomKey.isEmpty) return [active];
    final byTake=<String,CapturedFile>{};
    for(final item in files) {
      if(item.roomKey!=active.roomKey || item.incomplete && item.id!=id) continue;
      final take=item.id.split('.').first;
      final before=byTake[take];
      if(before==null || item.id==id || before.id!=id && item.id.endsWith('.mp4')) {
        byTake[take]=item;
      }
    }
    return byTake.values.toList()..sort((a,b)=>a.created.compareTo(b.created));
  }

  final converting=<String>{};
  final _pendingMp4=<String>{};
  bool needsExport(CapturedFile file)=>_pendingMp4.contains(file.id);
  Future<void> _encoder=Future.value();
  final _endedJobs=<RoomId>{};
  bool _recovering=false,_cleaning=false;
  Timer? _retention;
  final _held=<String,int>{};
  ArchiveStorage? get storage=>archive is ArchiveStorage?archive as ArchiveStorage:null;
  bool get cleanupAllowed=>policy.enabled('enableCacheLimit') &&
      library.preference('recordCleanupConsent')==storage?.folderPath;

  void Function()? holdPlayback(Room room) {
    if(room.id.source!='direct' || room.link?.scheme!='file' || !room.id.value.startsWith('clip-')) return null;
    final key=room.id.value.substring(5);
    _held.update(key,(n)=>n+1,ifAbsent:()=>1);
    var closed=false;
    return () {
      if(closed) return;
      closed=true;
      final count=(_held[key]??1)-1;
      if(count>0) {_held[key]=count;} else {_held.remove(key);}
    };
  }
  Future<T> hold<T>(CapturedFile file,Future<T> Function() action) async {
    _held.update(file.id,(n)=>n+1,ifAbsent:()=>1);
    try {return await action();}
    finally {
      final count=(_held[file.id]??1)-1;
      if(count>0) {_held[file.id]=count;} else {_held.remove(file.id);}
    }
  }
  bool _protect(String id)=>_held.containsKey(id) || _pendingMp4.contains(id) ||
      converting.contains(id) || _disposed || _draining;

  Future<ArchiveCleanup?> previewCleanup() async {
    final disk=storage;
    if(disk==null || !owner || _cleaning || _disposed || _draining) return null;
    final plan=await disk.previewCleanup(_protect);
    return ArchiveCleanup(plan.folder,plan.count,plan.bytes,() async {
      if(_cleaning || _disposed || _draining) return 0;
      _cleaning=true;
      try {
        final removed=await plan.apply();
        if(removed>0 && !_disposed) await _reconcileFiles();
        return removed;
      } finally { _cleaning=false; }
    });
  }

  Future<void> _reconcileFiles() async {
    if(!await _scanFiles()) return;
    final available=files.map((f)=>f.id).toSet();
    for(final task in tasks) {
      if(task.lastFile!=null && !available.contains(task.lastFile)) {
        task.lastFile=null;
        if(task.phase==RecordPhase.saved) task.phase=task.automatic?RecordPhase.waiting:RecordPhase.idle;
      }
    }
    _save();
    _changed();
  }

  void _scheduleRetention() {
    if (!owner) return;
    _retention?.cancel();
    if(_disposed || _draining || storage==null || !cleanupAllowed) return;
    _retention=Timer.periodic(const Duration(minutes:1),(_)=>unawaited(_prune()));
  }
  Future<void> _prune() async {
    final plan=storage;
    if(plan==null || _disposed || _draining || _cleaning || !cleanupAllowed) return;
    _cleaning=true;
    final ceiling=policy.number('maxCacheMB');
    final root=plan.folderPath;
    try {
      final removed=await plan.prune(ceiling*1024*1024,(id)=>
          _protect(id) || !cleanupAllowed || plan.folderPath!=root ||
          policy.number('maxCacheMB')!=ceiling);
      if(removed==0 || _disposed) return;
      await _reconcileFiles();
    } catch (_) {
      storageWarning='录制空间整理暂未完成，请检查目录状态';
      _changed();
    } finally {_cleaning=false;}
  }
  Timer? _pollTimer, _clock;
  bool _disposed=false,_draining=false;
  final _finishing=<Future<void>>{};

  /// Stop starting new tasks before draining active writers. Automatic
  /// schedules stay persisted for the next launch, including interrupted jobs.
  Future<void> prepareExit() async {
    if (!owner) return;
    _draining=true;
    _retention?.cancel();
    _pollTimer?.cancel();
    _endedJobs.addAll(tasks.where((t)=>t.running && t.phase!=RecordPhase.stopping)
        .map((t)=>t.room.id));
    for (final task in tasks.toList()) {
      if (task.running) stop(task,notify:false);
    }
    _save();
    await Future.wait(_finishing.toList());
    await _encoder;
    _save();
  }
  void cancelExit() {
    if (!owner) return;
    _draining=false;
    _endedJobs.clear();
    _save();
    _scheduleRetention();
    unawaited(_recoverExports());
    for(final t in tasks) {
      if(t.automatic && !t.running && !t.suspended && !_pending.containsKey(t.room.id)) _waitForLive(t);
    }
    _wake();
  }
  int _scan = 0;
  void _changed() {
    if (_disposed) return;
    if (tasks.any((t) => t.running)) {
      _clock ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => _updates.add(null),
      );
    } else {
      _clock?.cancel();
      _clock = null;
    }
    _updates.add(null);
  }

  void _save() {
    if (!owner) return;
    try {
      library.setPreference('recordJobs', [
      for (final t in tasks)
        {
          'room': t.room.toJson(),
          'auto': t.automatic,
          'file': t.lastFile,
          'open': t.running || t.queued || t.retries>0 || _endedJobs.contains(t.room.id),
          'paused':t.suspended,
          if(t.lastFailure!=null) 'lastFailure':t.lastFailure!.name,
          if(t.failedAt!=null) 'failedAt':t.failedAt!.millisecondsSinceEpoch,
          if(t.quality!=null) 'quality':t.quality,
          if(t.recordMessages!=null) 'recordChat':t.recordMessages,
        },
      ]);
      storageWarning=null;
    } catch (_) {
      storageWarning='任务状态保存失败，请检查剩余磁盘空间';
    }
    _changed();
  }

  Set<String> get recordSources=>{for(final site in catalog.all)
    if(site.capabilities.contains(Capability.playback)) site.id};

  void attachImported() {
    if (!owner) return;
    if(_disposed) return;
    final all=library.preference('recordJobs');
    if(all is! List) return;
    for(final item in all.whereType<Json>()) {
      if(item['paused']!=true || item['open']==true || item['room'] is! Json) continue;
      try {
        final room=Room.read(item['room'] as Json);
        if(_tasks.containsKey(room.id)) continue;
        final task=RecordTask(room)
          ..suspended=true
          ..automatic=item['auto']==true
          ..note='从旧版导入，等待手动开始';
        if(item['quality'] is String) task.quality=item['quality'] as String;
        if(item['recordChat'] is bool) task.recordMessages=item['recordChat'] as bool;
        _tasks[room.id]=task;
      } on FormatException {continue;}
    }
    _changed();
  }

  void restore() {
    if (!owner) return;
    _scheduleRetention();
    final interrupted=<RecordTask>{};
    final unfinished=library.preference('recordPendingMP4');
    if(unfinished is List) _pendingMp4.addAll(unfinished.whereType<String>());
    final all = library.preference('recordJobs');
    if (all is List) {
      for (final item in all.whereType<Json>()) {
        try {
          final room = Room.read(item['room'] as Json);
          final task = RecordTask(room);
          task.lastFile = item['file'] as String?;
          task.automatic=item['auto']==true;
          task.suspended=item['paused']==true;
          task.lastFailure=Problem.values.asNameMap()[item['lastFailure']];
          final stamp=item['failedAt'];
          if(stamp is int && stamp>0 && stamp<=8640000000000000) {
            task.failedAt=DateTime.fromMillisecondsSinceEpoch(stamp);
          }
          if(RecordingPolicy.qualities.contains(item['quality'])) task.quality=item['quality'] as String;
          if(item['recordChat'] is bool) task.recordMessages=item['recordChat'] as bool;
          _tasks[room.id] = task;
          if (item['open'] == true) {
            interrupted.add(task);
            task.phase = RecordPhase.failed;
            task.note = '上次录制中断，已保留磁盘上的原片';
          } else if (task.automatic && !task.suspended) {
            task.phase = RecordPhase.waiting;
          } else if(task.lastFailure!=null && !task.suspended) {
            task.phase=RecordPhase.failed;
            task.note='上次录制未完成，可查看原因';
          } else if (task.lastFile != null) {
            task.phase = RecordPhase.saved;
          }
        } catch (_) {
          continue;
        }
      }
    }
    unawaited(_recoverExports());
    for(final t in tasks) {
      if(t.suspended) continue;
      if(policy.resume && interrupted.contains(t)) {
        _request(t,_Intent.resume);
      } else if(t.automatic) {
        if(policy.resume && policy.polling) {
          _request(t,_Intent.monitor);
        } else {
          t.suspended=true;
          t.note='已恢复任务，等待手动继续';
        }
      }
    }
    _changed();
  }

  Future<void> _recoverExports() async {
    if(_recovering || _disposed) return;
    _recovering=true;
    try {
      await refresh();
      for(final file in files.toList()) {
        if(_draining || _disposed) break;
        if(!file.incomplete && needsExport(file) && !converting.contains(file.id)) {
          await convert(file);
        }
      }
    } finally {
      _recovering=false;
    }
  }

  void _rememberExport(String id,bool pending) {
    final changed=pending?_pendingMp4.add(id):_pendingMp4.remove(id);
    if(!changed) return;
    try {
      library.setPreference('recordPendingMP4',_pendingMp4.toList());
    } catch (_) {storageWarning='待转封装清单未保存，原片保留';}
  }

  Future<void> refresh() async { await _scanFiles(); }

  Future<bool> _scanFiles() async {
    if(!owner || _disposed) return false;
    final token=++_scan;
    try {
      final next=await archive.list();
      if(_disposed || _scan!=token) return false;
      files=next;
      _changed();
      return true;
    } catch (_) {
      if(!_disposed) _changed();
      return false;
    }
  }

  final _pending=<RoomId,_Due>{};
  bool _pumpPosted=false;
  void _wake() {
    if(_disposed || _draining || _pumpPosted) return;
    _pumpPosted=true;
    scheduleMicrotask(() {
      _pumpPosted=false;
      if(!_disposed && !_draining) _dispatch();
    });
  }

  void _drop(RecordTask task) {
    _pending.remove(task.room.id);
    task.nextCheck=null;
    task.queued=false;
  }

  void _request(RecordTask task,_Intent kind,{Duration delay=Duration.zero}) {
    if(_disposed || _draining || task.running) return;
    final at=DateTime.now().add(delay);
    _pending[task.room.id]=_Due(task,kind,at,task._ticket);
    task.phase=RecordPhase.waiting;
    task.queued=delay==Duration.zero;
    task.nextCheck=delay==Duration.zero?null:at;
    _wake();
  }

  void _dispatch() {
    _pollTimer?.cancel();
    _pollTimer=null;
    if(_pending.isEmpty) return;
    final now=DateTime.now();
    final waiting=_pending.values.toList()..sort((a,b) {
      final urgent=a.manual && !b.manual?-1:b.manual && !a.manual?1:0;
      return urgent!=0?urgent:a.at.compareTo(b.at);
    });
    var space=policy.maximum-tasks.where((t)=>t.running).length;
    var resolving=tasks.where((t)=>t.phase==RecordPhase.starting).length;
    var pendingChanged=false;
    DateTime? first;
    for(final job in waiting) {
      final t=job.task;
      if(_pending[t.room.id]!=job) continue;
      if(!_owns(t,job.ticket) || t.running ||
          job.intent==_Intent.monitor && (!t.automatic || t.suspended || !policy.polling)) {
        _drop(t);
        continue;
      }
      if(job.at.isAfter(now)) {
        if(first==null || job.at.isBefore(first)) first=job.at;
        continue;
      }
      if(space<=0 || resolving>=3) {
        if(!t.queued) {
          t.queued=true;
          t.nextCheck=null;
          pendingChanged=true;
        }
        continue;
      }
      space--;
      resolving++;
      _drop(t);
      unawaited(_connect(t,job.intent));
    }
    if(pendingChanged) _changed();
    if(first!=null) _pollTimer=Timer(first.difference(now),_wake);
  }

  bool _owns(RecordTask task,int ticket)=>!_disposed &&
      identical(_tasks[task.room.id],task) && task._ticket==ticket;

  void optionsChanged(String key) {
    if (!owner) return;
    if(key=='enableCacheLimit' || key=='recordSavePath' || key=='maxCacheMB') _scheduleRetention();
    if(key=='enable_polling' || key=='live_check_interval' || key=='enable_backoff' ||
        key=='max_check_interval') {
      final enabled=policy.polling;
      for(final t in tasks) {
        if(!t.automatic || t.suspended) continue;
        if(!enabled && t.phase==RecordPhase.starting && t._checkingLive) {
          t._ticket++;
          t._checkingLive=false;
          t.phase=RecordPhase.waiting;
        }
        if(t.running) continue;
        final before=_pending[t.room.id];
        if(before!=null && before.intent!=_Intent.monitor) continue;
        _drop(t);
        if(enabled) {
          t.note=null;
          _request(t,_Intent.monitor,delay:key=='enable_polling'?Duration.zero:
              policy.nextDelay(t._misses));
        }
      }
    }
    if(key=='autoReconnect' && !policy.retry) {
      for(final job in _pending.values.toList()) {
        if(job.intent!=_Intent.reconnect) continue;
        _drop(job.task);
        job.task.phase=RecordPhase.failed;
        _waitForLive(job.task);
      }
    }
    _save();
    _wake();
  }

  void _waitForLive(RecordTask t) {
    if(!t.automatic || t.suspended || _draining || _disposed) return;
    t.phase=RecordPhase.waiting;
    if(!policy.polling) return;
    _request(t,_Intent.monitor,delay:policy.nextDelay(t._misses));
    t._misses=(t._misses+1).clamp(0,20);
  }

  void automatic(Room room,bool value) {
    if (!owner) return;
    if(_disposed || _draining) return;
    final t=_tasks.putIfAbsent(room.id,()=>RecordTask(room));
    t.automatic=value;
    t.suspended=false;
    t._misses=0;
    if(value && !policy.polling) {
      library.setPreference('enable_polling',true);
      optionsChanged('enable_polling');
    }
    if(!value) {
      // Never delete the task or terminate a recording already in progress.
      if(t._checkingLive && t.phase==RecordPhase.starting) {
        t._ticket++;
        t._checkingLive=false;
        t.phase=RecordPhase.waiting;
      }
      if(_pending[room.id]?.intent==_Intent.monitor) _drop(t);
      if(!t.running && !_pending.containsKey(room.id)) {
        t.phase=t.lastFile==null?RecordPhase.idle:RecordPhase.saved;
        t.note=null;
      }
    } else if(!t.running && !_pending.containsKey(room.id)) {
      t.note=null;
      _request(t,_Intent.monitor);
    }
    _save();
    _wake();
  }

  void customize(Room room,{required String? quality,required bool? messages}) {
    if (!owner) return;
    final t=_tasks.putIfAbsent(room.id,()=>RecordTask(room));
    t.quality=RecordingPolicy.qualities.contains(quality)?quality:null;
    t.recordMessages=messages;
    _save();
  }

  Future<void> check() async {
    if(_disposed || _draining || !policy.polling) return;
    for(final t in tasks) {
      if(t.automatic && !t.suspended && !t.running &&
          (_pending[t.room.id]?.intent??_Intent.monitor)==_Intent.monitor) {
        _request(t,_Intent.monitor);
      }
    }
    _changed();
  }

  Future<void> start(Room room,{Line? selected,StreamInfo? playback,bool scheduled=false}) async {
    if (!owner) return;
    if(_disposed || _draining) return;
    final t=_tasks.putIfAbsent(room.id,()=>RecordTask(room));
    if(t.running || scheduled && (!t.automatic || t.suspended || !policy.polling)) return;
    _drop(t);
    t.room=room;
    t.suspended=false;
    t._misses=t.retries=0;
    t.note=null;
    final intent=scheduled?_Intent.monitor:_Intent.user;
    if(tasks.where((v)=>v.running).length>=policy.maximum ||
        _pending.values.any((j)=>j.manual && j.task.queued)) {
      // A queued request resolves a fresh stream after getting a slot.
      _request(t,intent);
      _save();
      return;
    }
    await _connect(t,intent,selected:selected,playback:playback);
  }

  Future<({Line line,Room room})> _source(RecordTask task,int ticket,
      {Line? selected,StreamInfo? playback}) async {
    var room=task.room;
    final site=catalog.lookup(room.id.source,Capability.playback);
    const wait=Duration(seconds:20);
    void current() {
      if(!_owns(task,ticket) || _draining) throw const Failure(Problem.cancelled,'已取消');
    }
    if(task._checkingLive && site is StatusSource) {
      final status=await (site as StatusSource).status(room).timeout(wait);
      current();
      if(status.id==room.id) task.room=room=status;
      if(status.status==Broadcast.offline) throw const Failure(Problem.offline,'等待主播开播');
    }
    if(selected!=null && (playback==null || !policy.enabled('recorder_prefer_best_stream')) &&
        task.quality==null) return (line:selected,room:room);
    final codec=policy.codec;
    var media=playback??await (site is PreferredPlayback
        ?(site as PreferredPlayback).resolveWith(room,codec):site.resolve(room)).timeout(wait);
    current();
    if(media.levels.length>1 && site is VariantSource) {
      final index=policy.rank(media.levels.values,task.quality??policy.quality);
      final key=media.levels.keys.elementAt(index);
      if(key!=media.currentLevel) {
        try {
          final next=await (site as VariantSource).variant(media.room,level:key,
              route:media.currentRoute,codec:codec).timeout(wait);
          if(next.room.id==media.room.id) media=next;
        } catch (_) {
          // The original authorized line remains usable when an alternate
          // quality disappears between discovery and selection.
        }
        current();
      }
    }
    return (line:policy.select(media,task.quality),room:media.room);
  }

  int _failures=0;
  int get terminalFailures=>_failures;

  void _reportFailure(RecordTask task,Problem? problem) {
    if(problem==Problem.cancelled) return;
    _failures++;
    task.lastFailure=problem??Problem.unavailable;
    task.failedAt=DateTime.now();
    task.failureDetail=task.note;
  }

  void _failed(RecordTask t,Object reason,{bool ended=false}) {
    t.phase=RecordPhase.failed;
    final problem=reason is Failure?reason.kind:reason is TimeoutException?Problem.transport:null;
    t.note=reason is Failure?reason.description:
        problem==Problem.transport?'取流超时，请检查网络':'录制失败，请检查空间和网络';
    if(_draining || _disposed || t.suspended) return;
    if(problem==Problem.cancelled) { t.phase=RecordPhase.idle; t.retries=0; return; }
    if(problem==Problem.offline) {
      t.retries=0;
      _waitForLive(t);
      return;
    }
    if(problem!=Problem.transport && problem!=Problem.unavailable && problem!=Problem.throttled) {
      _reportFailure(t,problem);
      t.retries=0;
      return;
    }
    if(t._checkingLive) {
      t.retries=0;
      _waitForLive(t);
      return;
    }
    final max=policy.number('max_retry_count')*(ended?2:1);
    if(policy.retry && t.retries<max) {
      final delay=policy.nextDelay(t.retries,retrying:true,ended:ended);
      t.retries++;
      _request(t,_Intent.reconnect,delay:delay);
    } else {
      _reportFailure(t,problem);
      t.retries=0;
      _waitForLive(t);
    }
  }

  Future<void> _connect(RecordTask t,_Intent intent,{Line? selected,StreamInfo? playback}) async {
    final n=++t._ticket;
    t._checkingLive=intent==_Intent.monitor;
    t.phase=RecordPhase.starting;
    t.note=null;
    t.started=null;
    t.actualQuality=null;
    _save();
    void Function()? release;
    try {
      final source=await _source(t,n,selected:selected,playback:playback);
      if(!_owns(t,n) || _draining) return;
      final current=source.room,line=source.line;
      if(current.id==t.room.id) t.room=current;
      if(intent==_Intent.monitor && current.status==Broadcast.live) observed?.call(current);
      release=line.lease?.acquire();
      final messages=t.recordMessages??policy.enabled('recorder_record_danmaku');
      final stream=messages ? chat[current.id.source]?.listen(current.chatRoom)
          .where((event)=>event.bulletin==null) : null;
      final max=library.preference('clipLimitMB');
      final handle=archive.begin(current,line,
        limit:(max is int?max:0).clamp(0,65536)*1024*1024,
        messages:stream,gifts:policy.enabled('recordDanmakuGifts'));
      t._handle=handle;
      t.lastFailure=null;
      t.failedAt=null;
      t.failureDetail=null;
      t._misses=0;
      t._checkingLive=false;
      t.actualQuality=line.quality;
      t.started=DateTime.now();
      t.phase=RecordPhase.recording;
      final finished=_finish(t,n,handle,release);
      release=null;
      _finishing.add(finished);
      unawaited(finished.whenComplete(()=>_finishing.remove(finished)));
    } catch(e) {
      release?.call();
      if(_owns(t,n)) _failed(t,e);
    } finally {
      if(_owns(t,n)) {
        t._checkingLive=false;
        _save();
      }
      _wake();
    }
  }

  Future<void> _finish(RecordTask task,int ticket,CaptureHandle handle,void Function()? release) async {
    CapturedFile? saved;
    try {
      final file=await handle.result;
      if(!_owns(task,ticket)) return;
      final stopped=task.phase==RecordPhase.stopping;
      final activeTime=DateTime.now().difference(task.started!);
      if(activeTime>=const Duration(minutes:2)) task.retries=0;
      task.lastFile=file.id;
      task.phase=file.incomplete?RecordPhase.failed:RecordPhase.saved;
      task.note=file.incomplete?'中断原片已保留':null;
      final status=handle is CaptureOutcome?handle as CaptureOutcome:null;
      if(!stopped && !_draining) {
        if(status?.limited==true) {
          task.note='达到单文件上限，已停止';
          task.suspended=task.automatic;
        } else if(file.incomplete || status?.unexpectedEnd==true) {
          _failed(task,status?.failure??const Failure(Problem.transport,'直播流中断，原片已保留'),
              ended:status?.unexpectedEnd==true);
        } else {
          task.retries=0;
          _waitForLive(task);
        }
      }
      if(!file.incomplete && !file.id.endsWith('.mp4') && library.preference('remuxMP4')==true) {
        saved=file;
        _rememberExport(file.id,true);
      }
    } catch(e) {
      if(!_owns(task,ticket)) return;
      if(task.phase==RecordPhase.stopping) {
        task.phase=RecordPhase.idle;
        task.note='已停止，未收到可保存的画面';
      } else {
        _failed(task,e);
      }
    } finally {
      release?.call();
      if(_owns(task,ticket)) {
        task._handle=null;
        _save();
        _wake();
        if(saved!=null && !_draining) {
          final error=await convert(saved);
          if(_owns(task,ticket) && error!=null) {
            task.note=error;
            _changed();
          }
        } else {
          await refresh();
        }
      }
    }
  }

  void stop(RecordTask t,{bool notify=true}) {
    if(_tasks[t.room.id]!=t || t.phase==RecordPhase.stopping) return;
    _drop(t);
    t.suspended=t.automatic && !_draining;
    t.retries=t._misses=0;
    t._checkingLive=false;
    if(t._handle==null) {
      t._ticket++;
      t.phase=t.lastFile==null?RecordPhase.idle:RecordPhase.saved;
      t.note=null;
    } else {
      t.phase=RecordPhase.stopping;
      t._handle?.stop();
    }
    if(notify) {
      _save();
      _wake();
    }
  }

  void forget(RecordTask task) {
    if(task.running || _tasks[task.room.id]!=task) return;
    task._ticket++;
    _drop(task);
    _tasks.remove(task.room.id);
    _save();
    _wake();
  }

  Future<String?> convert(CapturedFile file) async {
    if(_disposed || _draining) return '正在退出，原片保留';
    if(!converting.add(file.id)) return '这份文件正在转封装';
    _changed();
    final prior=_encoder;
    final done=Completer<void>();
    _encoder=done.future;
    try {
      await prior;
      if(_disposed || _draining) return '已保留原片';
      await archive.remux(file);
      _rememberExport(file.id,false);
      return null;
    } catch (e) {
      return e is Failure ? e.description : '转封装失败，原片已保留，可稍后重试';
    } finally {
      converting.remove(file.id);
      done.complete();
      if(!_disposed) await refresh();
    }
  }

  Future<void> remove(CapturedFile file) async {
    if (converting.contains(file.id) || _held.containsKey(file.id)) return;
    await archive.remove(file);
    _rememberExport(file.id,false);
    for (final t in tasks)
      if (t.lastFile == file.id) {
        t.lastFile = null;
        if (t.phase == RecordPhase.saved)
          t.phase = t.automatic ? RecordPhase.waiting : RecordPhase.idle;
      }
    _save();
    await refresh();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _pending.clear();
    _retention?.cancel();
    _pollTimer?.cancel();
    _clock?.cancel();
    for (final t in tasks) {
      t._handle?.stop();
    }
    await _updates.close();
  }
}
