import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/commands.dart';
import 'package:pure_live/app/desktop/close_dialog.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/desktop/mac_menu_bar.dart';
import 'package:pure_live/app/desktop/mini_window.dart';
import 'package:pure_live/app/desktop/title_bar.dart';
import 'package:pure_live/app/desktop/tray.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/background/custom_background.dart';

import '../support.dart';

final class _FakeControls implements WindowControls {
  final List<String> calls = [];

  @override
  Future<void> minimize() async => calls.add('minimize');

  @override
  Future<void> maximize() async {
    calls.add('maximize');
    DesktopWindow.maximized.value = true;
  }

  @override
  Future<void> restore() async {
    calls.add('restore');
    DesktopWindow.maximized.value = false;
  }

  @override
  Future<void> showSystemMenu() async => calls.add('menu');

  @override
  Future<void> startDragging() async => calls.add('drag');
}

final class _FakeRoom implements RoomCommands {
  final List<String> calls = [];

  @override
  Future<void> togglePlay() async => calls.add('play');

  @override
  Future<void> refresh() async => calls.add('refresh');

  @override
  void toggleFullScreen() => calls.add('fullscreen');

  @override
  void toggleWindowFullScreen() => calls.add('window');

  @override
  Future<void> toggleDanmaku() async => calls.add('danmaku');

  @override
  void danmakuSettings() => calls.add('danmaku settings');

  @override
  Future<void> toggleAudioOnly() async => calls.add('audio');

  @override
  void volume() => calls.add('volume');

  @override
  void record() => calls.add('record');
}

