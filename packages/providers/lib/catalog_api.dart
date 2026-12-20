part of 'astra_providers.dart';

final _kwaiId=RegExp(r'^[1-9]\d{0,19}$');
const _kwaiTopics = {'Film&TV':'影视','Comedy':'喜剧','Liferecord':'生活记录','Sports':'体育'};
const _kwaiVideoHosts = {'aws-br-cdn.kwai.net','ak-br-cdn.kwai.net'};

extension _CatalogPages on ReplayArchive {
  Future<VideoBatch> _catalog(String site,String section,String? cursor) async {
    if (!videoSites.containsKey(site) || section.length > 160 ||
        cursor != null && !RegExp(r'^[0-9]{1,7}$').hasMatch(cursor)) {
      throw const Failure(Problem.malformed,'视频分类或页码无效');
    }
    final page = cursor == null ? 1 : int.parse(cursor);
    if (page < 1 || page > (site == 'kwai'?1000000:500)) {
      throw const Failure(Problem.malformed,'当前分类已变化，请刷新');
    }
    return switch (site) {
      'bilibili' => _biliVideos(section,page),
      'huya' => _huyaVideos(section,page),
      'kwai' => _kwaiVideos(section,cursor),
      _ => throw const Failure(Problem.unsupported,'视频分类或页码无效'),
    };
  }

  String _cleanTitle(Object? raw) => String.fromCharCodes(_str(raw)
      .replaceAll('&amp;','&').replaceAll('&quot;','"').replaceAll('&#39;',"'")
      .replaceAll(RegExp(r'\s+'),' ').runes.take(240));

  Duration _duration(Object? raw) {
    final value = _str(raw);
    if (!RegExp(r'^\d{1,6}(?::[0-5]?\d){0,2}$').hasMatch(value)) return Duration.zero;
    final seconds = value.split(':').fold<int>(0,(v,n)=>60*v+int.parse(n));
    return seconds > 604800 ? Duration.zero : Duration(seconds:seconds);
  }

  Future<Map<String,String>> _biliTopics() async {
    final topics = {'':'热门'};
    Object? parse(Object? v) => v is String && v.length <= 65536 ? jsonDecode(v) : v;
    try {
      final data = await payload('bilibili','api.bilibili.com','/x/kv-frontend/namespace/data',
          {'appKey':'333.1339','nscode':'10'}).timeout(const Duration(seconds:4));
      final list = _map(data['data']);
      final keys = parse(list['channel_list.popular_page_sort']);
      if (keys is List) {
        for (final key in keys.take(200)) {
          final row = _map(parse(list['channel_list.'+_str(key)]));
          final tid = _number(row['tid']), title = _str(row['name']);
          if (row['seasonType'] == null && tid > 0 && tid < 100000000 && title.isNotEmpty &&
              title.length <= 40) topics[tid.toString()] = title;
        }
      }
    } catch (_) { /* The popular feed may still work without category metadata. */ }
    return topics;
  }

  Future<VideoBatch> _biliVideos(String section,int page) async {
    if (section.isNotEmpty && !RegExp(r'^[1-9]\d{0,7}$').hasMatch(section)) {
      throw const Failure(Problem.malformed,'视频分类或页码无效');
    }
    final hot = section.isEmpty;
    final info = await payload('bilibili','api.bilibili.com',
        hot ? '/x/web-interface/popular' : '/x/web-interface/ranking/v2',
        hot ? {'pn':'$page','ps':'20'} : {'rid':section,'type':'all'});
    final raw=info['list'];
    if (raw is! List || raw.length>150 || raw.isNotEmpty && raw.whereType<Json>().isEmpty) {
      throw const Failure(Problem.unavailable,'未获得 B 站公开视频列表');
    }
    final items = <VideoListing>[];
    for (final row in raw.whereType<Json>()) {
      final key = _str(row['bvid']), name = _cleanTitle(row['title']);
      if (!_valid('bilibili',key) || name.isEmpty || row['is_live'] == true ||
          _number(_map(row['rights'])['pay']) == 1) continue;
      items.add(VideoListing('bilibili',key,title:name,author:_cleanTitle(_map(row['owner'])['name']),
          cover:_webUrl(row['pic']),length:_duration(row['duration']),published:_time(row['pubdate'])));
    }
    return VideoBatch(items,sections:hot && page == 1 ? await _biliTopics() : const {},
        next:hot && page<500 && raw.isNotEmpty && info['no_more']!=true && info['no_more']!=1
            ? (page+1).toString():null);
  }

  Future<VideoBatch> _huyaVideos(String section,int page) async {
    final parts = RegExp(r'^([0-9]{1,6})\.([A-Za-z0-9][\w:-]{0,127})$').firstMatch(section);
    if (section.isNotEmpty && parts == null) throw const Failure(Problem.malformed,'视频分类或页码无效');
    final html = await get('huya','www.huya.com','/video/g/'+(parts?[2]??'all'),
        {'set_id':parts?[1]??'0','order':'hot','page':'$page'});
    final hit = RegExp(r'window\.HNF_GLOBAL_INIT\s*=\s*\{').firstMatch(html);
    if (hit == null) throw const Failure(Problem.unavailable,'虎牙暂未展示视频目录');
    final literal = html.substring(hit.end-1).split('</script>').first;
    // Drop serialization helpers. Only the remaining JSON data is read.
    final text = literal.replaceAllMapped(RegExp(
        r'("_(?:proto|write|read)"\s*:\s*)function\s*\([^)]{0,128}\)\s*\{[^{}]{0,8192}\}'),
        (m)=>m[1]!+'null');
    final data = _map(_jsonAt(text,0));
    final topics = {'':'热门'};
    for (final group in _rows(data['channelList']).take(200)) {
      final set = _str(group['setId']);
      if (!RegExp(r'^\d{1,6}$').hasMatch(set)) continue;
      for (final tab in _rows(_map(group['channelItemList'])['value']).take(200)) {
        final key = _str(tab['id']), name = _cleanTitle(tab['name']);
        if (topics.length < 1000 && name.isNotEmpty && RegExp(r'^[A-Za-z0-9][\w:-]{0,127}$').hasMatch(key)) {
          topics[set+'.'+key] = name;
        }
      }
    }
    final result = _map(data['videoData']);
    final entries = _map(result['videoDataList'])['value'];
    if (_number(_map(result['respHeader'])['code']) != 0 || entries is! List) {
      throw const Failure(Problem.unavailable,'虎牙视频目录未返回有效数据');
    }
    final items = <VideoListing>[];
    for (final row in entries.whereType<Json>().take(100)) {
      final key = _str(row['vid']), name = _cleanTitle(row['videoTitle']);
      if (!_valid('huya',key) || name.isEmpty) continue;
      final covers = _map(row['covers']);
      items.add(VideoListing('huya',key,title:name,author:_cleanTitle(_map(row['userInfo'])['userNick']),
          length:_duration(row['duration']),published:_time(row['publishTime']),
          cover:_webUrl(covers['cover320']??covers['cover'])));
    }
    return VideoBatch(items,sections:topics,next:page < 500 && page*20 < _number(result['total']) &&
        entries.isNotEmpty ? (page+1).toString() : null);
  }
}
