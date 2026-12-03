import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/source.dart';
import 'package:live_vod/src/douyu/models.dart';

/// The current official homepage taxonomy and its own recommendation API.
/// Homepage nav ids are not legacy `/video/videotag` tag ids.
final class DouyuVideoCatalog implements VideoCatalogSource, RefreshableVideoCatalogSource {
  /// Uses anonymous app HTTP/proxy only; no account provider is accepted.
  new(this.http);

  /// App-owned transport.
  final LiveHttp http;
  int _epoch = 0;
  static final _number = RegExp(r'^[1-9][0-9]{0,9}$');
  static final _hash = RegExp(r'^[A-Za-z0-9]{16}$');
  static const Map<String, String> _headers = {
    'referer': 'https://v.douyu.com/',
    'origin': 'https://v.douyu.com',
    'user-agent': HuyaApi.desktopUserAgent,
    'cache-control': 'no-cache',
  };
  @override
  String get site => SiteIds.douyu;

  @override
  void invalidate() {
    _epoch++;
  }

  void _check(CancelToken? cancel, int epoch) {
    if ((cancel?.isCancelled ?? false) || epoch != _epoch) {
      throw const TransportFailure('douyu', TransportReason.cancelled);
    }
  }

  Future<LiveResponse> _send(LiveRequest request, int epoch) async {
    _check(request.cancel, epoch);
    final response = await http.send(request);
    _check(request.cancel, epoch);
    if (const {401, 403, 412, 429}.contains(response.status)) {
      throw const RiskControl('douyu', detail: 'Official video visitor request refused');
    }
    if (response.status != 200) throw NetworkFailure(site, 'Official video HTTP ${response.status}');
    if (response.bytes.isEmpty) throw const NetworkFailure('douyu', 'Official video response unavailable');
    if (response.bytes.length > 8388608 || response.url.scheme != 'https' || response.url.host != 'v.douyu.com') {
      throw const ApiChanged('douyu', 'Official video response changed');
    }
    return response;
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    final epoch = _epoch;
    final response = await _send(
      LiveRequest(
        site: site,
        url: Uri.https('v.douyu.com', '/'),
        headers: _headers,
        cancel: cancel,
        followRedirects: false,
      ),
      epoch,
    );
    return parseCategories(response.text);
  }

  /// Reads the official RSC model's id/name/isRecomTag triple without eval.
  /// Bare fallback anchors cannot supply this namespace and are not enough.
  static List<VideoCatalogCategory> parseCategories(String html) {
    if (html.length > 8388608) throw const ApiChanged('douyu', 'Video category page bounds');
    final fragments = <String>[];
    for (final match in RegExp(r'(?:self|window)\.__next_f\.push\(').allMatches(html)) {
      final value = _jsonLiteral(html, match.end)?.value;
      if (value is List && value.length > 1 && value[0] == 1 && value[1] is String) fragments.add(value[1] as String);
      if (fragments.length > 5000) throw const ApiChanged('douyu', 'Video category fragment bounds');
    }
    final pending = <Object?>[];
    for (final line in fragments.join().split('\n')) {
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      var body = line.substring(colon + 1);
      if (body.startsWith('T')) {
        final comma = body.indexOf(',');
        if (comma < 0) continue;
        body = body.substring(comma + 1);
      }
      if (!body.startsWith('{') && !body.startsWith('[') && !body.startsWith('"')) continue;
      try {
        pending.add(jsonDecode(body));
      } on FormatException {
        /* Non-model RSC record. */
      }
    }
    var budget = 100000;
    while (pending.isNotEmpty) {
      if (--budget <= 0) throw const ApiChanged('douyu', 'Video category traversal bounds');
      final value = pending.removeLast();
      if (value is String && value.length <= 8388608 && (value.startsWith('{') || value.startsWith('['))) {
        try {
          pending.add(jsonDecode(value));
        } on FormatException {
          /* Not a serialized model. */
        }
      } else if (value is Map) {
        final rows = value['categories'];
        if (rows is List &&
            rows.isNotEmpty &&
            rows.length <= 100 &&
            rows.any((row) => row is Map && row['isRecomTag'] != null)) {
          final result = <VideoCatalogCategory>[];
          final seen = <String>{};
          for (final row in rows) {
            if (row is! Map) throw const ApiChanged('douyu', 'Video category model changed');
            final id = jsonString(row['id']) ?? '';
            final name = jsonString(row['name'])?.trim() ?? '';
            final kind = jsonInt(row['isRecomTag']);
            if (!_number.hasMatch(id) ||
                name.isEmpty ||
                name.length > 80 ||
                !const {1, 2}.contains(kind) ||
                !seen.add('$kind:$id')) {
              throw const ApiChanged('douyu', 'Video category namespace changed');
            }
            result.add(VideoCatalogCategory(site: SiteIds.douyu, id: id, parent: '$kind', name: name));
          }
          return List.unmodifiable(result);
        }
        pending.addAll(value.values);
      } else if (value is List) {
        pending.addAll(value);
      }
    }
    throw const ApiChanged('douyu', 'Official video category model missing');
  }

