import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_sync_isolation.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Lightweight HTTP response returned by [TranslationHttpClient].
final class TranslationHttpResponse {
  /// Creates an HTTP response snapshot.
  const new({required this.statusCode, required this.body, this.headers = const {}, this.latencyMs = 0});

  /// HTTP response status code.
  final int statusCode;

  /// Decoded UTF-8 response body.
  final String body;

  /// Lowercased flattened response headers.
  final Map<String, String> headers;

  /// Measured request round-trip latency in milliseconds.
  final int latencyMs;

  /// Whether [statusCode] is in `200..299`.
  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// Single Server-Sent Events (SSE) payload yielded by [StreamingTranslationHttpClient].
final class TranslationSseEvent {
  /// Creates an SSE event snapshot.
  const new({required this.data, this.event = '', this.elapsedMs = 0});

  /// Raw UTF-8 payload following `data:`.
  final String data;

  /// Optional SSE event type following `event:`.
  final String event;

  /// Elapsed milliseconds since request dispatch.
  final int elapsedMs;
}

/// Injectable HTTP transport abstraction for all translation providers.
abstract interface class TranslationHttpClient {
  /// Issues an HTTP GET request.
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  });

  /// Issues an HTTP POST request with JSON [body].
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  });

  /// Issues an HTTP POST `multipart/form-data` request (used for Whisper audio chunks).
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required String contentType,
    required Uint8List fileBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  });
}

/// Extended [TranslationHttpClient] supporting zero-latency SSE token streaming
/// and persistent TCP/TLS connection prewarming.
abstract interface class StreamingTranslationHttpClient implements TranslationHttpClient {
  /// Issues an HTTP POST JSON request expecting `text/event-stream` (`data: ...`) lines.
  Stream<TranslationSseEvent> postJsonSse(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  });

  /// Pre-warms DNS/TCP/TLS connection pool to [uri] so the first live caption skips handshake cost.
  Future<void> warmUp(Uri uri, {Map<String, String> headers = const {}, Duration timeout = const Duration(seconds: 6)});
}

/// Awaitable, bounded WebSocket duplex providing real downstream backpressure.
abstract interface class BackpressureDuplex implements TranslationTextDuplex {
  /// Writes binary bytes asynchronously under bounded send buffer backpressure.
  Future<void> writeAsync(List<int> data);

  /// Writes UTF-8 text asynchronously under bounded send buffer backpressure.
  Future<void> sendTextAsync(String text);
}

/// Serializes and bounds outgoing `dart:io` [WebSocket] writes via `addStream`.
final class BoundedWebSocketWriter {
  /// Creates a bounded WebSocket writer wrapping [_ws].
  new(this._ws, {this.maxPendingBytes = 256 * 1024, this.writeTimeout = const Duration(seconds: 10), this.isCancelled});

  final WebSocket _ws;

  /// Maximum queued write buffer bytes before raising overloaded error.
  final int maxPendingBytes;

  /// Per-frame socket write timeout.
  final Duration writeTimeout;

  /// Optional external cancellation predicate checked right before socket write.
  final bool Function()? isCancelled;

  Future<void> _tail = Future<void>.value();
  int _pendingBytes = 0;
  bool _closed = false;

  /// Currently pending buffered bytes awaiting socket flush.
  int get pendingBytes => _pendingBytes;

  bool get _isAborted => _closed || (isCancelled?.call() ?? false);

  /// Serializes and awaits sending [payload] of [byteLength] bytes.
  Future<void> sendPayload(Object payload, int byteLength) {
    if (_isAborted) {
      return Future<void>.error(const TranslationError(TranslationErrorKind.cancelled, 'WebSocket 已关闭或已取消'));
    }
    if (_pendingBytes + byteLength > maxPendingBytes) {
      return Future<void>.error(
        const TranslationError(TranslationErrorKind.overloaded, 'WebSocket 发送缓冲区达到上限，触发背压保护', retryable: true),
      );
    }
    _pendingBytes += byteLength;
    final next = _tail.then((_) async {
      if (_isAborted) {
        _pendingBytes = (_pendingBytes - byteLength).clamp(0, maxPendingBytes);
        throw const TranslationError(TranslationErrorKind.cancelled, 'WebSocket 已关闭或已取消');
      }
      try {
        await _ws.addStream(Stream<Object>.value(payload)).timeout(writeTimeout);
      } finally {
        _pendingBytes = (_pendingBytes - byteLength).clamp(0, maxPendingBytes);
      }
    });
    _tail = next.catchError((Object _) {});
    return next;
  }

