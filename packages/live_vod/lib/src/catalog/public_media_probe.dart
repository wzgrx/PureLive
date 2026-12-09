import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';

/// Reads at most the first KiB of a selected public MP4, then cancels the body.
/// Signed URLs are kept in memory and errors contain no URL or response text.
Future<({Uri url, Map<String, String> headers})> probePublicMp4(
  LiveHttp http, {
  required String site,
  required Uri url,
  required bool Function(Uri) allowed,
  required Map<String, String> Function(Uri) headers,
  void Function(Uri, Map<String, List<String>>)? received,
  CancelToken? cancel,
}) async {
  var current = url;
  for (var redirects = 0; redirects <= 4; redirects++) {
    if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
    if (!allowed(current)) throw StreamUnavailable(site, 'Selected media origin unavailable');
    LiveStreamedResponse response;
    try {
      response = await http.open(
        LiveRequest(
          site: site,
          url: current,
          headers: {...headers(current), 'range': 'bytes=0-1023'},
          followRedirects: false,
          timeout: const Duration(seconds: 15),
          cancel: cancel,
        ),
      );
    } on TransportFailure catch (error) {
      throw TransportFailure(site, error.reason, 'Selected media connection failed');
    } on Object {
      throw NetworkFailure(site, 'Selected media connection failed');
    }
    if (!allowed(response.url)) {
      await _discard(response, site);
      throw StreamUnavailable(site, 'Selected media origin changed');
    }
    try {
      received?.call(current, response.headers);
    } on Object {
      await _discard(response, site);
      rethrow;
    }
    if (const {301, 302, 303, 307, 308}.contains(response.status)) {
      final location = response.header('location');
      await _discard(response, site);
      if (location == null || redirects == 4) throw StreamUnavailable(site, 'Selected media redirect unavailable');
      try {
        current = current.resolve(location);
      } on FormatException {
        throw StreamUnavailable(site, 'Selected media redirect shape changed');
      }
      continue;
    }
    if (response.status != 200 && response.status != 206) {
      await _discard(response, site);
      if (const {401, 403, 412, 429}.contains(response.status)) {
        throw RiskControl(site, detail: 'Selected public media refused');
      }
      throw StreamUnavailable(site, 'Selected public media HTTP ${response.status}');
    }
    final bytes = <int>[];
    final iterator = StreamIterator(response.body);
    final watch = Stopwatch()..start();
    try {
      while (bytes.length < 1024) {
        if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
        final remaining = const Duration(seconds: 15) - watch.elapsed;
        if (remaining <= Duration.zero) throw TimeoutException('Selected media deadline');
        final more = await Future.any([
          iterator.moveNext(),
          if (cancel != null)
            cancel.whenCancelled.then<bool>((_) => throw TransportFailure(site, TransportReason.cancelled)),
        ]).timeout(remaining);
        if (!more) break;
        bytes.addAll(iterator.current.take(1024 - bytes.length));
      }
    } on TransportFailure catch (error) {
      throw TransportFailure(site, error.reason, 'Selected media read failed');
    } on TimeoutException {
      throw TransportFailure(site, TransportReason.timeout, 'Selected media read timed out');
    } on Object {
      throw StreamUnavailable(site, 'Selected media read failed');
    } finally {
      watch.stop();
      try {
        await iterator.cancel();
      } on Object {
        throw TransportFailure(site, TransportReason.protocol, 'Selected media cleanup failed');
      }
    }
    if (bytes.length < 12 || String.fromCharCodes(bytes.sublist(4, 8)) != 'ftyp') {
      throw StreamUnavailable(site, 'Selected public media is not an MP4');
    }
    return (url: current, headers: Map<String, String>.unmodifiable(headers(current)));
  }
  throw StreamUnavailable(site, 'Selected public media redirect limit');
}

Future<void> _discard(LiveStreamedResponse response, String site) async {
  try {
    await response.discard();
  } on Object {
    throw TransportFailure(site, TransportReason.protocol, 'Selected media cleanup failed');
  }
}
