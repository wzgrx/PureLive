import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/mini_window.dart';
import 'package:pure_live/features/live_play/logic/reconnect_watch.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/mini/mini_player.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/pip_danmaku_settings.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

import '../../support.dart';
import 'live_play_support.dart';

const _source = 'hello world';
const _target = '你好世界';
const _caption = LiveCaptionEntry(
  identity: CaptionIdentity(epoch: TranslationEpoch(), utteranceId: 'mini', mediaStartUs: MediaTimeUs(0)),
  phase: CaptionPhase.committed,
  translationStatus: CaptionTranslationStatus.ready,
  sourceText: _source,
  translatedText: _target,
);

class _Room extends LiveRoomController {
  new(AppServices services, FakeDanmaku chat)
    : super(
        room: liveRoom(),
        site: FakeSite(liveRoom()),
        session: fakeSession(FakeEngine()),
        danmaku: chat,
        danmakuSupported: true,
        store: services.store,
        refreshInterval: Duration.zero,
      );

  // FakeEngine has no native playback stats for the offline hardware check.
  @override
  Future<bool?> readHardwareVideoDecodeActive() async => true;
}

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  setUpAll(loadStrings);
  const channel = MethodChannel('pure_live/offline_translate');
  final pill = _key('mini-caption-overlay');
  final primary = _key('mini-caption-primary');
  final secondary = _key('mini-caption-secondary');
  final toggle = _key('mini-translate-toggle');
  final play = _key('mini-play-pause');
  final switchDanmaku = _key('mini-danmaku-switch');

  late AppServices services;
  late TranslationHost host;
  late _Room room;
  late FakeDanmaku chat;
  late ReconnectWatch reconnect;
  late SettingsStore settings;
  final requests = <String>[];
  Completer<void>? pending;

  void scenario(String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      settings = services.store.settings;
      requests.clear();
      OnDeviceOfflineTextTranslator.clearCache();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'isSupported':
          case 'warmUp':
            return true;
          case 'listInstalled':
            return ['en', 'zh'];
          case 'getDeviceTelemetry':
            return {
              'totalRamBytes': 12 << 30,
              'availRamBytes': 6 << 30,
              'isArm64': true,
              'thermalSeverity': 0,
              'hwDecoderAvailable': true,
              'lowMemory': false,
              'processPssBytes': 100 << 20,
              'nativeHeapBytes': 20 << 20,
            };
          case 'translate':
            requests.add((call.arguments as Map<Object?, Object?>)['text']! as String);
            await pending?.future;
            return {'text': _target, 'sourceLang': 'en', 'latencyMs': 18, 'sameLanguage': false};
          default:
            return null;
        }
      });
      chat = FakeDanmaku();
      room = _Room(services, chat);
      reconnect = ReconnectWatch(room.session.states);
      host = (await tester.runAsync(() async {
        final instance = TranslationHost(store: services.store, observeLifecycle: false);
        await instance.ready;
        return instance;
      }))!;
      try {
        await tester.runAsync(() async {
          await settings.setAll({
            Settings.enablePipDanmaku: true,
            Settings.enablePipDanmakuTranslate: true,
            Settings.enablePipCaptions: true,
            Settings.enableDanmakuDisplay: true,
          });
          await room.start();
        });
        await host.attachRoom(room);
        await tester.runAsync(
          () => host.updatePreferences(
            host.preferences.copyWith(
              enabled: true,
              mode: TranslationMode.localOffline,
              sourceLanguage: 'en',
              targetLanguage: 'zh-CN',
              translateVisibleChat: true,
              danmakuDisplayMode: TranslationDisplayMode.bilingual,
              danmakuTargetOnTop: true,
              displayMode: TranslationDisplayMode.bilingual,
              targetOnTop: true,
            ),
          ),
        );
        await tester.pump();
        expect(room.session.state.status, PlaybackStatus.playing);
        host.debugSetActiveCaptionForTest(_caption);
        await body(tester);
      } finally {
        if (pending?.isCompleted == false) pending!.complete();
        pending = null;
        await tester.pumpWidget(const SizedBox.shrink());
        host.dispose();
        reconnect.dispose();
        room.dispose();
        await room.session.dispose();
        await tester.pump(const Duration(seconds: 5));
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
        OnDeviceOfflineTextTranslator.clearCache();
      }
    });
  }

  Future<void> mount(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services), translationHostProvider.overrideWithValue(host)],
        child: MaterialApp(
          theme: const LiveTheme().dark,
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> player(WidgetTester tester, [MiniKind kind = MiniKind.inApp, Size size = const Size(360, 202)]) async {
    await mount(
      tester,
      SizedBox.fromSize(
        size: size,
        child: MiniPlayerSurface(
          controller: room,
          reconnect: reconnect,
          video: const SizedBox.expand(),
          kind: kind,
          onBackToRoom: () {},
          onClose: () {},
        ),
      ),
    );
    expect(tester.getSize(find.byType(MiniPlayerSurface)), size);
  }

  Future<void> frames(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Iterable<String> flying(WidgetTester tester) =>
      tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay)).debugFlying.map((f) => f.$1.message);

  for (final (mode, translate, visible, expected) in [
    (TranslationDisplayMode.bilingual, true, true, '$_target · $_source'),
    (TranslationDisplayMode.targetOnly, true, true, _target),
    (TranslationDisplayMode.sourceOnly, true, true, _source),
    (TranslationDisplayMode.bilingual, false, true, _source),
    (TranslationDisplayMode.bilingual, true, false, null),
  ]) {
    scenario('compact ${mode.name} danmaku with translation=$translate and visible=$visible', (tester) async {
      await player(tester);
      await tester.runAsync(() async {
        await host.updatePreferences(host.preferences.copyWith(danmakuDisplayMode: mode));
        await settings.setAll({Settings.enablePipDanmakuTranslate: translate, Settings.enablePipDanmaku: visible});
      });
      await frames(tester);
      chat.chat(_source);
      await frames(tester);
      expect(requests, expected == null || expected == _source ? isEmpty : equals([_source]));
      expect(flying(tester), [?expected]);
    });
  }

  scenario('pause suspends translation and discards a result arriving after resume', (tester) async {
    await player(tester);
    pending = Completer<void>();
    chat.chat(_source);
    await frames(tester);
    expect(requests, [_source]);
    await tester.tap(play);
    await tester.pump();
    expect(room.session.state.status, PlaybackStatus.paused);
    expect(host.snapshot.reason, TranslationStateReason.userPaused);
    await tester.tap(play);
    await tester.pump();
    expect(room.session.state.status, PlaybackStatus.playing);
    expect(host.snapshot.reason, isNot(TranslationStateReason.userPaused));
    pending!.complete();
    await frames(tester);
    expect(flying(tester), isEmpty);
  });

  scenario('mini window translates after playback resumes while unmounted', (tester) async {
    await player(tester);
    await tester.tap(play);
    await tester.pump();
    expect(host.snapshot.reason, TranslationStateReason.userPaused);
    await tester.pumpWidget(const SizedBox.shrink());
    await room.session.resume();
    await player(tester);
    expect(host.snapshot.reason, isNot(TranslationStateReason.userPaused));
    chat.chat(_source);
    await frames(tester);
    expect(flying(tester), ['$_target · $_source']);
  });

  scenario('system PiP prioritizes one translated line and leaves controls to the system', (tester) async {
    await player(tester, MiniKind.systemPip, const Size(220, 124));
    expect(pill, findsOneWidget);
    expect(tester.widget<Text>(primary).data, _target);
    expect(tester.widget<Text>(primary).maxLines, 1);
    expect(secondary, findsNothing);
    for (final control in [_key('mini-back'), _key('mini-close'), play, switchDanmaku, toggle]) {
      expect(control, findsNothing);
    }
  });

  scenario('wide captions follow line order, clear controls and pass taps to the surface', (tester) async {
    await player(tester);
    expect(tester.widget<Text>(primary).data, _target);
    expect(tester.widget<Text>(secondary).data, _source);
    await tester.runAsync(() => host.updatePreferences(host.preferences.copyWith(targetOnTop: false)));
    await frames(tester);
    expect(tester.widget<Text>(primary).data, _source);
    expect(tester.widget<Text>(secondary).data, _target);
    expect(switchDanmaku.hitTestable(), findsOneWidget);
    expect(tester.getRect(pill).bottom, lessThan(tester.getRect(switchDanmaku).top));
    final point = tester.getCenter(pill);
    expect(tester.getRect(_key('mini-surface')).contains(point), isTrue);
    await tester.tapAt(point);
    await frames(tester);
    expect(switchDanmaku.hitTestable(), findsNothing);
  });

  for (final (kind, size) in [(MiniKind.overlay, const Size(300, 170)), (MiniKind.desktop, const Size(380, 214))]) {
    scenario('${kind.name} displays captions above the translation toggle', (tester) async {
      await player(tester, kind, size);
      expect(tester.widget<Text>(primary).data, _target);
      expect(toggle.hitTestable(), findsOneWidget);
      expect(tester.getRect(pill).bottom, lessThan(tester.getRect(toggle).top));
    });
  }

  scenario('short window suppresses captions until center controls auto-hide', (tester) async {
    await player(tester, MiniKind.inApp, const Size(200, 120));
    expect(play.hitTestable(), findsOneWidget);
    expect(pill, findsNothing);
    await tester.pump(miniButtonsTimeout);
    await frames(tester);
    expect(play.hitTestable(), findsNothing);
    expect(pill, findsOneWidget);
    expect(tester.widget<Text>(primary).data, _target);
  });

  scenario('a different room controller cannot leak its active caption', (tester) async {
    await player(tester);
    expect(pill, findsOneWidget);
    final other = _Room(services, FakeDanmaku());
    try {
      await tester.runAsync(() => host.attachRoom(other));
      host.debugSetActiveCaptionForTest(_caption);
      await tester.pump();
      expect(host.attachedRoom, same(other));
      expect(host.activeCaption, isNotNull);
      expect(pill, findsNothing);
    } finally {
      await tester.runAsync(() => host.detachRoom(other));
      other.dispose();
      await other.session.dispose();
    }
  });

  scenario('caption preference hides the pill independently of translated danmaku', (tester) async {
    await player(tester);
    expect(pill, findsOneWidget);
    await tester.runAsync(() => settings.set(Settings.enablePipCaptions, false));
    await frames(tester);
    expect(pill, findsNothing);
    expect(settings.get(Settings.enablePipDanmakuTranslate), isTrue);
  });

  scenario('quick toggle controls both settings and disappears when translation is disabled', (tester) async {
    await player(tester, MiniKind.inApp, const Size(240, 170));
    expect(tester.getCenter(toggle).dy, tester.getCenter(switchDanmaku).dy);
    expect(pill, findsOneWidget);
    for (final enabled in [false, true]) {
      await tester.tap(toggle);
      await frames(tester);
      expect(settings.get(Settings.enablePipDanmakuTranslate), enabled);
      expect(settings.get(Settings.enablePipCaptions), enabled);
      expect(pill, enabled ? findsOneWidget : findsNothing);
    }
    await tester.runAsync(() => host.setEnabled(enabled: false));
    await tester.pump();
    expect(toggle, findsNothing);
  });

  scenario('PiP settings keep captions independent and expose translation only with danmaku', (tester) async {
    final captions = _key('danmaku-switch-pipCaptions');
    final translate = _key('danmaku-switch-pipDanmakuTranslate');
    final enable = _key('danmaku-switch-pip');
    await tester.runAsync(() => settings.set(Settings.enablePipDanmaku, false));
    await mount(tester, const SingleChildScrollView(child: PipDanmakuSettings()));
    expect(captions, findsOneWidget);
    expect(translate, findsNothing);
    await tester.tap(captions);
    await frames(tester);
    expect(settings.get(Settings.enablePipCaptions), isFalse);
    await tester.tap(enable);
    await frames(tester);
    expect(translate, findsOneWidget);
    await tester.tap(translate);
    await frames(tester);
    expect(settings.get(Settings.enablePipDanmakuTranslate), isFalse);
    await tester.tap(enable);
    await frames(tester);
    expect(translate, findsNothing);
    expect(captions, findsOneWidget);
  });
}