  /// Marks this writer closed so queued writes abort without touching the socket.
  void markClosed() {
    _closed = true;
    _pendingBytes = 0;
  }
}

/// Computes normalized lowercase hex SHA-256 fingerprint of a DER X.509 certificate.
String certificateSha256Hex(X509Certificate cert) => sha256.convert(cert.der).toString().toLowerCase();

/// Normalizes a user-configured TLS fingerprint (strips optional `sha256:` prefix & colons).
String normalizeTlsFingerprint(String raw) =>
    raw.trim().toLowerCase().replaceFirst(RegExp('^sha-?256:'), '').replaceAll(':', '').replaceAll(' ', '');

/// Builds an `HttpClient` enforcing optional peer certificate SHA-256 pinning
/// and tuned for persistent low-latency keep-alive pooling.
HttpClient createPinnedHttpClient({String? expectedTlsFingerprint}) {
  final client = HttpClient()
    ..idleTimeout = const Duration(seconds: 60)
    ..maxConnectionsPerHost = 6
    ..connectionTimeout = const Duration(seconds: 6)
    ..autoUncompress = true
    ..findProxy = (uri) => isLoopbackUri(uri) ? 'DIRECT' : HttpClient.findProxyFromEnvironment(uri);
  final expected = expectedTlsFingerprint == null ? '' : normalizeTlsFingerprint(expectedTlsFingerprint);
  if (expected.isNotEmpty) {
    client.badCertificateCallback = (cert, host, port) => certificateSha256Hex(cert) == expected;
  }
  return client;
}

/// Default `dart:io` [HttpClient]-backed implementation with single end-to-end deadline,
/// cooperative cancellation via [TranslationCancelToken], bounded response size,
/// persistent keep-alive pooling, SSE streaming, and TLS pinning.
final class IoTranslationHttpClient implements StreamingTranslationHttpClient {
  /// Creates an IO HTTP client.
  new({HttpClient? client, this.maxResponseBytes = 4 * 1024 * 1024, this.expectedTlsFingerprint})
    : _ownsClient = client == null,
      _client = client ?? createPinnedHttpClient(expectedTlsFingerprint: expectedTlsFingerprint);

  final HttpClient _client;
  final bool _ownsClient;

  /// Maximum allowed response body size in bytes (default 4 MiB).
  final int maxResponseBytes;

  /// Optional peer certificate SHA-256 fingerprint for HTTPS pinning.
  final String? expectedTlsFingerprint;

