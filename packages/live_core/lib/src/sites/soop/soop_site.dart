import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:live_core/src/links.dart';
import 'package:live_core/src/live_area.dart';
import 'package:live_core/src/live_room.dart';
import 'package:live_core/src/live_site.dart';
import 'package:live_core/src/play_line.dart';
import 'package:live_core/src/site_error.dart';
import 'package:live_core/src/sites/soop/soop_api.dart';
import 'package:live_net/live_net.dart';

const _site = 'soop';

/// Where the catalog, area lists and search are answered.
const _search = 'sch.sooplive.com';

/// Where the player API and the recommendations are answered.
const _live = 'live.sooplive.com';

/// Where streamers' stations are answered (7-5).
const _station = 'chapi.sooplive.com';

/// More catalog pages than the platform has ever had (5 of 120 in 2026-09),
/// so a server that never says "no more" cannot loop the catalog.
const _maxCategoryPages = 20;

final RegExp _controlCharacters = RegExp(r'[\u0000-\u001F\u007F]');

/// Streamer ids (3.x's link rule): letters, digits, `_` and `-`.
final RegExp _roomIdPattern = RegExp(r'^[a-zA-Z0-9_-]+$');

/// Hosts of SOOP pages: current `sooplive.com`, legacy `sooplive.co.kr` and
/// the former `afreecatv.com`, which SOOP's own search answers still link to
/// (`url`: `http://afreecatv.com/<id>`, S04; 7-7).
const _hosts = ['sooplive.com', 'sooplive.co.kr', 'afreecatv.com'];

/// SOOP app links in a share text (7-9): `sooplive://…` up to the first
/// space, quote or bracket.
final RegExp _appLinks = RegExp(r'''sooplive://[^\s<>"'()\[\]{}，。！？、；：）》」』”’]+''', caseSensitive: false);

/// First path segments that are pages there, not streamers (besides
/// [RoomPaths.reservedSegments]).
const _pages = {'live', 'vod', 'main', 'my', 'all', 'player'};

