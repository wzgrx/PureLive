// Xiaohongshu web signature, ported byte-for-byte from Catbus
// (`static/xhs/xhs_core/js/mns.js`, `sign.js`, `xs_common.js`). No browser,
// no WebView and no copied site JS at runtime; the algorithms are here.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

const _xysPrefix = 'XYS_';
const _customB64Alpha = 'ZmserbBoHQtNP+wOcza/LpngG8yJq42KWYj0DSfdikx3VT16IlUAFM97hECvuRX5';
const _x3B64Alpha = 'MfgqrsbcyzPQRStuvC7mn501HIJBo2DEFTKdeNOwxWXYZap89+/A4UVLhijkl63G';
const _x3B58Alpha = 'NOPQRStuvwxWXYZabcyz012DEFTKLMdefghijkl4563GHIJBC7mnop89+/';
const _stdB64Alpha = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/// Desktop Chrome user agent used by all web calls.
const String xiaohongshuUserAgent = _publicUserAgent;
const _publicUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/155.0.0.0 Safari/537.36';
const _webBuild = '6.57.6';
const _signVersion = '4.4.3';
const _appId = 'xhs-pc-web';
const _platform = 'Windows';

final Uint8List _keystream = base64Decode(
  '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',
);
final Uint8List _keystream0101 = base64Decode(
  'r1crlcplstnsdrtdLpfLZTKZzGYzmcxmM5nM5nM5nM5nMxkMBgMBAAAAAACAQCCQSCQSicTicTgcDgcDAYBAoFAoFIrFYjEYDAaDwWAwmEwmk8lkslmsVqvV6vX6/X4/n08nk0mk0ul0Op1OJ5NJpNLp9Ho9Ho9HI5FIpNJpNBqNRiMRCIRCIZDIZDKZTKbT6XS63e53Ox2OR6NRKBSKxQ==',
);

/// Local anonymous identity used by `login/activate` and later web APIs.
final class XiaohongshuAnonymous {
  /// Creates an identity.
  const new({
    required this.a1,
    required this.webId,
    required this.deviceId,
    required this.loadTs,
    required this.ets,
    required this.userAgent,
    this.acwTc,
  });

  /// The 52-character device cookie.
  final String a1;

  /// MD5 of [a1].
  final String webId;

  /// A UUID v4 device identifier.
  final String deviceId;

  /// Milliseconds the page loaded.
  final int loadTs;

  /// Browser `ets` cookie, the earlier page timestamp.
  final int ets;

  /// Desktop Chrome user agent.
  final String userAgent;

  /// The gateway's `acw_tc` cookie, once a response has set one.
  final String? acwTc;

  /// Cookies before activation, in Catbus's browser order.
  Map<String, String> get cookies => {
    'ets': '$ets',
    'webBuild': _webBuild,
    'xsecappid': _appId,
    'loadts': '$loadTs',
    'a1': a1,
    'webId': webId,
    // The gateway cookie is optional; a map element is clearer here than
    // a null-aware spread.
    // ignore: use_null_aware_elements
    if (acwTc != null) 'acw_tc': acwTc!,
  };

  /// The same identity with the gateway's [acwTc] cookie.
  XiaohongshuAnonymous withAcwTc(String acwTc) => XiaohongshuAnonymous(
    a1: a1,
    webId: webId,
    deviceId: deviceId,
    loadTs: loadTs,
    ets: ets,
    userAgent: userAgent,
    acwTc: acwTc,
  );
}

/// The activated guest session.
final class XiaohongshuSession {
  /// Creates an activated session.
  const new({required this.anonymous, required this.userId, required this.webSession, this.webSsk});

  /// The identity that activated.
  final XiaohongshuAnonymous anonymous;

  /// Guest `user_id`.
  final String userId;

  /// Guest `web_session` cookie.
  final String webSession;

  /// Decrypted SSK as base64, when activation returned one.
  final String? webSsk;

  /// Cookies after activation.
  Map<String, String> get cookies => {...anonymous.cookies, 'web_session': webSession};
}