  Future<({String cookie, String value})> _csrf(CancelToken? cancel, int epoch) async {
    final response = await _send(
      LiveRequest(
        site: site,
        url: Uri.https('v.douyu.com', '/api/csrf/getCookie'),
        headers: _headers,
        cancel: cancel,
        followRedirects: false,
      ),
      epoch,
    );
    Cookie? selected;
    for (final line in response.headers['set-cookie'] ?? const <String>[]) {
      if (line.length > 8192 || line.contains(RegExp(r'[\r\n\x00]'))) continue;
      Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(line);
      } on Object {
        continue;
      }
      if (!const {'acf_ctn', 'ctn'}.contains(cookie.name)) continue;
      if (cookie.maxAge == 0 || cookie.expires != null && cookie.expires!.isBefore(DateTime.now())) continue;
      final domain = cookie.domain?.replaceFirst(RegExp(r'^\.'), '').toLowerCase() ?? 'v.douyu.com';
      if (domain != 'douyu.com' && domain != 'v.douyu.com') continue;
      if (cookie.value.isEmpty || cookie.value.length > 4096 || cookie.value.contains(RegExp(r'[;\r\n\x00]'))) continue;
      if (cookie.path != null &&
          cookie.path != '/' &&
          !'/wgapi/vodnc/front/home/tagVideoList'.startsWith('${cookie.path}/')) {
        continue;
      }
      if (selected == null || cookie.name == 'acf_ctn') selected = cookie;
    }
    if (selected == null) throw const ApiChanged('douyu', 'Anonymous video CSRF context missing');
    String decoded;
    try {
      decoded = Uri.decodeComponent(selected.value);
    } on FormatException {
      throw const ApiChanged('douyu', 'Anonymous video CSRF context changed');
    }
    return (cookie: '${selected.name}=${selected.value}', value: decoded);
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    if (category.site != site ||
        !_number.hasMatch(category.id) ||
        !const {'1', '2'}.contains(category.parent) ||
        page < 1 ||
        page > 10000) {
      throw const FormatException('Invalid homepage category context');
    }
    final epoch = _epoch;
    var offset = 0;
    if (page > 1) {
      final prefix = 'dv2:$epoch:${category.parent}:${category.id}:';
      if (cursor == null ||
          !cursor.startsWith(prefix) ||
          !RegExp(r'^[0-9]{1,7}$').hasMatch(cursor.substring(prefix.length))) {
        throw const StreamUnavailable('douyu', 'Video category cursor expired; refresh');
      }
      offset = int.parse(cursor.substring(prefix.length));
    }
    final csrf = await _csrf(cancel, epoch);
    final response = await _send(
      LiveRequest(
        site: site,
        url: Uri.https('v.douyu.com', '/wgapi/vodnc/front/home/tagVideoList'),
        method: 'POST',
        body: utf8.encode(
          jsonEncode({
            'ccn': csrf.value,
            'navId': int.parse(category.id),
            'isRecomTag': int.parse(category.parent),
            'offset': offset,
            'limit': 20,
            'readList': '',
          }),
        ),
        headers: {..._headers, 'content-type': 'application/json; charset=utf-8', 'cookie': csrf.cookie},
        cancel: cancel,
        followRedirects: false,
      ),
      epoch,
    );
    final decoded = _decode(response.text);
    _check(cancel, epoch);
    final next = offset + decoded.consumed;
    return VideoCatalogPage(
      decoded.items,
      hasMore: decoded.consumed > 0,
      nextCursor: decoded.consumed > 0 ? 'dv2:$epoch:${category.parent}:${category.id}:$next' : null,
    );
  }

  /// Projects only exact playable hashes from the new homepage response.
  static VideoCatalogPage parsePage(String body, {required int page}) {
    if (page < 1) throw const FormatException('Invalid video page');
    final data = _decode(body);
    return VideoCatalogPage(data.items, hasMore: data.consumed > 0);
  }

  static ({List<CatalogVideo> items, int consumed}) _decode(String body) {
    if (body.length > 8388608) throw const ApiChanged('douyu', 'Video page bounds');
    Object? value;
    try {
      value = jsonDecode(body);
    } on FormatException {
      throw const ApiChanged('douyu', 'Video response shape changed');
    }
    if (value is! Map || jsonInt(value['error']) == null) {
      throw const ApiChanged('douyu', 'Official video envelope changed');
    }
    if (jsonInt(value['error']) != 0) throw const RiskControl('douyu', detail: 'Official video content refused');
    final data = value['data'];
    final rows = data is Map ? data['videoList'] : null;
    if (rows is! List || rows.length > 100) throw const ApiChanged('douyu', 'Official video list missing');
    final result = <CatalogVideo>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final id = jsonString(row['hashId'] ?? row['hash_id']) ?? '';
      final title = decodeHtmlEntities(jsonString(row['title']) ?? '');
      if (!_hash.hasMatch(id) || title.trim().isEmpty || !seen.add(id)) continue;
      final video = DouyuVodVideo(
        id: id,
        title: title,
        cover: normalizeImageUrl(row['videoPic'] ?? row['video_pic'] ?? row['pic'] ?? row['cover']),
        authorName: decodeHtmlEntities(jsonString(row['author'] ?? row['nickname']) ?? ''),
        duration: douyuVodDuration(row['videoDuration'] ?? row['video_duration']),
      );
      result.add(CatalogVideo.douyu(video));
    }
    if (rows.isNotEmpty && result.isEmpty) {
      throw const ApiChanged('douyu', 'No exact video identity in the official response');
    }
    return (items: List.unmodifiable(result), consumed: rows.length);
  }
}

