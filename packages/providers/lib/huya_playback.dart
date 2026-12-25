part of 'astra_providers.dart';

/// Huya's two public RPCs use the same TUP3 envelope and identity layout.
/// Request and response bodies never carry the viewer's account cookies.
abstract final class _HuyaRpc {
  static List<int> number(int tag, int value) {
    final key = tag << 4;
    if (value == 0) return [key | 12];
    if (value <= 127) return [key, value];
    if (value <= 32767) return [key | 1, value >> 8, value & 255];
    return [key | 3, ...(ByteData(8)..setInt64(0, value)).buffer.asUint8List()];
  }

  static List<int> text(int tag, String value) {
    final bytes = utf8.encode(value);
    if (bytes.length > 255) throw const FormatException('虎牙字段过长');
    return [tag << 4 | 6, bytes.length, ...bytes];
  }

  static List<int> _blob(int tag, List<int> bytes) => [
    tag << 4 | 13,
    0,
    ...number(0, bytes.length),
    ...bytes,
  ];

  static List<int> identity(int tag, String client, {int uid = 0}) => [
    tag << 4 | 10,
    ...number(0, uid),
    ...text(1, ''),
    ...text(2, ''),
    ...text(3, client),
    ...text(4, ''),
    ...number(5, 0),
    ...text(6, ''),
    ...text(7, ''),
    11,
  ];

  static Uint8List request(String service, String method, List<int> fields) {
    final params = [
      8,
      ...number(0, 1),
      ...text(0, 'tReq'),
      ..._blob(1, [10, ...fields, 11]),
    ];
    final packet = [
      ...number(1, 3),
      ...number(2, 0),
      ...number(3, 0),
      ...number(4, 0),
      ...text(5, service),
      ...text(6, method),
      ..._blob(7, params),
      ...number(8, 0),
      0x98,
      12,
      0xa8,
      12,
    ];
    final bytes = Uint8List(packet.length + 4);
    ByteData.sublistView(bytes).setUint32(0, bytes.length);
    bytes.setRange(4, bytes.length, packet);
    return bytes;
  }

  static Map? response(Uint8List bytes, {bool requireStatus = false}) {
    if (bytes.length < 5 ||
        ByteData.sublistView(bytes).getUint32(0) != bytes.length) {
      throw const FormatException('虎牙响应长度异常');
    }
    final packet = _Fields(Uint8List.sublistView(bytes, 4)).map();
    final raw = packet[7];
    if (packet[1] != 3 || raw is! Uint8List)
      throw const FormatException('虎牙响应格式异常');
    final params = _Fields(raw).parameters();
    final status = params[''];
    if (status == null ? requireStatus : _Fields(status).map()[0] != 0)
      return null;
    final result = params['tRsp'];
    if (result == null) return null;
    final root = _Fields(result).map()[0];
    return root is Map ? root : null;
  }
}

final class _HuyaGrant {
  const _HuyaGrant(this.query, this.expires);
  final String query;
  final DateTime expires;

  MediaValidity validity(Uri uri) {
    final window = _MediaDeadlines.of('huya', uri, format: 'flv')!;
    if (window.invalidAt != null && !expires.isBefore(window.invalidAt!))
      return window;
    final life = expires.difference(DateTime.now());
    final lead = min(30, max(0, life.inSeconds ~/ 4));
    final refresh = expires.subtract(Duration(seconds: lead));
    return MediaValidity(
      refresh.isBefore(window.refreshAt) ? refresh : window.refreshAt,
      invalidAt: expires,
      mayDisconnect: window.mayDisconnect,
    );
  }
}

