import 'package:live_core/src/audience.dart';
import 'package:live_core/src/json.dart';
import 'package:live_core/src/live_area.dart';
import 'package:live_core/src/live_room.dart';
import 'package:live_core/src/live_site.dart';
import 'package:live_core/src/site_error.dart';
import 'package:live_core/src/sites/tiktok/tiktok_api.dart';
import 'package:live_net/live_net.dart';
import 'package:meta/meta.dart';

/// App-owned official-page operations. Workers retain the existing HTTP API.
abstract interface class TikTokGuest {
  /// Current official drawer, not static navigation or inferred room tags.
  Future<List<LiveCategory>> categories({CancelToken? cancel});

  /// A current permitted feed; continuation remains owned by the operation.
  Future<LiveDirectoryPage> directory({int page = 1, LiveArea? category, CancelToken? cancel});

  /// A fresh same-room official SDK socket capability; never persisted.
  Future<TikTokSocketSeed> bootstrap(TikTokDanmakuArgs room, {CancelToken? cancel});
}

/// Ephemeral official SDK transport capability. This type intentionally has no
/// JSON or diagnostic representation of its URI, cookies or security query.
@immutable
final class TikTokSocketSeed {
  /// Validates identity, endpoint and header bounds before native transport.
  factory({
    required String username,
    required String liveRoomId,
    required String location,
    required Map<String, String> headers,
  }) {
    final account = TikTokLink.normalizeUsername(username);
    final room = TikTokLink.normalizeLiveRoomId(liveRoomId);
    final uri = Uri.tryParse(location);
    if (account == null ||
        room == null ||
        location.length > 16384 ||
        uri == null ||
        uri.scheme != 'wss' ||
        !TikTokGuestApi.isAllowedWebcastSocketHost(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        (uri.hasPort && uri.port != 443) ||
        uri.path != '/webcast/im/ws_proxy/ws_reuse_supplement/' ||
        (uri.queryParametersAll['room_id']?.length != 1 || uri.queryParameters['room_id'] != room)) {
      throw const ApiChanged('tiktok', 'Invalid official guest socket context');
    }
    final allowed = <String, String>{};
    for (final entry in headers.entries) {
      final key = entry.key.toLowerCase();
      if (!const {'cookie', 'user-agent', 'origin', 'referer'}.contains(key) ||
          entry.value.length > 16384 ||
          entry.value.contains(RegExp(r'[\r\n]'))) {
        throw const ApiChanged('tiktok', 'Invalid guest transport headers');
      }
      allowed[key] = entry.value;
    }
    if (allowed['origin'] != 'https://www.tiktok.com' ||
        RegExp(
          r'(?:^|;)\s*(?:sessionid|sessionid_ss|sid_tt|sid_guard)\s*=',
          caseSensitive: false,
        ).hasMatch(allowed['cookie'] ?? '')) {
      throw const ApiChanged('tiktok', 'Guest profile ownership unavailable');
    }
    return TikTokSocketSeed._(account, room, uri, Map.unmodifiable(allowed));
  }
  const new _(this.username, this.liveRoomId, this.socket, this.headers);

  /// Public account identity only.
  final String username;

  /// Exact broadcast binding.
  final String liveRoomId;

  /// Fresh signed SDK URI; never log it or copy it into room/history data.
  final Uri socket;

  /// Private guest headers; never use a default-profile cookie manager.
  final Map<String, String> headers;
}

/// Pure bounded projections of current official drawer/feed responses.
abstract final class TikTokGuestApi {
  static final RegExp _webcastHostPattern = RegExp(
    r'^webcast(?:[a-z0-9-]{0,48}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?)?\.tiktok\.com$',
  );

  /// Whether [host] is an official TikTok webcast feed/drawer HTTPS host
  /// (`www.tiktok.com` or a regional `webcast*.tiktok.com` host).
  static bool isAllowedWebcastHost(String host) {
    final normalized = host.trim().toLowerCase();
    return normalized == 'www.tiktok.com' || _webcastHostPattern.hasMatch(normalized);
  }

  /// Whether [host] is an official TikTok webcast WebSocket host
  /// (e.g. `webcast-ws.us.tiktok.com` or a regional `webcast*.tiktok.com` host).
  static bool isAllowedWebcastSocketHost(String host) {
    final normalized = host.trim().toLowerCase();
    return _webcastHostPattern.hasMatch(normalized);
  }

