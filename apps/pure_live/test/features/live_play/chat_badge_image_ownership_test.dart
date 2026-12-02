import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/image_downloads.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/shared/images.dart';

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

final class _Headers implements HttpHeaders {
  final values = <String, List<String>>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) => values[name.toLowerCase()] = ['$value'];
  @override
  void forEach(void Function(String name, List<String> values) action) => values.forEach(action);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Request implements HttpClientRequest {
  new(this.url);
  final Uri url;
  final response = Completer<HttpClientResponse>();
  bool aborted = false;
  @override
  final headers = _Headers();
  @override
  Future<HttpClientResponse> close() => response.future;
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    aborted = true;
    if (!response.isCompleted) response.completeError(const HttpException('synthetic request cancelled'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Client implements HttpClient {
  new(this.requests);
  final List<_Request> requests;
  final owned = <_Request>[];
  @override
  Duration? connectionTimeout;
  @override
  String Function(Uri url)? findProxy;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final request = _Request(url);
    owned.add(request);
    requests.add(request);
    return request;
  }

  @override
  void close({bool force = false}) {
    if (force) {
      for (final request in owned) {
        request.abort();
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ControlledHttp extends HttpOverrides {
  final requests = <_Request>[];
  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client(requests);
}

Widget _host(Widget child) => MaterialApp(
  home: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600), devicePixelRatio: 2),
    child: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: child),
    ),
  ),
);

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump();
    if (condition()) return;
  }
  fail('controlled image operation did not reach its expected state');
}

Future<void> _withImages(WidgetTester tester, Future<void> Function(_ControlledHttp http) body) async {
  final previous = AppImageCache.manager;
  final epoch = imageCacheEpoch.value;
  final http = _ControlledHttp();
  await HttpOverrides.runWithHttpOverrides(() async {
    final service = IsolateImageFileService(directiveFor: (_) => 'DIRECT');
    AppImageCache.manager = null;
    final manager = AppImageCache.install(
      () => Config(
        'badge-ownership',
        repo: NonStoringObjectProvider(),
        fileSystem: MemoryCacheSystem(),
        fileService: service,
      ),
    );
    try {
      await body(http);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await service.dispose();
      // CacheStore's existing ten-second housekeeping timer is not cancelled
      // by its public dispose. Drive it inside this test's FakeAsync zone
      // after owned requests have settled, before closing the memory store.
      await tester.pump(const Duration(seconds: 10));
      await manager.dispose();
      AppImageCache.manager = previous;
      imageCacheEpoch.value = epoch;
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
    }
  }, http);
}

void main() {
  testWidgets('304: removing ten real ChatBadge widgets frees current managed image admission', (tester) async {
    await _withImages(tester, (http) async {
      await tester.pumpWidget(
        _host(
          Row(
            children: [
              for (var i = 0; i < 10; i++)
                ChatBadge(key: ValueKey('badge-$i'), url: 'https://badge.example.test/$i.png'),
            ],
          ),
        ),
      );
      await _pumpUntil(tester, () => http.requests.length == 10);
      final badges = http.requests.toList();
      final image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage).first);
      expect(image.memCacheHeight, 32, reason: 'height-only decode limit follows logical size and DPR');
      expect(image.cacheManager, same(AppImageCache.manager), reason: 'standalone badge uses the app manager');
      expect(image.cacheKey, startsWith('purelive-image-managed-v1:'));
      await tester.pumpWidget(
        _host(
          LiveUiScope(
            config: LiveUiConfig(
              imageCacheManager: AppImageCache.manager,
              imageRequestFactory: AppImageCache.imageRequestFactory,
              imageHeaders: networkImageHeaders,
              imageCacheEpoch: imageCacheEpoch.value,
            ),
            child: LiveNetworkImage(
              url: 'https://badge.example.test/current.png',
              placeholder: (_) => const SizedBox.shrink(),
              error: (_) => const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await _pumpUntil(tester, () => http.requests.any((request) => request.url.path == '/current.png'));
      expect(badges.every((request) => request.aborted), isTrue);
      expect(http.requests.last.url.path, '/current.png');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('304: one remaining same-URL badge keeps its shared physical request', (tester) async {
    await _withImages(tester, (http) async {
      const first = ChatBadge(key: ValueKey('first'), url: 'https://badge.example.test/shared.png');
      const survivor = ChatBadge(key: ValueKey('survivor'), url: 'https://badge.example.test/shared.png');
      await tester.pumpWidget(_host(const Row(children: [first, survivor])));
      await _pumpUntil(tester, () => http.requests.length == 1);
      final request = http.requests.single;
      await tester.pumpWidget(_host(const Row(children: [survivor])));
      await tester.pump();
      expect(request.aborted, isFalse);
      expect(http.requests, hasLength(1));
      final oldKey = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).cacheKey;
      imageCacheEpoch.value++;
      await _pumpUntil(tester, () => http.requests.length == 2);
      expect(request.aborted, isTrue);
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).cacheKey, isNot(oldKey));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('304: loaded badge retains old fit, height, gap and semantic exclusion', (tester) async {
    await _withImages(tester, (http) async {
      await AppImageCache.manager!.putFile(
        'https://badge.example.test/cached.png',
        base64Decode(_png),
        maxAge: const Duration(hours: 1),
        fileExtension: 'png',
      );
      await tester.pumpWidget(
        _host(const Row(children: [ChatBadge(url: 'https://badge.example.test/cached.png', height: 20)])),
      );
      // Native codec completion is asynchronous; this is not a frame-time test.
      final loaded = find.byWidgetPredicate(
        (widget) => widget is Image && widget.height == 20 && widget.excludeFromSemantics,
      );
      for (var i = 0; i < 3 && loaded.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pump();
      }
      final image = tester.widget<Image>(loaded);
      expect(image.height, 20);
      expect(image.fit, BoxFit.contain);
      expect(image.excludeFromSemantics, isTrue);
      expect(image.gaplessPlayback, isTrue);
      expect((image.image as ResizeImage).height, 40);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Padding && widget.padding == const EdgeInsets.only(right: ChatBadge.gap),
        ),
        findsOneWidget,
      );
      expect(http.requests, isEmpty, reason: 'the local ownership scope must reuse canonical disk bytes');
      expect(tester.takeException(), isNull);
    });
  });
}
