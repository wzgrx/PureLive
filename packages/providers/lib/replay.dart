part of 'astra_providers.dart';

class ReplayArchive implements Source, ReplayDirectory {
  ReplayArchive(this.http);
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
  Set<String> get sites => const {'huya', 'douyu', 'bilibili', 'chzzk'};
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async =>
      const [];
  static const _web = {
    'huya': 'www.huya.com',
    'douyu': 'v.douyu.com',
    'bilibili': 'www.bilibili.com',
    'chzzk': 'chzzk.naver.com',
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
    'huya' || 'chzzk' => RegExp(r'^[1-9]\d{0,18}$').hasMatch(v),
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
      if (_valid(site, code)) return _item(site, code);
    }
    return null;
  }

  final _accounts = <RoomId, String>{};
  Future<String> identity(Room room) async {
    final site = room.id.source, slug = room.id.value;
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
          for (final v in _rows(session['video_list'])) {
            if (v['up_id'] != null && _str(v['up_id']) != uid) continue;
            put(
              v['hashId'] ?? v['hash_id'] ?? v['vid'],
              v['title'] ?? v['name'],
              v['cover'] ?? v['video_pic'] ?? v['pic'],
              v['start_time'] ?? v['create_time'] ?? session['start_time'],
              [v['video_duration'], v['duration'], v['video_str_duration']],
            );
          }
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

  @override
  Future<StreamInfo> resolve(Room room) async {
    final parts = room.id.value.split(':');
    if (parts.length != 2 || !_valid(parts.first, parts.last))
      throw const Failure(Problem.malformed, '回放标识有误');
    final site = parts.first, video = parts.last;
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
        final info = await payload(
          site,
          'api.bilibili.com',
          '/x/web-interface/view',
          {'bvid': video},
        );
        if (info['bvid'] != video || _number(info['cid']) == 0)
          throw const Failure(Problem.unavailable, '视频标识已变更');
        final player = await payload(
          site,
          'api.bilibili.com',
          '/x/player/playurl',
          {
            'bvid': video,
            'cid': _str(info['cid']),
            'qn': '80',
            'fnval': '1',
            'platform': 'html5',
          },
        );
        final labels = _rows(player['support_formats']);
        final q = labels
            .where((v) => v['quality'] == player['quality'])
            .firstOrNull?['new_description'];
        final files = _rows(player['durl']);
        if (files.length > 1)
          throw const Failure(Problem.unsupported, '该视频包含多个分段，暂未接入连续播放');
        for (final file in files) {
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
    return StreamInfo(room, out.values);
  }
}
