import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

final class _Work {
  int builds = 0;
  int layouts = 0;
  int paints = 0;
  Map<String, int> snapshot() => {'builds': builds, 'layouts': layouts, 'paints': paints};
}

class _Count extends SingleChildRenderObjectWidget {
  const new(this.work, {required super.child});
  final _Work work;
  @override
  RenderObject createRenderObject(BuildContext context) => _CountBox(work);
}

class _CountBox extends RenderProxyBox {
  new(this.work);
  final _Work work;
  @override
  void performLayout() {
    work.layouts++;
    super.performLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    work.paints++;
    super.paint(context, offset);
  }
}

final class _Images extends CacheManager {
  new(this.file)
    : super(Config('issue318-warm-images', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem()));
  final FileInfo file;
  int calls = 0;
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    calls++;
    yield file;
  }
}

final class _Owners {
  int acquired = 0;
  int active = 0;
  LiveImageRequestHandle acquire({required String url, required String cacheKey}) {
    acquired++;
    active++;
    return _Lease(this, cacheKey);
  }
}

final class _Lease implements LiveImageRequestHandle {
  new(this.owner, this.cacheKey);
  final _Owners owner;
  @override
  final String cacheKey;
  bool disposed = false;
  @override
  Map<String, String> get headers => const {};
  @override
  bool canRetry(Object error) => false;
  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    owner.active--;
  }
}

