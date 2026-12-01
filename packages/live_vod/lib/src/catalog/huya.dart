import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/source.dart';
import 'package:live_vod/src/catalog/transport.dart';
import 'package:live_vod/src/douyu/models.dart';
import 'package:live_vod/src/huya/replay.dart';

/// Official video SSR metadata. Tars function bodies are discarded, never run.
final class HuyaVideoCatalog implements VideoCatalogSource {
  /// Anonymous catalog reads use the app transport/proxy.
  const new(this.http);

  /// App-owned transport.
  final LiveHttp http;
  @override
  String get site => SiteIds.huya;
  Future<String> _read(String channel, String set, int page, CancelToken? cancel) async => (await catalogGet(
    http,
    site,
    Uri.https('www.huya.com', '/video/g/$channel', {'set_id': set, 'order': 'hot', 'page': '$page'}),
    cancel: cancel,
    referer: 'https://www.huya.com/',
  )).text;
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async =>
      parseCategories(await _read('all', '0', 1, cancel));

  /// Preserves the channel and set id supplied by the official catalog.
  static List<VideoCatalogCategory> parseCategories(String html) {
    final root = metadata(html);
    final list = root['channelList'];
    if (list is! List || list.length > 200) throw const ApiChanged('huya', 'Video channels missing');
    final items = <VideoCatalogCategory>[];
    final seen = <String>{};
    for (final group in list) {
      if (group is! Map) continue;
      final set = jsonString(group['setId']) ?? '';
      final vector = group['channelItemList'];
      final rows = vector is Map ? vector['value'] : null;
      if (!_set.hasMatch(set) || rows is! List || rows.length > 200) continue;
      for (final row in rows) {
        if (row is! Map) continue;
        final id = jsonString(row['id']) ?? '';
        final name = jsonString(row['name'])?.trim() ?? '';
        if (!_channel.hasMatch(id) || name.isEmpty || !seen.add('$set:$id')) continue;
        items.add(VideoCatalogCategory(site: 'huya', id: id, parent: set, name: name));
        if (items.length >= 1000) return List.unmodifiable(items);
      }
    }
    if (items.isEmpty) throw const ApiChanged('huya', 'Video channels empty');
    return List.unmodifiable(items);
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    if (category.site != site ||
        !_channel.hasMatch(category.id) ||
        !_set.hasMatch(category.parent) ||
        page < 1 ||
        page > 500) {
      throw const FormatException('Invalid video category page');
    }
    return parsePage(await _read(category.id, category.parent, page, cancel), page: page);
  }

  /// Unlike creator replay metadata, category rows contain direct VideoData.
  static VideoCatalogPage parsePage(String html, {required int page}) {
    final root = metadata(html);
    final response = root['videoData'];
    if (response is! Map) throw const ApiChanged('huya', 'Video data missing');
    final header = response['respHeader'];
    if (header is Map && jsonInt(header['code']) != 0) throw const ApiChanged('huya', 'Video list refused');
    final vector = response['videoDataList'];
    final rows = vector is Map ? vector['value'] : null;
    if (rows is! List || rows.length > 100) throw const ApiChanged('huya', 'Video rows missing');
    final seen = <String>{};
    final result = <CatalogVideo>[];
    for (final data in rows) {
      if (data is! Map) continue;
      final id = jsonString(data['vid']) ?? '';
      final title = jsonString(data['videoTitle']) ?? '';
      if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id) || title.isEmpty || !seen.add(id)) continue;
      final user = data['userInfo'];
      final covers = data['covers'];
      final published = jsonInt(data['publishTime']);
      final video = HuyaArchiveVideo(
        id: id,
        title: decodeHtmlEntities(title),
        authorId: user is Map ? jsonString(user['uid']) ?? '' : '',
        authorName: user is Map ? jsonString(user['userNick']) ?? '' : '',
        cover: normalizeImageUrl(covers is Map ? covers['cover320'] ?? covers['cover'] : null),
        duration: douyuVodDuration(data['duration']),
        date: published != null && published > 0 && published < 253402300800
            ? DateTime.fromMillisecondsSinceEpoch(published * 1000, isUtc: true).toIso8601String()
            : '',
      );
      result.add(CatalogVideo.huya(video));
    }
    final total = jsonInt(response['total']);
    if (total == null || total < 0) throw const ApiChanged('huya', 'Video total missing');
    final pages = ((total + 19) ~/ 20).clamp(1, 500);
    return VideoCatalogPage(List.unmodifiable(result), hasMore: result.isNotEmpty && page < pages);
  }

  /// Extracts only the HNF object assignment with a bounded literal parser.
  /// Unknown expressions remain invalid JSON and are refused.
  static Map<String, dynamic> metadata(String html) {
    if (html.length > 8388608) throw const ApiChanged('huya', 'Video page bounds');
    final root = HtmlElement.parseFragment(html);
    final script = root.query((e) => e.tag == 'script' && _assignment.hasMatch(e.text));
    final text = script?.text;
    final assignment = text == null ? null : _assignment.firstMatch(text);
    if (assignment == null) throw const ApiChanged('huya', 'Video assignment missing');
    final source = text!.substring(assignment.end).trimLeft();
    if (!source.startsWith('{')) throw const ApiChanged('huya', 'Video literal missing');
    var depth = 0;
    var quoted = false;
    var escaped = false;
    var end = -1;
    for (var i = 0; i < source.length; i++) {
      final c = source[i];
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (c == r'\') {
          escaped = true;
        } else if (c == '"') {
          quoted = false;
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == '{' && ++depth > 64) {
        throw const ApiChanged('huya', 'Video nesting');
      } else if (c == '}' && --depth == 0) {
        end = i + 1;
        break;
      }
    }
    if (end < 0) throw const ApiChanged('huya', 'Truncated video literal');
    try {
      final data = jsonDecode(source.substring(0, end).replaceAll(_metadataFunction, '"_proto":null'));
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      /* Keep the typed platform error below. */
    }
    throw const ApiChanged('huya', 'Unsupported video metadata expression');
  }
}

final _assignment = RegExp(r'window\.HNF_GLOBAL_INIT\s*=');
final _metadataFunction = RegExp(r'"_(?:proto|write|read)"\s*:\s*function\s*\([^)]{0,128}\)\s*\{[^{}]{0,8192}\}');
final _channel = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_:-]{0,127}$');
final _set = RegExp(r'^[0-9]{1,6}$');