  /// Closes the owned underlying [HttpClient].
  void close({bool force = false}) {
    if (_ownsClient) _client.close(force: force);
  }

  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) => _execute(
    open: () => _client.getUrl(uri),
    headers: headers,
    timeout: timeout,
    timeoutMessage: '请求超时',
    cancelToken: cancelToken,
  );

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    return _execute(
      open: () => _client.postUrl(uri),
      headers: headers,
      contentType: ContentType.json.value,
      bodyBytes: bytes,
      timeout: timeout,
      timeoutMessage: '翻译请求超时',
      cancelToken: cancelToken,
    );
  }

  @override
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required String contentType,
    required Uint8List fileBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) {
    final boundary = '----PureLiveTranslate${DateTime.now().microsecondsSinceEpoch}';
    final payload = BytesBuilder(copy: false);

    for (final entry in fields.entries) {
      payload.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="${entry.key}"\r\n\r\n'
          '${entry.value}\r\n',
        ),
      );
    }
    payload
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="$fileField"; filename="$filename"\r\n'
          'Content-Type: $contentType\r\n\r\n',
        ),
      )
      ..add(fileBytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    return _execute(
      open: () => _client.postUrl(uri),
      headers: headers,
      contentType: 'multipart/form-data; boundary=$boundary',
      bodyBytes: payload.takeBytes(),
      timeout: timeout,
      timeoutMessage: '语音上传请求超时',
      cancelToken: cancelToken,
    );
  }

  Future<TranslationHttpResponse> _execute({
    required Future<HttpClientRequest> Function() open,
    required Map<String, String> headers,
    required Duration timeout,
    required String timeoutMessage,
    String? contentType,
    Uint8List? bodyBytes,
    TranslationCancelToken? cancelToken,
  }) async {
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
    }

    final sw = Stopwatch()..start();
    HttpClientRequest? req;
    StreamSubscription<List<int>>? respSub;
    Completer<String>? activeBodyDone;
    var timedOut = false;
    var cancelled = false;

    void onCancelled() {
      cancelled = true;
      try {
        req?.abort(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
      } on Object {
        // Ignore abort errors on already-closed requests.
      }
      unawaited(respSub?.cancel().catchError((Object _) {}));
      final bodyDone = activeBodyDone;
      if (bodyDone != null && !bodyDone.isCompleted) {
        bodyDone.completeError(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
      }
    }

    cancelToken?.addListener(onCancelled);

    final timer = Timer(timeout, () {
      timedOut = true;
      try {
        req?.abort(TimeoutException(timeoutMessage, timeout));
      } on Object {
        // Ignore abort errors on already-closed requests.
      }
      unawaited(respSub?.cancel().catchError((Object _) {}));
    });

    Duration remaining() {
      final left = timeout - sw.elapsed;
      return left <= Duration.zero ? const Duration(milliseconds: 1) : left;
    }

    try {
      req = await open().timeout(remaining());
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        req.abort(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      if (timedOut) {
        req.abort(TimeoutException(timeoutMessage, timeout));
        throw TranslationError(TranslationErrorKind.timeout, timeoutMessage, retryable: true);
      }

      headers.forEach(req.headers.set);
      if (contentType != null) req.headers.set(HttpHeaders.contentTypeHeader, contentType);
      if (bodyBytes != null) {
        req
          ..contentLength = bodyBytes.length
          ..add(bodyBytes);
      }

      final resp = await req.close().timeout(remaining());
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }

      final expectedFp = expectedTlsFingerprint == null ? '' : normalizeTlsFingerprint(expectedTlsFingerprint!);
      if (expectedFp.isNotEmpty && resp.certificate != null) {
        final actual = certificateSha256Hex(resp.certificate!);
        if (actual != expectedFp) {
          throw const TranslationError(TranslationErrorKind.authentication, '服务端 TLS 证书指纹校验失败');
        }
      }

      final builder = BytesBuilder(copy: false);
      final bodyDone = Completer<String>();
      activeBodyDone = bodyDone;
      respSub = resp.listen(
        (chunk) {
          if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
            }
            return;
          }
          if (timedOut) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(TranslationError(TranslationErrorKind.timeout, timeoutMessage, retryable: true));
            }
            return;
          }
          if (builder.length + chunk.length > maxResponseBytes) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(const TranslationError(TranslationErrorKind.protocol, '翻译服务端响应体超出安全上限'));
            }
            return;
          }
          builder.add(chunk);
        },
        onError: (Object e) {
          if (!bodyDone.isCompleted) bodyDone.completeError(e);
        },
        onDone: () {
          if (!bodyDone.isCompleted) {
            bodyDone.complete(utf8.decode(builder.takeBytes(), allowMalformed: true));
          }
        },
        cancelOnError: true,
      );

      final text = await bodyDone.future.timeout(remaining());
      sw.stop();
      return TranslationHttpResponse(
        statusCode: resp.statusCode,
        body: text,
        headers: _flattenHeaders(resp.headers),
        latencyMs: sw.elapsedMilliseconds,
      );
    } on TranslationError {
      rethrow;
    } on TimeoutException {
      try {
        req?.abort();
      } on Object {
        // Ignore abort errors.
      }
      throw TranslationError(TranslationErrorKind.timeout, timeoutMessage, retryable: true);
    } on HandshakeException catch (e) {
      throw TranslationError(
        TranslationErrorKind.authentication,
        'TLS 握手失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
      );
    } on SocketException catch (e) {
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      throw TranslationError(
        TranslationErrorKind.network,
        '网络连接失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on HttpException catch (e) {
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      throw TranslationError(
        TranslationErrorKind.network,
        'HTTP 传输异常: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } finally {
      timer.cancel();
      cancelToken?.removeListener(onCancelled);
      unawaited(respSub?.cancel().catchError((Object _) {}));
    }
  }

  @override
  Future<void> warmUp(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 6),
  }) async {
    HttpClientRequest? req;
    try {
      req = await _client.openUrl('HEAD', uri).timeout(timeout)
        ..persistentConnection = true;
      headers.forEach(req.headers.set);
      final resp = await req.close().timeout(timeout);
      await resp.drain<void>().timeout(timeout);
    } on Object {
      try {
        req?.abort();
      } on Object {
        // Warm-up is strictly best-effort and never surfaces transport failures.
      }
    }
  }

  @override
  Stream<TranslationSseEvent> postJsonSse(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async* {
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
    }

    final sw = Stopwatch()..start();
    final bodyBytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    HttpClientRequest? req;
    var timedOut = false;
    var cancelled = false;

    void onCancelled() {
      cancelled = true;
      try {
        req?.abort(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
      } on Object {
        // Ignore abort errors on already-closed requests.
      }
    }

    cancelToken?.addListener(onCancelled);
    final timer = Timer(timeout, () {
      timedOut = true;
      try {
        req?.abort(TimeoutException('流式翻译请求超时', timeout));
      } on Object {
        // Ignore abort errors on already-closed requests.
      }
    });

    Duration remaining() {
      final left = timeout - sw.elapsed;
      return left <= Duration.zero ? const Duration(milliseconds: 1) : left;
    }

    try {
      req = await _client.postUrl(uri).timeout(remaining());
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        req.abort(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      if (timedOut) {
        req.abort(TimeoutException('流式翻译请求超时', timeout));
        throw const TranslationError(TranslationErrorKind.timeout, '流式翻译请求超时', retryable: true);
      }

      req
        ..persistentConnection = true
        ..headers.set(HttpHeaders.contentTypeHeader, ContentType.json.value)
        ..headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      headers.forEach(req.headers.set);
      req
        ..headers.set(HttpHeaders.contentTypeHeader, ContentType.json.value)
        ..headers.set(HttpHeaders.acceptHeader, 'text/event-stream')
        ..contentLength = bodyBytes.length
        ..add(bodyBytes);

      final resp = await req.close().timeout(remaining());
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }

      final expectedFp = expectedTlsFingerprint == null ? '' : normalizeTlsFingerprint(expectedTlsFingerprint!);
      if (expectedFp.isNotEmpty && resp.certificate != null) {
        final actual = certificateSha256Hex(resp.certificate!);
        if (actual != expectedFp) {
          throw const TranslationError(TranslationErrorKind.authentication, '服务端 TLS 证书指纹校验失败');
        }
      }

      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final errBytes = BytesBuilder(copy: false);
        await for (final chunk in resp.timeout(remaining())) {
          if (errBytes.length + chunk.length <= maxResponseBytes) errBytes.add(chunk);
        }
        final errResp = TranslationHttpResponse(
          statusCode: resp.statusCode,
          body: utf8.decode(errBytes.takeBytes(), allowMalformed: true),
          headers: _flattenHeaders(resp.headers),
          latencyMs: sw.elapsedMilliseconds,
        );
        throw mapHttpError(errResp);
      }

      var totalBytes = 0;
      var currentEvent = '';
      var lineCarry = '';
      await for (final chunk in resp.timeout(remaining())) {
        if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
          throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
        }
        if (timedOut) {
          throw const TranslationError(TranslationErrorKind.timeout, '流式翻译请求超时', retryable: true);
        }
        totalBytes += chunk.length;
        if (totalBytes > maxResponseBytes) {
          throw const TranslationError(TranslationErrorKind.protocol, '流式翻译响应超出安全上限');
        }
        final combined = lineCarry + utf8.decode(chunk, allowMalformed: true);
        final lines = combined.split('\n');
        lineCarry = lines.removeLast();
        for (final rawLine in lines) {
          final line = rawLine.endsWith('\r') ? rawLine.substring(0, rawLine.length - 1) : rawLine;
          if (line.isEmpty) {
            currentEvent = '';
            continue;
          }
          if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
          } else if (line.startsWith('data:')) {
            final data = line.substring(5).trim();
            if (data.isNotEmpty) {
              yield TranslationSseEvent(data: data, event: currentEvent, elapsedMs: sw.elapsedMilliseconds);
            }
          }
        }
      }

      final trailing = lineCarry.trim();
      if (trailing.startsWith('data:')) {
        final data = trailing.substring(5).trim();
        if (data.isNotEmpty) {
          yield TranslationSseEvent(data: data, event: currentEvent, elapsedMs: sw.elapsedMilliseconds);
        }
      }
    } on TranslationError {
      rethrow;
    } on TimeoutException {
      try {
        req?.abort();
      } on Object {
        // Ignore abort errors.
      }
      throw const TranslationError(TranslationErrorKind.timeout, '流式翻译请求超时', retryable: true);
    } on HandshakeException catch (e) {
      throw TranslationError(
        TranslationErrorKind.authentication,
        'TLS 握手失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
      );
    } on SocketException catch (e) {
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      throw TranslationError(
        TranslationErrorKind.network,
        '网络连接失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on HttpException catch (e) {
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      throw TranslationError(
        TranslationErrorKind.network,
        'HTTP 流式传输异常: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } finally {
      timer.cancel();
      cancelToken?.removeListener(onCancelled);
    }
  }

  static Map<String, String> _flattenHeaders(HttpHeaders headers) {
    final map = <String, String>{};
    headers.forEach((name, values) {
      if (values.isNotEmpty) map[name.toLowerCase()] = values.join(', ');
    });
    return map;
  }
}

