import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'local_exchange.dart';

/// A read-only, short-lived diagnostic snapshot. This port never accepts
/// remote commands or reads the library. Closing the QR view revokes it.
final class LocalReport {
  LocalReport._(this._server,this._path,this._body,this._favorites);
  final bool _favorites;
  final HttpServer _server;
  final String _path;
  final List<int> _body;
  InternetAddress? _viewer;
  Timer? _timer;
  bool _closed=false;
  String get link=>Uri(scheme:'http',host:_server.address.address,port:_server.port,path:_path).toString();

  static Future<LocalReport> open(String snapshot,{bool favorites=false}) async {
    final data=utf8.encode(snapshot);
    if (data.isEmpty || data.length>(favorites?4194304:524288)) throw const FormatException();
    final local=(await LocalExchange.interfaces()).firstOrNull;
    if (local==null) throw const SocketException('No local network');
    final rng=Random.secure();
    final key=base64UrlEncode(List.generate(24,(_)=>rng.nextInt(256)));
    final server=await HttpServer.bind(local,0);
    final share=LocalReport._(server,'/report/$key',data,favorites);
    server.idleTimeout=const Duration(seconds:5);
    server.listen((request)=>unawaited(share._reply(request)),onError:(Object _)=>share.close());
    share._timer=Timer(const Duration(minutes:2),share.close);
    return share;
  }

  Future<void> _reply(HttpRequest req) async {
    final res=req.response;
    try {
      final ip=req.connectionInfo?.remoteAddress;
      res.persistentConnection=false;
      res.headers.set('Cache-Control','no-store');
      res.headers.set('X-Content-Type-Options','nosniff');
      res.headers.set('Content-Security-Policy',"default-src 'none'; frame-ancestors 'none'");
      res.headers.set('Referrer-Policy','no-referrer');
      if (_closed || ip==null || !LocalExchange.private(ip) || req.uri.path!=_path ||
          req.headers.host!=_server.address.address || req.headers.port!=_server.port ||
          req.headers.value('origin')!=null || req.uri.hasQuery ||
          req.method!='GET' || (_viewer!=null && _viewer!.address!=ip.address)) {
        res.statusCode=HttpStatus.notFound;
      } else {
        _viewer=ip;
        if(_favorites) {
          res.headers.contentType=ContentType.json;
          res.headers.set('Content-Disposition','attachment; filename="PureLive-favorites.json"');
        } else {
          res.headers.contentType=ContentType('text','plain',charset:'utf-8');
        }
        res.contentLength=_body.length;
        res.add(_body);
      }
      await res.close();
    } catch (_) {
      try { await res.close(); } catch (_) {}
    }
  }

  void close() {
    if (_closed) return;
    _closed=true;
    _timer?.cancel();
    unawaited(_server.close(force:true));
  }
}
