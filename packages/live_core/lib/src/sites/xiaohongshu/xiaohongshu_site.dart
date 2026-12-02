import 'dart:async';

import 'package:live_core/src/links.dart';
import 'package:live_core/src/live_area.dart';
import 'package:live_core/src/live_room.dart';
import 'package:live_core/src/live_site.dart';
import 'package:live_core/src/site_error.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_api.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_directory.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_guest.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_identity.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_room_api.dart';
import 'package:live_net/live_net.dart';

const _site = 'xiaohongshu';

/// How long a search may spend on a short link, and each of its requests
/// (3.x's search session).
const _shortLinkTimeout = Duration(seconds: 12);

/// Feed pages scanned for one keyword search result page.
const _searchFeedPages = 5;

/// The Xiaohongshu adapter (3.x's `XiaohongshuSite`, `XiaohongshuApi` and
/// `XiaohongshuLink`; parsing in [XiaohongshuApi]).
///
/// Public share-page playback keeps the existing restriction and stream URL
/// checks. Shells with a visitor bootstrap also expose native categories,
/// caller-owned cursor pages and non-secret room chat arguments (E02.16).
/// A follow still identifies this broadcast, not the streamer's next room.
/// Errors remain typed; bootstrap refusals are never disguised as offline.
final class XiaohongshuSite extends LiveSite
    with LiveSiteLinks
    implements
        LiveSiteCursorDirectoryPager,
        LiveDirectoryNotice,
        LiveSiteRoomRefresher,
        LiveSiteRecordRoomResolver,
        LivePlayUrlResolver,
        LivePlayRecoveryResolver,
        LiveSearchPaginationPolicy,
        XiaohongshuPushApi {
  /// Creates the adapter.
  new(this.http, {this.roomApi, this.guest});

  /// Transport.
  final LiveHttp http;

  /// The pure-HTTP web API (activation, room info, feed, categories and the
  /// RWP token). No browser session is involved.
  final XiaohongshuRoomApi? roomApi;

  /// Isolated official-page compatibility. Other public video sources share it.
  final XiaohongshuGuest? guest;

  Future<T> _live<T>(
    Future<T> Function(XiaohongshuRoomApi) direct,
    Future<T> Function(XiaohongshuGuest) browser,
  ) async {
    final api = roomApi;
    final compatibility = guest;
    if (api != null) {
      try {
        return await direct(api);
      } on ApiChanged {
        if (compatibility == null) rethrow;
      } on TransportFailure catch (error) {
        if (error.reason == TransportReason.cancelled || compatibility == null) rethrow;
      }
    }
    if (compatibility != null) return await browser(compatibility);
    throw const ApiChanged(_site, 'Public live capability unavailable');
  }

  @override
  Future<XiaohongshuPushIdentity> pushIdentity(String roomId, {bool refresh = false, CancelToken? cancel}) => _live(
    (api) => api.pushIdentity(roomId, refresh: refresh, cancel: cancel),
    (browser) => browser.pushIdentity(roomId, refresh: refresh, cancel: cancel),
  );

  /// Who [cookie] signs in as (the web profile's nickname). `NeedsLogin`
  /// when the cookie expired; the cookie is checked, not stored.
  Future<String> account({required String cookie}) async {
    final api = roomApi;
    if (api == null) throw UnsupportedError('Xiaohongshu account check needs the room API');
    return await api.account(cookie: cookie);
  }

  @override
  String get id => _site;

  @override
  String get name => '小红书';

  /// 3.x's `xiaohongshu_directory_scope` (text: [XiaohongshuApi.directoryScope]).
  @override
  String get directoryNoticeKey =>
      roomApi == null && guest != null ? 'xiaohongshu_guest_directory_scope' : 'xiaohongshu_directory_scope';

  @override
  bool supportsSearchPaginationFor(String keyword) {
    final text = keyword.trim();
    return text.isNotEmpty && XiaohongshuApi.roomIdFrom(text) == null && XiaohongshuApi.shortLink(text) == null;
  }

  // Requests ------------------------------------------------------------------

  /// The share page of [roomId]: a room id that is not one is `NotFound`
  /// without a request; the page is read without following redirects (it
  /// must be the page asked for).
  Future<LiveResponse> _page(String roomId) async {
    if (!XiaohongshuApi.isRoomId(roomId)) throw NotFound(_site, 'room id "$roomId" is not a Xiaohongshu room');
    try {
      return await http.send(
        LiveRequest(
          site: _site,
          url: XiaohongshuApi.roomUrl(roomId),
          headers: XiaohongshuApi.headers,
          followRedirects: false,
        ),
      );
    } on TransportFailure catch (failure) {
      if (failure.reason == TransportReason.cancelled) rethrow;
      throw NetworkFailure(_site, failure.toString());
    }
  }

  Future<XiaohongshuPage> _read(String roomId) async {
    final id = roomId.trim();
    final response = await _page(id);
    final page = XiaohongshuApi.room(response.text, requestedId: id, status: response.status);
    final api = roomApi;
    if (api == null || (page.data.restriction != null && page.data.restriction != LiveRestriction.none)) return page;
    XiaohongshuRoomData? data;
    try {
      data = await api.room(id);
    } on TransportFailure catch (error) {
      if (error.reason == TransportReason.cancelled) rethrow;
    } on ApiChanged {
      // An unavailable enrichment cannot replace a verified readable share page.
    }
    if (data == null || data.live != page.data.live) return page;
    final restriction = data.restriction ?? page.data.restriction;
    return (
      room: page.room,
      data: XiaohongshuRoomData(
        roomId: id,
        live: data.live,
        restriction: restriction,
        pullConfig: restriction == LiveRestriction.none ? data.pullConfig ?? page.data.pullConfig : null,
        displayViewers: data.displayViewers ?? page.data.displayViewers,
      ),
    );
  }

  // Directory -----------------------------------------------------------------

  /// Dynamic platform categories. The old link-only adapter remains usable
  /// in isolates and shells without a browser backend.
  @override
  Future<List<LiveCategory>> getCategories(int page, int pageSize) async {
    final api = roomApi;
    if (page != 1 || (api == null && guest == null)) return const [];
    return XiaohongshuDirectory.categories(await _live((api) => api.categories(), (browser) => browser.categories()));
  }

  String _category(LiveArea? area) {
    if (area == null) return '0';
    if (area.platform != _site || !RegExp(r'^\d{1,8}$').hasMatch(area.areaId)) {
      throw ArgumentError.value(area, 'category', 'Expected a Xiaohongshu category');
    }
    return area.areaId;
  }

  /// One request by caller-owned cursor, so refreshing or switching tabs
  /// cannot reuse another listing's cursor.
  @override
  Future<LiveDirectoryPage> getDirectoryPageAtCursor({
    required int page,
    String? cursor,
    LiveArea? category,
    CancelToken? cancel,
  }) async {
    if (cancel?.isCancelled ?? false) throw const TransportFailure(_site, TransportReason.cancelled);
    if (page < 1) throw RangeError.range(page, 1, null, 'page');
    if ((page == 1) != (cursor == null)) throw ArgumentError.value(cursor, 'cursor', 'Cursor does not match page');
    final api = roomApi;
    if (api == null && guest == null) {
      if (category != null) throw ArgumentError.value(category, 'category', 'Directory is unavailable in this shell');
      return LiveDirectoryPage(rooms: const [], page: page, hasMore: false);
    }
    final score = cursor ?? '0';
    if (score.isEmpty || score.length > 128) throw ArgumentError.value(cursor, 'cursor');
    final body = await _live(
      (api) => api.directory(category: _category(category), cursor: score, cancel: cancel),
      (browser) => browser.directory(category: _category(category), cursor: score, cancel: cancel),
    );
    if (cancel?.isCancelled ?? false) throw const TransportFailure(_site, TransportReason.cancelled);
    return XiaohongshuDirectory.page(body, page: page, cursor: score);
  }

  /// Compatibility paging (1–20), replaying cursors locally with a bounded
  /// deadline. The application's directory uses the single-request method.
  @override
  Future<LiveDirectoryPage> getDirectoryPage({int page = 1, LiveArea? category, CancelToken? cancel}) async {
    if (cancel?.isCancelled ?? false) throw const TransportFailure(_site, TransportReason.cancelled);
    if (page < 1) throw RangeError.range(page, 1, null, 'page');
    if (roomApi == null && guest == null) {
      if (category != null) throw ArgumentError.value(category, 'category', 'Directory is unavailable in this shell');
      return LiveDirectoryPage(rooms: const [], page: page, hasMore: false);
    }
    if (page > 20) throw RangeError.range(page, 1, 20, 'page');
    final owned = CancelToken();
    if (cancel != null) unawaited(cancel.whenCancelled.then((_) => owned.cancel()));
    Future<LiveDirectoryPage> replay() async {
      String? cursor;
      final shown = <String>{};
      for (var current = 1; ; current++) {
        final result = await getDirectoryPageAtCursor(page: current, cursor: cursor, category: category, cancel: owned);
        if (current == page) {
          return LiveDirectoryPage(
            rooms: result.rooms.where((room) => !shown.contains(room.roomId)),
            page: page,
            hasMore: result.hasMore,
            nextCursor: result.nextCursor,
          );
        }
        if (!result.hasMore) return LiveDirectoryPage(rooms: const [], page: page, hasMore: false);
        shown.addAll(result.rooms.map((room) => room.roomId));
        cursor = result.nextCursor;
      }
    }

    try {
      return await replay().timeout(const Duration(seconds: 45));
    } on TimeoutException {
      throw const NetworkFailure(_site, 'Directory timed out');
    } finally {
      owned.cancel();
    }
  }

  /// Public recommendations, or the explicit link-only fallback.
  @override
  Future<List<LiveRoom>> getRecommendRooms({int page = 1, int pageSize = 30}) async =>
      (await getDirectoryPage(page: page)).rooms;

  @override
  Future<List<LiveRoom>> getCategoryRooms(LiveArea category, {int page = 1, int pageSize = 30}) async =>
      roomApi == null && guest == null ? const [] : (await getDirectoryPage(page: page, category: category)).rooms;

  // Search --------------------------------------------------------------------

  /// The one room [keyword] names (3.x's exact lookup): a room id, a share
  /// page, an app deep link, or a short link followed hop by hop within
  /// `xhslink.com` (at most 12 seconds). Other keywords, and pages after
  /// the first, give nothing without a request. The room is the follow
  /// refresh's (no stream data). A room that does not exist (HTTP 404, or
  /// the page's "未找到直播间", 16-1; 3.x showed an error for the latter)
  /// gives nothing; every other failure is thrown, as in 3.x.
  @override
  Future<List<LiveRoom>> searchRooms(String keyword, {int page = 1, int pageSize = 30}) async {
    if (page < 1) throw RangeError.range(page, 1, null, 'page');
    final text = keyword.trim();
    if (text.isEmpty) return const [];
    if (page != 1 && (XiaohongshuApi.roomIdFrom(text) != null || XiaohongshuApi.shortLink(text) != null)) {
      return const [];
    }
    final roomId = XiaohongshuApi.roomIdFrom(text) ?? await _shortLinkRoom(text);
    if (roomId != null) {
      if (page != 1) return const [];
      final response = await _page(roomId);
      try {
        return [XiaohongshuApi.room(response.text, requestedId: roomId, status: response.status).room];
      } on NotFound {
        return const [];
      }
    }
    if (page > 20) throw RangeError.range(page, 1, 20, 'page');
    final api = roomApi;
    if (api == null && guest == null) return const [];
    final wanted = pageSize.clamp(1, 100);
    // With a stored login cookie the signed user search answers by keyword;
    // without one it would only be refused, so go straight to the snapshot.
    if (api?.hasLoginCookie ?? false) {
      try {
        final body = await api!.searchUsers(text, page: page, pageSize: wanted);
        final rooms = XiaohongshuDirectory.searchUsers(body, limit: wanted).rooms;
        // The user search indexes users, not room titles. An exact nickname
        // answers here; a title with no matching user falls through to the
        // square snapshot, which matches title, nickname and room id.
        if (rooms.isNotEmpty) return rooms;
      } on NeedsLogin {
        // A visitor cookie or an expired login: snapshot only.
      }
    }
    return await _searchShowcase(text, page: page, pageSize: wanted);
  }

  /// The guest search API refuses keywords (`code -104`, no permission), but
  /// the square feed is public. The feed has no keyword parameter, so search
  /// five feed pages per result page and filter by title, streamer name and
  /// room id. This is a snapshot, not a complete index.
  Future<List<LiveRoom>> _searchShowcase(String keyword, {required int page, required int pageSize}) async {
    final wanted = pageSize.clamp(1, 100);
    final needle = keyword.trim().toLowerCase();
    final found = <LiveRoom>[];
    String? cursor;
    final lastPage = page * _searchFeedPages;
    for (var current = 1; current <= lastPage; current++) {
      final result = await getDirectoryPageAtCursor(page: current, cursor: cursor);
      if (current <= (page - 1) * _searchFeedPages) {
        if (!result.hasMore) return const [];
        cursor = result.nextCursor;
        continue;
      }
      found.addAll(XiaohongshuDirectory.matching(result.rooms, needle, limit: wanted - found.length));
      if (found.length >= wanted) return List.unmodifiable(found);
      if (!result.hasMore) break;
      cursor = result.nextCursor;
    }
    return List.unmodifiable(found);
  }

  /// The room a short link [text] leads to, in a session of its own.
  Future<String?> _shortLinkRoom(String text) async {
    final start = XiaohongshuApi.shortLink(text);
    if (start == null) return null;
    final session = ShortLinkSession(http, timeout: _shortLinkTimeout, site: _site);
    try {
      return await _follow(start, session).timeout(_shortLinkTimeout, onTimeout: () => null);
    } finally {
      session.close();
    }
  }

  /// Follows [start] one redirect at a time without fetching any target:
  /// a room link ends it, another short link is the next hop, anything
  /// else (the home page, a note, a profile, another site) is no room.
  Future<String?> _follow(Uri start, ShortLinkSession session) async {
    Uri? current = start;
    while (current != null && !session.isClosed) {
      final response = await session.get(current, headers: XiaohongshuApi.headers);
      if (session.isClosed || response == null) return null;
      final target = XiaohongshuApi.shortLinkHop(
        current,
        status: response.status,
        locations: response.headers['location'],
      );
      if (target == null) return null;
      final roomId = XiaohongshuApi.roomIdFrom(target.toString());
      if (roomId != null) return roomId;
      current = XiaohongshuApi.shortLink(target.toString());
    }
    return null;
  }

  // Rooms ---------------------------------------------------------------------

  /// The room with the page's data (the stream is read from it).
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    final page = await _read(roomId);
    return page.room.copyWith(
      data: page.data,
      danmakuData: roomApi == null ? null : XiaohongshuDanmakuArgs(roomId: page.room.roomId),
    );
  }

  /// Follow-card refresh: the same one request, without stream data (3.x).
  @override
  Future<LiveRoom> getRoomDetailForRefresh({required String roomId}) async => (await _read(roomId)).room;

  /// Room entry's answer, checked as 3.x did: a room that is not ended must
  /// be playable (see [XiaohongshuApi.playable]); an ended room is returned
  /// as it is.
  @override
  Future<LiveRoom> getRoomDetailForRecording({required String roomId}) async {
    final page = await _read(roomId);
    if (!page.room.isExplicitlyOfflineNow) XiaohongshuApi.playable(page.data);
    return page.room.copyWith(data: page.data);
  }

  /// Whether the room is live; a state the page does not name is
  /// `ApiChanged` (3.x's "schema").
  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    final room = (await _read(roomId)).room;
    if (room.isLiveStatusPending) throw ApiChanged(_site, 'share page $roomId: state not known');
    return room.isLiveNow;
  }

  // Streams -------------------------------------------------------------------

  /// The qualities of the stream [detail] carries (a room without it, like
  /// a search card, is read first): one per `quality_type` (16-3). A room
  /// known to be offline has none (`StreamUnavailable`, without a request;
  /// 3.x listed nothing).
  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async =>
      XiaohongshuApi.qualities(XiaohongshuApi.playable(await _data(detail, fresh: false)));

  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async =>
      (await resolvePlayUrlsRaw(detail: detail, quality: quality)).urls;

  /// The lines of [quality] in the stream [detail] carries; a 3.x quality
  /// id (`h264:HD`) plays its quality now ([XiaohongshuApi.qualityIdFromLegacy]).
  @override
  Future<LivePlayUrlResolution> resolvePlayUrlsRaw({
    required LiveRoom detail,
    required LivePlayQuality quality,
  }) async => XiaohongshuApi.resolution(XiaohongshuApi.playable(await _data(detail, fresh: false)), quality);

  /// Recovery reads the page again, as 3.x did; the quality must still be
  /// there (no silent switch).
  @override
  Future<LivePlayUrlResolution> resolvePlayUrlsForRecoveryRaw({
    required LiveRoom detail,
    required LivePlayQuality quality,
  }) async => XiaohongshuApi.resolution(XiaohongshuApi.playable(await _data(detail, fresh: true)), quality);

  /// The data [detail] carries for its own room or, when it has none (or
  /// [fresh]), the page's now. A room known to be offline is
  /// `StreamUnavailable` without a request.
  Future<XiaohongshuRoomData> _data(LiveRoom detail, {required bool fresh}) async {
    if (detail.platform != _site) throw ArgumentError.value(detail.platform, 'detail', 'not a Xiaohongshu room');
    if (detail.isExplicitlyOfflineNow) throw StreamUnavailable(_site, 'room ${detail.roomId} has ended');
    if (!fresh) {
      if (detail.data case final XiaohongshuRoomData data when data.roomId == detail.roomId) return data;
    }
    return (await _read(detail.roomId)).data;
  }

  // Links ---------------------------------------------------------------------

  /// A share page (see [XiaohongshuApi.webRoomId]).
  @override
  String? roomIdFromUrl(String url) => XiaohongshuApi.webRoomId(url);

  /// `xhslink.com` short links.
  @override
  bool needsResolving(String url) => XiaohongshuApi.shortLink(url) != null;

  /// Follows the short link within `xhslink.com` (3.x); only a room of this
  /// platform ends it, so a hop elsewhere is not handed to other platforms.
  @override
  Future<LinkResolution?> resolveUrl(String url, ShortLinkSession session) async {
    final start = XiaohongshuApi.shortLink(url);
    if (start == null) return null;
    final roomId = await _follow(start, session);
    return roomId == null ? null : LinkRoom(roomId);
  }

  /// Rooms of `xhsdiscover://live_audience` deep links in a share text.
  @override
  Iterable<String> roomIdsInShareText(String text) => XiaohongshuApi.shareTextRoomIds(text);
}