/// Maps HTTP error responses into typed [TranslationError] values with redaction before truncation.
TranslationError mapHttpError(TranslationHttpResponse resp) {
  final retryAfterRaw = resp.headers['retry-after'];
  final retrySec = retryAfterRaw == null ? null : int.tryParse(retryAfterRaw.trim());
  final retryAfter = retrySec != null && retrySec > 0 ? Duration(seconds: retrySec) : null;

  final redactedFull = TranslationSyncIsolation.redactDiagnostic(resp.body);
  final snippet = redactedFull.length > 240 ? '${redactedFull.substring(0, 240)}…' : redactedFull;

  return switch (resp.statusCode) {
    401 => TranslationError(TranslationErrorKind.authentication, '鉴权失败，请检查 API Key 或配对令牌', statusCode: resp.statusCode),
    403 => TranslationError(TranslationErrorKind.permission, '无权访问该模型或接口（或鉴权未通过）', statusCode: resp.statusCode),
    402 || 456 => TranslationError(TranslationErrorKind.quotaExceeded, '账户额度已用尽', statusCode: resp.statusCode),
    429 => TranslationError(
      TranslationErrorKind.rateLimited,
      '请求过于频繁，已触发限流',
      statusCode: resp.statusCode,
      retryAfter: retryAfter,
      retryable: true,
    ),
    408 => TranslationError(TranslationErrorKind.timeout, '服务端响应超时', statusCode: resp.statusCode, retryable: true),
    >= 500 && < 600 => TranslationError(
      TranslationErrorKind.overloaded,
      '翻译服务暂时过载 (${resp.statusCode})',
      statusCode: resp.statusCode,
      retryable: true,
    ),
    _ => TranslationError(
      TranslationErrorKind.protocol,
      '服务返回异常 (${resp.statusCode}): $snippet',
      statusCode: resp.statusCode,
    ),
  };
}

