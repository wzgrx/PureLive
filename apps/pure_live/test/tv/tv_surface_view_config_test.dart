import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/tv_navigation.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

void main() {
  group('tvEngineConfig native SurfaceView policy', () {
    late LiveStore store;

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      store = await LiveStore.memory(cipher: FakeCipher());
    });

    tearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      await store.close();
    });

    test('upgrade defaults keep the existing texture path', () {
      expect(store.settings.get(Settings.tvNativeSurfaceView), isFalse);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);
      expect(tvEngineConfig(store.settings).useAndroidSurfaceView, isFalse);
    });

    test('enables native SurfaceView only after explicit Android TV opt-in', () async {
      await store.settings.set(Settings.tvNativeSurfaceView, true);
      final config = tvEngineConfig(store.settings, television: true);
      expect(config.useAndroidSurfaceView, isTrue);
      expect(config.videoOutput, 'mediacodec_embed');
      expect(config.preferredHardwareDecoder, 'mediacodec');
    });

    test('disables native SurfaceView on non-TV devices or when disallowed', () async {
      await store.settings.set(Settings.tvNativeSurfaceView, true);
      expect(tvEngineConfig(store.settings).useAndroidSurfaceView, isFalse);
      expect(
        tvEngineConfig(store.settings, allowNativeSurfaceView: false, television: true).useAndroidSurfaceView,
        isFalse,
      );
    });

    test('falls back when tvNativeSurfaceView, hardware decode, mirror or custom vo conflicts', () async {
      await store.settings.set(Settings.tvNativeSurfaceView, false);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.tvNativeSurfaceView, true);
      await store.settings.set(Settings.videoMirror, true);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.videoMirror, false);
      await store.settings.set(Settings.enableCodec, false);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.enableCodec, true);
      await store.settings.set(Settings.customPlayerOutput, true);
      await store.settings.set(Settings.videoOutputDriver, 'gpu');
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.videoOutputDriver, 'mediacodec_embed');
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isTrue);
      await store.settings.set(Settings.videoHardwareDecoder, 'no');
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);
    });
  });

  group('339 TvLivePlayPage lifecycle and runtime mirror fallback', () {
    testWidgets('runtime videoMirror flip reopens on SurfaceProducer and failed close does not block next room', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      await tester.runAsync(loadStrings);
      await tester.runAsync(() => services.store.settings.set(Settings.tvNativeSurfaceView, true));

      final configs = <MpvEngineConfig?>[];
      final engines = <FakeEngine>[];
      var failFirstDispose = true;
      final roomA = LiveRoom(platform: SiteIds.bilibili, roomId: '101', nick: '主播101', liveStatus: LiveStatus.live);
      final roomB = LiveRoom(platform: SiteIds.bilibili, roomId: '102', nick: '主播102', liveStatus: LiveStatus.live);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            televisionDeviceProvider.overrideWithValue(true),
            sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => FakeSite(roomA)})),
            danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
            playbackSessionFactoryProvider.overrideWithValue(({config}) {
              configs.add(config);
              final engine = FakeEngine();
              if (failFirstDispose) {
                failFirstDispose = false;
                engine.onDispose = () => Future<void>.error(StateError('simulated retirement failure'));
              }
              engines.add(engine);
              return fakeSession(engine);
            }),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => TvTheme(
                palette: TvPalette.of(Theme.of(context).colorScheme),
                child: TvLivePlayPage(
                  route: RouteArgs(
                    RoutePath.kLivePlay,
                    arguments: TvRoomArgs(room: roomA, playlist: [roomA, roomB]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(configs, hasLength(1));
      expect(configs.single?.useAndroidSurfaceView, isTrue);
      expect(engines.first.opens, isNotEmpty);

      // Flip videoMirror true at runtime: must retire SurfaceView session (even if
      // its disposal throws!) and reopen cleanly on SurfaceProducer without hanging.
      await tester.runAsync(() => services.store.settings.set(Settings.videoMirror, true));
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(configs, hasLength(2));
      expect(configs.last?.useAndroidSurfaceView, isFalse);
      expect(engines.last.opens, isNotEmpty, reason: 'Failed prior retirement must not abort replacement start()');
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(pumpEventQueue);
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
