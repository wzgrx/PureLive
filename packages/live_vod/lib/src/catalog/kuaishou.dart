import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';

/// Public brilliant feed and the site's concrete selected-video detail.
/// A normal HTTP 200 SDK envelope is never treated as playable content.
final class KuaishouVideoCatalog implements VideoCatalogSource, PublicVideoSource {
  /// The guest operation runs the official page SDK in its own temporary profile.
  const new(this.http, {this.guest});

  /// App-owned transport; anonymous requests attach no account cookie.
  final LiveHttp http;

  /// Optional native browser backend. A refused direct response stays explicit
  /// on systems without an installed website backend.
  final PublicGuestOperation? guest;
  @override
  String get site => SiteIds.kuaishou;
  Future<Map<String, dynamic>> _query(
    String operation,
    String query,
    Map<String, Object?> variables, {
    CancelToken? cancel,
    bool useGuest = false,
  }) async {
    final payload = {'operationName': operation, 'query': query, 'variables': variables};
    String body;
    if (useGuest && guest != null) {
      final value = await guest!(
        site: site,
        page: Uri.parse('https://www.kuaishou.com/brilliant'),
        capture: 'void 0;',
        cancel: cancel,
        script:
            '''
for(let n=0;n<100&&document.readyState==='loading';n++)await new Promise(r=>setTimeout(r,100));
await new Promise(r=>setTimeout(r,2500));
const ac=new AbortController(),timer=setTimeout(()=>ac.abort(),10000);
try{const r=await fetch('/graphql',{method:'POST',credentials:'include',signal:ac.signal,
 headers:{'content-type':'application/json'},body:JSON.stringify(${jsonEncode(payload)})});
 if(r.status!==200)throw new Error('Public video request refused');
 const body=await r.text();if(body.length>2097152)throw new Error('Public video response bounds');return body;
}finally{clearTimeout(timer);}
''',
      );
      if (value is! String) throw const ApiChanged('kuaishou', 'Invalid public video response');
      body = value;
    } else {
      final r = await http.send(
        LiveRequest.json(
          site: site,
          url: Uri.https('www.kuaishou.com', '/graphql'),
          json: payload,
          cancel: cancel,
          headers: const {
            'origin': 'https://www.kuaishou.com',
            'referer': 'https://www.kuaishou.com/brilliant',
            'user-agent': HuyaApi.desktopUserAgent,
          },
        ),
      );
      if ({403, 412, 429}.contains(r.status)) throw const RiskControl('kuaishou', detail: 'Video request refused');
      if (!r.isSuccess) throw NetworkFailure('kuaishou', 'Video HTTP ${r.status}');
      body = r.text;
    }
    if (body.length > 2097152) throw const ApiChanged('kuaishou', 'Video response bounds');
    final root = jsonDecode(body);
    if (root is! Map ||
        root['errors'] is List && (root['errors'] as List).isNotEmpty ||
        root['errors'] != null && root['errors'] is! List) {
      throw const ApiChanged('kuaishou', 'Video GraphQL contract refused');
    }
    final data = root['data'];
    if (data is! Map<String, dynamic>) throw const ApiChanged('kuaishou', 'Video response data missing');
    if (data.containsKey('jsSdkUrl') || data.containsKey('url') && !data.containsKey(operation)) {
      throw const RiskControl('kuaishou', detail: 'Official guest verification required');
    }
    return data;
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    Map<String, dynamic> root;
    try {
      root = await _query('brilliantConfigQuery', _config, const {}, cancel: cancel);
    } on RiskControl {
      if (guest == null) rethrow;
      root = await _query('brilliantConfigQuery', _config, const {}, cancel: cancel, useGuest: true);
    }
    final config = root['brilliantConfig'];
    final channels = config is Map ? config['channels'] : null;
    if (channels is! List || channels.length > 100) throw const ApiChanged('kuaishou', 'Public video channels missing');
    final seen = <String>{};
    final result = <VideoCatalogCategory>[];
    for (final row in channels) {
      if (row is! Map) continue;
      final id = jsonString(row['id']) ?? '';
      final name = jsonString(row['name'])?.trim() ?? '';
      if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id) || name.isEmpty || !seen.add(id)) continue;
      result.add(VideoCatalogCategory(site: site, id: id, name: name));
    }
    if (result.isEmpty) throw const ApiChanged('kuaishou', 'Public video channels empty');
    return List.unmodifiable(result);
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    if (category.site != site ||
        !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(category.id) ||
        page < 1 ||
        page > 10000 ||
        cursor != null && cursor.length > 2048) {
      throw const FormatException('Invalid public video page');
    }
    if (page > 1 && (cursor == null || cursor.isEmpty || cursor == 'no_more')) {
      return const VideoCatalogPage([], hasMore: false);
    }
    final variables = <String, Object?>{'hotChannelId': category.id, 'page': 'brilliant', 'pcursor': ?cursor};
    Map<String, dynamic> data;
    try {
      data = await _query('brilliantTypeDataQuery', _feed, variables, cancel: cancel);
    } on RiskControl {
      if (guest == null) rethrow;
      data = await _query('brilliantTypeDataQuery', _feed, variables, cancel: cancel, useGuest: true);
    }
    return parsePage(data);
  }

  /// Feed PhotoEntity/recoPhotoEntity are distinct from the concrete detail type.
  static VideoCatalogPage parsePage(Map<String, dynamic> data) {
    final list = data['brilliantTypeData'];
    if (list is! Map || jsonInt(list['result']) != 1 || list['feeds'] is! List) {
      throw const ApiChanged('kuaishou', 'Public video list refused');
    }
    final rows = list['feeds'] as List;
    if (rows.length > 100) throw const ApiChanged('kuaishou', 'Public video row bounds');
    final result = <CatalogVideo>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map || jsonInt(row['type']) != 1 || row['photo'] is! Map) continue;
      final photo = row['photo'] as Map;
      final id = jsonString(photo['id']) ?? '';
      if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
          !seen.add(id) ||
          !const {'PhotoEntity', 'recoPhotoEntity'}.contains(photo['__typename'])) {
        continue;
      }
      final author = row['author'];
      final video = PublicWebVideo(
        site: 'kuaishou',
        id: id,
        title: jsonString(photo['caption'])?.trim() ?? '',
        cover: normalizeImageUrl(photo['coverUrl']),
        authorId: author is Map ? jsonString(author['id']) ?? '' : '',
        author: author is Map ? jsonString(author['name']) ?? '' : '',
      );
      if (video.title.isEmpty) continue;
      result.add(
        CatalogVideo(
          site: video.site,
          id: video.id,
          title: video.title,
          cover: video.cover,
          author: video.author,
          video: video,
        ),
      );
    }
    final cursor = jsonString(list['pcursor']);
    return VideoCatalogPage(
      List.unmodifiable(result),
      hasMore: result.isNotEmpty && cursor != null && cursor.isNotEmpty && cursor != 'no_more',
      nextCursor: cursor == 'no_more' ? null : cursor,
    );
  }

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    if (video.site != site || !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(video.id)) {
      throw const FormatException('Invalid selected public video');
    }
    final data = await _query(
      'visionVideoDetail',
      _detail,
      {'photoId': video.id, 'page': 'brilliant'},
      cancel: cancel,
      useGuest: guest != null,
    );
    return parseDetail(data, video);
  }

  /// A concrete normal detail, exact identity and a media URL are all required.
  static List<PublicVideoPart> parseDetail(Map<String, dynamic> data, PublicWebVideo selected) {
    final detail = data['visionVideoDetail'];
    if (detail is! Map || jsonInt(detail['status']) != 1 || detail['photo'] is! Map) {
      throw const StreamUnavailable('kuaishou', 'Public video detail unavailable');
    }
    final photo = detail['photo'] as Map;
    if (jsonString(photo['id']) != selected.id) throw const ApiChanged('kuaishou', 'Selected public video changed');
    final uri = jsonUrl(photo['photoUrl']);
    if (uri == null) throw const StreamUnavailable('kuaishou', 'Public video media unavailable');
    final milliseconds = jsonInt(photo['duration']);
    return [
      PublicVideoPart(
        id: '${selected.id}:1',
        title: selected.title,
        duration: milliseconds != null && milliseconds > 0 && milliseconds < 86400000
            ? Duration(milliseconds: milliseconds)
            : selected.duration,
        qualities: [
          PublicVideoQuality(
            id: 'default',
            label: '默认',
            url: uri.toString(),
            headers: const {'referer': 'https://www.kuaishou.com/', 'user-agent': HuyaApi.desktopUserAgent},
          ),
        ],
      ),
    ];
  }
}

const _config = 'query brilliantConfigQuery{brilliantConfig{channels{id name selected}}}';
const _feed =
    r'query brilliantTypeDataQuery($pcursor:String,$hotChannelId:String,$page:String){brilliantTypeData(pcursor:$pcursor,hotChannelId:$hotChannelId,page:$page){result pcursor feeds{type author{id name} photo{__typename ... on PhotoEntity{id caption coverUrl} ... on recoPhotoEntity{id caption coverUrl}}}}}';
const _detail =
    r'query visionVideoDetail($photoId:String,$page:String){visionVideoDetail(photoId:$photoId,page:$page){status photo{id caption duration photoUrl}}}';