({Object? value, int end})? _jsonLiteral(String text, int start) {
  var cursor = start;
  while (cursor < text.length && text.codeUnitAt(cursor) <= 32) {
    cursor++;
  }
  if (cursor >= text.length) return null;
  final first = text.codeUnitAt(cursor);
  if (first != 0x5b && first != 0x7b && first != 0x22) return null;
  var depth = 0;
  var quoted = false;
  var escaped = false;
  for (var index = cursor; index < text.length; index++) {
    final code = text.codeUnitAt(index);
    if (quoted) {
      if (escaped) {
        escaped = false;
      } else if (code == 0x5c) {
        escaped = true;
      } else if (code == 0x22) {
        quoted = false;
        if (first == 0x22 && depth == 0) {
          try {
            return (value: jsonDecode(text.substring(cursor, index + 1)), end: index + 1);
          } on FormatException {
            return null;
          }
        }
      }
    } else if (code == 0x22) {
      quoted = true;
    } else if (code == 0x5b || code == 0x7b) {
      depth++;
    } else if (code == 0x5d || code == 0x7d) {
      depth--;
      if (depth == 0) {
        try {
          return (value: jsonDecode(text.substring(cursor, index + 1)), end: index + 1);
        } on FormatException {
          return null;
        }
      }
    }
  }
  return null;
}
