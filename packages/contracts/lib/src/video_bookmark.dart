part of '../astra_contracts.dart';

/// The library has one current part per archive and one episode per season.
/// Only stable identifiers and integers are kept, never transport URLs.
final class VideoBookmark {
  const VideoBookmark({required this.series,required this.cid,required this.page,
    required this.episode,required this.positionMs,required this.durationMs,required this.updated});
  static const key='media.video.progress.v1';
  static const epoch='media.video.progress.reset';
  static const limit=500;
  static final _bv=RegExp(r'^BV[A-Za-z0-9]{10}$');
  static final _season=RegExp(r'^ss[1-9]\d{0,19}$');
  static final _number=RegExp(r'^[1-9]\d{0,19}$');
  final String series,cid,episode;
  final int page,positionMs,durationMs,updated;
  bool get season=>episode.isNotEmpty;
  double get fraction=>durationMs<=0?0:(positionMs/durationMs).clamp(0.0,1.0);
  bool get finished=>positionMs>=durationMs || durationMs-positionMs<=5000 ||
      positionMs*100>=durationMs*98;
  bool get resumable=>positionMs>5000 && !finished;

  // The catalog may have reordered its pages since this bookmark was read.
  bool samePosition(VideoBookmark? other)=>other!=null && series==other.series &&
      cid==other.cid && episode==other.episode && updated==other.updated &&
      positionMs==other.positionMs && durationMs==other.durationMs;

  static VideoBookmark? parse(String key,Object? data,{bool seconds=false}) {
    if (data is! Json || !_bv.hasMatch(key)&&!_season.hasMatch(key)) return null;
    final cid=data['cid']?.toString()??'';
    final ep=_season.hasMatch(key)?data['epId']?.toString()??'':'';
    if (!_number.hasMatch(cid) || _season.hasMatch(key) && !_number.hasMatch(ep)) return null;
    final page=data['page']??1;
    final rawTime=data[seconds?'position':'positionMs'];
    final duration=data[seconds?'duration':'durationMs'];
    final when=data['updatedAt']??0;
    final unit=seconds?1000:1;
    if (page is! int || page<1 || page>10000 || rawTime is! int || duration is! int ||
        duration<=0 || duration>604800000~/unit || rawTime<0 || rawTime>duration ||
        when is! int || when<0 || when>32503680000000~/unit) return null;
    return VideoBookmark(series:key,cid:cid,page:page,episode:ep,positionMs:rawTime*unit,
        durationMs:duration*unit,updated:when*unit);
  }

  static Map<String,VideoBookmark> read(Object? raw) {
    if (raw is! Json) return {};
    final result=<String,VideoBookmark>{};
    for (final entry in raw.entries.take(limit)) {
      final value=parse(entry.key,entry.value);
      if (value!=null && !value.finished) result[entry.key]=value;
    }
    return result;
  }

  /// Only used after matching the current content id and the episode identity.
  VideoBookmark atPage(int current)=>current==page?this:VideoBookmark(series:series,cid:cid,
      page:current,episode:episode,positionMs:positionMs,durationMs:durationMs,updated:updated);

  // Restart is an opening intent. Keep the verified episode identity for
  // the resolver, but never consume the previous time or mutate storage.
  VideoBookmark atStart()=>positionMs==0?this:VideoBookmark(series:series,cid:cid,
      page:page,episode:episode,positionMs:0,durationMs:durationMs,updated:updated);

  Json encode()=>{'cid':cid,'page':page,if (season) 'epId':episode,
    'positionMs':positionMs,'durationMs':durationMs,'updatedAt':updated};

  /// This hint is consumed once during resolution. Normal direct opens and
  /// manual selections must never jump to a different part by association.
  Room resume(Room original) {
    // A part chosen from the current list has priority over an older
    // bookmark for its former position in the list.
    final related=!season && ReplayParts.of(original.id)?.recording==series;
    final samePart=season?original.id==RoomId('replay','episode:'+episode):related;
    if (original.episodeCid.isNotEmpty && (!samePart || original.episodeCid!=cid)) {
      return original;
    }
    final code=season?'episode:'+episode:
        'bilibili:'+series+(page==1?'':'~p'+page.toString());
    return Room(RoomId('replay',code),title:original.title,name:original.name,
        cover:original.cover,avatar:original.avatar,userId:original.userId,
        group:original.group,status:Broadcast.replay,started:original.started,
        fromArchive:related && original.fromArchive,episodeCid:original.episodeCid,videoResume:this);
  }
}

/// A decoder may present just one file of a part. The prefix and total are
/// authoritative only if the provider supplied the individual durations.
typedef VideoChapter=({String series,String cid,String episode,int page,int durationMs,
    int offsetMs,int fileCount});
