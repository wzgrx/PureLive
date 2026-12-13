import 'dart:async';
import 'routes.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

part 'live_prefetch.dart';

/// Expose only provider-approved resources on a private loopback port.
/// Player and recorder see opaque handles rather than upstream credentials.
final class LocalHls implements PlaylistRelay {
  const LocalHls({this.settings});
  final Library? settings;

  /// Preserve the original line for casting, recording and manual delivery.
  /// Use only known HLS origins with public playback headers.
  Future<LocalPlaylist?> live(String site,Line line) async {
    if (line.lease != null || line.audioOnly || line.label != 'hls') return null;
    final zones = switch (site) {
      'soop' => const ['sooplive.com','sooplive.co.kr','afreecatv.com','afreecatv.co.kr'],
      'twitch' => const ['ttvnw.net','live-video.net','twitch.tv'],
      'youtube' => const ['googlevideo.com','youtube.com'],
      _ => const <String>[],
    };
    bool accepts(Uri uri) => uri.scheme == 'https' && uri.userInfo.isEmpty &&
        uri.port == 443 && !uri.hasFragment && uri.toString().length <= 16384 &&
        zones.any((zone) => uri.host == zone || uri.host.endsWith('.' + zone));
    const allowed = {'user-agent','referer','origin','accept','accept-language'};
    if (!accepts(line.uri) || line.headers.keys.any((k)=>!allowed.contains(k.toLowerCase()))) return null;
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4,0);
      return _LocalHls(server,line.uri,accepts,(_)=>line.headers,settings,ahead:true);
    } on SocketException {
      return null;
    }
  }

  @override
  Future<LocalPlaylist> open(Uri entry, {required bool Function(Uri) accepts,
      required Map<String,String> Function(Uri) headers}) async {
    if (!accepts(entry)) throw const Failure(Problem.malformed,'播放清单不在允许范围内');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _LocalHls(server,entry,accepts,headers,settings);
  }
}

final class _LocalHls implements LocalPlaylist {
  _LocalHls(this._server, this._master, this._accepts, this._headers,this.settings,{bool ahead=false}) {
    if (ahead) _ahead = _LookAhead((uri) => this._fetch(uri));
    _server.idleTimeout = const Duration(seconds:30);
    _server.listen(_serve, onError:(Object _) => unawaited(close()));
  }
  _LookAhead? _ahead;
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

  String _alias(Uri uri,{bool playlist=false}) {
    if (!_accepts(uri) || uri.toString().length > 16384) {
      throw const FormatException('清单资源超出平台范围');
    }
    final digest = sha256.convert(utf8.encode(uri.toString())).toString();
    final suffix = playlist ? '.m3u8' : RegExp(r'\.[a-zA-Z0-9]{1,8}$').firstMatch(uri.path)?[0] ?? '.bin';
    final key = '/$_prefix/$digest$suffix';
    _items.remove(key);
    if (_items.length >= 4096) _items.remove(_items.keys.first);
    _items[key] = uri;
    return _origin + key;
  }

  String _rewrite(Uri base, String raw) {
    if (!raw.trimLeft().startsWith('#EXTM3U')) throw const FormatException('无效清单');
    final attribute = RegExp(r'\bURI="([^"]+)"');
    final eligible = _ahead != null && raw.contains('#EXTINF:') &&
        !RegExp(r'#EXT-X-(?:STREAM-INF|ENDLIST|KEY|I-FRAMES-ONLY|BYTERANGE|PART|SKIP|GAP|DEFINE|PLAYLIST-TYPE|PRELOAD-HINT)').hasMatch(raw);
    final pieces = <Uri>[];
    final output = StringBuffer();
    var variant = false, segment = false;
    var references = 0;
    String rewrite(String reference,{bool list=false}) {
      if (++references > 4096) throw const FormatException('清单条目过多');
      return _alias(base.resolve(reference),playlist:list);
    }
    for (final line in const LineSplitter().convert(raw)) {
      final text = line.trim();
      if (text.isEmpty) continue;
      if (!text.startsWith('#')) {
        output.writeln(rewrite(text,list:variant));
        final uri = base.resolve(text);
        if (output.length > 4194304) throw const FormatException('播放清单过大');
        if (eligible && segment && !variant && !uri.path.toLowerCase().endsWith('.m3u8')) {
          pieces.add(uri);
        }
        variant = false;
        segment = false;
        continue;
      }
      if (text.startsWith('#EXT-X-STREAM-INF:')) variant = true;
      if (text.startsWith('#EXTINF:')) segment = true;
      if (text.startsWith('#EXT-X-DISCONTINUITY')) pieces.clear();
      final playlist = text.startsWith('#EXT-X-MEDIA:') || text.startsWith('#EXT-X-I-FRAME-STREAM-INF:') ||
          text.startsWith('#EXT-X-RENDITION-REPORT:');
      output.writeln(text.replaceAllMapped(attribute,
          (match) => 'URI="' + rewrite(match[1]!,list:playlist) + '"'));
      if (output.length > 4194304) throw const FormatException('播放清单过大');
    }
    if (pieces.length > 1) _ahead?.index(pieces);
    return output.toString();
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
      final playlist = remote == _master || path.toLowerCase().endsWith('.m3u8');
      final range = request.headers.value('range');
      if (_ahead != null && !playlist && request.method == 'GET' &&
          (range == null || range == 'bytes=0-')) {
        final cached = await _ahead!.read(remote);
        if (_closed) return;
        if (cached != null) {
          final length = cached.bytes.length;
          sink.headers.set('Cache-Control','no-store');
          sink.headers.set('Accept-Ranges','bytes');
          if (cached.type != null) sink.headers.set('Content-Type',cached.type!);
          if (range != null) {
            sink.statusCode = HttpStatus.partialContent;
            sink.headers.set('Content-Range','bytes 0-'+(length-1).toString()+'/'+length.toString());
          }
          sink.contentLength = length;
          sink.add(cached.bytes);
          return;
        }
      }
      final result = await _request(remote,range:!playlist && range != null &&
          RegExp(r'^bytes=\d+-\d*$').hasMatch(range) ? range : null);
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
    _ahead?.close();
    _items.clear();
    _client.close(force:true);
    await _server.close(force:true);
  }
}
