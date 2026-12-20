import 'dart:collection';
import 'dart:math' as math;

/// Keep the paint interval an integral number of refreshes. For example,
/// a 60 fps ceiling on 90 Hz is a steady 45 fps. The lane clock itself
/// always advances by the actual elapsed time since the previous paint.
final class FlightCadence {
  static int limit({required bool compact,required bool automatic,
      required int configured,required String mode}) {
    if (!automatic) return configured.clamp(compact?15:30,240).toInt();
    if (mode=='performance') return 240;
    return compact && mode!='balanced'?30:60;
  }

  factory FlightCadence(double displayHz,int ceiling) {
    final hz=displayHz.isFinite && displayHz>=1 && displayHz<=1000?displayHz:60.0;
    final cap=ceiling.clamp(1,240).toInt();
    // 120.3 Hz is still a two-refresh step for a 60 fps cap.
    final stride=math.max(1,(hz/cap-.02).ceil());
    final period=1000000/hz;
    return FlightCadence._(stride,math.max(1,(hz/stride).round()),period,
        ((stride-.5)*period).ceil(),1000000~/cap-250);
  }

  const FlightCadence._(this.stride,this.fps,this.periodUs,this._dueUs,this._deliveredUs);
  final int stride,fps,_dueUs,_deliveredUs;
  final double periodUs;

  // Fixed labels don't need a scheduling callback on every display
  // refresh. Leave one display period for the wakeup frame, and stay on
  // vsync when an alarm would save less than one additional refresh.
  // The caller still applies due() and uses the ticker's actual delta.
  Duration? restBefore(int remainingUs) {
    final refresh=periodUs.ceil();
    if (remainingUs<=2*refresh) return null;
    return Duration(microseconds:math.min(250000,remainingUs-refresh));
  }

  // A compositor can deliver 60 callbacks on a nominal 144 Hz display,
  // or just one callback a second in a visible but unfocused window.
  bool due(int ageUs,int deltaUs)=>stride==1 || deltaUs>=_deliveredUs || ageUs>=_dueUs;
}

final class Flight<T> {
  const Flight(this.value, this.width, this.lane, this.speed, this.start,{this.local=false})
      : _entry=null;
  const Flight._placed(this.value,this.width,this.lane,this.speed,this.start,this.local,this._entry);
  // A wider viewport must not extend an existing pair's chase time past
  // the exit used to calculate its speed limit.
  final double? _entry;
  final bool local;
  final T value;
  final int lane;
  final double width, speed;
  final Duration start;
  double x(double viewport, Duration time) =>
      (_entry??viewport) - speed * (time.inMicroseconds - start.inMicroseconds) / 1e6;
}

final class _Pending<T> {
  const _Pending(this.value, this.width, this.speed, this.at);
  final T value;
  final double width, speed;
  final Duration at;
}

/// Time allowed for a normal flight to wait for layout or admission.
/// A highlighted or locally composed message gets twice this duration.
const flightQueueLifetime=Duration(seconds:3);

/// Portrait rows compete for a frame, not for an animation lane. Keep a
/// bounded reserve of ordinary messages so a retracted or expired highlight
/// cannot leave a blank row. The frame clock, not receipt, decides admission.
final class PortraitFlightBatch<T> {
  static const maxRows = 6;
  final _entries = <({T value, Duration deadline, bool priority})>[];

  void add(T value, {required Duration deadline, required bool priority}) {
    if (_entries.length >= maxRows) {
      var count = 0;
      for (var i = _entries.length - 1; i >= 0; i--) {
        if (_entries[i].priority == priority && ++count == maxRows) {
          _entries.removeAt(i);
          break;
        }
      }
    }
    _entries.add((value: value, deadline: deadline, priority: priority));
  }

  void clear() => _entries.clear();

  void removeWhere(bool Function(T) remove) =>
      _entries.removeWhere((entry) => remove(entry.value));

