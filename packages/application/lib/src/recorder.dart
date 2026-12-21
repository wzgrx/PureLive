import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:astra_contracts/astra_contracts.dart';

import '../astra_application.dart' show Catalog,DataPath,QualityOrder;

import 'chat_filter.dart';
import 'chat_receipts.dart';
import 'fresh_line.dart';

part 'record_policy.dart';
part 'record_refresh.dart';
part 'record_chat.dart';

class RecordTask {
  RecordTask(this.room);
  Room room;
  bool automatic=false,queued=false;
  bool _pausedByUser=false,_heldAtLaunch=false;
  // Includes a restored live check that has yet to finish, or a retry of
  // the startup attempt. Once a writer starts, it owns its own lifetime.
  bool _launchPending=false;
  bool get suspended=>_pausedByUser || _heldAtLaunch;
  set suspended(bool value) {
    _pausedByUser=value;
    _heldAtLaunch=false;
  }
  String? _take;
  // A short room number may resolve to a different canonical room. Bind
  // the file and writer to that identity without moving the saved task.
  String? _takeRoom;
  String get recordingRoomKey=>_takeRoom??room.id.key;
  // Only the current writer can lend its canonical room to player controls.
  // _takeRoom identifies an earlier file even during a subsequent start.
  Room? _writerRoom;
  String? _packing;
  bool _exportFailed=false;
  bool get exporting=>_packing!=null && phase==RecordPhase.stopping;
  bool get exportFailed=>_exportFailed && lastFile!=null;
  bool get _usesSlot=>running && !exporting;
  // Bind a tap in a live player before it can queue or fail its first
  // resolution. A task-centre restart deliberately resolves a fresh show.
  // Never keep a playlist, lease or signed media URL in the pending queue.
  Room? _capturedShow;
  String? _occurrenceDigest;
  String? _aliasDigest;
  void _bindShow(Room? room) {
    _capturedShow=room;
    _occurrenceDigest=room==null?null:_digest(room);
    _aliasDigest=room!=null && (room.id!=this.room.id || _recordKey(room)!=room.id)
        ?_resolvedIdentity(room):null;
  }
  // Douyu, Bilibili and SHOWROOM can keep the entry key on the room and
  // expose the confirmed full number as chatRoom. Never use an arbitrary
  // chat field, a user name or a previous file to establish equivalence.
  static RoomId _recordKey(Room room)=>const {'douyu','bilibili','showroom'}.contains(room.id.source)
      ?room.chatRoom:room.id;
  static Room _canonical(Room room) {
    // A verified RedNote chat successor is a broadcast, not an alternate
    // spelling of the saved channel. Keep its native occurrence checks.
    final key=_recordKey(room);
    if (key==room.id || room.lookupHint || room.finitePlayback) return room;
    return Room(key,name:room.name,title:room.title,userId:room.userId,status:room.status,
        broadcastId:room.broadcastId,started:room.started,listingNotice:room.listingNotice,
        facts:room.facts);
  }
  // The saved task keeps the short room number. A restarted resolver must
  // independently confirm the same full room, presenter and occurrence.
  // A prior file key alone cannot prove which show was interrupted.
  static String? _resolvedIdentity(Room room) {
    if (!room.hasCurrentAudience || room.lookupHint || room.finitePlayback ||
        room.streamOccurrence.isEmpty && room.started==null) return null;
    return _fingerprint([room.id.key,_recordKey(room).key,room.userId,room.facts?.anchorId??'',
      room.status.name,room.listingNotice?.name,room.streamOccurrence,room.started?.microsecondsSinceEpoch]);
  }

  bool _sameCapture(Room current) {
    if (room.timeshift!=null || current.timeshift!=null) {
      return FreshLine.sameVariant(room,current);
    }
    final previous=_capturedShow;
    if (previous==null) return true;
    if (_occurrenceDigest!=null && _occurrenceDigest!=_digest(current)) return false;
    if (_aliasDigest!=null && previous.id==room.id && _recordKey(previous)==previous.id) {
      return _aliasDigest==_resolvedIdentity(current);
    }
    // Older interrupted jobs may have only the take's full room key and
    // the digest above, which already covers that key AND the occurrence.
    if (previous.id==room.id && previous.id!=current.id && _occurrenceDigest!=null &&
        current.id.key==_takeRoom && current.hasCurrentAudience && !current.lookupHint &&
        !current.finitePlayback) {
      return (previous.userId.isEmpty || previous.userId==current.userId) &&
          (previous.started==null || previous.started==current.started);
    }
    return FreshLine.sameShow(previous,current) &&
        (current.userId.isEmpty || FreshLine.acceptsPresenter(previous,current));
  }
  static String? _digest(Room room) {
    final occurrence=room.streamOccurrence;
    if (occurrence.isEmpty) return null;
    return sha256.convert(utf8.encode(jsonEncode([room.id.key,occurrence]))).toString();
  }
  // Keep only comparison keys across a queue, a reconnect or an interrupted
  // launch. Match against the next response, never replay an old playlist.
  String? _audioDigest,_tierDigest,_levelDigest;
  static String _fingerprint(Object value)=>sha256.convert(utf8.encode(jsonEncode(value))).toString();
  static String? _readDigest(Object? value)=>
      value is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(value)?value:null;
  static String? _track(Line? line) {
    final audio=line?.audioIdentity;
    return audio==null?null:_fingerprint([audio.language,audio.name]);
  }
  static String _tier(Line line)=>_fingerprint([line.tierKey,line.audioOnly]);
  void _selectInput(Line? line,StreamInfo? playback,{bool follow=false}) {
    _audioDigest=_track(line);
    _tierDigest=follow && line!=null?_tier(line):null;
    final level=playback?.currentLevel;
    _levelDigest=follow && line!=null && level!=null && level.isNotEmpty?_fingerprint(level):null;
  }
  _Intent? _opening;
  final _refresh=_RecordRefresh();
  bool get _checkingLive=>_opening==_Intent.monitor;
  bool get startingManually=>phase==RecordPhase.starting && _opening==_Intent.user;
  bool get startingCapture=>startingManually ||
      phase==RecordPhase.starting && _opening==_Intent.resume;
  Object get captureAttempt=>(this,_ticket);
  // Never hold a background service for idle live checks, queues or a
  // long backoff. A short reconnect belongs to the current recording.
  bool get reconnecting {
    if (suspended || retries<=0 || queued) return false;
    if (phase==RecordPhase.starting) return _opening==_Intent.reconnect;
    final at=nextCheck;
    return phase==RecordPhase.waiting && at!=null &&
        at.difference(DateTime.now())<=const Duration(minutes:1);
  }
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
  bool _monitorAfterFlush=false;
  // Only a completed file in this connection sequence can turn a subsequent
  // offline response into a normal end. A file from yesterday cannot.
  bool _cleanEnd=false;
  int? _writtenChat;
  String? _chatIssue;
  CaptureChatStatus? get _liveChat {
    final handle=_handle;
    return handle is CaptureChatStatus?handle as CaptureChatStatus:null;
  }
  int? get writtenChat {
    final count=_liveChat?.chatEntries??_writtenChat;
    return count==null || count<0?null:count;
  }
  String? get chatIssue=>_liveChat?.chatWarning??_chatIssue;
  String? get recordedTrack {
    final live=_handle;
    return live is CaptureAudioStatus?(live as CaptureAudioStatus).recordedTrack:null;
  }
  int _ticket = 0;

  /// Buttons may be held down while a writer finishes or a retry starts.
  /// A routine poll and its next timer leave the same waiting actions in
  /// place. A new user request or an actual capture invalidates old menus.
  Object _waitingControls=Object();
  Object get controlStamp=>phase==RecordPhase.waiting && automatic && !suspended && !cancellable
      ?(_waitingControls,_exportFailed,_packing,lastFile):
          (this,_ticket,phase,_opening,queued,cancellable,suspended,automatic,nextCheck,
              _exportFailed,_packing,lastFile);

  int get bytes => _handle?.bytes ?? 0;
  double? get joinProgress {
    final handle=_handle;
    return handle is CaptureFinalization?(handle as CaptureFinalization).joinProgress:null;
  }
  bool get running =>
      phase == RecordPhase.starting ||
      phase == RecordPhase.recording ||
      phase == RecordPhase.stopping;
}

/// Recording is scoped to the application. Leaving or rearranging a room
/// doesn't transfer ownership of its capture or its optional chat subscription.
final class Recorder {
  Recorder(this.catalog, this.library, this.archive, this.chat,{this.owner=true,this.programmes});
  final List<Programme> Function(Room)? programmes;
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
  // Android has withdrawn the recording service. Preserve unrelated
  // schedules in memory and on disk, but don't start fresh writers or
  // remuxes until the application has returned to the foreground.
  bool _systemHold=false;
  // A terminal take can own the export slot before Android allows the
  // encoder to run again. Shutdown must also release this wait.
  Completer<void>? _encoderResume;
  void _wakeEncoder() {
    _encoderResume?.complete();
    _encoderResume=null;
  }

  // The service can be withdrawn immediately before process death. Keep
  // only real capture intents for the user's opt-in next-launch recovery.
  final _systemJobs=<RoomId>{};

