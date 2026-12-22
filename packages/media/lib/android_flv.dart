import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';

import 'audio_pipeline.dart';

/// One private, single-reader FLV pipe. mpv owns backpressure. The AAC
/// observer never requests a second copy or writes a recording to disk.
final class AndroidFlvPipe implements LocalPlaylist {
  AndroidFlvPipe._(this._server, this._source, this._position) {
    final random = Random.secure();
    final key = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    entry = Uri.http('127.0.0.1:${_server.port}', '/$key.flv');
    _server.listen(_serve, onError: (Object _) => unawaited(close()));
  }

  static bool accepts(Uri uri) =>
      uri.scheme == 'https' && uri.port == 443 && uri.userInfo.isEmpty &&
      !uri.hasFragment && uri.host.endsWith('.yximgs.com');

  static Future<AndroidFlvPipe> bind(Line line, Duration Function() position) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return AndroidFlvPipe._(server, line, position);
  }

  final HttpServer _server;
  final Line _source;
  final Duration Function() _position;
  final _client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 10)
    ..autoUncompress = false;
  @override
  late final Uri entry;
  final _tap = FlvAudioTagTap(maxQueueDurationUs: 12000000, maxQueueBytes: 512 * 1024);
  bool _opened = false, _closed = false;
  int? _token, _origin;
  TimedAudioFrame? _next;
  int _probeBytes = 0;

  Future<void> _serve(HttpRequest request) async {
    final out = request.response;
    try {
      if (_closed || _opened || request.method != 'GET' ||
          request.uri.path != entry.path || request.uri.hasQuery ||
          request.headers.value(HttpHeaders.hostHeader) != entry.authority) {
        out.statusCode = HttpStatus.notFound;
        return;
      }
      _opened = true;
      final upstream = await _client.getUrl(_source.uri);
      upstream.followRedirects = false;
      _source.headers.forEach((name, value) => upstream.headers.set(name, value));
      upstream.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final body = await upstream.close().timeout(const Duration(seconds: 15));
      if (body.statusCode != HttpStatus.ok && body.statusCode != HttpStatus.partialContent) {
        out.statusCode = HttpStatus.badGateway;
        return;
      }
      out.headers.set(HttpHeaders.contentTypeHeader, 'video/x-flv');
      out.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      out.bufferOutput = false;
      // Read just the stream config and time origin before a speech lease
      // arrives. Turning captions off stops parsing without closing the pipe.
      if (!_tap.isCapturing) _tap.open(const AudioRequest(epoch: TranslationEpoch()));
      await out.addStream(body.timeout(const Duration(seconds: 15)).map((bytes) {
        if (_tap.isCapturing) {
          try {
            _tap.addFlvBytes(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
            if (_origin == null) {
              _next ??= _tap.queue.takeNext();
              _origin = _next?.mediaStartUs.us;
              _probeBytes += bytes.length;
            }
            if (_token == null && (_origin != null || _probeBytes > 1048576)) {
              _tap.stopCapture();
              _next = null;
            }
          } catch (_) {
            _tap.stopCapture();
          }
        }
        return bytes;
      }));
    } catch (_) {
      // Do not include upstream addresses or headers in playback errors.
      try { out.statusCode = HttpStatus.badGateway; } catch (_) {}
    } finally {
      try { await out.close(); } catch (_) {}
    }
  }

  void attach(int token, AudioRequest request) {
    if (_closed) throw StateError('Playback ended');
    _next = null;
    _token = token;
    _tap.open(request);
  }

  void detach(int token) {
    if (_token != token) return;
    _token = null;
    _next = null;
    _tap.stopCapture();
  }

  bool owns(int token) => !_closed && _token == token;

  Map<String, Object> pull(int token) {
    if (!owns(token)) throw StateError('Audio input expired');
    final packets = <List<Object>>[];
    final asc = _tap.aacSequenceHeader;
    final origin = _origin;
    if (asc == null || origin == null) return {'units': packets};
    final now = _position().inMicroseconds;
    while (packets.length < 8) {
      final next = _next ??= _tap.queue.takeNext();
      if (next == null) break;
      final pts = next.mediaStartUs.us - origin;
      // Allow at most two 40 ms PCM blocks ahead of the playback clock.
      if (pts > now + 80000) break;
      _next = null;
      if (pts < 0 || pts < now - 900000 || next.format.encoding != AudioEncoding.aac ||
          next.data.length > 16384) continue;
      packets.add([pts, next.data]);
    }
    return {'units': packets, 'asc': asc, 'channels': _tap.channels, 'hz': _tap.sampleRate};
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _token = null;
    _next = null;
    _client.close(force: true);
    await _server.close(force: true);
    await _tap.close();
  }
}