  /// Namespaces are part of an area's identity; the same tag in another
  /// official context is a different request, not a channel id.
  static const kinds = {'gaming', 'lifestyle', 'action'};

  /// A public tag is an identity, never an address or query fragment.
  static bool validTag(String value) =>
      value.isNotEmpty &&
      value.runes.length <= 128 &&
      !value.contains(RegExp(r'[/\\?#\x00-\x1f\x7f]')) &&
      value.trim() == value;

  /// A scene-2 drawer, already prepared by the official SDK.
  static List<LiveCategory> categories(Map<String, dynamic> value) {
    if (value['kind'] != 'categories' || value['groups'] is! List) {
      throw const ApiChanged('tiktok', 'Official drawer missing');
    }
    final groups = value['groups'] as List;
    if (groups.length > 10) throw const ApiChanged('tiktok', 'Official drawer bounds');
    if (groups.isEmpty) return const [];
    final result = <LiveCategory>[];
    final seen = <String>{};
    for (final group in groups) {
      if (group is! Map) continue;
      final kind = jsonString(group['kind']) ?? '';
      final name = jsonString(group['name'])?.trim() ?? '';
      final rows = group['items'];
      if (!kinds.contains(kind) || name.isEmpty || rows is! List || rows.length > 512) continue;
      final children = <LiveArea>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final tag = jsonString(row['id']) ?? '';
        final label = jsonString(row['name'])?.trim() ?? '';
        if (!validTag(tag) || label.isEmpty || label.runes.length > 120 || !seen.add('$kind:$tag')) continue;
        children.add(
          LiveArea(
            platform: 'tiktok',
            areaType: kind,
            typeName: name,
            areaId: tag,
            areaName: label,
            areaPic: normalizeImageUrl(row['cover']),
            shortName: kind == 'gaming' ? tag.replaceAll(RegExp(r'\s+'), '_') : tag,
          ),
        );
      }
      if (children.isNotEmpty) result.add(LiveCategory(id: kind, name: name, children: children));
    }
    if (result.isEmpty) throw const ApiChanged('tiktok', 'Official drawer empty or unavailable');
    return List.unmodifiable(result);
  }

  /// Lossless account/broadcast identities and actual allowed live rows only.
  static LiveDirectoryPage directory(Map<String, dynamic> value, {required int page}) {
    if (value['kind'] != 'directory' || value['rooms'] is! List) {
      throw const ApiChanged('tiktok', 'Official feed missing');
    }
    final rows = value['rooms'] as List;
    if (rows.length > 100) throw const ApiChanged('tiktok', 'Official feed row bounds');
    final result = <LiveRoom>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final username = TikTokLink.normalizeUsername(jsonString(row['username']) ?? '');
      final room = TikTokLink.normalizeLiveRoomId(jsonString(row['roomId']) ?? '');
      if (username == null || room == null || row['status'] != 2 || !seen.add(username)) continue;
      final online = jsonString(row['online']) ?? '';
      final nick = jsonString(row['nickname'])?.trim() ?? '';
      final title = jsonString(row['title'])?.trim() ?? '';
      result.add(
        LiveRoom(
          platform: 'tiktok',
          roomId: username,
          userId: jsonString(row['ownerId']),
          nick: String.fromCharCodes(nick.runes.take(120)),
          title: String.fromCharCodes(title.runes.take(512)),
          cover: normalizeImageUrl(row['cover']),
          avatar: normalizeImageUrl(row['avatar']),
          watching: online,
          onlineViewers: online,
          audienceMetricType: AudienceMetricType.onlineViewers,
          liveStatus: LiveStatus.live,
          broadcastId: room,
          link: TikTokApi.roomUrl(username),
          restriction: row['ageRestricted'] == true ? LiveRestriction.adult : LiveRestriction.none,
          danmakuData: row['ageRestricted'] == true ? null : TikTokDanmakuArgs(username: username, liveRoomId: room),
        ),
      );
    }
    if (rows.isNotEmpty && result.isEmpty) throw const ApiChanged('tiktok', 'Official room identity contract changed');
    return LiveDirectoryPage(rooms: List.unmodifiable(result), page: page, hasMore: value['hasMore'] == true);
  }
}