/// Safely extracts an integer from untrusted JSON.
int? safeJsonInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  return null;
}

/// Safely extracts a finite double from untrusted JSON.
double? safeJsonDouble(Object? raw) => raw is num && raw.isFinite ? raw.toDouble() : null;

/// Safely extracts a string from untrusted JSON.
String? safeJsonString(Object? raw) => raw is String ? raw : null;

/// Encodes raw PCM16LE bytes into a RIFF/WAVE container for Whisper chunk uploads.
Uint8List encodePcm16LeToWav(Uint8List pcmBytes, {required int sampleRate, required int channels}) {
  const bitsPerSample = 16;
  final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
  final blockAlign = channels * (bitsPerSample ~/ 8);
  final dataSize = pcmBytes.length;
  final totalSize = 44 + dataSize;
  final out = Uint8List(totalSize);
  final view = ByteData.sublistView(out);

  out
    ..setRange(0, 4, const [0x52, 0x49, 0x46, 0x46])
    ..setRange(8, 12, const [0x57, 0x41, 0x56, 0x45])
    ..setRange(12, 16, const [0x66, 0x6D, 0x74, 0x20])
    ..setRange(36, 40, const [0x64, 0x61, 0x74, 0x61])
    ..setRange(44, totalSize, pcmBytes);
  view
    ..setUint32(4, 36 + dataSize, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, byteRate, Endian.little)
    ..setUint16(32, blockAlign, Endian.little)
    ..setUint16(34, bitsPerSample, Endian.little)
    ..setUint32(40, dataSize, Endian.little);
  return out;
}

/// Joins [baseUri] cleanly with a relative API path such as `/chat/completions`.
Uri joinApiPath(Uri baseUri, String relativePath) {
  final basePath = baseUri.path.endsWith('/') ? baseUri.path.substring(0, baseUri.path.length - 1) : baseUri.path;
  final cleanRel = relativePath.startsWith('/') ? relativePath : '/$relativePath';
  return baseUri.replace(path: '$basePath$cleanRel');
}

/// Returns `true` if [uri] targets local loopback (`127.0.0.1`, `localhost`, `::1`).
bool isLoopbackUri(Uri uri) {
  final h = uri.host.toLowerCase();
  return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h.startsWith('127.');
}
