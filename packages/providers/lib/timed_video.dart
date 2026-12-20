part of 'astra_providers.dart';

/// The video id describes the archive. The cid is the independent clock of
/// one part. Only a known prefix of complete files can be placed on that clock.
_BiliText? _videoText(_OnDemand api,int viewer,Json info,String cid,
    List<Json> files,int part,{String? bv,int page=1,String season='',String episode=''}) {
  if (!_OnDemand._id.hasMatch(cid) || part<1 || part>files.length) return null;
  var offset=0;
  for (final file in files.take(part-1)) {
    final ms=_number(file['length']);
    if (ms<1 || ms>604800000 || offset+ms>604800000) return null;
    offset+=ms;
  }
  final bvid=bv??_firstLabel([info['bvid'],info['bv_id'],info['bvId']]);
  final aid=_str(info['aid']);
  final validVideo=api.source._valid('bilibili',bvid);
  final series=episode.isNotEmpty?(_OnDemand._id.hasMatch(season)?'ss'+season:''):
      validVideo?bvid:'';
  var total=0;
  for (final file in files) {
    final ms=_number(file['length']);
    if (ms<=0 || ms+total>604800000) {total=0;break;}
    total+=ms;
  }
  final VideoChapter? place=series.isEmpty || files.length>1 && total==0?null:(
    series:series,cid:cid,episode:episode,page:page,durationMs:total,offsetMs:offset,fileCount:files.length);
  return _BiliText(api,viewer,cid,offset,validVideo?bvid:'',
      _OnDemand._id.hasMatch(aid)?aid:'',place,episode.isEmpty?api.label(info['title']):'');
}

int _resumeFile(VideoBookmark mark,List<Json> files) {
  if (files.length==1) return 1;
  if (files.isEmpty || files.length>1000) throw const Failure(Problem.unavailable,'原视频分段已变化');
  if (mark.positionMs==0) return 1;
  var elapsed=0;
  for (final (index,file) in files.indexed) {
    final ms=_number(file['length']);
    if (ms<1 || ms>604800000) break;
    elapsed+=ms;
    if (mark.positionMs<elapsed) return index+1;
  }
  throw const Failure(Problem.unavailable,'原视频时长已变化，请重新选择分集');
}

final class _BiliText implements VideoAnnotations,VideoPartSource {
  _BiliText(this.api,this.viewer,this.cid,this.offsetMs,this.bvid,this.aid,this.chapter,this.archiveTitle);
  @override final String archiveTitle;
  @override final VideoChapter? chapter;
  final _OnDemand api;
  final int viewer;
  final String cid,bvid,aid;
  @override String get discussionId=>aid;
  @override final int offsetMs;
  @override bool get current=>api.generation==viewer;

  // Videoshot, captions and comments are indexed by the same part clock.
  // Only the visible segment's origin is subtracted; sprite cell numbers
  // still refer to the complete sheet, including all preceding segments.
  Future<FrameIndex?> Function()? get previewFrames=>bvid.isEmpty?null:_preview;

  Future<FrameIndex?> _preview() async {
    if (!current) return null;
    final result=await api.source._frames(bvid,cid,chapter==null?offsetMs:0);
    return current?result:null;
  }

  Map<String,String> get _headers=>api.source.headers('bilibili');
  void _check() {
    if (!current) throw const Failure(Problem.cancelled,'视频资料已更新');
  }

  static Uri? _subtitleFile(Object? value) {
    final uri=_webUrl(value);
    if (uri==null || uri.toString().length>8192 || uri.userInfo.isNotEmpty ||
        uri.hasPort || uri.hasFragment ||
        !const ['hdslb.com','bilibili.com','bilivideo.com'].any(
          (domain)=>uri.host==domain || uri.host.endsWith('.'+domain))) return null;
    return uri.replace(scheme:'https');
  }

  @override
  Future<List<CaptionTrack>> captions() async=>(await partInfo()).tracks;

