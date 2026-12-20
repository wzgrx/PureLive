import 'dart:async';
import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';

typedef _Comment = ({int ms, ChatEvent event, int weight});

/// A private, bounded presentation history for one opened live line. The
/// transcript, moderation, accounting and paid-message expiry stay live.
/// The DVR does not reconnect to chat or reinject messages into ChatSession.
final class RewindComments {
  RewindComments({required this.present,required this.clearScreen,this.onChanged,this.onCursor});

  /// Reuse the very same clock samples as the rolling comment history.
  /// A discontinuity invalidates pending caption requests. Ordinary ticks
  /// update historical captions without opening another audio subscription.
  final void Function(LiveBuffer source,Duration? media,bool live,bool jump)? onCursor;
  void _publishCursor(int? media,{required bool live,required bool jump}) {
    final owner=_source;
    if (owner!=null) onCursor?.call(owner,media==null?null:Duration(milliseconds:media),live,jump);
  }

  void syncCursor() {
    if (!_behind) return;
    final origin=_origin;
    _publishCursor(origin==null?null:_playhead-origin,live:false,jump:true);
  }

  final void Function()? onChanged;
  StreamSubscription<void>? _resets;
  Future<LiveWindow?>? _beforePause;
  bool _resuming=false,_continueWhilePaused=false;
  int _windowEpoch=0;
  int get windowEpoch=>_windowEpoch;
  bool get moving=>_moving || _resuming;

  final void Function(ChatEvent, {required bool replay}) present;
  final void Function() clearScreen;
  final _clock = Stopwatch();
  final _items = ListQueue<_Comment>();
  LiveBuffer? _source;
  int _weight = 0, _generation = 0;
  int? _pausedAt;
  bool _moving = false, _reading = false;
  Timer? _pulse;
  int _nextPoll = 0, _clockAt = 0, _playhead = 0, _through = 0;
  int? _origin, _target;
  int _liveDelay = 0;
  bool _anchored = false;
  int get _now => _clock.elapsedMilliseconds;
  bool get _behind => _pulse != null;
  bool get delayed => _behind;

  void bind(LiveBuffer? source,{required bool paused,bool viewerPause=true,
      bool continueWhilePaused=false}) {
    if (!identical(source,_source)) {
      final hadSource=_source!=null;
      dispose();
      _source=source;
      if (source!=null) {
        _clock.start();
        if (source is LiveWindowRecovery) {
          final owner=source;
          _resets=(source as LiveWindowRecovery).liveWindowResets.listen((_) {
            if (!identical(owner,_source)) return;
            _generation++;
            _windowEpoch++;
            _reading=_moving=_resuming=false;
            _beforePause=null;
            if (_pausedAt!=null) _pausedAt=_now;
            _stopPulse();
            _publishCursor(null,live:true,jump:true);
            clearHistory();
            clearScreen();
            onChanged?.call();
          });
        }
      }
      if (hadSource) clearScreen();
    }
    _continueWhilePaused=continueWhilePaused;
    if (source==null || paused==(_pausedAt!=null)) return;
    if (paused) {
      _pausedAt=_now;
      // A read issued before pause can complete after the next resume.
      // Discard it without cancelling an explicit seek still in flight.
      if (_resuming || _reading) {
        _generation++;
        _resuming=false;
        _reading=false;
      }
      // Initial buffering has no prior playhead. A deliberate pause can
      // retain its actual frame even while the live edge keeps advancing.
      _beforePause=viewerPause && !_behind && !_moving?_sample(source):null;
      return;
    }
    final held=_pausedAt;
    final sample=_beforePause;
    _beforePause=null;
    _pausedAt=null;
    if (_behind) {
      _nextPoll=0;
      _anchored=false;
      _tick();
    } else if (held!=null && sample!=null && !_moving && _now-held>=400) {
      _resuming=true;
      unawaited(_resumeFrom(source,sample,held,++_generation));
    }
  }

