import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'video_progress.dart';
import 'replay_marks.dart';
import 'cloud_progress.dart';

/// A successful native seek only confirms that the request was accepted.
/// Follow the new media clock using the existing progress samples. Account
/// for keyframe rounding and playback speed, excluding time while paused.
final class _ArchiveArrival {
  _ArchiveArrival(this.target,this._last,this._running,this.before,
      {required this.checkPaused,required this.guardClock,this.retryOrigin});
  final bool guardClock;
  // An untrusted sample can help detect continued drift after the one
  // retry. It must never replace the observed bookmark or paused reference.
  final int? retryOrigin;
  final int target;
  final int? before;
  final bool checkPaused;
  int _last;
  bool _running;
  int _playing=0;
  double _advance=0;
  int? _sample;
  int? _stuckAt;
  int _stuckMs=0;

  // Some decoders accept seekTo but keep playing the previous timeline.
  // Ordinary playback eventually crosses a +10 s target. Crossing the
  // keyframe tolerance along that old path is not a confirmed landing.
  int? _wrongPosition;
  int _wrongSteps=0,_wrongElapsed=0,_wrongAdvance=0;
  bool get followingOldClock=>_wrongSteps>=3 && _wrongElapsed>=1200 && _wrongAdvance>=200;

  bool _oldTrajectory(int? position,int gap,double speed,{required bool outside}) {
    final previous=_wrongPosition;
    final delta=position==null || previous==null ? -1 : position-previous;
    if (guardClock && position!=null && previous!=null && gap>0 && gap<=1500 &&
        delta>=0 && delta<=gap*speed+350) {
      _wrongPosition=position;
      _wrongElapsed+=gap;
      _wrongAdvance+=delta;
      if (delta>0) _wrongSteps++;
      // Buffering may hold a wrong sample indefinitely. A real jump away
      // from that position must still be able to confirm immediately.
      return true;
    }
    _wrongPosition=null;
    _wrongSteps=_wrongElapsed=_wrongAdvance=0;
    if (guardClock && outside && position!=null) {
      final origin=retryOrigin??before;
      // A decoder may legitimately decode a short pre-roll from the
      // preceding segment. Track only the old clock or a distant reset.
      if ((origin!=null && (position-origin).abs()<=1200+_advance) ||
          (position-target).abs()>30000) _wrongPosition=position;
    }
    return false;
  }

  bool get expired=>_playing>=10000;
  bool get pausedStall=>_stuckMs>=5000;
  // A player may round a sub-second nudge back to the same keyframe.
  // Release the preview at the observed frame, never at the requested one.
  bool get roundedInPlace => _stuckMs>=1500 && _stuckAt==before &&
      before!=null && (target-before!).abs()<1000;

  bool arrived(int now,int? position,bool playing,double speed,{required bool atEnd}) {
    // A paused decoder need not advance. Only repeated, valid observations
    // at a wrong timestamp count. A sleeping host or missing poll is not
    // evidence that the seek failed, nor is a sub-second rounding error.
    if (checkPaused) {
      final gap=now-_last;
      final previous=_stuckAt;
      if (!playing && position!=null && position!=target &&
          (position==before || (position-target).abs()>3500)) {
        _stuckMs=!_running && gap>0 && gap<=1500 && previous!=null && (position-previous).abs()<=80
            ?_stuckMs+gap:0;
        _stuckAt=position;
      } else {
        _stuckAt=null;
        _stuckMs=0;
      }
    }
    if (_running && playing) {
      // A suspended event loop or a sleeping device is not a failed seek.
      final dt=(now-_last).clamp(0,3100).toInt();
      _playing+=dt;
      _advance+=dt*speed;
    }
    final outside=position==null || position<target-3500 || position>target+3500+_advance;
    final stale=_oldTrajectory(playing && !atEnd?position:null,now-_last,speed,outside:outside);
    _last=now;
    _running=playing;
    if (position==null || outside || stale) {
      _sample=null;
      return false;
    }
    // A stale timestamp falls inside the ordinary keyframe tolerance
    // after a small drag. In particular, an unchanged pre-seek position
    // from a paused decoder is not evidence that it accepted the move.
    if (position==before && position!=target) {
      _sample=null;
      return false;
    }
    final first=_sample;
    _sample=position;
    if (atEnd) return position>=target-750 && position<=target+750+_advance;
    // Exact paused clocks resolve at once. For keyframe rounding wait
    // for another observation, without requiring paused video to advance.
    if (!playing) return (position-target).abs()<=80 ||
        first!=null && (position-first).abs()<=80;
    // A single matching media time may be the value passed to seekTo.
    return first!=null && position>first && position-first<3500+_advance;
  }
}

// A TS timestamp reset may be exposed directly or with one PTS period
// added. Keep their sample sequences separate from unrelated clock noise.
enum _ClockJump { other, wrappedOffset, earlierEpoch }

/// Owns the decoder clock for one playback session. The UI may already
/// show a seek target while [trusted] still identifies the previous frame.
/// Only a confirmed sample advances the bookmark and clears a noisy streak.
final class _ReplayClock {
  _ReplayClock({required this.guarded, required this.reloadable});
  final bool guarded;
  final bool reloadable;
  int? _trusted;
  int? get trusted=>_trusted;
  int _acceptedAt=0;
  static const settlingMs=2400;
  int _settleUntil=0;
  int? _retryFrom;
  ({int first,int latest,int time,int count,_ClockJump kind})? _noise;