/// The SOOP (formerly AfreecaTV) adapter (3.x's `SoopSite`; parsing in
/// [SoopApi]).
///
/// Every request goes as `soop`, so the app routes the whole platform
/// through its proxy setting; it carries 3.x's API headers and the user's
/// cookie when one is stored (3.x sent it with every request, the media and
/// the danmaku connection). The room page's `player_live_api` answer holds
/// everything streams need; room entry also reads the streamer's station
/// (profile, viewers, unknown streamers; 7-5). A stream is the assigned
/// playlist with a key (`aid`) asked for per quality. Restricted broadcasts
/// (age, password, subscribers) are live rooms marked with the
/// restriction; asking for their stream explains it. Failures are
/// `SiteError`s; nothing is disguised as an offline room.
final class SoopSite extends LiveSite
    with LiveSiteLinks
    implements
        LiveSiteRoomRefresher,
        LiveSiteRecordRoomResolver,
        LivePlayUrlResolver,
        LivePlayRecoveryResolver,
        LiveSiteFollowBatchRefresher,
        LiveSiteFollowBatchPolicy {
  /// Creates the adapter. [_cookies] holds the user's cookie, if any; [now]
  /// (the cover's cache buster) is injectable for tests.
  new(
    this.http, {
    this._cookies,
    DateTime Function()? now,
    String Function()? language,
    this.cdnCandidates = SoopApi.webCdns,
    this.followSnapshotTimeout = const Duration(seconds: 3),
  }) : _now = now ?? DateTime.now,
       _language = language ?? (() => '');

  /// Transport.
  final LiveHttp http;

  final CookieVault? _cookies;
  final DateTime Function() _now;
  final String Function() _language;

  /// Independent bound for the optional read-only account snapshot.
  final Duration followSnapshotTimeout;
  Future<Map<String, LiveRoom>>? _favoriteFetch;
  (String, String)? _favoriteSession;

  @override
  int? get maxFollowBatchSize => null;

  @override
  Future<Map<String, LiveRoom>> refreshFollowBatch(List<LiveRoom> rooms) async {
    final cookie = _cookie();
    if (cookie.isEmpty) return const {};
    final eligible = <String, LiveRoom>{
      for (final room in rooms)
        if (room.platform == _site && _roomIdPattern.hasMatch(room.roomId.trim())) room.identityKey: room,
    };
    if (eligible.length < 2) return const {};
    final language = _language();
    final snapshot = await _favoriteSnapshot(cookie, language);
    if (_cookie() != cookie || _language() != language) throw const TransportFailure(_site, TransportReason.cancelled);
    return {
      for (final MapEntry(:key, :value) in eligible.entries)
        if (snapshot[key] case final fresh?
            when !(value.effectiveLiveStatus == LiveStatus.banned && fresh.effectiveLiveStatus == LiveStatus.offline))
          key: value.mergeFrom(fresh),
    };
  }

  Future<Map<String, LiveRoom>> _favoriteSnapshot(String cookie, String language) {
    final session = (cookie, language);
    if (_favoriteSession == session && _favoriteFetch != null) return _favoriteFetch!;
    _favoriteSession = session;
    late final Future<Map<String, LiveRoom>> future;
    future = () async {
      final cancel = CancelToken();
      final timer = Timer(followSnapshotTimeout, cancel.cancel);
      try {
        final response = await Future.any([
          _send(
            LiveRequest(
              site: _site,
              url: Uri.https('myapi.sooplive.com', '/api/favorite'),
              headers: SoopApi.apiHeaders(cookie: cookie, language: language),
              timeout: followSnapshotTimeout,
              cancel: cancel,
            ),
          ),
          cancel.whenCancelled.then<LiveResponse>((_) => throw const TransportFailure(_site, TransportReason.timeout)),
        ]);
        if (_cookie() != cookie || _language() != language) {
          throw const TransportFailure(_site, TransportReason.cancelled);
        }
        return SoopApi.favoriteBackfill(response.text, now: _now(), status: response.status);
      } finally {
        timer.cancel();
        cancel.cancel();
        if (identical(_favoriteFetch, future)) _favoriteFetch = null;
      }
    }();
    return _favoriteFetch = future;
  }

  /// Additional official CDN types to resolve (bounded, three requests at once).
  /// An empty list preserves the single-assignment fixture contract.
  final List<String> cdnCandidates;

  @override
  String get id => _site;

  @override
  String get name => 'SOOP直播';

  // Requests ------------------------------------------------------------------

  /// The user's cookie ('' when signed out), control characters removed.
  String _cookie() => (_cookies?.cookieFor(_site) ?? '').replaceAll(_controlCharacters, '').trim();

  Future<LiveResponse> _send(LiveRequest request) async {
    try {
      return await http.send(request);
    } on TransportFailure catch (failure) {
      if (failure.reason == TransportReason.cancelled) rethrow;
      throw NetworkFailure(_site, failure.toString());
    }
  }

  Future<LiveResponse> _get(Uri url, {String? language}) => _send(
    LiveRequest(
      site: _site,
      url: url,
      headers: SoopApi.apiHeaders(cookie: _cookie(), language: language ?? _language()),
    ),
  );

  /// Verifies whether [cookie] (or the stored cookie) carries an active SOOP
  /// session via `myapi.sooplive.com/api/favorite`.
  ///
  /// Throws [NeedsLogin] when the cookie lacks a SOOP auth ticket or the
  /// platform rejects the session.
  Future<void> verifySession({String? cookie}) async {
    final value = (cookie ?? _cookie()).replaceAll(_controlCharacters, '').trim();
    if (value.isEmpty || !SoopApi.hasAuthTicket(value)) {
      throw const NeedsLogin(_site, 'cookie missing AuthTicket');
    }
    final response = await _send(
      LiveRequest(
        site: _site,
        url: Uri.https('myapi.sooplive.com', '/api/favorite'),
        headers: SoopApi.apiHeaders(cookie: value, language: _language()),
      ),
    );
    SoopApi.verifyFavoriteSession(response.text, status: response.status);
  }

  /// `player_live_api.php` for streamer [roomId]: `type` `live` (the room)
  /// or `aid` (the key of broadcast [bno] at [quality]), 3.x's form.
  Future<LiveResponse> _player(String roomId, {required String type, String bno = '', String quality = 'HD'}) => _send(
    LiveRequest.form(
      site: _site,
      url: Uri.https(_live, '/afreeca/player_live_api.php', {'bjid': roomId}),
      headers: SoopApi.playerHeaders(roomId, cookie: _cookie(), language: _language()),
      fields: {
        'bid': roomId,
        'bno': bno,
        'type': type,
        'pwd': '',
        'player_type': 'html5',
        'stream_type': 'common',
        'quality': quality,
        'mode': 'landing',
        'from_api': '0',
        'is_revive': 'false',
      },
    ),
  );

  /// `signature_emoticon_api.php` (`work=list`, `v=tier`) for streamer
  /// [roomId] as `szBjId`: the room's signature emoticons, keyword → picture
  /// ([SoopApi.signatureEmoticons]). Best effort: a failing or refused
  /// answer (5xx, 429, 401/403, a shape change, or no transport) is
  /// swallowed: the room then shows no signature pictures, its chat lines
  /// stay text, as when the list is empty. A cancelled transport failure
  /// is bounded by [_emoteWait] and swallowed with the room's text fallback,
  /// so a slow or cancelled list never delays entry or fails it.
  Future<Map<String, String>> _signatureEmoticons(String roomId) async {
    try {
      final response = await _send(
        LiveRequest.form(
          site: _site,
          url: Uri.https(_live, '/api/signature_emoticon_api.php', const {}),
          headers: SoopApi.apiHeaders(cookie: _cookie(), language: _language()),
          fields: {'work': 'list', 'v': 'tier', 'szBjId': roomId},
        ),
      );
      return SoopApi.signatureEmoticons(response.text, status: response.status);
    } on Object {
      // Optional metadata: a failure, a cancellation, or a timeout all leave
      // the chat as text instead of holding or failing the room entry.
      return const {};
    }
  }

  /// How long room entry waits for the optional signature emoticons before
  /// showing the chat without them. Kept short: the player API is the room.
  static const Duration _emoteWait = Duration(seconds: 2);

  // Catalog and search --------------------------------------------------------

  /// One category (3.x's "热门", id 1) with every area: pages of 120 while
  /// `is_more` says so. A failing first page fails the catalog (3.x showed
  /// an empty one); a later one ends it with the areas so far, as in 3.x.
  @override
  Future<List<LiveCategory>> getCategories(int page, int pageSize) async {
    final areas = <String, LiveArea>{};
    for (var number = 1; number <= _maxCategoryPages; number++) {
      final ({List<LiveArea> areas, bool hasMore}) result;
      try {
        final response = await _get(
          Uri.https(_search, '/api.php', {
            'm': 'categoryList',
            'szKeyword': '',
            'szOrder': 'view_cnt',
            'nPageNo': '$number',
            'nListCnt': '${SoopApi.categoryPageSize}',
            'nOffset': '0',
            'szPlatform': 'pc',
          }),
          // The taxonomy is Korean-only; content requests keep the UI locale.
          language: 'ko-KR',
        );
        result = SoopApi.categoryPage(response.text, status: response.status);
      } on SiteError {
        if (number == 1) rethrow;
        break;
      }
      var added = false;
      for (final area in result.areas) {
        if (areas.containsKey(area.areaId)) continue;
        areas[area.areaId] = area;
        added = true;
      }
      if (!result.hasMore || !added) break;
    }
    return [
      LiveCategory(id: SoopApi.category.id, name: SoopApi.category.name, children: [...areas.values]),
    ];
  }

  /// Live rooms of [category] by viewers; [pageSize] is sent, limited to
  /// 1–60 (3.x).
  @override
  Future<List<LiveRoom>> getCategoryRooms(LiveArea category, {int page = 1, int pageSize = 30}) async {
    final response = await _get(
      Uri.https(_search, '/api.php', {
        'm': 'categoryContentsList',
        'szType': 'live',
        'nPageNo': '${page < 1 ? 1 : page}',
        'nListCnt': '${pageSize.clamp(1, 60)}',
        'szPlatform': 'pc',
        'szOrder': 'view_cnt_desc',
        'szCateNo': category.areaId,
      }),
    );
    return SoopApi.areaRooms(response.text, areaName: category.areaName, status: response.status);
  }

  /// The whole site by viewers, 60 a page (the platform's size).
  @override
  Future<List<LiveRoom>> getRecommendRooms({int page = 1, int pageSize = 30}) async {
    final response = await _get(
      Uri.https(_live, '/api/main_broad_list_api.php', {
        'selectType': 'action',
        'selectValue': 'all',
        'orderType': 'view_cnt',
        'pageNo': '${page < 1 ? 1 : page}',
        'lang': 'ko_KR',
      }),
    );
    return SoopApi.recommendRooms(response.text, status: response.status);
  }

  /// Live search; [pageSize] is sent, limited to 1–50 (3.x). A blank
  /// keyword gives nothing without a request.
  @override
  Future<List<LiveRoom>> searchRooms(String keyword, {int page = 1, int pageSize = 30}) async {
    final text = keyword.trim();
    if (text.isEmpty) return const [];
    final response = await _get(
      Uri.https(_search, '/api.php', {
        'l': 'DF',
        'm': 'liveSearch',
        'c': 'UTF-8',
        'w': 'webk',
        'isMobile': '0',
        'onlyParent': '1',
        'szType': 'json',
        'szOrder': 'score',
        'szKeyword': text,
        'nPageNo': '${page < 1 ? 1 : page}',
        'nListCnt': '${pageSize.clamp(1, 50)}',
        'tab': 'live',
        'location': 'total_search',
        'isHashSearch': '0',
        'v': '2.0',
      }),
    );
    return SoopApi.searchRooms(response.text, status: response.status);
  }

  // Rooms ---------------------------------------------------------------------

  /// [roomId] trimmed, or `NotFound` without a request when it is no
  /// streamer id.
  static String _checked(String roomId) {
    final id = roomId.trim();
    if (!_roomIdPattern.hasMatch(id)) throw NotFound(_site, 'room id "$id" is not a SOOP streamer id');
    return id;
  }

  Future<LiveRoom> _detail(String roomId, {bool withDanmaku = false, Future<Map<String, String>>? emotes}) async {
    final id = _checked(roomId);
    // The optional emote list runs beside the player API, never before it;
    // its own short bound ([_emoteWait]) keeps it from holding the room.
    final emoteTable = withDanmaku && emotes != null
        ? emotes.timeout(_emoteWait, onTimeout: () => const {})
        : Future.syncValue(const <String, String>{});
    final response = await _player(id, type: 'live');
    return SoopApi.roomDetail(
      response.text,
      requestedId: id,
      now: _now(),
      cookie: _cookie(),
      withDanmaku: withDanmaku,
      emotes: withDanmaku ? await emoteTable : const {},
      status: response.status,
    );
  }

  /// The station of streamer [id] (7-5): `missing` when the platform says
  /// there is no such streamer; `station` null when the request failed or
  /// was cancelled (the room then stays the player API's answer). Never
  /// completes with an exception, so it can run beside the player API.
  Future<({SoopStation? station, bool missing})> _stationOf(String id) async {
    try {
      final response = await _get(Uri.https(_station, '/api/$id/station'));
      return (station: SoopApi.station(response.text, status: response.status), missing: false);
    } on NotFound {
      return (station: null, missing: true);
    } on Exception {
      // SiteError, a cancelled TransportFailure: the answer stands alone.
      return (station: null, missing: false);
    }
  }

  /// The room with its broadcast and danmaku arguments, completed with the
  /// streamer's station, asked for at the same time (one request more than
  /// 3.x, at room entry only; 7-5): the profile picture, tagline, viewers,
  /// and for a restricted broadcast the name and cover the player API
  /// leaves out ([SoopApi.withStation]).
  ///
  /// A streamer who is not broadcasting is offline and a blocked one
  /// banned (7-4; 3.x's page reported a failed load for both). An unknown
  /// streamer, which the player API answers like an offline one, is
  /// `NotFound` when the station says so; when the station fails the room
  /// is offline. Restricted broadcasts are live with their restriction.
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    final id = _checked(roomId);
    final station = _stationOf(id);
    final signature = _signatureEmoticons(id);
    final detail = _detail(id, withDanmaku: true, emotes: signature);
    final room = await detail;
    final found = await station;
    if (found.missing && room.effectiveLiveStatus == LiveStatus.offline) {
      throw NotFound(_site, 'station: no streamer "$id"');
    }
    final profile = found.station;
    return profile == null ? room : SoopApi.withStation(room, profile, now: _now());
  }

  /// Follow-card refresh: the player API's answer alone, without danmaku
  /// arguments (one request, as in 3.x). An unknown streamer is offline
  /// here, as in 3.x; a restricted broadcast is live with its restriction.
  @override
  Future<LiveRoom> getRoomDetailForRefresh({required String roomId}) => _detail(roomId);

  /// The same answer as the refresh; it holds everything the recorder's
  /// streams need, and the danmaku arguments it carries (multi-view
  /// connects them; E05.4). Recording shows no chat emoticons, so this asks
  /// no signature list (one request, as the refresh).
  @override
  Future<LiveRoom> getRoomDetailForRecording({required String roomId}) async {
    final id = _checked(roomId);
    return await _detail(id, withDanmaku: true);
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async =>
      (await getRoomDetailForRefresh(roomId: roomId)).isLiveNow;

  // Streams -------------------------------------------------------------------

  /// Qualities of the broadcast [detail] carries (a room without one, like
  /// a list card, asks the player API first).
  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async {
    final qualities = SoopApi.qualities((await _broadcast(detail, fresh: false)).presets);
    if (qualities.isEmpty) throw StreamUnavailable(_site, 'VIEWPRESET: no quality for ${detail.roomId}');
    return qualities;
  }

  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async =>
      (await resolvePlayUrlsRaw(detail: detail, quality: quality)).urls;

  /// The line of [quality] for the broadcast [detail] carries.
  @override
  Future<LivePlayUrlResolution> resolvePlayUrlsRaw({
    required LiveRoom detail,
    required LivePlayQuality quality,
  }) async => await _resolve(detail.roomId.trim(), quality, await _broadcast(detail, fresh: false));

  /// Recovery asks the player API again: a new broadcast has a new number,
  /// and the old one's playlist and key are gone.
  @override
  Future<LivePlayUrlResolution> resolvePlayUrlsForRecoveryRaw({
    required LiveRoom detail,
    required LivePlayQuality quality,
  }) async => await _resolve(detail.roomId.trim(), quality, await _broadcast(detail, fresh: true));

  /// The broadcast [detail] carries, or (when it has none, or [fresh]) the
  /// player API's. A room without one fails with the reason
  /// ([SoopApi.noStream]): an age-restricted broadcast needs a login; a
  /// password, subscribers-only or ended one is `StreamUnavailable`.
  Future<SoopRoomData> _broadcast(LiveRoom detail, {required bool fresh}) async {
    if (detail.data case final SoopRoomData data when !fresh) return data;
    final room = await _detail(detail.roomId);
    if (room.data case final SoopRoomData data when room.isLiveNow) return data;
    throw SoopApi.noStream(room, signedIn: SoopApi.hasAuthTicket(_cookie()));
  }

  /// 3.x's order: the playlist assigned for the preset, then its key.
  Future<LivePlayUrlResolution> _resolve(String roomId, LivePlayQuality quality, SoopRoomData data) async {
    if (data.bno.isEmpty || data.rmd.isEmpty) throw const ApiChanged(_site, 'player_live_api: no BNO or RMD');
    final name = '${quality.selectionId}';
    final primary = SoopApi.returnType(data.cdn);
    final urls = <String, String>{};
    SiteError? firstFailure;
    Future<void> assign(String cdn) async {
      try {
        urls[cdn] = await _assignment(SoopApi.assignUrl(rmd: data.rmd, cdn: cdn, bno: data.bno, quality: name));
      } on SiteError catch (failure) {
        firstFailure ??= failure;
      }
    }

    await assign(primary);
    final key = await _player(roomId, type: 'aid', bno: data.bno, quality: name);
    final aid = SoopApi.aid(
      key.text,
      status: key.status,
      password: data.password,
      signedIn: SoopApi.hasAuthTicket(_cookie()),
    );
    final candidates = {
      for (final cdn in cdnCandidates.take(7))
        if (SoopApi.webCdns.contains(cdn) && cdn != primary) cdn,
    }.toList();
    for (var start = 0; start < candidates.length; start += 3) {
      await Future.wait(candidates.skip(start).take(3).map(assign));
    }
    final lines = <LivePlayLine>[];
    final seen = <String>{};
    for (final cdn in [primary, ...candidates]) {
      final playlist = urls[cdn];
      if (playlist == null) continue;
      final line = SoopApi.resolution(
        playlist: playlist,
        aid: aid,
        roomId: roomId,
        quality: name,
        cdn: cdn,
        codec: data.codecOf(name),
        cookie: _cookie(),
      ).lines.single;
      if (seen.add(line.url)) lines.add(line);
    }
    if (lines.isEmpty) throw firstFailure ?? const StreamUnavailable(_site, 'No CDN assignment');
    return LivePlayUrlResolution.lines(lines, appliedQualityData: name);
  }

  // RMD sends a small complete JSON object without a Content-Length or
  // transfer framing, then leaves the connection alive about ten seconds.
  // A buffered HTTP send waits for that EOF. Read only this endpoint's
  // bounded object and cancel its stream as soon as it is complete.
  Future<String> _assignment(Uri url) async {
    final cancel = CancelToken();
    try {
      return await _assignmentBody(url, cancel).timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          cancel.cancel();
          throw const NetworkFailure(_site, 'Stream assignment timed out');
        },
      );
    } on TransportFailure catch (failure) {
      if (failure.reason == TransportReason.cancelled) rethrow;
      throw const NetworkFailure(_site, 'Stream assignment transport failed');
    } finally {
      cancel.cancel();
    }
  }

  Future<String> _assignmentBody(Uri url, CancelToken cancel) async {
    final response = await http.open(
      LiveRequest(
        site: _site,
        url: url,
        headers: SoopApi.apiHeaders(cookie: _cookie(), language: _language()),
        timeout: const Duration(seconds: 8),
        cancel: cancel,
      ),
    );
    if (!response.isSuccess) {
      await response.body.listen((_) {}).cancel();
      return SoopApi.assignedPlaylist('', status: response.status);
    }
    final bytes = BytesBuilder(copy: false);
    var depth = 0;
    var started = false;
    var quoted = false;
    var escaped = false;
    await for (final chunk in response.body) {
      if (bytes.length + chunk.length > 65536) throw const ApiChanged(_site, 'Stream assignment exceeds JSON bound');
      bytes.add(chunk);
      for (var i = 0; i < chunk.length; i++) {
        final value = chunk[i];
        if (!started) {
          if (value == 32 || value == 9 || value == 10 || value == 13) continue;
          if (value != 123) throw const ApiChanged(_site, 'Stream assignment is not an object');
          started = true;
          depth = 1;
          continue;
        }
        if (quoted) {
          if (escaped) {
            escaped = false;
          } else if (value == 92) {
            escaped = true;
          } else if (value == 34) {
            quoted = false;
          }
          continue;
        }
        if (value == 34) {
          quoted = true;
          continue;
        }
        if (value == 123 || value == 91) {
          if (++depth > 16) throw const ApiChanged(_site, 'Stream assignment nesting');
        } else if (value == 125 || value == 93) {
          depth--;
          if (depth == 0) {
            try {
              return SoopApi.assignedPlaylist(utf8.decode(bytes.takeBytes()), status: response.status);
            } on FormatException {
              throw const ApiChanged(_site, 'Stream assignment encoding');
            }
          }
        }
      }
    }
    throw const ApiChanged(_site, 'Stream assignment ended before complete JSON');
  }

  // Links ---------------------------------------------------------------------

  /// A streamer page on a SOOP host: the first path segment
  /// (`play.sooplive.co.kr/{id}/{broadcast}`, `ch.sooplive.co.kr/{id}`,
  /// `www.sooplive.com/{id}`, and on the former domain
  /// `afreecatv.com/{id}`, `play.afreecatv.com/{id}`; 7-7), or the one
  /// after `station` (`www.sooplive.co.kr/station/{id}`, which 3.x read as
  /// the streamer "station"). Ids are lower case, as the platform writes
  /// them. Search, VOD and other pages are not rooms.
  @override
  String? roomIdFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) return null;
    final host = uri.host.toLowerCase();
    if (!_hosts.any((root) => RoomPaths.hostIs(host, root))) return null;
    var segments = RoomPaths.segments(uri);
    if (segments.isNotEmpty && segments.first.toLowerCase() == 'station') segments = segments.sublist(1);
    if (segments.isEmpty) return null;
    final id = segments.first.trim().toLowerCase();
    if (!RoomPaths.isRoomIdentifier(id, _roomIdPattern) || _pages.contains(id) || id == 'station') return null;
    return id;
  }

  /// Streamers of the SOOP app links in a share text (7-9):
  /// `sooplive://player/live?broad_no=…&user_id=<id>` ([SoopApi.appLinkRoomId]).
  @override
  Iterable<String> roomIdsInShareText(String text) sync* {
    for (final match in _appLinks.allMatches(text)) {
      if (SoopApi.appLinkRoomId(match.group(0)!) case final id?) yield id;
    }
  }
}
