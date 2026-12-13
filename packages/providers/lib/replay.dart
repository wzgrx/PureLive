part of 'astra_providers.dart';

class ReplayArchive implements Source, ReplayDirectory, VideoDirectory, OnDemandSource {
  ReplayArchive(this.http,{this.publicVideos,this.biliClient,this.lossless,this.audioCache});
  @override final SongCache? audioCache;
  final Transport? biliClient;
  final bool Function()? lossless;
  late final _library=_OnDemand(this);
  @override int get viewerGeneration=>_library.generation;
  @override
  Future<MediaSlice> shelf(MediaSection page,{String argument='',String? cursor}) =>
      _library.browse(page,argument,cursor);
  @override
  Future<List<ExternalSong>> readPlaylist(PlaylistRef playlist,Uri endpoint) =>
      _MusicSources(http,endpoint).playlist(playlist);
  @override
  Future<List<LyricOption>> readLyrics(MusicService source,Uri endpoint,String title,String artist) =>
      _MusicSources(http,endpoint).lyrics(source,title,artist);
  final GuestVideos? publicVideos;
  final _snapshots = <String,_VideoSections>{};
  final _videoRequests = <String,int>{};
  @override
  Future<VideoBatch> videos(String site,String section,{String? cursor,bool refresh=false}) {
    if (refresh) _snapshots.remove(site);
    if (videoSites.containsKey(site)) _videoRequests[site] = (_videoRequests[site]??0)+1;
    return _catalog(site,section,cursor).timeout(const Duration(seconds:32));
  }
  final Transport http;
  @override
  String get id => 'replay';
  @override
  String get title => '直播回放';
  @override
  Set<Capability> get capabilities => const {
    Capability.replay,
    Capability.playback,
  };
  @override
  Set<String> get sites => const {'huya', 'douyu', 'bilibili', 'chzzk','soop'};
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async =>
      const [];
  static const _web = {
    'huya': 'www.huya.com',
    'douyu': 'v.douyu.com',
    'bilibili': 'www.bilibili.com',
    'chzzk': 'chzzk.naver.com',
    'soop':'vod.sooplive.com',
  };
  Map<String, String> headers(String site) => {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36',
    'Referer': 'https://' + _web[site]! + '/',
  };
  Future<String> get(
    String site,
    String host,
    String path, [
    Map<String, String>? args,
  ]) => http.read(
    Uri.https(host, path, args),
    headers: headers(site),
    maxBytes: 8388608,
  );
  Future<Json> payload(
    String site,
    String host,
    String path, [
    Map<String, String>? args,
  ]) async {
    final body = _map(jsonDecode(await get(site, host, path, args)));
    final code = body['code']?.toString();
    if (['-101', '401', '403'].contains(code))
      throw const Failure(Problem.login, '平台要求登录后再查看');
    if (['-412', '-352', '429'].contains(code))
      throw const Failure(Problem.throttled, '请求受限，请稍后再试');
    if (code != null && !['0', '200'].contains(code))
      throw const Failure(Problem.unavailable, '平台未返回回放');
    final info = body['data'] ?? body['content'];
    if (info is! Json) throw const Failure(Problem.malformed, '未识别回放信息');
    return info;
  }

