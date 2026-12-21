part of 'recordings.dart';

/// One independent cursor per rendition. HLS sequence numbers are local
/// to their own playlist and are never used to align video with audio.
final class _PairFeed {
  _PairFeed(this.owner,this.url,this.picture);
  final _Capture owner;
  Uri url;
  final bool picture;
  _RecordPlaylist? _snapshot;
  _MediaItem? _prior;
  HlsObject? _installed;
  Digest? _fingerprint;
  _PairTrack? track;
  int? _end;
  int? get period=>_prior?.period;

  int? get nextDuration {
    final items=_snapshot?.segments,prior=_prior;
    if (items==null || items.isEmpty || prior==null) return null;
    final at=prior.seq+1-items.first.seq;
    if (at<0 || at>=items.length) return null;
    final item=items[at];
    return item.durationUs>0 && !item.gap && !item.boundary && item.period==prior.period
        ?item.durationUs:null;
  }

  // Start near the same recent time window even when one rendition has
  // much shorter segments. Only decode timestamps decide the final cut.
  int _entry(_RecordPlaylist list) {
    if(list.finite) return 0;
    final items=list.segments;
    var index=items.length,total=0;
    while(index>0 && items.length-index<16 && total<10000000) {
      final item=items[--index];
      total+=item.durationUs>0?item.durationUs:4000000;
      if(item.boundary) break;
    }
    return index;
  }

  Future<_MediaItem?> next() async {
    var stalls=0;
    while(!owner.stopped) {
      final list=_snapshot??=await owner._refreshPlaylist(url);
      if(list.child!=null) throw const FormatException('分轨清单不能嵌套主清单');
      final items=list.segments;
      if(items.isNotEmpty) {
        final previous=_prior;
        final index=previous!=null?previous.seq+1-items.first.seq:_entry(list);
        if(index<0) throw const Failure(Problem.transport,'分轨清单已跳过待录制片段');
        if(previous!=null && index>0 && index<=items.length) {
          final same=items[index-1];
          if(same.body.uri.path!=previous.body.uri.path || same.body.range!=previous.body.range ||
              same.period!=previous.period || same.gap) {
            throw const Failure(Problem.transport,'分轨清单已替换上一个片段');
          }
        }
        if(index<items.length) {
          final current=items[index];
          if(current.gap || previous!=null && (current.boundary || current.period!=previous.period)) {
            throw const Failure(Problem.transport,'录制时间线中断，已保留连续部分');
          }
          _prior=current;
          return current;
        }
      }
      if(list.finite) return null;
      if(++stalls>=12) throw const Failure(Problem.transport,'分轨录制清单没有更新');
      await owner._waitForRead(Duration(seconds:list.interval));
      if(!owner.stopped) _snapshot=await owner._refreshPlaylist(url);
    }
    return null;
  }

  Future<bool> _initialize(HlsObject init) async {
    if(_installed==init) return true;
    final part=await owner._stage(init,transport:false);
    if(part==null) return false;
    try {
      if(part.length>2*1024*1024) throw const FormatException('分轨初始化段过大');
      final buffer=part._buffer.takeBytes();
      if(buffer.length!=part.length) throw const FormatException('初始化段长度不同');
      final signature=sha256.convert(buffer);
      if(_fingerprint!=null && signature!=_fingerprint) {
        throw const Failure(Problem.transport,'录制轨道格式已更换，已保留原片');
      }
      track??=_PairTrack.read(buffer,picture:picture);
      _fingerprint=signature;
      _installed=init;
      return true;
    } finally { await part.release(); }
  }

  int _continuity=0;
  int? _expected,_lastStart;

  Future<_TsClip?> transport(_MediaItem item,int? near) async {
    if(item.init!=null || item.durationUs<=0) throw const FormatException('分轨节目缺少有效时长');
    final part=await owner._stage(item.body,transport:true);
    if(part==null) return null;
    try {
      if(part.length>(picture?24:4)*1024*1024) {
        throw const Failure(Problem.unsupported,'分轨 TS 单片超出处理上限');
      }
      final bytes=await part._file?.readAsBytes()??part.movieData;
      if(bytes.length!=part.length) throw const FileSystemException('分轨暂存长度不符');
      if(owner.stopped) return null;
      final clip=await _parseTransport(TransferableTypedData.fromList([bytes]),
          picture,_continuity,item.durationUs);
      if(owner.stopped) return null;
      final tick=clip.firstTick;
      clip.adjustment=_tsEpoch(tick,_expected??near??tick)-tick;
      if(_expected!=null && ((clip.firstTick-_expected!).abs()>45000 ||
          clip.firstTick<=_lastStart!)) {
        throw const Failure(Problem.transport,'分轨节目的时间戳中断，已保留完整部分');
      }
      _continuity=clip.nextCounter;
      _lastStart=clip.firstTick;
      _expected=clip.firstTick+(item.durationUs*9+50)~/100;
      return clip;
    } finally { await part.release(); }
  }

