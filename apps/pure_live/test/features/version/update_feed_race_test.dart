// Real source races use injected synthetic alternatives; production defaults
// never need third-party endpoints to exercise validation and cancellation.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/shared/version/update_feed.dart';

final class _Http implements LiveHttp {
  new(this.respond);

  final Future<Object?> Function(LiveRequest request) respond;
  final List<LiveRequest> requests = [];

  @override
  Future<LiveResponse> send(LiveRequest request) async {
    requests.add(request);
    final value = await respond(request);
    return LiveResponse(status: value == null ? 404 : 200, bytes: utf8.encode(jsonEncode(value)), url: request.url);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();

  @override
  void close() {}
}

bool _origin(LiveRequest request) => request.url.host == 'raw.githubusercontent.com';
bool _mirror(LiveRequest request) => request.url.host == 'metadata-alt.invalid';
bool _mirror2(LiveRequest request) => request.url.host == 'metadata-alt-2.invalid';
List<Uri> _raceSources(String path) => [updateRepository.raw(path), Uri.https('metadata-alt.invalid', path)];
List<Uri> _mirrorOnlySources(String path) => [
  Uri.https('metadata-alt.invalid', path),
  Uri.https('metadata-alt-2.invalid', path),
];
Map<String, Object?> _version(String version, [int build = 7000]) => {'version': version, 'build_number': build};

void main() {
  test(
    'issue362: startup checks race disjoint CDN mirrors by default and restrict to official origin when enabled',
    () async {
      final mirroredHttp = _Http(
        (request) async => request.url.path.endsWith('releases.json') ? [] : _version('9.0.0'),
      );
      await UpdateFeed(mirroredHttp, githubOrigin: false).check();
      final hosts = mirroredHttp.requests.map((request) => request.url.host).toSet();
      expect(mirroredHttp.requests.length, greaterThan(2));
      expect(hosts, contains('raw.githubusercontent.com'));
      expect(hosts.any((host) => host.endsWith('jsdelivr.net')), isTrue);
      expect(hosts.any((host) => host.contains('gh-proxy')), isFalse);
      expect(
        mirroredHttp.requests.every((request) => request.url.scheme == 'https' && request.url.userInfo.isEmpty),
        isTrue,
      );
      expect(mirroredHttp.requests.every((request) => request.cancel!.isCancelled), isTrue);

      final originHttp = _Http((request) async => request.url.path.endsWith('releases.json') ? [] : _version('9.0.0'));
      await UpdateFeed(originHttp, githubOrigin: true).check();
      expect(originHttp.requests.map((request) => request.url.path).toSet(), {
        '/wzgrx/PureLive/master/assets/version.json',
        '/wzgrx/PureLive/master/assets/releases.json',
      });
      expect(originHttp.requests, hasLength(2));
      expect(
        originHttp.requests.every(
          (request) =>
              request.url.scheme == 'https' &&
              request.url.host == 'raw.githubusercontent.com' &&
              request.url.userInfo.isEmpty,
        ),
        isTrue,
      );
      expect(originHttp.requests.every((request) => request.cancel!.isCancelled), isTrue);
    },
  );

  test('official GitHub origin takes authoritative precedence over a mirror claiming a higher version', () async {
    final origin = Completer<Object?>();
    final http = _Http((request) async {
      if (_origin(request)) return await origin.future;
      if (_mirror(request)) return _version('99.0.0', 99999);
      return null;
    });
    final pending = UpdateFeed(http, githubOrigin: false, sourceUrls: _raceSources).latest();
    await pumpEventQueue();
    origin.complete(_version('9.0.0'));
    final result = await pending;
    expect(result?.version, '9.0.0');
    expect(result?.buildNumber, 7000);
    expect(http.requests.every((request) => request.cancel!.isCancelled), isTrue);
  });

  test('Y02.2: among fallback mirrors a fast stale version does not cancel the slower newer mirror', () async {
    final slower = Completer<Object?>();
    final http = _Http((request) async {
      if (_mirror(request)) return _version('9.0.0');
      if (_mirror2(request)) return await slower.future;
      return null;
    });
    final pending = UpdateFeed(http, githubOrigin: false, sourceUrls: _mirrorOnlySources).latest();
    await pumpEventQueue();
    slower.complete(_version('9.1.0'));
    expect((await pending)?.version, '9.1.0');
    expect(http.requests.every((request) => request.cancel!.isCancelled), isTrue);
  });

  test('Y02.2: a fast malformed identity does not defeat a valid JSON source', () async {
    final slower = Completer<Object?>();
    final http = _Http((request) async {
      if (_origin(request)) return {'version': '9.0.0'};
      if (_mirror(request)) return await slower.future;
      return null;
    });
    final pending = UpdateFeed(http, githubOrigin: false, sourceUrls: _raceSources).latest();
    // Attach before completing the source: baseline throws on the first map.
    final result = pending.then<Object?>((value) => value, onError: (Object error) => error);
    await pumpEventQueue();
    slower.complete(_version('9.0.0'));
    expect(await result, isA<UpdateInfo>().having((info) => info.version, 'version', '9.0.0'));
  });

  test('Y02.2: same version among fallback mirrors selects the higher build, regardless of response order', () async {
    for (final higherFirst in [false, true]) {
      final slower = Completer<Object?>();
      final http = _Http((request) async {
        if (_mirror(request)) return _version('9.0.0', higherFirst ? 7001 : 7000);
        if (_mirror2(request)) return await slower.future;
        return null;
      });
      final pending = UpdateFeed(http, githubOrigin: false, sourceUrls: _mirrorOnlySources).latest();
      await pumpEventQueue();
      slower.complete(_version('9.0.0', higherFirst ? 7000 : 7001));
      expect((await pending)?.buildNumber, 7001);
    }
  });

  test('a higher version with a lower installer build cannot hide a valid upgrade source', () async {
    final http = _Http((request) async {
      if (_origin(request)) return _version('99.0.0', 1);
      if (_mirror(request)) return _version('9.0.0');
      return null;
    });
    expect((await UpdateFeed(http, githubOrigin: false, sourceUrls: _raceSources).latest())?.version, '9.0.0');
  });

  test('origin-only checks never ask mirrors and reject malformed version numbers', () async {
    final http = _Http((_) async => _version('not-a-version'));
    expect(await UpdateFeed(http, githubOrigin: true).latest(), isNull);
    expect(http.requests, hasLength(1));
    expect(http.requests.single.url.host, 'raw.githubusercontent.com');
  });

  testWidgets('the selection deadline returns the best answer and cancels a hanging source', (tester) async {
    final http = _Http((request) async {
      if (_origin(request)) return _version('9.0.0');
      await request.cancel!.whenCancelled;
      return _version('99.0.0');
    });
    final pending = UpdateFeed(
      http,
      githubOrigin: false,
      sourceUrls: _raceSources,
    ).latest(timeout: const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect((await pending)?.version, '9.0.0');
    expect(http.requests.every((request) => request.cancel!.isCancelled), isTrue);
  });

  testWidgets(
    'issue362: blackholed GitHub origin yields verified CDN mirror after originGrace instead of full timeout',
    (tester) async {
      final http = _Http((request) async {
        if (_origin(request)) {
          await request.cancel!.whenCancelled;
          return null;
        }
        if (_mirror(request)) return _version('5.8.0', 5800);
        return null;
      });
      final pending = UpdateFeed(http, githubOrigin: false, sourceUrls: _raceSources).latest();
      var resolved = false;
      UpdateInfo? result;
      unawaited(
        pending.then((value) {
          resolved = true;
          result = value;
        }),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(resolved, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(resolved, isTrue);
      expect(result?.version, '5.8.0');
      expect(http.requests.every((request) => request.cancel!.isCancelled), isTrue);
    },
  );

  testWidgets('issue362: fast-failing GitHub origin plus one hanging CDN mirror still completes after originGrace', (
    tester,
  ) async {
    List<Uri> mixedSources(String path) => [
      updateRepository.raw(path),
      Uri.https('metadata-alt.invalid', path),
      Uri.https('metadata-alt-2.invalid', path),
    ];
    final http = _Http((request) async {
      if (_origin(request)) return null; // Fast 404 / failure from GitHub.
      if (_mirror(request)) return _version('5.8.0', 5800);
      if (_mirror2(request)) {
        await request.cancel!.whenCancelled;
        return null;
      }
      return null;
    });
    final pending = UpdateFeed(http, githubOrigin: false, sourceUrls: mixedSources).latest();
    var resolved = false;
    UpdateInfo? result;
    unawaited(
      pending.then((value) {
        resolved = true;
        result = value;
      }),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(resolved, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(resolved, isTrue);
    expect(result?.version, '5.8.0');
    expect(http.requests.every((request) => request.cancel!.isCancelled), isTrue);
  });
}
