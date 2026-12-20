import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'room_audio.dart';
import '../astra_application.dart' show Catalog, Changed, WatchSession, Stage;

/// Keep sessions by identity, not by screen coordinates. A view may move
/// between slots and swap audio focus without restarting live playback.
final class Mixer {
  Mixer(this.catalog, this.library, this.create, this.changed, {this.software,this.maximum=4,this.retireDecoder});
  final void Function(Future<void>)? retireDecoder;
  final int maximum;
  final Catalog catalog;
  final Library library;
  final Decoder Function() create;
  final Decoder Function()? software;
  final Changed changed;
  final _playing = <String, WatchSession>{};
  final _levels = <String, double>{};
  final _volumes = <String, double>{};
  int _ticket = 0;
  bool _closed = false;
  Future<void> _retirement = Future.value();
  int _retiring=0;
  Completer<void>? _capacity;

  void _wakeWaiters() {
    final signal=_capacity;
    _capacity=null;
    signal?.complete();
  }

  void _trackRelease(Future<void> actual) {
    _retiring++;
    unawaited(actual.then<void>((_) {},onError:(Object _) {
      // WatchSession records the original release failure.
    }).whenComplete((){
      _retiring--;
      _wakeWaiters();
    }));
    retireDecoder?.call(actual);
  }

  Future<void>? _waitForDecoder() {
    if (_closed || _retiring==0) return null;
    final occupied=_playing.values.where((s)=>s.active!=null).length+_retiring;
    if (occupied<maximum.clamp(1,9)) return null;
    return (_capacity??=Completer<void>()).future;
  }
  WatchSession? operator [](String key) => _playing[key];
  bool hasLevel(String id)=>_levels.containsKey(id);
  void retainLevels(Set<String> placed)=>_levels.removeWhere((id,_)=>!placed.contains(id));
  double level(String id) => _levels[id] ?? 100;
  /// The key identifies the channel, not necessarily the selected stream.
  /// Only an explicit selection can move an occupied cell to a new show.
  static bool changedProgramme(Room? current,Room next) {
    if (current==null || current.id!=next.id || next.lookupHint || next.libraryTimeMs!=null) return false;
    if (next.id.source=='youtube') {
      final video=YouTubeAddress.selected(next);
      return video.isNotEmpty && (video!=YouTubeAddress.selected(current) ||
          current.status!=Broadcast.live && next.status==Broadcast.live);
    }
    final changed=next.channelChangeFrom(current);
    if (changed!=null) return changed;
    final occurrence=next.streamOccurrence;
    if (occurrence.isNotEmpty && current.streamOccurrence!=occurrence) return true;
    if (next.id.source=='iptv') return current.timeshift?.start!=next.timeshift?.start;
    return false;
  }

  void replaceProgramme(String key) {
    if (_closed) return;
    _resumeOnShow.remove(key);
    _pendingPause.remove(key);
    _stoppedBeforeOpen.remove(key);
    final retired=_playing.remove(key);
    ++_ticket;
    if (retired==null) return;
    _retirement=Future.wait([_retirement,retired.dispose()]).then((_) {});
  }

  final _stoppedBeforeOpen=<String>{};
  final _resumeOnShow=<String,WatchSession>{};
  // A transport event can arrive before a cell has a decoder, including
  // while reconcile is waiting for a removed tile to release its surface.
  // A permanent pause takes precedence over a later short interruption.
  final _pendingPause=<String,bool>{};

  void pausePending(Iterable<String> visible,{required bool temporary}) {
    if (_closed) return;
    for (final id in visible.toList()) {
      if (_stoppedBeforeOpen.contains(id)) continue;
      final session=_playing[id];
      final opening=session!=null &&
          (session.stage==Stage.resolving || session.stage==Stage.buffering);
      if (session!=null && !opening && !_pendingPause.containsKey(id) &&
          !identical(_resumeOnShow[id],session)) continue;
      _pendingPause[id]=temporary && (_pendingPause[id]??true);
      _resumeOnShow.remove(id);
      if (session!=null && opening) unawaited(session.sleep());
    }
  }

  void resumePending({required bool explicit}) {
    if (_closed) return;
    for (final id in _pendingPause.keys.toList()) {
      if (!explicit && _pendingPause[id]!=true) continue;
      _pendingPause.remove(id);
      final session=_playing[id];
      if (session==null || session.stage!=Stage.paused || session.active!=null) continue;
      if (_hidden) {
        _resumeOnShow[id]=session;
      } else {
        unawaited(session.retry());
      }
    }
  }

