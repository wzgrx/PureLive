part of 'astra_providers.dart';

final class _YouTubePage {
  _YouTubePage(this.rooms,this.next);
  final List<Room> rooms;
  final String next;
}

final class _YouTubeShelf {
  _YouTubeShelf(this.name,this.preview,this.browse,this.params);
  final String name, browse, params;
  final List<Room> preview;
}

final class _YouTubeFeed {
  String version = '';
  final pages = <int,_YouTubePage>{};
  final seen = <String>{};
  final cursors = <String>{};
}

/// Read the public live destination and only use continuation parameters
/// belonging to that response. The app stores no cookies or browse parameters.
extension _YouTubeCatalog on YouTubeLive {
  Iterable<Json> _nodes(Object? value,[int depth=0]) sync* {
    if (depth > 36) return;
    if (value is Json) {
      yield value;
      for (final child in value.values) {
        if (child is Map || child is List) yield* _nodes(child,depth+1);
      }
    } else if (value is List) {
      for (final child in value) { yield* _nodes(child,depth+1); }
    }
  }

  List<Room> _cards(Object? page,{String area='',String title=''}) {
    final result = <String,Room>{};
    for (final obj in _nodes(page)) {
      final item = _map(obj['videoRenderer'] ?? obj['gridVideoRenderer'] ?? obj['compactVideoRenderer']);
      if (item.isEmpty) continue;
      final key = _str(item['videoId']);
      if (!YouTubeLive._video.hasMatch(key) || result.containsKey(key) || item['upcomingEventData'] != null) continue;
      final live = _rows(item['badges']).any((r) =>
          _map(r['metadataBadgeRenderer'])['style'] == 'BADGE_STYLE_TYPE_LIVE_NOW') ||
          _rows(item['thumbnailOverlays']).any((r)=>
          _map(r['thumbnailOverlayTimeStatusRenderer'])['style']=='LIVE');
      if (!live) continue;
      final author = item['ownerText'] ?? item['shortBylineText'] ?? item['longBylineText'];
      final account = _str(_map(_map(_rows(_map(author)['runs']).firstOrNull?['navigationEndpoint'])
          ['browseEndpoint'])['browseId']);
      final name = _text(author).trim();
      result[key] = Room(RoomId(id,key),name:name.isEmpty ? 'YouTube Live' : name,
          title:_text(item['title']),cover:_thumb(item['thumbnail']),status:Broadcast.live,
          areaId:area,group:title,userId:account);
      if (result.length >= 150) break;
    }
    return result.values.toList();
  }

  void _collectShelves(Json page,String version) {
    final visible = <String,_YouTubeShelf>{};
    for (final node in _nodes(page)) {
      final shelf = _map(node['richShelfRenderer'] ?? node['shelfRenderer']);
      if (shelf.isEmpty) continue;
      final name = _text(shelf['title']).trim();
      if (name.isEmpty || name.length > 120) continue;
      final api = _map(_map(shelf['endpoint'])['browseEndpoint']);
      final browse = _str(api['browseId']), params = _str(api['params']);
      final known = RegExp(r'^[\w-]{1,128}$').hasMatch(browse) &&
          RegExp(r'^[a-zA-Z0-9_+/=-]{0,1024}$').hasMatch(params);
      final stable = known ? [browse,params] : ['preview',name];
      final key = 'yt.' + sha256.convert(utf8.encode(jsonEncode(stable))).toString();
      if (visible.containsKey(key)) continue;
      final cards = _cards(shelf,area:key,title:name);
      if (cards.isEmpty) continue;
      visible[key] = _YouTubeShelf(name,cards,known?browse:'',known?params:'');
      if (visible.length >= 64) break;
    }
    _shelves = visible;
    _browseVersion = version;
    _loaded = DateTime.now();
  }

  Future<(Json,String)> _first(String keyword) async {
    final uri = keyword.isEmpty ? Uri.https(home,'/live') :
        Uri.https(home,'/results',{'search_query':keyword,'sp':'EgJAAQ=='});
    final text = await http.read(uri,headers:headers,maxBytes:8388608);
    final hit = RegExp(r'(?:\bytInitialData|window\["ytInitialData"\])\s*=\s*\{').firstMatch(text);
    if (hit == null) throw const Failure(Problem.unavailable,'YouTube 未返回公开直播目录，请稍后重试');
    final version = RegExp(r'"(?:INNERTUBE_CLIENT_VERSION|INNERTUBE_CONTEXT_CLIENT_VERSION)"\s*:\s*"([0-9.]{4,48})"')
        .firstMatch(text)?[1] ?? '';
    return (_map(_jsonAt(text,hit.end-1)),version);
  }

