import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'local_exchange.dart';
import 'package:astra_contracts/astra_contracts.dart';

const _discoveryPort = 39891;
const _probe = 'purelive-remote-discover-v1';
const _identity = 'purelive-remote-v1';
final _random = Random.secure();
String _nonce() => base64Url.encode(List.generate(32,(_) => _random.nextInt(256))).replaceAll('=','');

Future<Json> _read(Stream<List<int>> input) async {
  final data = BytesBuilder(copy:false);
  await for (final b in input.timeout(const Duration(seconds:6))) {
    if (data.length + b.length > 32768) throw const FormatException();
    data.add(b);
  }
  if (data.length == 0) return {};
  final obj = jsonDecode(utf8.decode(data.takeBytes()));
  if (obj is! Json) throw const FormatException();
  return obj;
}

/// Pairing grants playback control only. The receiver may separately
/// grant one direction of one video call to this in-memory identity.
final class MirrorPeer {
  MirrorPeer(this.address):label=_nonce().substring(0,5);
  final String address,label;
  String get title=>address+' · '+label;
}

abstract interface class MirrorSignals {
  String? offeredTo(MirrorPeer peer);
  bool get occupied;
  Future<Json> exchange(MirrorPeer peer,String operation,Json data);
  void revoke(MirrorPeer peer);
}

class MediaRemote {
  MediaRemote(this.bridge,this.changed,{this.directory});
  final LocalDirectory? directory;
  void Function()? _withdraw;
  final MediaControls bridge;
  final void Function() changed;
  final _id = _nonce();
  final _paired = <String,({String peer,DateTime until,MirrorPeer device})>{};
  MirrorSignals? mirror;
  List<MirrorPeer> get devices=>[for (final pair in _paired.values)
    if (pair.until.isAfter(DateTime.now())) pair.device];
  final Set<HttpRequest> _requests = {};
  HttpServer? _server;
  RawDatagramSocket? _discovery;
  Timer? _sweep;
  String _page = '',code = '';
  int _epoch = 0, _attempts = 0;
  DateTime? _blocked;
  bool _pending = false;
  bool get running => _server != null;
  String get url => running ? 'http://' + _server!.address.address + ':' + _server!.port.toString() + '/' : '';
  String get name => 'PureLive ' + Platform.operatingSystem;
  List<String> get controllers => _paired.values.map((s) => s.peer).toSet().toList();

  void revoke() {
    _epoch++;
    for (final pair in _paired.values) {mirror?.revoke(pair.device);}
    _paired.clear();
    _rotate();
  }
  void _rotate() {
    _attempts = 0;
    code = running ? (100000 + _random.nextInt(900000)).toString() : '';
    changed();
  }

  Future<void> enable(InternetAddress address,String html) async {
    if (!LocalExchange.private(address)) throw const FormatException('请使用本机局域网地址');
    stop();
    final state = _epoch;
    final server = await HttpServer.bind(address,0);
    if (_epoch != state) { await server.close(force:true); return; }
    _server = server;
    _page = html;
    _withdraw = directory?.publish(LocalService.remote,
        id:_id,name:name,address:server.address,port:server.port);
    _rotate();
    server.idleTimeout = const Duration(seconds:10);
    server.listen((request) => unawaited(_handle(request)),onError:(Object _) {
      if (_server == server) stop();
    });
    _sweep = Timer.periodic(const Duration(minutes:1),(_) {
      final previous = _paired.length;
      _paired.removeWhere((_,v) {
        if (v.until.isAfter(DateTime.now())) return false;
        mirror?.revoke(v.device);
        return true;
      });
      if (_paired.length != previous) changed();
    });
    try {
      final listener = await RawDatagramSocket.bind(InternetAddress.anyIPv4,_discoveryPort,reuseAddress:true);
      if (server != _server) { listener.close(); return; }
      _discovery = listener;
      listener.listen((event) {
        if (event != RawSocketEvent.read || _server != server) return;
        final p = LocalExchange.receivePacket(listener);
        if (p == null || p.data.length != _probe.length || !LocalExchange.private(p.address) ||
            ascii.decode(p.data,allowInvalid:true) != _probe) return;
        try {
          listener.send(utf8.encode(jsonEncode({'protocol':_identity,'id':_id,'name':name,'port':server.port})),
              p.address,p.port);
        } on SocketException { return; }
      },onError:(Object _) {});
    } on SocketException { /* Manual URL and QR entry still work. */ }
  }

