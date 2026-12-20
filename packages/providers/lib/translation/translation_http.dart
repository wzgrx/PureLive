import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

/// Lightweight HTTP response returned by [TranslationHttpClient].
final class TranslationHttpResponse {
  const TranslationHttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const {},
    this.latencyMs = 0,
  });

  final int statusCode;
  final String body;
  final Map<String, String> headers;
  final int latencyMs;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// Injectable HTTP transport abstraction for all translation providers.
abstract interface class TranslationHttpClient {
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  });

  Future<TranslationHttpResponse> postJson(
    Uri uri,
    Json body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  });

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

/// Awaitable, bounded WebSocket duplex providing real downstream backpressure (P0-4).
abstract interface class BackpressureDuplex implements TextDuplex {
  Future<void> writeAsync(List<int> data);
  Future<void> sendTextAsync(String text);
}

/// Serializes and bounds outgoing `dart:io` [WebSocket] writes via `addStream` so
/// stalled sockets propagate real awaitable backpressure instead of buffering unboundedly (P0-4).
final class BoundedWebSocketWriter {
  BoundedWebSocketWriter(
    this._ws, {
    this.maxPendingBytes = 256 * 1024,
    this.writeTimeout = const Duration(seconds: 10),
    this.isCancelled,
  });

  final WebSocket _ws;
  final int maxPendingBytes;
  final Duration writeTimeout;
  final bool Function()? isCancelled;

  Future<void> _tail = Future<void>.value();
  int _pendingBytes = 0;
  bool _closed = false;

  int get pendingBytes => _pendingBytes;

  bool get _isAborted => _closed || (isCancelled?.call() == true);

  Future<void> sendPayload(Object payload, int byteLength) {
    if (_isAborted) {
      return Future<void>.error(
        const TranslationError(
          TranslationErrorKind.cancelled,
          'WebSocket 已关闭或已取消',
        ),
      );
    }
    if (_pendingBytes + byteLength > maxPendingBytes) {
      return Future<void>.error(
        const TranslationError(
          TranslationErrorKind.overloaded,
          'WebSocket 发送缓冲区达到上限，触发背压保护',
          retryable: true,
        ),
      );
    }
    _pendingBytes += byteLength;
    final next = _tail.then((_) async {
      // P0-2: Recheck closed & cancelToken right before writing bytes onto the socket!
      if (_isAborted) {
        _pendingBytes = (_pendingBytes - byteLength).clamp(0, maxPendingBytes);
        throw const TranslationError(
          TranslationErrorKind.cancelled,
          'WebSocket 已关闭或已取消',
        );
      }
      try {
        await _ws
            .addStream(Stream<Object>.value(payload))
            .timeout(writeTimeout);
      } finally {
        _pendingBytes = (_pendingBytes - byteLength).clamp(0, maxPendingBytes);
      }
    });
    _tail = next.catchError((Object _) {});
    return next;
  }

  void markClosed() {
    _closed = true;
    _pendingBytes = 0;
  }
}

/// Computes normalized lowercase hex SHA-256 fingerprint of a DER-encoded X.509 certificate.
String certificateSha256Hex(X509Certificate cert) =>
    sha256.convert(cert.der).toString().toLowerCase();

