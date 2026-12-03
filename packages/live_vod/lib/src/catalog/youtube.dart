import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_media_probe.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';

/// Ordinary videos and genuine Shorts from the official Gaming destination.
/// Curated shelves are finite snapshots, not a substitute search/trending API.
final class YouTubeVideoCatalog
    implements VideoCatalogSource, PublicVideoSource, LiveDirectoryNotice, RefreshableVideoCatalogSource {
  /// Shares only the app's anonymous HTTP/proxy transport with the live adapter.
  new(this.http, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Injected app transport; no account provider or developer API key is needed.
  final LiveHttp http;
  final DateTime Function() _now;
  _YouTubeSnapshot? _snapshot;
  int _cacheEpoch = 0;
  int _generation = 0;

  /// A manual reload retires discovery snapshots, never current playback.
  @override
  void invalidate() {
    _cacheEpoch++;
    _snapshot = null;
  }

  @override
  String get site => SiteIds.youtube;
  @override
  String get directoryNoticeKey => 'video_catalog_youtube_gaming_scope';

  void _check(CancelToken? cancel, {int? epoch}) {
    if ((cancel?.isCancelled ?? false) || epoch != null && epoch != _cacheEpoch) {
      throw const TransportFailure('youtube', TransportReason.cancelled);
    }
  }

  Future<LiveResponse> _send(LiveRequest request) async {
    _check(request.cancel);
    LiveResponse response;
    try {
      response = await http.send(request);
    } on TransportFailure catch (error) {
      throw TransportFailure(site, error.reason, 'Official public video request failed');
    }
    _check(request.cancel);
    if (response.status == 401) throw NeedsLogin(site, 'Selected video requires login');
    if (const {403, 412, 429}.contains(response.status)) {
      throw RiskControl(site, detail: 'Public video request refused');
    }
    if (response.status == 404) throw NotFound(site, 'Public video page unavailable');
    if (response.status != 200) throw NetworkFailure(site, 'Public video HTTP ${response.status}');
    if (response.bytes.isEmpty || response.bytes.length > 8388608) {
      throw ApiChanged(site, 'Public video response bounds');
    }
    if (response.url.scheme != 'https' || response.url.host != 'www.youtube.com') {
      throw RiskControl(site, detail: 'Official page left its public origin');
    }
    return response;
  }

  Future<_YouTubeSnapshot> _load({CancelToken? cancel}) async {
    final epoch = _cacheEpoch;
    final response = await _send(
      LiveRequest(
        site: site,
        url: Uri.https('www.youtube.com', '/gaming'),
        headers: YouTubeApi.pageHeaders(''),
        followRedirects: false,
        cancel: cancel,
      ),
    );
    final parsed = _parse(response.text);
    _check(cancel, epoch: epoch);
    final next = _YouTubeSnapshot('yt-${++_generation}', _now(), parsed.categories, parsed.items);
    _snapshot = next;
    return next;
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async =>
      (await _load(cancel: cancel)).categories;

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    _check(cancel);
    if (category.site != site || category.parent != 'gaming' || page < 1 || page > 10000) {
      throw const FormatException('Invalid official video category');
    }
    var snapshot = _snapshot;
    if (page == 1) {
      final age = snapshot == null ? null : _now().difference(snapshot.at);
      if (age == null || age.isNegative || age >= const Duration(minutes: 2)) snapshot = await _load(cancel: cancel);
    }
    if (snapshot == null || !snapshot.categories.any((row) => row.key == category.key)) {
      throw ApiChanged(site, 'Selected official video shelf changed');
    }
    final offset = (page - 1) * 20;
    if (page > 1 && cursor != '${snapshot.key}:$offset:${category.id}') {
      throw StreamUnavailable(site, 'Official video snapshot expired; refresh');
    }
    final all = snapshot.items[category.id]!;
    final end = (offset + 20).clamp(0, all.length);
    return VideoCatalogPage(
      offset >= end ? const [] : List.unmodifiable(all.sublist(offset, end)),
      hasMore: end < all.length,
      nextCursor: end < all.length ? '${snapshot.key}:$end:${category.id}' : null,
    );
  }

  /// Website shelf identities are local selection keys, never invented API ids.
  static List<VideoCatalogCategory> parseCategories(String html) => _parse(html).categories;

  /// Projects only cards belonging to this exact website shelf/mode.
  static List<CatalogVideo> parseItems(String html, VideoCatalogCategory category) {
    if (category.site != SiteIds.youtube || category.parent != 'gaming') throw const FormatException('Invalid shelf');
    return _parse(html).items[category.id] ?? const [];
  }

  static ({List<VideoCatalogCategory> categories, Map<String, List<CatalogVideo>> items}) _parse(String html) {
    if (html.length > 8388608) throw const ApiChanged('youtube', 'Public catalog response bounds');
    final data = YouTubeApi.watchPage(html).data;
    final contents = data['contents'];
    if (contents is! Map) throw const ApiChanged('youtube', 'Official Gaming destination unavailable');
    final categories = <VideoCatalogCategory>[];
    final items = <String, List<CatalogVideo>>{};
    final priority = <String>{};
    void shelf(String title, bool shorts, Iterable<Map<String, dynamic>> rows, {bool trending = false}) {
      if (title.isEmpty || title.runes.length > 160) return;
      final videos = <CatalogVideo>[];
      final seen = <String>{};
      for (final row in rows) {
        final video = _card(row, shorts: shorts);
        if (video != null && seen.add(video.id)) videos.add(video);
        if (videos.length >= 200) break;
      }
      if (videos.isEmpty) return;
      final id = sha256.convert(utf8.encode('${shorts ? 'shorts' : 'videos'}:$title')).toString().substring(0, 24);
      if (items.containsKey(id)) {
        final previous = items[id]!;
        final ids = previous.map((row) => row.id).toSet();
        items[id] = List.unmodifiable([...previous, ...videos.where((row) => ids.add(row.id))].take(200));
        return;
      }
      categories.add(
        VideoCatalogCategory(site: SiteIds.youtube, id: id, parent: 'gaming', name: shorts ? 'Shorts · $title' : title),
      );
      items[id] = List.unmodifiable(videos);
      if (trending) priority.add(id);
    }

    for (final row in _all(contents, 'horizontalCardListRenderer')) {
      final header = _map(_map(row['header'])['richListHeaderRenderer']);
      final title = _text(header['title']);
      final endpoint = _map(header['endpoint']);
      final path = _map(_map(endpoint['commandMetadata'])['webCommandMetadata'])['url'];
      shelf(title, false, _all(row['cards'], 'videoCardRenderer'), trending: path == '/gaming/trending');
    }
    for (final row in _all(contents, 'shelfRenderer')) {
      shelf(_text(row['title']), false, _all(row['content'], 'videoRenderer'));
    }
    for (final row in _all(contents, 'reelShelfRenderer')) {
      shelf(_text(row['title']), true, [
        ..._all(row['items'], 'shortsLockupViewModel'),
        ..._all(row['items'], 'reelItemRenderer'),
      ]);
    }
    categories.sort((a, b) => (priority.contains(b.id) ? 1 : 0).compareTo(priority.contains(a.id) ? 1 : 0));
    if (categories.isEmpty || categories.length > 40) {
      throw const ApiChanged('youtube', 'No verified official video shelves');
    }
    return (categories: List.unmodifiable(categories), items: Map.unmodifiable(items));
  }

  static CatalogVideo? _card(Map<String, dynamic> row, {required bool shorts}) {
    final command = shorts ? _map(_map(row['onTap'])['innertubeCommand']) : _map(row['navigationEndpoint']);
    final endpoint = _map(command[shorts ? 'reelWatchEndpoint' : 'watchEndpoint']);
    final id = jsonString(shorts ? endpoint['videoId'] ?? row['videoId'] : row['videoId']) ?? '';
    if (!YouTubeApi.isVideoId(id)) return null;
    if (!shorts && endpoint['videoId'] != id) return null;
    if (shorts && endpoint.isEmpty && _map(row['navigationEndpoint'])['reelWatchEndpoint'] is! Map) return null;
    if (!shorts) {
      if (row['isLive'] == true || row['upcomingEventData'] != null) return null;
      for (final overlay in _all(row['thumbnailOverlays'], 'thumbnailOverlayTimeStatusRenderer')) {
        if (const {'LIVE', 'UPCOMING'}.contains(overlay['style'])) return null;
      }
    }
    final title = shorts
        ? _text(_map(row['overlayMetadata'])['primaryText']).ifEmpty(_text(row['headline']))
        : _text(row['title']);
    if (title.isEmpty || title.runes.length > 1024) return null;
    final duration = shorts ? Duration.zero : _duration(_text(row['lengthText']));
    final author = _text(row['bylineText'] ?? row['shortBylineText'] ?? row['ownerText']);
    final owners = _all(row['bylineText'] ?? row['shortBylineText'] ?? row['ownerText'], 'browseEndpoint');
    final authorId =
        owners.map((owner) => jsonString(owner['browseId']) ?? '').where(YouTubeApi.isChannelId).firstOrNull ?? '';
    final image = shorts ? row['thumbnailViewModel'] ?? row['thumbnail'] : row['thumbnail'];
    final cover = _image(image);
    final video = PublicWebVideo(
      site: SiteIds.youtube,
      id: id,
      title: title,
      authorId: authorId,
      author: author,
      cover: cover,
      duration: duration,
      pageSource: shorts ? 'shorts' : 'videos',
    );
    return CatalogVideo(
      site: SiteIds.youtube,
      id: id,
      title: title,
      video: video,
      author: author,
      cover: cover,
      duration: duration,
    );
  }

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    _check(cancel);
    if (video.site != site || !YouTubeApi.isVideoId(video.id)) {
      throw const FormatException('Invalid selected public video');
    }
    final response = await _send(
      LiveRequest(
        site: site,
        url: Uri.parse(YouTubeLink.videoUrl(video.id)),
        headers: YouTubeApi.pageHeaders(video.id),
        followRedirects: false,
        cancel: cancel,
      ),
    );
    final page = YouTubeApi.watchPage(response.text);
    // A known website restriction ends selection. Another client must not be
    // used to bypass sign-in, age, paid/private or regional refusals.
    _status(page.player);
    _identity(page.player, video.id);
    var player = page.player;
    if (_formats(player).isEmpty) {
      final current = await _send(
        LiveRequest.json(
          site: site,
          url: YouTubeApi.playerUrl(page.apiKey),
          json: YouTubeApi.playerBody(video.id),
          headers: YouTubeApi.playerHeaders(video.id),
          cancel: cancel,
        ),
      );
      Object? value;
      try {
        value = jsonDecode(current.text);
      } on FormatException {
        throw ApiChanged(site, 'Official player shape changed');
      }
      if (value is! Map<String, dynamic>) throw ApiChanged(site, 'Official player shape changed');
      player = value;
      _status(player);
      _identity(player, video.id);
    }
    final formats = _formats(player);
    if (formats.isEmpty) throw StreamUnavailable(site, 'No permitted clear MP4 format in the official player');
    final selected = formats.first;
    final media = await probePublicMp4(
      http,
      site: site,
      url: selected.url,
      allowed: mediaAllowed,
      headers: (_) => YouTubeApi.mediaHeaders(video.id),
      cancel: cancel,
    );
    _check(cancel);
    final details = _map(player['videoDetails']);
    final seconds = jsonInt(details['lengthSeconds']);
    return [
      PublicVideoPart(
        id: '${video.id}:1',
        title: jsonString(details['title']) ?? video.title,
        duration: seconds != null && seconds > 0 && seconds <= 172800 ? Duration(seconds: seconds) : video.duration,
        qualities: [
          PublicVideoQuality(
            id: selected.id,
            label: selected.label,
            url: media.url.toString(),
            headers: media.headers,
            codec: selected.codec,
          ),
        ],
      ),
    ];
  }

  static void _identity(Map<String, dynamic> player, String id) {
    final details = _map(player['videoDetails']);
    if (details['videoId'] != id) throw const ApiChanged('youtube', 'Selected public video changed');
    if (details['isLive'] == true || details['isUpcoming'] == true) {
      throw const StreamUnavailable('youtube', 'Selected item is not an ordinary video');
    }
  }

  static void _status(Map<String, dynamic> player) {
    final status = _map(player['playabilityStatus']);
    final code = status['status'];
    if (const {'LOGIN_REQUIRED', 'AGE_CHECK_REQUIRED', 'CONTENT_CHECK_REQUIRED'}.contains(code)) {
      throw const NeedsLogin('youtube', 'Selected public video requires login or age verification');
    }
    if (code == 'ERROR') throw const NotFound('youtube', 'Selected public video unavailable');
    if (code == 'UNPLAYABLE' || code == 'LIVE_STREAM_OFFLINE') {
      throw const StreamUnavailable('youtube', 'Selected public video is restricted');
    }
    if (code != 'OK') throw const ApiChanged('youtube', 'Official player did not initialize');
  }

  /// Only this exact official media path may enter the native player.
  static bool mediaAllowed(Uri uri) =>
      uri.scheme == 'https' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      uri.host.endsWith('.googlevideo.com') &&
      uri.path == '/videoplayback';

  static List<({String id, String label, Uri url, String? codec, int height})> _formats(Map<String, dynamic> player) {
    final result = <({String id, String label, Uri url, String? codec, int height})>[];
    final rows = _map(player['streamingData'])['formats'];
    if (rows is! List || rows.length > 100) return result;
    for (final raw in rows) {
      final row = _map(raw);
      final mime = jsonString(row['mimeType']) ?? '';
      if (!mime.startsWith('video/mp4') ||
          !mime.contains('mp4a') ||
          row['signatureCipher'] != null ||
          row['cipher'] != null) {
        continue;
      }
      final uri = Uri.tryParse(jsonString(row['url']) ?? '');
      final itag = jsonInt(row['itag']);
      final height = jsonInt(row['height']);
      if (uri == null ||
          !mediaAllowed(uri) ||
          itag == null ||
          itag < 1 ||
          height == null ||
          height < 1 ||
          height > 8640) {
        continue;
      }
      final label = jsonString(row['qualityLabel']) ?? '${height}p';
      final codec = mime.contains('avc1')
          ? 'avc'
          : mime.contains('av01')
          ? 'av1'
          : mime.contains('hvc1') || mime.contains('hev1')
          ? 'hevc'
          : null;
      result.add((id: '$itag', label: label, url: uri, codec: codec, height: height));
    }
    result.sort((a, b) => b.height.compareTo(a.height));
    return result;
  }
}

