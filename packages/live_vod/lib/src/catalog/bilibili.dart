import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/source.dart';
import 'package:live_vod/src/parse.dart';

/// Official current UGC categories, popular pages and finite ranking lists.
final class BilibiliVideoCatalog implements VideoCatalogSource {
  /// Anonymous discovery uses no account cookie.
  const new(this.http);

  /// Shared app-owned transport/proxy.
  final LiveHttp http;
  @override
  String get site => SiteIds.bilibili;
  Future<LiveResponse> _get(String path, Map<String, Object> query, CancelToken? cancel) async {
    final r = await http.send(
      LiveRequest(
        site: site,
        url: Uri.https('api.bilibili.com', path, {for (final e in query.entries) e.key: '${e.value}'}),
        headers: const {'referer': 'https://www.bilibili.com/', 'user-agent': BilibiliApi.userAgent},
        cancel: cancel,
      ),
    );
    if (r.bytes.length > 8388608) throw const ApiChanged('bilibili', 'Video catalog response bounds');
    return r;
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    final r = await _get('/x/kv-frontend/namespace/data', {'appKey': '333.1339', 'nscode': 10}, cancel);
    return parseCategories(r.text, status: r.status);
  }

  /// Resolves the ordered official KV entries; PGC is a separate player domain.
  static List<VideoCatalogCategory> parseCategories(String body, {int status = 200}) {
    final data = VodParse.data(body, status: status, what: 'Video categories');
    final kv = data is Map ? data['data'] : null;
    if (kv is! Map) throw const ApiChanged('bilibili', 'Video category KV missing');
    Object? decoded(Object? v) => v is String && v.length <= 65536 ? jsonDecode(v) : v;
    final order = decoded(kv['channel_list.popular_page_sort']);
    if (order is! List || order.length > 200) throw const ApiChanged('bilibili', 'Video category order missing');
    final result = <VideoCatalogCategory>[const VideoCatalogCategory(site: 'bilibili', id: 'popular', name: '热门')];
    final seen = <String>{};
    for (final key in order) {
      final value = decoded(kv['channel_list.$key']);
      if (value is! Map || value['seasonType'] != null) continue;
      final id = jsonInt(value['tid']);
      final name = jsonString(value['name'])?.trim() ?? '';
      if (id == null || id <= 0 || name.isEmpty || !seen.add('$id')) continue;
      result.add(VideoCatalogCategory(site: 'bilibili', id: '$id', name: name));
    }
    if (result.length == 1) throw const ApiChanged('bilibili', 'No current UGC categories');
    return List.unmodifiable(result);
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    if (category.site != site || page < 1 || page > 10000) throw const FormatException('Invalid video category page');
    if (category.id == 'popular') {
      final r = await _get('/x/web-interface/popular', {'pn': page, 'ps': 20}, cancel);
      final parsed = VodParse.popular(r.text, status: r.status);
      return VideoCatalogPage([for (final v in parsed.items) CatalogVideo.bilibili(v)], hasMore: parsed.hasMore);
    }
    if (!RegExp(r'^[1-9][0-9]{0,7}$').hasMatch(category.id)) throw const FormatException('Invalid UGC category');
    if (page != 1) return const VideoCatalogPage([], hasMore: false);
    final r = await _get('/x/web-interface/ranking/v2', {'rid': category.id, 'type': 'all'}, cancel);
    return VideoCatalogPage([
      for (final v in VodParse.ranking(r.text, status: r.status)) CatalogVideo.bilibili(v),
    ], hasMore: false);
  }
}