  void interruptForSystem() {
    if (!owner || _disposed || _draining || _systemHold) return;
    _systemHold=true;
    _pollTimer?.cancel();
    unawaited(_closeMirror()?.catchError((Object _) {}));
    for (final task in tasks.toList()) {
      if (task.phase==RecordPhase.stopping) continue;
      if (task.running || task._checkingLive || _pending[task.room.id]?.intent==_Intent.reconnect) {
        if (_shouldResume(task)) _systemJobs.add(task.room.id);
        _endTask(task,userPause:false);
        // Resolving jobs have no writer to finish. A real writer rearms
        // its monitor only after the file has been flushed and released.
        if (!task.running) _waitForLive(task);
      }
    }
    _save();
  }

  void resumeAfterSystemInterruption() {
    if (!_systemHold || _disposed) return;
    _systemHold=false;
    _wakeEncoder();
    // Returning to this process is not a new launch. Manual captures stay
    // stopped. Independent monitors and queued requests can run again.
    if (_systemJobs.isNotEmpty) {
      _systemJobs.clear();
      _save();
    }
    if (_draining) return;
    _wake();
    unawaited(_recoverExports());
  }

  // One definition for the notification revision and its stop action.
  // Monitoring a host (including an in-flight poll) is not recording them.
  // Mirror capture has its own controls and is not advertised here.
  Set<Object> get notificationCaptures=>{
    for (final task in tasks)
      if (task.phase==RecordPhase.recording || task.startingCapture ||
          task.reconnecting || task._opening==_Intent.reconnect)
        task.captureAttempt,
    for (final due in _pending.values)
      if (due.intent!=_Intent.monitor && (due.task.queued || due.intent==_Intent.reconnect))
        due,
  };

  void stopNotificationCaptures(Set<Object> advertised) {
    if(!owner || _disposed || _draining || _systemHold) return;
    final live=notificationCaptures;
    if(live.length!=advertised.length || !live.containsAll(advertised)) return;
    for(final task in tasks.toList()) {
      final due=_pending[task.room.id];
      if(live.contains(task.captureAttempt) || due!=null && live.contains(due)) {
        stop(task,notify:false);
      }
    }
    _save();
    _wake();
  }
  // Incoming mirror video is a user-initiated writer, never a live task.
  // Track it during file finalization so exit and updates cannot interrupt it.
  Object? _mirrorWriter;
  Future<void> Function()? _finishMirror;
  Future<void>? _closingMirror;
  Future<void>? _closeMirror() {
    final finish=_finishMirror;
    if (finish==null) return null;
    return _closingMirror??=Future<void>.sync(finish);
  }
  Object? get mirrorWriter=>_mirrorWriter;
  int get activeRecordingCount=>tasks.where((t)=>t._usesSlot).length+(_mirrorWriter==null?0:1);
  bool trackMirror(Object ownerId,Future<void> Function() stop) {
    if (!owner || _disposed || _draining || _systemHold || _mirrorWriter!=null) return false;
    _mirrorWriter=ownerId;
    _finishMirror=stop;
    _closingMirror=null;
    _changed();
    return true;
  }
  void releaseMirror(Object ownerId) {
    if (!identical(ownerId,_mirrorWriter)) return;
    _mirrorWriter=null;
    _finishMirror=null;
    _closingMirror=null;
    _changed();
  }

  final ArchivePort archive;
  void Function(Room)? observed;
  void Function(Room,DateTime)? onObservation;
  void Function(Room,DateTime)? Function()? beginMonitorObservation;
  void _report(Room room,DateTime requested,void Function(Room,DateTime)? monitor) {
    // A reader cannot cancel the recording or suppress other readers.
    try { monitor?.call(room,requested); } on Exception { /* optional schedule */ }
    try { observed?.call(room); } on Exception { /* optional observer */ }
    try { onObservation?.call(room,requested); } on Exception { /* optional notification */ }
  }
  final Map<String, LiveChat> chat;
  final _updates = StreamController<void>.broadcast();
  Stream<void> get changes => _updates.stream;
  final _tasks = <RoomId, RecordTask>{};
  Iterable<RecordTask> get tasks => _tasks.values;
  RecordTask? operator [](RoomId id) => _tasks[id];
  RecordTask? activeFor(Room room) {
    if (!owner || _disposed) return null;
    final direct=_tasks[room.id];
    if (direct!=null && direct.cancellable) return direct;
    if (room.lookupHint || room.finitePlayback || room.status==Broadcast.offline) return null;
    final visible=RecordTask._canonical(room);
    for (final task in tasks) {
      final confirmed=task._writerRoom;
      if (confirmed==null || confirmed.id!=visible.id || !task._usesSlot || task._handle==null) continue;
      if (FreshLine.sameShow(confirmed,visible) && FreshLine.acceptsPresenter(confirmed,visible) &&
          (visible.streamOccurrence.isEmpty || visible.streamOccurrence==confirmed.streamOccurrence)) return task;
    }
    return null;
  }

  List<CapturedFile> files = [];
  OlderRecordingArchive? get older {
    final source=archive;
    return owner && source is OlderRecordingArchive?source as OlderRecordingArchive:null;
  }

  bool get importing=>_copyFinished!=null;
  bool get automaticExport {
    try {return library.remuxOnFinish;} catch (_) {return false;}
  }
  Completer<void>? _copyFinished;
  Future<ClipImportResult> importRecordings(RecordingSelection snapshot,Set<int> selected,
      ClipImportProgress update,bool Function() stop,{Map<int,int> positions=const {}}) async {
    if (importing || _disposed || _draining || _cleaning || !owner ||
        snapshot.destination!=storage?.folderPath || selected.isEmpty) {
      throw const Failure(Problem.unavailable,'录制库正在使用或位置有变，请重新预览');
    }
    final done=Completer<void>();
    _copyFinished=done;
    _changed();
    try {
      return await snapshot.copy(Set.unmodifiable(selected),update,()=>_draining || _disposed || stop(),
          Map<int,int>.unmodifiable(positions));
    } finally {
      _copyFinished=null;
      done.complete();
      if (!_disposed && !_draining) {
        await refresh();
        _changed();
      }
    }
  }

  int get usedBytes=>folderUsage.bytes;
  ({int count,int bytes}) get folderUsage {
    final disk=storage;
    final folder=disk?.folderPath;
    final counted=<String>{};
    var total=0,count=0;
    for (final file in files) {
      final take=file.id.split('.').first;
      if (disk is ArchiveRetention && folder!=null && !disk.inFolder(take,folder)) continue;
      count++;
      total+=file.size;
      if (file.transcript!=null && counted.add(take)) {
        total+=file.transcript!.bytes;
      }
    }
    return (count:count,bytes:total);
  }

