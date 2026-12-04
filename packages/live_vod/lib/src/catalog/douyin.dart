import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';

/// The anonymous official selected-video page, with its actual UI categories.
/// Category selection uses the page's own tabs rather than invented API ids.
final class DouyinVideoCatalog
    implements VideoCatalogSource, PublicVideoSource, LiveDirectoryNotice, RefreshableVideoCatalogSource {
  /// No account state or copied signature implementation is accepted.
  new({required this.guest, this.http, DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Application-owned, isolated website operation.
  final PublicGuestOperation guest;

  /// Anonymous official public detail transport; never reads account cookies.
  final LiveHttp? http;
  final DateTime Function() _now;
  List<VideoCatalogCategory> _categories = const [];
  String? _lastCategory;
  int _cacheEpoch = 0;
  final Map<String, ({DateTime at, List<CatalogVideo> items})> _snapshots = {};
  final Map<String, ({DateTime at, PublicVideoPart part})> _readyParts = {};

  /// A manual reload retires discovery snapshots, never current playback.
  @override
  void invalidate() {
    _cacheEpoch++;
    _snapshots.clear();
    _readyParts.clear();
  }

  @override
  String get site => SiteIds.douyin;

  @override
  String get directoryNoticeKey => 'video_catalog_snapshot_scope';
  void _checkEpoch(int epoch, CancelToken? cancel) {
    if (epoch != _cacheEpoch || (cancel?.isCancelled ?? false)) {
      throw TransportFailure(site, TransportReason.cancelled);
    }
  }

  bool _fresh(DateTime at) {
    final age = _now().difference(at);
    return !age.isNegative && age < const Duration(minutes: 2);
  }

  Future<Map<String, Object?>> _visit({String? categoryId, String? videoId, CancelToken? cancel}) async {
    if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
    final value = await guest(
      site: site,
      page: Uri.https('www.douyin.com', videoId == null ? '/jingxuan' : '/video/$videoId'),
      capture: _capture,
      script: _snapshot.replaceFirst(
        '__PURELIVE_OPTIONS__',
        jsonEncode({'categoryId': ?categoryId, 'videoId': ?videoId}),
      ),
      cancel: cancel,
    );
    if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
    if (value is! Map || value['payload'] is! Map) throw ApiChanged(site, 'Official video page did not initialize');
    final payload = Map<String, Object?>.from(value['payload'] as Map);
    if (payload['kind'] == 'refused') throw RiskControl(site, detail: 'Official visitor video request refused');
    if (!const {'catalog', 'detail'}.contains(payload['kind'])) {
      throw ApiChanged(site, 'Official video data unavailable');
    }
    return payload;
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    final epoch = _cacheEpoch;
    final payload = await _visit(categoryId: _lastCategory, cancel: cancel);
    if (_lastCategory != null && payload['selected'] != _lastCategory) {
      throw ApiChanged(site, 'Selected category changed');
    }
    _checkEpoch(epoch, cancel);
    _remember(payload, replace: true);
    return _categories;
  }

  void _remember(Map<String, Object?> payload, {bool replace = false}) {
    final raw = payload['categories'];
    if (raw is! List || raw.isEmpty || raw.length > 40) throw ApiChanged(site, 'Official category metadata missing');
    final categories = <VideoCatalogCategory>[];
    final ids = <String>{};
    for (final row in raw) {
      if (row is! Map) throw ApiChanged(site, 'Invalid category metadata');
      final id = jsonString(row['id']) ?? '';
      final name = jsonString(row['name'])?.trim() ?? '';
      if (id.isEmpty || id.length > 128 || name.isEmpty || name.runes.length > 64 || !ids.add(id)) {
        throw ApiChanged(site, 'Invalid category identity');
      }
      categories.add(VideoCatalogCategory(site: site, id: id, name: name));
    }
    final selected = jsonString(payload['selected']);
    if (selected == null || !ids.contains(selected)) throw ApiChanged(site, 'Selected category changed');
    final rows = payload['items'];
    if (rows is! List || rows.length > 40) throw ApiChanged(site, 'Official video page shape');
    final items = <CatalogVideo>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final video = metadata(Map<String, Object?>.from(row));
      if (video == null || !seen.add(video.id)) continue;
      items.add(
        CatalogVideo(
          site: site,
          id: video.id,
          title: video.title,
          video: video,
          cover: video.cover,
          author: video.author,
          duration: video.duration,
          publishedAt: video.publishedAt,
        ),
      );
    }
    if (items.isEmpty) throw ApiChanged(site, 'No verified videos in the selected page');
    String? readyId;
    PublicVideoPart? readyPart;
    final ready = payload['readyDetail'];
    if (ready is Map) {
      final map = Map<String, Object?>.from(ready);
      final video = metadata(map);
      if (video != null && seen.contains(video.id)) {
        readyId = video.id;
        readyPart = parsePart(map, video);
      }
    }
    // Publish a complete validated generation. A failed refresh cannot erase
    // the last good category snapshot or its one-use media preparation.
    if (replace) {
      _snapshots.clear();
      _readyParts.clear();
    }
    _categories = List.unmodifiable(categories);
    _snapshots[selected] = (at: _now(), items: List.unmodifiable(items));
    while (_snapshots.length > 24) {
      _snapshots.remove(_snapshots.keys.first);
    }
    if (readyId != null && readyPart != null) {
      _readyParts[readyId] = (at: _now(), part: readyPart);
      while (_readyParts.length > 32) {
        _readyParts.remove(_readyParts.keys.first);
      }
    }
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    final epoch = _cacheEpoch;
    if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
    if (category.site != site || page < 1 || !_categories.any((c) => c.key == category.key)) {
      throw const FormatException('Invalid selected video category');
    }
    // This is one actual website snapshot, not a fabricated continuation.
    if (page != 1) return const VideoCatalogPage([], hasMore: false);
    final existing = _snapshots[category.id];
    if (existing == null || !_fresh(existing.at)) {
      final payload = await _visit(categoryId: category.id, cancel: cancel);
      if (payload['selected'] != category.id) throw ApiChanged(site, 'Selected category changed');
      _checkEpoch(epoch, cancel);
      _remember(payload);
    }
    _checkEpoch(epoch, cancel);
    _lastCategory = category.id;
    return VideoCatalogPage(_snapshots[category.id]!.items, hasMore: false);
  }

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
    if (video.site != site || !_id.hasMatch(video.id)) throw const FormatException('Invalid selected video');
    final ready = _readyParts.remove(video.id);
    if (ready != null && _fresh(ready.at)) return [ready.part];
    final transport = http;
    if (transport != null) {
      final response = await transport.send(
        LiveRequest(
          site: site,
          url: Uri.https('api5-normal-c-hl.amemv.com', '/aweme/v1/feed/', {'aweme_id': video.id, 'aid': '1128'}),
          headers: const {'user-agent': _mobileAgent, 'accept': 'application/json'},
          timeout: const Duration(seconds: 10),
          cancel: cancel,
        ),
      );
      if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
      if ({403, 429}.contains(response.status)) throw RiskControl(site, detail: 'Public video detail refused');
      if (!response.isSuccess) throw NetworkFailure(site, 'Public video detail HTTP ${response.status}');
      if (response.bytes.length > 4194304) throw ApiChanged(site, 'Public video detail bounds');
      return [parseMobileDetail(response.text, video)];
    }
    final payload = await _visit(videoId: video.id, cancel: cancel);
    final item = payload['item'];
    if (item is! Map) throw ApiChanged(site, 'Official selected video detail missing');
    return [parsePart(Map<String, Object?>.from(item), video)];
  }

  /// The public feed/detail endpoint can return other recommendations too.
  /// Only the exact selected public id is eligible for playback.
  static PublicVideoPart parseMobileDetail(String body, PublicWebVideo selected) {
    if (body.length > 4194304 || selected.site != SiteIds.douyin || !_id.hasMatch(selected.id)) {
      throw const ApiChanged('douyin', 'Invalid public detail input');
    }
    final root = jsonDecode(body);
    if (root is! Map || jsonInt(root['status_code']) != 0 || root['aweme_list'] is! List) {
      throw const ApiChanged('douyin', 'Public video detail unavailable');
    }
    final rows = root['aweme_list'] as List;
    if (rows.length > 50) throw const ApiChanged('douyin', 'Public detail row bounds');
    final row = rows
        .whereType<Map<Object?, Object?>>()
        .where((v) => jsonString(v['aweme_id']) == selected.id)
        .firstOrNull;
    if (row == null) throw const NotFound('douyin', 'Selected video not returned');
    final video = row['video'];
    if (video is! Map) throw const StreamUnavailable('douyin', 'Selected item is not a playable video');
    final qualities = <Map<String, Object?>>[];
    final variants = video['bit_rate'];
    for (final raw in variants is List ? variants.take(24) : const <Object?>[]) {
      if (raw is! Map || raw['play_addr'] is! Map) continue;
      final addr = raw['play_addr'] as Map;
      final list = addr['url_list'];
      if (list is! List) continue;
      final permitted = _permittedUrls(list);
      if (permitted.isEmpty) continue;
      final flag = jsonInt(raw['is_h265'] ?? raw['is_bytevc1']);
      final codec = flag == 1
          ? 'hevc'
          : flag == 0
          ? 'h264'
          : '';
      final width = jsonInt(addr['width'] ?? video['width']) ?? 0;
      final height = jsonInt(addr['height'] ?? video['height']) ?? 0;
      final rate = jsonInt(raw['bit_rate']) ?? 0;
      final gear = jsonString(raw['gear_name']) ?? '';
      qualities.add({
        'id': '$gear:$rate:$codec:${width}x$height',
        'width': width,
        'height': height,
        'bitrate': rate,
        'codec': codec,
        'urls': permitted,
      });
    }
    if (qualities.isEmpty) {
      final h264 = video['play_addr_h264'];
      final h264Urls = h264 is Map ? _permittedUrls(h264['url_list']) : <String>[];
      final generic = video['play_addr'];
      final list = h264Urls.isNotEmpty
          ? h264Urls
          : generic is Map
          ? _permittedUrls(generic['url_list'])
          : <String>[];
      if (list.isNotEmpty) {
        qualities.add({
          'id': 'default',
          'height': video['height'],
          'width': video['width'],
          'codec': h264Urls.isNotEmpty ? 'h264' : '',
          'urls': list,
        });
      }
    }
    qualities.sort((a, b) {
      final pixels =
          (jsonInt(b['height']) ?? 0) * (jsonInt(b['width']) ?? 0) -
          (jsonInt(a['height']) ?? 0) * (jsonInt(a['width']) ?? 0);
      if (pixels != 0) return pixels;
      if (a['codec'] != b['codec']) {
        return a['codec'] == 'h264'
            ? -1
            : b['codec'] == 'h264'
            ? 1
            : 0;
      }
      return (jsonInt(b['bitrate']) ?? 0) - (jsonInt(a['bitrate']) ?? 0);
    });
    final result = parsePart({
      'id': selected.id,
      'title': row['desc'] ?? selected.title,
      'durationMs': video['duration'],
      'qualities': qualities,
      'userAgent': _mobileAgent,
    }, selected);
    return result;
  }

  /// Metadata projection uses string ids, not lossy JavaScript integers.
  static PublicWebVideo? metadata(Map<String, Object?> row) {
    final id = jsonString(row['id']) ?? '';
    if (!_id.hasMatch(id)) return null;
    final title = jsonString(row['title'])?.trim() ?? '';
    final duration = jsonInt(row['durationMs']);
    final published = jsonInt(row['publishedSeconds']);
    return PublicWebVideo(
      site: 'douyin',
      id: id,
      title: title.isEmpty ? '抖音视频' : title,
      cover: normalizeImageUrl(row['cover']),
      author: jsonString(row['author']) ?? '',
      authorId: jsonString(row['authorId']) ?? '',
      duration: duration != null && duration > 0 && duration < 604800000
          ? Duration(milliseconds: duration)
          : Duration.zero,
      publishedAt: published != null && published > 0 && published < 253402300800
          ? DateTime.fromMillisecondsSinceEpoch(published * 1000, isUtc: true)
          : null,
    );
  }

  /// Only the requested current video and actual offered codec/URL variants.
  static PublicVideoPart parsePart(Map<String, Object?> row, PublicWebVideo selected) {
    if (row['id'] != selected.id) throw const ApiChanged('douyin', 'Selected video identity mismatch');
    final rows = row['qualities'];
    if (rows is! List || rows.length > 24) throw const StreamUnavailable('douyin', 'Video rendition data missing');
    final qualities = <PublicVideoQuality>[];
    final seen = <String>{};
    for (final value in rows) {
      if (value is! Map || value['urls'] is! List) continue;
      final id = jsonString(value['id']) ?? '';
      if (id.isEmpty || id.length > 256 || !seen.add(id)) continue;
      final urls = <String>[];
      for (final raw in (value['urls'] as List).take(3)) {
        if (raw is! String || raw.length > 4096 || raw != raw.trim()) continue;
        final uri = jsonUrl(raw);
        if (uri != null && uri.userInfo.isEmpty && !urls.contains(raw)) urls.add(raw);
      }
      if (urls.isEmpty) continue;
      final height = jsonInt(value['height']);
      final codec = const {'h264', 'hevc'}.contains(value['codec']) ? value['codec'] as String : null;
      final label = height != null && height > 0 && height <= 16384 ? '${height}P' : '默认';
      qualities.add(
        PublicVideoQuality(
          id: id,
          label:
              '$label${codec == null
                  ? ''
                  : codec == 'h264'
                  ? ' · AVC'
                  : ' · HEVC'}',
          url: urls.first,
          backups: List.unmodifiable(urls.skip(1)),
          codec: codec,
          format: Uri.parse(urls.first).path.toLowerCase().endsWith('.m3u8') ? StreamFormat.hls : StreamFormat.other,
          headers: {
            'referer': 'https://www.douyin.com/video/${selected.id}',
            'user-agent': jsonString(row['userAgent']) ?? HuyaApi.desktopUserAgent,
          },
        ),
      );
    }
    if (qualities.isEmpty) throw const StreamUnavailable('douyin', 'No permitted video rendition');
    final current = metadata(row)!;
    return PublicVideoPart(
      id: '${selected.id}:1',
      title: current.title,
      duration: current.duration,
      qualities: List.unmodifiable(qualities),
    );
  }
}