/// Builds the guest identity: `a1` is `hex(now_ms) + 30 random + "50000" +
/// CRC32`, cut to 52; `webId` is its MD5.
XiaohongshuAnonymous xiaohongshuAnonymous({Random? random, DateTime? now}) {
  final rng = random ?? Random.secure();
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final head = stamp.toRadixString(16);
  const charset = 'abcdefghijklmnopqrstuvwxyz1234567890';
  final tail = StringBuffer();
  for (var i = 0; i < 30; i++) {
    tail.write(charset[rng.nextInt(charset.length)]);
  }
  final part = '$head${tail}50000';
  var a1 = '$part${_crc32(part)}';
  if (a1.length > 52) a1 = a1.substring(0, 52);
  return XiaohongshuAnonymous(
    a1: a1,
    webId: _md5Hex(a1),
    deviceId: _uuid4(rng),
    loadTs: stamp + 50 + rng.nextInt(151),
    ets: stamp,
    userAgent: _publicUserAgent,
  );
}

/// Signature material for one request.
final class XiaohongshuSignature {
  /// Creates signature material.
  const new({required this.xs, required this.xt, required this.xsCommon, required this.x3, required this.trace});

  /// `x-s` envelope.
  final String xs;

  /// `x-t` timestamp.
  final String xt;

  /// `x-s-common`.
  final String xsCommon;

  /// The raw MNS payload inside [xs].
  final String x3;

  /// `x-b3-traceid` value.
  final String trace;
}

/// Signs one request exactly as Catbus's `signFull` does.
XiaohongshuSignature xiaohongshuSignature({
  required String method,
  required String uri,
  required Map<String, String> cookies,
  Object? data,
  String? queryString,
  String tier = '0301',
  int? seq,
  int? envConst,
  List<int>? envFpTail,
  String? dslPair,
  String? b1,
  String? webSsk,
  int? xt,
  int? version,
  DateTime? now,
  Random? random,
}) {
  final a1 = cookies['a1'];
  if (a1 == null || a1.isEmpty) throw ArgumentError('a1 cookie is required');
  final at = now ?? DateTime.now();
  final ts = at.millisecondsSinceEpoch;
  final stamp = xt ?? ts;
  final rng = random ?? Random.secure();
  final nonceVersion = version ?? rng.nextInt(1 << 32);
  final sequences = seq ?? 1;
  final m = _tierMaterial(tier, envConst, envFpTail);
  final dataText = data == null || data == ''
      ? ''
      : data is String
      ? data
      : jsonEncode(data);
  final query = queryString;
  final apiPath = method.toUpperCase() == 'POST'
      ? uri
      : query == null || query.isEmpty
      ? uri
      : '$uri?$query';
  final content = '$apiPath$dataText';
  final fullBytes = utf8.encode(content);
  final md5Full = _md5Bytes(content);
  final md5Api = _md5Bytes(apiPath);
  final x3 = _signTier(
    tier: tier,
    api: apiPath,
    data: dataText,
    a1: a1,
    appId: _appId,
    deviceTag: 'a3',
    version: nonceVersion,
    ts: ts,
    loadTs: int.tryParse(cookies['loadts'] ?? '') ?? ts,
    seq: sequences,
    envConst: m.constValue,
    envFpTail: m.tail,
    md5Full: md5Full,
    md5Api: md5Api,
    fullLen: fullBytes.length,
  );
  final x4 = data == null || data == ''
      ? ''
      : data is String
      ? 'string'
      : 'object';
  final envelope = <String, Object?>{
    'x0': _signVersion,
    'x1': _appId,
    'x2': _platform,
    'x3': x3,
    'x4': x4,
    'x5': _hex(md5Full),
  };
  final ssk = webSsk == null || webSsk.isEmpty ? null : _encSskSign(md5Full, webSsk, _appId, stamp, rng);
  if (ssk != null) {
    envelope['x6'] = {_appId: ssk.$1};
    envelope['x7'] = {_appId: ssk.$2};
  }
  final xs = '$_xysPrefix${_encodeAlphabet(base64Encode(utf8.encode(jsonEncode(envelope))), _customFromStd)}';
  final xsCommon = _xsCommon(
    a1: a1,
    xt: '$stamp',
    xs: xs,
    dslPair: dslPair ?? 'null;',
    b1: b1 ?? '',
    webBuild: cookies['webBuild'] ?? _webBuild,
  );
  return XiaohongshuSignature(xs: xs, xt: '$stamp', xsCommon: xsCommon, x3: x3, trace: _randomHex(rng, 16));
}