  Future<void> _resumeFrom(LiveBuffer source,Future<LiveWindow?> atPause,int held,int ticket) async {
    try {
      final afterRead=_sample(source);
      final before=await atPause;
      final after=await afterRead;
      if (ticket!=_generation || _pausedAt!=null || before==null || after==null) return;
      final now=_now;
      final a=before.mediaTime,b=after.mediaTime;
      if ((a==null)!=(b==null)) return;
      final elapsed=now-held;
      final moved=a!=null && b!=null ? (b-a).inMilliseconds :
          elapsed-(after.delay-before.delay).inMilliseconds;
      final lag=elapsed-moved;
      // Some backends resume at the live edge, others resume the paused
      // frame. Never add an artificial delay to a decoder already caught up.
      if (moved < -1000 || lag<400 || lag>after.span.inMilliseconds+1000) return;
      _liveDelay=before.delay.inMilliseconds;
      clearScreen();
      _beginHistory(held+moved,now,b?.inMilliseconds,awaitFrame:false);
    } finally {
      if (ticket==_generation) _resuming=false;
    }
  }

  void _beginHistory(int position,int now,int? media,{required bool awaitFrame}) {
    _playhead=position;
    _through=position-1;
    _origin=media==null?null:position-media;
    _target=awaitFrame?media:null;
    _nextPoll=now+(awaitFrame?120:0);
    _clockAt=now;
    _anchored=!awaitFrame;
    _pulse=Timer.periodic(const Duration(milliseconds:100),(_)=>_tick());
    _publishCursor(media,live:false,jump:true);
    onChanged?.call();
  }

  /// A live presentation carries the incoming queue's age. Do not
  /// retain its closure in the DVR: a replay starts a new admission
  /// window at the playhead, even if the message arrived minutes ago.
  void add(ChatEvent event,{void Function()? onLive}) {
    void deliver() {
      if (onLive!=null) {
        onLive();
      } else {
        present(event,replay:false);
      }
    }
    if (_source == null || event.kind == ChatKind.local) {
      deliver();
      return;
    }
    final now = _now;
    final weight = _estimate(event);
    if (weight <= 16384) {
      _items.addLast((ms: now, event: event, weight: weight));
      _weight += weight;
    }
    while (_items.isNotEmpty &&
        (_items.length > 6000 || _weight > 4 * 1024 * 1024 ||
            now - _items.first.ms > 3600000)) {
      _weight -= _items.removeFirst().weight;
    }
    if (!_behind && !moving && (_pausedAt==null || _continueWhilePaused)) deliver();
  }

  // Count retained metadata too. Never hold decoded emote bitmaps here.
  int _estimate(ChatEvent e) {
    if (e.emotes.length > 24) return 16385;
    var units = e.text.length + e.author.length + e.id.length + e.senderId.length +
        e.badge.length + (e.gift?.combo.length ?? 0) + (e.gift?.icon?.toString().length ?? 0);
    for (final image in e.emotes) {
      units += 80 + image.url.toString().length + (image.asset?.length ?? 0);
    }
    return 384 + 2 * units;
  }

  void removeWhere(bool Function(ChatEvent) discard) {
    _items.removeWhere((item) {
      if (!discard(item.event)) return false;
      _weight -= item.weight;
      return true;
    });
  }

  void clearHistory() {
    _items.clear();
    _weight = 0;
  }

  Future<bool> move(LiveBuffer source,Duration behind,{LiveWindow? snapshot,bool Function()? canCommit}) async {
    if (moving || behind.isNegative || !identical(_source, source)) return false;
    _moving = true;
    final ticket = ++_generation;
    _reading = false;
    try {
      final window = await _sample(source);
      if (ticket != _generation || window == null || canCommit?.call()==false) return false;
      final original=snapshot??window;
      if (!original.valid || behind>original.span) return false;
      // Preserve the frame chosen at pointer down or numeric entry even if
      // the sliding playlist advances before the native seek is dispatched.
      final before=original.mediaTime, now=window.mediaTime;
      Duration? target;
      if (behind!=Duration.zero && before!=null) {
        if (now==null) return false;
        target=before+original.delay-behind;
        behind=now+window.delay-target;
        if (behind<=Duration.zero) return false;
      }
      if (behind > window.span) return false;
      final sampledAt=_now;
      final previous=_behind?_onClock(window,sampledAt):_pausedAt??sampledAt;
      final delta = (window.delay - behind).inMilliseconds;
      final ok = target!=null && source is ClockedLiveBuffer
          ? await source.moveToClock(target) : await source.moveBehind(behind);
      if (ticket != _generation || !ok) return false;
      clearScreen();
      _stopPulse();
      _beforePause=null;
      final position=previous+delta;
      // The native live default can sit several seconds behind the playlist
      // end. Moving forward within that latency must not put the comment
      // cursor in the future, where every newly arriving event is skipped.
      if (behind==Duration.zero || position>=sampledAt-200) {
        if (_pausedAt!=null) _pausedAt=_now;
        final clock=window.mediaTime?.inMilliseconds;
        _publishCursor(clock==null?null:clock+delta,live:true,jump:true);
        onChanged?.call();
        return true;
      }
      _liveDelay=window.delay.inMilliseconds-(sampledAt-previous);
      final media=window.mediaTime?.inMilliseconds;
      _beginHistory(position,_now,media==null?null:media+delta,awaitFrame:true);
      return true;
    } finally {
      if (ticket == _generation) _moving = false;
    }
  }

