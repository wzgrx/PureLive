import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_iptv/live_iptv.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/app.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/image_downloads.dart';
import 'package:pure_live/app/network.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/startup.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/popular/popular_page.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/rooms/room_cards.dart';
import 'package:pure_live/shared/rooms/room_feed.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/shared/rooms/share_code.dart';

import '../../scroll_support.dart';
import '../../support.dart';

LiveRoom _room(String platform, int n, {int heat = 0, LiveRestriction? restriction, LiveStatus? status}) => LiveRoom(
  platform: platform,
  roomId: '$n',
  title: 'title $n',
  nick: 'anchor $n',
  popularity: '$heat',
  audienceMetricType: AudienceMetricType.popularity,
  liveStatus: status ?? LiveStatus.live,
  restriction: restriction,
);

/// Recommendations from fixed pages; [error] fails the next request.
final class _FakeSite extends LiveSite {
  new(this.id, this.pages);

  @override
  final String id;

  @override
  String get name => id;

  final List<List<LiveRoom>> pages;
  final List<int> requested = [];
  Exception? error;

  /// Holds the next answers until it completes.
  Completer<void>? gate;

  @override
  Future<List<LiveRoom>> getRecommendRooms({int page = 1, int pageSize = 30}) async {
    requested.add(page);
    if (gate case final gate?) await gate.future;
    if (error case final error?) throw error;
    return page <= pages.length ? pages[page - 1] : const [];
  }
}

/// Scripted chunks, as a deduplicating adapter (Kilakila) answers them.
final class _ScriptedSource implements RoomSource {
  new(this.chunks);

  final List<RoomChunk> chunks;
  int requests = 0;

  @override
  Future<RoomChunk> next(CancelToken cancel) async =>
      requests < chunks.length ? chunks[requests++] : const RoomChunk([], hasMore: false);

  @override
  RoomSource restart() => _ScriptedSource(chunks);
}

/// A native directory with cursors and a scope note.
final class _FakeDirectory extends LiveSite implements LiveSiteCursorDirectoryPager, LiveDirectoryNotice {
  @override
  String get id => SiteIds.bigo;

  @override
  String get name => 'Bigo';

  final List<String?> cursors = [];

  @override
  String get directoryNoticeKey => 'bigo_directory_scope';

  @override
  Future<LiveDirectoryPage> getDirectoryPage({int page = 1, LiveArea? category, CancelToken? cancel}) =>
      getDirectoryPageAtCursor(page: page, cancel: cancel);

  @override
  Future<LiveDirectoryPage> getDirectoryPageAtCursor({
    required int page,
    String? cursor,
    LiveArea? category,
    CancelToken? cancel,
  }) async {
    cursors.add(cursor);
    return LiveDirectoryPage(
      rooms: [for (var i = 0; i < 3; i++) _room(SiteIds.bigo, page * 10 + i, heat: i)],
      page: page,
      hasMore: page < 2,
      nextCursor: 'c$page',
    );
  }
}

Future<AppServices> _services(
  Map<String, LiveSite> sites, {
  List<String>? platforms,
  String? prefer,
  List<String> menus = const ['popular'],
}) async {
  final base = await testServices();
  await base.store.settings.set(Settings.savedMenuIds, menus);
  await base.store.settings.set(Settings.showSplashPage, false);
  await base.store.settings.set(Settings.hotAreasList, platforms ?? sites.keys.toList());
  if (prefer != null) await base.store.settings.set(Settings.preferPlatform, prefer);
  return AppServices(
    store: base.store,
    cipher: base.cipher,
    http: base.http,
    proxy: base.proxy,
    cookies: base.cookies,
    sites: SiteRegistry({for (final MapEntry(:key, :value) in sites.entries) key: () => value}),
    danmaku: base.danmaku,
    launch: base.launch,
    dataRoot: base.dataRoot,
    followsReady: base.followsReady,
    mediaOpener: base.mediaOpener,
  );
}

Future<AppServices> _pump(
  WidgetTester tester,
  Map<String, LiveSite> sites, {
  double width = 400,
  double height = 900,
  List<String>? platforms,
  String? prefer,
  List<String> menus = const ['popular'],
}) async {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(() => _services(sites, platforms: platforms, prefer: prefer, menus: menus)))!;
  final strings = (await tester.runAsync(loadStrings))!;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appServicesProvider.overrideWithValue(services)],
      child: PureLiveApp(strings: strings, bundle: FileAssetBundle()),
    ),
  );
  await tester.pumpAndSettle();
  // The app shows toasts as snack bars; collect them instead.
  AppNavigator.toast = _toasts.add;
  return services;
}

final List<String> _toasts = [];

/// Taps the tab [label] and lets the page load it (80 ms after it settles).
Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

/// Switches through a tab without settling it or allowing its 80 ms load.
Future<void> _fastSwitch(WidgetTester tester, String through, String target) async {
  final strip = find.byKey(const ValueKey('popular-platform-tabs'));
  Finder tab(String label) => find.descendant(of: strip, matching: find.text(label)).hitTestable();
  expect(tab(through), findsOneWidget);
  expect(tab(target), findsOneWidget);
  await tester.tap(tab(through));
  await tester.pump();
  await tester.tap(tab(target));
  await tester.pump();
}

/// The socket/isolate runs on real async; the widget binding needs a frame
/// between real-I/O turns to deliver futures, layout and decode notifications.
Future<void> _waitForRealImage(WidgetTester tester, bool Function() condition, String reason) async {
  for (var turn = 0; turn < 8 && !condition(); turn++) {
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
  }
  expect(condition(), isTrue, reason: reason);
}