final class _YouTubeSnapshot {
  const new(this.key, this.at, this.categories, this.items);
  final String key;
  final DateTime at;
  final List<VideoCatalogCategory> categories;
  final Map<String, List<CatalogVideo>> items;
}

Map<String, dynamic> _map(Object? value) => value is Map ? Map<String, dynamic>.from(value) : const {};
String _text(Object? value) {
  if (value is String) return value.trim();
  final map = _map(value);
  if (map['simpleText'] is String) return (map['simpleText'] as String).trim();
  if (map['content'] is String) return (map['content'] as String).trim();
  final runs = map['runs'];
  return runs is List ? runs.map((run) => jsonString(_map(run)['text']) ?? '').join().trim() : '';
}

Iterable<Map<String, dynamic>> _all(Object? value, String key) sync* {
  final pending = <Object?>[value];
  var remaining = 250000;
  while (pending.isNotEmpty) {
    if (--remaining <= 0) throw const ApiChanged('youtube', 'Official catalog traversal bounds');
    final current = pending.removeLast();
    if (current is Map) {
      if (current[key] is Map) yield _map(current[key]);
      pending.addAll(current.values.toList().reversed);
    } else if (current is List) {
      pending.addAll(current.reversed);
    }
  }
}

Duration _duration(String value) {
  if (!RegExp(r'^\d{1,3}:\d{2}(?::\d{2})?$').hasMatch(value)) return Duration.zero;
  var seconds = 0;
  for (final part in value.split(':')) {
    seconds = seconds * 60 + int.parse(part);
  }
  return Duration(seconds: seconds);
}

String _image(Object? value) {
  final pending = <Object?>[value];
  var remaining = 200;
  var best = '';
  var width = -1;
  while (pending.isNotEmpty && remaining-- > 0) {
    final current = pending.removeLast();
    if (current is Map) {
      final uri = Uri.tryParse(jsonString(current['url']) ?? '');
      final size = jsonInt(current['width']) ?? 0;
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.userInfo.isEmpty &&
          uri.port == 443 &&
          (uri.host.endsWith('.ytimg.com') ||
              uri.host.endsWith('.ggpht.com') ||
              uri.host.endsWith('.googleusercontent.com')) &&
          size > width) {
        best = uri.toString();
        width = size;
      }
      pending.addAll(current.values);
    } else if (current is List) {
      pending.addAll(current);
    }
  }
  return best;
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