  bool _pairedWith(String key,String address) {
    final session = _paired[key];
    return session != null && session.peer == address && session.until.isAfter(DateTime.now());
  }
  bool _equal(Object? value) {
    if (value is! String || value.length != 6 || code.length != 6) return false;
    var mismatch = 0;
    for (int i=0;i<6;i++) { mismatch |= value.codeUnitAt(i) ^ code.codeUnitAt(i); }
    return mismatch == 0;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final epoch = _epoch;
    final ip = req.connectionInfo?.remoteAddress;
    res.persistentConnection = false;
    res.headers.set('cache-control','no-store');
    res.headers.set('x-content-type-options','nosniff');
    res.headers.set('x-frame-options','DENY');
    res.headers.set('referrer-policy','no-referrer');
    void fail(int code) { res.statusCode = code; }
    void json(Json data) {
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(data));
    }
    try {
      final host = req.headers.value(HttpHeaders.hostHeader);
      final origin = req.headers.value('origin');
      if (_requests.length >= 16 || !running || ip == null || !LocalExchange.private(ip) ||
          'http://' + (host ?? '') + '/' != url || origin != null && origin != 'http://' + host! ||
          req.uri.hasQuery || req.uri.hasFragment) { fail(403); return; }
      _requests.add(req);
      final route = req.uri.path;
      if (req.method == 'GET' && route == '/') {
        res.headers.contentType = ContentType.html;
        res.headers.set('content-security-policy',"default-src 'none'; connect-src 'self'; media-src 'self' blob:; "
          "style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'");
        res.write(_page);
        return;
      }
      final post = req.method == 'POST';
      final body = post ? await _read(req) : const <String,Object?>{};
      if (epoch != _epoch || !running) { fail(409); return; }
      if (post && route == '/api/pair') {
        if (_blocked?.isAfter(DateTime.now()) == true || _paired.length >= 8) { fail(429); return; }
        if (!_equal(body['code'])) {
          if (++_attempts >= 5) {
            _blocked = DateTime.now().add(const Duration(minutes:1));
            _rotate();
          }
          fail(403);
          return;
        }
        final id = _nonce();
        final device=MirrorPeer(ip.address);
        _paired[id] = (peer:ip.address,until:DateTime.now().add(const Duration(hours:12)),device:device);
        _rotate();
        json({'name':name,'token':id,'device':device.label});
        return;
      }
      final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
      final id = auth.startsWith('Bearer ') ? auth.substring(7) : '';
      bool valid() => _epoch == epoch && running && _pairedWith(id,ip.address);
      if (!valid()) { fail(401); return; }
      final device=_paired[id]!.device;
      if (post && route == '/api/unpair') {
        mirror?.revoke(device);
        _paired.remove(id);
        changed();
        return;
      }
      final video=mirror;
      if (post && route=='/api/mirror') {
        final operation=body['operation'];
        if (video==null || operation is! String ||
            !const {'view','answer','push','stop'}.contains(operation)) {
          fail(400);return;
        }
        try {
          final result=await video.exchange(device,operation,body);
          if (!valid()) {video.revoke(device);fail(401);return;}
          json(result);
        } catch (_) {fail(409);}
        return;
      }
      final now = video?.occupied==true ? null : bridge.snapshot?.call();
      if (req.method == 'GET' && route == '/api/status') {
        json({'targetId':now?.$1,'state':now?.$2,'mirror':video?.offeredTo(device)});
        return;
      }
      if (now == null || _pending || !post) { fail(409); return; }
      _pending = true;
      try {
        if (route == '/api/link') {
          final link = body['text'];
          if (link is! String || link.isEmpty || link.length > 4096 ||
              await bridge.share?.call(link,valid) != true) fail(409);
          return;
        }
        if (now.$1 != body['targetId']) { fail(409); return; }
        if (route == '/api/text') {
          final text = body['text'];
          final input = body['inputId'];
          if (input is! int || input != now.$2['inputId'] || text is! String || text.length > 512 ||
              await bridge.enter?.call(input,text) != true) fail(409);
          return;
        }
        if (route != '/api/command') { fail(404); return; }
        final action = body['command'],value = body['value'],supported = now.$2['commands'];
        if (supported is! List || action is! String || !supported.contains(action) ||
            value != null && (value is! num || !value.isFinite || value < 0 || value > 1)) {
          fail(400); return;
        }
        try {
          if (await bridge.perform?.call(action,(value as num?)?.toDouble(),valid) != true) {
            fail(const {'saveFrame','recordLive','stopLive'}.contains(action)?412:409);
          }
        } on RemoteDeclined {
          fail(422);
        }
      } finally { _pending = false; }
    } catch (_) {
      try { fail(400); } catch (_) {}
    } finally {
      _requests.remove(req);
      try { await res.close(); } catch (_) {}
    }
  }

  void stop() {
    final old = _server;
    _server = null;
    _withdraw?.call();
    _withdraw = null;
    _sweep?.cancel();
    _discovery?.close();
    _discovery = null;
    _page = '';
    revoke();
    if (old != null) unawaited(old.close(force:true));
  }
}