void main() {
  testWidgets('issue321: popular batch preview snapshots only the active platform without following', (tester) async {
    final services = await _pump(tester, {
      SiteIds.huya: _FakeSite(SiteIds.huya, [
        [_room(SiteIds.huya, 21)],
      ]),
      SiteIds.bilibili: _FakeSite(SiteIds.bilibili, [
        [_room(SiteIds.bilibili, 11)],
      ]),
    }, prefer: SiteIds.huya);
    try {
      await tester.tap(find.byKey(const ValueKey('popular-batch-follows')));
      await tester.pumpAndSettle();
      await tester.tap(findWords('选择本页房间'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('follow-batch-source-pick-huya:21')), findsOneWidget);
      expect(find.byKey(const ValueKey('follow-batch-source-pick-bilibili:11')), findsNothing);
      expect(await tester.runAsync(services.store.follows.all), isEmpty);
      await tester.tap(find.byType(DialogCancelButton));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(services.store.follows.all), isEmpty);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    }
  });

  final toasts = _toasts;
  setUp(toasts.clear);

  group('feed', () {
    RoomFeed feed(RoomSource source, {bool Function(LiveRoom)? visible}) => RoomFeed(
      platform: 'x',
      source: source,
      rank: (_, rooms) => const AudiencePolicy(preferRealOnline: false, realOnlinePlatforms: {}).rank(rooms),
      visible: visible ?? (_) => true,
    );

    test('pages without repeats, each ranked; an empty page ends the list', () async {
      final site = _FakeSite(SiteIds.bilibili, [
        [_room('bilibili', 1, heat: 5), _room('bilibili', 2, heat: 9)],
        [_room('bilibili', 2, heat: 9), _room('bilibili', 3, heat: 1)],
      ]);
      final rooms = feed(popularSourceFor(site));
      await rooms.ensure(2);
      expect(rooms.rooms.map((room) => room.roomId), ['2', '1']);
      await rooms.ensure(10);
      expect(rooms.rooms.map((room) => room.roomId), ['2', '1', '3']);
      expect(rooms.hasMore, isFalse);
      expect(site.requested, [1, 2, 3]);
    });

    test('an empty page that says more may follow does not end the list; two in a row do', () async {
      final source = _ScriptedSource([
        RoomChunk([_room('kilakila', 1), _room('kilakila', 2)], hasMore: true),
        // The timeline repeated itself: the adapter dropped every room.
        const RoomChunk([], hasMore: true),
        RoomChunk([_room('kilakila', 3)], hasMore: true),
        const RoomChunk([], hasMore: true),
        const RoomChunk([], hasMore: true),
        RoomChunk([_room('kilakila', 4)], hasMore: true),
      ]);
      final rooms = feed(source);
      await rooms.ensure(10);
      expect(rooms.rooms.map((room) => room.roomId), unorderedEquals(['1', '2', '3']));
      expect(rooms.hasMore, isFalse);
      expect(source.requests, 5);
    });

    test("3.x's window sizes: a short window is the last one; one answer for IPTV and Kuaishou", () async {
      expect(popularSourceFor(_FakeSite(SiteIds.huya, [])), isA<WindowSource>());
      expect(popularSourceFor(_FakeSite(SiteIds.kuaishou, [])), isA<SingleSource>());
      final site = _FakeSite(SiteIds.douyu, [
        [for (var i = 0; i < 40; i++) _room('douyu', i)],
        [_room('douyu', 99)],
      ]);
      final rooms = feed(popularSourceFor(site));
      await rooms.ensure(50);
      expect(rooms.rooms, hasLength(41));
      expect(rooms.hasMore, isFalse);
      expect(site.requested, [1, 2]);
    });

    test('native directories follow their cursor; hidden rooms do not count toward a page', () async {
      final directory = _FakeDirectory();
      final rooms = feed(popularSourceFor(directory), visible: (room) => room.roomId != '10');
      await rooms.ensure(3);
      expect(directory.cursors, [null, 'c1']);
      expect(rooms.rooms, hasLength(5));
      expect(rooms.hiddenCount, 1);
      expect(rooms.hasMore, isFalse);
    });

    test('I03.2 c1: the first load and loading more also check the network', () async {
      final site = _FakeSite(SiteIds.bilibili, [
        [_room('bilibili', 1)],
        [_room('bilibili', 2)],
      ]);
      var checks = 0;
      var offline = false;
      final rooms = RoomFeed(
        platform: 'x',
        source: popularSourceFor(site),
        visible: (_) => true,
        precheck: () async {
          checks++;
          if (offline) throw const Offline();
        },
      );
      await rooms.open(count: 1);
      expect(checks, 1);
      await rooms.loadMore();
      expect(checks, 2);
      expect(rooms.rooms, hasLength(2));
      offline = true;
      await rooms.loadMore();
      expect(rooms.error, isA<Offline>());
      expect(site.requested, [1, 2], reason: 'nothing asked offline');
      final fresh = RoomFeed(
        platform: 'x',
        source: popularSourceFor(site),
        visible: (_) => true,
        precheck: () async => throw const Offline(),
      );
      await fresh.open(count: 1);
      expect(fresh.error, isA<Offline>());
      expect(fresh.rooms, isEmpty);
    });

    test('I03.2 c5: a retry after a failed load more fetches the count asked for', () async {
      final site = _FakeSite(SiteIds.bilibili, [
        for (var page = 0; page < 8; page++) [for (var i = 0; i < 5; i++) _room('bilibili', page * 10 + i)],
      ]);
      final rooms = feed(popularSourceFor(site));
      await rooms.ensure(5);
      expect(rooms.rooms, hasLength(5));
      site.error = const NetworkFailure('bilibili');
      await rooms.loadMore();
      expect(rooms.error, isNotNull);
      expect(rooms.errorOnRefresh, isFalse);
      site.error = null;
      await rooms.retry(count: rooms.rooms.length + 20);
      expect(rooms.error, isNull);
      expect(rooms.rooms, hasLength(25));
    });

    test('a failed refresh keeps the rooms; a failed first load has none', () async {
      final site = _FakeSite(SiteIds.bilibili, [
        [_room('bilibili', 1)],
      ]);
      final rooms = feed(popularSourceFor(site));
      await rooms.ensure(1);
      site.error = const NetworkFailure('bilibili');
      await rooms.refresh(count: 20);
      expect(rooms.rooms, hasLength(1));
      expect(rooms.error, isA<NetworkFailure>());
      expect(rooms.errorOnRefresh, isTrue);

      final failing = feed(popularSourceFor(_FakeSite(SiteIds.bilibili, [])..error = const NeedsLogin('bilibili')));
      await failing.ensure(20);
      expect(failing.rooms, isEmpty);
      expect(failing.error, isA<NeedsLogin>());
    });
  });

  test('cards: audience as 3.x formats it, restriction marks, hidden when it cannot play here', () async {
    await loadStrings();
    const policy = AudiencePolicy(preferRealOnline: false, realOnlinePlatforms: {});
    final card = policy.cardOf(_room('huya', 1, heat: 123456, restriction: LiveRestriction.paid));
    expect(card.audience, const RoomAudience(kind: RoomAudienceKind.popularity, value: '12.3万'));
    expect(card.restrictionLabel, '付费');
    expect(cannotPlayHere(_room('huya', 1, restriction: LiveRestriction.paid), signedIn: true), isTrue);
    expect(cannotPlayHere(_room('huya', 1, restriction: LiveRestriction.needsLogin), signedIn: true), isFalse);
    expect(cannotPlayHere(_room('huya', 1, restriction: LiveRestriction.needsLogin), signedIn: false), isTrue);
    expect(cannotPlayHere(_room('bilibili', 1, status: LiveStatus.carousel), signedIn: false), isTrue);
    expect(cannotPlayHere(_room('huya', 1), signedIn: false), isFalse);
    expect(normalizeImageUrl('//i0.hdslb.com/a.jpg'), 'https://i0.hdslb.com/a.jpg');
  });

  test("the share code is 3.x's MessagePack map in URL-safe Base64", () {
    final code = encodeRoomShareCode(LiveRoom(platform: 'douyu', roomId: '9999', title: '标题', nick: 'n'));
    final bytes = base64Url.decode(base64Url.normalize(code));
    expect(bytes.first, 0x88);
    expect(utf8.decode(bytes, allowMalformed: true), allOf(contains('pure_live'), contains('9999'), contains('标题')));
    expect(code, isNot(contains('=')));
    expect(encodeRoomShareCode(LiveRoom(platform: 'douyu', roomId: ' ')), isEmpty);
  });

  testWidgets('issue304: rapid A to B to C paints C through the real isolated image transport before A is released', (
    tester,
  ) async {
    final previousManager = AppImageCache.manager;
    final previousOverrides = HttpOverrides.current;
    final previousToast = AppNavigator.toast;
    final previousShowToast = AppNavigator.showToast;
    final previousRoomOpen = AppNavigator.foregroundRoomOpen;
    final previousRouter = AppNavigator.navigatorContext == null ? null : AppNavigator.router;
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final aGate = Completer<void>();
    final aStarted = Completer<void>();
    final cStarted = Completer<void>();
    final requests = <String, int>{};
    HttpServer? server;
    StreamSubscription<HttpRequest>? serving;
    IsolateImageFileService? service;
    BaseCacheManager? manager;
    AppServices? services;

    Future<void> answer(HttpRequest request) async {
      // Client cancellation is expected. Handle done immediately, even while
      // the handler is still gated, rather than leaking its socket error.
      unawaited(request.response.done.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
      final path = request.uri.path;
      requests.update(path, (n) => n + 1, ifAbsent: () => 1);
      try {
        request.response.headers
          ..contentType = ContentType('image', 'png')
          ..set(HttpHeaders.cacheControlHeader, 'max-age=3600');
        request.response.contentLength = png.length;
        if (path == '/a.png') {
          request.response.add(png.take(1).toList());
          await request.response.flush();
          if (!aStarted.isCompleted) aStarted.complete();
          await aGate.future;
          request.response.add(png.skip(1).toList());
        } else {
          if (path == '/c.png' && !cStarted.isCompleted) cStarted.complete();
          request.response.add(png);
        }
        await request.response.close();
      } on Object {
        // Aborting the obsolete A response is the successful production path.
      }
    }

    try {
      HttpOverrides.global = null;
      expect(HttpOverrides.current, isNull, reason: 'This regression must use the real worker transport');
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        serving = server!.listen((request) => unawaited(answer(request)));
        service = IsolateImageFileService(
          directiveFor: (_) => 'DIRECT',
          maxConcurrentDownloads: 1,
          connectTimeout: const Duration(seconds: 2),
        );
        AppImageCache.manager = null;
        manager = AppImageCache.install(
          () => Config(
            'popular-real-images-${server!.port}',
            fileService: service!,
            repo: NonStoringObjectProvider(),
            fileSystem: MemoryCacheSystem(),
          ),
        );
      });
      expect(AppImageCache.imageRequestFactory, isNotNull);
      String url(String path) => 'http://127.0.0.1:${server!.port}$path';
      final a = _FakeSite(SiteIds.huya, [
        [_room(SiteIds.huya, 1).copyWith(cover: url('/a.png'))],
      ]);
      final b = _FakeSite(SiteIds.douyu, [
        [_room(SiteIds.douyu, 1).copyWith(cover: url('/b.png'))],
      ]);
      final c = _FakeSite(SiteIds.douyin, [
        [_room(SiteIds.douyin, 1).copyWith(cover: url('/c.png'))],
      ]);
      services = await _pump(
        tester,
        {SiteIds.huya: a, SiteIds.douyu: b, SiteIds.douyin: c},
        platforms: [SiteIds.huya, SiteIds.douyu, SiteIds.douyin],
        prefer: SiteIds.huya,
        width: 600,
      );
      await _waitForRealImage(
        tester,
        () => aStarted.isCompleted,
        'A must hold a real HTTP body after headers and one byte',
      );
      final aRequests = requests['/a.png'];
      expect(aGate.isCompleted, isFalse);
      await tester.runAsync(() => _fastSwitch(tester, '斗鱼', '抖音'));
      bool cPaints() {
        final card = find.byWidgetPredicate(
          (widget) =>
              widget is LiveRoomCard &&
              widget.data.platformId == SiteIds.douyin &&
              widget.data.coverUrl == url('/c.png'),
        );
        if (card.evaluate().isEmpty) return false;
        final decoded = find.descendant(
          of: card.first,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is RawImage && widget.image != null && widget.image!.width == 1 && widget.image!.height == 1,
          ),
        );
        return decoded.evaluate().isNotEmpty && !tester.getSize(decoded.first).isEmpty;
      }

      String localUrl(String? value) {
        final uri = Uri.tryParse(value ?? '');
        if (uri == null || (uri.host != '127.0.0.1' && uri.host != 'localhost')) return '<non-loopback-url>';
        return '${uri.scheme}://${uri.host}:${uri.port}${uri.path}';
      }

      Object renderSize(Finder finder) {
        try {
          final size = tester.getSize(finder);
          return [size.width, size.height];
        } on Object catch (error) {
          return 'unavailable:${error.runtimeType}';
        }
      }

      var cWaitTurns = 0;
      Map<String, Object?> diagnostic() {
        final cards = <Map<String, Object?>>[];
        for (final element in find.byType(LiveRoomCard, skipOffstage: false).evaluate()) {
          final card = element.widget as LiveRoomCard;
          final scopeActive = <bool>[];
          final tickerEnabled = <bool>[];
          element.visitAncestorElements((ancestor) {
            final widget = ancestor.widget;
            if (widget is LiveImageRequestScope) scopeActive.add(widget.active);
            if (widget is TickerMode) tickerEnabled.add(widget.enabled);
            return true;
          });
          final cardFinder = find.byElementPredicate((candidate) => identical(candidate, element), skipOffstage: false);
          final rawImages = find.descendant(
            of: cardFinder,
            matching: find.byType(RawImage, skipOffstage: false),
            skipOffstage: false,
          );
          cards.add({
            'platform': card.data.platformId,
            'cover': localUrl(card.data.coverUrl),
            'isExpectedC': card.data.platformId == SiteIds.douyin && card.data.coverUrl == url('/c.png'),
            'scopeActive': scopeActive,
            'effectiveScopeActive': scopeActive.every((active) => active),
            'ancestorTickerEnabled': tickerEnabled,
            'renderSize': renderSize(cardFinder),
            'networkImages': [
              for (final imageElement
                  in find
                      .descendant(
                        of: cardFinder,
                        matching: find.byType(LiveNetworkImage, skipOffstage: false),
                        skipOffstage: false,
                      )
                      .evaluate())
                {
                  'url': localUrl((imageElement.widget as LiveNetworkImage).url),
                  'routeIsCurrent': ModalRoute.isCurrentOf(imageElement),
                },
            ],
            'cachedImages': [
              for (final image in tester.widgetList<CachedNetworkImage>(
                find.descendant(
                  of: cardFinder,
                  matching: find.byType(CachedNetworkImage, skipOffstage: false),
                  skipOffstage: false,
                ),
              ))
                {
                  'url': localUrl(image.imageUrl),
                  'cacheKey': image.cacheKey,
                  'memWidth': image.memCacheWidth,
                  'memHeight': image.memCacheHeight,
                },
            ],
            'rawImages': [
              for (final rawElement in rawImages.evaluate())
                {
                  'decodedWidth': (rawElement.widget as RawImage).image?.width,
                  'decodedHeight': (rawElement.widget as RawImage).image?.height,
                  'renderSize': renderSize(
                    find.byElementPredicate((candidate) => identical(candidate, rawElement), skipOffstage: false),
                  ),
                },
            ],
          });
        }
        final currentManager = manager;
        return {
          'cStarted': cStarted.isCompleted,
          'cRequests': requests['/c.png'] ?? 0,
          'requests': Map<String, int>.of(requests),
          'aStarted': aStarted.isCompleted,
          'aReleased': aGate.isCompleted,
          'cWaitTurns': cWaitTurns,
          'siteRequested': {
            'a': List<int>.of(a.requested),
            'b': List<int>.of(b.requested),
            'c': List<int>.of(c.requested),
          },
          'tabs': [
            for (final tab in tester.widgetList<TabBar>(find.byType(TabBar, skipOffstage: false)))
              {
                'index': tab.controller?.index,
                'previousIndex': tab.controller?.previousIndex,
                'indexIsChanging': tab.controller?.indexIsChanging,
                'animation': tab.controller?.animation?.value,
              },
          ],
          'scopes': [
            for (final scope in tester.widgetList<LiveImageRequestScope>(
              find.byType(LiveImageRequestScope, skipOffstage: false),
            ))
              {'key': scope.key?.toString(), 'active': scope.active},
          ],
          'cCardCount': cards.where((card) => card['platform'] == SiteIds.douyin).length,
          'cards': cards,
          'manager': {
            'type': currentManager.runtimeType.toString(),
            'isInstalled': identical(AppImageCache.manager, currentManager),
            'concurrentCalls': currentManager is CacheManager ? currentManager.webHelper.concurrentCalls : null,
          },
          'service': {'active': service?.activeDownloads, 'pending': service?.pendingRequests},
          'imageCache': {
            'pending': tester.binding.imageCache.pendingImageCount,
            'live': tester.binding.imageCache.liveImageCount,
            'size': tester.binding.imageCache.currentSize,
          },
          'fixtureBytes': png.length,
          'expectedDecodedSize': [1, 1],
          'normalizedCUrlMatches': normalizeImageUrl(url('/c.png')) == url('/c.png'),
        };
      }

      Future<Map<String, Object?>> cacheDiagnostic() async {
        final result = <String, Object?>{'canonical': localUrl(url('/c.png')), 'phase': 'cacheLookup'};
        return (await tester.runAsync(() async {
              ui.Codec? codec;
              try {
                final info = await manager!.getFileFromCache(url('/c.png')).timeout(const Duration(seconds: 2));
                result['fileInfoPresent'] = info != null;
                if (info == null) return result;
                result['phase'] = 'fileExists';
                result['fileExists'] = info.file.existsSync();
                result['phase'] = 'readBytes';
                final bytes = await info.file.readAsBytes().timeout(const Duration(seconds: 2));
                result['bytesLength'] = bytes.length;
                result['sha256'] = sha256.convert(bytes).toString();
                result['phase'] = 'instantiateCodec';
                codec = await ui.instantiateImageCodec(bytes).timeout(const Duration(seconds: 2));
                result['phase'] = 'getNextFrame';
                final frame = await codec.getNextFrame().timeout(const Duration(seconds: 2));
                result['decodedWidth'] = frame.image.width;
                result['decodedHeight'] = frame.image.height;
                frame.image.dispose();
                result['phase'] = 'complete';
              } on Object catch (error) {
                result['errorType'] = error.runtimeType.toString();
              } finally {
                codec?.dispose();
              }
              return result;
            })) ??
            result;
      }

      Future<void> waitForC(bool Function() condition, String reason) async {
        // Share the original eight-turn budget across the two assertions.
        while (cWaitTurns < 8 && !condition()) {
          cWaitTurns++;
          // C's first widget resolve and native image callbacks must share
          // real async; a delay alone does not change the resolve's zone.
          await tester.runAsync(() async {
            await tester.pump(const Duration(seconds: 1));
            await Future<void>.delayed(const Duration(seconds: 1));
            await tester.pump();
          });
        }
        final passed = condition();
        // Freeze the original result and widget snapshot before an independent
        // codec diagnostic gets any extra real event-loop turns.
        final snapshot = passed ? null : diagnostic();
        final cache = passed ? null : await cacheDiagnostic();
        expect(
          passed,
          isTrue,
          reason: passed
              ? reason
              : '$reason\n${jsonEncode({'beforeExtraDiagnostics': snapshot, 'independentCache': cache})}',
        );
      }

      await waitForC(() => cStarted.isCompleted, 'C HTTP must start without releasing A');
      await waitForC(cPaints, 'C HTTP started, but its actual 1x1 RawImage must also be drawable without releasing A');
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 2);
      expect(aGate.isCompleted, isFalse, reason: 'Server A is not completed to make the assertion pass');
      // Give C's unchanged 700 ms data warm-up a full turn. B may have rooms
      // cached, but its inactive image scope must not acquire network work.
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump();
      expect(b.requested, isNotEmpty, reason: 'The next feed is still allowed to warm');
      expect(requests['/b.png'] ?? 0, 0);
      expect(requests['/a.png'], aRequests, reason: 'A must not restart after it becomes inactive');
      expect(cPaints(), isTrue, reason: 'C must remain drawable after feed warm-up\n${jsonEncode(diagnostic())}');
      expect(tester.takeException(), isNull);
    } finally {
      if (!aGate.isCompleted) aGate.complete();
      try {
        await tester.pumpWidget(const SizedBox.shrink());
        // The existing CacheStore schedules ten-second housekeeping even for
        // a memory repository. Drive it before closing this test's store.
        await tester.pump(const Duration(seconds: 10));
      } finally {
        try {
          await tester.runAsync(() async {
            try {
              await manager?.dispose();
            } finally {
              try {
                await service?.dispose();
              } finally {
                try {
                  await serving?.cancel();
                  await server?.close(force: true);
                } finally {
                  await services?.close();
                }
              }
            }
          });
        } finally {
          AppImageCache.manager = previousManager;
          HttpOverrides.global = previousOverrides;
          AppNavigator.router = previousRouter;
          AppNavigator.toast = previousToast;
          AppNavigator.showToast = previousShowToast;
          AppNavigator.foregroundRoomOpen = previousRoomOpen;
        }
      }
    }
  });

  testWidgets('V02.9 (issue #6): the IPTV tab switches between the built-in list and imported ones', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      final settings = services.store.settings;
      await settings.set(Settings.savedMenuIds, ['popular']);
      await settings.set(Settings.showSplashPage, false);
      await settings.set(Settings.hotAreasList, [SiteIds.iptv]);
      final importer = services.iptvImporter!;
      await importer.importPlaylist(
        bytes: utf8.encode('#EXTM3U\n#EXTINF:-1,Hot\nhttp://f/hot\n'),
        format: IptvPlaylistFormat.m3u,
        name: IptvImporter.hotName,
        url: IptvImporter.hotPlaylistUrl,
        isHot: true,
        force: true,
      );
      await importer.importPlaylistText('#EXTM3U\n#EXTINF:-1,Mine\nhttp://f/mine\n', 'cn_all');
      return services;
    }))!;
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: PureLiveApp(strings: strings, bundle: FileAssetBundle()),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    List<String> titles() => [
      for (final card in tester.widgetList<LiveRoomCard>(find.byType(LiveRoomCard))) card.data.title,
    ];

    await settle();
    final mine = (await tester.runAsync(services.iptvImporter!.library.playlists))!.firstWhere((p) => !p.isHot);
    expect(find.byKey(const ValueKey('popular-iptv-playlists')), findsOneWidget);
    expect(find.byKey(const ValueKey('popular-iptv-playlist-${IptvPlaylist.hotId}')), findsOneWidget);
    expect(find.byKey(ValueKey('popular-iptv-playlist-${mine.id}')), findsOneWidget);
    expect(titles(), ['Hot'], reason: 'the built-in list by default, as 3.x');

    await tester.tap(find.byKey(ValueKey('popular-iptv-playlist-${mine.id}')));
    await settle();
    expect(services.store.settings.get(Settings.iptvPopularPlaylist), mine.id);
    expect(titles(), ['Mine']);
    // (Test strings: the built-in chip's English label pushes the other one
    // past the 400-point screen, so only its state is read.)
    final hotChip = find.byKey(const ValueKey('popular-iptv-playlist-${IptvPlaylist.hotId}'));
    expect(tester.widget<AppChip>(hotChip).selected, isFalse);

    // The built-in list deleted on the IPTV page: one list, no chips, and
    // nothing is downloaded again.
    await tester.runAsync(() async {
      final hot = (await services.iptvImporter!.library.playlists()).firstWhere((p) => p.isHot);
      await services.iptvImporter!.deletePlaylist(hot);
      await services.store.settings.setAll({Settings.iptvHotRemoved: true, Settings.iptvPopularPlaylist: ''});
    });
    await settle();
    expect(find.byKey(const ValueKey('popular-iptv-playlists')), findsNothing);
    expect(titles(), ['Mine']);
    await tester.runAsync(services.close);
  });

  testWidgets('phone: preferred platform first, ranked cards, hidden rooms on request, a card opens its room', (
    tester,
  ) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [_room('bilibili', 1)],
    ]);
    final huya = _FakeSite(SiteIds.huya, [
      [
        _room('huya', 1, heat: 10),
        _room('huya', 2, heat: 30000),
        _room('huya', 3, heat: 5, restriction: LiveRestriction.paid),
      ],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili, SiteIds.huya: huya}, prefer: SiteIds.huya);
    // U.4b c1: the platform tabs take the title's place (3.x).
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byKey(const ValueKey('popular-platform-tabs'))),
      findsOneWidget,
    );
    expect(find.text('哔哩哔哩'), findsOneWidget);
    expect(find.text('虎牙'), findsOneWidget);
    expect(huya.requested, [1]);

    final cards = tester.widgetList<LiveRoomCard>(find.byType(LiveRoomCard)).map((card) => card.data.title).toList();
    expect(cards, ['title 2', 'title 1']);
    expect(find.text('3.0万'), findsOneWidget);
    expect(find.textContaining('已隐藏 1 个'), findsOneWidget);

    await tester.tap(find.text('显示'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomCard), findsNWidgets(3));
    expect(find.text('付费'), findsOneWidget);

    final shown = tester.widgetList<LiveRoomCard>(find.byType(LiveRoomCard)).map((card) => card.data.title).toList();
    await tester.tap(find.text('title 2'));
    await tester.pumpAndSettle();
    expect(find.byType(LivePlayPage), findsOneWidget);
    // U.2b2 c1: the feed's rooms go along, in its order.
    final args = tester.widget<LivePlayPage>(find.byType(LivePlayPage)).route.arguments! as LiveRoomArgs;
    expect(args.room.roomId, '2');
    expect(args.playlist.map((room) => room.title), shown);
    AppNavigator.back();
    await tester.pumpAndSettle();
    await tester.pump(AppNavigator.openGuard);
    await tester.runAsync(services.close);
  });

  testWidgets('A11.6: back from a room, and back on the tab after another one, the rooms are where they were', (
    tester,
  ) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [for (var i = 0; i < 30; i++) _room('bilibili', i, heat: 100 - i)],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili}, menus: ['popular', 'favorites']);
    final grid = find.byKey(const ValueKey('popular-grid'));
    final before = await scrollDown(tester, grid, 700);

    await tester.tap(find.byType(LiveRoomCard).hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(LivePlayPage), findsOneWidget);
    AppNavigator.back();
    await tester.pumpAndSettle();
    await tester.pump(AppNavigator.openGuard);
    expect(scrollPositionOf(tester, grid).pixels, before);

    // The page is built anew when its tab comes back (before A11.6 it was at
    // the top).
    await tester.tap(find.descendant(of: find.byType(LiquidGlassBar), matching: find.text('关注')));
    await tester.pumpAndSettle();
    expect(grid, findsNothing);
    await tester.tap(find.descendant(of: find.byType(LiquidGlassBar), matching: find.text('热门')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(scrollPositionOf(tester, grid).pixels, before);
    await tester.runAsync(services.close);
  });

  testWidgets('R04.1: home reports fully drawn once, when the first rooms show; a refresh does not again', (
    tester,
  ) async {
    var drawn = 0;
    final lines = <String>[];
    StartupTiming.current = StartupTiming(
      clock: () => Duration.zero,
      process: (_) async => (cold: true, processToMain: 100),
      write: lines.add,
      reportFullyDrawn: () async => drawn++,
    );
    addTearDown(() => StartupTiming.current = null);
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [for (var i = 0; i < 30; i++) _room('bilibili', i, heat: 100 - i)],
    ])..gate = Completer();
    tester.view
      ..physicalSize = const Size(1000, 3200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(() => _services({SiteIds.bilibili: bilibili})))!;
    // A fixed page keeps this about the first-content report, not auto-fill.
    await services.store.settings.set(Settings.pageDefaultSize, 20);
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: PureLiveApp(strings: strings, bundle: FileAssetBundle()),
      ),
    );
    // Home is up, the platform is asked; its rooms have not come.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(bilibili.requested, [1]);
    expect(find.byType(LiveRoomCard), findsNothing);
    expect(drawn, 0);

    bilibili.gate!.complete();
    bilibili.gate = null;
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomCard), findsWidgets);
    expect(drawn, 1);
    expect(lines, hasLength(1));
    expect(lines.single, contains(' tab=popular content=rooms '));

    // A refresh brings the rooms again: not reported again.
    await tester.tap(find.byKey(const ValueKey('popular-refresh')));
    await tester.pumpAndSettle();
    expect(bilibili.requested, [1, 1]);
    expect(drawn, 1);
    expect(lines, hasLength(1));
    await tester.runAsync(services.close);
  });

  testWidgets('M13.16: a platform tab tapped where it rests while the room closes switches at once', (tester) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [_room('bilibili', 1, heat: 3)],
    ]);
    final huya = _FakeSite(SiteIds.huya, [
      [_room('huya', 2, heat: 3)],
    ]);
    final services = await _pump(
      tester,
      {SiteIds.bilibili: bilibili, SiteIds.huya: huya},
      prefer: SiteIds.huya,
      width: 600,
    );
    // Where the finger goes: the tabs' resting places.
    final rest = {
      for (final name in ['哔哩哔哩', '虎牙']) name: tester.getCenter(find.text(name)),
    };
    const delays = [
      Duration.zero,
      Duration(milliseconds: 60),
      Duration(milliseconds: 150),
      Duration(milliseconds: 300),
    ];
    final results = <String>[];
    for (final (index, delay) in delays.indexed) {
      final target = index.isOdd ? '虎牙' : '哔哩哔哩';
      final other = target == '虎牙' ? '哔哩哔哩' : '虎牙';
      // On the other tab, open its room and close it again.
      await _openTab(tester, other);
      await tester.tap(find.text(other == '虎牙' ? 'title 2' : 'title 1'));
      await tester.pumpAndSettle();
      expect(find.byType(LivePlayPage), findsOneWidget);
      AppNavigator.back();
      await tester.pump();
      await tester.pump(delay);
      // The page under the closing room stays where it rests (with the
      // Material transition it slid in from a quarter screen to the left).
      expect(tester.getCenter(find.text(target)), rest[target]);
      await tester.tapAt(rest[target]!);
      await tester.pumpAndSettle();
      await tester.pump(AppNavigator.openGuard);
      final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
      results.add('${delay.inMilliseconds}ms ${tabs.index == (target == '虎牙' ? 1 : 0) ? 'switched' : 'missed'}');
    }
    // Before the fix: [0ms missed, 60ms missed, 150ms switched, 300ms switched].
    expect(results, ['0ms switched', '60ms switched', '150ms switched', '300ms switched']);
    await tester.runAsync(services.close);
  });

  testWidgets('phone: errors show their state; retry loads; the platform list change keeps the tab', (tester) async {
    final huya = _FakeSite(SiteIds.huya, [
      [_room('huya', 1)],
    ])..error = const NeedsLogin(SiteIds.huya);
    final douyu = _FakeSite(SiteIds.douyu, [
      [_room('douyu', 1)],
    ])..error = const NetworkFailure(SiteIds.douyu);
    final services = await _pump(tester, {SiteIds.huya: huya, SiteIds.douyu: douyu}, prefer: SiteIds.douyu);
    // U.1c c4: "加载失败" with the reason; the raw error behind "详情".
    expect(find.text('加载失败'), findsOneWidget);
    expect(find.byKey(const ValueKey('status-details-button')), findsOneWidget);
    douyu.error = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('title 1'), findsOneWidget);

    await _openTab(tester, '虎牙');
    expect(find.text('需要登录账号'), findsOneWidget);

    // Douyu shown; the list loses Huya: Douyu stays.
    await _openTab(tester, '斗鱼');
    await tester.runAsync(() => services.store.settings.set(Settings.hotAreasList, [SiteIds.douyu]));
    await tester.pumpAndSettle();
    expect(find.text('title 1'), findsOneWidget);

    await tester.runAsync(() => services.store.settings.set(Settings.hotAreasList, <String>[]));
    await tester.pumpAndSettle();
    expect(find.text('没有要显示的平台'), findsOneWidget);
    await tester.runAsync(services.close);
  });

  testWidgets('phone: more rooms at the end of the list; the scope note of a partial directory', (tester) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [for (var i = 0; i < 30; i++) _room('bilibili', i, heat: 100 - i)],
      [for (var i = 30; i < 40; i++) _room('bilibili', i, heat: 100 - i)],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili, SiteIds.bigo: _FakeDirectory()});
    expect(bilibili.requested, [1]);
    await tester.drag(find.byKey(const ValueKey('popular-grid')), const Offset(0, -20000));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const ValueKey('popular-grid')), const Offset(0, -20000));
    await tester.pumpAndSettle();
    expect(bilibili.requested, [1, 2, 3]);
    await tester.dragUntilVisible(
      find.text('没有更多数据了'),
      find.byKey(const ValueKey('popular-grid')),
      const Offset(0, -300),
    );
    expect(find.text('没有更多数据了'), findsOneWidget);
    expect(find.text('title 39'), findsOneWidget);

    await _openTab(tester, 'Bigo Live');
    expect(find.textContaining('Bigo Live 官网推荐的一部分直播'), findsOneWidget);
    await tester.runAsync(services.close);
  });

  testWidgets('P02: the phone grid bounces like 3.x with the classic header, no stretch', (tester) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [for (var i = 0; i < 30; i++) _room('bilibili', i, heat: 100 - i)],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili});
    final grid = find.byKey(const ValueKey('popular-grid'));
    expect(find.byType(RefreshIndicator), findsNothing);
    expect(find.ancestor(of: grid, matching: find.byType(AppRefreshView)), findsOneWidget);
    expect(find.descendant(of: grid, matching: find.byType(StretchingOverscrollIndicator)), findsNothing);
    // P03: the platform pages turn like Android's ViewPager.
    expect(tester.widget<TabBarView>(find.byType(TabBarView)).physics, isA<PureLivePageScrollPhysics>());

    final gesture = await tester.startGesture(tester.getCenter(grid));
    for (var i = 0; i < 40; i++) {
      await gesture.moveBy(const Offset(0, 5));
      await tester.pump(const Duration(milliseconds: 8));
      if (i == 4) expect(find.text('下拉刷新'), findsOneWidget);
    }
    expect(find.text('松开刷新'), findsOneWidget);
    await gesture.up();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(bilibili.requested, [1, 1]);
    expect(find.text('刷新成功'), findsOneWidget);
    // The result shows for a second, then the header springs back.
    await tester.pump(AppRefreshView.resultDuration);
    await tester.pumpAndSettle();
    expect(find.text('刷新成功'), findsNothing);

    // A failure says so in the header too.
    bilibili.error = Exception('down');
    final again = await tester.startGesture(tester.getCenter(grid));
    for (var i = 0; i < 40; i++) {
      await again.moveBy(const Offset(0, 5));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await again.up();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(find.text('刷新失败'), findsOneWidget);
    await tester.pump(AppRefreshView.resultDuration);
    await tester.pumpAndSettle();
    // The cards stay.
    expect(find.text('title 1'), findsOneWidget);
    await tester.runAsync(services.close);
  });

  group('P05: loading indicators only while their load runs, each in its own layer', () {
    final line = find.byKey(const ValueKey('popular-progress'));
    final footerSpinner = find.byKey(const ValueKey('popular-load-more-busy'));
    final grid = find.byKey(const ValueKey('popular-grid'));
    Future<void> frames(WidgetTester tester, [int count = 20]) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets('at rest nothing moves; a pull refresh runs the line, the footer does not spin', (tester) async {
      // A short list: the footer is on screen and says the list ended.
      final short = _FakeSite(SiteIds.bilibili, [
        [for (var i = 0; i < 4; i++) _room('bilibili', i)],
      ]);
      final services = await _pump(tester, {SiteIds.bilibili: short});
      // At rest nothing moves: the app settled (no frame asked for).
      expect(line, findsNothing);
      expect(footerSpinner, findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.text('没有更多数据了'), findsOneWidget);

      // A pull's refresh: the header turns and the line runs; the footer does
      // not spin, as no more rooms are loading (it did before).
      short.gate = Completer();
      final pull = await tester.startGesture(tester.getCenter(grid));
      for (var i = 0; i < 40; i++) {
        await pull.moveBy(const Offset(0, 5));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await pull.up();
      await frames(tester, 60);
      expect(find.text('正在刷新...'), findsOneWidget);
      expect(find.descendant(of: line, matching: find.byType(LinearProgressIndicator)), findsOneWidget);
      expect(tester.renderObject(line).isRepaintBoundary, isTrue);
      expect(footerSpinner, findsNothing);
      expect(find.text('没有更多数据了'), findsOneWidget);
      short.gate!.complete();
      await frames(tester);
      await tester.pump(AppRefreshView.resultDuration);
      await tester.pumpAndSettle();
      expect(line, findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.runAsync(services.close);
    });

    testWidgets('more rooms at the end: the footer spinner and the line while the page loads, then neither', (
      tester,
    ) async {
      final long = _FakeSite(SiteIds.bilibili, [
        [for (var i = 0; i < 30; i++) _room('bilibili', i, heat: 100 - i)],
        [for (var i = 30; i < 40; i++) _room('bilibili', i, heat: 100 - i)],
      ]);
      final services = await _pump(tester, {SiteIds.bilibili: long});
      expect(line, findsNothing);
      long.gate = Completer();
      await tester.drag(grid, const Offset(0, -20000));
      await frames(tester);
      expect(long.requested, [1, 2]);
      expect(find.descendant(of: footerSpinner, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(tester.renderObject(footerSpinner).isRepaintBoundary, isTrue);
      expect(line, findsOneWidget);
      long.gate!.complete();
      await tester.pumpAndSettle();
      expect(line, findsNothing);
      expect(footerSpinner, findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.runAsync(services.close);
    });
  });

  testWidgets('desktop: numbered pages, page size, refresh failure keeps the cards', (tester) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [for (var i = 0; i < 30; i++) _room('bilibili', i, heat: 100 - i)],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili}, width: 1000, height: 3200);
    // 20 a page above 960 px (3.x); V02.47 made "automatic" fill the window.
    await services.store.settings.set(Settings.pageDefaultSize, 20);
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomCard), findsNWidgets(20));
    expect(find.byKey(const ValueKey('pager')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pager-page-2')));
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomCard), findsNWidgets(10));
    expect(find.text('title 20'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pager-size')));
    await tester.pumpAndSettle();
    // The small menu (U.1d, B03), the current size ticked.
    expect(find.byType(PopupMenuButton<int>), findsNothing);
    expect(find.byIcon(AppIcons.selected), findsOneWidget);
    await tester.tap(find.text('40').last);
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomCard), findsNWidgets(30));

    bilibili.error = const RateLimited(SiteIds.bilibili);
    await tester.tap(find.byKey(const ValueKey('popular-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('popular-refresh-error')), findsOneWidget);
    expect(find.byType(LiveRoomCard), findsNWidgets(30));
    await tester.runAsync(services.close);
  });

  testWidgets('desktop automatic pages fill the window and follow its size', (tester) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      for (var page = 0; page < 3; page++)
        [for (var i = 0; i < 30; i++) _room('bilibili', page * 30 + i, heat: 100 - i)],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili}, width: 1920, height: 1200);
    final pagerSize = find.byKey(const ValueKey('pager-size'));
    expect(find.descendant(of: pagerSize, matching: find.text('自动')), findsOneWidget);

    // "Automatic" follows the window size (v6.0 desktop caps at 5 readable columns).
    final full = tester.widgetList(find.byType(LiveRoomCard)).length;
    expect(full, greaterThanOrEqualTo(20));

    tester.view.physicalSize = const Size(1920, 1700);
    await tester.pumpAndSettle();
    final taller = tester.widgetList(find.byType(LiveRoomCard)).length;
    expect(taller, greaterThan(full));

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(tester.widgetList(find.byType(LiveRoomCard)).length, lessThan(full));

    // A picked size stays fixed when the window changes.
    await tester.tap(pagerSize);
    await tester.pumpAndSettle();
    await tester.tap(find.text('20').last);
    await tester.pumpAndSettle();
    // The pager holds the picked size; the built cards are only the visible
    // ones plus the sliver's cache.
    expect(find.descendant(of: pagerSize, matching: find.text('20')), findsOneWidget);
    tester.view.physicalSize = const Size(1920, 1700);
    await tester.pumpAndSettle();
    expect(find.descendant(of: pagerSize, matching: find.text('20')), findsOneWidget);

    // Back to automatic.
    await tester.tap(pagerSize);
    await tester.pumpAndSettle();
    await tester.tap(find.text('自动').last);
    await tester.pumpAndSettle();
    expect(tester.widgetList(find.byType(LiveRoomCard)).length, greaterThan(20));
    await tester.runAsync(services.close);
  });

  testWidgets('the card menu: follow, then share copies the code', (tester) async {
    final huya = _FakeSite(SiteIds.huya, [
      [_room('huya', 7)],
    ]);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    final services = await _pump(tester, {SiteIds.huya: huya});
    await tester.longPress(find.text('title 7'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-menu')), findsOneWidget);
    expect(find.text('虎牙 · 房间号 7'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('room-menu-follow')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => services.store.follows.contains(_room('huya', 7))), isTrue);
    expect(toasts, contains('已关注 anchor 7'));

    await tester.longPress(find.text('title 7'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-menu-share')));
    await tester.pumpAndSettle();
    expect(copied, encodeRoomShareCode(_room('huya', 7)));
    expect(toasts.last, '已复制到剪贴板');
    await tester.runAsync(services.close);
  });
  testWidgets('U.4b c2: the ⌄ after the tabs opens "all platforms": logos and names, the current one ticked', (
    tester,
  ) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [_room('bilibili', 1)],
    ]);
    final huya = _FakeSite(SiteIds.huya, [
      [_room('huya', 2)],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili, SiteIds.huya: huya}, prefer: SiteIds.huya);
    // The ⌄ sits right of the platform tabs, in the app bar.
    final picker = find.byKey(const ValueKey('popular-all-platforms'));
    expect(find.descendant(of: find.byType(AppBar), matching: picker), findsOneWidget);
    expect(
      tester.getCenter(picker).dx,
      greaterThan(tester.getRect(find.byKey(const ValueKey('popular-platform-tabs'))).right - 1),
    );
    await tester.tap(picker);
    await tester.pumpAndSettle();
    // Phones: from the bottom.
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text(withoutOrphan('点一个直接切过去；在“平台显示”里隐藏和排序')), findsOneWidget);
    // Two platforms fit: the panel is as tall as they are.
    expect(find.byKey(const ValueKey('panel-docked')), findsNothing);
    final selected = find.byKey(const ValueKey('popular-platform-selected'));
    expect(
      find.descendant(of: find.byKey(const ValueKey('popular-platform-huya')), matching: selected),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('popular-platform-settings')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('popular-platform-bilibili')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('title 1'), findsOneWidget);
    await tester.runAsync(services.close);
  });

  testWidgets('U.4b c2: on a wide window "all platforms" is the same panel on the right', (tester) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [
      [_room('bilibili', 1)],
    ]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili}, width: 1280, height: 800);
    await tester.tap(find.byKey(const ValueKey('popular-all-platforms')));
    await tester.pumpAndSettle();
    final panel = tester.getRect(find.byKey(const ValueKey('side-panel')));
    expect(panel.width, sidePanelWidth);
    expect(panel.right, 1280);
    expect(find.byKey(const ValueKey('popular-platform-picker')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('panel-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('side-panel')), findsNothing);
    await tester.runAsync(services.close);
  });

  for (final (size, columns) in [(const Size(393, 852), 2), (const Size(852, 393), 3), (const Size(1280, 800), 4)]) {
    testWidgets('U.4b c8, U.4a c15: ${size.width.toInt()}×${size.height.toInt()} shows $columns columns', (
      tester,
    ) async {
      final bilibili = _FakeSite(SiteIds.bilibili, [
        [for (var i = 0; i < 20; i++) _room('bilibili', i, heat: 100 - i)],
      ]);
      final services = await _pump(tester, {SiteIds.bilibili: bilibili}, width: size.width, height: size.height);
      final cards = find.byType(LiveRoomCard);
      final top = tester.getTopLeft(cards.first).dy;
      final firstRow = [
        for (final element in cards.evaluate())
          if (tester.getTopLeft(find.byWidget(element.widget)).dy == top) element,
      ];
      expect(firstRow, hasLength(columns));
      // The grid's padding follows roomGridPaddingFor (12 px mobile / 16 px desktop).
      final grid = tester.getRect(find.byKey(const ValueKey('popular-grid')));
      expect(tester.getTopLeft(cards.first).dx - grid.left, roomGridPaddingFor(size.width));
      await tester.runAsync(services.close);
    });
  }

  group('A09.12 on a 393 phone', () {
    const ids = [
      SiteIds.bilibili,
      SiteIds.douyu,
      SiteIds.huya,
      SiteIds.douyin,
      SiteIds.kuaishou,
      SiteIds.cc,
      SiteIds.twitch,
      SiteIds.soop,
      SiteIds.yy,
      SiteIds.acfun,
      SiteIds.picarto,
      SiteIds.twitcasting,
      SiteIds.missevan,
      SiteIds.inke,
      SiteIds.kilakila,
      SiteIds.xiaohongshu,
      SiteIds.niconico,
      SiteIds.weibo,
      SiteIds.showroom,
      SiteIds.chzzk,
      SiteIds.kick,
      SiteIds.liveMe,
      SiteIds.tiktok,
      SiteIds.youtube,
    ];
    Map<String, LiveSite> sites() => {
      for (final id in ids)
        id: _FakeSite(id, [
          [for (var i = 0; i < 20; i++) _room(id, i, heat: 100 - i)],
        ]),
    };

    testWidgets('c1, c2: the tab cut by ⌄ fades; no jump buttons before the list moves', (tester) async {
      final services = await _pump(tester, sites(), width: 393, height: 852);
      final strip = find.byKey(const ValueKey('popular-platform-tabs'));
      expect(tester.state<ScrollableTabBarState>(strip).fadesEnd, isTrue);
      expect(tester.getRect(find.byKey(const ValueKey('tab-strip-fade'))).right, tester.getRect(strip).right);
      double scale(String key) => tester
          .widget<AnimatedScale>(
            find.ancestor(of: find.byKey(ValueKey(key)), matching: find.byType(AnimatedScale)).first,
          )
          .scale;
      expect(scale('jump-bottom'), 0);
      expect(scale('jump-top'), 0);
      await tester.drag(find.byType(LiveRoomCard).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(scale('jump-bottom'), 1);
      // At the strip's end nothing lies beyond: no fade.
      final tabScroll = tester.state<ScrollableState>(
        find.descendant(of: strip, matching: find.byType(Scrollable)).first,
      );
      tabScroll.position.jumpTo(tabScroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableTabBarState>(strip).fadesEnd, isFalse);
      await tester.runAsync(services.close);
    });

    testWidgets('c3: "all platforms" opens at the design height, drags up to the full height; the hint is one line', (
      tester,
    ) async {
      final services = await _pump(tester, sites(), width: 393, height: 852);
      await tester.tap(find.byKey(const ValueKey('popular-all-platforms')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('panel-docked')), findsOneWidget);
      final sheet = find.byType(BottomSheet);
      // A09.2 v4-phone-picker: the top at about 29% (3.x-era 85% cap: 15%).
      expect(tester.getRect(sheet).top, closeTo(852 * (1 - platformPickerOpenHeight), 2));
      final hint = find.byKey(const ValueKey('popular-platform-hint'));
      expect(tester.getSize(hint).height, lessThan(13 * 2));
      await tester.drag(find.byKey(const ValueKey('popular-platform-douyu')), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.getRect(sheet).top, lessThan(852 * 0.1));
      await tester.tap(find.byKey(const ValueKey('popular-platform-douyu')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.runAsync(services.close);
    });
  });

  testWidgets('U.4b c4: an empty platform says what to do; the button refreshes', (tester) async {
    final bilibili = _FakeSite(SiteIds.bilibili, [const []]);
    final services = await _pump(tester, {SiteIds.bilibili: bilibili});
    expect(find.text('未发现直播'), findsOneWidget);
    expect(find.text(withoutOrphan('这个平台暂时没有直播。左右滑动或点上方的平台名切换平台，也可以下拉刷新')), findsOneWidget);
    expect(find.byIcon(AppIcons.emptyPopular), findsOneWidget);
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(bilibili.requested.length, greaterThan(1));
    await tester.runAsync(services.close);
  });
}