  Future<_PairClip?> fragment(_MediaItem item) async {
    final init=item.init;
    if(init==null) throw const FormatException('录制过程中分轨容器已改变');
    if(!await _initialize(init) || owner.stopped) return null;
    final part=await owner._stage(item.body,transport:false);
    if(part==null) return null;
    try {
      final fragments=await _PairPart.read(track!,part);
      if(_end!=null && (fragments.first.start-_end!).abs()>1) {
        throw const Failure(Problem.transport,'轨道解码时间不连续，已保留完整部分');
      }
      _end=fragments.last.end;
      return _PairClip(part,fragments);
    } catch (_) {
      await part.release();
      rethrow;
    }
  }
}

abstract class _PairUnit {
  int get start;
  int get end;
  int get retained;
  int get span=>end-start;
  Future<void> release();
}

final class _PairClip extends _PairUnit {
  _PairClip(this.body,this.fragments);
  final _RecordingSegment body;
  final List<_PairPart> fragments;
  @override int get start=>fragments.first.firstUs;
  @override int get end=>fragments.last.lastUs;
  @override int get retained=>body._file==null?body.length:0;
  @override Future<void> release()=>body.release();
}

extension _CapturePair on _Capture {
  Future<void> _pairedHls(Uri video,Uri audio) async {
    if(video==audio || !HlsPair.permits(room.id.source,video) ||
        !HlsPair.permits(room.id.source,audio)) {
      throw const Failure(Problem.unsupported,'此清单的音频与视频分离，请选择包含声音的录制线路');
    }
    _readingPair=true;
    final picture=_PairFeed(this,video,true),sound=_PairFeed(this,audio,false);
    final first=await picture.next();
    if(stopped || first==null) return;
    final other=await sound.next();
    if(stopped || other==null) return;
    if((first.init==null)!=(other.init==null)) {
      throw const Failure(Problem.unsupported,'此清单的音频与视频分离，请选择包含声音的录制线路');
    }
    await _captureTracks(picture,sound,first,other);
  }

  // A refreshed master can keep its URL and rotate only the two child
  // addresses. Stage both snapshots before changing either live cursor.
  Future<void> _renewPair(_PairFeed video,_PairFeed audio) async {
    final ticket=_offered;
    if(ticket==null) return;
    _offered=null;
    final binding=ticket.line.hlsPair;
    if(binding==null || binding.video==video.url && binding.audio==audio.url) return;
    bool active()=>!stopped && ticket.current() &&
        ticket.line.validity?.due(DateTime.now())!=true &&
        ticket.line.validity?.expired(DateTime.now())!=true;
    bool samePart(HlsObject? old,HlsObject? next) {
      if(old==null || next==null) return old==next;
      return old.uri.origin==next.uri.origin && old.uri.path==next.uri.path &&
          old.range==next.range;
    }
    Future<_RecordPlaylist?> inspect(_PairFeed feed,Uri next) async {
      final prior=feed._prior;
      if(prior==null || !active()) return null;
      final reply=await get(next,trial:true);
      if(reply.response.contentLength>524288) {
        await reply.response.listen(null).cancel();
        return null;
      }
      final payload=BytesBuilder(copy:false);
      await for(final block in reply.response.timeout(const Duration(seconds:2))) {
        if(!active() || block.length>524288-payload.length) return null;
        payload.add(block);
      }
      final fresh=_RecordPlaylist.parse(reply.uri,utf8.decode(payload.takeBytes()));
      final segments=fresh.segments;
      if(fresh.child!=null || fresh.finite || segments.isEmpty) return null;
      final i=prior.seq-segments.first.seq;
      if(i<0 || i>=segments.length) return null;
      final overlap=segments[i];
      if(overlap.gap || overlap.period!=prior.period || overlap.durationUs!=prior.durationUs ||
          !samePart(prior.body,overlap.body) || !samePart(prior.init,overlap.init)) return null;
      return fresh;
    }
    try {
      final results=await Future.wait([
        inspect(video,binding.video),inspect(audio,binding.audio),
      ]).timeout(const Duration(seconds:4));
      if(!active() || results.any((item)=>item==null)) return;
      video.url=binding.video;
      audio.url=binding.audio;
      video._snapshot=results[0];
      audio._snapshot=results[1];
    } catch (_) {
      // Late trial replies own no writer state. Keep reading both old tracks
      // until they actually fail; the normal reconnect then creates a take.
    }
  }

