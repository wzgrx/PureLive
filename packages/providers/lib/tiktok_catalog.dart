part of 'astra_providers.dart';

typedef _TikSnapshot = ({List<Room> rooms,Map<String,String> tabs,DateTime at});

extension _TikCatalog on TikTokLive {
  static final _path = RegExp(r'^(gaming|lifestyle)(?:\.[a-zA-Z0-9_-]{1,70})?$');
  static const _images = ['tiktokcdn.com','tiktokcdn-us.com','tiktokcdn-eu.com','byteoversea.com','tiktok.com'];

  Future<Json> _publicLinks(String category) async {
    final page = visitor;
    if (page != null) {
      try {
        return await page.publicLive(category);
      } on Failure catch (e) {
        if (e.kind != Problem.unsupported) rethrow;
      }
    }
    // A platform without an isolated web view may still receive server-rendered
    // public links. No scripts, private account state or hidden data are used.
    final base = Uri.https(home,category.isEmpty ? '/live' : '/live/category/'+category.replaceFirst('.','/'));
    final html = await http.read(base,headers:headers,maxBytes:4194304);
    final anchors = RegExp(r'''<a\b[^<>]{0,1500}?\bhref\s*=\s*["']([^"'<>]{1,768})["'][^<>]{0,1024}>''',
        caseSensitive:false);
    final child = RegExp(r'^/live/category/(gaming|lifestyle)(?:/([a-zA-Z0-9_-]{1,70}))?/?$');
    final rooms = <Json>[], tabs = <Json>[];
    for (final match in anchors.allMatches(html).take(750)) {
      final href = Uri.tryParse(match[1]!);
      if (href == null) continue;
      final uri = base.resolveUri(href);
      if (uri.scheme != 'https' || uri.host != home || uri.userInfo.isNotEmpty || uri.hasPort) continue;
      final topic = child.firstMatch(uri.path);
      if (topic != null) {
        final name = topic[2] ?? topic[1]!;
        tabs.add({'code':topic[1]! + (topic[2] == null ? '' : '.'+name),'name':name.replaceAll('_',' ')});
      } else if (uri.path.endsWith('/live') || uri.path.endsWith('/live/')) {
        final user = pathId(uri);
        if (user != null && valid(user)) rooms.add({'username':user});
      }
    }
    if (rooms.isEmpty && tabs.isEmpty) {
      throw const Failure(Problem.unavailable,'TikTok 当前未展示公开直播链接，请在官网查看或搜索 @用户名');
    }
    return {'rooms':rooms,'tabs':tabs};
  }

  Future<_TikSnapshot> _readLive(String category) async {
    final data = await _publicLinks(category);
    final areas = <String,String>{};
    for (final item in _rows(data['tabs']).take(80)) {
      final key = _str(item['code']);
      final name = _str(item['name']);
      if (!_path.hasMatch(key) || name.isEmpty || name.length > 110) continue;
      final prefix = key.startsWith('gaming') ? '游戏' : '生活';
      areas[key] = name == prefix ? 'TikTok LIVE · '+prefix : prefix+' · '+name;
    }
    final visible = <String,Room>{};
    final label = _views['']?.tabs[category] ?? areas[category] ?? '';
    for (final row in _rows(data['rooms']).take(90)) {
      final user = _str(row['username']).toLowerCase();
      if (!valid(user)) continue;
      final name = _str(row['nickname']), title = _str(row['title']);
      if (name.length > 120 || title.length > 320) continue;
      final image = _webUrl(row['cover']);
      final allowed = image != null && image.scheme == 'https' && image.port == 443 &&
          _images.any((domain)=>image.host == domain || image.host.endsWith('.'+domain));
      visible[user] = Room(RoomId(id,user),name:name.isEmpty?'@'+user:name,
          title:title.isEmpty?'TikTok LIVE':title,cover:allowed?image:null,
          group:label,areaId:category,status:Broadcast.live);
    }
    if (visible.isEmpty && _rows(data['rooms']).isNotEmpty) {
      throw const Failure(Problem.malformed,'TikTok 直播目录格式已变化');
    }
    final snapshot = (rooms:visible.values.toList(),tabs:areas,at:DateTime.now());
    _views.remove(category);
    if (_views.length >= 10) _views.remove(_views.keys.first);
    _views[category] = snapshot;
    return snapshot;
  }

  Future<_TikSnapshot> _view(String category,{bool refresh=false}) {
    if (category.isNotEmpty && !_path.hasMatch(category)) {
      throw const Failure(Problem.malformed,'无效的 TikTok 直播分区');
    }
    final last = _views[category];
    if (last != null && (!refresh || DateTime.now().difference(last.at)<const Duration(seconds:25))) {
      return Future.value(last);
    }
    return _opening[category] ??= _readLive(category).whenComplete(() { _opening.remove(category); });
  }

  Future<List<Room>> _feed(String category,int page) async {
    if (page < 1 || page > 3 || page > 1 && !_views.containsKey(category)) return [];
    final snapshot = await _view(category,refresh:page==1);
    return snapshot.rooms.skip((page-1)*30).take(30).toList();
  }
}
