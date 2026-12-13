import 'dart:async';
import 'routes.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

/// Expose only provider-approved resources on a private loopback port.
/// Player and recorder see opaque handles rather than upstream credentials.
final class LocalHls implements PlaylistRelay {
  const LocalHls({this.settings});
  final Library? settings;
  @override
  Future<LocalPlaylist> open(Uri entry, {required bool Function(Uri) accepts,
      required Map<String,String> Function(Uri) headers}) async {
    if (!accepts(entry)) throw const Failure(Problem.malformed,'播放清单不在允许范围内');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _LocalHls(server,entry,accepts,headers,settings);
  }
}

final class _LocalHls implements LocalPlaylist {
  _LocalHls(this._server, this._master, this._accepts, this._headers,this.settings) {
    _server.idleTimeout = const Duration(seconds:30);
    _server.listen(_serve, onError:(Object _) => unawaited(close()));
  }
  final HttpServer _server;
  final Uri _master;
  final bool Function(Uri) _accepts;
  final Map<String,String> Function(Uri) _headers;
  final Library? settings;
  late final _client = routed(settings,scope:RouteScope.video)
    ..connectionTimeout = const Duration(seconds:10)
    ..maxConnectionsPerHost = 12
    ..autoUncompress = false;
  final _items = <String, Uri>{};
  static final _random = Random.secure();
  final _prefix = base64UrlEncode(List.generate(24, (_) => _random.nextInt(256)));
  bool _closed = false;
  int _pending = 0;
  String get _origin => 'http://127.0.0.1:' + _server.port.toString();

  @override
  late final Uri entry = Uri.parse('$_origin/$_prefix/master.m3u8');

  String _alias(Uri uri) {
    if (!_accepts(uri) || uri.toString().length > 16384) {
      throw const FormatException('清单资源超出平台范围');
    }
    final digest = sha256.convert(utf8.encode(uri.toString())).toString();
    final suffix = RegExp(r'\.[a-zA-Z0-9]{1,8}$').firstMatch(uri.path)?[0] ?? '.bin';
    final key = '/$_prefix/$digest$suffix';
    _items.remove(key);
    if (_items.length >= 4096) _items.remove(_items.keys.first);
    _items[key] = uri;
    return _origin + key;
  }

  String _rewrite(Uri base, String raw) {
    if (!raw.trimLeft().startsWith('#EXTM3U')) throw const FormatException('无效清单');
    final attribute = RegExp(r'\bURI="([^"]+)"');
    return const LineSplitter().convert(raw).map((line) {
      final text = line.trim();
      if (text.isEmpty) return '';
      if (!text.startsWith('#')) return _alias(base.resolve(text));
      return text.replaceAllMapped(attribute,
          (match) => 'URI="' + _alias(base.resolve(match[1]!)) + '"');
    }).join('\n') + '\n';
  }

  Future<void> _serve(HttpRequest request) async {
    final sink = request.response;
    _pending++;
    try {
      final path = request.uri.path;
      final remote = path == entry.path ? _master : _items[path];
      if (_closed || remote == null || request.headers.host != '127.0.0.1' ||
          request.headers.port != _server.port ||
          !['GET','HEAD'].contains(request.method) || request.uri.hasQuery) {
        sink.statusCode = HttpStatus.notFound;
        return;
      }
      if (_pending > 24) {
        sink.statusCode = HttpStatus.serviceUnavailable;
        return;
      }
      final playlist = remote == _master || remote.path.endsWith('.m3u8');
      final outgoing = await _client.getUrl(remote);
      outgoing.followRedirects = false;
      outgoing.headers.set('Accept-Encoding','identity');
      for (final pair in _headers(remote).entries) {
        outgoing.headers.set(pair.key,pair.value);
      }
      final range = request.headers.value('range');
      if (!playlist && range != null && RegExp(r'^bytes=\d+-\d*$').hasMatch(range)) {
        outgoing.headers.set('Range',range);
      }
      final result = await outgoing.close().timeout(const Duration(seconds:15));
      sink.headers.set('Cache-Control','no-store');
      if (![200,206].contains(result.statusCode)) {
        sink.statusCode = result.isRedirect ? HttpStatus.badGateway : result.statusCode;
        await result.drain<void>().timeout(const Duration(seconds:5));
        return;
      }
      final payload = result.timeout(const Duration(seconds:20));
      if (playlist) {
        final buffer = BytesBuilder(copy:false);
        await for (final chunk in payload) {
          if (buffer.length + chunk.length > 2097152) throw const FormatException('播放清单过大');
          buffer.add(chunk);
        }
        final content = utf8.encode(_rewrite(remote, utf8.decode(buffer.takeBytes())));
        sink.headers.set('Content-Type','application/vnd.apple.mpegurl');
        sink.contentLength = content.length;
        if (request.method == 'GET') sink.add(content);
      } else {
        sink.statusCode = result.statusCode;
        for (final name in ['content-type','content-range','accept-ranges']) {
          final value = result.headers.value(name);
          if (value != null) sink.headers.set(name,value);
        }
        if (result.contentLength >= 0) sink.contentLength = result.contentLength;
        if (request.method == 'GET') {
          await sink.addStream(payload);
        } else {
          await payload.drain<void>();
        }
      }
    } catch (_) {
      try { sink.statusCode = HttpStatus.badGateway; } catch (_) {}
    } finally {
      _pending--;
      try { await sink.close(); } catch (_) {}
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _items.clear();
    _client.close(force:true);
    await _server.close(force:true);
  }
}