  List<T> takeFrame(Duration now, int limit) {
    _entries.removeWhere((entry) => now > entry.deadline);
    final slots = limit.clamp(0, maxRows).toInt();
    final result = <T>[];
    // Drop the oldest ordinary rows first, then excess highlights. Emit
    // directly in arrival order without creating a second list per frame.
    var excess = _entries.length - slots;
    var excessPriority = -slots;
    if (excess > 0) {
      for (final entry in _entries) {
        if (entry.priority) excessPriority++;
      }
    }
    for (final entry in _entries) {
      if (excess > 0 && (!entry.priority || excessPriority > 0)) {
        if (entry.priority) excessPriority--;
        excess--;
        continue;
      }
      result.add(entry.value);
    }
    clear();
    return result;
  }
}

/// All positions use the rendering clock, not arrival timestamps or frame counts.
/// A stalled source may deliver a burst. Reserve the lane on each insertion so
/// other messages in the same frame see its measured width immediately.
final class Lanes<T> {
  Lanes({
    this.gap = 16,
    this.limit = 100,
    this.onRetired,
    this.waitClock,
    this.maxAge = flightQueueLifetime,
  }) {
    if (limit < 1 || !gap.isFinite || gap < 0) throw ArgumentError('无效的弹幕参数');
  }
  final double gap;
  final int limit;
  final void Function(T)? onRetired;
  final Duration maxAge;
  /// Queue age includes slow frames, background suspension and rendering
  /// stalls. Never use this clock for movement or collision decisions.
  final Duration Function()? waitClock;
  Duration get _queuedNow => waitClock?.call() ?? _now;
  // Local posts share the collision and frame budgets, but never spend a
  // remote slot. They must stay reachable even behind a full remote queue.
  final _local = Queue<_Pending<T>>();
  final _urgent = Queue<_Pending<T>>();
  final _waiting = Queue<_Pending<T>>();
  Duration? _nextExpiry;
  final _visible = <Flight<T>>[];
  final _tail = <int, Flight<T>>{};
  Duration _now = Duration.zero;
  double _width = 0;
  bool _sized = false;
  int _count = 0;
  int get length => _visible.length + waitingCount;
  int get waitingCount => _local.length + _waiting.length + _urgent.length;
  int _localCount=0;
  int get remoteVisible=>_visible.length-_localCount;
  void _retire(Flight<T> item) {
    if(item.local) _localCount--;
    onRetired?.call(item.value);
  }
  Iterable<T> get retained sync* {
    for (final v in _visible) {
      yield v.value;
    }
    for (final v in _local) { yield v.value; }
    for (final v in _urgent) {
      yield v.value;
    }
    for (final v in _waiting) {
      yield v.value;
    }
  }

  bool get busy => waitingCount>0 || _visible.isNotEmpty;
  Duration get now => _now;
  Iterable<Flight<T>> get visible => _visible;
  void add(T value, double width, double speed, {
    bool priority = false,bool local = false,Duration queuedFor=Duration.zero,
  }) {
    if (width <= 0 || speed <= 0 || !width.isFinite || !speed.isFinite) {
      onRetired?.call(value);
      return;
    }
    final age=queuedFor.isNegative ? Duration.zero : queuedFor;
    final lifetime=local || priority?maxAge*2:maxAge;
    if (age > lifetime) {
      onRetired?.call(value);
      return;
    }
    // Text layout runs before advance(). A full queue from before a stall
    // may already be stale, including any protected priority items in it.
    if (waitingCount>=limit) _expireWaiting();
    if (waitingCount>=limit) {
      if (_waiting.isNotEmpty) {
        onRetired?.call(_waiting.removeFirst().value);
      } else if (_urgent.isNotEmpty && (priority || local)) {
        onRetired?.call(_urgent.removeFirst().value);
      } else if (local) {
        onRetired?.call(_local.removeFirst().value);
      } else {
        onRetired?.call(value);
        return;
      }
    }
    // FIFO within each urgency, including a whole batch in the same frame.
    final queue=local?_local:priority?_urgent:_waiting;
    final arrived=_queuedNow-age;
    queue.addLast(_Pending(value,width,speed,arrived));
    _rememberExpiry(arrived+lifetime);
  }

  void _rememberExpiry(Duration deadline) {
    if (_nextExpiry==null || deadline<_nextExpiry!) _nextExpiry=deadline;
  }

