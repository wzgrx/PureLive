part of '../astra_application.dart';

/// Measurements belong to one visible output and one playing timeline.
/// A low frame rate alone (e.g. a static presentation) is not a fault.
final class PlaybackSample {
  const PlaybackSample(this.seconds,this.rendered,this.dropped,this.progress,this.speed,{this.hasReserve=false});
  final bool hasReserve;
  final int rendered,dropped;
  final double seconds,speed;
  final double? progress;
  double get fps=>rendered/seconds;
  double? get dropRatio=>rendered+dropped==0?null:dropped/(rendered+dropped);

  static PlaybackSample? between(VideoMetrics? before,VideoMetrics? after) {
    final a=before?.frames,b=after?.frames;
    if (before==null || after==null || a==null || b==null || a.epoch!=b.epoch ||
        a.speed!=b.speed || a.speed<=0 || !a.speed.isFinite ||
        before.width!=after.width || before.height!=after.height ||
        before.codec!=after.codec || before.decoder!=after.decoder ||
        before.rate!=after.rate || before.output!=after.output) return null;
    final elapsed=b.clock-a.clock,rendered=b.rendered-a.rendered,dropped=b.dropped-a.dropped;
    if (elapsed<500 || elapsed>3000 || rendered<0 || dropped<0) return null;
    final start=before.mediaPositionMs,end=after.mediaPositionMs;
    final rate=start==null || end==null?null:(end-start)/elapsed;
    if (rate!=null && (rate<0 || rate>2.5*b.speed)) return null;
    // Require queued media at both ends. A short buffer can also
    // slow the media clock, even when the decoder is working normally.
    bool queued(double? s)=>s!=null && s.isFinite && s>=1.5*b.speed;
    return PlaybackSample(elapsed/1000,rendered,dropped,rate,b.speed,
      hasReserve:queued(before.buffered) && queued(after.buffered));
  }
}

final class PlaybackWindowStats {
  final _samples=<PlaybackSample>[];
  void clear()=>_samples.clear();
  void add(PlaybackSample? sample) {
    if (sample==null) {clear();return;}
    if (_samples.isNotEmpty && _samples.last.speed!=sample.speed) clear();
    _samples.add(sample);
    if (_samples.length>5) _samples.removeAt(0);
  }
  PlaybackSample? get recent {
    if (_samples.isEmpty) return null;
    double seconds=0,advanced=0;
    int rendered=0,dropped=0;
    bool timed=true;
    for (final row in _samples) {
      seconds+=row.seconds;
      rendered+=row.rendered;
      dropped+=row.dropped;
      timed=timed && row.progress!=null;
      advanced+=(row.progress??0)*row.seconds;
    }
    return PlaybackSample(seconds,rendered,dropped,timed?advanced/seconds:null,_samples.last.speed,
        hasReserve:_samples.every((row)=>row.hasReserve));
  }

  // Used only to order optional suggestions. Never switch a playing room
  // automatically, guess the network type, or change a saved codec.
  bool get sustainedSlow {
    final sample=recent;
    return sample!=null && sample.seconds>=4 && _samples.length>=3 && sample.hasReserve &&
        sample.progress!=null && sample.progress!<sample.speed*.85 &&
        _samples.where((v)=>v.progress!=null && v.progress!<v.speed*.9).length>=3;
  }

  bool get sustainedDrops {
    final sample=recent;
    return sample!=null && sample.seconds>=4 && _samples.length>=3 &&
        sample.dropped+sample.rendered>=48 && (sample.dropRatio??0)>=.18 &&
        _samples.where((v)=>(v.dropRatio??0)>=.12).length>=3;
  }
}

/// A handoff retains the previous route until the new line proves it can
/// start. Only explicit comparisons remain available after the first frame.
final class _LineTrial {
  _LineTrial(this.media,this.origin,this.visit,this.account,this.baseline,
      {this.automatic=false,this.soft=false});
  final bool automatic,soft;
  final PlaybackSample? baseline;
  final StreamInfo media;
  final int origin,visit;
  final int? account;
  final tried=<int>{};
  int? opening;
}

