// Pure-HTTP Xiaohongshu room info: the Catbus guest sequence, with
// the local `a1` / `webId` and byte-computed `x-s` headers. No WebView.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:live_core/src/site_error.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_api.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_identity.dart';
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_sign.dart';
import 'package:live_net/live_net.dart';

const _site = 'xiaohongshu';
const _edith = 'https://edith.xiaohongshu.com';
const _as = 'https://as.xiaohongshu.com';
const _dsPath = '/api/sec/v1/ds';
const _liveRoom = 'https://live-room.xiaohongshu.com';
const _activatePath = '/api/sns/web/v1/login/activate';
const _roomPath = '/api/sns/red/live/web/v1/room/current_room_info';
const _ltPath = '/api/sns/web/v1/celestial/lt';
const _selfInfoPath = '/api/sns/web/v1/user/selfinfo';
const _searchUsersPath = '/api/sns/web/v1/search/usersearch';
const _categoriesPath = '/api/sns/red/live/web/feed/category';
const _directoryPath = '/api/sns/red/live/web/feed/v1/squarefeed';

/// Reads a public room through the web API, entirely over HTTP:
///
/// 1. generate `a1` / `webId` / `deviceId` (same algorithms as the reference
///    MIT-licensed Catbus reference; see CATBUS_NOTICE.md);
/// 2. `POST /api/sns/web/v1/login/activate` with the signed headers and a
///    32-byte public key → guest `user_id` + `web_session`;
/// 3. `GET /current_room_info?client_type=1&request_user_id=…&room_id=…&
///    source=web_live`, signed for that exact query, with the guest cookies.
///
/// The session is reused for a while; activation is retried once when the
/// room endpoint reports that the login is missing.
final class XiaohongshuRoomApi implements XiaohongshuPushApi {
  /// Creates the API over [http]; randomness and clock are injectable.
  new(this.http, {this.random, this.loginCookies, DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _random = random ?? Random.secure();

  /// Transport shared with the rest of the site.
  final LiveHttp http;

  /// Injectable randomness for the tests.
  final Random? random;

  /// The user's stored login cookie, sent with the signed web calls when
  /// present. Activation stays anonymous; a refused login cookie falls back
  /// to the guest session once and is not sent again until it changes.
  final CookieVault? loginCookies;

  /// Clock used for `a1`, `x-t` and session reuse.
  final DateTime Function() _now;
  final Random _random;

  /// Cached guest session.
  XiaohongshuSession? _session;
  Future<XiaohongshuSession>? _sessionFlight;
  Future<String>? _dslFlight;
  int _sessionGeneration = 0;
  int _identityGeneration = 0;
  final CancelToken _lifetime = CancelToken();

  void _check(CancelToken? cancel) {
    if (_lifetime.isCancelled || (cancel?.isCancelled ?? false)) {
      throw const TransportFailure(_site, TransportReason.cancelled);
    }
  }

  Future<T> _wait<T>(Future<T> value, CancelToken? cancel) async {
    _check(cancel);
    if (cancel == null) return await value;
    return await Future.any<T>([
      value,
      cancel.whenCancelled.then<T>((_) => throw const TransportFailure(_site, TransportReason.cancelled)),
    ]);
  }

  Future<LiveResponse> _send(LiveRequest request) async {
    _check(request.cancel);
    final linked = CancelToken();
    final subscriptions = <StreamSubscription<void>>[
      _lifetime.whenCancelled.asStream().listen((_) => linked.cancel()),
      if (request.cancel case final caller?) caller.whenCancelled.asStream().listen((_) => linked.cancel()),
    ];
    try {
      final response = await http.send(
        LiveRequest(
          site: request.site,
          url: request.url,
          method: request.method,
          headers: request.headers,
          body: request.body,
          followRedirects: false,
          timeout: request.timeout,
          cancel: linked,
        ),
      );
      _check(request.cancel);
      return response;
    } finally {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    }
  }

  /// Cancels only this API's work; the shared transport remains owned by the app.
  void close() {
    _lifetime.cancel();
    _sessionGeneration++;
    _identityGeneration++;
  }

  void _retireSession(XiaohongshuSession session) {
    if (!identical(_session, session)) return;
    _session = null;
    _sessionAt = null;
    _sessionGeneration++;
    _identityGeneration++;
    _identity = null;
    _identityAt = null;
    _lt = null;
    _ltAt = null;
    _ltCookie = null;
  }

  void _checkGeneration(int generation, XiaohongshuSession session, CancelToken? cancel) {
    _check(cancel);
    if (generation != _sessionGeneration || !identical(session, _session)) {
      throw const TransportFailure(_site, TransportReason.cancelled, 'Visitor session superseded');
    }
  }

  static String? _code(LiveResponse response) => RegExp(r'"code"\s*:\s*(-?\d+)').firstMatch(response.text)?.group(1);

  static void _rejectPolicy(LiveResponse response) {
    if (const {401, 403, 406, 429, 451, 461}.contains(response.status)) {
      throw const RiskControl(_site, detail: 'Public operation refused');
    }
    if (_code(response) == '-104') throw const NeedsLogin(_site, 'Public operation needs login');
  }

  /// When [_session] was obtained.
  DateTime? _sessionAt;

  /// Cached security program value (`getdss()`), for five minutes.
  String? _dsl;
  DateTime? _dslAt;

  /// Cached RWP token, its time and the exact Cookie header it was issued
  /// for. The socket must present the same cookie, or the join is refused.
  String? _lt;
  DateTime? _ltAt;
  String? _ltCookie;

  /// Cached visitor identity and its time.
  XiaohongshuPushIdentity? _identity;
  DateTime? _identityAt;

  /// The stored cookie a response reported as expired; it is skipped until
  /// the vault returns another value.
  String _refusedLogin = '';

  /// Whether a login cookie is stored. It can still be a visitor cookie or
  /// expired; only the platform answer can tell.
  bool get hasLoginCookie {
    final value = _login();
    return value.isNotEmpty && value != _refusedLogin;
  }

  /// The room's current answer, or null when the API refuses it (the share
  /// page is then the caller's fallback). Transport failures stay typed.
  Future<XiaohongshuRoomData?> room(String roomId, {CancelToken? cancel}) async {
    _check(cancel);
    if (!XiaohongshuApi.isRoomId(roomId)) throw ArgumentError.value(roomId, 'roomId');
    var session = await _ensureSession(cancel: cancel);
    try {
      return await _room(roomId, session, cancel: cancel);
    } on _Refused {
      // -101 / 406: the guest session is no longer accepted. One new
      // activation, one retry; never a loop.
      _retireSession(session);
      session = await _ensureSession(cancel: cancel);
      try {
        return await _room(roomId, session, cancel: cancel);
      } on _Refused {
        return null;
      }
    }
  }

  /// Who the given login cookie signs in as. The name is the web profile's
  /// nickname; an expired cookie is [NeedsLogin]. Activation stays anonymous,
  /// and the candidate cookie is not stored.
  Future<String> account({required String cookie, CancelToken? cancel}) async {
    _check(cancel);
    final login = _cleanCookie(cookie);
    if (login.isEmpty) throw const NeedsLogin(_site, 'empty Xiaohongshu cookie');
    final session = await _ensureSession(cancel: cancel);
    final cookies = {...session.cookies, ..._parseCookie(login)};
    final signed = xiaohongshuSignHeaders(
      method: 'GET',
      uri: _selfInfoPath,
      cookies: cookies,
      queryString: '',
      dslPair: 'null;${await _ensureDsl(cancel: cancel)}',
      b1: xiaohongshuB1(now: _now().millisecondsSinceEpoch, loadTs: session.anonymous.loadTs),
      webSsk: session.webSsk,
      now: _now(),
      random: _random,
    );
    final response = await _send(
      LiveRequest(
        site: _site,
        url: Uri.parse('$_edith$_selfInfoPath'),
        cancel: cancel,
        headers: _businessHeaders(
          signed,
          cookies: cookies,
          referer: 'https://www.xiaohongshu.com/',
          deviceId: session.anonymous.deviceId,
        ),
      ),
    );
    final code = RegExp(r'"code"\s*:\s*(-?\d+)').firstMatch(response.text)?.group(1);
    if (code == '-100') throw const NeedsLogin(_site, 'Xiaohongshu login expired');
    if (response.status != 200) throw ApiChanged(_site, 'user/selfinfo refused (${response.status})');
    if (code != '0') throw ApiChanged(_site, 'user/selfinfo refused (code ${code ?? '?'})');
    final Object? decoded;
    try {
      decoded = jsonDecode(response.text);
    } on FormatException {
      throw const ApiChanged(_site, 'user/selfinfo is not JSON');
    }
    final data = decoded is Map ? decoded['data'] : null;
    final basic = data is Map ? data['basic_info'] : null;
    final nickname = basic is Map ? basic['nickname'] : null;
    if (nickname is! String || nickname.trim().isEmpty || nickname.length > 1024) {
      throw const ApiChanged(_site, 'user/selfinfo without basic_info.nickname');
    }
    return nickname.trim();
  }

  /// The signed user keyword search, as JSON text. Only a logged-in cookie
  /// reaches it; a guest (or an expired login) is [NeedsLogin]. Each result's
  /// `live_info` carries whether the user is live, when the room started and
  /// its room id.
  Future<String> searchUsers(String keyword, {int page = 1, int pageSize = 30, CancelToken? cancel}) async {
    _check(cancel);
    final text = keyword.trim();
    if (text.isEmpty || text.length > 200) throw ArgumentError('Invalid Xiaohongshu search keyword');
    if (page < 1 || page > 50) throw RangeError.range(page, 1, 50, 'page');
    if (pageSize < 1 || pageSize > 100) throw RangeError.range(pageSize, 1, 100, 'pageSize');
    final body = jsonEncode({
      'search_user_request': {
        'keyword': text,
        'page': page,
        'page_size': pageSize,
        'search_id': '',
        'biz_type': 'web_search',
        'request_id': _requestId(),
      },
    });
    for (var attempt = 0; attempt < 2; attempt++) {
      final session = await _ensureSession(cancel: cancel);
      final submittedLogin = _login();
      final cookies = _requestCookies(session, login: submittedLogin);
      final signed = xiaohongshuSignHeaders(
        method: 'POST',
        uri: _searchUsersPath,
        cookies: cookies,
        body: body,
        dslPair: 'null;${await _ensureDsl(cancel: cancel)}',
        b1: xiaohongshuB1(now: _now().millisecondsSinceEpoch, loadTs: session.anonymous.loadTs),
        webSsk: session.webSsk,
        now: _now(),
        random: _random,
      );
      final headers = _businessHeaders(
        signed,
        cookies: cookies,
        referer: 'https://www.xiaohongshu.com/',
        deviceId: session.anonymous.deviceId,
      )..['content-type'] = 'application/json;charset=UTF-8';
      final response = await _send(
        LiveRequest(
          site: _site,
          url: Uri.parse('$_edith$_searchUsersPath'),
          cancel: cancel,
          method: 'POST',
          headers: headers,
          body: utf8.encode(body),
        ),
      );
      if (_retireLoginIfRefused(response, cookies, session, submittedLogin)) {
        continue;
      }
      final code = RegExp(r'"code"\s*:\s*(-?\d+)').firstMatch(response.text)?.group(1);
      if (code == '-100' || code == '-104') {
        throw const NeedsLogin(_site, 'Xiaohongshu search needs a logged-in cookie');
      }
      if (response.status != 200) throw ApiChanged(_site, 'user search refused (${response.status})');
      if (code != '1000') throw ApiChanged(_site, 'user search refused (code ${code ?? '?'})');
      return response.text;
    }
    throw const NeedsLogin(_site, 'Xiaohongshu search needs a logged-in cookie');
  }

  /// A fresh UUID v4 for `search_user_request.request_id`; the endpoint
  /// rejects the request without one.
  String _requestId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// The public category answer, as JSON text.
  Future<String> categories({CancelToken? cancel}) async {
    final response = (await _signedGet(_liveRoom, _categoriesPath, queryString: '', cancel: cancel)).response;
    if (response.status != 200) throw ApiChanged(_site, 'live categories refused (${response.status})');
    return response.text;
  }

  /// The public square feed, as JSON text. [cursor] is the server's opaque
  /// `cursor_score`; this method never guesses one.
  Future<String> directory({required String category, required String cursor, CancelToken? cancel}) async {
    if (!RegExp(r'^\d{1,8}$').hasMatch(category) || cursor.isEmpty || cursor.length > 128) {
      throw ArgumentError('Invalid directory request');
    }
    const extra = '{"image_formats":["jpg","webp","avif"]}';
    // Catbus keeps `:` and `,` readable in extra_info; everything else is
    // percent-encoded. cursor_score is Pure Live's paging cursor, appended
    // after the browser's fixed fields.
    final query =
        'source=13&category=${Uri.encodeComponent(category)}&pre_source=&'
        'extra_info=${_quoteSafe(extra)}&size=27&'
        'cursor_score=${Uri.encodeComponent(cursor)}';
    final response = (await _signedGet(_liveRoom, _directoryPath, queryString: query, cancel: cancel)).response;
    if (response.status != 200) throw ApiChanged(_site, 'live feed refused (${response.status})');
    return response.text;
  }

  @override
  /// A visitor identity for the room socket, from `celestial/lt`: the
  /// `a_lt` token is used as-is, and `c_device_id` carries the same UUID the
  /// signed web calls use. No browser handshake.
  Future<XiaohongshuPushIdentity> pushIdentity(String roomId, {bool refresh = false, CancelToken? cancel}) async {
    _check(cancel);
    if (!XiaohongshuApi.isRoomId(roomId)) throw ArgumentError.value(roomId, 'roomId');
    final kept = _identity;
    final at = _identityAt;
    if (!refresh &&
        kept != null &&
        at != null &&
        _session != null &&
        kept.uid == _session!.userId &&
        kept.cookie == _cookieHeader(_session!.cookies)) {
      final age = _now().difference(at);
      if (!age.isNegative && age < const Duration(minutes: 5)) return kept;
    }
    if (refresh) {
      _lt = null;
      _ltAt = null;
      _ltCookie = null;
    }
    final generation = refresh ? ++_identityGeneration : _identityGeneration;
    final session = await _ensureSession(cancel: cancel);
    final sessionGeneration = _sessionGeneration;
    final cookie = _cookieHeader(session.cookies);
    var token = _lt;
    final tokenAt = _ltAt;
    final age = tokenAt == null ? null : _now().difference(tokenAt);
    if (token == null || age == null || age.isNegative || age >= const Duration(hours: 1) || _ltCookie != cookie) {
      final exchange = await _signedGet(_edith, _ltPath, queryString: '', includeLogin: false, cancel: cancel);
      _checkGeneration(exchange.generation, exchange.session, cancel);
      if (exchange.response.status != 200) throw const ApiChanged(_site, 'celestial/lt unavailable');
      token = _parseLt(exchange.response.text);
      if (token == null) throw const ApiChanged(_site, 'celestial/lt without token');
      if (generation != _identityGeneration) {
        throw const TransportFailure(_site, TransportReason.cancelled, 'Visitor identity superseded');
      }
      _lt = token;
      _ltAt = _now();
      _ltCookie = exchange.cookie;
      final value = XiaohongshuPushIdentity(
        sid: token,
        uid: exchange.session.userId,
        deviceId: exchange.session.anonymous.deviceId,
        fingerprint: '${_now().millisecondsSinceEpoch}',
        userAgent: exchange.session.anonymous.userAgent,
        cookie: exchange.cookie,
      );
      _identity = value;
      _identityAt = _now();
      return value;
    }
    _checkGeneration(sessionGeneration, session, cancel);
    if (generation != _identityGeneration) {
      throw const TransportFailure(_site, TransportReason.cancelled, 'Visitor identity superseded');
    }
    final value = XiaohongshuPushIdentity(
      sid: token,
      uid: session.userId,
      deviceId: session.anonymous.deviceId,
      fingerprint: '${_now().millisecondsSinceEpoch}',
      userAgent: session.anonymous.userAgent,
      cookie: cookie,
    );
    _identity = value;
    _identityAt = _now();
    return value;
  }

  /// One signed GET, re-activating once when the guest session is refused.
  Future<({LiveResponse response, XiaohongshuSession session, String cookie, int generation})> _signedGet(
    String host,
    String path, {
    required String queryString,
    String? deviceId,
    String referer = 'https://www.xiaohongshu.com/',
    bool includeLogin = true,
    CancelToken? cancel,
  }) async {
    var retiredLogin = false;
    var renewedGuest = false;
    for (var attempt = 0; attempt < 3; attempt++) {
      final session = await _ensureSession(cancel: cancel);
      final generation = _sessionGeneration;
      final login = includeLogin ? _login() : '';
      final cookies = includeLogin ? _requestCookies(session, login: login) : session.cookies;
      final signed = xiaohongshuSignHeaders(
        method: 'GET',
        uri: path,
        cookies: cookies,
        queryString: queryString,
        dslPair: 'null;${await _ensureDsl(cancel: cancel)}',
        b1: xiaohongshuB1(now: _now().millisecondsSinceEpoch, loadTs: session.anonymous.loadTs),
        webSsk: session.webSsk,
        now: _now(),
        random: _random,
      );
      _checkGeneration(generation, session, cancel);
      final headers = host == _liveRoom
          ? _liveHeaders(signed, cookies: cookies, referer: referer)
          : _businessHeaders(
              signed,
              cookies: cookies,
              referer: referer,
              deviceId: deviceId ?? session.anonymous.deviceId,
            );
      final response = await _send(
        LiveRequest(
          site: _site,
          url: Uri.parse(queryString.isEmpty ? '$host$path' : '$host$path?$queryString'),
          headers: headers,
          cancel: cancel,
        ),
      );
      _checkGeneration(generation, session, cancel);
      if (!retiredLogin && login.isNotEmpty && login != _refusedLogin && _code(response) == '-100') {
        if (_login() == login) {
          _refusedLogin = login;
        }
        retiredLogin = true;
        continue;
      }
      if (_code(response) == '-101') {
        if (renewedGuest) throw const RiskControl(_site, detail: 'Visitor renewal exhausted');
        renewedGuest = true;
        _retireSession(session);
        continue;
      }
      _rejectPolicy(response);
      return (response: response, session: session, cookie: _cookieHeader(cookies), generation: generation);
    }
    throw const RiskControl(_site, detail: 'Visitor renewal exhausted');
  }

  static String? _parseLt(String body) {
    if (body.length > 1024 * 1024) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final data = decoded['data'];
    final value = data is Map ? data['a_lt'] ?? data['aLt'] ?? data['sid'] : decoded['a_lt'] ?? decoded['aLt'];
    return value is String && value.isNotEmpty && value.length <= 8192 ? value : null;
  }

  Future<XiaohongshuSession> _ensureSession({CancelToken? cancel}) async {
    _check(cancel);
    final kept = _session;
    final at = _sessionAt;
    if (kept != null && at != null) {
      final age = _now().difference(at);
      if (!age.isNegative && age < const Duration(minutes: 20)) return kept;
    }
    final running = _sessionFlight;
    if (running != null) return await _wait(running, cancel);
    final generation = _sessionGeneration;
    final work = _activate(generation);
    _sessionFlight = work;
    void clear() {
      if (identical(_sessionFlight, work)) _sessionFlight = null;
    }

    unawaited(work.then<void>((_) => clear(), onError: (Object _, StackTrace _) => clear()));
    return await _wait(work, cancel);
  }

  Future<XiaohongshuSession> _activate(int generation) async {
    final anonymous = xiaohongshuAnonymous(random: _random, now: _now());
    final handshake = await xiaohongshuHandshake();
    final body = xiaohongshuActivateBody(publicKey: handshake.publicKeyBase64);
    final signed = xiaohongshuSignHeaders(
      method: 'POST',
      uri: _activatePath,
      cookies: anonymous.cookies,
      body: body,
      tier: '0101',
      seq: 1,
      envConst: 1335,
      envFpTail: const [249, 82, 103, 103, 201, 181, 131, 99, 94, 7, 68, 250, 132, 21],
      dslPair: 'null;${await _ensureDsl()}',
      b1: '',
      now: _now(),
      random: _random,
    );
    final response = await _send(
      LiveRequest(
        site: _site,
        url: Uri.parse('$_edith$_activatePath'),
        method: 'POST',
        headers: _activateHeaders(signed, cookies: anonymous.cookies),
        body: utf8.encode(body),
      ),
    );
    _rejectPolicy(response);
    final encrypted = response.status == 200 ? xiaohongshuActivationSsk(response.text) : null;
    final ssk = encrypted == null ? null : await acceptXiaohongshuSsk(handshake, encrypted);
    final session = response.status == 200
        ? xiaohongshuActivated(anonymous, response.text, webSsk: ssk == null ? null : jsonEncode({'xhs-pc-web': ssk}))
        : null;
    if (session == null) throw const ApiChanged(_site, 'Guest activation unavailable');
    _check(null);
    if (generation != _sessionGeneration) {
      throw const TransportFailure(_site, TransportReason.cancelled, 'Visitor activation superseded');
    }
    _sessionAt = _now();
    return _session = session;
  }

  Future<XiaohongshuRoomData?> _room(
    String roomId,
    XiaohongshuSession session, {
    CancelToken? cancel,
    bool retiredLogin = false,
  }) async {
    _check(cancel);
    final generation = _sessionGeneration;
    final fields = _query(roomId, session.userId);
    final submittedLogin = _login();
    final cookies = _requestCookies(session, login: submittedLogin);
    final signed = xiaohongshuSignHeaders(
      method: 'GET',
      uri: _roomPath,
      cookies: cookies,
      queryString: _encodeQuery(fields),
      dslPair: 'null;${await _ensureDsl(cancel: cancel)}',
      b1: xiaohongshuB1(now: _now().millisecondsSinceEpoch, loadTs: session.anonymous.loadTs),
      webSsk: session.webSsk,
      now: _now(),
      random: _random,
    );
    final headers = _liveHeaders(signed, cookies: cookies, rateLimit: 'roomId=$roomId');
    final response = await _send(
      LiveRequest(
        site: _site,
        url: Uri.parse('$_liveRoom$_roomPath?${_encodeQuery(fields)}'),
        headers: headers,
        cancel: cancel,
      ),
    );
    _checkGeneration(generation, session, cancel);
    if (!retiredLogin && _retireLoginIfRefused(response, cookies, session, submittedLogin)) {
      return await _room(roomId, session, cancel: cancel, retiredLogin: true);
    }
    if (_code(response) == '-101') throw const _Refused();
    _rejectPolicy(response);
    if (response.status != 200) return null;
    return XiaohongshuApi.apiRoom(response.text, requestedId: roomId);
  }

  String _login() => _cleanCookie(loginCookies?.cookieFor(_site) ?? '');

  static String _cleanCookie(String cookie) => cookie.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();

  /// The stored cookie followed by the guest pair, so the login's
  /// `web_session` and `a1` win while the guest fields it lacks still
  /// complete the signature.
  Map<String, String> _requestCookies(XiaohongshuSession session, {String? login}) {
    login ??= _login();
    if (login.isEmpty || login == _refusedLogin) return session.cookies;
    return {...session.cookies, ..._parseCookie(login)};
  }

  /// Drops an expired login cookie for this API instance and asks the
  /// caller to resend as the guest. Returns whether it was resent.
  bool _retireLoginIfRefused(
    LiveResponse response,
    Map<String, String> cookies,
    XiaohongshuSession session,
    String login,
  ) {
    if (login.isEmpty || login == _refusedLogin || identical(cookies, session.cookies)) return false;
    final code = RegExp(r'"code"\s*:\s*(-?\d+)').firstMatch(response.text)?.group(1);
    if (code != '-100') return false;
    if (_login() != login) return false;
    _refusedLogin = login;
    return true;
  }

  static Map<String, String> _parseCookie(String raw) {
    final map = <String, String>{};
    for (final part in raw.split(';')) {
      final at = part.indexOf('=');
      if (at <= 0) continue;
      final name = part.substring(0, at).trim();
      final value = part.substring(at + 1).trim();
      if (name.isEmpty || value.isEmpty || name.length > 128 || value.length > 4096) continue;
      map[name] = value;
    }
    return map;
  }

  /// The security program's `function getdss() { return '<number>' }`.
  Future<String> _ensureDsl({CancelToken? cancel}) async {
    _check(cancel);
    final kept = _dsl;
    final at = _dslAt;
    if (kept != null && at != null) {
      final age = _now().difference(at);
      if (!age.isNegative && age < const Duration(minutes: 5)) return kept;
    }
    var running = _dslFlight;
    if (running == null) {
      running = _loadDsl();
      _dslFlight = running;
      final work = running;
      void clear() {
        if (identical(_dslFlight, work)) _dslFlight = null;
      }

      unawaited(work.then<void>((_) => clear(), onError: (Object _, StackTrace _) => clear()));
    }
    return await _wait(running, cancel);
  }

  Future<String> _loadDsl() async {
    final response = await _send(
      LiveRequest(
        site: _site,
        url: Uri.parse('$_as$_dsPath?appId=xhs-pc-web'),
        headers: const {
          'user-agent': xiaohongshuUserAgent,
          'referer': 'https://www.xiaohongshu.com/',
          'accept': '*/*',
          'accept-encoding': 'gzip, deflate',
        },
      ),
    );
    _rejectPolicy(response);
    if (response.status != 200) throw const ApiChanged(_site, 'Security program unavailable');
    final match = RegExp(r"function\s+getdss\s*\(\s*\)\s*\{\s*return\s+'(\d+)'").firstMatch(response.text);
    final value = match?.group(1);
    if (value == null) throw const ApiChanged(_site, 'Security program unsupported');
    _dslAt = _now();
    return _dsl = value;
  }

  Map<String, String> _query(String roomId, String userId) => {
    'room_id': roomId,
    'request_user_id': userId,
    'source': 'web_live',
    'client_type': '1',
  };

  /// The wire order Catbus builds the query in. The signature is over this
  /// exact string, so insertion order matters.
  static String _encodeQuery(Map<String, String> fields) =>
      fields.entries.map((entry) => '${entry.key}=${Uri.encodeQueryComponent(entry.value)}').join('&');

  static String _quoteSafe(String value) => Uri.encodeComponent(value).replaceAll('%3A', ':').replaceAll('%2C', ',');
}

String _cookieHeader(Map<String, String> cookies) =>
    cookies.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');

const _secChUa = '"Google Chrome";v="155", "Chromium";v="155", "Not(A:Brand";v="24"';
const _loginLang = 'zh-CN,zh;q=0.9';
const _businessLang = 'zh-CN,zh;q=0.9,en;q=0.8,zh-TW;q=0.7,ja;q=0.6';
const _acceptEncoding = 'gzip, deflate';

Map<String, String> _activateHeaders(Map<String, String> signed, {required Map<String, String> cookies}) => {
  'sec-ch-ua-platform': '"Windows"',
  'referer': 'https://www.xiaohongshu.com/',
  'sec-ch-ua': _secChUa,
  'x-xray-traceid': signed['x-xray-traceid']!,
  'sec-ch-ua-mobile': '?0',
  'x-t': signed['x-t']!,
  'x-b3-traceid': signed['x-b3-traceid']!,
  'x-s-common': signed['x-s-common']!,
  'user-agent': xiaohongshuUserAgent,
  'accept': 'application/json, text/plain, */*',
  'content-type': 'application/json;charset=UTF-8',
  'x-s': signed['x-s']!,
  'accept-encoding': _acceptEncoding,
  'accept-language': _loginLang,
  'cookie': _cookieHeader(cookies),
  'origin': 'https://www.xiaohongshu.com',
  'priority': 'u=1, i',
  'sec-fetch-dest': 'empty',
  'sec-fetch-mode': 'cors',
  'sec-fetch-site': 'same-site',
};

Map<String, String> _liveHeaders(
  Map<String, String> signed, {
  required Map<String, String> cookies,
  String referer = 'https://www.xiaohongshu.com/',
  String? rateLimit,
}) => {
  'referer': referer,
  'xy-common-params': 'platform=web',
  'x-t': signed['x-t']!,
  'x-s-common': signed['x-s-common']!,
  // The rate-limit header is only present on room-scoped calls.
  // ignore: use_null_aware_elements
  if (rateLimit != null) 'x-ratelimit-meta': rateLimit,
  'accept': 'application/json, text/plain, */*',
  'x-s': signed['x-s']!,
  'user-agent': xiaohongshuUserAgent,
  'accept-encoding': _acceptEncoding,
  'accept-language': _businessLang,
  'cookie': _cookieHeader(cookies),
  'origin': 'https://www.xiaohongshu.com',
  'priority': 'u=1, i',
  'sec-fetch-dest': 'empty',
  'sec-fetch-mode': 'cors',
  'sec-fetch-site': 'same-site',
};

Map<String, String> _businessHeaders(
  Map<String, String> signed, {
  required Map<String, String> cookies,
  required String referer,
  String? deviceId,
}) => {
  'referer': referer,
  'x-xray-traceid': signed['x-xray-traceid']!,
  // `celestial/lt` is the only caller that carries the tab device id; a map
  // element keeps its place right after the trace id.
  // ignore: use_null_aware_elements
  if (deviceId != null) 'c_device_id': deviceId,
  'x-t': signed['x-t']!,
  'x-b3-traceid': signed['x-b3-traceid']!,
  'x-s-common': signed['x-s-common']!,
  'user-agent': xiaohongshuUserAgent,
  'accept': 'application/json, text/plain, */*',
  'x-s': signed['x-s']!,
  'accept-encoding': _acceptEncoding,
  'accept-language': _businessLang,
  'cookie': _cookieHeader(cookies),
  'origin': 'https://www.xiaohongshu.com',
  'priority': 'u=1, i',
  'sec-fetch-dest': 'empty',
  'sec-fetch-mode': 'cors',
  'sec-fetch-site': 'same-site',
};

final class _Refused implements Exception {
  const new();
}