List<String> _permittedUrls(Object? value) {
  if (value is! List) return const [];
  return value
      .whereType<String>()
      .where((url) {
        final parsed = jsonUrl(url);
        return url == url.trim() && url.length <= 4096 && parsed != null && parsed.userInfo.isEmpty;
      })
      .take(3)
      .toList();
}

const _mobileAgent =
    'com.ss.android.ugc.aweme/290101 (Linux; U; Android 10; zh_CN; Pixel 4; '
    'Build/QQ3A.200805.001; Cronet/TTNetVersion:5f9037be 2023-01-13 QuicVersion:4668bb42 2022-11-21)';
final _id = RegExp(r'^[0-9]{10,20}$');

const _capture = r'''
(function () {
  if (window.__pureliveDyCatalog) return;
  const state = window.__pureliveDyCatalog = { videos: new Map(), responses: 0, refused: false };
  const text = (v, limit) => typeof v === 'string' ? Array.from(v).slice(0, limit).join('') : '';
  const urls = v => Array.isArray(v) ? Array.from(new Set(v.filter(x => typeof x === 'string' &&
    x.length <= 4096 && (x.startsWith('https://') || x.startsWith('http://'))))).slice(0, 3) : [];
  // The official card model uses strings; detail responses use URL objects.
  // Keep media renditions untouched and adopt only bounded public image URLs.
  function coverUrl(value) {
    const candidates = typeof value === 'string' ? [value] :
      [...(Array.isArray(value?.url_list) ? value.url_list.slice(0, 8) : []),
       ...(Array.isArray(value?.urlList) ? value.urlList.slice(0, 8) : [])];
    for (const raw of candidates) {
      if (typeof raw !== 'string' || !raw || raw.length > 4096 || raw !== raw.trim() ||
          /[\u0000-\u0020\u007f\\]/.test(raw)) continue;
      const candidate = raw.startsWith('//') ? 'https:' + raw : raw;
      if (!/^https?:\/\/[^/\\?#]+(?:[/?#]|$)/i.test(candidate)) continue;
      try {
        const url = new URL(candidate);
        if (['https:', 'http:'].includes(url.protocol) && !url.username && !url.password) return candidate;
      } catch (_) {}
    }
    return '';
  }
  state.coverUrl = coverUrl;
  function project(v) {
    if (!v || typeof v !== 'object' || !v.video || v.is_ads === true || v.is_ads === 1) return null;
    const rawId = v.aweme_id ?? v.awemeId;
    let id = typeof rawId === 'string' ? rawId : Number.isSafeInteger(rawId) ? String(rawId) : '';
    if (!/^[0-9]{10,20}$/.test(id)) {
      try {
        const share = new URL(v.share_url);
        if (['www.douyin.com', 'www.iesdouyin.com', 'www-hj.douyin.com'].includes(share.host)) {
          const parts = share.pathname.split('/'); const at = parts.indexOf('video'); id = at >= 0 ? parts[at + 1] || '' : '';
        }
      } catch (_) {}
    }
    if (!/^[0-9]{10,20}$/.test(id)) return null;
    const video = v.video, qualities = [], seen = new Set();
    for (const b of (Array.isArray((video.bit_rate || video.bitRate)) ? (video.bit_rate || video.bitRate) : []).slice(0, 24)) {
      const address = b.play_addr || b.playAddr, list = urls(address?.url_list || address?.urlList);
      if (!list.length) continue;
      const codec = (b.is_h265 ?? b.isH265) === 1 || (b.is_h265 ?? b.isH265) === true ? 'hevc' : (b.is_h265 ?? b.isH265) === 0 || (b.is_h265 ?? b.isH265) === false ? 'h264' : '';
      const width = Number(address.width || video.width || 0), height = Number(address.height || video.height || 0);
      const rate = Number(b.bit_rate || b.bitRate || 0), gear = text(b.gear_name || b.gearName, 80);
      const key = [gear, rate, codec, width, height].join(':');
      if (seen.has(key)) continue;
      seen.add(key); qualities.push({ id: key, width, height, bitrate: rate, codec, urls: list });
    }
    if (!qualities.length) {
      const list = urls((video.play_addr_h264 || video.playAddrH264 || video.play_addr || video.playAddr)?.url_list || (video.playAddrH264 || video.playAddr)?.urlList);
      if (list.length) qualities.push({ id: 'default', width: Number(video.width || 0), height: Number(video.height || 0),
        bitrate: 0, codec: video.play_addr_h264 ? 'h264' : '', urls: list });
    }
    const cover = [video.origin_cover, video.originCover, video.cover].map(coverUrl).find(Boolean) || '';
    return { id, title: text(v.desc, 512), author: text(v.author?.nickname || v.author?.nickName, 100),
      authorId: text(v.author?.uid, 128), cover, durationMs: Number(video.duration || 0),
      publishedSeconds: Number(v.create_time || v.createTime || 0), userAgent: navigator.userAgent, qualities: qualities.slice(0, 16) };
  }
  state.accept = raw => { const item = project(raw); if (item && state.videos.size < 128) state.videos.set(item.id, item); };
  function consume(url, body) {
    try {
      const u = new URL(url, location.href);
      if (!['www.douyin.com', 'www-hj.douyin.com'].includes(u.host) ||
          !['/aweme/v2/web/module/feed/', '/aweme/v1/web/aweme/detail/'].includes(u.pathname) || body.length > 4194304) return;
      const root = JSON.parse(body); state.responses++;
      if (root.status_code !== 0) { state.refused = true; return; }
      const rows = Array.isArray(root.aweme_list) ? root.aweme_list.slice(0, 50) : root.aweme_detail ? [root.aweme_detail] : [];
      if (!state.firstMediaSchema && rows[0]?.video) {
        const v = rows[0].video, rate = Array.isArray(v.bit_rate) ? v.bit_rate[0] : null;
        const address = rate?.play_addr || v.play_addr, list = address?.url_list;
        let model;try{model=typeof v.video_model==='string'?JSON.parse(v.video_model):v.video_model;}catch(_){}
        const variants=model?.video_list||model?.videoList;
        const firstVariant=variants&&typeof variants==='object'?Object.values(variants)[0]:null;
        state.modelSchema={type:typeof v.video_model,modelKeys:model&&typeof model==='object'?Object.keys(model):[],
          variantKeys:firstVariant&&typeof firstVariant==='object'?Object.keys(firstVariant):[],
          count:variants?Object.keys(variants).length:0,awemeType:rows[0].aweme_type,imagesCount:Array.isArray(rows[0].images)?rows[0].images.length:0,modelLength:typeof v.video_model==='string'?v.video_model.length:0,videoDuration:v.duration,videoWidth:v.width,videoHeight:v.height,
          mainUrlType:typeof firstVariant?.main_url,base64:firstVariant?.main_url?.startsWith?.('aHR0c')||false,
          width:firstVariant?.vwidth,height:firstVariant?.vheight,codec:firstVariant?.codec_type,duration:model?.video_duration};
        state.firstMediaSchema = { videoKeys: Object.keys(v).slice(0,60), ratesArray: Array.isArray(v.bit_rate),
          ratesCount: v.bit_rate?.length || 0, addressKeys: address ? Object.keys(address) : [],
          listArray: Array.isArray(list), listType: typeof list, listLength: list?.length || 0,
          urlKinds: Array.isArray(list) ? list.slice(0,3).map(x => ({type:typeof x,length:typeof x==='string'?x.length:0,
            https:typeof x==='string'&&x.startsWith('https://'),http:typeof x==='string'&&x.startsWith('http://'),
            relative:typeof x==='string'&&x.startsWith('//'),base64:typeof x==='string'&&(x.startsWith('aHR0cHM6')||x.startsWith('aHR0cDo')),encoded:typeof x==='string'&&x.startsWith('https%3A')})) : [] };
      }
      for (const raw of rows) {
        const item = project(raw);
        if (item) state.videos.set(item.id, item);
        if (state.videos.size >= 128) break;
      }
    } catch (_) {}
  }
  const originalFetch = window.fetch;
  window.fetch = async function (input, init) {
    const response = await originalFetch.apply(this, arguments);
    response.clone().text().then(body => consume(response.url || (typeof input === 'string' ? input : input.url), body)).catch(() => {});
    return response;
  };
  const open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url) { this.__pureliveDyUrl = String(url); return open.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function () {
    this.addEventListener('load', () => { try { consume(this.responseURL || this.__pureliveDyUrl, this.responseType === 'json' ? JSON.stringify(this.response) : this.responseText); } catch (_) {} }, { once: true });
    return send.apply(this, arguments);
  };
})();
''';

