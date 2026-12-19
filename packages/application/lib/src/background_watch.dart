import 'dart:async';
import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show Catalog,DataPath,Stage,WatchSession;

/// One room, one retry at a time. Only a room that was already opening or
/// playing on leaving the foreground can own the background notification.
final class BackgroundWatch {
  BackgroundWatch(this.catalog,{required this.allowed,required this.exhausted});
  final Catalog catalog;
  final bool Function() allowed;
  final void Function(bool opening) exhausted;

  static const _pauses=[5,10,20,30,60];
  WatchSession? _session;
  RoomId? _room;
  final _elapsed=Stopwatch();
  Timer? _wake,_limit;
  StreamSubscription<bool>? _changes;
  int _epoch=0,_attempt=0;
  bool _armed=false,_running=false,_failed=false,_suspended=false;
  bool? _online;

  bool get waiting=>_armed && _elapsed.isRunning;
  bool get reconnecting=>waiting && _failed;
  bool get _opening=>_session?.stage==Stage.resolving || _session?.stage==Stage.buffering;

  void update(WatchSession session,{required bool away}) {
    final target=session.room;
    if (!away || target==null || target.finitePlayback ||
        target.listingNotice==ListingNotice.carousel ||
        session.stage==Stage.closing || session.stage==Stage.paused ||
        session.stage==Stage.idle) {
      cancel();
      return;
    }
    if (!identical(session,_session) || _room!=target.id) {
      cancel();
      _session=session;
      _room=target.id;
    }
    if(session.stage==Stage.playing) {
      if(waiting || _suspended) _clearTimers();
      _armed=true;
      _suspended=false;
      return;
    }
    if(_suspended) return;
    if(_opening) {
      _armed=true;
      _wake?.cancel();
      _wake=null;
      return;
    }
    if(!_armed || session.stage!=Stage.failed) return;
    final kind=session.problem?.kind;
    if(kind==Problem.cancelled) {
      cancel();
      return;
    }
    final retry=(kind==Problem.transport || kind==Problem.decoder) &&
        session.store.preference('autoRecover')!=false;
    final first=!waiting;
    final changed=_failed!=retry;
    _failed=retry;
    if(first) _elapsed.start();
    if(first || changed) {
      _limit?.cancel();
      final duration=Duration(minutes:retry?30:10)-_elapsed.elapsed;
      final owner=_epoch;
      _limit=Timer(duration.isNegative?Duration.zero:duration,()=>_expire(owner));
    }
    if (!retry) {
      _wake?.cancel();
      _wake=null;
      _detachNetwork();
      return;
    }
    _observeNetwork();
    _schedule();
  }

  bool _owns(int owner)=>owner==_epoch && waiting && _room==_session?.room?.id && allowed();

  void _observeNetwork() {
    if (_changes!=null || catalog.connectivity==null) return;
    final owner=_epoch;
    try {
      _changes=catalog.connectivity!.listen((online) {
        if(!_owns(owner) || !_failed) return;
        final before=_online;
        _online=online;
        if (!online || before!=false || _session?.stage!=Stage.failed) return;
        _wake?.cancel();
        _wake=null;
        _schedule(now:true);
      },onError:(Object _) {
        // The periodic connection check remains available if events fail.
        if(owner==_epoch) _online=null;
      });
    } catch (_) {
      // Some hosts reject registration synchronously during suspension.
      _online=null;
    }
  }

  void _schedule({bool now=false}) {
    if (_running || _wake!=null || !reconnecting || _session?.stage!=Stage.failed) return;
    final owner=_epoch;
    final seconds=_pauses[_attempt.clamp(0,_pauses.length-1).toInt()];
    _wake=Timer(now?Duration.zero:Duration(seconds:seconds),() {
      if(owner!=_epoch) return;
      _wake=null;
      unawaited(_retry(owner));
    });
  }

  Future<void> _retry(int owner) async {
    final session=_session;
    if (session==null || !_owns(owner) || !_failed || _running || session.stage!=Stage.failed) return;
    _running=true;
    try {
      final online=await catalog.network()!=DataPath.offline;
      if(!_owns(owner) || !_failed || session.stage!=Stage.failed) return;
      _online=online;
      _attempt++;
      if(!online) return;
      await session.retry();
    } catch (_) {
      // A failed network check must not retire the independent deadline.
    } finally {
      if (owner==_epoch) {
        _running=false;
        if (_owns(owner)) _schedule();
      }
    }
  }

  void _expire(int owner) {
    if (!_owns(owner)) return;
    final opening=_opening;
    _clearTimers();
    _armed=false;
    _suspended=true;
    exhausted(opening);
  }

  void _detachNetwork() {
    final stream=_changes;
    _changes=null;
    _online=null;
    if (stream!=null) unawaited(stream.cancel().catchError((Object _){}));
  }

  void _clearTimers() {
    _epoch++;
    _wake?.cancel();
    _wake=null;
    _limit?.cancel();
    _limit=null;
    _elapsed..stop()..reset();
    _detachNetwork();
    _attempt=0;
    _running=false;
    _failed=false;
  }

  void cancel() {
    if (_session==null) return;
    _clearTimers();
    _armed=false;
    _suspended=false;
    _session=null;
    _room=null;
  }
}