  bool get retrying=>_retryFrom!=null;
  bool settling(int now)=>now<_settleUntil;
  bool recent(int now)=>now-_acceptedAt<settlingMs;

  void request({required bool manual}) {
    discardNoise();
    if (manual) _retryFrom=null;
  }

  bool tryCorrection(int target) {
    if (retrying) return false;
    _retryFrom=target;
    return true;
  }

  void moved(int now) {
    _acceptedAt=now;
    _settleUntil=now+settlingMs;
  }

  void accept(int stamp,int now) {
    discardNoise();
    final retry=_retryFrom;
    if (retry!=null && stamp>=retry+10000) _retryFrom=null;
    _trusted=stamp;
    _acceptedAt=now;
  }

  void finish(int length) {
    discardNoise();
    _settleUntil=0;
    if (length>0) _trusted=length;
  }

  // EOF and position are separate streams. After a seek, allow forward
  // playback at the selected speed plus normal keyframe rounding.
  bool consistent(int stamp,int now,int target,double speed) {
    final elapsed=(now-_acceptedAt).clamp(0,settlingMs);
    return stamp>=target-3500 && stamp<=target+3500+(elapsed*speed).round();
  }

  bool jumps(int stamp,int now) {
    final last=trusted;
    if (!guarded || last==null) return false;
    // mpv can report the previous GOP just before a PTS reset.
    final tolerance=reloadable?350:3500;
    return stamp<last-tolerance || stamp>last+3500+4*(now-_acceptedAt);
  }

  void discardNoise()=>_noise=null;

  // Both a plausible-looking jump and an out-of-range timestamp feed
  // this same sequence. No I/O or player commands happen during sampling.
  ({int target,ArchiveSlice? restart})? correction(int now,int stamp,{
    required bool playing, required int origin, required double speed,
    required ArchivePlaylist? archive, int? pending,
  }) {
    // Playback can cross a TS reset before the second sample confirms a
    // seek. Only an impossible, wrapped PTS can qualify that pending target.
    // Neither a transient duration nor the pre-seek bookmark is a new origin.
    final last=pending??trusted;
    if (last==null || !playing || pending!=null && (retrying || !reloadable)) {
      discardNoise();
      return null;
    }
    final shifted=reloadable && archive is ArchiveBoundaryIndex &&
        _shiftedWrap(stamp,last,archive.length.inMilliseconds);
    if (pending!=null && !shifted && !_wrappedPts(stamp,origin,last)) {
      discardNoise();
      return null;
    }
    // With an unmarked cut mpv can keep playing from an earlier non-zero
    // clock (e.g. 19:59 -> 02:00) without a 33-bit wrap. Never interpret
    // old frames from an outstanding seek as a new episode boundary.
    final earlier=pending==null && reloadable && archive is ArchiveBoundaryIndex &&
        stamp>origin+5000 && last-stamp>60000;
    final kind=shifted?_ClockJump.wrappedOffset:
        earlier?_ClockJump.earlierEpoch:_ClockJump.other;
    final prior=_noise;
    final gap=prior==null?0:now-prior.time;
    // Do not combine a stray PTS or an unrelated position with a running
    // non-zero reset. Only count samples that can belong to the same clock.
    final continuous=prior!=null && gap<=1500 && prior.kind==kind &&
        (kind==_ClockJump.other ||
         gap>0 && stamp>=prior.latest && stamp-prior.latest<=gap*speed+500);
    final first=continuous?prior.first:stamp;
    final count=continuous?prior.count+1:1;
    if (count<3) {
      _noise=(first:first,latest:stamp,time:now,count:count,kind:kind);
      return null;
    }
    discardNoise();
    if (reloadable && archive is ArchiveBoundaryIndex) {
      final wrapped=kind==_ClockJump.other
          ? _discontinuity(first,stamp,origin,last) : stamp>first;
      if (pending!=null && !wrapped) return null;
      final next=archive.restartAfter(Duration(milliseconds:last),wrapped:wrapped);
      if (next!=null) {
        final target=next.offset.inMilliseconds;
        final gap=target-last;
        if (gap>0 && gap<=1000+(speed*500).round()) return (target:target,restart:next);
      }
    }
    return pending==null?(target:last,restart:null):null;
  }

  // Some demuxers wrap a 33-bit 90 kHz PTS, others restart at zero.
  // A native window can start well into the programme. Compare the
  // window clock and absolute clock in their own coordinate systems.
  static const _periodMs=95443718;
  static bool _shiftedWrap(int stamp,int last,int length) {
    // mpv may wrap to a non-zero timestamp from an earlier part of the
    // recording. Subtract one PTS period in episode time, not window time.
    // This is evidence for a nearby cut only, never a playback destination.
    final earlier=stamp-_periodMs;
    return stamp>length+750 && earlier>15000 && earlier<last-60000;
  }

  static bool _wrappedPts(int stamp,int origin,int last) {
    return stamp>last+60000 &&
        ((stamp-_periodMs).abs()<=15000 || (stamp-origin-_periodMs).abs()<=15000);
  }

  static bool _discontinuity(int first,int stamp,int origin,int last) {
    if (_wrappedPts(stamp,origin,last)) return true;
    final local=stamp-origin;
    // Repeated zeroes during buffering are not a running clock.
    return last-stamp>60000 && first>=origin && first-origin<=5000 &&
        stamp>first && local<=15000;
  }
}