const _snapshot = r'''
const options = __PURELIVE_OPTIONS__;
const state = () => window.__pureliveDyCatalog;
const categories = [];
let searched = 0, previousRscCount = -1;
function findCategories(value, depth) {
  if (!value || typeof value !== 'object' || depth > 10 || searched++ > 20000 || (!options.videoId && categories.length)) return;
  if (Array.isArray(value)) {
    for (const item of value.slice(0, 8)) findCategories(item, depth + 1);
  } else {
    if (options.videoId && value.aweme_id && value.video) state()?.accept(value);
    if (Array.isArray(value.discover_tab)) {
      for (const row of value.discover_tab.slice(0, 40)) {
        if (typeof row.label === 'string' && ['string', 'number'].includes(typeof row.key)) {
          categories.push({ id: String(row.key), name: Array.from(row.label).slice(0, 64).join('') });
        }
      }
      return;
    }
    for (const item of Object.values(value).slice(0, 300)) findCategories(item, depth + 1);
  }
}
function readCategories() {
  if (!options.videoId && categories.length) return;
  const count = Array.isArray(window.__pace_f) ? window.__pace_f.length : 0;
  if (count === previousRscCount) return;
  previousRscCount = count; searched = 0;
  let bytes = 0;
  for (const entry of (Array.isArray(window.__pace_f) ? window.__pace_f : []).slice(0, 300)) {
    for (const text of Array.isArray(entry) ? entry : []) {
      if (typeof text !== 'string' || bytes + text.length > 8388608) continue;
      bytes += text.length;
      for (const line of text.split(String.fromCharCode(10)).slice(0, 3000)) {
        const colon = line.indexOf(':');
        try { findCategories(JSON.parse(colon >= 0 ? line.slice(colon + 1) : line), 0); } catch (_) {}
        if (!options.videoId && categories.length || options.videoId && state()?.videos.has(options.videoId)) return;
      }
    }
  }
}
function visibleLinks() {
  const restricted = !!(options.categoryId && categories.length && options.categoryId !== categories[0].id);
  const result = new Map();
  const cards=Array.from(document.querySelectorAll('.jingxuanVideoCard,.waterfall-videoCardContainer')).slice(0,200);
  for(const card of cards){
    if(!card.getClientRects().length||card.closest('[aria-hidden="true"]'))continue;
    const key=Object.getOwnPropertyNames(card).find(k=>k.startsWith('__reactFiber$'));
    let fiber=key?card[key]:null,raw=null,owner=null;
    for(let depth=0;depth<10&&fiber;depth++,fiber=fiber.return){
      const props=fiber.memoizedProps;
      if(!props||typeof props!=='object')continue;
      if(props.isTabActive!==undefined||props.componentPathname!==undefined)owner=props;
      if(!raw&&(props.awemeInfo||props.itemInfo))raw=props.awemeInfo||props.itemInfo;
      if(raw&&owner)break;
    }
    if(owner?.isTabActive===false)continue;
    if(typeof owner?.componentPathname==='string'&&owner.componentPathname.startsWith('/jingxuan')&&owner.componentPathname!==location.pathname)continue;
    if(restricted && owner?.isTabActive!==true && owner?.componentPathname!==location.pathname)continue;
    const id=raw?.aweme_id??raw?.awemeId;
    if(typeof id==='string'&&/^[0-9]{10,20}$/.test(id)){
      state()?.accept(raw);result.set(id,card);
    }
  }
  if(!restricted)for(const anchor of Array.from(document.querySelectorAll('a[href]')).slice(0,3000)){
    if(!anchor.getClientRects().length||anchor.closest('[aria-hidden="true"]'))continue;
    try{const u=new URL(anchor.href,location.href),parts=u.pathname.split('/');
      if(u.host==='www.douyin.com'&&parts[1]==='video'&&/^[0-9]{10,20}$/.test(parts[2]||''))result.set(parts[2],anchor);
    }catch(_){}
  }
  return result;
}
for (let n = 0; n < 420; n++) {
  readCategories();
  if (options.videoId) {
    if (state()?.videos.has(options.videoId)) break;
  } else if (categories.length) {
    const nonDefault=options.categoryId&&options.categoryId!==categories[0].id;
    if(nonDefault&&document.querySelector('[role="tablist"].discover-tab-bar'))break;
    if(!nonDefault&&(state()?.videos.size||visibleLinks().size))break;
  }
  await new Promise(r => setTimeout(r, 100));
}
if (!state() || state().refused) return { payload: { kind: 'refused' }, summary: { kind: 'refused' } };
if (options.videoId) {
  const item = state().videos.get(options.videoId);
  if (!item || !item.qualities.length) return { payload: { kind: 'unavailable' }, summary: { kind: 'unavailable', path:location.pathname,responses:state()?.responses,count:state()?.videos.size,idFound:!!item,modelSchema:state()?.modelSchema,bodyLength:document.body?.innerText.length||0,loginPrompt:/登录/.test(document.body?.innerText||'') } };
  return { payload: { kind: 'detail', item }, summary: { kind: 'detail', idMatches: item.id === options.videoId,
    durationMs: item.durationMs, qualities: item.qualities.map(q => ({ id: q.id, width: q.width, height: q.height,
      codec: q.codec, urls: q.urls.length })) } };
}
if (!categories.length) return { payload: { kind: 'uninitialized' }, summary: {
  kind: 'uninitialized', categories: categories.length, videos: state().videos.size, responses: state().responses } };
const chosen = options.categoryId ? categories.find(c => c.id === options.categoryId) : categories[0];
if (!chosen) return { payload: { kind: 'category-changed' }, summary: { kind: 'category-changed' } };
const before = visibleLinks();
let switched = false;
if (options.categoryId && chosen.id !== categories[0].id) {
  let tab=null;
  for(let n=0;n<220;n++){
    const bars=Array.from(document.querySelectorAll('[role="tablist"]')).filter(e=>e.classList.contains('discover-tab-bar')&&e.getClientRects().length);
    const candidate=bars.flatMap(bar=>Array.from(bar.children)).find(e=>e.textContent.trim()===chosen.name&&e.getClientRects().length);
    if(candidate){const key=Object.getOwnPropertyNames(candidate).find(k=>k.startsWith('__reactProps$'));if(key&&Object.getOwnPropertyNames(candidate).some(k=>k.startsWith('__reactFiber$'))){tab=candidate;break;}}
    await new Promise(r=>setTimeout(r,100));
  }
  if(!tab)return{payload:{kind:'uninitialized'},summary:{kind:'uninitialized',reason:'category-not-hydrated',chosen:chosen.name}};
  const previousPath=location.pathname;
  tab.click();
  for(let n=0;n<140;n++){
    await new Promise(r=>setTimeout(r,100));
    if(n>=10&&location.pathname!==previousPath&&location.pathname.startsWith('/jingxuan/')&&visibleLinks().size){switched=true;break;}
  }
  if(!switched)return{payload:{kind:'uninitialized'},summary:{kind:'uninitialized',reason:'category-owner-not-ready',chosen:chosen.name,path:location.pathname}};

}
const visible = visibleLinks(), items = [];
for (const [id, anchor] of visible) {
  const known = state().videos.get(id);
  if (known) {
    const image = anchor.querySelector('img');
    const cover = known.cover || state().coverUrl(image?.currentSrc) || state().coverUrl(image?.src);
    items.push(cover === known.cover ? known : {...known, cover});
  }
  else {
    const image = anchor.querySelector('img');
    const title = anchor.getAttribute('title') || image?.alt || anchor.textContent.trim();
    if (title) items.push({ id, title: Array.from(title).slice(0, 512).join(''), author: '', authorId: '',
      cover: state().coverUrl(image?.currentSrc) || state().coverUrl(image?.src), durationMs: 0, publishedSeconds: 0, qualities: [] });
  }
  if (items.length >= 40) break;
}
// A generic feed can fill the default recommendation only. An unresolved
// selected category never falls back to somebody else's recommendations.
if (!items.length && !switched) items.push(...Array.from(state().videos.values()).slice(0, 30));
if (!items.length) return { payload: { kind: 'unavailable' }, summary: { kind: 'unavailable', chosen: chosen.name } };
const first = items.find(x => x.qualities.length);
const metadata = items.slice(0, 30).map(({ qualities, userAgent, ...item }) => item);
if (first) first.qualities = first.qualities.slice(0, 12).map(q => ({...q, urls: q.urls.slice(0, 2)}));
const payload = {kind:'catalog',categories,selected:chosen.id,items:metadata,readyDetail:first||null};
if(new TextEncoder().encode(JSON.stringify(payload)).byteLength>200000)return{payload:{kind:'bounds'},summary:{kind:'bounds'}};
return { payload,
  summary: { kind: 'catalog', route:location.pathname, categories, selected: chosen.name, count: items.length, knownMedia: items.filter(x => x.qualities.length).length,
    switched, beforeCount: before.size, afterCount: visible.size,
    newVisibleCount: Array.from(visible.keys()).filter(id => !before.has(id)).length,
    firstDetail: first ? { durationMs: first.durationMs, qualityCount: first.qualities.length,
      qualities: first.qualities.slice(0, 8).map(q => ({ height: q.height, codec: q.codec, urls: q.urls.length })) } : null } };
''';
