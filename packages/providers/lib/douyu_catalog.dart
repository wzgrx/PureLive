part of 'astra_providers.dart';

/// One home navigation and its current offset chain per video browser.
/// The tag in a /videotag/ link belongs to a different catalogue.
final class _DouyuVideoCatalog {
  _DouyuVideoCatalog(this.archive);
  final ReplayArchive archive;

  static const _expired=Failure(Problem.unavailable,'当前分类已变化，请刷新');
  static const _invalid=Failure(Problem.malformed,'斗鱼视频列表结构变化');
  static final _category=RegExp(r'^douyu:([12]):([1-9][0-9]{0,9})$');
  static final _video=RegExp(r'^[A-Za-z0-9]{16}$');
  static final _push=RegExp(r'\b(?:self|window)\.__next_f\.push\(\s*(?=\[)');
  static int _serial=0;
  int _pending=0;
  Map<String,String> _labels=const {};
  DateTime? _indexed;
  _VideoSnapshot? _popular;
  String _active='';
  String? _next;
  (String,VideoBatch)? _terminal;
  int _offset=0,_pages=0;
  final _seen=<String>{};

  // Flight records can span several script elements. Only read the literal
  // text chunks and JSON models, including string-encoded props.model.
  static Map<String,String> _navigation(String html) {
    if (html.length>8388608) throw _invalid;
    final chunks=StringBuffer();
    int count=0;
    for (final match in _push.allMatches(html)) {
      if (++count>5000) throw _invalid;
      final chunk=_jsonAt(html,match.end);
      if (chunk is List && chunk.length>=2 && chunk.first==1 && chunk[1] is String) {
        chunks.write(chunk[1]);
      }
    }
    final stack=<Object?>[];
    for (final line in LineSplitter.split(chunks.toString())) {
      final colon=line.indexOf(':');
      if (colon<0 || !line.contains('categories')) continue;
      var body=line.substring(colon+1);
      if (body.startsWith('T')) {
        final comma=body.indexOf(',');
        if (comma<0) continue;
        body=body.substring(comma+1);
      }
      stack.add(body.trim());
    }
    int budget=100000;
    while (stack.isNotEmpty) {
      if (--budget<0) throw _invalid;
      final item=stack.removeLast();
      if (item is String) {
        if (item.startsWith('{') || item.startsWith('[') || item.startsWith('"')) {
          try {
            stack.add(jsonDecode(item));
          } on FormatException {
            // Other Flight records may contain ordinary display text.
          }
        }
      } else if (item is List) {
        if (item.length>budget) throw _invalid;
        stack.addAll(item);
      } else if (item is Json) {
        final rows=item['categories'];
        if (rows is! List || !rows.any((row)=>row is Json && row['isRecomTag']!=null)) {
          stack.addAll(item.values);
          continue;
        }
        if (rows.length>100) throw _invalid;
        final labels=<String,String>{};
        for (final row in rows) {
          if (row is! Json) throw _invalid;
          final key='douyu:'+_str(row['isRecomTag'])+':'+_str(row['id']);
          final title=_htmlChatText(row['name']);
          if (!_category.hasMatch(key) || title.isEmpty || title.length>80 || labels.containsKey(key)) {
            throw _invalid;
          }
          labels[key]=title;
        }
        return labels;
      }
    }
    return const {};
  }

  static Duration _length(Object? raw) {
    final text=_str(raw);
    if (text.isEmpty || text.length>32) return Duration.zero;
    final parts=text.split(':');
    if (parts.length>3) return Duration.zero;
    double seconds=0;
    for (final part in parts) {
      final n=double.tryParse(part);
      if (n==null || !n.isFinite || n<0) return Duration.zero;
      seconds=seconds*60+n;
      if (seconds>31536000) return Duration.zero;
    }
    return Duration(milliseconds:(seconds*1000).round());
  }