/// The decoder can temporarily report a segment length, even after a
/// seek. Only consecutive reads can establish that a shorter file is real.
/// A target inherited from a live session gets a bounded recovery instead.
final class _DurationGuard {
  int? _since,_last,_length;
  int? deferredEnd;

  void reset() {
    _since=_last=_length=deferredEnd=null;
  }

  bool sustained(int now,int duration,{required bool requireStableLength}) {
    final last=_last;
    final changed=_length!=null && (duration-_length!).abs()>1000;
    if (changed) deferredEnd=null;
    if (last==null || now<last || now-last>1500 || changed && requireStableLength) {
      _since=now;
      _length=duration;
    }
    _last=now;
    return now-_since!>=5000;
  }
}

/// The clock belongs to a decoder, not to its controls. PiP, locking,
/// rotation and a temporarily hidden toolbar must not trigger a second restore.
final class ReplayProgress {
  ReplayProgress(this.owner,Room room,this.store,{this.archive,this.onWindowFailure,this.onPausedWindowFailure,
      required this.wantsPlayback,
      required this.onResume,required this.onFinish,Duration? musicStart,VideoChapter? chapter,
      VideoBookmark? opening,bool fromBeginning=false,bool allowBookmarks=true,VideoProgressVisit? videoVisit,
      this.cloud,this.files,this.changeFile,
      int? localStartMs,double? retainedSpeed,int Function()? monotonicMs})
      : _chapter=chapter,_monotonicMs=monotonicMs,
        _clock=_ReplayClock(
          reloadable:archive!=null && owner is ReloadingArchiveDecoder,
          guarded:musicStart==null && files==null &&
              (archive!=null || room.huyaRecording ||
               room.id.source=='replay' && room.id.value.startsWith('huya:')),
        ),
        _song=musicStart!=null,id=identity(room),rateIdentity=rateKey(room),
        speedKey=room.id.source=='direct' && room.link?.scheme=='file' &&
            room.id.value.startsWith('clip-')?'recordingRate':'replayRate' {
    // Queue playback has its own opt-in bookmark. A video of the same
    // track opened in the regular player keeps its own position and speed.
    if (musicStart!=null) {
      _previous=localStartMs??musicStart.inMilliseconds;
      _exactStart=localStartMs!=null;
      return;
    }
    // Resolution may have changed the page or the media file. Apply an
    // explicit cloud/local choice only after matching the actual media clock.
    if (allowBookmarks && !fromBeginning && opening!=null && chapter!=null && opening.resumable &&
        chapter.series==opening.series && chapter.cid==opening.cid &&
        chapter.episode==opening.episode && opening.positionMs>=chapter.offsetMs) {
      _previous=opening.positionMs-chapter.offsetMs;
    }
    // A room can play a new VOD tomorrow. Without a verified video ID we
    // can seek in memory, but cannot read or replace a bookmark by room ID.
    final persist=allowBookmarks && (!room.huyaRecording || room.hasHuyaVideo) &&
          (!room.baiduReplay || room.hasBaiduRecording);
    try {
      if (persist && chapter!=null) {
        _catalog=VideoProgress(store,chapter,fromArchive:room.fromArchive,visit:videoVisit);
      } else if (persist && videoVisit?.current!=false) {
        _local=ReplayMarkWriter(store,id,saved);
      }
      if (persist && !fromBeginning && opening==null) {
        final previous=_catalog==null?_local?.initial:
            _catalog!.localStart??ReplayParts.milliseconds(store.preference(saved));
        if (previous!=null && (_localRecording?canResumeRecording(previous):previous>0)) {
          _previous=previous;
        }
      }
      _freshStart=fromBeginning;
      final rate=store.preference(speedKey);
      if (rate is num && rate.isFinite) speed=rate.clamp(.25,4).toDouble();
    } catch (_) {
      // Storage is optional. A preference failure cannot stop playback.
    }
    if (retainedSpeed!=null && retainedSpeed.isFinite && retainedSpeed>=.25 && retainedSpeed<=4) {
      speed=retainedSpeed;
    }
    if (localStartMs!=null) {
      _previous=localStartMs;
      _exactStart=true;
    }
  }

  static RoomId identity(Room r)=>r.hasHuyaVideo?RoomId('replay','huya:'+r.broadcastId):
      r.hasBaiduRecording?RoomId('baidulive',r.id.value+'@'+r.broadcastId):
      r.timeshift==null?r.id:RoomId('iptv',
      r.id.value+'@'+r.timeshift!.start.millisecondsSinceEpoch.toString());

  // Only for same-visit decoder handoff. Keep the persisted RoomId and
  // preference keys unchanged when a creator reorders the video pages.
  static RoomId rateKey(Room room) {
    final parts=ReplayParts.of(room.id);
    if (parts!=null && !parts.soop && parts.valid(room.episodeCid)) {
      return RoomId('replay',parts.root+'~c'+room.episodeCid);
    }
    if (room.id.source=='replay' && room.id.value.startsWith('episode:') && room.episodeCid.isNotEmpty) {
      return RoomId('replay',room.id.value+'~c'+room.episodeCid);
    }
    return identity(room);
  }

