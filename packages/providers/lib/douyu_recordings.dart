part of 'astra_providers.dart';

typedef _DouyuGroup = ({String show,int? total,List<Room> clips});

/// Cache whole sessions, never a mutable, flattened list for a presenter.
/// Replacing or evicting one membership retires its peers at the same time.
final class _DouyuSessions {
  static const _maxClips=600;
  final _time=Stopwatch()..start();
  final _sessions=<(String,RoomId),({int expires,_DouyuGroup group})>{};

  void _forget(String uid,RoomId id) {
    final entry=_sessions.remove((uid,id));
    if (entry==null) return;
    for (final item in entry.group.clips) {
      _sessions.remove((uid,item.id));
    }
  }

  void remember(String uid,_DouyuGroup group,{Set<RoomId> ambiguous=const {}}) {
    final (show:show,total:total,clips:rows)=group;
    if (rows.isEmpty || uid.isEmpty || rows.length>500 ||
        rows.any((item)=>item.userId!=uid)) return;
    // The same video can reappear on another page. Two explicit show IDs
    // disagreeing on it must not send autoplay into the other broadcast.
    final now=_time.elapsedMilliseconds;
    final conflicts=<RoomId>{};
    for (final item in rows) {
      final prior=_sessions[(uid,item.id)];
      if (ambiguous.contains(item.id) || prior!=null && prior.expires>now &&
          (prior.group.clips.isEmpty || show.isNotEmpty && prior.group.show.isNotEmpty && prior.group.show!=show)) {
        conflicts.add(item.id);
      }
    }
    // The creator directory may list only the first clip of a six-part
    // show. A matching summary must not replace or extend the full result.
    if (conflicts.isEmpty && show.isNotEmpty && total!=null && total>rows.length) {
      final prior=_sessions[(uid,rows.first.id)];
      if (prior!=null && prior.expires>now && prior.group.show==show &&
          prior.group.clips.length==total &&
          (prior.group.total==null || prior.group.total==total) &&
          rows.every((item)=>_sessions[(uid,item.id)]==prior)) return;
    }
    for (final item in rows) { _forget(uid,item.id); }
    if (rows.length<2 && show.isEmpty && conflicts.isEmpty) return;
    final count=conflicts.isEmpty?rows.length:conflicts.length;
    while (_sessions.length+count>_maxClips) {
      final first=_sessions.keys.first;
      _forget(first.$1,first.$2);
    }
    if (conflicts.isNotEmpty) {
      // Keep the ambiguity within the same bounded TTL. The selected
      // video's own episode list remains available through the normal miss.
      for (final id in conflicts) {
        _sessions[(uid,id)]=(expires:now+180000,group:const (show:'',total:null,clips:<Room>[]));
      }
      return;
    }
    final next=(expires:now+180000,group:group);
    for (final item in rows) { _sessions[(uid,item.id)]=next; }
  }

  List<Room>? lookup(String uid,Room current) {
    final entry=_sessions[(uid,current.id)];
    if (entry==null) return null;
    if (_time.elapsedMilliseconds>=entry.expires) {
      _forget(uid,current.id);
      return null;
    }
    final group=entry.group;
    if (group.clips.length<2 || group.total!=null && group.total!=group.clips.length) return null;
    return List.unmodifiable([for (final item in group.clips) item.id==current.id?current:item]);
  }
}

extension _DouyuRecordings on ReplayArchive {
  static const _unavailable='平台未开放此画质';
  static final _qualityId=RegExp(r'^[a-zA-Z0-9_-]{1,64}$');

  static String _length(Object? raw) {
    final text=_str(raw);
    if (text.isEmpty || text.length>28) return '';
    final parts=text.split(':');
    if (parts.length>3) return '';
    double total=0;
    for (final (i,part) in parts.indexed) {
      final n=double.tryParse(part);
      if (n==null || !n.isFinite || n<0 || i>0 && n>=60 ||
          i+1<parts.length && n!=n.truncateToDouble()) return '';
      total=total*60+n;
      if (total>31536000) return '';
    }
    return ReplayArchive._partLength(total.floor());
  }