/// Headers for a signed web API call. Kept for callers that only need the
/// four browser signature headers; new callers should use
/// [xiaohongshuSignature] and order the full browser set themselves.
Map<String, String> xiaohongshuSignHeaders({
  required String method,
  required String uri,
  required Map<String, String> cookies,
  Object? query,
  String? queryString,
  String? body,
  String? tier,
  int? seq,
  int? envConst,
  List<int>? envFpTail,
  String? dslPair,
  String? b1,
  String? webSsk,
  int? xt,
  int? version,
  String appId = _appId,
  DateTime? now,
  Random? random,
}) {
  final data = query ?? body ?? '';
  final signature = xiaohongshuSignature(
    method: method,
    uri: uri,
    cookies: cookies,
    data: data,
    queryString: queryString,
    tier: tier ?? '0301',
    seq: seq,
    envConst: envConst,
    envFpTail: envFpTail,
    dslPair: dslPair,
    b1: b1,
    webSsk: webSsk,
    xt: xt,
    version: version,
    now: now,
    random: random,
  );
  return {
    'x-s': signature.xs,
    'x-s-common': signature.xsCommon,
    'x-t': signature.xt,
    'x-b3-traceid': signature.trace,
    'x-xray-traceid': _xrayTraceId(signature.xt, random),
    'x-mns': 'unload',
    'xy-direction': '${10 + (random ?? Random.secure()).nextInt(91)}',
  };
}

/// Reads `data.user_id`, `data.session` and `data.ssk` from activation.
XiaohongshuSession? xiaohongshuActivated(XiaohongshuAnonymous anonymous, String body, {String? webSsk}) {
  if (body.length > 2 * 1024 * 1024) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (decoded is! Map || decoded['success'] != true) return null;
  final data = decoded['data'];
  if (data is! Map) return null;
  final uid = data['user_id'] ?? data['userId'];
  final session = data['session'] ?? data['web_session'];
  if (uid is! String || !RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(uid)) return null;
  if (session is! String || session.isEmpty || session.length > 512) return null;
  return XiaohongshuSession(anonymous: anonymous, userId: uid, webSession: session, webSsk: webSsk);
}

/// `POST /login/activate` body: 32 random bytes, base64. Catbus sends a real
/// X25519 public key; the server accepts any 32-byte key, so callers that
/// also need to decrypt `ssk` pass the public half of their key pair.
String xiaohongshuActivateBody({Random? random, String? publicKey}) {
  if (publicKey != null) return jsonEncode({'client_public_key_base64': publicKey});
  final rng = random ?? Random.secure();
  final bytes = Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
  return jsonEncode({'client_public_key_base64': base64Encode(bytes)});
}

class _Material {
  const new(this.constValue, this.tail);
  final int constValue;
  final List<int> tail;
}

_Material _tierMaterial(String tier, int? envConst, List<int>? envFpTail) {
  if (envConst != null && envFpTail != null) return _Material(envConst, envFpTail);
  return switch (tier) {
    '0101' => const _Material(1327, [249, 83, 103, 103, 201, 181, 131, 99, 94, 7, 68, 250, 132, 21]),
    '0201' => const _Material(1315, [248, 83, 103, 103, 201, 181, 131, 99, 94, 7, 68, 250, 132, 21]),
    _ => const _Material(1352, [249, 65, 103, 103, 201, 181, 131, 99, 94, 7, 68, 250, 132, 21]),
  };
}