void main() {
  testWidgets('issue318 warm cover/avatar scrolling keeps requests and decoded sizes bounded', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final info = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const ui.Color(0xff33aa88), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(1280, 720);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = await MemoryCacheSystem().createFile('issue318-static.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
      return FileInfo(file, FileSource.Cache, DateTime(2100), 'http://images.test/synthetic');
    }))!;
    final images = _Images(info);
    addTearDown(images.dispose);
    final owners = _Owners();
    final work = _Work();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      LiveUiScope(
        config: LiveUiConfig(imageCacheManager: images, imageRequestFactory: owners.acquire),
        child: MaterialApp(
          home: Scaffold(
            body: GridView.builder(
              controller: scroll,
              itemCount: 500,
              padding: const EdgeInsets.all(6),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                mainAxisExtent: 170,
              ),
              itemBuilder: (context, index) {
                work.builds++;
                return _Count(
                  work,
                  child: LiveRoomCard(
                    key: ValueKey(index),
                    data: RoomCardData(
                      platformId: 'douyu',
                      title: 'Synthetic room $index',
                      anchorName: 'Synthetic anchor $index',
                      coverUrl: 'http://images.test/cover-$index',
                      avatarUrl: 'http://images.test/avatar-$index',
                      isLive: true,
                      audience: const RoomAudience(kind: RoomAudienceKind.popularity, value: '1.2万'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    scroll.jumpTo(30);
    await tester.pump();
    final start = work.snapshot();
    final initialCalls = images.calls;
    final initialAcquired = owners.acquired;
    for (var frame = 0; frame < 60; frame++) {
      scroll.jumpTo(31.0 + frame);
      await tester.pump(const Duration(milliseconds: 16));
    }
    final end = work.snapshot();
    final delta = {for (final key in start.keys) key: end[key]! - start[key]!};
    final decodedWidths =
        tester
            .renderObjectList<RenderImage>(find.byType(RawImage))
            .map((render) => render.image?.width)
            .whereType<int>()
            .toSet()
            .toList()
          ..sort();
    debugPrint(
      'ISSUE318_WARM ${jsonEncode({'delta': delta, 'imageStreamCalls': images.calls, 'newImageStreamCalls': images.calls - initialCalls, 'acquired': owners.acquired, 'newAcquired': owners.acquired - initialAcquired, 'decodedWidths': decodedWidths})}',
    );
    expect(delta['builds'], lessThanOrEqualTo(2));
    expect(delta['layouts'], lessThanOrEqualTo(2));
    expect(delta['paints'], lessThanOrEqualTo(2));
    expect(images.calls, initialCalls);
    expect(owners.acquired, initialAcquired);
    expect(decodedWidths, isNotEmpty);
    expect(decodedWidths.every((width) => width <= 720), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(owners.active, 0);
    tester.binding.imageCache.clear();
    tester.binding.imageCache.clearLiveImages();
  });
  testWidgets('issue318 bounded slow scrolling reuses the existing card render work', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final work = _Work();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GridView.builder(
            controller: scroll,
            itemCount: 500,
            padding: const EdgeInsets.all(6),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              mainAxisExtent: 170,
            ),
            itemBuilder: (context, index) {
              work.builds++;
              return _Count(
                work,
                child: LiveRoomCard(
                  key: ValueKey(index),
                  data: RoomCardData(
                    platformId: 'douyu',
                    title: 'Synthetic room $index',
                    anchorName: 'Synthetic anchor $index',
                    isLive: true,
                    audience: const RoomAudience(kind: RoomAudienceKind.popularity, value: '1.2万'),
                  ),
                  onTap: () {},
                  onLongPress: () {},
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scroll.jumpTo(30);
    await tester.pump();
    final start = work.snapshot();
    for (var frame = 0; frame < 60; frame++) {
      scroll.jumpTo(31.0 + frame);
      await tester.pump(const Duration(milliseconds: 16));
    }
    final end = work.snapshot();
    final delta = {for (final key in start.keys) key: end[key]! - start[key]!};
    // This is a work-count bound, never an Android frame-time claim.
    debugPrint('ISSUE318_COUNTS ${jsonEncode({'start': start, 'end': end, 'delta': delta})}');
    expect(work.builds, lessThan(30), reason: '500 rooms must remain lazy');
    expect(delta['builds'], lessThanOrEqualTo(2));
    expect(delta['layouts'], lessThanOrEqualTo(2));
    expect(delta['paints'], lessThanOrEqualTo(2));
    expect(tester.binding.transientCallbackCount, 0, reason: 'the default none mode owns no running marquee');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('issue318 5-column grid pauses marquees on drag and defers cover loads during fast fling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final info = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const ui.Color(0xff33aa88), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(640, 360);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = await MemoryCacheSystem().createFile('issue318-5col.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
      return FileInfo(file, FileSource.Cache, DateTime(2100), 'http://images.test/5col');
    }))!;
    final images = _Images(info);
    addTearDown(images.dispose);
    final owners = _Owners();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final appearance = RoomCardAppearance.standard.copyWith(textScrollTarget: RoomCardTextScrollTarget.anchorName);

    final focus0 = FocusNode();
    addTearDown(focus0.dispose);

    await tester.pumpWidget(
      LiveUiScope(
        config: LiveUiConfig(imageCacheManager: images, imageRequestFactory: owners.acquire),
        child: MaterialApp(
          home: Scaffold(
            body: GridView.builder(
              controller: scroll,
              itemCount: 300,
              padding: const EdgeInsets.all(6),
              addAutomaticKeepAlives: false,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                mainAxisExtent: LiveRoomCardMetrics.extent(itemWidth: 234, dense: true, appearance: appearance),
              ),
              itemBuilder: (context, index) => LiveRoomCard(
                key: ValueKey(index),
                focusNode: index == 0 ? focus0 : null,
                onTap: index == 0 ? () {} : null,
                appearance: appearance,
                data: RoomCardData(
                  platformId: 'douyu',
                  title: 'Room $index',
                  anchorName: 'Very long overflowing anchor name number $index that pans when idle',
                  coverUrl: 'http://images.test/5col-cover-$index',
                  isLive: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    // Wave 1 (DS-085): idle 5-col grid runs zero marquee animations.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0, reason: 'idle 5-col grid runs no marquee tickers');

    // Focusing a card starts only its marquee after the 1s hold (no Tooltip animation).
    focus0.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, greaterThan(0), reason: 'focused 5-col card marquee runs');

    // Active drag pauses the marquee ticker immediately.
    final drag = await tester.startGesture(const Offset(600, 400));
    await drag.moveBy(const Offset(0, -16));
    await tester.pump();
    expect(scroll.position.isScrollingNotifier.value, isTrue);
    expect(tester.binding.transientCallbackCount, 0, reason: 'dragging pauses active marquee tickers');
    focus0.unfocus();
    await drag.up();
    await tester.pumpAndSettle();

    // High-velocity fling skips intermediate cards without acquiring cover
    // requests for every fast-skipped tile, then loads visible cards once settled.
    final acquiredBeforeFling = owners.acquired;
    await tester.fling(find.byType(GridView), const Offset(0, -3000), 6000);
    // Pump 5 frames mid-fling (fast velocity triggers recommendDeferredLoading).
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final midFlingAcquired = owners.acquired - acquiredBeforeFling;
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    final settledAcquired = owners.acquired - acquiredBeforeFling;
    expect(
      settledAcquired,
      greaterThan(midFlingAcquired),
      reason: 'deferred covers load once the fast fling decelerates and settles',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(owners.active, 0);
    tester.binding.imageCache.clear();
    tester.binding.imageCache.clearLiveImages();
  });
}