  final RoomId rateIdentity;
  final bool _song;
  final CloudPlayback? cloud;
  final VideoFiles? files;
  final Future<bool> Function(int index,int localMs)? changeFile;
  bool _exactStart=false;
  final _durationGuard=_DurationGuard();

  // An index owns the full length. Without it, wait for a credible duration
  // before discarding a saved mark or shortening an established timeline.
  bool _provisionalDuration(int duration) => _clock.guarded &&
      (_restored ? duration<length-1000 :
          _exactStart ? _previous>duration+1000 : archive==null && _previous>=duration);

  bool get _pendingTarget => _restored ? _arrival!=null : _exactStart;

  bool _deferShortRead(int now,int duration,int stamp) {
    if (!_durationGuard.sustained(now,duration,requireStableLength:!_pendingTarget)) return true;
    if (_pendingTarget) {
      _seekEvent(SystemEvent.replaySeekExpired);
      _rejectWindow(_restored?target:_previous,pausedSeek:_restored && _manualIntent==_intent);
      return true;
    }
    final end=_durationGuard.deferredEnd;
    if (end==null || (duration-end).abs()>1000 || (duration-stamp).abs()>750 ||
        _clock.jumps(stamp,now)) return false;
    length=duration;
    _finish();
    return true;
  }

  // The decoder, subtitle reader and native EOF guard use local time.
  // Scrubbers, accessibility labels and paired remotes use the episode.
  // Used by a replacement decoder, never as evidence of watched progress.
  // A quality change can arrive before the destination file's first poll.
  int? get wholePosition {
    if (_closed || files?.timed==false || episodeEnded && !seeking) return null;
    // A pause can hold the decoder on the very last frame of a file. A
    // replacement with different cuts still owns that exact episode time.
    if (_ended && !seeking) return files?.end;
    if (sampled || seeking || _arrival!=null) return chapterTarget;
    final local=_windowFailed?_windowTarget:
        (!_restored || _restoring)?_previous:null;
    if (local==null) return null;
    final plan=files;
    return plan==null?local:(plan.start+local).clamp(plan.start,plan.end).toInt();
  }
  // Direct replacement uses a file-relative time. A change of file or
  // encoding must first be resolved by the episode clock in _keepChapter.
  int? sameFilePosition(VideoFiles? next,VideoChapter? chapter) {
    if (_closed || _ended && !seeking) return null;
    final prior=files;
    if (prior!=null || next!=null) {
      if (prior==null || next==null || !prior.timed || !next.timed ||
          prior.cid!=next.cid || prior.index!=next.index || prior.start!=next.start ||
          prior.end!=next.end) return null;
      final at=wholePosition;
      return at==null?null:at-next.start;
    }
    if (_song) return wholePosition;
    final saved=_chapter;
    if (saved==null && chapter==null) return replacementPosition;
    if (saved==null || chapter==null || saved.series!=chapter.series ||
        saved.episode!=chapter.episode || saved.cid!=chapter.cid ||
        saved.offsetMs!=chapter.offsetMs) return null;
    return wholePosition;
  }

  int get chapterLength=>length>0 && files?.timed==true?files!.total:length;
  int get chapterTarget {
    final plan=files;
    if (plan==null || !plan.timed) return target;
    if (_ended && !seeking) return plan.end;
    return (plan.start+target).clamp(plan.start,plan.end).toInt();
  }
  Future<bool> seekChapter(int ms) {
    if (_closed || length<=0) return Future.value(false);
    final plan=files;
    if (plan==null || !plan.timed) return seek(ms);
    final absolute=ms.clamp(0,plan.total).toInt();
    final index=plan.locate(absolute);
    final local=absolute-plan.boundaries[index];
    if (index==plan.index) return seek(local);
    final move=changeFile;
    if (move==null || _windowFailed) return Future.value(false);
    return move(index,local);
  }
  // Keep timing and decoder handoff independent of durable progress.
  final VideoChapter? _chapter;
  VideoProgress? _catalog;
  ReplayMarkWriter? _local;
  final Timeline owner;
  final ArchivePlaylist? archive;
  final void Function()? onWindowFailure;
  /// Optional recovery for an explicit seek on a paused recording. The host
  /// owns the one-retry budget and must keep the replacement decoder paused.
  final void Function()? onPausedWindowFailure;
  Duration _base=Duration.zero;
  bool _windowFailed=false;
  bool _pausedSeekFailed=false;
  bool get pausedSeekFailed=>!_closed && _pausedSeekFailed;

  // Called only if an attempted paused handoff left this decoder in place.
  void pausedRecoveryFailed() {
    if (_closed || !_windowFailed || _pausedSeekFailed || wantsPlayback()) return;
    _pausedSeekFailed=true;
    _notify();
  }
  int? _windowTarget;
  _ArchiveArrival? _arrival;

  void _seekEvent(SystemEvent event) {
    if (!_clock.guarded || _closed) return;
    try { store.recordEvent(event); } catch (_) {}
  }

  void _rejectWindow(int ms,{bool pausedSeek=false}) {
    if (_closed || _windowFailed) return;
    _windowTarget=ms;
    _windowFailed=true;
    _arrival=null;
    final paused=!wantsPlayback();
    final retry=pausedSeek && paused?onPausedWindowFailure:null;
    _pausedSeekFailed=paused && retry==null;
    _notify();
    (retry??onWindowFailure)?.call();
  }

