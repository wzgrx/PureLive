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

  static Future<AndroidFlvPipe> bind(Line line, Duration Function() position,
      {ProxyEndpoint? proxy}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final pipe = AndroidFlvPipe._(server, line, position);
    // Only the original CDN request may cross the configured video proxy.
    // The one-use loopback address stays between mpv and the local server.
    pipe._client.findProxy = (_) => proxy == null ? 'DIRECT' : 'PROXY ${proxy.authority}';
    return pipe;
  }

  final HttpServer _server;
  final Line _source;
  final Duration Function() _position;
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..autoUncompress = false;
  @override
  late final Uri entry;
  final _tap = FlvAudioTagTap(maxQueueDurationUs: 12000000, maxQueueBytes: 512 * 1024);
  bool _opened = false, _closed = false;
  int? _token, _origin;
  TimedAudioFrame? _next;
  static const _probeLimit = 1 << 20;
  int _probeBytes = 0;
  AudioRequest? _waitingForHeader;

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
      await out.addStream(body.timeout(const Duration(seconds: 15)).map(_observe));
    } catch (_) {
      // Do not include upstream addresses or headers in playback errors.
      try { out.statusCode = HttpStatus.badGateway; } catch (_) {}
    } finally {
      try { await out.close(); } catch (_) {}
    }
  }

  List<int> _observe(List<int> bytes) {
    if (_closed || (_token == null && (_origin != null || _probeBytes >= _probeLimit))) {
      return bytes;
    }
    try {
      final chunk = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
      if (_token == null || _waitingForHeader != null) {
        // FLV usually sends the AAC configuration only once. Preserve it for
        // a later opt-in, without retaining any of the pre-opt-in audio.
        final count = min(chunk.length, _probeLimit - _probeBytes);
        _probeBytes += count;
        _origin = _tap.inspectAacStart(Uint8List.sublistView(chunk, 0, count));
        if (_origin != null || _probeBytes >= _probeLimit) {
          _tap.stopCapture();
          final waiting = _waitingForHeader;
          _waitingForHeader = null;
          if (waiting != null) _tap.open(waiting);
        }
      } else if (_tap.isCapturing) {
        _tap.addFlvBytes(chunk);
        if (_origin == null) {
          _next ??= _tap.queue.takeNext();
          _origin = _next?.mediaStartUs.us;
        }
      }
    } catch (_) {
      // A malformed audio tag must not interrupt video or trigger a retry.
      _probeBytes = _probeLimit;
      _waitingForHeader = null;
      _tap.stopCapture();
    }
    return bytes;
  }

  void attach(int token, AudioRequest request) {
    if (_closed) throw StateError('Playback ended');
    _next = null;
    _token = token;
    // Do not reset an incomplete AudioSpecificConfig or deliver a partial
    // frame that began before the user enabled speech.
    if (_origin == null && _probeBytes > 0 && _probeBytes < _probeLimit) {
      _waitingForHeader = request;
    } else {
      _tap.open(request);
    }
  }

  void detach(int token) {
    if (_token != token) return;
    _token = null;
    _next = null;
    if (_waitingForHeader == null) _tap.stopCapture();
    _waitingForHeader = null;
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
    _waitingForHeader = null;
    _client.close(force: true);
    await _server.close(force: true);
    await _tap.close();
  }
}
