part of 'agenda.dart';

// Only an observed end *after* a delivered live event can distinguish a
// restart on channels that provide neither an occurrence ID nor a clock.
// This device-only record contains no room snapshot or playback address.
typedef _EndMark=({int claimed,int ended,int? profile});

final class _ConfirmedEnds {
  _ConfirmedEnds(this.library);
  static const _key='watchConfirmedEnds';
  final Library library;
  final _marks=<String,_EndMark>{};
  final _before=<String,_EndMark?>{};
  Timer? _timer;
  Object? _generation;

  static Map<String,_EndMark> _decode(Object? raw) {
    final result=<String,_EndMark>{};
    if (raw is! Json) return result;
    for (final item in raw.entries.take(_agendaReceiptLimit)) {
      if (!item.key.startsWith('live/') || item.key.length>256) continue;
      if (item.value case [int claim,int end,int? profile]) {
        if (claim>0 && end>=claim && end<=8640000000000000) {
          result[item.key]=(claimed:claim,ended:end,profile:profile);
        }
      }
    }
    return result;
  }

  void load(Object? generation) {
    _timer?.cancel();
    _timer=null;
    _generation=generation;
    _before.clear();
    _marks..clear()..addAll(_decode(library.preference(_key)));
  }

  void _write(String id,_EndMark? mark) {
    final old=_marks[id];
    if (old==mark) return;
    _before.putIfAbsent(id,()=>old);
    if (mark==null) {
      _marks.remove(id);
    } else {
      _marks[id]=mark;
    }
    // One status batch can report many endings in the same event loop.
    _timer??=Timer(const Duration(milliseconds:200),flush);
  }

  void remove(String id)=>_write(id,null);

  void forgetSource(String source) {
    for (final id in _marks.keys.where((id)=>id.startsWith('live/'+source+':')).toList()) {
      remove(id);
    }
  }

  void observe(Appointment job,DateTime now,int? profile) {
    final stamp=now.millisecondsSinceEpoch;
    if (job.claimed<=0 || job.claimed>stamp) return;
    final prior=_marks[job.id];
    if (prior!=null && prior.claimed==job.claimed && prior.profile==profile &&
        prior.ended<=stamp) return;
    if (prior==null && _marks.length>=_agendaReceiptLimit) remove(_marks.keys.first);
    _write(job.id,(claimed:job.claimed,ended:stamp,profile:profile));
  }

  bool restarted(Appointment job,DateTime now,int? profile) {
    final mark=_marks[job.id];
    if (mark==null) return false;
    return mark.claimed==job.claimed && mark.profile==profile &&
        now.millisecondsSinceEpoch-mark.ended>=const Duration(minutes:2).inMilliseconds;
  }

  // A status sample must not change the editor revision, invalidate a
  // user's open form or restore another window's already consumed mark.
  void flush() {
    _timer?.cancel();
    _timer=null;
    if (_before.isEmpty) return;
    try {
      final raw=library.preference(_key);
      final merged=_decode(raw);
      for (final entry in _before.entries) {
        final id=entry.key;
        if (merged[id]!=entry.value) continue;
        final mark=_marks[id];
        if (mark==null) {
          merged.remove(id);
        } else {
          if (!merged.containsKey(id) && merged.length>=_agendaReceiptLimit) merged.remove(merged.keys.first);
          merged[id]=mark;
        }
      }
      final saved=replacePreferenceGroup(library,{
        WatchAgenda._versionKey:_generation,_key:raw,
      },{_key:{for (final e in merged.entries)
        e.key:[e.value.claimed,e.value.ended,e.value.profile]}});
      if (saved) {
        _marks..clear()..addAll(merged);
        _before.clear();
      }
    } catch (_) {
      // A full/busy disk must not turn a background sample into an exit.
      // Leave the in-memory evidence intact for the next normal flush.
    }
  }

  void advance(Object? generation) {
    _generation=generation;
  }
}