String _signTier({
  required String tier,
  required String api,
  required String data,
  required String a1,
  required String appId,
  required String deviceTag,
  required int version,
  required int ts,
  required int loadTs,
  required int seq,
  required int envConst,
  required List<int> envFpTail,
  required List<int> md5Full,
  required List<int> md5Api,
  required int fullLen,
}) {
  final plain = _packBytes(
    api: api,
    data: data,
    a1: a1,
    appId: appId,
    deviceTag: deviceTag,
    version: version,
    ts: ts,
    loadTs: loadTs,
    seq: seq,
    envConst: envConst,
    envFpTail: envFpTail,
    md5Full: md5Full,
    md5Api: md5Api,
    fullLen: fullLen,
  );
  return switch (tier) {
    '0101' => 'mns0101_${_base58Custom(_xor(plain, _keystream0101))}',
    '0201' => 'mns0201_${_encodeAlphabet(base64Encode(_xxtea(_toWordsLe(plain, true))), _x3FromStd)}',
    _ => 'mns0301_${_encodeAlphabet(base64Encode(_xor(plain, _keystream)), _x3FromStd)}',
  };
}

List<int> _packBytes({
  required String api,
  required String data,
  required String a1,
  required String appId,
  required String deviceTag,
  required int version,
  required int ts,
  required int loadTs,
  required int seq,
  required int envConst,
  required List<int> envFpTail,
  required List<int> md5Full,
  required List<int> md5Api,
  required int fullLen,
}) {
  final versionKey = version & 255;
  final dsSig = _dsf([..._le64(ts), ...md5Api]).map((b) => b ^ versionKey).toList();
  return <int>[
    121,
    104,
    96,
    41,
    ..._le32(version),
    ..._le64(ts),
    ..._le64(loadTs),
    ..._le32(seq),
    ..._le32(envConst),
    ..._le32(fullLen),
    ...md5Full.take(8).map((b) => b ^ versionKey),
    a1.length,
    ...utf8.encode(a1),
    utf8.encode(appId).length,
    ...utf8.encode(appId),
    1,
    versionKey ^ 115,
    ...envFpTail,
    utf8.encode(deviceTag).length,
    ...utf8.encode(deviceTag),
    16,
    ...dsSig,
  ];
}

List<int> _xor(List<int> bytes, List<int> key) => [
  for (var i = 0; i < bytes.length; i++) bytes[i] ^ (i < key.length ? key[i] : 0),
];

List<int> _toWordsLe(List<int> bytes, bool includeLength) {
  final n = (bytes.length + 3) >> 2;
  final words = List<int>.filled(includeLength ? n + 1 : n, 0);
  if (includeLength) words[n] = bytes.length;
  for (var i = 0; i < bytes.length; i++) {
    words[i >> 2] = (words[i >> 2] | (bytes[i] << ((i & 3) * 8))) & 0xFFFFFFFF;
  }
  return words;
}

List<int> _xxtea(List<int> input, {String key = 'e6483ca2a1eed5e3', int delta = 1013904243}) {
  final v = [...input];
  if (v.length < 2) return v;
  final k = _toWordsLe(utf8.encode(key), false);
  final n = v.length - 1;
  var rounds = 6 + 52 ~/ v.length;
  var sum = 0;
  var z = v[n];
  while (rounds-- > 0) {
    sum = _i32(sum + delta);
    final e = (sum >> 2) & 3;
    for (var p = 0; p < n; p++) {
      final y = v[p + 1];
      z = v[p] = _i32(v[p] + _mx(sum, y, z, p, e, k));
    }
    final y = v[0];
    z = v[n] = _i32(v[n] + _mx(sum, y, z, n, e, k));
  }
  return v;
}

int _mx(int sum, int y, int z, int p, int e, List<int> k) => _i32(
  _i32(_ushr(z, 5) ^ _i32(y << 2)) + _i32(_ushr(y, 3) ^ _i32(z << 4)) ^ _i32(_i32(sum ^ y) + (k[(p & 3) ^ e] ^ z)),
);