  void stopAll(Iterable<String> visible) {
    if (_closed) return;
    _resumeOnShow.clear();
    _pendingPause.clear();
    _stoppedBeforeOpen.addAll(visible.where((key)=>!_playing.containsKey(key)));
    for (final session in _playing.values.toList()) {unawaited(session.sleep());}
  }

  bool _hidden=false;
  void setHidden(bool value) {
    if (_closed || _hidden==value) return;
    _hidden=value;
    for (final entry in _playing.entries.toList()) {
      final key=entry.key,session=entry.value;
      session.setWindowPaused(value);
      if (value && (session.stage==Stage.resolving || session.stage==Stage.buffering)) {
        _resumeOnShow[key]=session;
        unawaited(session.sleep());
        continue;
      }
      if (session.active!=null) unawaited(_adjust(session));
      if (!value && identical(_resumeOnShow.remove(key),session) &&
          identical(_playing[key],session) && session.stage==Stage.paused && session.active==null) {
        unawaited(session.retry());
      }
    }
  }

  Future<void> reconcile(
    Iterable<Room> visible,
    Map<String, double> volumes, {
    Set<String> lowQuality=const <String>{},
  }) async {
    if (_closed) return;
    final wanted = {for (final r in visible) r.id.key: r};
    if (wanted.length>maximum.clamp(1,9)) throw ArgumentError('已达本机多画面上限');
    final ticket = ++_ticket;
    _stoppedBeforeOpen.retainWhere(wanted.containsKey);
    _pendingPause.removeWhere((key,_)=>!wanted.containsKey(key));
    _resumeOnShow.removeWhere((key,_)=>!wanted.containsKey(key));
    _volumes
      ..clear()
      ..addAll(volumes);
    final obsolete = [
      for (final id in _playing.keys.toList())
        if (!wanted.containsKey(id)) _playing.remove(id)!.dispose(),
    ];
    for (final entry in _playing.entries) {
      entry.value.setSmallCell(lowQuality.contains(entry.key),cells:wanted.length);
    }
    _retirement = Future.wait([_retirement, ...obsolete]).then((_) {});
    await _retirement;
    if (_closed || ticket != _ticket) return;
    // Hand sound off in two phases. Muted cells share one timeout window
    // even on nine-way layouts. Do not unmute a replacement before the
    // previous audible cell has been asked to yield.
    for (final silent in const [true,false]) {
      final pending=<Future<void>>[];
      for (final entry in wanted.entries) {
        if (((_volumes[entry.key]??0)<=0)!=silent) continue;
        final active=_playing[entry.key];
        if (active==null) {
          _startCell(entry,lowQuality,wanted.length);
        } else if (active.active!=null) {
          pending.add(_adjust(active));
        }
        if (_closed || ticket!=_ticket) return;
      }
      if (pending.isNotEmpty) await Future.wait(pending);
      if (_closed || ticket!=_ticket) return;
    }
  }

  void _startCell(MapEntry<String,Room> entry,Set<String> lowQuality,int count) {
    final id=entry.key;
    late final WatchSession fresh;
    fresh = WatchSession(
      catalog,
      library,
      create,
      () {
        if (_closed || !identical(_playing[id],fresh)) return;
        if (fresh.stage!=Stage.paused) {
          // An explicit retry supersedes an earlier suspended open.
          _pendingPause.remove(id);
          _resumeOnShow.remove(id);
        }
        changed();
      },
      software: software,retireDecoder:_trackRelease,decoderWait:_waitForDecoder,
      initialVolume: () => _hidden?0:_volumes[id]??0,
      initialTrim: () => RoomAudio(library).trim(entry.value.id),
    );
    fresh.setWindowPaused(_hidden);
    fresh.setSmallCell(lowQuality.contains(id),cells:count);
    _playing[id] = fresh;
    final stopped=_stoppedBeforeOpen.remove(id) || _pendingPause.containsKey(id);
    if (_hidden && !stopped) _resumeOnShow[id]=fresh;
    unawaited(fresh.enter(entry.value,startHeld:stopped || _hidden));
  }

  Future<void> _adjust(WatchSession session) async {
    try {
      await session.adjustAudio().timeout(const Duration(seconds:2));
    } catch (_) {
      // The slot can disappear while a native volume command is queued.
    }
  }

  void setLevel(String id, double value) => _levels[id] = value.clamp(0, 100);
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _resumeOnShow.clear();
    _stoppedBeforeOpen.clear();
    _pendingPause.clear();
    _ticket++;
    _wakeWaiters();
    await Future.wait([
      _retirement,
      for (final s in _playing.values) s.dispose(),
    ]);
    _playing.clear();
  }
}
