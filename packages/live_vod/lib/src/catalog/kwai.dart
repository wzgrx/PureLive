import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_media_probe.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';

/// Overseas Kwai's public PC video contract, separate from Chinese Kuaishou
/// and from real-time live rooms. Requests use no account or visitor cookie.
final class KwaiVideoCatalog implements VideoCatalogSource, PublicVideoSource, RefreshableVideoCatalogSource {
  /// Uses the app-owned proxy/cancellation transport without a browser backend.
  new(this.http);

  /// Anonymous metadata and bounded media transport.
  final LiveHttp http;
  int _epoch = 0;
  static const _sections = ['Film&TV', 'Comedy', 'Liferecord', 'Sports'];
  static const _headers = {
    'user-agent': 'Mozilla/5.0',
    'origin': 'https://www.kwai.com',
    'referer': 'https://www.kwai.com/',
  };
  static final _id = RegExp(r'^[1-9][0-9]{0,19}$');
  static const _mediaHosts = {'aws-br-cdn.kwai.net', 'ak-br-cdn.kwai.net'};

  @override
  String get site => 'kwai';

  @override
  void invalidate() => _epoch++;

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    _check(cancel);
    // Published overseaServer.share.pcLeftTabList keys, not Chinese live IDs.
    return [for (final name in _sections) VideoCatalogCategory(site: site, id: name, name: name, parent: 'discover')];
  }

  void _check(CancelToken? cancel) {
    if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
  }

  void _category(VideoCatalogCategory category) {
    if (category.site != site || category.parent != 'discover' || !_sections.contains(category.id)) {
      throw const FormatException('Invalid public video category');
    }
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    _category(category);
    _check(cancel);
    if (page < 1) throw const FormatException('Invalid public video page');
    final epoch = _epoch;
    var position = 0;
    if (page == 1) {
      if (cursor != null) throw const FormatException('Unexpected public video cursor');
    } else {
      if (cursor == null) return const VideoCatalogPage([], hasMore: false);
      position = _readCursor(cursor, category.id, epoch);
    }
    final data = await _post('/rest/o/w/pwa/v2/search/word/outer', {
      'ai_content': false,
      'need_ld_json': false,
      'need_tdk': false,
      'searchWord': category.id,
      'pcursor': position,
      'count': 15,
      'mobile': true,
      'request_source': 1102,
      'fromUser': false,
      'seoDefaultFilterV2': true,
      'url': 'https://www.kwai.com/discover',
    }, cancel);
    _check(cancel);
    if (epoch != _epoch) throw TransportFailure(site, TransportReason.cancelled);
    final rows = _feeds(data);
    final seen = <String>{};
    final items = <CatalogVideo>[];
    for (final row in rows) {
      final video = _video(row);
      if (video == null || !seen.add(video.id)) continue;
      items.add(
        CatalogVideo(
          site: site,
          id: video.id,
          title: video.title,
          video: video,
          cover: video.cover,
          author: video.author,
          publishedAt: video.publishedAt,
        ),
      );
    }
    if (rows.isNotEmpty && items.isEmpty) throw const ApiChanged('kwai', 'Public video items unavailable');
    final next = items.isEmpty ? null : _next(data, position);
    return VideoCatalogPage(
      List.unmodifiable(items),
      hasMore: next != null,
      nextCursor: next == null ? null : base64Url.encode(utf8.encode(jsonEncode([epoch, category.id, next]))),
    );
  }

  int _readCursor(String encoded, String category, int epoch) {
    if (encoded.length > 512) throw const FormatException('Invalid public video cursor');
    Object? value;
    try {
      value = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(encoded))));
    } on Object {
      throw const FormatException('Invalid public video cursor');
    }
    if (value is! List<Object?> || value.length != 3 || value[0] != epoch || value[1] != category) {
      throw const FormatException('Retired or unrelated public video cursor');
    }
    final position = value[2];
    if (position is! int || position <= 0 || position > 1000000) {
      throw const FormatException('Invalid public video cursor');
    }
    return position;
  }

  int? _next(Map<String, Object?> data, int current) {
    if (data['cursor'] == 'no_more' || data['pcursor'] == 'no_more') return null;
    final raw = data['cursor'] == null || data['cursor'] == '' || data['cursor'] == 0 || data['cursor'] == '0'
        ? data['pcursor']
        : data['cursor'];
    if (raw == null || raw == '' || raw == 0 || raw == '0') return null;
    final next = raw is int
        ? raw
        : raw is String && RegExp(r'^[0-9]{1,7}$').hasMatch(raw)
        ? int.tryParse(raw)
        : null;
    if (next == null || next < 0 || next > 1000000) throw const ApiChanged('kwai', 'Public video cursor changed');
    return next == current || next == 0 ? null : next;
  }

  Future<Map<String, Object?>> _post(String path, Map<String, Object?> body, CancelToken? cancel) async {
    _check(cancel);
    final response = await http.send(
      LiveRequest(
        site: site,
        url: Uri.https('www.kwai.com', path),
        method: 'POST',
        headers: const {..._headers, 'content-type': 'application/json'},
        body: utf8.encode(jsonEncode(body)),
        followRedirects: false,
        timeout: const Duration(seconds: 15),
        cancel: cancel,
      ),
    );
    _check(cancel);
    if (response.url.scheme != 'https' || response.url.host != 'www.kwai.com' || response.url.path != path) {
      throw const ApiChanged('kwai', 'Public video origin changed');
    }
    if ({401, 403, 412, 429}.contains(response.status)) {
      throw const RiskControl('kwai', detail: 'Public video request refused');
    }
    if (response.status != 200) throw NetworkFailure(site, 'Public video HTTP ${response.status}');
    if (response.bytes.length > 2097152) throw const ApiChanged('kwai', 'Public video response bounds');
    Object? decoded;
    try {
      decoded = jsonDecode(response.text);
    } on Object {
      throw const ApiChanged('kwai', 'Public video response changed');
    }
    if (decoded is! Map<String, Object?>) throw const ApiChanged('kwai', 'Public video response missing');
    if (decoded['result'] == 5002) throw const RiskControl('kwai', detail: 'Official regional content restriction');
    if (decoded['result'] != 1) throw const ApiChanged('kwai', 'Official public video response unavailable');
    return decoded;
  }

  List<Map<String, Object?>> _feeds(Map<String, Object?> data) {
    final rows = data['feeds'];
    if (rows is! List<Object?> || rows.length > 1000) throw const ApiChanged('kwai', 'Public video list changed');
    final objects = rows.whereType<Map<String, Object?>>().toList();
    if (rows.isNotEmpty && objects.isEmpty) throw const ApiChanged('kwai', 'Public video rows changed');
    return objects;
  }

  String? _identity(Map<String, Object?> row) {
    final value = row['photo_id_str'];
    return value is String && _id.hasMatch(value) ? value : null;
  }

  PublicWebVideo? _video(Map<String, Object?> row) {
    final id = _identity(row);
    final sources = row['main_mv_urls'];
    if (id == null ||
        sources is! List<Object?> ||
        !sources.whereType<Map<String, Object?>>().any((v) => _uri(v['url']) != null)) {
      return null;
    }
    String text(Object? value) => value is String ? value.trim() : '';
    final caption = text(row['caption']);
    var cover = '';
    for (final name in ['cover_thumbnail_urls', 'cover_first_frame_urls']) {
      if (row[name] case final List<Object?> list) {
        for (final item in list.whereType<Map<String, Object?>>()) {
          final url = _uri(item['url']);
          if (url != null) {
            cover = url.toString();
            break;
          }
        }
      }
      if (cover.isNotEmpty) break;
    }
    final timestamp = jsonInt(row['timestamp']);
    DateTime? published;
    if (timestamp != null) {
      final milliseconds = timestamp >= 946684800000 && timestamp <= 4102444800000
          ? timestamp
          : timestamp >= 946684800 && timestamp <= 4102444800
          ? timestamp * 1000
          : null;
      if (milliseconds != null) published = DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
    }
    return PublicWebVideo(
      site: site,
      id: id,
      title: caption.isEmpty ? id : caption.substring(0, caption.length.clamp(0, 2000)),
      author: text(row['user_name']),
      authorId: text(row['user_id_str']),
      cover: cover,
      publishedAt: published,
    );
  }

  static Uri? _uri(Object? value) {
    if (value is! String || value.length > 8192) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.hasPort && uri.port != 443) {
      return null;
    }
    return uri;
  }

  static bool _allowedMedia(Uri uri) =>
      uri.scheme == 'https' &&
      _mediaHosts.contains(uri.host) &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      (!uri.hasPort || uri.port == 443) &&
      uri.path.toLowerCase().endsWith('.mp4');

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    if (video.site != site || !_id.hasMatch(video.id)) throw const FormatException('Invalid selected public video');
    final data = await _post('/rest/o/w/pwa/feed/slides', {
      'photo_id_str': video.id,
      'count': 3,
      'request_source': 1105,
      'mobile': true,
    }, cancel);
    if (data['isBrElectionTakedown'] == true) throw const StreamUnavailable('kwai', 'Selected public video restricted');
    if (data['isBrElectionTakedown'] != null && data['isBrElectionTakedown'] != false) {
      throw const ApiChanged('kwai', 'Selected content restriction changed');
    }
    final row = _feeds(data).where((row) => _identity(row) == video.id).firstOrNull;
    if (row == null) throw const StreamUnavailable('kwai', 'Selected public video unavailable');
    final urls = <Uri>[];
    if (row['main_mv_urls'] case final List<Object?> sources) {
      for (final item in sources.whereType<Map<String, Object?>>().take(8)) {
        final uri = _uri(item['url']);
        if (uri != null && _allowedMedia(uri) && !urls.contains(uri)) urls.add(uri);
      }
    }
    if (urls.isEmpty) throw const StreamUnavailable('kwai', 'Selected public media unavailable');
    Exception? last;
    for (final uri in urls.take(2)) {
      try {
        final checked = await probePublicMp4(
          http,
          site: site,
          url: uri,
          allowed: _allowedMedia,
          headers: (_) => const {'user-agent': 'Mozilla/5.0', 'referer': 'https://www.kwai.com/'},
          cancel: cancel,
        );
        _check(cancel);
        return [
          PublicVideoPart(
            id: '${video.id}:1',
            title: video.title,
            duration: video.duration,
            qualities: [
              PublicVideoQuality(
                id: 'default',
                label: '默认',
                url: checked.url.toString(),
                headers: checked.headers,
                backups: [
                  for (final backup in urls)
                    if (backup != checked.url) backup.toString(),
                ],
              ),
            ],
          ),
        ];
      } on TransportFailure catch (e) {
        if (e.reason == TransportReason.cancelled) rethrow;
        last = e;
      } on RiskControl catch (e) {
        last = e;
      } on StreamUnavailable catch (e) {
        last = e;
      } on NetworkFailure catch (e) {
        last = e;
      }
    }
    throw last ?? const StreamUnavailable('kwai', 'Selected public media unavailable');
  }
}
