import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

class _Retired implements Exception;

final class _Owners {
  new(this.namespace);
  final String namespace;
  final leases = <_Lease>[];
  int active = 0;
  LiveImageRequestHandle acquire({required String url, required String cacheKey}) {
    active++;
    final lease = _Lease(this, '$namespace:$cacheKey');
    leases.add(lease);
    return lease;
  }
}

final class _Lease implements LiveImageRequestHandle {
  new(this.owner, this.cacheKey);
  final _Owners owner;
  @override
  final String cacheKey;
  bool disposed = false;
  @override
  Map<String, String> get headers => {'x-test-owner': owner.namespace};
  @override
  bool canRetry(Object error) => error is _Retired;
  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    owner.active--;
  }
}

final class _Images extends CacheManager {
  new(this.file, String name) : super(Config(name, repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem()));
  final FileInfo file;
  int calls = 0;
  int retired = 0;
  bool unavailable = false;
  final keys = <String?>[];
  final headersSeen = <Map<String, String>?>[];
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    calls++;
    keys.add(key);
    headersSeen.add(headers);
    if (retired > 0) {
      retired--;
      throw _Retired();
    }
    if (unavailable) throw const HttpException('503 synthetic offline');
    yield file;
  }
}

Future<_Images> _images(WidgetTester tester, String name) async {
  final file = (await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff33aa88), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = await MemoryCacheSystem().createFile('$name.png');
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
    picture.dispose();
    return FileInfo(file, FileSource.Cache, DateTime(2100), 'http://images.test/$name');
  }))!;
  final manager = _Images(file, name);
  addTearDown(manager.dispose);
  return manager;
}

Widget _picture(String id) => SizedBox(
  width: 80,
  height: 60,
  child: LiveNetworkImage(
    key: ValueKey(id),
    url: 'http://images.test/shared',
    memCacheWidth: 40,
    placeholder: (_) => const Text('waiting'),
    error: (_) => const Text('failed'),
  ),
);

Widget _host(
  _Owners owners,
  _Images images,
  Widget child, {
  bool factory = true,
  GlobalKey<NavigatorState>? navigator,
}) => LiveUiScope(
  config: LiveUiConfig(
    imageCacheManager: images,
    imageRequestFactory: factory ? owners.acquire : null,
    imageHeaders: (_) => {'referer': 'https://unchanged.test/'},
  ),
  child: MaterialApp(
    navigatorKey: navigator,
    home: Scaffold(body: child),
  ),
);

Future<void> _decode(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump();
}

void main() {
  testWidgets('inactive neighbor has no request; loaded frame is retained during a transition and resumes', (
    tester,
  ) async {
    final owners = _Owners('retained-frame');
    final images = await _images(tester, 'retained-frame');
    Widget page(bool active) => _host(owners, images, LiveImageRequestScope(active: active, child: _picture('one')));
    await tester.pumpWidget(page(false));
    expect(owners.active, 0);
    expect(images.calls, 0);
    expect(find.text('waiting'), findsOneWidget);
    await tester.pumpWidget(page(true));
    await _decode(tester);
    expect(owners.active, 1);
    expect(images.calls, 1);
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(raw.image, isNotNull);
    final image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.cacheKey, startsWith('retained-frame:'));
    expect(image.memCacheWidth, 40);
    expect(image.fadeInDuration, Duration.zero);
    expect(image.useOldImageOnUrlChange, isTrue);
    expect(image.httpHeaders, containsPair('referer', 'https://unchanged.test/'));
    final key = image.cacheKey;
    await tester.pumpWidget(page(false));
    expect(owners.active, 0);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, raw.image);
    expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).cacheKey, key);
    expect(images.calls, 1, reason: 'inactive must not create an unowned replacement');
    await tester.pumpWidget(page(true));
    await _decode(tester);
    expect(owners.active, 1);
    expect(images.calls, 1, reason: 'decoded memory image remains reusable');
    await tester.pumpWidget(const SizedBox.shrink());
    expect(owners.active, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nested inactive scope wins and one unrelated visible owner survives', (tester) async {
    final owners = _Owners('shared-owner');
    final images = await _images(tester, 'shared-owner');
    Widget page(bool active) => _host(
      owners,
      images,
      Row(
        children: [
          LiveImageRequestScope(
            active: active,
            child: LiveImageRequestScope(active: true, child: _picture('tab')),
          ),
          _picture('static'),
        ],
      ),
    );
    await tester.pumpWidget(page(true));
    await _decode(tester);
    expect(owners.active, 2);
    await tester.pumpWidget(page(false));
    expect(owners.active, 1);
    expect(images.calls, 1);
    expect(tester.widget<RawImage>(find.byType(RawImage).last).image, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(owners.active, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a covered route relinquishes owners and returning reacquires without new HTTP', (tester) async {
    final owners = _Owners('route-owner');
    final images = await _images(tester, 'route-owner');
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_host(owners, images, _picture('route'), navigator: navigator));
    await _decode(tester);
    expect(owners.active, 1);
    final pushed = navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('cover'))),
    );
    await tester.pumpAndSettle();
    expect(owners.active, 0);
    navigator.currentState!.pop();
    await pushed;
    await tester.pumpAndSettle();
    expect(owners.active, 1);
    expect(images.calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(owners.active, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only terminal retired errors retry once; offline errors remain ordinary failures', (tester) async {
    final owners = _Owners('retired-error');
    final images = await _images(tester, 'retired-error')
      ..retired = 2;
    await tester.pumpWidget(_host(owners, images, _picture('retired')));
    await _decode(tester);
    await tester.pump(const Duration(seconds: 1));
    await _decode(tester);
    await tester.pump(const Duration(seconds: 4));
    await _decode(tester);
    expect(images.calls, 2);
    expect(find.text('failed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(owners.active, 0);
    final offlineOwners = _Owners('offline-error');
    final offline = await _images(tester, 'offline-error')
      ..unavailable = true;
    await tester.pumpWidget(_host(offlineOwners, offline, _picture('offline')));
    await _decode(tester);
    await tester.pump(const Duration(seconds: 4));
    expect(offline.calls, 1);
    expect(find.text('failed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(offlineOwners.active, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a factory the legacy image path ignores the new activity scope', (tester) async {
    final owners = _Owners('legacy-path');
    final images = await _images(tester, 'legacy-path');
    await tester.pumpWidget(
      _host(owners, images, LiveImageRequestScope(active: false, child: _picture('legacy')), factory: false),
    );
    await _decode(tester);
    expect(owners.leases, isEmpty);
    expect(images.calls, 1);
    expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).cacheKey, 'http://images.test/shared');
    expect(tester.takeException(), isNull);
  });
}