extension LiveLineTrial on WatchSession {
  bool _trialAvailable(StreamInfo media)=>!_disposed && singleRoom &&
      media.room.id.source=='xiaohongshu' && media.room.status==Broadcast.live &&
      !media.room.finitePlayback && media.lines.length>1 &&
      media.levels.isEmpty && media.routes.isEmpty && selected>=0 && selected<media.lines.length &&
      _stage==Stage.playing && _active!=null && !_windowSilent && !systemPausing &&
      !canBuffer && !sourceAudioOnly;

  bool _sameTrial(_LineTrial trial)=>identical(info,trial.media) && _visit==trial.visit &&
      trial.account==catalog.profileRevision?.call(trial.media.room.id.source);

  int? get trialOrigin {
    final trial=_trial;
    if (trial==null || !_sameTrial(trial) || !_trialAvailable(trial.media) ||
        trial.origin==selected || FreshLine.due(trial.media.lines[trial.origin],clock())) return null;
    return trial.origin;
  }

  PlaybackSample? get trialBaseline=>trialOrigin==null?null:_trial?.baseline;

  int? trialOption({required bool preferLighter}) {
    final media=info;
    if (media==null || !_trialAvailable(media)) return null;
    final trial=_trial;
    final active=trial!=null && _sameTrial(trial)?trial:null;
    final current=media.lines[selected],now=clock();
    final ignored={current.deliveryKey,if (active!=null) media.lines[active.origin].deliveryKey,
      if (active!=null) for (final i in active.tried) media.lines[i].deliveryKey};
    final codec=normalizedCodec(current.codec);
    int area(Line line) {
      final size=line.declaredSize;
      return size==null?0:size.width*size.height;
    }
    int? best;
    int? lowest;
    for (final (i,line) in media.lines.indexed) {
      if (line.audioOnly || line.hlsPair!=null || line.lease!=null || ignored.contains(line.deliveryKey) ||
          FreshLine.due(line,now) || line.audioIdentity!=current.audioIdentity) continue;
      final same=current.sameTier(line);
      final avc=normalizedCodec(line.codec)=='h264';
      final lighter=area(line)>0 && area(line)<area(current);
      if (!same && !lighter) continue;
      final fit=preferLighter
          ?(avc && codec!='h264'?0:lighter?1:2)
          :(same?0:1);
      final score=fit*32+(same?0:8)+(line.uri.host==current.uri.host?4:0)+
          (line.formatId==current.formatId?2:0)+(avc?0:1);
      if (lowest==null || score<lowest) {lowest=score;best=i;}
    }
    return best;
  }

  Future<void> previewLiveLine(StreamInfo expected,int index,
      {required bool preferLighter,bool restore=false,PlaybackSample? baseline}) async {
    if (!identical(info,expected) || !_trialAvailable(expected) ||
        index!=(restore?trialOrigin:trialOption(preferLighter:preferLighter))) return;
    final previous=_trial;
    final trial=previous!=null && _sameTrial(previous)?previous:
        _LineTrial(expected,selected,_visit,catalog.profileRevision?.call(expected.room.id.source),
          baseline!=null && baseline.seconds>=2?baseline:null);
    ++_request;
    trial.tried.add(index);
    trial.opening=restore?null:index;
    _trial=restore?null:trial;
    await _chooseLine(index);
  }

  bool _restoreTrial(Failure? failure) {
    final trial=_trial;
    if (trial?.automatic==true) _trial=null;
    if (trial==null || trial.opening!=selected || _stage!=Stage.buffering ||
        !_sameTrial(trial) || _windowSilent || systemPausing ||
        failure!=null && !const {Problem.transport,Problem.decoder,Problem.unavailable}.contains(failure.kind) ||
        FreshLine.due(trial.media.lines[trial.origin],clock())) return false;
    trial.opening=null;
    recovery=trial.automatic?'正在恢复原线路':'试用线路未能播放，正在恢复原线路';
    unawaited(_play(trial.origin,soft:trial.soft));
    return true;
  }
}