class Handset {
  Handset(this.endpoint);
  final Uri endpoint;
  String _key = '';
  String name = '',deviceLabel='';
  final _client = HttpClient()..connectionTimeout = const Duration(seconds:6);
  static Future<List<LocalPeer>> find() async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4,0);
    final entries = <Uri,LocalPeer>{};
    try {
      socket.broadcastEnabled = true;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final p = LocalExchange.receivePacket(socket);
        if (p == null || p.data.length > 1024 || !LocalExchange.private(p.address) ||
            p.port != _discoveryPort || entries.length >= 48) return;
        try {
          final object = jsonDecode(utf8.decode(p.data));
          if (object is! Json || object['protocol'] != _identity) return;
          final name = object['name'],port = object['port'];
          if (name is! String || name.length > 80 || port is! int || port < 1 || port > 65535) return;
          final uri = Uri(scheme:'http',host:p.address.address,port:port);
          entries[uri] = (origin:uri,name:name);
        } catch (_) {}
      },onError:(Object _) {});
      for (int i = 0;i<2;i++) {
        socket.send(ascii.encode(_probe),InternetAddress('255.255.255.255'),_discoveryPort);
        await Future<void>.delayed(const Duration(milliseconds:750));
      }
      return entries.values.toList();
    } finally { socket.close(); }
  }

  Future<Json> _request(String path,[Json? body]) async {
    final ip = InternetAddress.tryParse(endpoint.host);
    if (ip == null || !LocalExchange.private(ip) || endpoint.scheme != 'http' ||
        endpoint.userInfo.isNotEmpty || endpoint.hasQuery || endpoint.hasFragment) throw const FormatException();
    final request = await _client.openUrl(body == null ? 'GET' : 'POST',endpoint.replace(path:'/api/' + path));
    request.followRedirects = false;
    if (_key.isNotEmpty) request.headers.set(HttpHeaders.authorizationHeader,'Bearer ' + _key);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      final payload = utf8.encode(jsonEncode(body));
      if (payload.length > 32768) throw const FormatException();
      request.contentLength = payload.length;
      request.add(payload);
    }
    final reply = await request.close().timeout(const Duration(seconds:18));
    if (reply.statusCode != 200) {
      await reply.drain<void>().timeout(const Duration(seconds:3));
      throw Failure(Problem.unavailable,switch (reply.statusCode) {
        401 => '遥控已断开，请重新配对',403 => '请核对接收端当前配对码',
        409 => '接收端页面已变化，请刷新状态',412 => '接收端未确认或当前直播已变化，本次未执行',
        422 => '对方已拒绝本次请求，未执行操作。不会自动重试。',
        429 => '请稍后再试',_ => '接收端未完成操作',
      },httpStatus:reply.statusCode);
    }
    return _read(reply);
  }

  Future<void> pair(String pin) async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) throw const FormatException('请输入六位配对码');
    final answer = await _request('pair',{'code':pin});
    final label=answer['device'];
    if (label is String && RegExp(r'^[a-zA-Z0-9_-]{5}$').hasMatch(label)) deviceLabel=label;
    final key = answer['token'];
    if (key is! String || key.length != 43) throw const FormatException('无效的配对应答');
    _key = key;
    name = (answer['name'] ?? endpoint.host).toString();
  }
  Future<Json> status() => _request('status');
  Future<Json> mirror(String operation,Json data)=>_request('mirror',
      {...data,'operation':operation});
  Future<void> command(String target,String action,[double? value]) async {
    await _request('command',{'targetId':target,'command':action,'value':?value});
  }
  Future<void> text(String target,int input,String text) async {
    await _request('text',{'targetId':target,'inputId':input,'text':text});
  }
  Future<void> room(String text) async { await _request('link',{'text':text}); }
  Future<void> close() async {
    try {
      if (_key.isNotEmpty) await _request('unpair',{}).timeout(const Duration(seconds:2));
    } catch (_) {
      // The receiver may already have revoked this link.
    } finally {
      _key = '';
      _client.close(force:true);
    }
  }
}