String _base58Custom(List<int> bytes) {
  var value = BigInt.zero;
  for (final b in bytes) {
    value = (value << 8) | BigInt.from(b);
  }
  var body = '';
  while (value > BigInt.zero) {
    body = _x3B58Alpha[(value % BigInt.from(58)).toInt()] + body;
    value ~/= BigInt.from(58);
  }
  var zeros = 0;
  for (final b in bytes) {
    if (b != 0) break;
    zeros++;
  }
  return '${'1' * zeros}$body';
}

List<int> _dsf(List<int> input) {
  final len = input.length;
  var h1 = _i32(0x6d2b79f5 ^ len);
  var h2 = _i32(0x1b873593 ^ _i32(len << 8));
  var h3 = _i32(0x85ebca6b ^ _i32(len << 16));
  var h4 = _i32(0xc2b2ae35 ^ _i32(len << 24));
  int rd(int o) => _i32(input[o] | (input[o + 1] << 8) | (input[o + 2] << 16) | (input[o + 3] << 24));
  for (var i = 0; i + 8 <= len; i += 8) {
    final w0 = rd(i);
    final w1 = rd(i + 4);
    h1 = _rotl(_i32(_i32(h1 + w0) ^ h3), 7);
    h2 = _rotl(_i32(_i32(h2 ^ w0) + h4), 11);
    h3 = _rotl(_i32(_i32(h3 + w1) ^ h1), 13);
    h4 = _rotl(_i32(_i32(h4 ^ w1) + h2), 17);
  }
  h1 = _i32(h1 ^ len);
  h2 = _i32(h2 ^ h1);
  h3 = _i32(h3 + h2);
  h4 = _i32(h4 ^ h3);
  h1 = _rotl(h1, 9);
  h2 = _rotl(h2, 13);
  h3 = _rotl(h3, 17);
  h4 = _rotl(h4, 19);
  h1 = _i32(h1 + h3);
  h2 = _i32(h2 ^ h4);
  h3 = _i32(h3 + h1);
  h4 = _i32(h4 ^ h2);
  return [..._le32(h1), ..._le32(h2), ..._le32(h3), ..._le32(h4)];
}

int _rotl(int x, int r) => _i32(_i32(x << r) + _ushr(x, 32 - r));
int _i32(int v) {
  final x = v & 0xFFFFFFFF;
  return x >= 0x80000000 ? x - 0x100000000 : x;
}

int _ushr(int v, int n) => (v & 0xFFFFFFFF) >> n;

String _xsCommon({
  required String a1,
  required String xt,
  required String xs,
  required String dslPair,
  required String b1,
  required String webBuild,
}) {
  final cold = b1.isEmpty;
  final value = <String, Object?>{
    's0': 5,
    's1': '',
    'x0': '1',
    'x1': _signVersion,
    'x2': _platform,
    'x3': _appId,
    'x4': webBuild,
    'x5': a1,
    'x6': '',
    'x7': '',
    'x8': cold ? null : b1,
    'x9': _gens9(cold ? 'null' : b1),
    'x10': 0,
    'x11': 'normal',
    'x12': dslPair,
  };
  return _encodeAlphabet(base64Encode(utf8.encode(jsonEncode(value))), _customFromStd);
}