  @override
  Future<VideoPartInfo> partInfo() async {
    _check();
    if (bvid.isEmpty && aid.isEmpty) return (online:null,tracks:const <CaptionTrack>[]);
    final raw=_map(await api.response('/x/player/v2',{
      if (bvid.isNotEmpty) 'bvid':bvid,if (aid.isNotEmpty) 'aid':aid,'cid':cid,
    }));
    _check();
    bool different(String key,String expected) {
      final value=_str(raw[key]);
      return expected.isNotEmpty && value.isNotEmpty && value!=expected;
    }
    if (different('cid',cid) || different('bvid',bvid) || different('aid',aid)) {
      throw const Failure(Problem.unavailable,'原视频分集已变化');
    }
    // Only the platform's explicit concurrent count is meaningful here.
    // It can be missing for an episode even when its subtitles are public.
    final value=_str(raw['online_count']).trim();
    final online=RegExp(r'^[1-9]\d{0,8}$').hasMatch(value)?int.tryParse(value):null;
    final result=<CaptionTrack>[],seen=<String>{};
    for (final row in _rows(_map(raw['subtitle'])['subtitles']).take(64)) {
      final url=_subtitleFile(row['subtitle_url']);
      if (url==null || !seen.add(url.toString())) continue;
      final lang=_str(row['lan']).trim();
      final title=api.label(row['lan_doc']);
      if (lang.length>48 || title.length>80) continue;
      result.add((language:lang,label:title.isNotEmpty?title:lang.isNotEmpty?lang:'字幕 '+(result.length+1).toString(),
        automatic:lang.startsWith('ai-') || _number(row['ai_type'])>0,load:()=>_captions(url)));
    }
    return (online:online,tracks:List<CaptionTrack>.unmodifiable(result));
  }

  Future<List<VideoCue>> _captions(Uri url) async {
    _check();
    // Fetch only a subtitle file returned for this part. Do not forward the
    // viewer context or the metadata request's headers to a media CDN.
    final web=api.source.http;
    const limit=4194304;
    final text=web is PublicBytes
      ?utf8.decode(await (web as PublicBytes).readPublicBytes(url,headers:_headers,maxBytes:limit))
      :await web.read(url,headers:_headers,maxBytes:limit);
    _check();
    final cues=await _readCues(text);
    _check();
    return cues;
  }

  Future<List<VideoComment>>? _xml;
  bool _restricted=false;

  Future<List<VideoComment>> _collection() async {
    final uri=Uri.https('comment.bilibili.com','/'+cid+'.xml');
    final web=api.source.http;
    const limit=4194304;
    final raw=web is PublicBytes
        ?utf8.decode(await (web as PublicBytes).readPublicBytes(uri,headers:_headers,maxBytes:limit))
        :await web.read(uri,headers:_headers,maxBytes:limit);
    _check();
    return _xmlComments(raw);
  }

  @override
  Future<List<VideoComment>> comments(int segment) async {
    _check();
    if (segment<1 || segment>1681) return const [];
    if (_restricted) throw const Failure(Problem.throttled,'平台暂未开放视频弹幕');
    final web=api.source.http;
    final start=(segment-1)*VideoAnnotations.segmentMs;
    if (_xml==null && web is PublicBytes) {
      try {
        final url=Uri.https('api.bilibili.com','/x/v2/dm/web/seg.so',{
          'type':'1','oid':cid,if (aid.isNotEmpty) 'pid':aid,'segment_index':segment.toString(),
        });
        final body=await (web as PublicBytes).readPublicBytes(url,headers:_headers,maxBytes:4194304);
        _check();
        final rows=await _packetComments(body);
        _check();
        return rows.where((row)=>row.atMs>=start && row.atMs<start+VideoAnnotations.segmentMs).toList();
      } on Failure catch (f) {
        final status=f.httpStatus;
        if (f.kind==Problem.cancelled) rethrow;
        if (f.kind==Problem.login || f.kind==Problem.throttled || f.kind==Problem.unavailable ||
            const {401,403,412,429,451}.contains(status)) {
          _restricted=true;
          rethrow;
        }
        // The legacy file is used only for an unavailable endpoint or
        // unsupported payload. A transient timeout can be retried in place.
        if (status!=404 && status!=405) rethrow;
      } on FormatException {
        // A public XML list may still be available for older archives.
      }
    }
    _check();
    final task=_xml??=_collection();
    try {
      final all=await task;
      _check();
      return all.where((row)=>row.atMs>=start && row.atMs<start+VideoAnnotations.segmentMs).toList();
    } catch (_) {
      if (identical(task,_xml)) _xml=null;
      rethrow;
    }
  }
}

