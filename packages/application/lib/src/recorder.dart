import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import '../astra_application.dart' show Catalog;

class RecordTask {
  RecordTask(this.room);
  Room room;
  bool automatic = false;
  RecordPhase phase = RecordPhase.idle;
  String? note;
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
  Recorder(this.catalog, this.library, this.archive, this.chat);
  final Catalog catalog;
  final Library library;
  final ArchivePort archive;
  void Function(Room)? observed;
  final Map<String, LiveChat> chat;
  final _updates = StreamController<void>.broadcast();
  Stream<void> get changes => _updates.stream;
  final _tasks = <RoomId, RecordTask>{};
  Iterable<RecordTask> get tasks => _tasks.values;
  RecordTask? operator [](RoomId id) => _tasks[id];
  List<CapturedFile> files = [];
  final converting = <String>{};
  Timer? _pollTimer, _clock;
  bool _disposed = false, _checking = false, _draining = false;
  final _finishing=<Future<void>>{};

  /// Stop starting new tasks before draining active writers. Automatic
  /// schedules stay persisted for the next launch, including interrupted jobs.
  Future<void> prepareExit() async {
    _draining=true;
    for (final task in tasks.toList()) {
      if (task.running) stop(task);
    }
    await Future.wait(_finishing.toList());
  }
  void cancelExit() { _draining=false; }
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
    library.setPreference('recordJobs', [
      for (final t in tasks)
        {
          'room': t.room.toJson(),
          'auto': t.automatic,
          'file': t.lastFile,
          'open': t.running,
        },
    ]);
    _changed();
  }

  void restore() {
    final all = library.preference('recordJobs');
    if (all is List) {
      for (final item in all.whereType<Json>()) {
        try {
          final room = Room.read(item['room'] as Json);
          final task = RecordTask(room);
          task.lastFile = item['file'] as String?;
          task.automatic = item['auto'] == true;
          _tasks[room.id] = task;
          if (item['open'] == true) {
            task.phase = RecordPhase.failed;
            task.note = '上次录制中断，已保留磁盘上的原片';
          } else if (task.automatic) {
            task.phase = RecordPhase.waiting;
          } else if (task.lastFile != null) {
            task.phase = RecordPhase.saved;
          }
        } catch (_) {
          continue;
        }
      }
    }
    unawaited(refresh());
    _schedule();
  }

  Future<void> refresh() async {
    final token = ++_scan;
    try {
      final next = await archive.list();
      if (_disposed || _scan != token) return;
      files = next;
      _changed();
    } catch (_) {
      if (!_disposed) _changed();
    }
  }

  void _schedule() {
    if (!tasks.any((t) => t.automatic)) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    _pollTimer ??= Timer.periodic(
      const Duration(minutes: 2),
      (_) => unawaited(check()),
    );
    unawaited(check());
  }

  void automatic(Room room, bool value) {
    final task = _tasks.putIfAbsent(room.id, () => RecordTask(room));
    task.automatic = value;
    if (!task.running)
      task.phase = value
          ? RecordPhase.waiting
          : task.lastFile == null
          ? RecordPhase.idle
          : RecordPhase.saved;
    if (!value &&
        task.phase == RecordPhase.starting &&
        task._handle == null &&
        _automaticStarts.contains(room.id)) {
      task._ticket++;
      task.phase = RecordPhase.idle;
    }
    _save();
    _schedule();
  }

  final _automaticStarts = <RoomId>{};
  Future<void> check() async {
    if (_checking || _disposed || _draining) return;
    _checking = true;
    try {
      for (final task in tasks.toList()) {
        if (_disposed ||
            !task.automatic ||
            task.running ||
            _tasks[task.room.id] != task)
          continue;
        if (tasks.where((t) => t.running).length >= 4) break;
        _automaticStarts.add(task.room.id);
        try {
          await start(task.room, scheduled: true);
        } finally {
          _automaticStarts.remove(task.room.id);
        }
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> start(
    Room room, {
    Line? selected,
    bool scheduled = false,
  }) async {
    if (_disposed || _draining) return;
    final t = _tasks.putIfAbsent(room.id, () => RecordTask(room));
    if (t.running) return;
    if (tasks.where((x) => x.running).length >= 4) {
      t.phase = RecordPhase.failed;
      t.note = '已有四路正在录制';
      _save();
      return;
    }
    final n = ++t._ticket;
    t.phase = RecordPhase.starting;
    t.note = null;
    t.started = null;
    _save();
    void Function()? detach;
    try {
      final resolved=selected==null ? await catalog
          .lookup(room.id.source,Capability.playback).resolve(room)
          .timeout(const Duration(seconds:20)) : null;
      final line=selected ?? resolved!.lines.first;
      final current=resolved?.room ?? room;
      if (n != t._ticket || _disposed || scheduled && !t.automatic) return;
      detach = line.lease?.acquire();
      if(current.id==t.room.id) t.room=current;
      if(scheduled && current.status==Broadcast.live) observed?.call(current);
      final stream = library.preference('recordChat') == true
          ? chat[current.id.source]?.listen(current.chatRoom)
          : null;
      final capture = archive.begin(
        current,
        line,
        limit:
            (library.preference('clipLimitMB') as int? ?? 0).clamp(0, 65536) *
            1024 *
            1024,
        messages: stream,
        gifts: library.preference('recordGifts') == true,
      );
      t._handle = capture;
      t.started = DateTime.now();
      t.phase = RecordPhase.recording;
      _save();
      final finished=_finish(t,n,capture,detach);
      _finishing.add(finished);
      unawaited(finished.whenComplete(()=>_finishing.remove(finished)));
      detach = null;
    } catch (e) {
      detach?.call();
      if (n != t._ticket || _disposed) return;
      t.note = e is Failure ? e.description : '暂时未获取到直播流';
      t.phase = scheduled ? RecordPhase.waiting : RecordPhase.failed;
      _save();
    }
  }

  Future<void> _finish(RecordTask t, int ticket, CaptureHandle handle, void Function()? detach) async {
    try {
      final file = await handle.result;
      if (ticket != t._ticket || _disposed) return;
      t.lastFile = file.id;
      t.phase = file.incomplete ? RecordPhase.failed : RecordPhase.saved;
      t.note = file.incomplete ? '连接中断，已保留已收到的内容' : null;
      if (!_draining && !file.incomplete &&
          library.preference('remuxMP4') == true &&
          !file.id.endsWith('.mp4')) {
        unawaited(
          convert(file).then((error) {
            if (!_disposed && ticket == t._ticket) {
              t.note = error;
              _changed();
            }
          }),
        );
      }
    } catch (e) {
      if (ticket != t._ticket || _disposed) return;
      t.phase = RecordPhase.failed;
      t.note = e is Failure ? e.description : '保存失败，请检查空间和网络';
    } finally {
      detach?.call();
      if (!_disposed && ticket == t._ticket) {
        t._handle = null;
        _save();
        await refresh();
      }
    }
  }

  void stop(RecordTask t) {
    if (!t.running) return;
    if (t._handle == null) {
      t._ticket++;
      t.phase = t.automatic ? RecordPhase.waiting : RecordPhase.idle;
    } else {
      t.phase = RecordPhase.stopping;
      t._handle?.stop();
    }
    _save();
  }

  void forget(RecordTask t) {
    if (t.running) return;
    _tasks.remove(t.room.id);
    _save();
    if (!tasks.any((x) => x.automatic)) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<String?> convert(CapturedFile file) async {
    if (!converting.add(file.id)) return null;
    _changed();
    try {
      await archive.remux(file);
      return null;
    } catch (e) {
      return e is Failure ? e.description : '转封装失败，原片已保留，可稍后重试';
    } finally {
      converting.remove(file.id);
      await refresh();
    }
  }

  Future<void> remove(CapturedFile file) async {
    if (converting.contains(file.id)) return;
    await archive.remove(file);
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
    _pollTimer?.cancel();
    _clock?.cancel();
    for (final t in tasks) {
      t._handle?.stop();
    }
    await _updates.close();
  }
}