  // Both catalogue sessions and the per-recording endpoint return public
  // metadata only. Do not borrow an author from a different session.
  _DouyuGroup? _sessionClips(Json session,String uid,String nickname,{Set<RoomId>? ambiguous}) {
    final owner=_str(session['up_id']??session['upId']);
    if (owner.isNotEmpty && owner!=uid) return null;
    final rows=session['video_list'];
    if (rows==null) return null;
    if (rows is! List || rows.length>500) {
      throw const Failure(Problem.malformed,'回放分段数量异常');
    }
    final result=<RoomId,Room>{};
    final shows=<String>{};
    void collectShow(Json item) {
      final id=_str(item['show_id']);
      if (_ReplayCollections._positive.hasMatch(id)) shows.add(id);
    }
    collectShow(session);
    for (final row in rows.whereType<Json>()) {
      final clip=_dyCard(row,owner:uid,nickname:nickname,date:session['start_time']);
      if (clip==null) continue;
      collectShow(row);
      result.putIfAbsent(clip.id,()=>clip);
    }
    if (result.isEmpty) return null;
    if (shows.length>1) {
      // Keep individual cards usable, but retire any earlier association.
      // A detail response with mixed shows cannot supply autoplay order.
      if (ambiguous==null) return null;
      ambiguous.addAll(result.keys);
    }
    final count=int.tryParse(_str(session['re_num']));
    return (show:shows.firstOrNull??'',total:count!=null && count>0?count:null,
        clips:List<Room>.unmodifiable(result.values));
  }

  // Some responses list the parts directly. If grouped, exactly one
  // session must contain the selected video. Overlap is not proof that
  // the user wants automatic playback across two different broadcasts.
  _DouyuGroup _matchingSession(Json data,Room current,String uid) {
    final rows=data['list'];
    if (rows is! List || rows.length>500) {
      throw const Failure(Problem.malformed,'回放分段数量异常');
    }
    if (rows.isEmpty) return (show:'',total:null,clips:List<Room>.unmodifiable([current]));
    final groups=rows.whereType<Json>().where((r)=>r.containsKey('video_list'));
    _DouyuGroup? selected;
    if (groups.isEmpty) {
      selected=_sessionClips({...data,'video_list':rows},uid,current.name);
    } else {
      for (final group in groups) {
        final batch=_sessionClips(group,uid,current.name);
        if (batch==null || !batch.clips.any((room)=>room.id==current.id)) continue;
        if (selected!=null) throw const Failure(Problem.malformed,'分集读取失败，请重试');
        selected=batch;
      }
    }
    if (selected==null || !selected.clips.any((room)=>room.id==current.id)) {
      throw const Failure(Problem.unavailable,'分集读取失败，请重试');
    }
    return (show:selected.show,total:selected.total,clips:List<Room>.unmodifiable([
      for (final clip in selected.clips) clip.id==current.id?current:clip,
    ]));
  }

  StreamInfo _douyuRenditions(Room item,String video,String author,Json reply,String? requested) {
    final status=int.tryParse(_str(reply['error']??reply['code']));
    if (const {-101,-401,401,403}.contains(status)) {
      throw const Failure(Problem.login,'平台要求登录后再查看');
    }
    if (const {-412,-352,412,429}.contains(status)) {
      throw const Failure(Problem.throttled,'请求受限，请稍后再试');
    }
    final values=_map(reply['data'])['thumb_video'];
    if (status!=0 || values is! Json || values.length>64) {
      throw const Failure(Problem.malformed,'未识别回放信息');
    }
    final options=<String,List<Line>>{};
    final unavailable=<String,({String label,String reason})>{};
    final entries=values.entries.toList()..sort((a,b) {
      final rank=_number(_map(b.value)['level']).compareTo(_number(_map(a.value)['level']));
      return rank!=0?rank:a.key.compareTo(b.key);
    });
    for (final entry in entries) {
      final key=entry.key;
      if (!_qualityId.hasMatch(key) || entry.value is! Json) continue;
      final row=_map(entry.value);
      final display=_library.label(row['name']);
      final name=display.isNotEmpty && display.length<=64?display:key;
      if (_number(row['has_pms'])!=1 && _number(row['now_free'])!=1) {
        unavailable[key]=(label:name,reason:_unavailable);
        continue;
      }
      final raw=row['url'];
      if (raw is! String || raw.isEmpty || raw.length>16384) continue;
      final url=_webUrl(raw);
      if (url==null || url.hasFragment) continue;
      final uri=url.scheme=='http' && !url.hasPort?url.replace(scheme:'https'):url;
      final path=uri.path.toLowerCase();
      final format=path.endsWith('.m3u8')?'hls':path.endsWith('.mp4')?'mp4':null;
      options[key]=[Line(uri,qualityId:key,quality:name,headers:headers('douyu'),
          formatId:format,label:format??'')];
    }
    if (requested!=null && unavailable.containsKey(requested) ||
        options.isEmpty && unavailable.isNotEmpty) {
      throw const Failure(Problem.unavailable,_unavailable);
    }
    if (options.isEmpty) throw const Failure(Problem.unavailable,'平台暂未提供可播放的公开回放');
    if (requested!=null && !options.containsKey(requested)) {
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    final cursorComments=_DouyuComments(this,video);
    return StreamInfo.renditions(item,options,requested??options.keys.first,
        episodes:()=>_douyuParts(item,video,author),cursorComments:cursorComments,
        unavailable:unavailable,replayFallback:true);
  }
}