// Keep a decode isolate independent of the source, transport and player.
Future<List<VideoCue>> _readCues(String raw)=>Isolate.run((){
  final root=_map(jsonDecode(raw));
  final result=<VideoCue>[];
  for (final row in _rows(root['body']).take(30000)) {
    final from=double.tryParse(_str(row['from'])),to=double.tryParse(_str(row['to']));
    final words=_str(row['content']).replaceAll('\r\n','\n').trim();
    if (from==null || to==null || !from.isFinite || !to.isFinite ||
        from<0 || to<=from || to>604800 || words.isEmpty || words.length>2048) continue;
    final start=(from*1000).round(),end=(to*1000).round();
    if (end>start) result.add((fromMs:start,untilMs:end,text:words));
  }
  result.sort((a,b)=>a.fromMs.compareTo(b.fromMs));
  return result;
});

VideoComment? _commentValue(int ms,int mode,int rgb,String text,String key) {
  if (ms<0 || ms>604800000 || mode<1 || mode>6 || text.length>512) return null;
  final words=text.replaceAll(RegExp(r'[\x00-\x1f\x7f]'),' ').trim();
  if (words.isEmpty) return null;
  final id=RegExp(r'^[1-9]\d{0,23}$').hasMatch(key)?key:ms.toString()+'-'+mode.toString()+'-'+words;
  return (atMs:ms,color:rgb & 0xffffff,text:words,key:id);
}

Future<List<VideoComment>> _packetComments(Uint8List bytes)=>Isolate.run((){
  if (bytes.isEmpty) return <VideoComment>[];
  // JSON and HTML error responses are not older protobuf versions.
  final first=bytes.take(64).where((v)=>v>32).firstOrNull;
  if (bytes.first!=10 && (first==123 || first==60 || first==91)) {
    if (first==123) {
      try {
        final envelope=_map(jsonDecode(utf8.decode(bytes)));
        if (envelope['code']==0) return <VideoComment>[];
      } on FormatException {
        throw const Failure(Problem.malformed,'弹幕接口响应异常');
      }
    }
    throw const Failure(Problem.unavailable,'平台未返回视频弹幕');
  }
  final items=<String,VideoComment>{};
  for (final data in _Packet(bytes).all(1).take(10000)) {
    if (data.isEmpty || data.length>8192) continue;
    try {
      final row=_Packet(data);
      final value=_commentValue(row.integer(2)??0,row.integer(3)??1,row.integer(5)??0xffffff,
          row.text(7),row.id(1));
      if (value!=null) items[value.key]=value;
    } on FormatException { continue; }
  }
  return items.values.toList()..sort((a,b)=>a.atMs.compareTo(b.atMs));
});

Future<List<VideoComment>> _xmlComments(String raw)=>Isolate.run((){
  if (raw.length>4194304 || raw.contains('<!DOCTYPE') || raw.contains('<!ENTITY')) {
    throw const FormatException('弹幕文件格式不支持');
  }
  final data=xml.XmlDocument.parse(raw);
  if (data.rootElement.name.local!='i') throw const FormatException('弹幕文档格式不支持');
  final items=<String,VideoComment>{};
  for (final line in data.rootElement.findElements('d').take(20000)) {
    final values=line.getAttribute('p')?.split(',');
    if (values==null || values.length<4) continue;
    final time=double.tryParse(values.first);
    if (time==null || !time.isFinite || time<0 || time>604800) continue;
    final value=_commentValue((time*1000).round(),int.tryParse(values[1])??1,
        int.tryParse(values[3])??0xffffff,line.innerText,values.length>7?values[7]:'');
    if (value!=null) items[value.key]=value;
  }
  return items.values.toList()..sort((a,b)=>a.atMs.compareTo(b.atMs));
});