  void _expireWaiting() {
    if (waitingCount==0) {
      _nextExpiry=null;
      return;
    }
    final now=_queuedNow;
    // Placement may follow a delayed text layout. Deadlines need not be
    // sorted, but only scan the queues when the first one could expire.
    if (_nextExpiry!=null && now<=_nextExpiry!) return;
    _nextExpiry=null;
    void expire(Queue<_Pending<T>> queue,Duration lifetime) {
      queue.removeWhere((p) {
        final deadline=p.at+lifetime;
        if (deadline>=now) {
          _rememberExpiry(deadline);
          return false;
        }
        onRetired?.call(p.value);
        return true;
      });
    }
    expire(_local,maxAge*2);
    expire(_urgent,maxAge*2);
    expire(_waiting,maxAge);
  }

  /// Avoid flushing ordinary pre-stall work alongside a post-stall burst.
  /// Priority items (including local posts) still use their original deadlines.
  void discardWaiting({bool keepPriority=false,bool keepLocal=false}) {
    if (!keepPriority && !keepLocal) {
      for (final item in _local) { onRetired?.call(item.value); }
      _local.clear();
    }
    if (!keepPriority) {
      for (final item in _urgent) { onRetired?.call(item.value); }
      _urgent.clear();
    }
    for (final item in _waiting) { onRetired?.call(item.value); }
    _waiting.clear();
    if (_local.isEmpty && _urgent.isEmpty) _nextExpiry=null;
  }

  // While the player is paused a locally posted message still has a clock.
  // The first remote item on each lane and everything behind it must freeze
  // together. Earlier local messages and wholly local lanes can keep moving.
  Duration? _frozenAt;
  final _stoppedRows=<int,Duration>{};
  bool _frozen(Flight<T> item) {
    final cutoff=_stoppedRows[item.lane];
    return cutoff!=null && item.start>=cutoff;
  }
  bool get _movingLocal=>_localCount>0 &&
      (_stoppedRows.isEmpty || _visible.any((item)=>item.local && !_frozen(item)));
  bool get localWork=>_local.isNotEmpty || _movingLocal;
  bool get remotePaused=>_frozenAt!=null;

  void _pauseRemote(bool freeze) {
    if (freeze==(_frozenAt!=null)) return;
    if (freeze) {
      release();
      _frozenAt=_now;
      for (final item in _visible) {
        if (!item.local) _stoppedRows.putIfAbsent(item.lane,()=>item.start);
      }
    } else {
      _shift(_frozen,_now-_frozenAt!);
      _frozenAt=null;
      _stoppedRows.clear();
    }
  }

  void _shift(bool Function(Flight<T>) moves,Duration shift) {
    if (shift==Duration.zero) return;
    for (var i=0;i<_visible.length;i++) {
      final item=_visible[i];
      if (!moves(item)) continue;
      final next=Flight<T>._placed(item.value,item.width,item.lane,item.speed,item.start+shift,item.local,item._entry);
      _visible[i]=next;
      if (identical(_tail[item.lane],item)) _tail[item.lane]=next;
    }
  }

  Flight<T>? _pressed;
  Duration? _pressedAt;
  // Freeze the selected item and its followers. Older messages can leave
  // normally. No new arrival can overtake a stationary item in this lane.
  bool _held(Flight<T> item) => item.lane == _pressed?.lane && item.start >= _pressed!.start;
  Duration clockOf(Flight<T> item) => _held(item)?_pressedAt!:_frozenAt!=null && _frozen(item)?_frozenAt!:_now;

  // With a single row, pressing its leader also freezes all followers.
  // An earlier flight or another occupied row still needs the frame clock.
  bool get allHeld=>_pressed!=null && _tail.length==1 && _visible.isNotEmpty &&
      identical(_visible.first,_pressed);

  /// Called after admission. An empty queue is not enough to infer that
  /// movement stopped, and queued work alone need not consume a vsync.
  /// Local posts are not subject to the remote message limit.
  bool canWaitForSpace(int rows,{required bool remoteFull}) {
    if (remotePaused) {
      // A paused remote blocks the rest of its lane, including local
      // followers. Only a moving local or an open row needs another vsync.
      if (_movingLocal) return false;
      if (_local.isEmpty || rows<=0) return true;
      for (var lane=0; lane<rows; lane++) {
        if (!_stoppedRows.containsKey(lane)) return false;
      }
      return true;
    }
    if (_visible.isNotEmpty && !allHeld) return false;
    if (rows<=0 || waitingCount==0 || remoteFull && _local.isEmpty) return true;
    return rows==1 && _pressed?.lane==0;
  }