  bool _valid(String site, String v) => switch (site) {
    'bilibili' => RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(v),
    'douyu' => RegExp(r'^[a-zA-Z0-9]{1,64}$').hasMatch(v),
    'huya' || 'chzzk' || 'soop' => RegExp(r'^[1-9]\d{0,18}$').hasMatch(v),
    _ => false,
  };
  Room _item(
    String site,
    String code, {
    String? author,
    String? name,
    Uri? image,
    DateTime? date,
    String length = '',
  }) => Room(
    RoomId(id, site + ':' + code),
    name: author?.isNotEmpty == true ? author! : site,
    title: name?.isNotEmpty == true ? name! : '直播回放',
    cover: image,
    started: date,
    group: length,
    status: Broadcast.replay,
  );
  @override
  Room? recognize(String input) {
    for (final uri in shareLinks(input)) {
      final parts = uri.pathSegments;
      if (parts.length < 2) continue;
      if (const {'www.bilibili.com','m.bilibili.com','bilibili.com'}.contains(uri.host) &&
          parts.length==3 && parts[0]=='bangumi' && parts[1]=='play' &&
          RegExp(r'^ep[1-9]\d{0,19}$').hasMatch(parts[2])) {
        return _item('episode',parts[2].substring(2),name:'影视剧集');
      }
      if (uri.host == 'vod.sooplive.com' && uri.scheme == 'https' && !uri.hasPort &&
          uri.userInfo.isEmpty && (parts.length == 2 && parts.first == 'player' ||
          parts.length == 3 && parts.first == 'PLAYER' && parts[1] == 'STATION') && _valid('soop',parts.last)) {
        return _item('soop',parts.last);
      }
      final site = switch (uri.host) {
        'v.douyu.com' when parts.first == 'show' => 'douyu',
        'chzzk.naver.com' when parts.first == 'video' => 'chzzk',
        'www.bilibili.com' ||
        'bilibili.com' ||
        'm.bilibili.com' when parts.first == 'video' => 'bilibili',
        'www.huya.com' || 'huya.com'
            when parts.first == 'video' &&
                parts[1] == 'play' &&
                parts.length >= 3 =>
          'huya',
        _ => '',
      };
      if (site.isEmpty) continue;
      final code = site == 'huya' ? parts[2].split('.').first : parts[1];
      if (_valid(site, code)) {
        final page = int.tryParse(uri.queryParameters['p'] ?? '') ?? 1;
        return _item(site,site == 'bilibili' && page > 1 && page <= 10000
            ? code + '~p' + page.toString() : code);
      }
    }
    return null;
  }