  bool _pairFits(int amount) {
    if(limit<=0 || amount<=limit-bytes) return true;
    if(bytes==0) throw const Failure(Problem.unsupported,'第一组完整音视频超过录制上限，请调大单文件上限');
    limited=true;
    stop();
    return false;
  }

  Future<void> _writePart(_PairPart part) async {
    await _write(part.header,'mp4');
    final file=part.source._file;
    if(file==null) {
      final data=part.source.movieData;
      await _write(Uint8List.sublistView(data,part.begin,part.stop),'mp4');
    } else {
      await for(final chunk in file.openRead(part.begin,part.stop)) {
        await _write(chunk,'mp4');
      }
    }
  }

  Future<void> _captureTracks(_PairFeed video,_PairFeed audio,_MediaItem v0,_MediaItem a0) async {
    int? baseUs,near;
    var number=0;
    final tables=v0.init==null?_ProgramTables():null;
    final staged=<_PairUnit>{};
    Future<_PairUnit?> fetch(_PairFeed feed,[_MediaItem? initial]) async {
      final item=initial??await feed.next();
      if(stopped || item==null) return null;
      final _PairUnit? clip=tables==null?await feed.fragment(item):await feed.transport(item,near);
      if(clip!=null) {
        staged.add(clip);
        if(clip is _TsClip) near=clip.firstTick;
        if(staged.fold<int>(0,(n,c)=>n+c.retained)>36*1024*1024) {
          throw const Failure(Problem.unsupported,'分轨录制缓冲超出上限');
        }
      }
      return clip;
    }
    Future<void> commit(int origin) async {
      // Freeze the complete batch and check the byte limit before starting
      // to write. Once started, finish it even on an intervening user stop.
      final blocks=<Uint8List>[];
      final fragments=<_PairPart>[];
      var amount=0;
      if(tables!=null) {
        blocks.addAll(tables.interleave(staged.cast<_TsClip>()));
      } else {
        fragments.addAll(staged.cast<_PairClip>().expand((clip)=>clip.fragments));
        fragments.sort((x,y) {
          final order=x.firstUs.compareTo(y.firstUs);
          return order!=0?order:x.track.id.compareTo(y.track.id);
        });
        if(number==0) blocks.add(_PairTrack.movie(video.track!,audio.track!));
        for(final part in fragments) {
          part.rebase(++number,origin);
          amount+=part.size;
        }
      }
      for(final block in blocks) { amount+=block.length; }
      if(!_pairFits(amount)) return;
      final previous=bytes;
      _writingSegment=true;
      for(final block in blocks) { await _write(block,tables==null?'mp4':'ts'); }
      for(final part in fragments) { await _writePart(part); }
      if(bytes-previous!=amount) throw const Failure(Problem.decoder,'音视频写入长度不完整');
      _writingSegment=false;
      _hasSegments=true;
      await this._checkpoint(segmented:true);
      for(final clip in staged) { await clip.release(); }
      staged.clear();
    }

    // The last audio frame can extend just beyond the final video
    // boundary. Whichever feed ended first, validate the other feed's
    // entire finite tail, including any part already fetched this turn.
    Future<void> finishTail(_PairFeed feed, int last, int cut, int origin,
        {_PairUnit? pending}) async {
      const tolerance = 100000;
      while (!stopped && staged.length < 16) {
        if (pending == null && cut - last <= tolerance &&
            feed._snapshot?.finite != true) break;
        final extra = pending ?? await fetch(feed);
        pending = null;
        if (stopped) return;
        if (extra == null) break;
        if (extra.end <= last || extra.end > cut + tolerance ||
            (extra.start - last).abs() > tolerance || video.period != audio.period) {
          throw const Failure(Problem.transport,'音视频分片时长不匹配，已停止合并');
        }
        last = extra.end;
      }
      if (stopped) return;
      if ((cut - last).abs() > tolerance || feed.nextDuration != null) {
        throw const Failure(Problem.transport,'一条轨道提前结束，已保留上次完整写入');
      }
      if (staged.isNotEmpty) await commit(origin);
    }
    try {
      var v=await fetch(video,v0);
      var a=await fetch(audio,a0);
      // The live windows may start at different times. Discard only whole
      // leading units outside the common range. Never skip a committed turn.
      var skipped=0;
      while(!stopped && v!=null && a!=null) {
        final earlyVideo=video.period!<audio.period! ||
            video.period==audio.period && v.end<=a.start;
        final earlyAudio=audio.period!<video.period! ||
            video.period==audio.period && a.end<=v.start;
        if(!earlyVideo && !earlyAudio) break;
        if(++skipped>24) throw const Failure(Problem.transport,'两条录制时间线没有重叠');
        final old=earlyVideo?v:a;
        staged.remove(old);
        await old.release();
        if(earlyVideo) { v=await fetch(video); } else { a=await fetch(audio); }
      }
      while(!stopped && v!=null && a!=null) {
        if(video.period!=audio.period || v.span<1 || a.span<1) {
          throw const Failure(Problem.transport,'音视频不属于同一录制时段');
        }
        if(baseUs==null) {
          // Both tfdt and TS PTS preserve the relative initial offset. Do
          // not slide two overlapping windows past each other to force a
          // common start. Refuse an excessive unpaired lead-in explicitly.
          if((v.start-a.start).abs()>2000000) {
            throw const Failure(Problem.transport,'音视频起始时间偏差过大');
          }
          baseUs=v.start<a.start?v.start:a.start;
        }
        // One six-second video part may cover several short audio parts.
        // Collect the lagging track until its end is nearest the shared cut.
        // Keep the current pair non-null until commit. Only the next
        // playlist fetch may produce a missing track at the window edge.
        _PairUnit lastVideo=v,lastAudio=a;
        final pictureLeads=lastVideo.end>lastAudio.end;
        while(staged.length<16 && !stopped) {
          final behind=pictureLeads?lastAudio:lastVideo;
          final delta=pictureLeads?lastVideo.end-lastAudio.end:lastAudio.end-lastVideo.end;
          final lagging=pictureLeads?audio:video;
          final span=lagging.nextDuration??behind.span;
          if(delta<=100000 || delta*2<=span && delta<=2000000) break;
          final extra=await fetch(lagging);
          if(extra==null) {
            if(stopped) return;
            throw const Failure(Problem.transport,'一条轨道提前结束，已保留上次完整写入');
          }
          if(pictureLeads) { lastAudio=extra; } else { lastVideo=extra; }
        }
        if(stopped) return;
        if((lastAudio.end-lastVideo.end).abs()>2000000) {
          throw const Failure(Problem.transport,'音视频分片时长不匹配，已停止合并');
        }
        await commit(baseUs);
        if(stopped) return;
        await _renewPair(video,audio);
        if(stopped) return;
        // Read the leading playlist first. At its end there may still
        // be a final short segment on the other track (e.g. 6 vs 4+2).
        final videoFirst = lastVideo.end >= lastAudio.end;
        final leading = videoFirst ? video : audio;
        final trailing = videoFirst ? audio : video;
        final leadEnd = videoFirst ? lastVideo.end : lastAudio.end;
        final trailEnd = videoFirst ? lastAudio.end : lastVideo.end;
        final front = await fetch(leading);
        if (front == null) {
          await finishTail(trailing, trailEnd, leadEnd, baseUs);
          return;
        }
        final back = await fetch(trailing);
        if (back == null) {
          await finishTail(leading, leadEnd, trailEnd, baseUs, pending: front);
          return;
        }
        v = videoFirst ? front : back;
        a = videoFirst ? back : front;
      }
      if(!stopped && staged.isNotEmpty) {
        throw const Failure(Problem.transport,'音画未同时到达，已保留上次完整写入');
      }
    } finally {
      for(final clip in staged) { await clip.release(); }
    }
  }
}