  // Native time zero is trustworthy only if the opening segment was
  // available. Carry the requested position into the existing bounded
  // recovery, without persisting an unrelated frame or accepting its EOF.
  bool get skippedArchiveOrigin {
    final source=archive;
    return _clock.reloadable && source is ArchiveOriginMonitor && source.skippedOrigin(_base);
  }

  bool _rejectSkippedOrigin() {
    if (!skippedArchiveOrigin) return false;
    _seekEvent(SystemEvent.replaySeekRejected);
    _rejectWindow(_restored?target:_previous,pausedSeek:_manualIntent==_intent);
    return true;
  }

  bool _checkArrival(int now,int? observed,{bool atEnd=false}) {
    final watch=_arrival;
    if (watch==null) return true;
    if (watch.arrived(now,observed,wantsPlayback(),speed,atEnd:atEnd)) {
      _arrival=null;
      _seekEvent(SystemEvent.replaySeekConfirmed);
      return true;
    }
    if (watch.roundedInPlace && !atEnd) {
      _arrival=null;
      _seekEvent(SystemEvent.replaySeekRejected);
      return true;
    }
    if (watch.pausedStall) {
      _seekEvent(SystemEvent.replaySeekPaused);
      // A replacement inherits a position, not another automatic attempt.
      _rejectWindow(watch.target,pausedSeek:_manualIntent==_intent);
    } else if (watch.expired) {
      _seekEvent(SystemEvent.replaySeekExpired);
      _rejectWindow(watch.target);
    }
    return false;
  }

  // A failed move is not a played position and must not be persisted. The
  // successor decoder may, however, retry the newest intent in this visit.
  // Multipart videos use their own CID and absolute time conversion.
  int? get replacementPosition {
    if (_closed || _song || files!=null || _chapter!=null) return null;
    if (_windowFailed) return _windowTarget;
    if (seeking || _arrival!=null) return target;
    if (_ended || restartPending) return null;
    if (_exactStart && (!_restored || _restoring)) return _previous;
    return sampled?position:null;
  }

  Future<({Duration length,Duration position})> _read() async {
    final slice=_base;
    final native=await owner.readPosition();
    final source=archive;
    if (source==null || native.length<=Duration.zero || native.position<Duration.zero) return native;
    return (position:slice+native.position,length:source.length);
  }

  // Replacing an HLS window re-opens the native medium and reapplies
  // its rate. Run rate writes and moves in one sequence, so an older
  // completion can never undo a newer choice. The queue belongs to this
  // decoder only; pending work is dropped when the clock is closed.
  Future<void> _commands=Future<void>.value();
  Future<void> _serial(Future<void> Function() execute) {
    final next=_commands.then<void>((_) async {
      if (!_closed) await execute();
    });
    _commands=next.catchError((Object _) {});
    return next;
  }

  Future<void> _moveTo(int ms,ArchiveSlice? restart) async {
    final at=Duration(milliseconds:ms);
    final source=archive;
    final decoder=owner;
    const deadline=Duration(seconds:6);
    if (source==null || decoder is! ArchiveDecoder) {
      try {
        _seekEvent(SystemEvent.replaySeekDirect);
        await decoder.seek(at).timeout(deadline);
      } on TimeoutException {
        // A timed-out native seek may land after the next request. Do not
        // allow that decoder to overwrite a later position or bookmark.
        final pausedSeek=_manualIntent==_intent && onPausedWindowFailure!=null && !wantsPlayback();
        if (onWindowFailure!=null || pausedSeek) _rejectWindow(target,pausedSeek:pausedSeek);
        rethrow;
      }
      return;
    }
    // An unmarked timestamp reset in the preceding segment can make
    // mpv display its first frame while reporting the requested time.
    // Start in the target segment. A bounded retry can still use preroll
    // for sources that require the previous GOP.
    final cut=restart??(source is ArchiveBoundaryIndex &&
        decoder is ReloadingArchiveDecoder && !_clock.retrying
        ?source.locate(at,preroll:false):source.locate(at));
    try {
      // Equal playlist origins do not guarantee equal native seek bases.
      // In particular mpv may jump forward on a paused seek back to the
      // first frame after a TS timestamp reset. Keep direct seeks for
      // decoders with a stable per-window timebase.
      if (cut.offset==_base && !_clock.retrying && decoder is! ReloadingArchiveDecoder) {
        _seekEvent(SystemEvent.replaySeekDirect);
        await decoder.seek(cut.start).timeout(deadline);
      } else {
        _seekEvent(SystemEvent.replaySeekWindow);
        await decoder.enterArchive(cut).timeout(deadline);
        // A queued seek still needs the actual native origin, even if the
        // earlier user's target is no longer the one we will display.
        _base=cut.offset;
      }
    } catch (error) {
      _rejectWindow(target,pausedSeek:error is TimeoutException && _manualIntent==_intent);
      rethrow;
    }
  }

