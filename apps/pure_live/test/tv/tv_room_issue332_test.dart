import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/chat_feed.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/tv/room/tv_chat_panel.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/room/tv_room_overlays.dart';
import 'package:pure_live/tv/room/tv_room_settings_panel.dart';
import 'package:pure_live/tv/tv_navigation.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_card.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

final class _KuaishouStubSite extends LiveSite {
  @override
  String get id => SiteIds.kuaishou;

  @override
  String get name => '快手';

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async =>
      LiveRoom(platform: id, roomId: roomId, nick: '快手主播$roomId', title: 'PK连麦$roomId', liveStatus: LiveStatus.live);

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async => const [
    LivePlayQuality(id: 'hd', quality: '高清'),
  ];

  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async => const [
    'https://example.invalid/ks.flv',
  ];
}

void main() {
  setUpAll(loadStrings);

  group('#332: TV emotes, temporary software decode, and 10k+ follows OOM guards', () {
    test('TV emote table resolves bundled/named emotes first and falls back [赞]/[鼓掌] to readable Unicode emoji', () {
      const message = LiveMessage(
        type: LiveMessageType.chat,
        userName: '观众',
        message: '太强了[赞][鼓掌][自定义]',
        color: LiveMessageColor.white,
        emotes: [LiveEmote(code: '[自定义]', url: 'https://example.invalid/custom.png')],
      );

      // Default EmoteTable keeps existing raw behavior (emotes_test invariant).
      final defaultSegs = chatSegments(message);
      expect(defaultSegs, const [
        ChatTextSegment('太强了[赞][鼓掌]'),
        ChatEmoteSegment(url: 'https://example.invalid/custom.png', alt: '[自定义]'),
      ]);

      // TV opt-in withUnicodeFallback converts [赞]/[鼓掌] to readable emoji while preserving image emotes.
      final tvSegs = chatSegments(message, EmoteTable.empty.withUnicodeFallback);
      expect(tvSegs, const [
        ChatTextSegment('太强了👍👏'),
        ChatEmoteSegment(url: 'https://example.invalid/custom.png', alt: '[自定义]'),
      ]);
      expect(EmoteText.plainText(tvSegs), isNot(contains('[赞]')));
      expect(EmoteText.plainText(tvSegs), isNot(contains('[鼓掌]')));

      // When a bundled platform asset exists for [赞], image wins over Unicode fallback.
      final bundled = EmoteTable.of(const {'[赞]': (asset: 'assets/emo/images/kuaishou/zan.png', url: '')});
      final bundledSegs = chatSegments(message, bundled.withUnicodeFallback);
      expect(bundledSegs[1], const ChatEmoteSegment(url: '', alt: '[赞]', asset: 'assets/emo/images/kuaishou/zan.png'));
      expect(bundledSegs[2], const ChatTextSegment('👏'));
    });

    testWidgets('TvChatPanel renders bundled emote images and readable Unicode fallback instead of raw [赞] codes', (
      tester,
    ) async {
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final site = _KuaishouStubSite();
      final room = LiveRoom(
        platform: SiteIds.kuaishou,
        roomId: '1',
        nick: '快手主播1',
        title: '测试',
        liveStatus: LiveStatus.live,
      );
      final controller = LiveRoomController(
        room: room,
        site: site,
        session: fakeSession(FakeEngine()),
        danmaku: FakeDanmaku(),
        danmakuSupported: false,
        store: services.store,
      );
      addTearDown(controller.dispose);
      controller.chat.add(
        ChatLine.chat(
          const LiveMessage(
            type: LiveMessageType.chat,
            userName: '铁粉',
            message: '主播厉害[赞][鼓掌][太棒了]',
            color: LiveMessageColor.white,
          ),
        ),
      );
      controller.chat.flush();

      final theme = const LiveTheme().dark;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: theme,
            home: TvTheme(
              palette: TvPalette.of(theme.colorScheme),
              child: Scaffold(
                body: TvChatPanel(controller: controller, onClose: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bundled Kuaishou emotes [赞]/[鼓掌] render as real inline EmoteText widgets,
      // and unmatched [太棒了] falls back to readable Unicode emoji 👍 — never raw codes.
      expect(find.byKey(const ValueKey('tv-chat-emote-[赞]')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-chat-emote-[鼓掌]')), findsOneWidget);
      final richTexts = tester.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join('\n');
      expect(richTexts, contains('👍'));
      expect(richTexts, isNot(contains('[赞]')));
      expect(richTexts, isNot(contains('[鼓掌]')));
      expect(richTexts, isNot(contains('[太棒了]')));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'Temporary software decode switches current TV visit to SW decode without mutating Settings.enableCodec and resets on room switch',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1280, 720)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final site = _KuaishouStubSite();
        final sites = SiteRegistry({SiteIds.kuaishou: () => site});
        final room1 = LiveRoom(
          platform: SiteIds.kuaishou,
          roomId: 'pk-1',
          nick: '快手PK1',
          title: '连麦PK',
          liveStatus: LiveStatus.live,
        );
        final room2 = LiveRoom(
          platform: SiteIds.kuaishou,
          roomId: 'pk-2',
          nick: '快手PK2',
          title: '正常直播',
          liveStatus: LiveStatus.live,
        );

        final services = (await tester.runAsync(() async {
          final s = await testServices();
          await s.store.settings.set(Settings.enableCodec, true);
          return s;
        }))!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(services.close);
        });

        final seenConfigs = <MpvEngineConfig>[];
        final scheme = ColorScheme.fromSeed(seedColor: LiveTheme.brandBlue, brightness: Brightness.dark);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appServicesProvider.overrideWithValue(services),
              sitesProvider.overrideWithValue(sites),
              playbackSessionFactoryProvider.overrideWithValue(({config}) {
                if (config != null) seenConfigs.add(config);
                return fakeSession(FakeEngine());
              }),
            ],
            child: MaterialApp(
              theme: ThemeData(colorScheme: scheme),
              home: TvTheme(
                palette: TvPalette.of(scheme),
                child: TvLivePlayPage(
                  route: RouteArgs(
                    RoutePath.kLivePlay,
                    arguments: TvRoomArgs(room: room1, playlist: [room1, room2]),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final state = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage));
        expect(state.temporarySoftwareDecode, isFalse);
        expect(state.sessionConfig?.hardwareDecoding, isTrue);
        expect(services.store.settings.get(Settings.enableCodec), isTrue);

        // Toggle temporary software decode for this room visit (Kuaishou PK green screen workaround).
        state.toggleTemporarySoftwareDecode();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(state.temporarySoftwareDecode, isTrue);
        expect(state.sessionConfig?.hardwareDecoding, isFalse);
        expect(state.sessionConfig?.androidSurfaceView, isFalse);
        expect(
          services.store.settings.get(Settings.enableCodec),
          isTrue,
          reason: 'Temporary software decode must never overwrite the global hardware decoding setting',
        );

        // Verify Tools panel exposes the toggle button cleanly.
        final toolPanel = TvRoomSettingsPanel(
          controller: state.controller!,
          initialTab: TvRoomSettingsTab.tools,
          softwareDecodeActive: state.temporarySoftwareDecode,
          onToggleSoftwareDecode: state.toggleTemporarySoftwareDecode,
          onClose: () {},
        );
        expect(toolPanel.softwareDecodeActive, isTrue);

        // Switching to another room automatically resets temporary software decode back to global HW decode.
        state.switchTo(1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(state.temporarySoftwareDecode, isFalse);
        expect(state.sessionConfig?.hardwareDecoding, isTrue);
        expect(seenConfigs.length, greaterThanOrEqualTo(3));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'TvRoomList with 10,000+ rooms lazily slices into bounded pages and TvCover caps memCacheWidth <= 480',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1280, 720)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final rooms = [
          for (var i = 0; i < 10500; i++)
            LiveRoom(platform: SiteIds.douyu, roomId: '$i', nick: '主播$i', title: '房间$i', liveStatus: LiveStatus.live),
        ];
        var picked = -1;
        final theme = const LiveTheme().dark;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: TvTheme(
              palette: TvPalette.of(theme.colorScheme),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.centerLeft,
                  child: TvRoomList(rooms: rooms, current: 0, onPick: (i) => picked = i),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // ListView itemCount is strictly bounded to pageSize (60), not 10,500.
        final listView = tester.widget<ListView>(find.byType(ListView));
        expect((listView.childrenDelegate as SliverChildBuilderDelegate).estimatedChildCount, TvRoomList.pageSize);
        expect(find.byKey(const ValueKey('tv-room-list-0')), findsOneWidget);
        expect(find.byKey(const ValueKey('tv-room-list-60')), findsNothing);
        // Bounded viewport elements built (well under 25 even on 10,500 rooms).
        expect(find.byType(TvMarquee).evaluate().length, lessThan(25));
        expect(find.byKey(const ValueKey('tv-room-list-page-indicator')), findsOneWidget);

        // Advance to page 2: shows global index 60 and picks global index 60 on tap.
        await tester.tap(find.byKey(const ValueKey('tv-room-list-next-page')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('tv-room-list-60')), findsOneWidget);
        expect(find.byKey(const ValueKey('tv-room-list-0')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('tv-room-list-60')));
        await tester.pump();
        expect(picked, 60);

        // Verify TvCover enforces strict memCacheWidth <= 480 even when caller requests larger.
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: TvTheme(
              palette: TvPalette.of(theme.colorScheme),
              child: const Column(
                children: [
                  SizedBox(width: 240, height: 135, child: TvCover(url: 'https://example.invalid/a.jpg')),
                  SizedBox(
                    width: 240,
                    height: 135,
                    child: TvCover(url: 'https://example.invalid/b.jpg', cacheWidth: 1920),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        final images = tester.widgetList<LiveNetworkImage>(find.byType(LiveNetworkImage)).toList();
        expect(images, hasLength(2));
        expect(images[0].memCacheWidth, TvCover.defaultCacheWidth);
        expect(images[0].memCacheWidth, lessThanOrEqualTo(TvCover.maxCacheWidth));
        expect(images[1].memCacheWidth, TvCover.maxCacheWidth);
        expect(TvCover.maxCacheWidth, lessThanOrEqualTo(480));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
