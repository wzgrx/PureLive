part of 'astra_providers.dart';

typedef _TikSnapshot = ({List<Room> rooms,AreaLabels tabs,bool noLive,bool drawer,
    Failure? drawerFailure,bool malformedRooms});

// One public document may contain two independent results. The first
// visit to the other surface can take the unused result once. Repeating
// a request on the same surface always refreshes after the read finishes.
final class _TikVisit {
  _TikVisit(this.profile);
  final int profile;
  late final Future<_TikSnapshot> result;
  bool rooms=false,drawer=false;
  final age=Stopwatch();

  Future<_TikSnapshot> read(bool forDrawer) {
    if (forDrawer) {
      drawer=true;
    } else {
      rooms=true;
    }
    return result;
  }

  static const lifetime=Duration(seconds:25);
  bool get current=>age.isRunning && age.elapsed<lifetime;
}

// A media failure needs a read started after the failure. Move any earlier
// waiters to that response so a slow result cannot put the old show back.
// Each caller still validates the returned presenter against its own card.
final class _TikProgrammeRead {
  _TikProgrammeRead(Future<Json> request,{required this.recovery}) {
    unawaited(request.then<void>((value) {
      if (!_reply.isCompleted) _reply.complete(value);
    },onError:(Object error,StackTrace trace) {
      if (!_reply.isCompleted) _reply.completeError(error,trace);
    }));
  }
  final bool recovery;
  final _reply=Completer<Json>();
  Future<Json> get result=>_reply.future;
  void supersede(_TikProgrammeRead newer) {
    if (!_reply.isCompleted) _reply.complete(newer.result);
  }
}