(String, String)? _encSskSign(List<int> md5Full, String webSsk, String appId, int now, Random rng) {
  final Object? decoded;
  try {
    decoded = jsonDecode(webSsk);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final encoded = decoded[appId];
  if (encoded is! String || encoded.isEmpty) return null;
  final secret = base64Decode(encoded);
  if (secret.length < 32) return null;
  final nonce = Uint8List(4);
  final value = (now + rng.nextInt(1 << 31)) & 0xFFFFFFFF;
  for (var i = 0; i < 4; i++) {
    nonce[i] = (value >> (i * 8)) & 255;
  }
  final digest = sha1.convert([...secret, ...nonce]).bytes;
  final encSsk = [...nonce, ...digest, ...secret.sublist(32)];
  final sign = sha1.convert([...md5Full, ...encSsk]).toString();
  return (base64Encode(utf8.encode(sign)), base64Encode(encSsk));
}

int _gens9(String value) {
  var c = -1;
  for (var i = 0; i < value.length; i++) {
    c = _polyTable[(255 & c) ^ value.codeUnitAt(i)] ^ _ushr(c, 8);
  }
  return _i32(-1 ^ c ^ 0xedb88320);
}

String _encodeAlphabet(String input, List<String> table) {
  final out = StringBuffer();
  for (var i = 0; i < input.length; i++) {
    final index = _stdB64Alpha.indexOf(input[i]);
    out.write(index < 0 ? input[i] : table[index]);
  }
  return out.toString();
}

List<String> get _customFromStd => _mapAlphabet(_customB64Alpha);
List<String> get _x3FromStd => _mapAlphabet(_x3B64Alpha);
List<String> _mapAlphabet(String to) => [for (var i = 0; i < _stdB64Alpha.length; i++) to[i]];

List<int> _md5Bytes(String value) => md5.convert(utf8.encode(value)).bytes;
String _md5Hex(String value) => md5.convert(utf8.encode(value)).toString();
String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _le32(int n) => Uint8List.fromList([for (var i = 0; i < 4; i++) (n >> (i * 8)) & 255]);
List<int> _le64(int n) => [for (var i = 0; i < 8; i++) (n >> (i * 8)) & 255];

List<int> _makePolyTable() {
  const poly = 0xEDB88320;
  return List<int>.generate(256, (d) {
    var r = d;
    for (var i = 0; i < 8; i++) {
      r = (r & 1) != 0 ? _ushr(r, 1) ^ poly : _ushr(r, 1);
    }
    return r;
  });
}

final List<int> _polyTable = _makePolyTable();

int _crc32(String value) {
  var c = 0xFFFFFFFF;
  for (var i = 0; i < value.length; i++) {
    c = _polyTable[(c & 0xFF) ^ value.codeUnitAt(i)] ^ _ushr(c, 8);
  }
  return (0xFFFFFFFF ^ c) & 0xFFFFFFFF;
}

String _uuid4(Random rng) {
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0F) | 0x40;
  bytes[8] = (bytes[8] & 0x3F) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

String _randomHex(Random rng, int length) {
  const chars = 'abcdef0123456789';
  return List<String>.generate(length, (_) => chars[rng.nextInt(16)]).join();
}

String _xrayTraceId(String xt, Random? random) {
  final rng = random ?? Random.secure();
  final stamp = int.tryParse(xt) ?? DateTime.now().millisecondsSinceEpoch;
  final seq = rng.nextInt(1 << 23);
  final head = ((stamp << 23) | seq).toUnsigned(64).toRadixString(16).padLeft(16, '0');
  return '$head${_randomHex(rng, 16)}';
}

/// An X25519 handshake for `login/activate`.
final class XiaohongshuHandshake {
  /// Creates a handshake from its raw parts.
  const new({required this.privateKeyBase64, required this.publicKeyBase64, required this.privateKey});

  /// Raw private key, base64, for [acceptXiaohongshuSsk].
  final String privateKeyBase64;

  /// Raw public key, base64, for the activation body.
  final String publicKeyBase64;

  /// The key pair used to decrypt `ssk`.
  final Object privateKey;
}

/// Creates a fresh X25519 handshake.
Future<XiaohongshuHandshake> xiaohongshuHandshake() async {
  final algorithm = X25519();
  final pair = await algorithm.newKeyPair();
  final private = await pair.extractPrivateKeyBytes();
  final public = await pair.extractPublicKey();
  return XiaohongshuHandshake(
    privateKeyBase64: base64Encode(private),
    publicKeyBase64: base64Encode(public.bytes),
    privateKey: pair,
  );
}

/// Decrypts `data.ssk` with [handshake], returning the base64 SSK that
/// `signFull` expects in its `webSsk` JSON.
Future<String?> acceptXiaohongshuSsk(XiaohongshuHandshake handshake, String encryptedSsk) async {
  final encrypted = base64Decode(encryptedSsk);
  if (encrypted.length < 28) return null;
  final nonce = encrypted.sublist(0, 12);
  final payload = encrypted.sublist(12);
  final ciphertext = payload.sublist(0, payload.length - 16);
  final tag = payload.sublist(payload.length - 16);
  final serverKey = SimplePublicKey(
    base64Decode('Kr0iygsCu3inYJNXCL4k4JuzaYQ2afI1xbwc7BH6sm8='),
    type: KeyPairType.x25519,
  );
  final shared = await X25519().sharedSecretKey(keyPair: handshake.privateKey as KeyPair, remotePublicKey: serverKey);
  final secret = await shared.extractBytes();
  final clear = await AesGcm.with256bits().decrypt(
    SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
    secretKey: SecretKey(secret),
  );
  if (clear.length < 32) return null;
  return base64Encode(clear);
}

/// Extracts `ssk` from an activation response.
String? xiaohongshuActivationSsk(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final data = decoded['data'];
  final value = data is Map ? data['ssk'] : null;
  return value is String && value.isNotEmpty && value.length <= 8192 ? value : null;
}

/// Generates the browser `b1` snapshot used by `x-s-common`, with the
/// reference profile Catbus stores in `reference_profile.json`.
String xiaohongshuB1({required int now, required int loadTs}) {
  const x37 = '0|0|0|0|0|0|0|0|0|1|0|0|1|0|0|0|0|1|1|0|0|0|0|0';
  const x38 = '0|0|1|0|1|0|0|0|0|0|1|0|1|0|1|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0|0';
  const x82 =
      '1|_BHjFmfUMEtxhI|_AUuXfEG27Xa3x|__XHS_AGENT_V2|'
      '__xhsPendingNotePoint25300ReportMap|__xhsReportedNotePoint25300RecordMap|'
      'anti_hp_sign_config|__rap_app_id__|__rap_report__|__rap_last_sign_cost__|'
      '__rap_last_transform_cost__|__rap_hijack_installed__|__ed1a7dddf7c818e4bd|'
      '__hp_xhs_search_input_state__|__h';
  final timeOrigin = loadTs - 2618.8;
  final telemetry =
      '{mt:{to:$timeOrigin},m:{me:1,mm:15,md:1,mu:1,c:1},k:{},p:{ulr:0,ps:1,f:1,b:3,vc:0,rs:1,sc:0},'
      'st:{h:0,f:1,kr:0},ft:{ae:2.5540932739850417,ak:4.927237887556826,'
      'cdr:0.15566784512304102,bf:{ar:1.463768115942029,fr:3.19351939237125},'
      'fi:732.2000000476837}}';
  final fields = <String, String>{
    'x33': '0',
    'x34': '0',
    'x35': '0',
    'x36': '2',
    'x37': x37,
    'x38': x38,
    'x39': '22',
    'x42': '3.5.6',
    'x43': 'Canvas not supported',
    'x44': '$now',
    'x45': '__SEC_CAV__1-1-1-1-1|',
    'x46': 'false',
    'x48': '',
    'x49': '{list:[],type:}',
    'x50': '131,88,103',
    'x51': '',
    'x52': '',
    'x82': x82,
    'x84': telemetry,
  };
  final plain = jsonEncode(fields);
  final encrypted = _rc4(utf8.encode(plain));
  final expanded = utf8.encode(String.fromCharCodes(encrypted));
  return _encodeAlphabet(base64Encode(expanded), _customFromStd);
}

List<int> _rc4(List<int> plain) {
  const key = 'xhswebmplfbt';
  final state = List<int>.generate(256, (i) => i);
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + state[i] + key.codeUnitAt(i % key.length)) & 0xFF;
    final swap = state[i];
    state[i] = state[j];
    state[j] = swap;
  }
  var i = 0;
  j = 0;
  final out = <int>[];
  for (final byte in plain) {
    i = (i + 1) & 0xFF;
    j = (j + state[i]) & 0xFF;
    final swap = state[i];
    state[i] = state[j];
    state[j] = swap;
    out.add(byte ^ state[(state[i] + state[j]) & 0xFF]);
  }
  return out;
}