/// Normalizes a user-configured TLS fingerprint (strips optional `sha256:` prefix & colons).
String normalizeTlsFingerprint(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceFirst(RegExp(r'^sha-?256:'), '')
    .replaceAll(':', '')
    .replaceAll(' ', '');

/// Builds an `HttpClient` enforcing optional peer certificate SHA-256 pinning (P1-55).
HttpClient createPinnedHttpClient({String? expectedTlsFingerprint}) {
  final client = HttpClient();
  final expected = expectedTlsFingerprint == null
      ? ''
      : normalizeTlsFingerprint(expectedTlsFingerprint);
  if (expected.isNotEmpty) {
    client.badCertificateCallback = (cert, host, port) {
      return certificateSha256Hex(cert) == expected;
    };
  }
  return client;
}

/// Default `dart:io` [HttpClient]-backed implementation with:
/// - Single end-to-end deadline (P1-63)
/// - `request.abort()` & response subscription cancellation on timeout (P1-63)
/// - Bounded response body size (`maxResponseBytes`, default 4 MiB, P1-63)
/// - Explicit client ownership & [close] disposal (P1-63)
/// - Optional transport-level peer TLS certificate SHA-256 verification (P1-55)
final class IoTranslationHttpClient implements TranslationHttpClient {
  IoTranslationHttpClient({
    HttpClient? client,
    this.maxResponseBytes = 4 * 1024 * 1024,
    this.expectedTlsFingerprint,
  }) : _ownsClient = client == null,
       _client =
           client ??
           createPinnedHttpClient(
             expectedTlsFingerprint: expectedTlsFingerprint,
           );

  final HttpClient _client;
  final bool _ownsClient;
  final int maxResponseBytes;
  final String? expectedTlsFingerprint;

  void close({bool force = false}) {
    if (_ownsClient) {
      _client.close(force: force);
    }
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
    Json body, {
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
    final boundary =
        '----PureLiveTranslate${DateTime.now().microsecondsSinceEpoch}';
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
    payload.add(
      utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="$fileField"; filename="$filename"\r\n'
        'Content-Type: $contentType\r\n\r\n',
      ),
    );
    payload.add(fileBytes);
    payload.add(utf8.encode('\r\n--$boundary--\r\n'));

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
    String? contentType,
    Uint8List? bodyBytes,
    required Duration timeout,
    required String timeoutMessage,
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
        req?.abort(
          const TranslationError(TranslationErrorKind.cancelled, '请求已取消'),
        );
      } catch (_) {}
      unawaited(respSub?.cancel().catchError((Object _) {}));
      final bodyDone = activeBodyDone;
      if (bodyDone != null && !bodyDone.isCompleted) {
        bodyDone.completeError(
          const TranslationError(TranslationErrorKind.cancelled, '请求已取消'),
        );
      }
    }

    cancelToken?.addListener(onCancelled);

    final timer = Timer(timeout, () {
      timedOut = true;
      try {
        req?.abort(TimeoutException(timeoutMessage, timeout));
      } catch (_) {}
      unawaited(respSub?.cancel().catchError((Object _) {}));
    });

    Duration remaining() {
      final left = timeout - sw.elapsed;
      return left <= Duration.zero ? const Duration(milliseconds: 1) : left;
    }

    try {
      req = await open().timeout(remaining());
      // P0-3: Recheck cancellation immediately after open() BEFORE writing headers or body!
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        req.abort(
          const TranslationError(TranslationErrorKind.cancelled, '请求已取消'),
        );
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      if (timedOut) {
        req.abort(TimeoutException(timeoutMessage, timeout));
        throw TranslationError(
          TranslationErrorKind.timeout,
          timeoutMessage,
          retryable: true,
        );
      }

      // Keep pairing material, authorization headers and speech uploads on
      // the endpoint the user approved. The provider must return its own reply.
      req.followRedirects = false;
      headers.forEach(req.headers.set);
      if (contentType != null) {
        req.headers.set(HttpHeaders.contentTypeHeader, contentType);
      }
      if (bodyBytes != null) {
        req.contentLength = bodyBytes.length;
        req.add(bodyBytes);
      }

      final resp = await req.close().timeout(remaining());
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }

      // P1-55: When a TLS fingerprint is configured on HTTPS, verify the peer cert!
      final expectedFp = expectedTlsFingerprint == null
          ? ''
          : normalizeTlsFingerprint(expectedTlsFingerprint!);
      if (expectedFp.isNotEmpty && resp.certificate != null) {
        final actual = certificateSha256Hex(resp.certificate!);
        if (actual != expectedFp) {
          throw const TranslationError(
            TranslationErrorKind.authentication,
            '服务端 TLS 证书指纹校验失败',
          );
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
              bodyDone.completeError(
                const TranslationError(TranslationErrorKind.cancelled, '请求已取消'),
              );
            }
            return;
          }
          if (timedOut) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(
                TranslationError(
                  TranslationErrorKind.timeout,
                  timeoutMessage,
                  retryable: true,
                ),
              );
            }
            return;
          }
          if (builder.length + chunk.length > maxResponseBytes) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(
                const TranslationError(
                  TranslationErrorKind.protocol,
                  '翻译服务端响应体超出安全上限',
                ),
              );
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
            bodyDone.complete(
              utf8.decode(builder.takeBytes(), allowMalformed: true),
            );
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
      } catch (_) {}
      throw TranslationError(
        TranslationErrorKind.timeout,
        timeoutMessage,
        retryable: true,
      );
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

  static Map<String, String> _flattenHeaders(HttpHeaders headers) {
    final map = <String, String>{};
    headers.forEach((name, values) {
      if (values.isNotEmpty) map[name.toLowerCase()] = values.join(', ');
    });
    return map;
  }
}

/// Read machine-readable fields only. Provider messages may contain
/// arbitrary user text and must not determine the recovery action.
TranslationErrorKind? translationServiceErrorKind(Object? error) {
  if (error is! Map) return null;
  for (final value in [error['code'], error['type']]) {
    if (value is! String) continue;
    final kind = switch (value.trim().toLowerCase()) {
      'invalid_api_key' || 'authentication_error' || 'invalid_authentication' =>
          TranslationErrorKind.authentication,
      'permission_denied' || 'permission_error' => TranslationErrorKind.permission,
      'insufficient_quota' || 'quota_exceeded' || 'billing_hard_limit_reached' =>
          TranslationErrorKind.quotaExceeded,
      'rate_limit_exceeded' || 'rate_limit_error' => TranslationErrorKind.rateLimited,
      'model_not_found' => TranslationErrorKind.modelUnavailable,
      'session_expired' => TranslationErrorKind.sessionExpired,
      _ => null,
    };
    if (kind != null) return kind;
  }
  return null;
}