  void press(Flight<T> item) {
    if (_frozenAt!=null || _pressed != null || !_visible.contains(item)) return;
    _pressed = item;
    _pressedAt = _now;
  }

  void release() {
    if (_pressed == null) return;
    _shift(_held,_now-_pressedAt!);
    _pressed = null;
    _pressedAt = null;
  }

  // Fit the tail back into a narrower viewport. Translate a whole row by
  // the same amount towards its exit, preserving every gap and shortening
  // the time a faster follower can close it. Keep a held or paused leader
  // on screen even if the rest of the row has to wait off the entry edge.
  void _narrow(double width) {
    final shifts=<int,double>{};
    for (final tail in _tail.values) {
      final end=tail.x(_width,clockOf(tail))+tail.width;
      final distance=math.min(_width,end)-width;
      if (distance>0) shifts[tail.lane]=distance;
    }
    if (shifts.isEmpty) return;
    if (_pressed!=null || _stoppedRows.isNotEmpty) {
      for (final item in _visible) {
        final shift=shifts[item.lane];
        if (shift==null || !identical(item,_pressed) && _stoppedRows[item.lane]!=item.start) continue;
        final left=item.x(_width,clockOf(item));
        if (left<=0) {
          shifts.remove(item.lane);
        } else if (left<shift) {
          shifts[item.lane]=left;
        }
      }
    }
    for (var i=0;i<_visible.length;i++) {
      final item=_visible[i],shift=shifts[item.lane];
      if (shift==null) continue;
      final next=Flight<T>._placed(item.value,item.width,item.lane,item.speed,
          item.start,item.local,(item._entry??_width)-shift);
      _visible[i]=next;
      if (identical(_pressed,item)) _pressed=next;
      if (identical(_tail[item.lane],item)) _tail[item.lane]=next;
    }
  }

  void advance(Duration time, double width, int count, {
    int maximum=120,int perFrame=4,int? retainRows,bool localOnly=false,
    bool Function(T value,int lane)? preferLane,
  }) {
    advanceClock(time,width,localOnly:localOnly);
    admit(count,maximum:maximum,perFrame:perFrame,retainRows:retainRows,preferLane:preferLane);
  }

  /// Retire expired reservations before the renderer measures the new grid.
  /// A tall item leaving this frame must not displace the remaining rows.
  void advanceClock(Duration time,double width,{bool localOnly=false}) {
    _pauseRemote(localOnly);
    if (time > _now) _now = time;
    _expireWaiting();
    // A transient zero-size layout during rotation is not a new grid.
    _sized=width>0 && width.isFinite;
    if (_sized) {
      if (width<_width && _visible.isNotEmpty) _narrow(width);
      _width=width;
    }
    _visible.removeWhere((p) {
      if (p.x(_width, clockOf(p)) + p.width > 0) return false;
      if (identical(_tail[p.lane], p)) _tail.remove(p.lane);
      _retire(p);
      return true;
    });
  }