  Future<String?> exportTranscript(CapturedFile file,Future<String?> Function(Uri) save) {
    final storage=archive;
    if (storage is! TranscriptArchive || file.transcript==null) {
      throw const Failure(Problem.unavailable,'没有可导出的录制弹幕');
    }
    return hold(file,() async {
      final source=await (storage as TranscriptArchive).transcriptFor(file);
      return save(source);
    });
  }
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
    final ordered=byTake.values.toList();
    // Older copies predate originalOrder. Use one ordering rule per group
    // so mixing an older library with a new import remains transitive.
    final originalOrder=ordered.every((file)=>file.importOrder.isNotEmpty);
    ordered.sort((a,b) {
      final order=originalOrder?a.importOrder.compareTo(b.importOrder):a.created.compareTo(b.created);
      return order!=0?order:a.id.compareTo(b.id);
    });
    return ordered;
  }

  final converting=<String>{};
  String? _encoding;
  bool processing(CapturedFile item)=>_encoding==item.id;
  bool processingTask(RecordTask t)=>t.exporting && _encoding==t.lastFile;
  // Failure to read a list must not turn it into an empty list on the
  // next timer tick. Isolate the two stores so a bad job cannot prevent
  // recovery of an already sealed video (or vice versa).
  final _unreadableLists=<String>{};
  final _unknownJobs=<Object?>[];
  final _unknownExports=<Object?>[];
  String? get recoveryWarning {
    if (_unreadableLists.isNotEmpty) return '部分录制清单读取失败，原数据已保留，对应更改仅本次有效';
    if (_unknownJobs.isNotEmpty || _unknownExports.isNotEmpty) return '已跳过异常录制记录，保留原数据，暂停自动清理';
    return null;
  }

  List<Object?> _readList(String key) {
    try {
      final value=library.preference(key);
      if (value==null) return const [];
      if (value is List<Object?>) return value;
    } catch (_) {
      // In particular, malformed JSON must not block the first window.
    }
    _unreadableLists.add(key);
    return const [];
  }

  final _pendingMp4=<String>{};
  bool _pendingListDirty=false;
  static const _pendingWarning='待转封装清单未保存，原片保留';
  final _deletingTakes=<String>{};
  bool changingTake(String id) {
    final key=id.split('.').first;
    return _deletingTakes.contains(key) || converting.any((active)=>active.startsWith(key+'.')) ||
        tasks.any((task)=>task._handle!=null && task._take==key);
  }
  // Old installations stored only file ids in preferences. New takes carry
  // a separate publication receipt, which binds a job to one exact source.
  bool needsExport(CapturedFile file)=>file.pendingRemux || _pendingMp4.contains(file.id);
  final _attemptedExports=<String>{};
  final _exportErrors=<String,String>{};
  String? exportError(CapturedFile file)=>_exportErrors[file.id];
  bool _resumeExports=false;
  Future<void> _encoder=Future.value();
  final _endedJobs=<RoomId>{};
  bool _recovering=false,_cleaning=false;
  Timer? _retention;
  final _held=<String,int>{};
  ArchiveStorage? get storage=>archive is ArchiveStorage?archive as ArchiveStorage:null;
  bool get cleanupAllowed {
    final path=storage?.folderPath;
    return owner && recoveryWarning==null && path!=null && path.isNotEmpty && library.preference('enableCacheLimit')==true &&
        library.preference('recordCleanupConsent')==path;
  }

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
  bool _protect(String id)=>_held.containsKey(id) || _pendingMp4.contains(id) || _exportErrors.containsKey(id) ||
      tasks.any((task)=>task.exportFailed && task.lastFile==id) ||
      changingTake(id) || _disposed || _draining || _systemHold;

  Future<ArchiveCleanup?> previewCleanup() async {
    final disk=storage;
    if(disk==null || !owner || _cleaning || importing || _disposed || _draining) return null;
    final plan=await disk.previewCleanup(_protect);
    return ArchiveCleanup(plan.folder,plan.count,plan.bytes,() async {
      if(_cleaning || importing || _disposed || _draining) return 0;
      _cleaning=true;
      try {
        final removed=await plan.apply();
        if(removed>0 && !_disposed) await _reconcileFiles(plan.removedIds);
        return removed;
      } finally { _cleaning=false; }
    },removedIds:plan.removedIds);
  }

  Future<void> _reconcileFiles(Set<String> removed) async {
    // Inspect the operation receipt before refreshing. Other libraries
    // can be offline and a concurrent refresh can supersede this scan.
    var changed=false;
    for(final task in tasks) {
      final id=task.lastFile;
      if(id==null || !removed.contains(id) || task._packing!=null || task.exportFailed) continue;
      if(task._take==id.split('.').first) task._take=null;
      task.lastFile=null;
      if(task.phase==RecordPhase.saved) task.phase=task.automatic?RecordPhase.waiting:RecordPhase.idle;
      changed=true;
    }
    _attemptedExports.removeAll(removed);
    if (changed) _save();
    await _scanFiles();
  }

  void _scheduleRetention() {
    if (!owner) return;
    _retention?.cancel();
    if(_disposed || _draining || storage==null || !cleanupAllowed) return;
    _retention=Timer.periodic(const Duration(minutes:1),(_)=>unawaited(_prune()));
  }
  Future<void> _prune() async {
    final plan=storage;
    if(plan==null || _disposed || _draining || _systemHold || _cleaning || importing || !cleanupAllowed) return;
    _cleaning=true;
    final ceiling=policy.number('maxCacheMB');
    final root=plan.folderPath;
    try {
      bool protect(String id)=>_protect(id) || !cleanupAllowed || plan.folderPath!=root ||
          policy.number('maxCacheMB')!=ceiling;
      final batch=plan is ArchiveRetention
          ?await plan.prepareRetention(ceiling*1024*1024,protect):null;
      final removed=batch==null?await plan.prune(ceiling*1024*1024,protect):await batch.apply();
      if(removed==0 || _disposed) return;
      await _reconcileFiles(batch?.removedIds??const <String>{});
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
  Future<void>? _exit;
  Future<void> prepareExit() {
    if (!owner || _disposed) return Future.value();
    return _exit??=_prepareExit();
  }

  Future<void> _prepareExit() async {
    _draining=true;
    _wakeEncoder();
    _retention?.cancel();
    _pollTimer?.cancel();
    _endedJobs.addAll(tasks.where(_shouldResume).map((t)=>t.room.id));
    for (final task in tasks.toList()) {
      if (task.phase==RecordPhase.stopping) continue;
      if (task.running || task._checkingLive) _endTask(task,userPause:false);
    }
    _save();
    final stopping=_closeMirror();
    await Future.wait([..._finishing,_encoder,?stopping,?_copyFinished?.future]);
    if (_draining && !_disposed) _save();
  }
  void cancelExit() {
    if (!owner || _disposed || !_draining) return;
    _exit=null;
    _draining=false;
    _endedJobs.clear();
    _save();
    _scheduleRetention();
    unawaited(_recoverExports());
    for(final t in tasks) {
      if (!t.automatic || t.suspended || _pending.containsKey(t.room.id)) continue;
      if (t.phase==RecordPhase.stopping) {
        // The desktop close deadline can expire before the last flush.
        // Keep its slot until completion, then restore the live check.
        t._monitorAfterFlush=true;
      } else if (!t.running) {
        _waitForLive(t);
      }
    }
    _wake();
  }
  int _scan = 0;
  void _changed() {
    if (_disposed) return;
    if (tasks.any((t) => t._usesSlot)) {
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

  // A user stop is final even if the process dies while the writer is
  // flushing. An app exit snapshots the intent *before* asking it to stop.
  // A live check has no permission to become a manual recording on restart.
  bool _shouldResume(RecordTask task) {
    if (task.suspended) return false;
    if (_endedJobs.contains(task.room.id) || _systemJobs.contains(task.room.id)) return true;
    if (task.phase==RecordPhase.recording) return true;
    if (task.phase==RecordPhase.starting) return !task._checkingLive;
    final job=_pending[task.room.id];
    return job!=null && job.intent!=_Intent.monitor && _owns(task,job.ticket);
  }

  void _save() {
    if (!owner) return;
    try {
      if (!_unreadableLists.contains('recordJobs')) library.setPreference('recordJobs', [
      for (final t in tasks)
        {
          'room': t.room.toJson(),
          // Channel snapshots deliberately omit the visit. This private job
          // keeps only its time range, never a guide URL or catch-up id.
          if (t.room.timeshift case final show?) 'programmeUs':[
            show.start.microsecondsSinceEpoch,show.end.microsecondsSinceEpoch,
          ],
          'auto': t.automatic,
          'file': t.lastFile,
          'open':_shouldResume(t),
          if (_shouldResume(t)) ...{
            if (t._capturedShow!=null) ...{
              'boundShow':true,
              if (t._occurrenceDigest!=null) 'occurrenceDigest':t._occurrenceDigest,
              if (t._aliasDigest!=null) 'resolvedShowDigest':t._aliasDigest,
            },
            if (t._audioDigest!=null) 'audioDigest':t._audioDigest,
            if (t._tierDigest!=null) 'tierDigest':t._tierDigest,
            if (t._levelDigest!=null) 'levelDigest':t._levelDigest,
          },
          // A queued MP4 job also uses stopping in the UI. Only a writer
          // still owns unflushed media. Export recovery uses its own receipt.
          'writing':t._handle!=null,
          'paused':t._pausedByUser,
          if (t._take!=null) 'take':t._take,
          if (t._takeRoom!=null) 'takeRoom':t._takeRoom,
          if (t.exportFailed) 'exportFailed':true,
          if(t.lastFailure!=null) 'lastFailure':t.lastFailure!.name,
          if(t.lastFailure==Problem.offline && t.failureDetail==_showChanged) 'showChanged':true,
          if(t.failedAt!=null) 'failedAt':t.failedAt!.millisecondsSinceEpoch,
          if(t.quality!=null) 'quality':t.quality,
          if(t.recordMessages!=null) 'recordChat':t.recordMessages,
        },
        ..._unknownJobs,
      ]);
      storageWarning=null;
    } catch (_) {
      storageWarning='任务状态保存失败，请检查剩余磁盘空间';
    }
    _savePendingExports();
    _changed();
  }

  Set<String> get recordSources=>{for(final site in catalog.all)
    if(site.capabilities.contains(Capability.playback)) site.id};

  void attachImported() {
    if (!owner) return;
    if(_disposed) return;
    final all=_readList('recordJobs');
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

  Room _readJobRoom(Json item) {
    final channel=Room.read(item['room'] as Json);
    if (!item.containsKey('programmeUs')) return channel;
    if (item['programmeUs'] case [int start,int end] when channel.id.source=='iptv' && end>start) {
      return channel.atProgramme(Programme(DateTime.fromMicrosecondsSinceEpoch(start),
          DateTime.fromMicrosecondsSinceEpoch(end),''));
    }
    // Preserve a damaged row with the other unreadable jobs. Never let
    // invalid catch-up data silently request the live channel.
    throw const FormatException('录制节目时间无效');
  }

  void restore() {
    if (!owner || _disposed || _draining) return;
    final interrupted=<RecordTask>{};
    final restored=<RecordTask>[];
    _unknownExports.clear();
    _unknownJobs.clear();
    for (final id in _readList('recordPendingMP4')) {
      if (id is String && id.isNotEmpty) {
        _pendingMp4.add(id);
      } else {
        _unknownExports.add(id);
      }
    }
    for (final item in _readList('recordJobs')) {
      if (item is! Json) {
        _unknownJobs.add(item);
        continue;
      }
      try {
        final room = _readJobRoom(item);
        if (_tasks.containsKey(room.id)) continue;
        final task = RecordTask(room);
        task.lastFile = item['file'] as String?;
        final take=item['take'];
        if (take is String && RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(take)) task._take=take;
        final takeRoom=item['takeRoom'];
        if (takeRoom is String && takeRoom.startsWith(room.id.source+':') &&
            takeRoom.length>room.id.source.length+1 &&
            (task._take!=null || task.lastFile!=null)) task._takeRoom=takeRoom;
        task._exportFailed=item['exportFailed']==true && task.lastFile!=null;
        task.automatic=item['auto']==true;
        task.suspended=item['paused']==true;
        task.lastFailure=Problem.values.asNameMap()[item['lastFailure']];
        if (task.lastFailure==Problem.offline) {
          task.failureDetail=item['showChanged']==true?_showChanged:'主播未开播';
        }
        final stamp=item['failedAt'];
        if(stamp is int && stamp>0 && stamp<=8640000000000000) {
          task.failedAt=DateTime.fromMillisecondsSinceEpoch(stamp);
        }
        if(RecordingPolicy.qualities.contains(item['quality'])) task.quality=item['quality'] as String;
        if(item['recordChat'] is bool) task.recordMessages=item['recordChat'] as bool;
        if (item['open']==true && !task.suspended) {
          // Keep the show constraint through a restart without persisting
          // a stream address or injecting occurrence ids into room records.
          if (item['boundShow']==true) {
            task._capturedShow=room;
            task._occurrenceDigest=RecordTask._readDigest(item['occurrenceDigest']);
            task._aliasDigest=RecordTask._readDigest(item['resolvedShowDigest']);
          }
          task._audioDigest=RecordTask._readDigest(item['audioDigest']);
          task._tierDigest=RecordTask._readDigest(item['tierDigest']);
          task._levelDigest=RecordTask._readDigest(item['levelDigest']);
          interrupted.add(task);
          task.phase=RecordPhase.failed;
          task.note=item['writing']==true?'上次录制中断，请查看录制文件':'已恢复任务，等待手动继续';
        } else if (task.automatic && !task.suspended) {
          task.phase = RecordPhase.waiting;
        } else if (item['writing']==true || task.lastFile?.endsWith('.part')==true) {
          task.phase=RecordPhase.failed;
          task.note=task.failureDetail??'上次录制中断，请查看录制文件';
        } else if(task.exportFailed || task.lastFailure!=null && !task.suspended) {
          task.phase=RecordPhase.failed;
          task.note=task.exportFailed?'MP4 转封装未完成，已保留原片':task.failureDetail??'上次录制未完成，可查看原因';
        } else if (task.lastFile != null) {
          task.phase = RecordPhase.saved;
        }
        _tasks[room.id] = task;
        restored.add(task);
      } catch (_) {
        _unknownJobs.add(item);
      }
    }
    _scheduleRetention();
    unawaited(_recoverExports());
    for(final t in restored) {
      if(t.suspended) continue;
      if(policy.resume && interrupted.contains(t)) {
        t._launchPending=true;
        _request(t,_Intent.resume);
      } else if(t.automatic) {
        if(policy.resume) {
          // A disabled global poller is not a deliberate pause of every
          // room. Re-enabling live checks must find these waiting jobs.
          if (policy.polling) {
            t._launchPending=true;
            _request(t,_Intent.monitor);
          }
        } else {
          // Holding on this launch is not a user pause. A later settings
          // change must not make it permanent by saving every other task.
          t._heldAtLaunch=true;
          t.note='已恢复任务，等待手动继续';
        }
      }
    }
    _changed();
  }

  Future<void> _recoverExports() async {
    if (_disposed || !owner) return;
    _resumeExports=true;
    await refresh();
  }

  // Only the scan that published the current list may start automatic work.
  // A foreground refresh winning the startup race must also wake this loop.
  // Re-read the latest list after each conversion, not a stale snapshot of
  // files that may have been removed or moved while waiting for an encoder.
  Future<void> _drainExports() async {
    if (!_resumeExports || _recovering || _disposed || _draining || !owner) return;
    _recovering=true;
    try {
      while (!_disposed && !_draining && !_systemHold && automaticExport) {
        final file=files.where((f)=>(!f.incomplete || f.recoveryBytes>0 && f.pendingRemux) &&
            !f.id.endsWith('.mp4') && needsExport(f) && !changingTake(f.id) &&
            !_attemptedExports.contains(f.id)).firstOrNull;
        if (file==null) return;
        await _convert(file,automatic:true);
      }
    } finally {
      _recovering=false;
    }
  }

  void _rememberExport(String id,bool pending) {
    final changed=pending?_pendingMp4.add(id):_pendingMp4.remove(id);
    if (changed) _pendingListDirty=true;
    _savePendingExports();
  }

  // A failed preference write must not be hidden by the next task save.
  // Keep the exact pending set in memory and retry it with that checkpoint.
  void _savePendingExports() {
    if (!_pendingListDirty || _unreadableLists.contains('recordPendingMP4')) return;
    try {
      library.setPreference('recordPendingMP4',[..._pendingMp4,..._unknownExports]);
      _pendingListDirty=false;
      if (storageWarning==_pendingWarning) storageWarning=null;
    } catch (_) {storageWarning=_pendingWarning;}
  }

  Future<void> refresh() async { await _scanFiles(); }
  Future<bool> refreshFiles()=>_scanFiles();

  Future<bool> _scanFiles() async {
    if(!owner || _disposed) return false;
    final token=++_scan;
    try {
      final next=await archive.list();
      if(_disposed || _scan!=token) return false;
      files=next;
      if (_reconcileTakes(next)) { _save(); } else { _changed(); }
      unawaited(_drainExports());
      return true;
    } catch (_) {
      if(!_disposed) _changed();
      return false;
    }
  }

  // Filename timestamps and host labels are not sufficient to associate
  // simultaneous recordings. Only a saved take and matching room may win.
  bool _reconcileTakes(List<CapturedFile> snapshot) {
    final open={for (final t in tasks)
      if (t._take!=null && t._handle==null && t._packing==null) t._take!:t};
    if (open.isEmpty) return false;
    // A conflicting sibling shares the take's metadata. Only a verified
    // recovery output may outrank a still-present interrupted original.
    int priority(CapturedFile item)=>needsExport(item)?4:item.recovered?3:
        item.incomplete?2:item.id.endsWith('.mp4')?1:0;
    final preferred=<RecordTask,CapturedFile>{};
    for (final item in snapshot) {
      final task=open[item.id.split('.').first];
      if (task==null || task.recordingRoomKey!=item.roomKey) continue;
      final old=preferred[task];
      if (old==null || priority(item)>priority(old)) {
        preferred[task]=item;
      }
    }
    var changed=false;
    for (final entry in preferred.entries) {
      final task=entry.key,file=entry.value;
      // A failed encoder may have encountered an unrelated same-name MP4.
      // Keep the source selected until the encoder confirms its own output.
      if (task.exportFailed && task.lastFile!=file.id) continue;
      if (task.lastFile!=file.id) {
        task.lastFile=file.id;
        changed=true;
      }
      if (file.incomplete || needsExport(file)) continue;
      task._take=null;
      if (task.phase==RecordPhase.failed && task.lastFailure==null) {
        task.phase=RecordPhase.saved;
        task.note=file.recovered?'来自中断录制，尾部可能不完整':null;
      }
      changed=true;
    }
    return changed;
  }

  final _pending=<RoomId,_Due>{};
  // Cancellation revokes a request's authority immediately. The provider
  // may still be finishing it, so keep counting it against the resolver cap.
  int _resolving=0,_queueOrder=0;
  int get _freeSlots=>policy.maximum-tasks.where((t)=>t._usesSlot).length;
  bool get atCapacity=>_freeSlots<=0;

  // A live check has no claim to the last writer. A user-started recording
  // or a due recovery can arrive while the check is awaiting its provider.
  bool get _monitorCanWrite {
    final now=DateTime.now();
    final waiting=_pending.values.where((job)=>job.intent!=_Intent.monitor &&
        !job.at.isAfter(now) && _owns(job.task,job.ticket)).length;
    return _freeSlots>waiting;
  }
  bool _pumpPosted=false;
  void _wake() {
    if(_disposed || _draining || _systemHold || _pumpPosted) return;
    _pumpPosted=true;
    scheduleMicrotask(() {
      _pumpPosted=false;
      if(!_disposed && !_draining && !_systemHold) _dispatch();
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
    _pending[task.room.id]=_Due(task,kind,at,task._ticket,++_queueOrder);
    task.phase=RecordPhase.waiting;
    task.queued=kind!=_Intent.monitor && delay==Duration.zero;
    task.nextCheck=delay==Duration.zero?null:at;
    _wake();
  }

  void _dispatch() {
    _pollTimer?.cancel();
    _pollTimer=null;
    if(_pending.isEmpty) return;
    final now=DateTime.now();
    final waiting=_pending.values.toList()..sort((a,b) {
      final urgent=a.priority.compareTo(b.priority);
      if (urgent!=0) return urgent;
      final time=a.at.compareTo(b.at);
      return time!=0?time:a.order.compareTo(b.order);
    });
    var space=_freeSlots;
    var checks=tasks.where((t)=>t._checkingLive).length;
    var pendingChanged=false;
    DateTime? first;
    for(final job in waiting) {
      final t=job.task;
      if(_pending[t.room.id]!=job) continue;
      if(!_owns(t,job.ticket) || t.running || t._checkingLive ||
          job.intent==_Intent.monitor && (!t.automatic || t.suspended || !policy.polling)) {
        _drop(t);
        continue;
      }
      if(job.at.isAfter(now)) {
        if(first==null || job.at.isBefore(first)) first=job.at;
        continue;
      }
      final monitor=job.intent==_Intent.monitor;
      if(space<=0 || _resolving>=RecordingPolicy.resolutionLimit || monitor && checks>=space) {
        if(t.nextCheck!=null || !monitor && !t.queued) {
          t.queued=!monitor;
          t.nextCheck=null;
          pendingChanged=true;
        }
        continue;
      }
      if(monitor) { checks++; } else { space--; }
      _drop(t);
      unawaited(_connect(t,job.intent));
    }
    if(pendingChanged) _changed();
    if(first!=null) _pollTimer=Timer(first.difference(now),_wake);
  }

  bool _owns(RecordTask task,int ticket)=>!_disposed &&
      identical(_tasks[task.room.id],task) && task._ticket==ticket;

  void _cancelCheck(RecordTask task) {
    if (!task._checkingLive) return;
    task._ticket++;
    task._launchPending=false;
    task._opening=null;
    task.phase=RecordPhase.waiting;
  }

  void optionsChanged(String key) {
    if (!owner) return;
    if(key=='enableCacheLimit' || key=='recordSavePath' || key=='maxCacheMB') _scheduleRetention();
    if (key=='remuxMP4') unawaited(_recoverExports());
    if(key=='enable_polling' || key=='live_check_interval' || key=='enable_backoff' ||
        key=='max_check_interval') {
      final enabled=policy.polling;
      for(final t in tasks) {
        if(!t.automatic || t.suspended) continue;
        if(!enabled) {
          _cancelCheck(t);
          if (_pending[t.room.id]?.intent==_Intent.monitor) t._launchPending=false;
        }
        if(t.running || t._checkingLive) continue;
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
    if (key=='autoReconnect' && !policy.retry || key=='default_quality' ||
        key=='recorder_prefer_best_stream') {
      for (final task in tasks) { task._refresh.clear(); }
    }
    final cancel=key=='autoReconnect' && !policy.retry?_Intent.reconnect:
        key=='auto_start_on_boot' && !policy.resume?_Intent.resume:null;
    if(cancel!=null) {
      for(final task in tasks) {
        final pending=_pending[task.room.id];
        final launch=cancel==_Intent.resume && task._launchPending;
        if (task._opening!=null && (task._opening==cancel || launch)) {
          // A late resolver must not create a writer after the toggle.
          task._ticket++;
          task._opening=null;
        } else if (pending!=null && (pending.intent==cancel || launch)) {
          _drop(task);
        } else {
          continue;
        }
        task._launchPending=false;
        task.retries=0;
        _restingPhase(task);
        if (cancel==_Intent.resume) {
          task._heldAtLaunch=task.automatic;
          task.note='已恢复任务，等待手动继续';
        } else {
          _waitForLive(task);
        }
      }
    }
    _save();
    _wake();
  }

  // A short reconnect can finish (or be cancelled) while the previous
  // take is still waiting for the encoder. Its file now owns the controls.
  void _restingPhase(RecordTask task) {
    task.phase=task._packing!=null?RecordPhase.stopping:
        task.exportFailed || task.lastFile?.endsWith('.part')==true?RecordPhase.failed:
        task.lastFile==null?RecordPhase.idle:RecordPhase.saved;
  }

  void _resumeMonitor(RecordTask task) {
    if (!task._monitorAfterFlush || task.exporting) return;
    task._monitorAfterFlush=false;
    _waitForLive(task);
  }

  void _waitForLive(RecordTask t) {
    t._launchPending=false;
    if(!t.automatic || t.suspended || _draining || _disposed) return;
    if (t.exporting) {
      t._monitorAfterFlush=true;
      return;
    }
    t.phase=RecordPhase.waiting;
    if(!policy.polling) return;
    _request(t,_Intent.monitor,delay:policy.nextDelay(t._misses));
    t._misses=(t._misses+1).clamp(0,20);
  }

  void automatic(Room room,bool value) {
    if (!owner) return;
    if(_disposed || _draining) return;
    final t=_tasks.putIfAbsent(room.id,()=>RecordTask(room));
    if (t._checkingLive || _pending[room.id]?.intent==_Intent.monitor) t._launchPending=false;
    t._waitingControls=Object();
    t.automatic=value;
    t.suspended=false;
    // The slot is held until the writer flushes. Apply the last switch
    // value at release, even if the stop itself was requested by the user.
    if (t.phase==RecordPhase.stopping) t._monitorAfterFlush=value;
    t._misses=0;
    if(value && !policy.polling) {
      library.setPreference('enable_polling',true);
      optionsChanged('enable_polling');
    }
    if(!value) {
      // Never delete the task or terminate a recording already in progress.
      _systemJobs.remove(room.id);
      _cancelCheck(t);
      if(_pending[room.id]?.intent==_Intent.monitor) _drop(t);
      if(!t.running && !_pending.containsKey(room.id)) {
        _restingPhase(t);
        t.note='开播自动录制已关闭，任务保留';
      }
    } else if(!t.running && !t._checkingLive && !_pending.containsKey(room.id)) {
      t.note=null;
      _request(t,_Intent.monitor);
    }
    _save();
    _wake();
  }

  void customize(Room room,{required String? quality,required bool? messages}) {
    if (!owner) return;
    final t=_tasks.putIfAbsent(room.id,()=>RecordTask(room));
    if (t.quality!=quality) t._refresh.clear();
    t.quality=RecordingPolicy.qualities.contains(quality)?quality:null;
    t.recordMessages=messages;
    _save();
  }

  Future<void> check() async {
    if(_disposed || _draining || _systemHold || !policy.polling) return;
    for(final t in tasks) {
      if(t.automatic && !t.suspended && !t.running && !t._checkingLive &&
          (_pending[t.room.id]?.intent??_Intent.monitor)==_Intent.monitor) {
        t._launchPending=false;
        t._misses=0;
        _request(t,_Intent.monitor);
      }
    }
    _changed();
  }

  Future<void> start(Room room,{Line? selected,StreamInfo? playback,bool scheduled=false,
      bool fromPlayer=false}) async {
    if (!owner) return;
    if(_disposed || _draining) return;
    final existing=_tasks[room.id];
    // A second start must not replace the selected programme or move an
    // already queued request to the back of the line.
    if(existing?._handle!=null || activeFor(room)!=null ||
        scheduled && (existing==null || existing._checkingLive ||
        !existing.automatic || existing.suspended || !policy.polling ||
        (_pending[room.id]?.intent??_Intent.monitor)!=_Intent.monitor)) return;
    final presented=playback?.room??room;
    if (!scheduled && (!matchesPlayerRoom(room,presented) ||
        playback!=null && selected!=null && !playback.lines.contains(selected))) {
      if (existing!=null) {
        existing.note='录制房间已变化，请重新选择';
        _changed();
      }
      return;
    }
    final t=existing??(_tasks[room.id]=RecordTask(room));
    t._launchPending=false;
    _cancelCheck(t);
    _drop(t);
    t._waitingControls=Object();
    final chosen=!scheduled && (fromPlayer || selected!=null || playback!=null)
        ? _liveSelection(presented)??_liveSelection(room) : null;
    t.room=chosen??room;
    t._bindShow(chosen);
    t._selectInput(scheduled?null:selected,playback,
        follow:t.quality==null && !policy.enabled('recorder_prefer_best_stream'));
    t.suspended=false;
    t._misses=t.retries=0;
    t.note=null;
    final intent=scheduled?_Intent.monitor:_Intent.user;
    if(_systemHold || atCapacity || scheduled && !_monitorCanWrite ||
        _resolving>=RecordingPolicy.resolutionLimit ||
        _pending.values.any((j)=>j.manual && j.task.queued)) {
      // A queued request resolves a fresh stream after getting a slot.
      _request(t,intent);
      _save();
      return;
    }
    await _connect(t,intent,selected:selected,playback:playback);
  }

  Future<_RecordSource> _source(RecordTask task,int ticket,
      {Line? selected,StreamInfo? playback}) async {
    var room=task.room;
    // Rehydrate on demand so startup need not read every stored guide.
    // Missing entries still allow time-based playback. An id-based station
    // rejects the empty id in Station.playback instead of falling back to live.
    final slot=room.timeshift;
    if (slot!=null && slot.catchupId.isEmpty && slot.name.isEmpty && programmes!=null) {
      final matches=programmes!(room).where(slot.sameSlot).take(2).toList();
      if (matches.length==1) room=room.atProgramme(matches.single);
    }
    final site=catalog.lookup(room.id.source,Capability.playback);
    final revision=catalog.profileRevision?.call(site.id);
    const wait=Duration(seconds:20);
    void current() {
      if(!_owns(task,ticket) || _draining || _systemHold) throw const Failure(Problem.cancelled,'已取消');
      if(revision!=catalog.profileRevision?.call(site.id)) {
        throw const Failure(Problem.cancelled,'账号已更改，请重新开始录制');
      }
    }
    current();
    final audio=task._audioDigest;
    bool matchesAudio(Line line)=>audio==null || RecordTask._track(line)==audio;
    final follow=task.quality==null && !policy.enabled('recorder_prefer_best_stream');
    if (task._opening==_Intent.reconnect) {
      final ready=task._refresh.consume(this,task,revision);
      if (ready!=null && matchesAudio(ready.line)) return ready;
    } else { task._refresh.clear(); }
    final codec=policy.codec;
    final preferred=task.quality??policy.quality;
    _RecordSource choice(Room room,Line line,StreamInfo? media) {
      // Recorder and decoder have separate lifetimes. Never send a local
      // playlist to the recorder or append audio fragments to video bytes.
      if(line.hlsPair!=null && archive is! PairedHlsArchive) {
        final source=media;
        final index=source?.lines.indexOf(line)??-1;
        if(source==null || index<0) {
          throw const Failure(Problem.unsupported,'此清单的音频与视频分离，请选择包含声音的录制线路');
        }
        final (direct,slot)=source.forExternal(index);
        media=direct;
        line=direct.lines[slot];
      }
      if (!matchesAudio(line)) {
        throw const Failure(Problem.unsupported,'原录制音轨已不可用，请重新选择音轨');
      }
      return (room:room,line:line,media:media,revision:revision,codec:codec,quality:preferred);
    }
    Room? checked;
    Future<_RecordSource> openLine(Room owner,Line line,StreamInfo? before) async {
      if (owner.roomRecording || task._checkingLive && owner.status==Broadcast.unknown &&
          (checked?.status!=Broadcast.live || checked?.id!=owner.id)) {
        throw const Failure(Problem.offline,'等待主播开播');
      }
      if (line.needsAssembly) throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
      current();
      // A newly resolved short number can be canonicalised. A supplied
      // playback, however, must belong to the room for which it was offered.
      if (owner.id.source != room.id.source || playback != null && playback.room.id != room.id ||
          before != null && before.room.id != owner.id) {
        throw const Failure(Problem.cancelled,'录制房间已变化，请重新选择');
      }
      if (!FreshLine.due(line,DateTime.now())) return choice(owner,line,before);
      // A recording opens a different connection, even if the picture is
      // still playing successfully on the original address.
      final hit=await FreshLine.reopen(site,owner,line,codec,before:before,exact:false);
      current();
      return choice(hit.media.room,hit.line,hit.media);
    }
    final monitor=task._checkingLive?beginMonitorObservation?.call():null;
    if(task._checkingLive && site is StatusSource) {
      final requested=DateTime.now();
      final Room status;
      try {
        final request=site is LiveCheckSource
            ?(site as LiveCheckSource).checkLive(room):(site as StatusSource).status(room);
        status=await request.timeout(wait);
      } on Failure catch (error) {
        // An incomplete status response is not proof that a saved room
        // stopped supporting capture. Keep the ordinary live-check delay.
        if (error.kind!=Problem.malformed || error.httpStatus!=null) rethrow;
        throw Failure(Problem.unavailable,error.description);
      } on FormatException {
        throw const Failure(Problem.unavailable,'开播状态读取失败，稍后再查');
      }
      current();
      if(status.id==room.id) task.room=room=status;
      if (status.id==room.id && !status.lookupHint && status.status!=Broadcast.unknown) {
        // A confirmed end is just as important as the next successful live
        // check. A failed status lookup supplies no state to the tracker.
        checked=status;
        _report(status,requested,monitor);
      }
      if(status.status==Broadcast.offline || status.status==Broadcast.replay ||
          status.listingNotice==ListingNotice.carousel) {
        throw const Failure(Problem.offline,'等待主播开播');
      }
    }
    // A consumer-owned playlist is never a transferable recording URL.
    // Reopen it against the same studio even when "prefer best" is off.
    final supplied=selected?.lease is DedicatedInput?selected:
        playback?.lines.where((line)=>line.lease is DedicatedInput).firstOrNull;
    if (supplied!=null) {
      final owner=playback?.room??room;
      if (owner.id!=room.id || owner.id.source!=site.id ||
          !FreshLine.acceptsPresenter(room,owner) ||
          room.broadcastId.isNotEmpty && owner.broadcastId!=room.broadcastId) {
        throw const Failure(Problem.cancelled,'录制房间已变化，请重新选择');
      }
      final hit=await FreshLine.reopenDedicated(site,owner,supplied);
      try {
        current();
        return choice(hit.media.room,hit.line,hit.media);
      } catch (_) {
        FreshLine.abandonUnused(hit.media);
        rethrow;
      }
    }
    if(selected!=null && (playback==null || !policy.enabled('recorder_prefer_best_stream')) &&
        task.quality==null) return openLine(playback?.room??room,selected,playback);
    final resolvedAt=DateTime.now();
    var media=playback??await FreshLine.bounded(site is PreferredPlayback
        ?site.resolveWith(room,codec):site.resolve(room),wait);
    try {
      current();
    } catch (_) {
      if (playback==null) FreshLine.abandonUnused(media);
      rethrow;
    }
    // Only a newly resolved programme can supersede a status sample.
    // A supplied player, a reused status result or a new URL for the same
    // show must never be reported as a newer independent observation.
    final actual=media.room;
    if (task._checkingLive && playback==null && actual.id==task.room.id && !actual.lookupHint &&
        actual.status==Broadcast.live && actual.listingNotice!=ListingNotice.carousel &&
        (checked==null || !identical(checked,actual) && (
            actual.liveOccurrence.isNotEmpty && actual.liveOccurrence!=checked.liveOccurrence ||
            actual.started!=null && checked.started!=null && actual.started!.isAfter(checked.started!)))) {
      _report(actual,resolvedAt,monitor);
    }
    if(media.levels.length>1 && site is VariantSource) {
      final level=follow?task._levelDigest:null;
      final requested=level==null?null:media.levels.keys.where((id)=>
          !media.unavailableLevels.contains(id) && !media.levelNotes.containsKey(id) &&
          RecordTask._fingerprint(id)==level).firstOrNull;
      final key=requested??QualityOrder.initialLevel(media,task.quality??policy.quality,codec);
      if(key!=null && key!=media.currentLevel) {
        try {
          final available=playback==null?media.initialLevel?.call(key):null;
          final next=available??await (site as VariantSource).variant(media.room,level:key,
              route:media.currentRoute,codec:codec).timeout(wait);
          if (!next.unratedFallback && FreshLine.sameVariant(media.room,next.room) &&
              (audio==null || next.lines.any(matchesAudio) || !media.lines.any(matchesAudio))) media=next;
        } catch (error) {
          if (error is Failure && error.kind==Problem.cancelled) rethrow;
          // The original authorized line remains usable when an alternate
          // quality disappears between discovery and selection.
        }
        current();
      }
    }
    final tier=follow?task._tierDigest:null;
    final pinned=tier==null?null:media.lines.where((line)=>RecordTask._tier(line)==tier).firstOrNull;
    var pick=policy.select(media,task.quality,pinned:pinned?.tierKey);
    if (pinned!=null && !pick.sameTier(pinned)) pick=pinned;
    if (!matchesAudio(pick)) {
      final track=media.lines.where(matchesAudio).firstOrNull?.audioIdentity;
      final index=track==null?null:(media.audioIndex(track,route:selected?.routeId,tier:pick.tierKey) ??
          media.audioIndex(track,route:selected?.routeId));
      if (index==null) {
        if (playback==null) FreshLine.abandonUnused(media);
        throw const Failure(Problem.unsupported,'原录制音轨已不可用，请重新选择音轨');
      }
      pick=media.lines[index];
    }
    try {
      return await openLine(media.room,pick,media);
    } catch (_) {
      if (playback==null) FreshLine.abandonUnused(media);
      rethrow;
    }
  }

  // Only a local reason flag is persisted. Never store a provider's raw error text or URL.
  static const _showChanged='直播场次已变化，请刷新房间';
  int _failures=0;
  int get terminalFailures=>_failures;

  void _reportFailure(RecordTask task,Problem? problem,{bool notify=true}) {
    if(problem==Problem.cancelled) return;
    if (notify) _failures++;
    task._exportFailed=false;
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
    if (problem==Problem.cancelled) {
      // A profile change can invalidate a live check without changing
      // the room's schedule. User stops already revoked their ticket.
      // Never repeat a manual capture or a bound reconnect as a poll.
      t.retries=0;
      t._refresh.clear();
      _restingPhase(t);
      if (t._checkingLive) _waitForLive(t);
      return;
    }
    if(problem==Problem.offline) {
      t.retries=0;
      if (t._cleanEnd && t.lastFile!=null) {
        _restingPhase(t);
        t.note=t.exportFailed?t.failureDetail:null;
      } else if (t._opening!=null && !t._checkingLive && !t.automatic && !t.exportFailed) {
        // Recovering a previous file must not mark a failed start as saved.
        // Offline shows are normal and should not send a failure notification.
        _reportFailure(t,problem,notify:false);
      }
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
    ended=ended || reason is Failure && const {403,404,410}.contains(reason.httpStatus);
    final max=policy.number('max_retry_count')*(ended?2:1);
    if(policy.retry && t.retries<max) {
      final delay=policy.nextDelay(t.retries,retrying:true,ended:ended);
      t.retries++;
      _request(t,_Intent.reconnect,delay:delay);
    } else {
      // A clean live EOF can be followed by another complete short stream.
      // Exhausting fast retries there ends the session without a false alarm.
      if (t._cleanEnd && ended && t._handle!=null && t.lastFile!=null) {
        t.phase=RecordPhase.saved;
        t.note=null;
      } else {
        _reportFailure(t,problem);
      }
      t.retries=0;
      _waitForLive(t);
    }
  }

  static Room? _liveSelection(Room room) =>
      room.hasCurrentAudience &&
      !room.finitePlayback && (room.streamOccurrence.isNotEmpty ||
          room.userId.isNotEmpty || room.started!=null) ? room : null;

  /// A selected cell can retain its room key across consecutive broadcasts.
  /// Keep a confirmed programme bound even while a sheet or menu is open.
  static bool matchesPlayerRoom(Room expected,Room? current) {
    if (current==null || expected.id!=current.id) return false;
    if (identical(expected,current)) return true;
    if (expected.finitePlayback || current.finitePlayback) return FreshLine.sameVariant(expected,current);
    if (_liveSelection(expected)==null) return true;
    return FreshLine.sameShow(expected,current) &&
        (current.userId.isEmpty || FreshLine.acceptsPresenter(expected,current));
  }

  Future<void> _connect(RecordTask t,_Intent intent,{Line? selected,StreamInfo? playback}) async {
    final n=++t._ticket;
    t._opening=intent;
    if (intent!=_Intent.reconnect) {
      t._cleanEnd=false;
      if (intent==_Intent.monitor) {
        t._bindShow(null);
        t._selectInput(null,null);
      }
    }
    t.phase=intent==_Intent.monitor?RecordPhase.waiting:RecordPhase.starting;
    t.note=null;
    t.started=null;
    t.actualQuality=null;
    _save();
    void Function()? release;
    DedicatedInput? reserved;
    _resolving++;
    try {
      // An offline device has not received a failed platform response.
      // Keep the same retry and its show binding until the next check.
      // Direct and IPTV inputs can still be reachable on a local network.
      if (intent==_Intent.reconnect && catalog.connection!=null &&
          !const {'direct','iptv'}.contains(t.room.id.source)) {
        final path=await catalog.network();
        if (!_owns(t,n) || _draining || _systemHold) return;
        if (path==DataPath.offline && policy.retry) {
          t._refresh.clear();
          t.phase=RecordPhase.waiting;
          _request(t,_Intent.reconnect,delay:policy.nextDelay(t.retries-1,retrying:true));
          return;
        }
      }
      final quality=t.quality,preferBest=policy.enabled('recorder_prefer_best_stream');
      final source=await _source(t,n,selected:selected,playback:playback);
      final lease=source.line.lease;
      if (lease is DedicatedInput) reserved=lease;
      if(!_owns(t,n) || _draining || _systemHold) return;
      if (source.revision!=catalog.profileRevision?.call(source.room.id.source)) {
        throw const Failure(Problem.cancelled,'账号已更改，请重新开始录制');
      }
      if (intent!=_Intent.user && (quality!=t.quality ||
          source.quality!=(t.quality??policy.quality) || source.codec!=policy.codec ||
          preferBest!=policy.enabled('recorder_prefer_best_stream'))) {
        // The old selection finished after a settings edit. Resolve from
        // the current choices without consuming a retry or keeping a lease.
        t.phase=RecordPhase.waiting;
        _request(t,intent);
        return;
      }
      final current=source.room,line=source.line;
      final previous=t._capturedShow;
      if (!t._sameCapture(current)) {
        // Do this before acquiring a transport, attaching chat or opening a
        // file. Only a separately armed monitor may start the next live show.
        throw const Failure(Problem.offline,_showChanged);
      }
      if (intent!=_Intent.user && (current.status==Broadcast.offline ||
          current.listingNotice==ListingNotice.carousel || line.carousel!=null ||
          intent==_Intent.monitor && (current.lookupHint || current.finitePlayback ||
              current.status!=Broadcast.live && current.status!=Broadcast.unknown))) {
        throw const Failure(Problem.offline,'等待主播开播');
      }
      if (intent==_Intent.monitor && !_monitorCanWrite) {
        // Resolve afresh when capacity returns. No lease or expiring address
        // belongs in the queue, and cancellation still only disables checks.
        _request(t,_Intent.monitor);
        return;
      }
      // Different saved keys (for example an alias and its full number)
      // can resolve to the same live room. Claim it synchronously with
      // archive.begin, before attaching a second chat or input lease.
      final canonical=RecordTask._canonical(current);
      if (tasks.any((other) {
        if (identical(other,t)) return false;
        if (other._handle!=null && other._writerRoom?.id==canonical.id) return true;
        if ((other._handle!=null || other.exporting) && other.recordingRoomKey==current.id.key) return true;
        if (intent!=_Intent.monitor) return false;
        // A live check that resolves quickly must not take over a room
        // promised to an explicit start, interrupted writer or reconnect.
        final due=_pending[other.room.id];
        if (other.phase!=RecordPhase.starting &&
            (due==null || due.intent==_Intent.monitor || !_owns(other,due.ticket))) return false;
        return other.room.id==current.id || other.room.id==canonical.id ||
            other._capturedShow!=null && RecordTask._recordKey(other._capturedShow!)==canonical.id ||
            other._aliasDigest!=null && other._aliasDigest==RecordTask._resolvedIdentity(current);
      })) {
        t.retries=0;
        t.phase=RecordPhase.idle;
        t.note='同场文件处理中，请稍后重试';
        _waitForLive(t);
        return;
      }
      // Also retain an identity learned on the first resolution if the
      // writer itself fails to start and the scheduler retries.
      t._bindShow(_liveSelection(current)??previous);
      if(current.id==t.room.id) t.room=current;
      release=line.lease?.acquire();
      reserved=null;
      final messages=t.recordMessages??policy.enabled('recorder_record_danmaku');
      final paid=policy.enabled('recordDanmakuGifts');
      final stream=messages?_recordChat(chat[current.id.source],current.chatRoom,library,paid,current,
          profileChanges:catalog.profileChanges):null;
      final max=library.preference('clipLimitMB');
      final handle=archive.begin(current,line,
        limit:(max is int?max:0).clamp(0,65536)*1024*1024,
        messages:stream,gifts:paid);
      t._writtenChat=null;
      t._chatIssue=null;
      t._handle=handle;
      t._launchPending=false;
      t._writerRoom=canonical;
      t._cleanEnd=false;
      t._audioDigest=RecordTask._track(line);
      t._take=handle is CaptureIdentity?(handle as CaptureIdentity).takeKey:null;
      t._takeRoom=current.id==t.room.id?null:current.id.key;
      t._packing=null;
      t._exportFailed=false;
      t.lastFailure=null;
      t.failedAt=null;
      t.failureDetail=null;
      t._misses=0;
      t._opening=null;
      t._waitingControls=Object();
      t.actualQuality=line.quality;
      t.started=DateTime.now();
      t.phase=RecordPhase.recording;
      final finished=_finish(t,n,handle,release);
      release=null;
      _finishing.add(finished);
      unawaited(finished.whenComplete(()=>_finishing.remove(finished)));
      try {
        t._refresh.arm(this,t,n,source,handle);
      } catch (_) {
        // Optional prefetch must never orphan a writer or lose its release.
        t._refresh.clear();
      }
    } catch(e) {
      _releaseInput(release);
      if(_owns(t,n)) _failed(t,e);
    } finally {
      _resolving--;
      _releaseInput(reserved?.abandon);
      if(_owns(t,n)) {
        t._opening=null;
        if (!_pending.containsKey(t.room.id)) t._launchPending=false;
        _save();
      }
      _wake();
    }
  }

  static void _releaseInput(void Function()? release) {
    // A provider's release callback must not prevent the writer from
    // freeing its slot, checkpointing the take or handing it to the encoder.
    try { release?.call(); } catch (_) {}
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
      if (!file.incomplete && !file.pendingRemux &&
          (file.id.endsWith('.mp4') || !automaticExport)) task._take=null;
      task.phase=file.incomplete?RecordPhase.failed:RecordPhase.saved;
      final status=handle is CaptureOutcome?handle as CaptureOutcome:null;
      task.note=file.incomplete?(status?.failure?.description??'中断原片已保留'):null;
      if(!stopped && !_draining) {
        if(status?.limited==true) {
          task.note='达到单文件上限，已停止';
          task.suspended=task.automatic;
        } else if(file.incomplete || status?.unexpectedEnd==true) {
          task._cleanEnd=!file.incomplete && status?.failure==null;
          _failed(task,status?.failure??const Failure(Problem.transport,'直播流中断，原片已保留'),
              ended:status?.unexpectedEnd==true);
        } else {
          task.retries=0;
          _waitForLive(task);
        }
      }
      if(!file.incomplete && !file.id.endsWith('.mp4') && automaticExport) {
        saved=file;
        if (!file.pendingRemux) _rememberExport(file.id,true);
      }
    } catch(e) {
      if(!_owns(task,ticket)) return;
      if(task.phase==RecordPhase.stopping) {
        if(e is Failure && e.kind==Problem.cancelled) {
          task.phase=RecordPhase.idle;
          task.note='已停止，未收到可保存的画面';
        } else {
          // A user stop is not evidence that the final flush succeeded.
          task.phase=RecordPhase.failed;
          task.note=e is Failure?e.description:'录制未完成，请检查录制文件和存储空间';
          _reportFailure(task,e is Failure?e.kind:Problem.unavailable);
        }
      } else {
        _failed(task,e,ended:handle is CaptureOutcome && (handle as CaptureOutcome).unexpectedEnd);
      }
    } finally {
      _releaseInput(release);
      if(_owns(task,ticket)) {
        task._refresh.clear(keep:_pending[task.room.id]?.intent==_Intent.reconnect);
        task._writtenChat=task.writtenChat;
        task._chatIssue=task.chatIssue;
        task._handle=null;
        task._writerRoom=null;
        // Claim a stopped take before rearming its monitor. A live retry
        // or an ordinary stream ending keeps its independent schedule.
        final packing=saved!=null && !_draining && (!_systemHold || task._monitorAfterFlush)
            ?_convert(saved,automatic:true):null;
        _resumeMonitor(task);
        if (!task.exporting) _save();
        _wake();
        if (packing!=null) {
          await packing;
        } else {
          await refresh();
        }
      }
    }
  }

  void stop(RecordTask t,{bool notify=true}) {
    if(_disposed || _tasks[t.room.id]!=t || t.phase==RecordPhase.stopping ||
        !t.cancellable && (!t.automatic || t.suspended)) return;
    _endTask(t,userPause:true);
    if(notify) {
      _save();
      _wake();
    }
  }

  void _endTask(RecordTask t,{required bool userPause}) {
    t._launchPending=false;
    if (userPause) {
      _systemJobs.remove(t.room.id);
      _endedJobs.remove(t.room.id);
    }
    t._waitingControls=Object();
    _drop(t);
    t._refresh.clear();
    t.suspended=userPause && t.automatic;
    // A system interruption can cancel a reconnect or poll while the
    // previous take waits for the MP4 queue. In that case _restingPhase
    // leaves the task stopping and the encoder must rearm its monitor.
    t._monitorAfterFlush=!userPause && t.automatic && (t._handle!=null || t._packing!=null);
    t.retries=t._misses=0;
    t._opening=null;
    if(t._handle==null) {
      t._ticket++;
      _restingPhase(t);
      t.note=t.exportFailed?t.failureDetail:null;
    } else {
      t.phase=RecordPhase.stopping;
      t._handle?.stop();
    }
  }

  void forget(RecordTask task) {
    if(task.running || _tasks[task.room.id]!=task) return;
    _systemJobs.remove(task.room.id);
    _endedJobs.remove(task.room.id);
    task._ticket++;
    task._refresh.clear();
    _drop(task);
    _tasks.remove(task.room.id);
    _save();
    _wake();
  }

  Future<String?> convert(CapturedFile file)=>_convert(file,automatic:false);

  bool _matchesExport(RecordTask task,CapturedFile file)=>
      task._handle==null && task.lastFile==file.id && task.recordingRoomKey==file.roomKey &&
      (task._take==null || task._take==file.id.split('.').first);

  /// Retry only the exact saved source. Never start another live recording
  /// if the original volume is offline or the task changed during a scan.
  Future<String?> retryExport(RecordTask task) async {
    final stamp=task.controlStamp;
    bool current()=>owner && !_disposed && !_draining && identical(_tasks[task.room.id],task) &&
        task.controlStamp==stamp && task.exportFailed && !task.cancellable;
    if (!current()) return '同场文件处理中，请稍后重试';
    CapturedFile? source()=>files.where((file)=>_matchesExport(task,file)).firstOrNull;
    var file=source();
    if (file==null) {
      await refresh();
      if (!current()) return '同场文件处理中，请稍后重试';
      file=source();
    }
    if (file==null || file.id.endsWith('.mp4') || file.incomplete && file.recoveryBytes<=0) {
      return '录制文件已变化，请刷新后再试';
    }
    return convert(file);
  }

  Future<String?> _convert(CapturedFile file,{required bool automatic}) async {
    if(!owner || _disposed || _draining) return '原片已保留';
    if(changingTake(file.id)) return '同场文件处理中，请稍后重试';
    // A file scan and the writer's final callback can observe the same
    // durable receipt. Only an explicit retry may repeat a failed export.
    if(automatic && _attemptedExports.contains(file.id)) return _exportErrors[file.id];
    converting.add(file.id);
    _attemptedExports.add(file.id);
    final linked=tasks.where((t)=>_matchesExport(t,file)).toList();
    // A reconnect or an armed monitor may already have its own pending
    // request. Only a terminal capture waits here for the final product.
    for (final task in linked) {
      if (!automatic && !task.exportFailed && !needsExport(file)) continue;
      task._packing=file.id;
      if (task.phase==RecordPhase.saved || task.phase==RecordPhase.failed &&
          (task.lastFailure==null || task.exportFailed)) {
        task.phase=RecordPhase.stopping;
      }
    }
    if (linked.any((t)=>t.exporting)) { _save(); } else { _changed(); }
    final prior=_encoder;
    final done=Completer<void>();
    _encoder=done.future;
    CapturedFile? published;
    String? failure;
    Problem? problem;
    try {
      await prior;
      if (_systemHold && automatic && linked.any((t)=>t.exporting && t._monitorAfterFlush)) {
        unawaited(refresh());
        while (_systemHold && !_disposed && !_draining) {
          await (_encoderResume??=Completer<void>()).future;
        }
      }
      if (_systemHold || automatic && !automaticExport) {
        _attemptedExports.remove(file.id);
        return automatic?null:'原片已保留';
      }
      if(_disposed || _draining) {
        _attemptedExports.remove(file.id);
        return '原片已保留';
      }
      _encoding=file.id;
      _exportErrors.remove(file.id);
      _changed();
      final output=await archive.remux(file);
      if (output.incomplete || output.pendingRemux || output.size<=0 ||
          file.recoveryBytes>0 && !output.recovered ||
          output.id!=file.id.split('.').first+'.mp4' ||
          file.roomKey.isNotEmpty && output.roomKey!=file.roomKey) {
        throw const Failure(Problem.decoder,'MP4 转封装未完成，已保留原片');
      }
      published=output;
      _rememberExport(file.id,false);
      return null;
    } catch (e) {
      failure=e is Failure ? e.description : '转封装失败，原片已保留，可稍后重试';
      problem=e is Failure?e.kind:Problem.decoder;
      _exportErrors[file.id]=failure;
      return failure;
    } finally {
      if (_encoding==file.id) _encoding=null;
      converting.remove(file.id);
      done.complete();
      var changed=false;
      for (final task in linked) {
        if (_disposed || !identical(_tasks[task.room.id],task) || !_matchesExport(task,file)) continue;
        final held=task.exporting;
        task._packing=null;
        if (published!=null) {
          task.lastFile=published.id;
          task._take=null;
          final retry=task.exportFailed;
          if (retry) {
            if (task.note==task.failureDetail) task.note=null;
            task._exportFailed=false;
            task.lastFailure=null;
            task.failedAt=null;
            task.failureDetail=null;
          }
          if (held || task.phase==RecordPhase.failed && task.lastFailure==null) {
            task.phase=RecordPhase.saved;
            if (retry || file.incomplete || published.recovered ||
                task.note=='上次录制中断，请查看录制文件') {
              task.note=published.recovered?'来自中断录制，尾部可能不完整':null;
            }
          }
        } else if (failure!=null && (held || (task.exportFailed || automatic && task.lastFailure==null) &&
            (task.phase==RecordPhase.waiting || task.phase==RecordPhase.starting &&
                task._opening==_Intent.reconnect))) {
          // Keep queued recovery and monitoring independent of this file.
          if (held) task.phase=RecordPhase.failed;
          task.note=failure;
          _reportFailure(task,problem);
          task._exportFailed=true;
        } else if (held) {
          // Shutdown, system hold or a disabled automatic option deferred
          // the encoder. Leave the receipt available for the next scan.
          task.phase=file.incomplete || task.exportFailed?RecordPhase.failed:RecordPhase.saved;
          if (!task.exportFailed) task.note='原片已保留';
        }
        if (held) _resumeMonitor(task);
        changed=true;
      }
      if (changed) { _save(); _wake(); } else { _changed(); }
      if(!_disposed) await refresh();
    }
  }

  Future<void> remove(CapturedFile file) async {
    if (!owner || _disposed || _draining || changingTake(file.id) || _held.containsKey(file.id)) {
      throw const Failure(Problem.unavailable,'同场文件处理中，请稍后重试');
    }
    final take=file.id.split('.').first;
    _deletingTakes.add(take);
    _changed();
    try {
      await archive.remove(file);
    } finally {
      _deletingTakes.remove(take);
      _changed();
    }
    _exportErrors.remove(file.id);
    _attemptedExports.remove(file.id);
    _rememberExport(file.id,false);
    for (final t in tasks)
      if (t.lastFile == file.id) {
        if (t.exportFailed) {
          t._exportFailed=false;
          t.lastFailure=null;
          t.failedAt=null;
          t.failureDetail=null;
          t.note=null;
          if (t.phase==RecordPhase.failed) t.phase=RecordPhase.idle;
        }
        if (t._take==take) t._take=null;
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
    _wakeEncoder();
    _pending.clear();
    _retention?.cancel();
    _pollTimer?.cancel();
    _clock?.cancel();
    for (final t in tasks) {
      t._refresh.clear();
      t._writerRoom=null;
      if (t.phase!=RecordPhase.stopping) t._handle?.stop();
    }
    final mirror=_closeMirror();
    try {
      await Future.wait([..._finishing,if (mirror!=null) mirror,?_copyFinished?.future]);
      await _encoder;
    } finally {
      await _updates.close();
    }
  }
}
