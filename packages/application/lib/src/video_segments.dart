part of '../astra_application.dart';

/// File boundaries belong to a single visit and never count as a user
/// choosing another episode. A decoder replacement keeps the same journal
/// identity, episode number, cloud binding and selected quality.
extension _ChapterFiles on WatchSession {
  int? _chapterPosition(StreamInfo media) {
    final plan=media.videoFiles;
    if (plan!=null && !plan.timed) return null;
    final sample=_replay?.wholePosition;
    if (sample!=null) return sample;
    // A CDN can expire before the first frame of the next file. The
    // pending seek belongs to that file even though no sample has arrived.
    if (plan!=null) {
      final pending=_fileStartMs;
      if (pending!=null) return plan.start+pending;
      final mark=_openingMark;
      if (mark!=null && mark.cid==plan.cid) return mark.positionMs;
      return plan.start;
    }
    return _fileStartMs;
  }

  bool _atFileEnd() {
    final media=info,clock=_replay;
    final plan=media?.videoFiles;
    if (media==null || clock==null || plan==null || plan.last || !identical(clock.files,plan)) return false;
    if (!clock.ended || _disposed) return false;
    if (_stage==Stage.playing && _pausing==null && !_pauseRequested &&
        !_windowSilent && _windowOwner==null && !clock.seeking) {
      unawaited(_jumpFile(media,clock,plan.index+1,0,continuing:true));
    }
    // A pause concurrent with EOF holds at this cut until a real resume.
    return true;
  }

  Future<bool> _jumpFile(StreamInfo media,ReplayProgress clock,int index,int local,
      {bool continuing=false,int? preferredLine}) async {
    final files=media.videoFiles;
    if (_disposed || files==null || clock.closed || !identical(clock,_replay) ||
        !identical(clock.files,files) || continuing && (!clock.ended || clock.seeking || _pauseRequested) ||
        !identical(media,info) || _pausing!=null || _windowSilent || _windowOwner!=null ||
        _stage!=Stage.playing && _stage!=Stage.paused ||
        index<0 || index>=files.count || index==files.index || local<0) return false;
    final before=_epoch;
    try {
      final next=files.open(index);
      if (next.room.id!=media.room.id || next.videoFiles?.cid!=files.cid ||
          next.videoFiles?.index!=index || !_owns(before)) return false;
      final desired=preferredLine??selected;
      final line=desired>=0 && desired<next.lines.length?desired:0;
      ++_request;
      _fileStartMs=local;
      _filePaused=!continuing && _stage==Stage.paused;
      _fromBeginning=false;
      _openingMark=null;
      info=next;
      room=next.room;
      // An explicit Play from a paused cut resumes on the next file.
      // A timeline drag across the same cut must remain paused instead.
      _trial=null;
      await _chooseLine(line,resumeFile:continuing);
      return !_disposed && identical(info,next) && (_stage==Stage.playing || _stage==Stage.paused);
    } catch (error) {
      if (continuing && _owns(before)) {
        _fail(before,error is Failure?error:const Failure(Problem.unavailable,'下一段视频暂不可用'));
      }
      return false;
    }
  }

  /// The same content can have different file boundaries at another quality.
  /// Never reuse a file number as a playback position across encodings.
  StreamInfo _locateChapter(StreamInfo source,int ms) {
    final files=source.videoFiles;
    if (files==null) return source;
    if (!files.timed) {
      if (ms==0) return files.index==0?source:files.open(0);
      throw const Failure(Problem.unavailable,'分段时间不完整，请重新选择画质');
    }
    final selected=files.locate(ms);
    return selected==files.index?source:files.open(selected);
  }

  StreamInfo _keepChapter(StreamInfo old,StreamInfo replacement,int? at) {
    final before=old.annotations?.chapter,after=replacement.annotations?.chapter;
    if (old.videoFiles==null && replacement.videoFiles==null && before==null && after==null) {
      return replacement;
    }
    if (before!=null && after!=null &&
        (before.series!=after.series || before.episode!=after.episode)) {
      throw const Failure(Problem.unavailable,'原视频分集已变化');
    }
    final prior=old.videoFiles?.cid??old.annotations?.chapter?.cid;
    final next=replacement.videoFiles?.cid??replacement.annotations?.chapter?.cid;
    if (prior==null || prior!=next) throw const Failure(Problem.unavailable,'原视频分集已变化');
    if (at==null) {
      if ((old.videoFiles?.index??0)!=0) {
        throw const Failure(Problem.unavailable,'分段时间不完整，请重新选择画质');
      }
      return replacement;
    }
    final chosen=_locateChapter(replacement,at);
    if (chosen.videoFiles==null && (chosen.annotations?.chapter?.durationMs??0)>0 &&
        at>chosen.annotations!.chapter!.durationMs) {
      throw const Failure(Problem.unavailable,'原视频时长已变化，请重新选择分集');
    }
    _fileStartMs=at-(chosen.videoFiles?.start??0);
    return chosen;
  }

  // An explicit legacy ~sN link takes precedence over the library. A mark
  // must belong to exactly this part; it cannot redirect a direct selection.
  StreamInfo _openChapter(StreamInfo resolved,Room requested) {
    final files=resolved.videoFiles;
    if (files==null) return resolved;
    // The video rendition of a song shares the ordinary VOD resolver, but
    // never its resume keys. Song time is absolute, decoder time is local.
    final song=_songPosition(resolved);
    if (song!=null) {
      final ms=song.inMilliseconds;
      final at=files.timed && ms>0 && ms<files.total?ms:0;
      final chosen=_locateChapter(resolved,at);
      _fileStartMs=at-chosen.videoFiles!.start;
      return chosen;
    }
    if (_fromBeginning) {
      _fileStartMs=0;
      return _locateChapter(resolved,0);
    }
    // A shared file cannot identify the page that owned a previous time.
    // Keep the resolved file (including an explicit segment link).
    if (resolved.sharedVideoPage) return resolved;
    if (requested.id.value.contains('~s') && _openingMark==null) {
      _fileStartMs??=0;
      return resolved;
    }
    final chapter=resolved.annotations?.chapter;
    if (chapter==null || !files.timed) return resolved;
    var saved=_openingMark;
    if (saved==null && _videoVisit?.current==false) return resolved;
    if (saved==null) {
      try {
        final raw=store.preference(VideoBookmark.key);
        if (raw is Json) saved=VideoBookmark.parse(chapter.series,raw[chapter.series]);
      } catch (_) {
        // A corrupt local cache must not prevent starting a video.
      }
    }
    if (saved==null || saved.cid!=chapter.cid) {
      // Older replay history identifies the part by CID and has no
      // trustworthy page number. Locate its file only on a complete clock.
      if (_openingMark==null && chapter.episode.isEmpty) {
        try {
          final parts=ReplayParts.of(resolved.room.id);
          final at=parts?.at(store,chapter.cid);
          if (at!=null && at>0 && at<files.total-5000) {
            final selected=_locateChapter(resolved,at);
            _fileStartMs=at-selected.videoFiles!.start;
            return selected;
          }
        } catch (_) { /* A damaged saved position does not block playback. */ }
      }
    }
    if (saved==null || !saved.resumable) return resolved;
    if (saved.series!=chapter.series || saved.cid!=chapter.cid ||
        saved.episode!=chapter.episode || saved.positionMs>=files.total) {
      if (_openingMark!=null) throw const Failure(Problem.unavailable,'原视频分集已变化');
      return resolved;
    }
    final chosen=_locateChapter(resolved,saved.positionMs);
    _fileStartMs=saved.positionMs-chosen.videoFiles!.start;
    return chosen;
  }
}