  /// Use the dimensions and clock settled by [advanceClock] for admissions.
  void admit(int count,{
    int maximum=120,int perFrame=4,int? retainRows,
    bool Function(T value,int lane)? preferLane,
  }) {
    if (!_sized) return;
    // A font lookup or a stalled frame may have consumed the remainder
    // of a packet's lifetime since advanceClock. Age the pending queue
    // once more without advancing the motion clock or existing flights.
    if (waitClock!=null && waitingCount>0) _expireWaiting();
    final width=_width,localOnly=_frozenAt!=null;
    // Pinned messages can temporarily cover a lane. Keep its exit clock
    // and last reservation, but never admit new messages into a covered row.
    final retainedRows=math.max(count,retainRows??count);
    if (retainedRows < _count) {
      if (_pressed!=null && _pressed!.lane>=retainedRows) release();
      _visible.removeWhere((item) {
        if (item.lane < retainedRows) return false;
        _retire(item);
        return true;
      });
      _tail.removeWhere((lane,_) => lane >= retainedRows);
      _stoppedRows.removeWhere((lane,_)=>lane>=retainedRows);
    }
    _count = retainedRows;
    if (count<=0 || perFrame<=0 || waitingCount==0 || _local.isEmpty && (localOnly || remoteVisible>=maximum)) return;
    // Compute the tail of each eligible row once per admission pass. A same-
    // frame burst cannot pick a row twice. Prefer an empty row, otherwise the
    // largest available gap; equal candidates keep their top-to-bottom order.
    _reserveOpenings(count);
    var available=0;
    for (var lane=0;lane<count;lane++) {
      _ends[lane]=-1;
      if (lane==_pressed?.lane || localOnly && _stoppedRows.containsKey(lane)) continue;
      final previous=_tail[lane];
      if (previous==null) {
        _ends[lane]=0;
        _ceilings[lane]=double.infinity;
        available++;
        continue;
      }
      // A resize can expose space between two ticks of the same clock.
      // Hold and pause boundaries rely on strictly ordered starts per row.
      if (previous.start>=_now) continue;
      final end=previous.x(width,_now)+previous.width;
      if (!end.isFinite || end<=0 || end+gap>width) continue;
      // Separation is linear. Check entry above and the prior exit here.
      final ceiling=previous.speed*((width-gap)/end);
      if (ceiling<=0) continue;
      _ends[lane]=end;
      _ceilings[lane]=ceiling;
      available++;
    }
    var admitted=0;
    while (admitted<perFrame && available>0 && waitingCount>0) {
      final local=_local.isNotEmpty;
      if (!local && (localOnly || remoteVisible>=maximum)) break;
      final p=(local?_local:_urgent.isNotEmpty?_urgent:_waiting).removeFirst();
      int best=-1;
      bool preferred=false;
      for (var lane=0;lane<count;lane++) {
        final end=_ends[lane];
        if (end<0) continue;
        final clear=preferLane?.call(p.value,lane)??true;
        if (best<0 || (clear && !preferred) || (clear==preferred && end<_ends[best])) {
          best=lane;
          preferred=clear;
          if (clear && end==0) break;
        }
      }
      _ends[best]=-1;
      available--;
      final placed=Flight<T>._placed(p.value,p.width,best,math.min(p.speed,_ceilings[best]),_now,local,width);
      if (local) _localCount++;
      _visible.add(placed);
      _tail[best]=placed;
      admitted++;
    }
  }

  // The visible row count usually stays constant for thousands of frames.
  // Reserve scratch space only when it grows. A negative end marks an
  // occupied or held lane; zero means there is no predecessor.
  List<double> _ends=const [];
  List<double> _ceilings=const [];
  void _reserveOpenings(int count) {
    if (_ends.length>=count) return;
    _ends=List<double>.filled(count,-1);
    _ceilings=List<double>.filled(count,0);
  }

  void removeWhere(bool Function(T) match) {
    if (_pressed != null && match(_pressed!.value)) release();
    bool remove(_Pending<T> item) {
      if (!match(item.value)) return false;
      onRetired?.call(item.value);
      return true;
    }
    _local.removeWhere(remove);
    _urgent.removeWhere(remove);
    _waiting.removeWhere(remove);
    final changed = <int>{};
    var lostStop=false;
    _visible.removeWhere((item) {
      if (!match(item.value)) return false;
      if (!item.local && _stoppedRows[item.lane]==item.start) lostStop=true;
      if (identical(_tail[item.lane],item)) changed.add(item.lane);
      _retire(item);
      return true;
    });
    // Only withdrawing the first remote in a paused row can free local
    // followers. Account for their wait before finding the new boundary.
    if (lostStop) {
      _pauseRemote(false);
      _pauseRemote(true);
    }
    if (changed.isEmpty) return;
    for (final i in changed) { _tail.remove(i); }
    for (final item in _visible.reversed) {
      if (changed.remove(item.lane)) _tail[item.lane] = item;
      if (changed.isEmpty) break;
    }
  }

  void clear() {
    _pressed = null;
    _pressedAt = null;
    _frozenAt=null;
    _stoppedRows.clear();
    discardWaiting();
    for (final item in _visible) { _retire(item); }
    _visible.clear();
    _tail.clear();
    _width=0;
    _sized=false;
    _count=0;
    _now = Duration.zero;
  }
}