/// Guest FLV sessions are issued for a named stream, not a quality or a
/// particular edge. Share concurrent calls only; every renewal gets a new
/// server response. A directory/status lookup never starts a session.
final class _HuyaPlayback {
  static const _client = 'PureLive/6.3';
  static const _headers = {
    'Origin': 'https://www.huya.com',
    'Referer': 'https://www.huya.com/',
    'User-Agent': _client,
  };
  static final _name = RegExp(r'^[A-Za-z0-9_-]{1,180}$');
  final _pending = <String, Future<_HuyaGrant?>>{};
  Future<int?>? _guest;
  int _lastRequest = 0;

  static Map<String, String> mediaHeaders(String room) => {
    ..._headers,
    'Referer': Uri.https('www.huya.com', '/$room').toString(),
  };

  Future<int?> _register(JsonPoster http) async {
    final body = await http
        .postJson(Uri.https('udblgn.huya.com', '/web/anonymousLogin'), const {
          'appId': 5002,
          'byPass': 3,
          'context': '',
          'version': '2.4',
          'data': <String, Object?>{},
        }, headers: _headers)
        .timeout(const Duration(seconds: 3));
    final uid = int.tryParse(_str(_map(_map(jsonDecode(body))['data'])['uid']));
    return uid != null && uid > 0 ? uid : null;
  }

  Future<int?> _viewer(JsonPoster http) async {
    final pending = _guest ??= _register(http);
    int? uid;
    try {
      return uid = await pending;
    } finally {
      if (uid == null && identical(_guest, pending)) _guest = null;
    }
  }

  Future<_HuyaGrant?> _issue(
    PublicBinaryPoster http,
    int uid,
    String name,
  ) async {
    final payload = _HuyaRpc.request('liveui', 'getCdnTokenInfoEx', [
      ..._HuyaRpc.text(0, ''),
      ..._HuyaRpc.text(1, name),
      ..._HuyaRpc.number(2, 0),
      ..._HuyaRpc.identity(3, _client, uid: uid),
      ..._HuyaRpc.number(4, 66),
    ]);
    final response = await http.postBinary(
      Uri.https('wup.huya.com', '/'),
      payload,
      headers: const {..._headers, 'Content-Type': 'application/x-wup'},
      maxBytes: 65536,
      timeout: const Duration(seconds: 4),
    );
    final fields = _HuyaRpc.response(response, requireStatus: true);
    final token = fields?[0], ttl = fields?[1];
    if (token is! String ||
        token.isEmpty ||
        token.length > 8192 ||
        ttl is! int ||
        ttl <= 0) {
      return null;
    }
    final now = DateTime.now().toUtc();
    final serverEnd = ttl > 1000000000000
        ? DateTime.fromMillisecondsSinceEpoch(ttl, isUtc: true)
        : ttl > 1000000000
        ? DateTime.fromMillisecondsSinceEpoch(ttl * 1000, isUtc: true)
        : now.add(Duration(seconds: ttl));
    final fieldsByName = Uri.splitQueryString(token.replaceAll('+', '%2B'));
    final time = fieldsByName['wsTime']?.toLowerCase() ?? '';
    final seconds = int.tryParse(time, radix: 16);
    if (seconds == null || seconds < 946684800 || seconds >= 4102444800)
      return null;
    final windowEnd = DateTime.fromMillisecondsSinceEpoch(
      (seconds + 300) * 1000,
      isUtc: true,
    );
    final expires = serverEnd.isBefore(windowEnd) ? serverEnd : windowEnd;
    if (!now.isBefore(expires)) return null;
    if (!fieldsByName.containsKey('fm')) {
      return fieldsByName['wsSecret']?.isNotEmpty == true
          ? _HuyaGrant(token, expires)
          : null;
    }

    // Follow the guest playback contract using the server's current
    // template, channel and registered guest ID. Never substitute a
    // presenter or a locally fabricated viewer when registration fails.
    final template = utf8.decode(base64.decode(fieldsByName['fm']!));
    if (!const [r'$0', r'$1', r'$2', r'$3'].every(template.contains))
      return null;
    // The guest endpoint omits the default transport on desktop.
    final type = fieldsByName['ctype'] ?? 'huya_webh5';
    final platform = fieldsByName['t'] ?? '100';
    if (type.isEmpty || platform.isEmpty || platform == '103') return null;
    _lastRequest = max(_lastRequest + 1, now.millisecondsSinceEpoch);
    final sequence = uid + _lastRequest;
    final low = uid & 0xffffffff;
    final user = (uid - low) | (((low << 8) | (low >> 24)) & 0xffffffff);
    String digest(String value) => md5.convert(utf8.encode(value)).toString();
    final signed = template
        .replaceFirst(r'$0', user.toString())
        .replaceFirst(r'$1', name)
        .replaceFirst(r'$2', digest('$sequence|$type|$platform'))
        .replaceFirst(r'$3', time);
    final query = <String, String>{...fieldsByName}
      ..removeWhere(
        (key, _) =>
            const {'fm', 'uid', 'uuid', 'u', 'seqid', 'wsSecret'}.contains(key),
      )
      ..addAll({
        'wsTime': time,
        'ctype': type,
        't': platform,
        'ver': '1',
        'seqid': '$sequence',
        'u': '$user',
        'wsSecret': digest(signed),
      });
    query.putIfAbsent('fs', () => 'bgct');
    return _HuyaGrant(Uri(queryParameters: query).query, expires);
  }