String _keys(MenuSerializableShortcut? shortcut) {
  if (shortcut is! SingleActivator) return '';
  return '${shortcut.control ? '⌃' : ''}${shortcut.alt ? '⌥' : ''}${shortcut.shift ? '⇧' : ''}${shortcut.meta ? '⌘' : ''}${shortcut.trigger.keyLabel}';
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<TestGesture> _hover(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(mouse.removePointer);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(tester.getCenter(target));
  await tester.pump();
  return mouse;
}

Future<_FakeControls> _pumpWindow(WidgetTester tester, {ThemeMode mode = ThemeMode.light}) async {
  tester.view
    ..physicalSize = const Size(1280, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controls = _FakeControls();
  DesktopWindow.controls = controls;
  DesktopWindow.maximized.value = false;
  DesktopWindow.resizing.value = null;
  DesktopWindow.alwaysOnTop.value = false;
  DesktopWindow.fullScreen.value = false;
  DesktopWindow.mini.value = false;
  addTearDown(() {
    DesktopWindow.controls = null;
    DesktopWindow.alwaysOnTop.value = false;
    DesktopWindow.fullScreen.value = false;
    DesktopWindow.mini.value = false;
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: const LiveTheme().light,
      darkTheme: const LiveTheme().dark,
      themeMode: mode,
      navigatorObservers: [liveRouteObserver],
      builder: (context, child) => DesktopFrame(enabled: true, child: child!),
      home: const Scaffold(body: Text('page')),
    ),
  );
  await tester.pumpAndSettle();
  return controls;
}

void main() {
  setUpAll(() async => currentStrings = await loadStrings());

  group('Wave 1 Desktop Chrome (DS-093, DS-094, DS-095, DS-096, DS-098)', () {
    testWidgets('compact 40 px DesktopTitleBar, Windows #E81123 vs Linux neutral circular close hover, FocusRing pin', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await _pumpWindow(tester);
        expect(tester.getRect(_key('title-bar')), const Rect.fromLTWH(0, 0, 1280, 40));
        final winMouse = await _hover(tester, _key('title-bar-close'));
        final box = tester.widget<Container>(
          find.descendant(of: _key('title-bar-close'), matching: find.byType(Container)).first,
        );
        expect((box.decoration! as BoxDecoration).color, WindowButtonColors.closeHover);
        expect(find.descendant(of: _key('title-bar-icon'), matching: find.byType(FocusRing)), findsOneWidget);
        if (DesktopWindow.canPin) {
          expect(find.descendant(of: _key('title-bar-pin'), matching: find.byType(FocusRing)), findsOneWidget);
          await tester.tap(_key('title-bar-pin'));
          await tester.pump();
          expect(DesktopWindow.alwaysOnTop.value, isTrue);
        }
        await winMouse.removePointer();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await _pumpWindow(tester);
        final linuxMouse = await _hover(tester, _key('title-bar-close'));
        final box = tester.widget<Container>(
          find.descendant(of: _key('title-bar-close'), matching: find.byType(Container)).first,
        );
        final dec = box.decoration! as BoxDecoration;
        expect(dec.color, isNot(WindowButtonColors.closeHover));
        expect(dec.borderRadius, AppRadii.pill);
        await linuxMouse.removePointer();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('auto-switches to Dark Theater #0F1116 on LivePlay/MultiView and FrostedSurface on CustomBackground', (
      tester,
    ) async {
      await _pumpWindow(tester);
      expect(tester.widget<Material>(_key('title-bar')).color, LiveColorTokens.lightPaper.canvas);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator).last)
        ..push(
          MaterialPageRoute<void>(
            settings: RouteSettings(
              name: RoutePath.kLivePlay,
              arguments: LiveRoom(platform: 'bilibili', roomId: '1', nick: '晚风'),
            ),
            builder: (_) => const Scaffold(body: Text('room')),
          ),
        );
      await tester.pumpAndSettle();
      expect(tester.widget<Material>(_key('title-bar')).color, LiveColorTokens.darkTheater.canvas);
      expect(tester.widget<Text>(find.text('纯粹直播')).style!.color, LiveColorTokens.darkTheater.ink);

      navigator.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: RoutePath.kMultiview),
          builder: (_) => const Scaffold(body: Text('multiview')),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Material>(_key('title-bar')).color, LiveColorTokens.darkTheater.canvas);

      navigator
        ..pop()
        ..pop();
      await tester.pumpAndSettle();
      expect(tester.widget<Material>(_key('title-bar')).color, LiveColorTokens.lightPaper.canvas);

      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      await tester.runAsync(
        () => services.store.settings.set(Settings.customBackground, {'kind': 'color', 'color': 0xff224466}),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().light,
            navigatorObservers: [liveRouteObserver],
            builder: (context, child) => CustomBackgroundFrame(child: DesktopFrame(enabled: true, child: child!)),
            home: const Scaffold(body: Text('page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_key('title-bar-frosted'), findsOneWidget);
      expect(find.descendant(of: _key('title-bar-frosted'), matching: find.byType(BackdropFilter)), findsOneWidget);
    });

    testWidgets('MacTitleBar is 38 px and frameless desktop MiniWindow draws 1 px outer rim', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await _pumpWindow(tester);
        expect(tester.getRect(_key('mac-title-bar')), const Rect.fromLTWH(0, 0, 1280, 38));
        DesktopWindow.mini.value = true;
        await tester.pump();
        expect(_key('mac-title-bar'), findsNothing);
        expect(_key('desktop-mini-window-rim'), findsOneWidget);
        final rim = tester.widget<DecoratedBox>(_key('desktop-mini-window-rim')).decoration as BoxDecoration;
        expect(rim.border!.top.color, MiniWindowFrame.rimColor);
        expect(rim.border!.top.width, 1);
      } finally {
        DesktopWindow.mini.value = false;
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('CloseWindowDialog & showQuitWhileRecordingDialog use AppModalDialog + StatusBanner(recording)', (
      tester,
    ) async {
      final answer = Completer<CloseChoice?>();
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () async =>
                        answer.complete(await showCloseWindowDialog(context, tray: true, recording: 2)),
                    child: const Text('close'),
                  ),
                  TextButton(
                    onPressed: () => unawaited(showQuitWhileRecordingDialog(context, recording: 1)),
                    child: const Text('quit'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('close'));
      await tester.pumpAndSettle();
      expect(find.byType(AppModalDialog), findsOneWidget);
      expect(find.byType(StatusBanner), findsOneWidget);
      expect(find.text('正在录制 2 个直播间'), findsOneWidget);
      expect(find.text(withoutOrphan('退出会停止录制，已经录下的部分会保存。')), findsOneWidget);
      final hint = tester.widget<Text>(_key('close-hint'));
      expect(hint.style!.fontSize, greaterThanOrEqualTo(14));
      await tester.tap(_key('close-minimize'));
      await tester.pumpAndSettle();
      expect(await answer.future, (action: CloseAction.minimize, remember: false));

      await tester.tap(find.text('quit'));
      await tester.pumpAndSettle();
      expect(find.byType(AppModalDialog), findsOneWidget);
      expect(find.byType(StatusBanner), findsOneWidget);
      await tester.tap(_key('quit-confirm'));
      await tester.pumpAndSettle();
    });

    test('DS-096 & DS-095: Win/Linux tray recording-center parity & MacMenuBar playback shortcuts', () {
      expect(trayMenuRows(recording: 2), [
        TrayRow.recording,
        TrayRow.recordCenter,
        TrayRow.separator,
        TrayRow.window,
        TrayRow.separator,
        TrayRow.exit,
      ]);
      expect(trayMenuRows(recording: 0), [TrayRow.window, TrayRow.separator, TrayRow.exit]);

      final room = _FakeRoom();
      final playback = [
        for (final item in (macMenus(room: room)[4] as PlatformMenu).menus)
          if (item is PlatformMenuItemGroup) ...item.members else item,
      ];
      expect(
        [for (final item in playback) '${item.label} ${_keys(item.shortcut)}'.trim()],
        ['播放 / 暂停 ⌘P', '刷新 ⌘R', '音量 ⇧⌘M', '显示弹幕 ⌘D', '弹幕设置 ⇧⌘D', '纯音频模式 ⇧⌘A', '录制 ⇧⌘R', '全屏 ⇧⌘F', '窗口内全屏 ⌥⌘F'],
      );
      for (final item in playback) {
        item.onSelected!();
      }
      expect(room.calls, hasLength(9));
    });
  });
}
