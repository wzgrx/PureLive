part of '../astra_presentation.dart';

final class _OverlayTransfer {
  _OverlayTransfer(this.key,this.clip);
  final int key;
  final _Clip clip;
  int index=0;
  bool get canSend=>clip.ready.isCompleted || index==0 && clip.frames.isNotEmpty;
}

/// The native view requests numbers only after it has placed and ellipsized
/// each line. URLs, file paths, byte ranges and platform IDs stay in Dart.
final class _OverlayArt {
  _OverlayArt(this.pool,this.send,this.visible);
  final _PicturePool pool;
  final OverlayPaint send;
  final bool Function() visible;
  static int _sequence=0;
  final _numbers=<_ClipKey,int>{};
  final _pending=<int,_ClipKey>{};
  final _jobs=<int,_OverlayTransfer>{};
  final _cooldown=<int,Duration>{};
  bool _writing=false;

  int _number(_ClipKey key) {
    final n=_numbers.remove(key)??(++_sequence);
    _numbers[key]=n;
    if (_numbers.length>72) {
      final old=_numbers.remove(_numbers.keys.first);
      _cooldown.remove(old);
    }
    return n;
  }

  ({String text,List<Json> slots}) describe(ChatEvent event,(String,String) words,{required bool plain}) {
    final slots=<Json>[];
    final buffer=StringBuffer();
    void slot(_ClipKey key,String fallback) {
      if (fallback.isEmpty || fallback.length>64 || slots.length>=24) {
        buffer.write(fallback);
        return;
      }
      slots.add({'offset':buffer.length,'asset':_number(key),'fallback':fallback});
      buffer.write('\ufffc');
    }
    if (event.kind==ChatKind.gift && event.gift!=null) {
      final icon=plain?null:event.gift?.icon;
      if (icon!=null && icon.scheme=='https' && icon.host.isNotEmpty && icon.userInfo.isEmpty) {
        slot((icon,null,null),'◆');
        buffer.write(' ');
      } else {
        buffer.write('◆ ');
      }
    }
    buffer.write(_FlightText.single(words.$1));
    final body=words.$2;
    int start=0;
    // Only known emotes have UTF-16 offsets. A localized gift sentence
    // can have a different length and must not inherit the old offsets.
    if (!plain && body.startsWith(event.text)) {
      for (final image in event.pictures) {
        buffer.write(_FlightText.single(body.substring(start,image.start)));
        final code=_pictureFallback(_FlightText.single(body.substring(image.start,image.end)));
        if (image.symbolOnly) {
          buffer.write(code);
        } else {
          slot((image.url,image.asset,image.range),code);
        }
        start=image.end;
      }
    }
    buffer.write(_FlightText.single(body.substring(start)));
    final raw=buffer.toString();
    final trimmed=raw.trimLeft();
    final shift=raw.length-trimmed.length;
    final text=trimmed.trimRight().characters.take(160).toString();
    slots.removeWhere((item) {
      final offset=(item['offset'] as int)-shift;
      item['offset']=offset;
      return offset<0 || offset>=text.length || text.codeUnitAt(offset)!=0xfffc;
    });
    return (text:text,slots:slots);
  }

  void request(List<int> wanted) {
    if (!visible()) {clear();return;}
    final need=wanted.take(72).toSet();
    for (final job in _jobs.values.toList()) {
      if (!need.contains(job.key)) _release(job);
    }
    _pending.clear();
    final now=_ChatPaint.clock.elapsed;
    _cooldown.removeWhere((_,until)=>until<=now);
    for (final pair in _numbers.entries.toList().reversed) {
      final key=pair.value;
      if (need.contains(key) && !_jobs.containsKey(key) && !_cooldown.containsKey(key)) {
        _pending[key]=pair.key;
      }
    }
    _fill();
  }

  void _fill() {
    while (_pending.isNotEmpty && _jobs.length<8 && visible()) {
      final key=_pending.keys.first;
      final clip=pool._acquire(_pending.remove(key)!);
      if (clip==null) continue;
      final job=_OverlayTransfer(key,clip);
      _jobs[key]=job;
      void notify() {
        if (identical(_jobs[key],job)) _wake();
      }
      unawaited(clip.poster.then<void>((_)=>notify()));
      unawaited(clip.ready.future.then<void>((_)=>notify()));
    }
  }

  void _release(_OverlayTransfer job) {
    if (!identical(_jobs[job.key],job)) return;
    _jobs.remove(job.key);
    job.clip.release();
  }

  void _wake() {
    if (_writing) return;
    _writing=true;
    unawaited(_write());
  }

  // Only one pixel buffer crosses the channel at a time. A newly decoded
  // poster goes first; subsequent animation frames rotate among the clips.
  Future<void> _write() async {
    try {
      while (_jobs.isNotEmpty) {
        if (!visible()) {clear();return;}
        final ready=_jobs.values.where((job)=>job.canSend);
        final job=ready.where((j)=>j.index==0).firstOrNull??ready.firstOrNull;
        if (job==null) return;
        final key=job.key;
        bool active()=>identical(_jobs[key],job) && visible();
        final clip=job.clip;
        bool more=false;
        try {
          if (job.index<clip.frames.length) {
            final frame=clip.frames[job.index];
            // A withdrawal can release the pool's last reference during
            // readback. Hold this one frame independently until it returns.
            final image=frame.$1.clone();
            final w=image.width,h=image.height;
            final ByteData? bytes;
            try {
              bytes=await image.toByteData(format:ui.ImageByteFormat.rawRgba);
            } finally {
              image.dispose();
            }
            if (bytes!=null && bytes.lengthInBytes==w*h*4 && active()) {
              final last=clip.ready.isCompleted && job.index==clip.frames.length-1;
              final reply=await send({
                'art':key,'index':job.index,'w':w,'h':h,'end':frame.$2,'last':last,
                'rgba':Uint8List.sublistView(bytes),
              });
              more=!last && reply!=null && reply.contains(key);
            } else if (active()) {
              await send({'art':key,'stop':true});
            }
          } else if (active()) {
            // A single poster may already have been sent before the codec
            // completed, or an incomplete stream may have reverted to it.
            if (clip.frames.isEmpty) _cooldown[key]=_ChatPaint.clock.elapsed+const Duration(seconds:8);
            await send({'art':key,'stop':true});
          }
        } catch (_) {
          if (active()) await send({'art':key,'stop':true});
        }
        if (!identical(_jobs[key],job)) continue;
        if (more && visible()) {
          job.index++;
          _jobs.remove(key);
          _jobs[key]=job;
        } else {
          _release(job);
          _fill();
        }
      }
    } finally { _writing=false; }
  }

  void clear() {
    _pending.clear();
    _numbers.clear();
    _cooldown.clear();
    for (final job in _jobs.values.toList()) {
      _release(job);
    }
  }
}