TranslationError _tooManyRequests(TranslationHttpResponse response, Duration? retryAfter) {
  if (response.body.length <= 65536) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map && translationServiceErrorKind(body['error'] ?? body) ==
          TranslationErrorKind.quotaExceeded) {
        return const TranslationError(TranslationErrorKind.quotaExceeded,
            '账户额度已用尽', statusCode: 429);
      }
    } on FormatException {
      // Plain-text 429 responses retain the normal throttling behavior.
    }
  }
  return TranslationError(TranslationErrorKind.rateLimited, '请求过于频繁，已触发限流',
      statusCode: 429, retryAfter: retryAfter, retryable: true);
}

/// Maps HTTP error responses into typed [TranslationError] values.
/// P1-54: Redacts secrets BEFORE truncating the body so partial tokens are never leaked.
TranslationError mapHttpError(TranslationHttpResponse resp) {
  final retryAfterRaw = resp.headers['retry-after'];
  final retrySec = retryAfterRaw == null
      ? null
      : int.tryParse(retryAfterRaw.trim());
  final retryAfter = retrySec != null && retrySec > 0
      ? Duration(seconds: retrySec)
      : null;

  final redactedFull = TranslationSyncIsolation.redactDiagnostic(resp.body);
  final snippet = redactedFull.length > 240
      ? '${redactedFull.substring(0, 240)}…'
      : redactedFull;

  return switch (resp.statusCode) {
    401 => TranslationError(
      TranslationErrorKind.authentication,
      '鉴权失败，请检查 API Key 或配对令牌',
      statusCode: resp.statusCode,
    ),
    403 => TranslationError(
      TranslationErrorKind.permission,
      '无权访问该模型或接口（或鉴权未通过）',
      statusCode: resp.statusCode,
    ),
    402 || 456 => TranslationError(
      TranslationErrorKind.quotaExceeded,
      '账户额度已用尽',
      statusCode: resp.statusCode,
    ),
    429 => _tooManyRequests(resp, retryAfter),
    408 => TranslationError(
      TranslationErrorKind.timeout,
      '服务端响应超时',
      statusCode: resp.statusCode,
      retryable: true,
    ),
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

/// Safe JSON extraction helpers preventing unchecked `TypeError` casts (P1-62).
int? safeJsonInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  return null;
}

double? safeJsonDouble(Object? raw) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  return null;
}

String? safeJsonString(Object? raw) => raw is String ? raw : null;

/// Encodes raw PCM16LE bytes into a standards-compliant RIFF/WAVE container
/// for Whisper-compatible `/v1/audio/transcriptions` chunked uploads.
Uint8List encodePcm16LeToWav(
  Uint8List pcmBytes, {
  required int sampleRate,
  required int channels,
}) {
  const bitsPerSample = 16;
  final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
  final blockAlign = channels * (bitsPerSample ~/ 8);
  final dataSize = pcmBytes.length;
  final totalSize = 44 + dataSize;
  final out = Uint8List(totalSize);
  final view = ByteData.sublistView(out);

  out.setRange(0, 4, const [0x52, 0x49, 0x46, 0x46]); // RIFF
  view.setUint32(4, 36 + dataSize, Endian.little);
  out.setRange(8, 12, const [0x57, 0x41, 0x56, 0x45]); // WAVE
  out.setRange(12, 16, const [0x66, 0x6D, 0x74, 0x20]); // fmt
  view.setUint32(16, 16, Endian.little);
  view.setUint16(20, 1, Endian.little);
  view.setUint16(22, channels, Endian.little);
  view.setUint32(24, sampleRate, Endian.little);
  view.setUint32(28, byteRate, Endian.little);
  view.setUint16(32, blockAlign, Endian.little);
  view.setUint16(34, bitsPerSample, Endian.little);
  out.setRange(36, 40, const [0x64, 0x61, 0x74, 0x61]); // data
  view.setUint32(40, dataSize, Endian.little);
  out.setRange(44, totalSize, pcmBytes);
  return out;
}

/// Joins [baseUri] cleanly with a relative API path such as `/chat/completions`.
Uri joinApiPath(Uri baseUri, String relativePath) {
  final basePath = baseUri.path.endsWith('/')
      ? baseUri.path.substring(0, baseUri.path.length - 1)
      : baseUri.path;
  final cleanRel = relativePath.startsWith('/')
      ? relativePath
      : '/$relativePath';
  return baseUri.replace(path: '$basePath$cleanRel');
}

/// Returns `true` if [uri] targets local loopback (`127.0.0.1`, `localhost`, `::1`).
bool isLoopbackUri(Uri uri) {
  final h = uri.host.toLowerCase();
  return h == 'localhost' || InternetAddress.tryParse(h)?.isLoopback == true;
}