extension _TikCatalog on TikTokLive {
  static bool _category(String key) {
    final tag=key.substring(key.indexOf('.')+1);
    return tag==tag.trim() && key==key.trim() && DirectoryArea('tiktok',key).valid;
  }
  static const _images = ['tiktokcdn.com','tiktokcdn-us.com','tiktokcdn-eu.com','byteoversea.com','tiktokv.com','tiktok.com'];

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
    final base=TikTokLiveLink.directory(category);
    if (base==null) throw const Failure(Problem.malformed,'无效的 TikTok 直播分区');
    final html = await http.read(base,headers:headers,maxBytes:4194304);
    // This path is only for a host without an isolated browser. A login
    // requirement, rate limit or other access decision above is terminal.
    return Isolate.run(()=>_renderedLinks(html,base));
  }

  static Json _renderedLinks(String markup,Uri base) {
    final body=htmlParser.parse(markup).body;
    if (body==null) throw const Failure(Problem.unavailable,'TikTok 当前未展示公开直播链接，请在官网查看或搜索 @用户名');
    final rooms=<String,Json>{},tabs=<String,Json>{};
    final space=RegExp(r'\s+');
    final hidden=RegExp(r'(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden)\s*(?:!important)?(?:;|$)',caseSensitive:false);
    final userLink=RegExp(r'^/@([a-zA-Z0-9_][a-zA-Z0-9._]{0,23})(/live)?/?$',caseSensitive:false);
    final child=RegExp(r'^/live/category/(gaming|lifestyle|action)(?:/([^/]{1,1536}))?/?$');
    String label(String? s,int max) {
      if (s==null || s.length>4096) return '';
      return String.fromCharCodes(s.trim().replaceAll(space,' ').runes.take(max));
    }
    bool shown(htmlDom.Element item,{bool room=false}) {
      htmlDom.Element? node=item;
      for (var depth=0;node!=null && depth<64;depth++,node=node.parent) {
        final attrs=node.attributes;
        if (const {'template','script','noscript','style'}.contains(node.localName) ||
            attrs.containsKey('hidden') || attrs['aria-hidden']=='true' ||
            hidden.hasMatch(attrs['style']??'')) return false;
        if (room && (node.localName=='aside' || node.localName=='nav' ||
            attrs['role']=='navigation' || attrs['data-e2e']=='recommend-sidebar')) return false;
        if (identical(node,body)) return true;
      }
      return false;
    }
    String? artwork(htmlDom.Element? image) {
      if (image==null || !shown(image)) return null;
      for (final field in ['src','data-src']) {
        final value=image.attributes[field];
        final link=_art(value);
        if (link!=null) return link.toString();
      }
      return null;
    }
    final audienceSuffix=RegExp(r'\s*(?:人观看|人正在观看|人在线|viewers?|watching)$',caseSensitive:false);
    int? viewers(htmlDom.Element card) {
      final counter=card.querySelector('[data-e2e="live-viewer-count"],'
          '[data-e2e="live-room-user-count"],[class*="ViewerCount"]');
      if (counter==null || !shown(counter,room:true)) return null;
      final text=counter.text.trim();
      if (text.length>48) return null;
      return Room.count(text.replaceFirst(audienceSuffix,''));
    }
    bool onePresenter(htmlDom.Element block,htmlDom.Element link,String user) {
      // querySelectorAll only searches descendants. A live-card anchor
      // can itself be the sole profile link on a server-rendered page.
      final links=block.querySelectorAll('a[href*="/@"]');
      if (links.length>12 || !identical(block,link) && !links.contains(link)) return false;
      for (final other in links) {
        final url=Uri.tryParse(other.attributes['href']??'');
        if (url==null) return false;
        final address=base.resolveUri(url);
        if (address.scheme!='https' || TikTokLiveLink.parse(address)!=user) {
          return false;
        }
      }
      return true;
    }
    const cardSelector='[data-e2e="live-card"],[data-e2e="live-feed-card"],[class*="LiveCardContainer"]';
    const handleSelector='[data-e2e="live-card-username"],[data-e2e="live-username"],[data-e2e="user-unique-id"]';
    const marker='[data-e2e="live-badge"],[data-e2e="live-card-live-tag"],'
        '[data-e2e="live-viewer-count"],[data-e2e="live-room-user-count"]';
    bool marked(htmlDom.Element card)=>card.querySelector(cardSelector)==null &&
        card.querySelectorAll(marker).any((node)=>shown(node,room:true));
    void enrich(String username,htmlDom.Element block,htmlDom.Element? link) {
      final heading=block.querySelector('[data-e2e*="title"]');
      final name=block.querySelector('[data-e2e*="nickname"],[class*="NickName"]');
      final title=label(heading!=null && shown(heading,room:true)?heading.text:
          link?.attributes['title']??link?.attributes['aria-label'],240);
      final nick=label(name!=null && shown(name,room:true)?name.text:null,96);
      final profile=block.querySelector('[data-e2e*="avatar"] img,img[data-e2e*="avatar"],'
          '[class*="Avatar"] img,img[class*="Avatar"],img[class*="avatar"]');
      final cover=block.querySelector('[data-e2e*="cover"] img,img[data-e2e*="cover"]')??
          block.querySelectorAll('img').take(12).where((image)=>image!=profile && shown(image,room:true)).firstOrNull;
      // A bare live link can precede the complete card for that presenter.
      // Fill in its fields without changing ordering or asserting live status.
      final item=rooms.putIfAbsent(username,()=> <String,Object?>{'username':username});
      if (nick.isNotEmpty) item['nickname']??=nick;
      if (title.isNotEmpty) item['title']??=title;
      if (artwork(profile) case final image?) item['avatar']??=image;
      if (artwork(cover) case final image?) item['cover']??=image;
      if (viewers(block) case final online?) item['online']??=online;
    }

    for (final link in body.querySelectorAll('a[href]').take(750)) {
      final raw=link.attributes['href'];
      if (raw==null || raw.length>2048 || raw.contains('\\') || !shown(link)) continue;
      final href=Uri.tryParse(raw);
      if (href==null) continue;
      final uri=base.resolveUri(href);
      if (uri.scheme!='https' || uri.userInfo.isNotEmpty || uri.hasPort) continue;
      final topic=uri.host==base.host?child.firstMatch(uri.path):null;
      if (topic!=null) {
        final String name;
        try { name=topic[2]==null?topic[1]!:Uri.decodeComponent(topic[2]!); }
        on FormatException { continue; }
        on ArgumentError { continue; }
        final code=topic[1]!+(topic[2]==null?'':'.'+name);
        if (!_category(code) || topic[1]=='lifestyle' && name=='lifestyle' && topic[2]!=null) continue;
        final key=DirectoryArea('tiktok',code).key;
        if (tabs.length>=256 && !tabs.containsKey(key)) continue;
        final caption=_firstLabel([label(link.text,120),label(link.attributes['title'],120),
            label(link.attributes['aria-label'],120),label(name.replaceAll('_',' '),120)]);
        final tab=tabs.putIfAbsent(key,()=> <String,Object?>{
          'code':code,'name':caption,
        });
        if (artwork(link.querySelector('img')) case final image?) tab['cover']??=image;
        continue;
      }
      final person=userLink.firstMatch(uri.path);
      final username=person?[1]?.toLowerCase();
      if (username==null || TikTokLiveLink.parse(uri)!=username ||
          !shown(link,room:true) || rooms.length>=90 && !rooms.containsKey(username)) continue;
      htmlDom.Element? card,article;
      for (htmlDom.Element? node=link;node!=null && !identical(node,body);node=node.parent) {
        if (node.localName=='article') article??=node;
        if (const {'live-card','live-feed-card'}.contains(node.attributes['data-e2e']) ||
            (node.attributes['class']??'').contains('LiveCardContainer')) {
          card=node;
          break;
        }
      }
      var container=card??article;
      if (container!=null && !onePresenter(container,link,username)) container=null;
      if (person![2]==null) {
        // A plain /@user is often a profile or a recorded clip. Require
        // a marked live card with exactly one presenter before using it.
        if (card==null || container==null) continue;
        if (!marked(card)) continue;
      }
      enrich(username,container??link,link);
    }
    // Mirror the live document's conservative fallback for a card with
    // no anchor, for platforms receiving a rendered HTML directory.
    for (final card in body.querySelectorAll(cardSelector).take(180)) {
      if (!shown(card,room:true) || card.querySelector(cardSelector)!=null ||
          card.querySelector('a[href*="/@"],a[href*="/video/"]')!=null ||
          !marked(card)) continue;
      bool linked=false;
      for (htmlDom.Element? node=card;node!=null && !identical(node,body);node=node.parent) {
        if (node.localName=='a' && node.attributes.containsKey('href')) {
          linked=true;
          break;
        }
      }
      if (linked) continue;
      final handles=<String>{};
      for (final name in card.querySelectorAll(handleSelector)) {
        if (!shown(name,room:true)) continue;
        final text=name.text.trim();
        final handle=text.startsWith('@')?text.substring(1):text;
        if (!TikTokLiveLink.username(handle)) {
          handles.clear();
          break;
        }
        handles.add(handle.toLowerCase());
        if (handles.length>1) break;
      }
      if (handles.length!=1 || rooms.length>=90 && !rooms.containsKey(handles.single)) continue;
      enrich(handles.single,card,null);
    }
    if (rooms.isEmpty && tabs.isEmpty) {
      throw const Failure(Problem.unavailable,'TikTok 当前未展示公开直播链接，请在官网查看或搜索 @用户名');
    }
    return {'rooms':rooms.values.toList(),'tabs':tabs.values.toList()};
  }

  static Uri? _art(Object? value) {
    if (value is! String || value.length>3072) return null;
    final image=_webUrl(value);
    if (image==null || image.scheme!='https' || image.userInfo.isNotEmpty ||
        image.hasFragment || image.port!=443 || !_images.any((root)=>_atHost(image.host,root))) return null;
    return image;
  }

  // A category drawer can list only subtags. Keep the home page's own
  // channel links alongside them, without merging room snapshots or cursors.
  static AreaLabels _joinTabs(AreaLabels home,AreaLabels drawer) {
    final tabs=<String,({String code,String name,Uri? cover})>{};
    final offered=drawer.keys.map((code)=>DirectoryArea('tiktok',code).key).toSet();
    var extra=256-offered.length;
    for (final source in [home,drawer]) {
      for (final entry in source.entries) {
        final address=DirectoryArea('tiktok',entry.key).key;
        // Keep space for every distinct official drawer tag, including
        // when the landing page has already enumerated a full set of links.
        if (!offered.contains(address) && !tabs.containsKey(address)) {
          if (extra<=0) continue;
          extra--;
        }
        if (tabs.length>=256 && !tabs.containsKey(address)) continue;
        // Keep the official raw tag when the home path had underscores.
        tabs[address]=(code:entry.key,name:entry.value,cover:source.artwork[entry.key]??tabs[address]?.cover);
      }
    }
    return AreaLabels({for (final tab in tabs.values) tab.code:tab.name},
        {for (final tab in tabs.values) if (tab.cover case final image?) tab.code:image});
  }

  static bool _transientDirectoryError(Failure e) =>
      (e.kind==Problem.transport || e.kind==Problem.malformed) &&
      !const {401,403,420,429,451}.contains(e.httpStatus);

  void _forgetDirectory() {
    _homeChannels=null;
    _homeAge..stop()..reset();
    _knownTabs=const {};
    _handoff.clear();
  }

  Future<_TikSnapshot> _readLive(String category,int profile) async {
    if (category.isEmpty) {
      _homeChannels=null;
      _homeAge.stop();
      _homeAge=Stopwatch();
    }
    final Json data;
    try {
      data=await _publicLinks(category);
    } on Failure catch (failure) {
      if (profile==_profileVersion && !_transientDirectoryError(failure) &&
          failure.kind!=Problem.cancelled) _forgetDirectory();
      rethrow;
    }
    if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    if (data.containsKey('site') && data['site']!=id ||
        data.containsKey('category') && data['category']!=category) {
      throw const Failure(Problem.malformed,'网页内容已变化，请刷新');
    }
    final areas = <String,String>{};
    final pictures=<String,Uri>{};
    final aliases=<String,String>{};
    for (final item in _rows(data['tabs']).take(256)) {
      final key = item['code'];
      final name = TikTokLive._text(item['name']);
      if (key is! String || key.length>512 || !_category(key) || key=='lifestyle.lifestyle' ||
          name.isEmpty || name.runes.length>120) continue;
      final original=aliases.putIfAbsent(DirectoryArea(id,key).key,()=>key);
      final prefix = key.startsWith('gaming') ? '游戏' : key.startsWith('action')?'活动':'生活';
      areas[original] ??= name==prefix && !key.contains('.') ? 'TikTok LIVE · '+prefix : prefix+' · '+name;
      if (_art(item['cover']) case final icon?) pictures[original]??=icon;
    }
    final visible = <String,Room>{};
    final known=_knownTabs;
    final address=category.isEmpty?null:DirectoryArea(id,category);
    final label=address==null?'':areas[aliases[address.key]]??known[category]??known.entries
        .where((e)=>DirectoryArea(id,e.key).key==address.key).firstOrNull?.value??'';
    final raw=data['rooms'];
    for (final row in _rows(raw).take(100)) {
      final user = TikTokLive._text(row['username']).toLowerCase();
      if (!TikTokLiveLink.username(user)) continue;
      // A visible /@user/live link is a real directory entry, including
      // in the wall picker, but only a feed record can prove on-air status.
      final linkOnly=!row.containsKey('roomId') && !row.containsKey('status') && !row.containsKey('ownerId');
      final programme=TikTokLiveLink.number(row['roomId']);
      if (!linkOnly && (programme.isEmpty || TikTokLive._status(row['status'])!=2)) continue;
      final owner=TikTokLiveLink.owner(row['ownerId']);
      final prior=visible[user];
      if (prior!=null && (linkOnly || prior.status==Broadcast.live)) continue;
      final name=String.fromCharCodes(TikTokLive._text(row['nickname']).runes.take(120));
      final title=String.fromCharCodes(TikTokLive._text(row['title']).runes.take(512));
      final account=RoomId(id,user);
      visible[user]=Room(account,link:account.publicPage,name:name.isEmpty?'@'+user:name,
          title:title.isEmpty?'TikTok LIVE':title,cover:_art(row['cover']),avatar:_art(row['avatar']),
          userId:owner,broadcastId:programme,
          listingNotice:TikTokLive._restricted(row['restricted']) ||
          TikTokLive._restricted(row['ageRestricted'])?ListingNotice.restricted:null,
          online:Room.count(row['online']),group:label,areaId:category,
          status:linkOnly?Broadcast.unknown:Broadcast.live);
    }
    // Broken room rows must not discard a valid, independent drawer.
    final malformed=raw!=null && (raw is! List || raw.isNotEmpty && visible.isEmpty) ||
        data['invalidLive']==true && visible.isEmpty;
    final noLive=!malformed && data['noLive']==true && visible.isEmpty;
    final drawerFailure=switch(data['drawerStatus']) {
      401=>const Failure(Problem.login,'平台要求登录后查看',httpStatus:401),
      403=>const Failure(Problem.unavailable,'当前网页没有可用的公开内容',httpStatus:403),
      420=>const Failure(Problem.throttled,'请求频繁，请稍后再试',httpStatus:420),
      451=>const Failure(Problem.unavailable,'平台未在当前地区提供此内容',httpStatus:451),
      429=>const Failure(Problem.throttled,'请求频繁，请稍后再试',httpStatus:429),
      _=>null,
    };
    // Opening categories after the home list has finished should expose
    // the same parent links as opening it concurrently. Only retain the
    // three public roots until the next home read, never rooms or subtags.
    if (drawerFailure!=null) _forgetDirectory();
    if (category.isEmpty && drawerFailure==null) {
      final roots=<String,String>{
        for (final entry in areas.entries) if (!entry.key.contains('.')) entry.key:entry.value,
      };
      if (areas.isNotEmpty) _homeAge.start();
      if (roots.isNotEmpty) {
        _homeChannels=AreaLabels(roots,{
          for (final key in roots.keys) if (pictures[key] case final image?) key:image,
        });
      }
    }
    // Keep an unpopulated drawer separate from a confirmed empty feed.
    // Its caller may still have received real tabs on the home snapshot.
    // A page carrying only tabs may populate the category picker. It
    // cannot acknowledge any category's live-room listing.
    if (drawerFailure==null && areas.isNotEmpty && (category.isEmpty || category=='gaming')) {
      final latest=<String,String>{...areas};
      final paths=areas.keys.map((v)=>DirectoryArea(id,v).key).toSet();
      for (final old in _knownTabs.entries) {
        if (latest.length>=256) break;
        if (paths.add(DirectoryArea(id,old.key).key)) latest[old.key]=old.value;
      }
      _knownTabs=Map.unmodifiable(latest);
    }
    return (rooms:List<Room>.unmodifiable(visible.values),tabs:AreaLabels(areas,pictures),noLive:noLive,drawerFailure:drawerFailure,
        drawer:data['drawer']==true && areas.keys.any((code)=>code.contains('.')),malformedRooms:malformed);
  }

  bool _canJoinDrawer(String category) {
    final visit=_handoff[category];
    return _opening[category]?.profile==_profileVersion ||
        visit!=null && visit.current && !visit.drawer && visit.profile==_profileVersion;
  }

  Future<_TikSnapshot> _view(String category,{bool forDrawer=false}) {
    if (category.isNotEmpty && !_category(category)) {
      throw const Failure(Problem.malformed,'无效的 TikTok 直播分区');
    }
    final profile=_profileVersion;
    if (_catalogProfile!=profile) {
      _catalogProfile=profile;
      _opening.clear();
      _forgetDirectory();
    }
    final pending=_opening[category];
    if (pending!=null && pending.profile==profile) return pending.read(forDrawer);
    final prior=_handoff.remove(category);
    if (prior!=null && prior.profile==profile && prior.current &&
        (forDrawer ? !prior.drawer : !prior.rooms)) return prior.read(forDrawer);
    final visit=_TikVisit(profile);
    _opening[category]=visit;
    visit.result=_readLive(category,profile).then((snapshot) {
      // Only these two pages are opened to build the category picker.
      // The unused links can fill a missing image or subcategory, or show
      // visible presenter cards once. The latter remain unknown until the
      // same detail lookup used for a direct directory visit confirms them.
      if ((category.isEmpty || category=='gaming') && snapshot.drawerFailure==null &&
          profile==_profileVersion && identical(_opening[category],visit) &&
          (!visit.drawer && (category.isEmpty || snapshot.drawer) && snapshot.tabs.isNotEmpty ||
           !visit.rooms && !snapshot.malformedRooms && snapshot.rooms.any((room)=>room.listingNotice==null))) {
        visit.age.start();
        _handoff[category]=visit;
      }
      return snapshot;
    }).whenComplete(() {
      if (identical(_opening[category],visit)) _opening.remove(category);
    });
    return visit.read(forDrawer);
  }

}
