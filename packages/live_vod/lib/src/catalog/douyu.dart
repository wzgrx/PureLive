import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/source.dart';
import 'package:live_vod/src/catalog/transport.dart';
import 'package:live_vod/src/douyu/models.dart';

/// Ordinary videos discovered from the official site's current tag links.
final class DouyuVideoCatalog implements VideoCatalogSource {
  /// Uses the shared proxy and transport, without account credentials.
  const new(this.http);

  /// App-owned transport.
  final LiveHttp http;
  @override
  String get site => SiteIds.douyu;
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    final r = await catalogGet(
      http,
      site,
      Uri.https('v.douyu.com', '/'),
      cancel: cancel,
      referer: 'https://v.douyu.com/',
    );
    return parseCategories(r.text);
  }

  /// Keeps the site's actual linked tag ids, rather than guessing a root id 0.
  static List<VideoCatalogCategory> parseCategories(String html) {
    if (html.length > 8388608) throw const ApiChanged('douyu', 'Video category page bounds');
    final root = HtmlElement.parseFragment(html);
    final result = <VideoCatalogCategory>[];
    final seen = <String>{};
    for (final a in root.queryAll((e) => e.tag == 'a')) {
      final uri = Uri.https('v.douyu.com', '/').resolve(a.attributes['href'] ?? '');
      final id = uri.queryParameters['tagId'] ?? '';
      final name = a.text.trim();
      if (uri.host != 'v.douyu.com' ||
          uri.path != '/video/videotag/list' ||
          !_number.hasMatch(id) ||
          name.isEmpty ||
          name.length > 80) {
        continue;
      }
      // The site's root navigation links have no filter/cid2 override. Links
      // with a different namespace must not silently become root categories.
      if (uri.queryParameters.keys.any((k) => !{'tagId', 'sort'}.contains(k))) continue;
      if (!seen.add(id)) continue;
      result.add(VideoCatalogCategory(site: 'douyu', id: id, name: name));
      if (result.length == 100) break;
    }
    if (result.isEmpty) throw const ApiChanged('douyu', 'Video category links missing');
    return List.unmodifiable(result);
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    if (category.site != site || !_number.hasMatch(category.id) || page < 1 || page > 10000) {
      throw const FormatException('Invalid video tag page');
    }
    final r = await catalogGet(
      http,
      site,
      Uri.https('v.douyu.com', '/video/videotag/getVideoListByTag', {
        'tagId': category.id,
        'filterTagId': '0',
        'cid2': '0',
        'page': '$page',
        'size': '20',
        'sort': '1',
        'srcTag2': '0',
        'isHideReplay': '1',
      }),
      cancel: cancel,
      referer: 'https://v.douyu.com/',
    );
    return parsePage(r.text, page: page);
  }

  /// This endpoint's numeric vid is not the playable hashVid.
  static VideoCatalogPage parsePage(String body, {required int page}) {
    if (body.length > 8388608 || page < 1) throw const ApiChanged('douyu', 'Video page bounds');
    final root = jsonDecode(body);
    if (root is! Map || jsonInt(root['error']) != 0) throw const ApiChanged('douyu', 'Video list refused');
    final raw = root['data'];
    final data = raw is String ? jsonDecode(raw) : raw;
    if (data is! Map || data['videoList'] is! List) throw const ApiChanged('douyu', 'Video list missing');
    final rows = data['videoList'] as List;
    if (rows.length > 100) throw const ApiChanged('douyu', 'Video page row bounds');
    final seen = <String>{};
    final items = <CatalogVideo>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final id = jsonString(row['hashVid']) ?? '';
      if (!RegExp(r'^[A-Za-z0-9]{16}$').hasMatch(id) || !seen.add(id)) continue;
      final title = decodeHtmlEntities(jsonString(row['title']) ?? '');
      if (title.isEmpty) continue;
      final video = DouyuVodVideo(
        id: id,
        title: title,
        cover: normalizeImageUrl(row['video_pic']),
        authorName: decodeHtmlEntities(jsonString(row['author']) ?? ''),
        duration: douyuVodDuration(row['video_duration']),
      );
      items.add(CatalogVideo.douyu(video));
    }
    final pages = jsonInt(data['pageCount']);
    if (pages == null || pages < 0 || pages > 10000) throw const ApiChanged('douyu', 'Video page count missing');
    return VideoCatalogPage(List.unmodifiable(items), hasMore: items.isNotEmpty && page < pages);
  }
}

final _number = RegExp(r'^[1-9][0-9]{0,9}$');