  Future<LiveWindow?> _sample(LiveBuffer source) async {
    try {
      final value = await source.readWindow().timeout(const Duration(seconds: 2));
      return value != null && value.valid ? value : null;
    } catch (_) {
      return null;
    }
  }

  int _onClock(LiveWindow sample, int at) {
    final media = sample.mediaTime?.inMilliseconds;
    final origin = _origin;
    final relative=at-sample.delay.inMilliseconds+_liveDelay;
    if (media==null || origin==null) return relative;
    final absolute=origin+media;
    // HLS can gain or lose an absolute start time mid-stream. A timestamp
    // measured from the first period cannot be subtracted from Unix time.
    // Keep the rolling delay when the two clocks disagree by a whole window.
    if ((absolute-relative).abs()>sample.span.inMilliseconds+2000) return relative;
    return absolute;
  }

  Future<void> _poll(LiveBuffer source, int ticket) async {
    _reading = true;
    final sample = await _sample(source);
    if (_generation != ticket) return;
    _reading = false;
    if (sample == null || _pausedAt != null || !_behind) return;
    final now = _now;
    final media = sample.mediaTime?.inMilliseconds;
    final target = _target;
    // Acknowledging a seek can precede the renderer's actual change of frame.
    if (target != null && media != null && (media - target).abs() > 1800 &&
        now - _clockAt < 1600) return;
    _target = null;
    var current = _onClock(sample, now);
    if (media == null && _anchored && now - _clockAt < 1600) {
      // Segment arrivals move an unanchored HLS edge in steps. Ignore its
      // short sawtooth instead of replaying the same lines every segment.
      final projected = _playhead + now - _clockAt;
      final drift = current - projected;
      if (drift.abs() < 6500) current = projected + drift.clamp(-100, 100).toInt();
    }
    // Anchor a newly available clock only to an accepted sample.
    _origin=media==null?null:current-media;
    if (current>=now-200) {
      _stopPulse();
      _publishCursor(media,live:true,jump:true);
      clearScreen();
      onChanged?.call();
      return;
    }
    final jump = current - _through;
    if (jump.abs() > (media == null ? 6500 : 1600)) {
      clearScreen();
      _publishCursor(media,live:false,jump:true);
      _through = current - 1;
    }
    _clockAt = now;
    _playhead = current;
    _anchored = true;
  }

  void _tick() {
    final source = _source;
    if (source == null || _moving || _pausedAt != null || !_behind) return;
    final now = _now;
    if (!_reading && now >= _nextPoll) {
      _nextPoll = now + 700;
      unawaited(_poll(source, _generation));
    }
    if (!_anchored || now - _clockAt > 1500) return;
    final estimate=_playhead+(now-_clockAt).clamp(0,700).toInt();
    final end=estimate>now?now:estimate;
    if (end <= _through) return;
    final origin = _origin;
    _publishCursor(origin==null?null:end-origin,live:false,jump:false);
    // Skip expired bursts after a stall or background resume. Binary search
    // the ring instead of scanning an hour of comments for every frame.
    var lo = 0, hi = _items.length;
    final start = _through < end - 400 ? end - 400 : _through;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_items.elementAt(mid).ms <= start) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < _items.length; i++) {
      final item = _items.elementAt(i);
      if (item.ms > end) break;
      present(item.event, replay: true);
    }
    _through = end;
  }

  void _stopPulse() {
    _pulse?.cancel();
    _pulse = null;
    _origin = null;
    _target = null;
    _anchored = false;
  }

  void dispose() {
    _generation++;
    _windowEpoch++;
    unawaited(_resets?.cancel());
    _resets=null;
    _beforePause=null;
    _resuming=false;
    _moving = _reading = false;
    _stopPulse();
    _pausedAt = null;
    _source = null;
    _clock..stop()..reset();
    clearHistory();
  }
}
