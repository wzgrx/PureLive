part of 'video_annotations.dart';

/// Bounded server-cursor timeline. Playback ticks drive reads and delivery.
/// There is no fetch loop on empty pages and no separate wall clock for cues.
final class _CursorQueue {
  _CursorQueue(this.owner,this.source);
  final VideoTextClock owner;
  final CursorComments source;
  final _pending=<VideoComment>[];
  final _seen=<String>{};
  final _elapsed=Stopwatch()..start();
  int _ticket=0,_nextRead=0,_retryAt=0,_failures=0;
  int? _next,_enteredAt;
  bool _loading=false,_end=false;
  bool get needsTicks=>_pending.isNotEmpty || (!_end && !owner.limited && _failures<2);

  void reset() {
    ++_ticket;
    _pending.clear();
    _seen.clear();
    _next=_enteredAt=null;
    _nextRead=0;
    _loading=_end=false;
    _retryAt=_failures=0;
    _status(owner.limited?VideoTextStatus.failed:VideoTextStatus.idle);
  }

  void retry() {
    if (_failures==0 || owner.limited) return;
    _retryAt=_failures=0;
    _status(VideoTextStatus.idle);
  }

  void _status(VideoTextStatus value) {
    if (owner.commentState==value) return;
    owner.commentState=value;
    owner._notify();
  }

  void tick(int now) {
    // The playback or seek origin is the lower bound for this entire
    // sequence. Later server cursors are request positions, not seek events.
    _enteredAt??=now;
    if (!owner._play || owner.limited) return;
    var used=0,shown=0;
    while (used<_pending.length && _pending[used].atMs<=now) {
      final row=_pending[used++];
      if (now-row.atMs<=2000 && shown++<40) owner.present(row);
    }
    if (used>0) _pending.removeRange(0,used);
    // Reserve enough room for a complete cursor page. Advancing after
    // truncating its tail would permanently lose those messages.
    if (_loading || _end || _failures>=2 || _pending.length>1000 ||
        now<_retryAt || _elapsed.elapsedMilliseconds<_nextRead) return;
    final cursor=_next;
    if (cursor!=null && cursor>now+20000) return;
    // On resume after a slow or failed page, skip material already off screen.
    final start=cursor==null || cursor<now-2000 ? now : cursor;
    if (start>=owner.clock.length) return;
    unawaited(_read(start));
  }

  Future<void> _read(int start) async {
    final ticket=++_ticket;
    final origin=_enteredAt??start;
    final intent=owner.clock.intent;
    bool valid()=>ticket==_ticket && owner._wantsMessages && !owner.clock.ended &&
        !owner.clock.seeking && owner.clock.intent==intent;
    _loading=true;
    _nextRead=_elapsed.elapsedMilliseconds+400;
    if (_pending.isEmpty) _status(VideoTextStatus.loading);
    try {
      final page=await source.readFrom(start).timeout(const Duration(seconds:12));
      if (!valid()) return;
      final now=owner._time;
      final length=owner.clock.length;
      final next=page.nextMs;
      _end=next==null || next<=start || next>=length;
      _next=_end?null:next;
      _failures=_retryAt=0;
      final incoming=<VideoComment>[];
      for (final row in page.rows) {
        if (row.atMs<origin || row.atMs<now-2000 || row.atMs>=length || !_seen.add(row.key)) continue;
        incoming.add(row);
        if (_seen.length>4000) _seen.remove(_seen.first);
      }
      if (incoming.isNotEmpty) {
        if (_pending.isEmpty || _pending.last.atMs<=incoming.first.atMs) {
          _pending.addAll(incoming);
        } else {
          // Pages may overlap. Earlier arrivals win ties at a boundary.
          final merged=<VideoComment>[];
          var left=0,right=0;
          while (left<_pending.length && right<incoming.length) {
            merged.add(_pending[left].atMs<=incoming[right].atMs?_pending[left++]:incoming[right++]);
          }
          merged.addAll(_pending.skip(left));
          merged.addAll(incoming.skip(right));
          _pending..clear()..addAll(merged);
        }
      }
      _status(_pending.isEmpty?VideoTextStatus.absent:VideoTextStatus.ready);
    } catch (error) {
      if (!valid()) return;
      if (owner._restricted(error)) {
        owner._limited=true;
        _pending.clear();
        _seen.clear();
      } else {
        _failures++;
        _retryAt=owner._time+10000;
      }
      _status(VideoTextStatus.failed);
    } finally {
      if (ticket==_ticket) _loading=false;
    }
  }
}