  Future<_HuyaGrant?> _open(
    JsonPoster registration,
    PublicBinaryPoster rpc,
    String name,
  ) async {
    try {
      final uid = await _viewer(registration);
      return uid == null ? null : await _issue(rpc, uid, name);
    } on Exception {
      // A profile may still advertise independently playable public URLs.
      return null;
    } on ArgumentError {
      return null;
    } finally {
      _pending.remove(name);
    }
  }

  static Map<Uri, String> advertisedStreams(
    Transport source,
    Json stream,
    Iterable<Uri> inputs,
  ) {
    final public = source is AccountContext ? source.anonymous : source;
    if (public is! JsonPoster || public is! PublicBinaryPoster) return const {};
    final advertised = <String>{};
    for (final row in _rows(stream['baseSteamInfoList']).take(24)) {
      final name = _str(row['sStreamName']);
      if (_name.hasMatch(name)) advertised.add(name);
    }
    final names = <Uri, String>{};
    for (final uri in inputs) {
      if (uri.scheme != 'https' ||
          uri.port != 443 ||
          !uri.host.endsWith('.flv.huya.com') ||
          !uri.path.endsWith('.flv') ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment)
        continue;
      final file = uri.pathSegments.last;
      if (file.length <= 4) continue;
      final name = file.substring(0, file.length - 4);
      if (advertised.contains(name)) names[uri] = name;
    }
    return names;
  }

  // Neon offers a separate manual stream for a public -imgplus feed.
  // This is a request name only. The normal URL and its query must never
  // be used to play that tier, including after a failed renewal.
  static String? originalName(String name) {
    const suffix = '-imgplus';
    if (!name.endsWith(suffix) || name.length <= suffix.length) return null;
    return name.substring(0, name.length - suffix.length);
  }

  Future<Map<Uri, _HuyaGrant>> prepare(
    Transport source,
    Map<Uri, String> names,
  ) async {
    final public = source is AccountContext ? source.anonymous : source;
    if (public is! JsonPoster || public is! PublicBinaryPoster) return const {};
    final unique = names.values.toSet();
    if (unique.isEmpty || unique.length > 4) return const {};
    final grants = <String, _HuyaGrant>{};
    await Future.wait(
      unique.map((name) async {
        final grant = await _pending.putIfAbsent(
          name,
          () => _open(public as JsonPoster, public as PublicBinaryPoster, name),
        );
        if (grant != null && grant.expires.isAfter(DateTime.now()))
          grants[name] = grant;
      }),
    );
    return {
      for (final entry in names.entries)
        if (grants[entry.value] case final grant?) entry.key: grant,
    };
  }
}