  Future<FrameIndex?> _frames(String video,String cid,int baseMs) async {
    if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(cid)) return null;
    final result = await payload('bilibili','api.bilibili.com','/x/player/videoshot',
       {'bvid':video,'cid':cid,'index':'1'}).timeout(const Duration(seconds:5));
    final raw = result['image'],seconds = result['index'];
    final cols = _number(result['img_x_len']),rows = _number(result['img_y_len']);
    final w = _number(result['img_x_size']),h = _number(result['img_y_size']);
    if (raw is! List || raw.isEmpty || raw.length > 128 || seconds is! List || seconds.length < 2 ||
        seconds.length > 20001 || seconds.first != 0 || cols < 1 || rows < 1 || w < 1 || h < 1 ||
        w > 1024 || h > 1024 || cols > 128 || rows > 128 || cols*w > 8192 || rows*h > 8192 ||
        cols*w*rows*h > 16777216 || seconds.length-1 > raw.length*cols*rows) return null;
    final images = <Uri>[], clock = <int>[];
    for (final path in raw) {
      final uri = _webUrl(path);
      if (uri == null || !uri.host.endsWith('.hdslb.com') && !uri.host.endsWith('.bilibili.com') ||
          uri.userInfo.isNotEmpty || uri.hasPort) return null;
      images.add(uri.replace(scheme:'https'));
    }
    for (final t in seconds.skip(1)) {
      if (t is! int || t < 0 || t > 604800) return null;
      final position = t*1000 - baseMs;
      if (clock.isNotEmpty && clock.last > position) return null;
      clock.add(position);
    }
    return FrameIndex(images,clock,cols,rows,w,h,headers('bilibili'));
  }

  final _group = <RoomId,List<Room>>{};
  void _cacheParts(List<Room> list) {
    if (list.length < 2 || list.length > 500) return;
    final rows = List<Room>.unmodifiable(list);
    for (final r in rows) { _group[r.id] = rows; }
    while (_group.length > 600) { _group.remove(_group.keys.first); }
  }

  Future<List<Room>> _douyuParts(Room current,String video,String uid) async {
    final cached = _group[current.id];
    if (cached != null) return cached;
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(uid)) return [current];
    final result = await payload('douyu','v.douyu.com','/wgapi/vod/center/getShowReplayList',
        {'vid':video,'up_id':uid}).timeout(const Duration(seconds:7));
    final found = <RoomId,Room>{};
    for (final json in _rows(result['list']).take(500)) {
      final clips = _rows(json['video_list']);
      for (final row in clips.isEmpty ? [json] : clips) {
        final author = _str(row['up_id'] ?? row['upId']);
        final code = _str(row['hashId'] ?? row['hash_id'] ?? row['vid']);
        if (author.isNotEmpty && author != uid || !_valid('douyu',code)) continue;
        final room = _item('douyu',code,author:current.name,
            name:_str(row['title'] ?? row['name']),date:_time(row['start_time'] ?? row['create_time']),
            image:_webUrl(row['cover'] ?? row['video_pic'] ?? row['pic']));
        found[room.id] = room;
      }
      if (found.length > 500) throw const Failure(Problem.malformed,'回放分段数量异常');
    }
    if (!found.containsKey(current.id)) return [current];
    final list = found.values.toList();
    _cacheParts(list);
    return list;
  }

  final _accounts = <RoomId, String>{};
  Future<String> identity(Room room) async {
    final site = room.id.source, slug = room.id.value;
    if (site == 'soop' && RegExp(r'^[a-zA-Z0-9_]{2,32}$').hasMatch(slug)) return slug;
    if (site == 'chzzk' && RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(slug))
      return slug;
    if (_accounts.containsKey(room.id)) return _accounts[room.id]!;
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(slug))
      throw const Failure(Problem.malformed, '请先选择主播');
    String uid = room.userId;
    if (uid.isEmpty) {
      switch (site) {
        case 'bilibili':
          uid = _str(
            (await payload(
              site,
              'api.live.bilibili.com',
              '/room/v1/Room/room_init',
              {'id': slug},
            ))['uid'],
          );
        case 'douyu':
          final body = _map(
            jsonDecode(await get(site, 'www.douyu.com', '/betard/' + slug)),
          );
          uid = _str(_map(body['room'])['up_id']);
        case 'huya':
          final body = _map(
            jsonDecode(
              await get(site, 'mp.huya.com', '/cache.php', {
                'm': 'Live',
                'do': 'profileRoom',
                'roomid': slug,
              }),
            ),
          );
          uid = _str(_map(_map(body['data'])['profileInfo'])['uid']);
      }
    }
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(uid))
      throw const Failure(Problem.unavailable, '未取得主播的回放标识');
    if (_accounts.length >= 100) _accounts.remove(_accounts.keys.first);
    return _accounts[room.id] = uid;
  }

  @override
  Future<List<Room>> archives(Room room, int page) async {
    if (!sites.contains(room.id.source) || page < 1 || page > 10000)
      throw const Failure(Problem.unsupported, '平台暂无回放');
    final uid = await identity(room);
    final site = room.id.source;
    final list = <String, Room>{};
    void put(
      Object? code,
      Object? title,
      Object? image,
      Object? date,
      Object? duration, {
      Object? author,
    }) {
      final value = _str(code);
      if (!_valid(site, value)) return;
      String durationText(Object? raw) {
        final chunks = _str(raw).split(':');
        if (chunks.length > 3) return '';
        int n = 0;
        for (final piece in chunks) {
          final value = double.tryParse(piece);
          if (value == null || !value.isFinite || value < 0 || value > 31536000)
            return '';
          n = n * 60 + value.floor();
        }
        return n > 0
            ? [
                if (n >= 3600) n ~/ 3600,
                n ~/ 60 % 60,
                n % 60,
              ].map((v) => v.toString().padLeft(2, '0')).join(':')
            : '';
      }

      final length =
          (duration is List ? duration : [duration])
              .map(durationText)
              .where((s) => s.isNotEmpty)
              .firstOrNull ??
          '';
      final when = _time(date);
      list[value] = _item(
        site,
        value,
        name: _str(title),
        author: _str(author ?? room.name),
        image: _webUrl(image),
        date: when,
        length: length,
      );
    }

    switch (site) {
      case 'huya':
        final html = await get(site, 'www.huya.com', '/video/u/' + uid, {
          'tabName': 'live',
          'pageIndex': page.toString(),
        });
        final hit = RegExp(r'"userPageLiveRecordVideoRsp"\s*:\s*\{')
            .firstMatch(html);
        if (hit == null) throw const Failure(Problem.unavailable, '虎牙回放列表加载失败');
        final raw = html
            .substring(hit.end - 1)
            .replaceAll(
              RegExp(
                r'("(?:_proto|_write|_read)"\s*:\s*)function\s*\([^)]{0,128}\)\s*\{[^{}]{0,1024}\}',
              ),
              '"_meta":null',
            );
        final envelope = _map(_jsonAt(raw, 0));
        if (_map(envelope['respHeader'])['code'] != 0)
          throw const Failure(Problem.unavailable, '虎牙未提供回放内容');
        final entries = _map(envelope['videoDataList'])['value'];
        if (entries is! List)
          throw const Failure(Problem.malformed, '回放列表结构变化');
        for (final e in _rows(entries)) {
          final v = _map(e['videoData']),
              creator = _map(v['userInfo']),
              cover = _map(v['covers']);
          if (creator['uid'] != null && _str(creator['uid']) != uid) continue;
          put(
            v['vid'],
            v['videoTitle'],
            cover['cover320'] ?? cover['cover'],
            e['date'],
            v['duration'],
            author: creator['userNick'],
          );
        }
      case 'douyu':
        final content = await payload(
          site,
          'v.douyu.com',
          '/wgapi/vod/center/authorShowVideoList',
          {'up_id': uid, 'page': page.toString(), 'limit': '10'},
        );
        if (content['list'] is! List)
          throw const Failure(Problem.malformed, '斗鱼回放列表结构变化');
        for (final session in _rows(content['list'])) {
          final batch = <Room>[];
          for (final v in _rows(session['video_list'])) {
            if (v['up_id'] != null && _str(v['up_id']) != uid) continue;
            put(
              v['hashId'] ?? v['hash_id'] ?? v['vid'],
              v['title'] ?? v['name'],
              v['cover'] ?? v['video_pic'] ?? v['pic'],
              v['start_time'] ?? v['create_time'] ?? session['start_time'],
              [v['video_duration'], v['duration'], v['video_str_duration']],
            );
            final added = list[_str(v['hashId'] ?? v['hash_id'] ?? v['vid'])];
            if (added != null && !batch.any((r) => r.id == added.id)) batch.add(added);
          }
          _cacheParts(batch);
        }
      case 'bilibili':
        final content = await payload(
          site,
          'api.bilibili.com',
          '/x/polymer/web-space/seasons_series_list',
          {'mid': uid, 'page_num': '1', 'page_size': '20'},
        );
        final collections = _map(content['items_lists']);
        final sets = <Future<Json>>[];
        for (final kind in ['seasons', 'series']) {
          final season = kind == 'seasons';
          for (final row in _rows(collections[kind + '_list'])) {
            final meta = _map(row['meta']);
            if (_str(meta['mid']) != uid ||
                !RegExp('直播回放|录播|直播录像|直播存档|直播回顾').hasMatch(_str(meta['name'])))
              continue;
            if (sets.length >= 6) continue;
            sets.add(
              payload(
                site,
                'api.bilibili.com',
                season
                    ? '/x/polymer/web-space/seasons_archives_list'
                    : '/x/series/archives',
                season
                    ? {
                        'mid': uid,
                        'season_id': _str(meta['season_id']),
                        'sort_reverse': 'false',
                        'page_num': page.toString(),
                        'page_size': '20',
                      }
                    : {
                        'mid': uid,
                        'series_id': _str(meta['series_id']),
                        'only_normal': 'true',
                        'sort': 'desc',
                        'pn': page.toString(),
                        'ps': '20',
                      },
              ),
            );
          }
        }
        for (final pack in await Future.wait(sets)) {
          for (final row in _rows(pack['archives']))
            put(
              row['bvid'],
              row['title'],
              row['pic'],
              row['pubdate'],
              row['duration'],
            );
        }
      case 'soop':
        final response = _map(jsonDecode(await get(site,'chapi.sooplive.com','/api/' + uid + '/vods/review',{
          'page':page.toString(),'per_page':'20','orderby':'reg_date',
        })));
        final meta = _map(response['meta']);
        final entries = _rows(response['data']);
        if (_number(meta['current_page']) != page || response['data'] is! List || entries.length > 100) {
          throw const Failure(Problem.malformed,'SOOP 回放目录格式有变化');
        }
        for (final row in entries) {
          final media = _map(row['ucc']);
          if (_str(row['user_id']) != uid || media.isEmpty || _str(row['title_name']).isEmpty) continue;
          put(row['title_no'],row['title_name'],media['thumb'],row['reg_date'],
            _number(media['total_file_duration']) ~/ 1000,author:row['user_nick']);
        }
      case 'chzzk':
        final info = await payload(
          site,
          'api.chzzk.naver.com',
          '/service/v1/channels/' + uid + '/videos',
          {
            'size': '20',
            'page': (page - 1).toString(),
            'videoType': 'REPLAY',
            'sortType': 'LATEST',
          },
        );
        for (final v in _rows(info['data'])) {
          if (v['adult'] != false ||
              v['paidProductId'] != null ||
              v['blindType'] != null ||
              v['videoType'] != 'REPLAY' ||
              _map(v['channel'])['channelId'] != uid)
            continue;
          put(
            v['videoNo'],
            v['videoTitle'],
            v['thumbnailImageUrl'],
            v['publishDateAt'],
            v['duration'],
          );
        }
    }
    return list.values.toList();
  }

  Future<StreamInfo> _soopRecording(Room room,String identifier) async {
    final match = RegExp(r'^([1-9]\d{0,18})(?:~f([1-9]\d{0,5}))?$').firstMatch(identifier);
    if (match == null) throw const Failure(Problem.malformed,'无效的 SOOP 回放编号');
    final key = match[1]!,part = int.tryParse(match[2] ?? '');
    final request = {...headers('soop'),'Referer':'https://vod.sooplive.com/player/' + key};
    final reply = _map(jsonDecode(await http.read(Uri.https('api.m.sooplive.com','/station/video/a/view'),
      form:{'nTitleNo':key,'nApiLevel':'10'},headers:request)));
    final data = _map(reply['data']);
    if (_number(data['code']) == -6221 || _number(data['code']) == -6205) {
      throw const Failure(Problem.unavailable,'该回放已移除或非公开');
    }
    bool restricted(Object? value) => value == true || value == 1 || value == 'Y' || value == '1';
    if (restricted(data['is_paid']) || restricted(data['is_ppv']) || data['adult_status'] == 'notLogin') {
      throw const Failure(Problem.login,'该回放需通过平台验证');
    }
    final files = _rows(data['files']);
    if (_number(reply['result']) != 1 || _str(data['title_no']) != key || files.length > 500) {
      throw const Failure(Problem.malformed,'SOOP 回放信息不匹配');
    }
    final parts = <int,List<Line>>{};
    for (final file in files) {
      final order = _number(file['file_order']);
      if (order < 1 || order > 100000 || parts.containsKey(order) || restricted(file['hide'])) continue;
      final urls = <Uri,Line>{};
      void include(Object? raw,String label) {
        final url = _webUrl(raw);
        if (url == null || url.scheme != 'https' || url.hasPort || url.userInfo.isNotEmpty ||
            !const ['sooplive.com','sooplive.co.kr','afreecatv.com'].any((d) => url.host == d || url.host.endsWith('.' + d))) return;
        urls[url] = Line(url,quality:label,headers:request);
      }
      for (final q in _rows(file['quality_info']).take(32)) {
        final label = _str(q['label']);
        if (label.isNotEmpty && label.length <= 64) include(q['file'],label);
      }
      if (urls.isEmpty) include(file['file'],'原画');
      if (urls.isNotEmpty) parts[order] = urls.values.toList();
    }
    if (parts.isEmpty || part != null && !parts.containsKey(part)) {
      throw const Failure(Problem.unavailable,'SOOP 暂无此分段的公开播放地址');
    }
    final order = parts.keys.toList()..sort();
    final choices = [
      for (final n in order) _item('soop',key + '~f' + n.toString(),
        author:_str(data['writer_nick']),image:room.cover,date:room.started,
        name:_str(data['title']) + (order.length > 1 ? ' · 第 ' + n.toString() + ' 段' : '')),
    ];
    final selected = part ?? order.first;
    return StreamInfo(choices[order.indexOf(selected)],parts[selected]!,
      episodes:choices.length > 1 ? () async => choices : null);
  }

  @override
  Future<StreamInfo> resolve(Room room) async {
    final parts = room.id.value.split(':');
    if (parts.length==2 && parts.first=='episode') return _library.episode(room,parts.last);
    if (parts.length==2 && parts.first=='music') return _library.music(room);
    if (parts.length==2 && const {'tiktok','instagram','xiaohongshu','douyin','kuaishou','kwai','youtube'}.contains(parts.first)) {
      return _watchVideo(room,parts.first,parts.last);
    }
    final match = RegExp(r'^([A-Za-z0-9]+)(?:~p([1-9]\d{0,4}))?(?:~s([1-9]\d{0,3}))?$').firstMatch(parts.last);
    if (parts.length == 2 && parts.first == 'soop') return _soopRecording(room,parts.last);
    if (parts.length != 2 || match == null || !_valid(parts.first,match[1]!) ||
        parts.first != 'bilibili' && match[0] != match[1]) {
      throw const Failure(Problem.malformed,'回放标识有误');
    }
    final site = parts.first, video = match[1]!;
    final pageNo = int.parse(match[2] ?? '1'),segmentNo = int.parse(match[3] ?? '1');
    Future<List<Room>> Function()? episodes;
    Future<FrameIndex?> Function()? preview;
    Future<String?> Function()? lyrics;
    final out = <Uri, Line>{};
    void add(Object? raw, Object? label) {
      var uri = _webUrl(raw);
      if (uri == null) return;
      if (uri.scheme == 'http' && !uri.hasPort)
        uri = uri.replace(scheme: 'https');
      final quality = _str(label);
      out[uri] = Line(
        uri,
        quality: quality.isEmpty ? '自动' : quality,
        headers: headers(site),
        label: uri.path.endsWith('.m3u8') ? 'hls' : '',
      );
    }

    switch (site) {
      case 'huya':
        final raw = await payload(
          site,
          'liveapi.huya.com',
          '/moment/getMomentContent',
          {'videoId': video},
        );
        final v = _map(_map(raw['moment'])['videoInfo']);
        final defs = _rows(
          v['definitions'],
        )..sort((a, b) => _number(b['height']).compareTo(_number(a['height'])));
        for (final d in defs) {
          final url = _webUrl(d['m3u8']) ?? _webUrl(d['url']);
          if (url != null &&
              (url.path.endsWith('.mp4') || url.path.endsWith('.m3u8')))
            add(url, d['defName'] ?? d['definition']);
        }
      case 'bilibili':
        final revision=viewerGeneration;
        final info=await _library.detail(video);
        if (info['bvid'] != video || _number(info['cid']) == 0)
          throw const Failure(Problem.unavailable, '视频标识已变更');
        final pages = _rows(info['pages']);
        final page = pages.where((v) => _number(v['page']) == pageNo).firstOrNull;
        if (page == null && (pageNo != 1 || pages.isNotEmpty)) {
          throw const Failure(Problem.unavailable,'该分集已下架或编号已变更');
        }
        final player=_map(await _library.response(
          '/x/player/playurl',
          {
            'bvid': video,
            'cid': _str(page?['cid'] ?? info['cid']),
            'qn': '80',
            'fnval': '1',
            'platform': 'html5',
          },
        ));
        if (revision!=viewerGeneration) throw const Failure(Problem.cancelled,'账号已更换，请重试');
        final labels = _rows(player['support_formats']);
        final q = labels
            .where((v) => v['quality'] == player['quality'])
            .firstOrNull?['new_description'];
        final files = _rows(player['durl']);
        if (segmentNo > files.length || pages.length > 10000 || files.length > 1000) {
          throw const Failure(Problem.unavailable,'未找到对应视频分段');
        }
        final cid = _str(page?['cid'] ?? info['cid']);
        if (segmentNo==1) lyrics=()=>_library.lyrics(video,cid,revision);
        final earlier = files.take(segmentNo-1).map((v) => _number(v['length'])).toList();
        if (earlier.every((ms) => ms > 0 && ms < 604800000)) {
          final start = earlier.fold<int>(0,(a,b) => a+b);
          preview = () => _frames(video,cid,start);
        }
        final series = <Room>[];
        for (final row in pages.isEmpty ? <Json>[{'page':1,'part':room.title}] : pages) {
          final number = int.tryParse(_str(row['page'])) ?? 0;
          if (number <= 0 || number > 10000) continue;
          final segments = number == pageNo ? files.length : 1;
          for (int i = 1;i <= segments;i++) {
            final suffix = (number == 1 ? '' : '~p' + number.toString()) + (i == 1 ? '' : '~s' + i.toString());
            final clip = _item('bilibili',video + suffix,name:_str(row['part'] ?? info['title']) +
                (segments > 1 ? ' · 第 ' + i.toString() + ' 段' : ''),
                author:room.name,image:room.cover,date:room.started);
            series.add(clip);
          }
        }
        if (series.length > 1) episodes = () async => series;
        for (final file in [files[segmentNo-1]]) {
          add(file['url'], q);
          final alternatives = file['backup_url'];
          if (alternatives is List)
            for (final candidate in alternatives) add(candidate, q);
        }
      case 'chzzk':
        final info = await payload(
          site,
          'api.chzzk.naver.com',
          '/service/v3/videos/' + video,
        );
        if (info['videoNo'].toString() != video ||
            info['exposure'] != true ||
            info['adult'] != false ||
            info['paidProductId'] != null ||
            info['blindType'] != null)
          throw const Failure(Problem.login, '该回放暂不可公开播放');
        final raw = info['liveRewindPlaybackJson'];
        if (raw is String && raw.startsWith('{')) {
          for (final item in _rows(_map(jsonDecode(raw))['media'])) {
            if (item['mediaId'] == 'HLS') add(item['path'], '自动');
          }
        }
        if (out.isEmpty &&
            info['vodStatus'] == 'ABR_HLS' &&
            info['videoId'] is String &&
            info['inKey'] is String) {
          final vod = _str(info['videoId']);
          if (RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(vod)) {
            final manifest = _map(
              jsonDecode(
                await get(
                  site,
                  'apis.naver.com',
                  '/neonplayer/vodplay/v1/playback/' + vod,
                  {
                    'key': _str(info['inKey']),
                    'env': 'real',
                    'lc': 'en_US',
                    'cpl': 'en_US',
                  },
                ),
              ),
            );
            bool direct(Json data) {
              final protection = data['contentProtection'];
              return (protection == null ||
                      protection is List && protection.isEmpty) &&
                  [
                    'segmentBase',
                    'segmentList',
                    'segmentTemplate',
                  ].every((key) => data[key] == null);
            }

            final period = _rows(manifest['period']).singleOrNull;
            if (_str(manifest['type']).toLowerCase() == 'static' &&
                period != null &&
                direct(period)) {
              for (final track in _rows(period['adaptationSet']).take(16)) {
                if (!direct(track)) continue;
                for (final v in _rows(track['representation']).take(24)) {
                  if (!direct(v) ||
                      (v['mimeType'] ?? track['mimeType']) != 'video/mp4')
                    continue;
                  final codecs = _str(v['codecs'] ?? track['codecs']);
                  if (!codecs.contains('avc1.') || !codecs.contains('mp4a.'))
                    continue;
                  final height = _number(v['height'] ?? track['height']);
                  if (height < 100 || height > 4320) continue;
                  for (final source in _rows(v['baseURL']).take(8)) {
                    final url = _webUrl(source['value']);
                    if (url != null &&
                        url.scheme == 'https' &&
                        !url.hasPort &&
                        url.path.toLowerCase().endsWith('.mp4')) {
                      add(url, height.toString() + 'P');
                      break;
                    }
                  }
                }
              }
            }
            for (final v in _rows(_map(manifest['videos'])['list'])) {
              if (v['source'] is String)
                add(v['source'], _map(v['encodingOption'])['name']);
            }
          }
        }
      case 'douyu':
        final body = await get(site, 'v.douyu.com', '/show/' + video);
        final dataAt = body.indexOf(r'window.$DATA');
        if (dataAt < 0) throw const Failure(Problem.unavailable, '未取得回放详情');
        final field = RegExp(r'\bROOM\s*:\s*\{')
            .firstMatch(body.substring(dataAt));
        if (field == null || field.start > 1024)
          throw const Failure(Problem.malformed, '缺少视频元数据');
        final data = _map(_jsonAt(body, dataAt + field.end - 1));
        if (data['vid'] != video ||
            !RegExp(r'^\d{1,20}$').hasMatch(_str(data['point_id'])))
          throw const Failure(Problem.unavailable, '视频编号与页面不符');
        final author = _str(data['up_id'] ?? data['upId']);
        episodes = () => _douyuParts(room,video,author);
        final form = _vodForm(body, _str(data['point_id']), video);
        final reply = _map(
          jsonDecode(
            await http.read(
              Uri.https(
                'v.douyu.com',
                '/wgapi/vodnc/front/stream/getStreamUrlWeb',
              ),
              form: form,
              headers: headers(site),
            ),
          ),
        );
        final levels =
            _map(_map(reply['data'])['thumb_video']).values
                .whereType<Json>()
                .toList()
              ..sort(
                (a, b) => _number(b['level']).compareTo(_number(a['level'])),
              );
        for (final entry in levels) {
          if (_number(entry['has_pms']) == 1 || _number(entry['now_free']) == 1)
            add(entry['url'], entry['name']);
        }
    }
    if (out.isEmpty) throw const Failure(Problem.unavailable, '平台暂未提供可播放的公开回放');
    return StreamInfo(room,out.values,episodes:episodes,previewFrames:preview,lyrics:lyrics);
  }
}