  static ({List<VideoListing> items,int consumed}) _decode(Json reply) {
    final error=reply['error'];
    if (error is! int && (error is! String || int.tryParse(error)==null)) throw _invalid;
    if (_number(error)!=0) throw const Failure(Problem.unavailable,'视频目录暂不可用，请在官网查看');
    final rows=_map(reply['data'])['videoList'];
    if (rows is! List || rows.length>100) throw _invalid;
    final cards=<String,VideoListing>{};
    for (final row in rows.whereType<Json>()) {
      final id=row['hashId']??row['hash_id'];
      if (id is! String || !_video.hasMatch(id) || cards.containsKey(id)) continue;
      final title=_htmlChatText(row['title']);
      if (title.isEmpty) continue;
      cards[id]=VideoListing('douyu',id,title:_searchCut(title,240),
          author:_searchCut(_htmlChatText(row['author']??row['nickname']),240),
          cover:_webUrl(row['videoPic']??row['video_pic']??row['pic']??row['cover']),
          length:_length(row['videoDuration']??row['video_duration']));
    }
    if (rows.isNotEmpty && cards.isEmpty) throw _invalid;
    return (items:cards.values.toList(growable:false),consumed:rows.length);
  }

  Future<VideoBatch> videos(String section,{String? cursor,bool refresh=false}) async {
    if (section.isNotEmpty && !_category.hasMatch(section) || refresh && cursor!=null) {
      throw const Failure(Problem.malformed,'视频分类或页码无效');
    }
    if (cursor!=null) {
      if (section.isEmpty && _labels.keys.firstOrNull==_active) section=_active;
      if (section!=_active || _pending!=0) throw _expired;
      // "Next batch" wraps to a fresh first page on an empty continuation.
      // If that refresh fails, the list retries the same continuation.
      final end=_terminal;
      if (end!=null && cursor==end.$1) return end.$2;
      if (cursor!=_next) throw _expired;
    }
    final ticket=++_serial;
    _pending=ticket;
    try {
      return await _read(ticket,section,cursor,refresh).timeout(const Duration(seconds:30));
    } on TimeoutException {
      throw const Failure(Problem.transport,'网络连接失败，请稍后重试');
    } finally {
      if (_pending==ticket) _pending=0;
    }
  }

  Future<VideoBatch> _read(int ticket,String section,String? cursor,bool refresh) async {
    final source=archive.http;
    final age=_indexed==null?null:DateTime.now().difference(_indexed!);
    final reload=cursor==null && (refresh || age==null || age.isNegative || age>=const Duration(minutes:2));
    var labels=_labels;
    if (reload && source is DouyuVideoPages) {
      final html=await archive.get('douyu','v.douyu.com','/');
      if (_pending!=ticket) throw _expired;
      labels=await Isolate.run(()=>_navigation(html));
      if (_pending!=ticket) throw _expired;
    }
    if (section.isNotEmpty && !labels.containsKey(section)) {
      if (!reload || (!refresh && !_labels.containsKey(section))) throw _expired;
      section='';
    }

    final VideoBatch batch;
    _VideoSnapshot? popular;
    int offset=0;
    final page=cursor==null?1:_pages+1;
    if (labels.isEmpty) {
      final old=_popular;
      popular=!reload && old!=null?old:_VideoSnapshot('douyu',ticket,await archive._douyuPopular());
      if (_pending!=ticket) throw _expired;
      batch=popular.page('',cursor);
    } else {
      if (section.isEmpty) section=labels.keys.first;
      final key=_category.firstMatch(section)!;
      final paging=source as DouyuVideoPages;
      final start=cursor==null?0:_offset;
      final reply=await paging.publicCategoryVideos(navId:int.parse(key[2]!),
          namespace:int.parse(key[1]!),offset:start);
      if (_pending!=ticket) throw _expired;
      final rows=_decode(reply);
      final items=cursor==null?rows.items:rows.items.where((row)=>!_seen.contains(row.id)).toList();
      // The offset counts the raw rows, including duplicates and invalid
      // cards. A short batch can have a successor. An empty or repeated one ends it.
      offset=start+rows.consumed;
      final more=items.isNotEmpty && page<10000 && offset<=9999999;
      batch=VideoBatch(items,section:section,sections:Map.unmodifiable(labels),
          next:more?'dv2:$ticket:$section:$offset':null);
    }

    // Commit only a complete response. A failed refresh or timed-out read
    // leaves the old page and its exact retry cursor usable.
    if (reload) _indexed=DateTime.now();
    _labels=labels;
    _popular=popular;
    _active=section;
    _next=batch.next;
    _terminal=cursor!=null && batch.items.isEmpty?(cursor,batch):null;
    _offset=offset;
    _pages=page;
    if (cursor==null) _seen.clear();
    _seen.addAll(batch.items.map((row)=>row.id));
    return batch;
  }
}