  final Library store;
  final RoomId id;
  final String speedKey;
  final bool Function() wantsPlayback;
  final void Function() onResume,onFinish;
  final _changes=StreamController<void>.broadcast();
  Stream<void> get changes=>_changes.stream;
  String get saved {
    final index=files?.index??0;
    return 'resume.'+id.key+(index==0?'':'~s'+(index+1).toString());
  }
  int position=0,length=0;
  double speed=1;
  double _appliedRate=1;
  int _previous=0,_written=0,_intent=0,_rateTicket=0;
  int _manualIntent=-1;
  int get intent=>_intent;
  Timer? _timer;
  bool _closed=false,_readBusy=false,_restored=false,_ended=false,_writing=false;
  bool get ended=>_ended;
  bool get episodeEnded=>_ended && files?.last!=false;
  bool get closed=>_closed;
  bool get seeking=>_writing || _pending!=null;
  // Commands can finish before the first decoded frame at the new time.
  // Timed consumers must not treat the slider preview as a media sample.
  // A protected resume mark, however, does not suppress the actual picture.
  int? get presentationMs=>_closed || _ended || _windowFailed || !_restored ||
      _restoring || seeking || _arrival!=null || length<=0 ? null : position;
  bool get sampled=>!_closed && !_windowFailed && _arrival==null && _restored && !_restoring && !seeking &&
      position>=_preserveUntil && length>0;
  int? _destination;
  ({int ms,Completer<bool> result,ArchiveSlice? restart})? _pending;
  // Keep the failed preview stable while the host offers recovery. Only
  // position and sampled observations may advance the durable bookmark.
  int get target=>_pending?.ms??_destination??_windowTarget??position;
  final _elapsed=Stopwatch()..start();
  final int Function()? _monotonicMs;
  int get _nowMs=>_monotonicMs?.call()??_elapsed.elapsedMilliseconds;
  int? _endingAt;
  Future<void>? _flush;

  bool _precise=false;
  void precise(bool value) {
    if (_closed || value==_precise) return;
    _precise=value;
    if (_timer==null) return;
    _timer?.cancel();
    _timer=_schedule();
  }

  Timer _schedule()=>Timer.periodic(Duration(milliseconds:_precise?180:480),(_)=>unawaited(poll()));
  void start() {
    if (_closed || _timer!=null) return;
    _timer=_schedule();
    unawaited(poll());
  }

  void _notify() {
    if (!_closed && _changes.hasListener) _changes.add(null);
  }

  // A native file can round its length to whole seconds. At EOF use the
  // platform cut so a restore lands exactly at the next file's first frame.
  int get _filePosition {
    final plan=files;
    if (plan==null || !plan.timed) return position;
    final width=plan.end-plan.start;
    return _ended?width:position.clamp(0,width).toInt();
  }

  void _save(int ms) {
    if (_closed || _song) return;
    try {
      final video=_catalog;
      if (video==null) {
        _local?.write(ms);
      } else {
        final span=files?.timed==true?files!.end-files!.start:length;
        video.save(_filePosition,span,saved);
      }
      _written=position;
    } catch (_) {
      // A late storage failure must not look like a failed seek.
    }
  }

  void _report({bool flush=false}) {
    if (cloud==null || _freshStart && position<=5000) return;
    final chapter=_chapter;
    if (!_song && chapter==null) return;
    cloud!.sample((chapter?.offsetMs??0)+_filePosition,flush:flush);
  }

  void checkpoint()=>_checkpoint(flush:true);

  void _checkpoint({required bool flush}) {
    if (length<=0 || !_restored || _closed || _windowFailed || _arrival!=null || _ended || _restoring || seeking) return;
    if (_freshStart && position<=5000) return;
    _freshStart=false;
    if (position<_preserveUntil || position<0 || length-position<0) return;
    _save(_canResume(position)?position:0);
    if (flush && !_song) _report(flush:true);
  }

  // Even a short clip needs a usable resume region.
  // VideoBookmark already applies its own end-of-episode policy. A file
  // boundary within a multipart episode is not an end-of-episode margin.
  // Neon keeps both endpoints: five seconds played, five seconds left.
  // The library can apply the first bound before a decoder knows duration.
  static bool canResumeRecording(int ms,{int? duration})=>
      ms>=5000 && (duration==null || duration<=0 || ms<=duration-5000);

  bool _canResume(int ms)=>_localRecording
      ?canResumeRecording(ms,duration:length)
      :ms<length-_tail;

  bool get _localRecording=>speedKey=='recordingRate';
  int get _tail=>_localRecording?5000:_chapter!=null?0:(length~/10).clamp(0,_song?3000:8000).toInt();
  bool _restoring=false;

  final _ReplayClock _clock;

  Future<void> _recoverClock(int now,int stamp) async {
    final move=_clock.correction(now,stamp,playing:wantsPlayback(),
        origin:_base.inMilliseconds,speed:speed,archive:archive,pending:_arrival?.target);
    if (move!=null) await _correctOnce(move.target,restart:move.restart);
  }

  // Never correct a failed user seek back to the pre-seek bookmark.
  // A second failure belongs to the session's bounded line recovery.
  Future<void> _correctOnce(int trusted,{ArchiveSlice? restart}) async {
    if (_closed || _ended || _windowFailed || seeking || !wantsPlayback()) return;
    if (!_clock.tryCorrection(trusted)) {
      _rejectWindow(trusted);
      return;
    }
    try { store.recordEvent(SystemEvent.replayClock); } catch (_) {}
    _checkpoint(flush:false);
    final retryingDrag=_arrival!=null && _manualIntent==_intent;
    final ticket=_intent+1;
    if (retryingDrag) _manualIntent=ticket;
    final ok=await _enqueueSeek(trusted,manual:false,restart:restart);
    if (!ok && !_closed && !_ended && _intent==ticket) _rejectWindow(trusted);
  }

