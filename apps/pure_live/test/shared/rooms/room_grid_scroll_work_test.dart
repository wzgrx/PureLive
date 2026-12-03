import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/app.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';

import '../../support.dart';

final class _Site extends LiveSite {
  @override
  String get id => SiteIds.douyu;
  @override
  String get name => 'Synthetic Douyu';
  final List<LiveRoom> rooms = List.generate(
    500,
    (index) => LiveRoom(
      platform: SiteIds.douyu,
      roomId: '$index',
      title: 'Synthetic room $index',
      nick: 'Synthetic anchor $index',
      cover: 'http://images.test/cover',
      avatar: 'http://images.test/avatar',
      liveStatus: LiveStatus.live,
    ),
  );
  int requests = 0;
  @override
  Future<List<LiveRoom>> getRecommendRooms({int page = 1, int pageSize = 30}) async {
    requests++;
    return page == 1 ? rooms : const [];
  }

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async => rooms[int.parse(roomId)];
}

void main() {
  for (final glass in [false, true]) {
    testWidgets('issue318 actual popular/favorites warm scroll, glass=$glass', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final site = _Site();
      final services = (await tester.runAsync(() async {
        final base = await testServices();
        final settings = base.store.settings;
        await settings.set(Settings.savedMenuIds, ['popular', 'favorites']);
        await settings.set(Settings.hotAreasList, [SiteIds.douyu]);
        await settings.set(Settings.showSplashPage, false);
        await settings.set(Settings.liquidGlass, glass);
        for (final room in site.rooms) {
          await base.store.follows.add(room);
        }
        return AppServices(
          store: base.store,
          cipher: base.cipher,
          http: base.http,
          proxy: base.proxy,
          cookies: base.cookies,
          sites: SiteRegistry({SiteIds.douyu: () => site}),
          danmaku: base.danmaku,
          launch: base.launch,
          dataRoot: base.dataRoot,
          followsReady: base.followsReady,
          mediaOpener: base.mediaOpener,
        );
      }))!;
      debugPrint('ISSUE318_PHASE services-ready glass=$glass');
      late final BaseCacheManager manager;
      await tester.runAsync(() async {
        manager = AppImageCache.install(
          () => appImageCacheConfig(services.proxy, repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem()),
        );
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawColor(const ui.Color(0xff33aa88), ui.BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(1280, 720);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final bytes = data!.buffer.asUint8List();
        await manager.putFile('http://images.test/cover', bytes, fileExtension: 'png');
        await manager.putFile('http://images.test/avatar', bytes, fileExtension: 'png');
        image.dispose();
        picture.dispose();
      });
      debugPrint('ISSUE318_PHASE warm-cache-ready glass=$glass');
      final strings = (await tester.runAsync(loadStrings))!;
      final previous = debugOnRebuildDirtyWidget;
      final counts = <String, int>{};
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [appServicesProvider.overrideWithValue(services)],
            child: PureLiveApp(strings: strings, bundle: FileAssetBundle()),
          ),
        );
        debugPrint('ISSUE318_PHASE app-mounted glass=$glass');
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        for (final menu in ['popular', 'favorites']) {
          if (menu == 'favorites') {
            await tester.tap(find.byKey(const ValueKey('home-nav-favorites')));
            await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
            await tester.pumpAndSettle();
          }
          final cards = find.byType(RoomGridCard);
          expect(cards, findsWidgets);
          expect(cards.evaluate().length, lessThan(40));
          final scrollable = find.ancestor(of: cards.first, matching: find.byType(Scrollable)).first;
          final position = tester.state<ScrollableState>(scrollable).position..jumpTo(30);
          await tester.pump();
          counts.clear();
          debugOnRebuildDirtyWidget = (element, builtOnce) {
            final name = element.widget.runtimeType.toString();
            counts.update(name, (count) => count + 1, ifAbsent: () => 1);
          };
          for (var frame = 0; frame < 60; frame++) {
            position.jumpTo(31.0 + frame);
            await tester.pump(const Duration(milliseconds: 16));
          }
          debugOnRebuildDirtyWidget = previous;
          final layers = <String, int>{};
          void visit(Layer layer) {
            final name = layer.runtimeType.toString();
            layers.update(name, (count) => count + 1, ifAbsent: () => 1);
            if (layer is ContainerLayer) {
              for (var child = layer.firstChild; child != null; child = child.nextSibling) {
                visit(child);
              }
            }
          }

          visit(tester.binding.renderViews.first.debugLayer!);
          debugPrint(
            'ISSUE318_APP ${jsonEncode({'menu': menu, 'glass': glass, 'cardElements': cards.evaluate().length, 'rebuilds': counts, 'layers': layers, 'feedRequests': site.requests})}',
          );
          expect(counts['RoomGridCard'] ?? 0, lessThanOrEqualTo(2));
          expect(counts['LiveRoomCard'] ?? 0, lessThanOrEqualTo(2));
          expect(counts['LiveNetworkImage'] ?? 0, lessThanOrEqualTo(4));
          expect(site.requests, 1);
        }
      } finally {
        debugOnRebuildDirtyWidget = previous;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          await manager.dispose();
          AppImageCache.manager = null;
          await services.close();
        });
        tester.binding.imageCache.clear();
        tester.binding.imageCache.clearLiveImages();
      }
    });
  }
}