  Future<Json> _more(String action,String version,Json body) async {
    final client = http;
    if (client is! JsonPoster || version.isEmpty) {
      throw const Failure(Problem.unavailable,'YouTube 暂未提供更多页面');
    }
    final text = await (client as JsonPoster).postJson(
        Uri.https(home,'/youtubei/v1/'+action,{'prettyPrint':'false'}),{
      'context':{'client':{'clientName':'WEB','clientVersion':version}},...body,
    },headers:{...headers,'Referer':'https://www.youtube.com/live',
      'Origin':'https://www.youtube.com','X-YouTube-Client-Name':'1','X-YouTube-Client-Version':version});
    final response = _map(_looseJson(text));
    if (response['error'] != null || response.isEmpty) {
      throw const Failure(Problem.unavailable,'YouTube 暂未返回这个分区或下一页');
    }
    return response;
  }

  Future<void> _ensureShelves() async {
    if (_shelves.isNotEmpty && DateTime.now().difference(_loaded) < const Duration(minutes:10)) return;
    await (_loading ??= _readPage(1).whenComplete(()=>_loading=null));
  }

  Future<List<Room>> _readPage(int page,{String keyword='',String area=''}) async {
    if (page < 1 || page > 80 || keyword.length > 512) return [];
    final scope = (area,keyword);
    if (page == 1) {
      _flows.remove(scope);
      if (_flows.length >= 8) _flows.remove(_flows.keys.first);
      _flows[scope] = _YouTubeFeed();
    }
    final feed = _flows[scope];
    if (feed == null) return [];
    if (feed.pages[page] case final previous?) return previous.rooms;
    Json data;
    String title = '';
    if (area.isNotEmpty) {
      if (page == 1) await _ensureShelves();
      final shelf = _shelves[area];
      if (shelf == null) throw const Failure(Problem.unavailable,'该直播分区当前未展示，请刷新分区目录');
      title = shelf.name;
      if (page == 1) {
        feed.version = _browseVersion;
        if (feed.version.isEmpty || shelf.browse.isEmpty || http is! JsonPoster) return shelf.preview;
        try {
          data = await _more('browse',feed.version,{'browseId':shelf.browse,
            if (shelf.params.isNotEmpty) 'params':shelf.params});
        } on Failure catch (e) {
          if (e.kind != Problem.unavailable) rethrow;
          return shelf.preview;
        }
      } else {
        data = await _nextPage(feed,page,'browse');
      }
    } else if (page == 1) {
      final (root,version) = await _first(keyword);
      data = root;
      feed.version = version;
      if (keyword.isEmpty && identical(_flows[scope],feed)) _collectShelves(data,version);
    } else {
      data = await _nextPage(feed,page,keyword.isEmpty?'browse':'search');
    }
    if (!identical(_flows[scope],feed)) return [];
    final cards = _cards(data,area:area,title:title);
    if (cards.isEmpty && page == 1 && area.isNotEmpty) return _shelves[area]?.preview ?? const [];
    if (feed.pages[page] case final previous?) return previous.rooms;
    final visible = cards.where((r)=>feed.seen.add(r.id.value)).toList();
    var next = '';
    if (visible.isNotEmpty && http is JsonPoster && feed.version.isNotEmpty) {
      for (final node in _nodes(data)) {
        final item = node['continuationItemRenderer'];
        if (item is! Json) continue;
        final token = _str(_map(_map(item['continuationEndpoint'])['continuationCommand'])['token']);
        if (token.isNotEmpty && token.length <= 16384) next = token;
      }
      if (!feed.cursors.add(next)) next = '';
    }
    feed.pages[page] = _YouTubePage(visible,next);
    return visible;
  }

  Future<Json> _nextPage(_YouTubeFeed feed,int page,String action) {
    final cursor = feed.pages[page-1]?.next;
    if (cursor == null || cursor.isEmpty) return Future.value(<String,Object?>{});
    return _more(action,feed.version,{'continuation':cursor});
  }
}