  Future<void> poll() async {
    if (_closed || _windowFailed || _ended || _readBusy || seeking) return;
    _readBusy=true;
    final ticket=_intent;
    try {
      final observed=await _read().timeout(const Duration(seconds:3));
      if (_closed || _ended || ticket!=_intent || seeking || _rejectSkippedOrigin()) return;
      final duration=observed.length.inMilliseconds;
      final now=_nowMs;
      final raw=observed.position.inMilliseconds;
      final arriving=_arrival!=null;
      final valid=duration>0 && raw>=0 && (!_clock.guarded || raw<=duration+750);
      // Do not silently discard an out-of-range timestamp forever. The
      // picture may still be playing while the controls stay minutes behind.
      // Never replace a pending user seek with the old bookmark.
      if (_restored && !_restoring && archive!=null &&
          duration>0 && raw>duration+750) {
        if (arriving) _checkArrival(now,null);
        if (_windowFailed) return;
        await _recoverClock(now,raw);
        return;
      }
      if (valid && _provisionalDuration(duration)) {
        // Keep a sustained short read qualified through clock recovery.
        // Restarting the wait between samples would space them five seconds
        // apart, so even a permanent position reset could never be detected.
        if (_deferShortRead(now,duration,raw)) return;
      } else {
        _durationGuard.reset();
      }
      if (!_checkArrival(now,valid?raw:null,atEnd:raw>=duration-750) || !valid) {
        _clock.discardNoise();
        final watch=_arrival;
        if (watch!=null && watch.followingOldClock) {
          _seekEvent(SystemEvent.replaySeekDrift);
          await _correctOnce(watch.target);
        }
        return;
      }
      final stamp=raw.clamp(0,duration).toInt();
      // Some native decoders acknowledge seekTo immediately and still return
      // the old timestamp for a few frames. Never roll the saved target back.
      if (_clock.settling(now) && !arriving && !_clock.consistent(stamp,now,position,speed)) return;
      if (!arriving && _clock.jumps(stamp,now)) {
        await _recoverClock(now,stamp);
        return;
      }
      _durationGuard.reset();
      _clock.accept(stamp,now);
      length=duration;
      position=stamp;
      if (!_restored) {
        _restored=true;
        _restoring=true;
        if (speed!=1 && _rateTicket==0) {
          final rate=++_rateTicket;
          try {
            await _serial(() async {
              if (rate==_rateTicket) await _applyRate(speed);
            });
          } catch (_) {
            if (!_closed && _rateTicket==rate) speed=_appliedRate;
          }
        }
        if (_closed || ticket!=_intent || _ended) return;
        _restoring=false;
        // A manifest boundary may be a fraction of a second beyond a
        // decoder's rounded duration. Do not restart the whole file there.
        final plan=files;
        if (_exactStart && _previous>length && _previous-length<=1000 &&
            (plan==null || plan.timed && _previous<=plan.end-plan.start)) _previous=length;
        // A paused handoff to the beginning is an explicit target too. The
        // decoder may have advanced during startup before pause took effect.
        final returnToStart=_exactStart && _previous==0 && !wantsPlayback();
        if ((_previous>0 || returnToStart) && (_exactStart?_previous<=length:_canResume(_previous)) &&
            (_previous-position).abs()>=(_exactStart?80:1000)) {
          final old=_previous;
          _previous=0;
          final ok=await _enqueueSeek(old,manual:false);
          if (!_closed && !_ended && !ok && _intent==ticket+1) {
            // Preserve the old mark through a transient startup failure.
            _preserveUntil=10000;
            _notify();
          }
          return;
        }
      }
      if (!_song && (arriving || (position-_written).abs()>=(_localRecording?5000:10000))) {
        _checkpoint(flush:false);
      }
      if (cloud!=null && sampled && wantsPlayback()) _report();
      _notify();
    } catch (_) {
      if (!_closed && !_ended && ticket==_intent && !seeking) {
        _durationGuard.reset();
        _clock.discardNoise();
        _checkArrival(_nowMs,null);
      }
    } finally {
      _readBusy=false;
    }
  }

  bool _freshStart=false;
  bool get restartPending=>_freshStart && !_ended && position<=5000;
  int _preserveUntil=0;

  Future<bool> seek(int ms)=>_enqueueSeek(ms,manual:true);

  Future<bool> _enqueueSeek(int ms,{required bool manual,ArchiveSlice? restart}) {
    if (_closed || _windowFailed || length<=0) return Future.value(false);
    // Closing during an unconfirmed move must retain the last observed
    // position, even between periodic saves. A startup restore must never
    // overwrite the existing bookmark with the decoder's initial zero.
    if (manual && !_song && sampled && position!=_written) _checkpoint(flush:false);
    _intent++;
    _durationGuard.reset();
    _clock.request(manual:manual);
    if (manual) {
      if (ms!=target) _seekEvent(ms>target?SystemEvent.replaySeekForward:SystemEvent.replaySeekBack);
      _manualIntent=_intent;
    }
    _restoring=false;
    // Retain the earlier protection until a later request actually succeeds.
    // A rejected second seek is not proof that the first one landed.
    _pending?.result.complete(false);
    final done=Completer<bool>();
    _pending=(ms:ms.clamp(0,length),result:done,restart:restart);
    _notify();
    if (!_writing) _flush=_drain();
    return done.future;
  }

