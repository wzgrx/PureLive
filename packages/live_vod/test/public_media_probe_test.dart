import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/public_media_probe.dart';
import 'package:test/test.dart';

final class _Http implements LiveHttp {
  new(this.reply);
  final Future<LiveStreamedResponse> Function(LiveRequest) reply;
  final requests = <LiveRequest>[];
  @override
  Future<LiveStreamedResponse> open(LiveRequest request) {
    requests.add(request);
    return reply(request);
  }

  @override
  Future<LiveResponse> send(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

final Uri _url = Uri.parse('https://r1.googlevideo.com/videoplayback?sig=synthetic-private-value');
bool _allowed(Uri uri) => uri.scheme == 'https' && uri.host.endsWith('.googlevideo.com');
List<int> get _mp4 => [0, 0, 0, 24, 102, 116, 121, 112, 109, 112, 52, 50, ...List.filled(1012, 0)];
Future<({Uri url, Map<String, String> headers})> _probe(_Http http, {CancelToken? cancel}) => probePublicMp4(
  http,
  site: 'youtube',
  url: _url,
  allowed: _allowed,
  headers: (_) => const {'user-agent': 'fixture'},
  cancel: cancel,
);
void main() {
  test('Range body is cancelled after the bounded header and not retained in playback headers', () async {
    var cancelled = false;
    late StreamController<List<int>> body;
    body = StreamController(
      onListen: () => body.add(_mp4),
      onCancel: () {
        cancelled = true;
      },
    );
    final http = _Http((r) async => LiveStreamedResponse(status: 206, url: r.url, body: body.stream));
    final value = await _probe(http);
    await body.close();
    expect(cancelled, isTrue);
    expect(http.requests.single.headers['range'], 'bytes=0-1023');
    expect(value.url, _url);
    expect(value.headers, {'user-agent': 'fixture'});
  });
  test('HTML, empty and truncated bodies never become a playable quality', () async {
    for (final bytes in [
      <int>[],
      '<html>login wall</html>'.codeUnits,
      <int>[0, 0, 0, 24, 102, 116],
    ]) {
      final http = _Http((r) async => LiveStreamedResponse(status: 200, url: r.url, body: Stream.value(bytes)));
      await expectLater(_probe(http), throwsA(isA<StreamUnavailable>()));
    }
  });
  test('official redirects retain the selected Range request without rewriting signed queries', () async {
    var calls = 0;
    final target = Uri.parse('https://r2.googlevideo.com/videoplayback?sig=synthetic%2Bvalue');
    final http = _Http((r) async {
      calls++;
      if (calls == 1) {
        return LiveStreamedResponse(
          status: 302,
          url: r.url,
          headers: {
            'location': [target.toString()],
          },
          body: const Stream.empty(),
        );
      }
      return LiveStreamedResponse(status: 206, url: r.url, body: Stream.value(_mp4));
    });
    final value = await _probe(http);
    expect(value.url, target);
    expect(http.requests, hasLength(2));
    expect(http.requests.last.url.toString(), target.toString());
    expect(http.requests.last.headers['range'], 'bytes=0-1023');
  });
  test('foreign redirects are rejected before a credential header can be sent', () async {
    final http = _Http(
      (r) async => LiveStreamedResponse(
        status: 302,
        url: r.url,
        headers: const {
          'location': ['https://evil.example/collect'],
        },
        body: const Stream.empty(),
      ),
    );
    await expectLater(_probe(http), throwsA(isA<StreamUnavailable>()));
    expect(http.requests, hasLength(1));
  });
  test('a malformed redirect never exposes its signed input in an exception', () async {
    final http = _Http(
      (r) async => LiveStreamedResponse(
        status: 302,
        url: r.url,
        headers: const {
          'location': ['https://[synthetic-private-value'],
        },
        body: const Stream.empty(),
      ),
    );
    try {
      await _probe(http);
      fail('expected a safe redirect failure');
    } on StreamUnavailable catch (error) {
      expect(error.toString(), isNot(contains('synthetic-private-value')));
    }
  });
  test('cancellation interrupts a pending first chunk and releases its subscription', () async {
    var cancelled = false;
    final started = Completer<void>();
    late StreamController<List<int>> body;
    body = StreamController(
      onListen: started.complete,
      onCancel: () {
        cancelled = true;
      },
    );
    final http = _Http((r) async => LiveStreamedResponse(status: 206, url: r.url, body: body.stream));
    final cancel = CancelToken();
    final pending = _probe(http, cancel: cancel);
    await started.future;
    cancel.cancel();
    await expectLater(
      pending,
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
    await body.close();
    expect(cancelled, isTrue);
  });
  test('network body errors redact signed input values', () async {
    final http = _Http(
      (r) async =>
          LiveStreamedResponse(status: 206, url: r.url, body: Stream.error(StateError('synthetic-private-value'))),
    );
    try {
      await _probe(http);
      fail('expected a safe failure');
    } on StreamUnavailable catch (error) {
      expect(error.toString(), isNot(contains('synthetic-private-value')));
    }
  });
}
