import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'replay_progress.dart';

/// The host interpolates between samples. Do not rebuild a notification for
/// every native clock tick, but publish the first sample after a seek, a rate
/// change or EOF even when the playhead moved by less than one second.
final class SystemReplayClock {
  ReplayProgress? _clock;
  StreamSubscription<void>? _changes;
  SystemTrack? _sent;
  int _intent=-1;
  final _since=Stopwatch();

  void bind(ReplayProgress? clock,void Function() refresh) {
    if (identical(_clock,clock)) return;
    clear();
    if (clock==null || clock.closed) return;
    _clock=clock;
    _changes=clock.changes.listen((_) {
      if (!identical(_clock,clock) || clock.closed || clock.seeking ||
          !clock.sampled && !clock.ended) return;
      final sent=_sent;
      if (sent==null || _intent!=clock.intent || sent.lengthMs!=clock.chapterLength ||
          sent.rate!=clock.speed || (_since.elapsedMilliseconds>=10000 &&
          (sent.positionMs-clock.chapterTarget).abs()>=250)) refresh();
    });
  }

  SystemTrack? read({required bool previous,required bool next}) {
    final clock=_clock;
    if (clock==null || clock.closed) return null;
    // Resuming from EOF clears ended only after the native call returns.
    // A concurrent host update must not publish its pending target or mark
    // that intent as sent before the decoder has confirmed a new sample.
    final known=clock.sampled || clock.ended && !clock.seeking;
    final length=known?clock.chapterLength:_sent?.lengthMs??0;
    final position=known?clock.chapterTarget:_sent?.positionMs??0;
    if (known) _intent=clock.intent;
    _since..reset()..start();
    return _sent=(positionMs:position.clamp(0,length).toInt(),lengthMs:length,
        rate:clock.speed,music:false,previous:previous,next:next);
  }

  void clear() {
    _clock=null;
    _changes?.cancel().ignore();
    _changes=null;
    _sent=null;
    _intent=-1;
    _since..stop()..reset();
  }
}
