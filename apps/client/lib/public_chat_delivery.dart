part of 'public_red_pages.dart';

/// Each listener can spend seconds verifying a replacement programme.
/// A broadcast subscription paused directly would buffer *every* packet
/// internally. Keep only a bounded, ordered backlog per reader instead.
final class _VisitorDelivery {
  _VisitorDelivery(this.output,this.pressure,this.detach);
  final MultiStreamController<Json> output;
  final void Function(bool) pressure;
  final void Function(bool) detach;
  static const _maxPages=128,_maxUnits=2*1024*1024;
  final _waiting=ListQueue<({Json page,_VisitorBatch? batch})>();
  final _parts=<_VisitorBatch,int>{};
  StreamSubscription<Json>? _source;
  Timer? _scheduled;
  int _units=0;
  bool _pressed=false,_ended=false,_cancelled=false;
  Object? _error;
  StackTrace? _trace;

  void listen(Stream<Json> source) {
    output.onResume=_schedule;
    output.onCancel=_cancel;
    _source=source.listen(_accept,onDone:_finish,onError:_fail,cancelOnError:true);
  }

  void _signal() {
    final next=_waiting.length>=_maxPages~/2 || _units>=_maxUnits~/2;
    if (next==_pressed) return;
    _pressed=next;
    pressure(next);
  }

  void _accept(Json page) {
    if (_cancelled || _ended) return;
    if (_waiting.isEmpty && !output.isPaused) {
      output.addSync(page);
      return;
    }
    // Up to eight Xiaohongshu batches can belong to one host read.
    // Charge that whole read once per reader until its last queued part
    // leaves. A slow recorder must not consume the live viewer's budget.
    final batch=_pageBatch[page];
    final units=batch==null?256:_parts.containsKey(batch)?0:batch.units;
    if (_waiting.length>=_maxPages || units>_maxUnits-_units) {
      // A second, healthy subscriber may still need the visitor. End
      // only this reader and let its own reconnect policy decide.
      unawaited(_cancel());
      output.addError(const Failure(Problem.transport,'访客页面数据量过大'));
      unawaited(output.close());
      return;
    }
    if (batch!=null) _parts[batch]=(_parts[batch]??0)+1;
    _waiting.add((page:page,batch:batch));
    _units+=units;
    _signal();
    _schedule();
  }

  void _fail(Object error,StackTrace trace) {
    _error=error;
    _trace=trace;
    _finish();
  }

  void _finish() {
    _ended=true;
    _schedule();
  }

  void _schedule() {
    if (_cancelled || output.isPaused || _scheduled!=null ||
        _waiting.isEmpty && !_ended) return;
    _scheduled=Timer(Duration.zero,_drain);
  }

  void _drain() {
    _scheduled=null;
    if (_cancelled || output.isPaused) return;
    // Yield between small batches after a long scene verification.
    for (var n=0;n<4 && _waiting.isNotEmpty;n++) {
      final item=_waiting.removeFirst();
      final batch=item.batch;
      if (batch==null) {
        _units-=256;
      } else {
        final remaining=_parts[batch]!-1;
        if (remaining==0) {
          _parts.remove(batch);
          _units-=batch.units;
        } else {
          _parts[batch]=remaining;
        }
      }
      _signal();
      output.addSync(item.page);
      if (_cancelled || output.isPaused) return;
    }
    if (_waiting.isNotEmpty) {
      _schedule();
    } else if (_ended) {
      final error=_error;
      if (error!=null) output.addError(error,_trace);
      unawaited(output.close());
    }
  }

  Future<void> _cancel() async {
    if (_cancelled) return;
    _cancelled=true;
    _scheduled?.cancel();
    _waiting.clear();
    _parts.clear();
    _units=0;
    detach(_pressed);
    _pressed=false;
    await _source?.cancel();
  }
}

// Costs only live while their decoded packets are reachable. Synthetic
// ready/verification events contain no chat content and use a fixed cost.
final class _VisitorBatch {
  _VisitorBatch(this.units);
  final int units;
}
final _pageBatch=Expando<_VisitorBatch>();