  Future<void> _drain() async {
    _writing=true;
    try {
      while (!_closed && _pending!=null) {
        final request=_pending!,ticket=_intent;
        _pending=null;
        _destination=request.ms;
        var applied=false;
        try {
          if (_windowFailed) continue;
          await _serial(() async {
            if (ticket==_intent) await _moveTo(request.ms,request.restart);
          });
          if (_closed || ticket!=_intent || _rejectSkippedOrigin()) continue;
          if (_ended && request.ms<length) {
            if (wantsPlayback() && owner is Decoder) {
              await (owner as Decoder).pause(false).timeout(const Duration(seconds:3));
            }
            if (_closed || ticket!=_intent) continue;
            _ended=false;
            onResume();
            if (_closed || ticket!=_intent) continue;
            // An EOF during startup takes the place of start(). A replay
            // after that end still needs samples to confirm the new seek.
            _timer??=_schedule();
          }
          _preserveUntil=0;
          _freshStart=false;
          position=request.ms;
          final now=_nowMs;
          _clock.moved(now);
          applied=true;
          // Native players can acknowledge a seek while still reporting the
          // previous clock. Keep the last confirmed mark through close/pause.
          if (!_ended) {
            _arrival=_ArchiveArrival(position,now,wantsPlayback(),_clock.trusted,
                guardClock:_clock.guarded,
                retryOrigin:!_clock.retrying?null:_arrival?._wrongPosition,
                checkPaused:_clock.guarded && onWindowFailure!=null ||
                    _manualIntent==ticket && onPausedWindowFailure!=null);
          }
        } catch (_) {
          // The user may already have queued a newer independent target.
          if (ticket==_intent) _seekEvent(SystemEvent.replaySeekRejected);
        } finally {
          _destination=null;
          request.result.complete(applied);
        }
      }
    } finally {
      _writing=false;
      _notify();
    }
  }

  Future<void> _applyRate(double value) async {
    await owner.rate(value).timeout(const Duration(seconds:3));
    // A second rate may have been requested while the first was being
    // applied. Roll back to this actual rate if the newer command fails.
    _appliedRate=value;
  }

  Future<bool> changeSpeed(double value) async {
    if (_closed || _song || !value.isFinite || value<.25 || value>4) return false;
    final ticket=++_rateTicket;
    try {
      await _serial(() async {
        if (ticket==_rateTicket) await _applyRate(value);
      });
    } catch (_) {
      if (!_closed && ticket==_rateTicket && speed!=_appliedRate) {
        speed=_appliedRate;
        _notify();
      }
      return false;
    }
    if (_closed || ticket!=_rateTicket) return false;
    speed=value;
    _notify();
    try {store.setPreference(speedKey,value);} catch (_) { /* Keep the active rate. */ }
    return true;
  }

  // Completion can arrive long after a previous seek. Verify any end that
  // disagrees with the sampled clock, even after the short settling period.
  Future<void> complete() async {
    if (_closed || _windowFailed || _ended || _endingAt==_intent) return;
    final ticket=_intent;
    bool current()=>!_closed && !_windowFailed && !_ended && ticket==_intent;
    _endingAt=ticket;
    try {
      if (seeking) await _flush;
      if (!current() || _rejectSkippedOrigin()) return;
      final settling=_arrival!=null || _clock.settling(_nowMs);
      if (settling || length<=0 || length-position>750 || _restoring) {
        if (settling || _restoring) await Future<void>.delayed(const Duration(milliseconds:220));
        if (!current()) return;
        final observed=await _read().timeout(const Duration(seconds:2));
        if (!current() || _rejectSkippedOrigin()) return;
        final duration=observed.length.inMilliseconds;
        final stamp=observed.position.inMilliseconds;
        if (duration<=0 || stamp<0 || (duration-stamp).abs()>750) return;
        if (_provisionalDuration(duration)) {
          if (!_pendingTarget) _durationGuard.deferredEnd=duration;
          return;
        }
        if (length>0 && (duration-length).abs()>1000) return;
        final now=_nowMs;
        if ((settling || length>0 && _clock.recent(now)) && !_clock.consistent(stamp,now,position,speed)) return;
        if ((!_restored || _restoring) && _previous>0 && _previous<duration-750) return;
        if (_arrival==null && _clock.jumps(stamp,now)) return;
        if (!_checkArrival(now,stamp,atEnd:true)) return;
        length=duration;
      }
    } catch (_) {
      return;
    } finally {
      if (_endingAt==ticket) _endingAt=null;
      // An end raised during decoder startup can be the first callback.
      // If it was stale the clock still needs its normal restore and polls.
      if (current() && _timer==null && !_restored) scheduleMicrotask(() {
        if (!_closed && !_ended && _timer==null) start();
      });
    }
    if (current()) _finish();
  }

  void _finish() {
    _durationGuard.reset();
    _arrival=null;
    _ended=true;
    _restored=true;
    _intent++;
    _restoring=false;
    _pending?.result.complete(false);
    _pending=null;
    _clock.finish(length);
    if (length>0) position=length;
    _save(0);
    if (length>0) _report(flush:true);
    onFinish();
    _notify();
  }

  void close() {
    if (_closed) return;
    checkpoint();
    _closed=true;
    _intent++;
    _rateTicket++;
    _timer?.cancel();
    _elapsed.stop();
    _pending?.result.complete(false);
    _pending=null;
    unawaited(_changes.close());
  }
}
