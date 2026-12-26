import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/tv_router.dart';
import 'package:pure_live/tv/home/tv_home_page.dart';
import 'package:pure_live/tv/tv_app.dart';

import '../support.dart';

Future<void> _sendNativeBack() async {
  const codec = StandardMethodCodec();
  final data = codec.encodeMethodCall(const MethodCall('backInvoked'));
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
    'pure_live/predictive_back',
    data,
    (_) {},
  );
}

void _sendHardwareBack(ui.KeyEventType type, Duration timeStamp) {
  // Dispatching synthetic hardware KeyData in tests requires keyEventManager.
  // ignore: deprecated_member_use
  ServicesBinding.instance.keyEventManager.handleKeyData(
    ui.KeyData(
      timeStamp: timeStamp,
      type: type,
      physical: PhysicalKeyboardKey.browserBack.usbHidUsage,
      logical: LogicalKeyboardKey.goBack.keyId,
      character: null,
      synthesized: false,
    ),
  );
}

void main() {
  setUpAll(loadStrings);

  setUp(() {
    RoomBackChannel.instance.reset();
    AppNavigator.router = null;
  });

  tearDown(() {
    RoomBackChannel.instance.reset();
    AppNavigator.router = null;
  });

  test('#357: RoomBackChannel deduplicates key + native back within window and drops key repeats', () async {
    var now = const Duration(seconds: 10);
    var calls = 0;
    RoomBackChannel.instance.clock = () => now;
    final holder = Object();
    await RoomBackChannel.instance.hold(holder, () async => calls++);

    // Hardware key Back arrives first -> consumes once; trailing native backInvoked within 40ms is ignored.
    expect(RoomBackChannel.instance.claimKeyBack(), isTrue);
    now += const Duration(milliseconds: 40);
    await _sendNativeBack();
    expect(calls, 0, reason: 'native backInvoked right after key back must be suppressed');

    // After duplicateWindow elapses, a genuine native backInvoked runs once, and immediate duplicate is ignored.
    now += const Duration(milliseconds: 200);
    await _sendNativeBack();
    expect(calls, 1);
    now += const Duration(milliseconds: 30);
    await _sendNativeBack();
    expect(calls, 1, reason: 'duplicate native backInvoked within window must be ignored');
    expect(RoomBackChannel.instance.claimKeyBack(), isFalse, reason: 'trailing key back after native back suppressed');

    // handleKeyBack ignores KeyUpEvent and swallows KeyRepeatEvent without firing onBack.
    var handled = 0;
    final repeat = KeyRepeatEvent(
      physicalKey: PhysicalKeyboardKey.browserBack,
      logicalKey: LogicalKeyboardKey.goBack,
      timeStamp: now,
    );
    expect(RoomBackChannel.instance.handleKeyBack(repeat, () => handled++), KeyEventResult.handled);
    expect(handled, 0);

    // Next genuine key press after duplicateWindow runs normally.
    now += const Duration(milliseconds: 200);
    final down = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.browserBack,
      logicalKey: LogicalKeyboardKey.goBack,
      timeStamp: now,
    );
    expect(RoomBackChannel.instance.handleKeyBack(down, () => handled++), KeyEventResult.handled);
    expect(handled, 1);

    await RoomBackChannel.instance.release(holder);
  });

  testWidgets(
    '#357: TV Home, secondary page, and exit dialog step back strictly once per physical Back press',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      const channel = MethodChannel('pure_live/predictive_back');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

      final services = (await tester.runAsync(() async {
        final s = await testServices();
        await s.store.meta.set(TvHomePage.noticeKey, '1');
        return s;
      }))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(services.close);
      });

      var now = const Duration(seconds: 1);
      RoomBackChannel.instance.clock = () => now;

      final router = buildTvRouter();
      AppNavigator.router = router;
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp.router(
            theme: const LiveTheme().dark,
            routerConfig: router,
            builder: (_, child) => TvAppFrame(child: child!),
          ),
        ),
      );
      Future<void> settleFrames() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      await settleFrames();

      // Also hold RoomBackChannel as Android TV Home does (test environment runs on Linux host).
      final holder = Object();
      await RoomBackChannel.instance.hold(holder, () async {
        final nav = AppNavigator.navigatorContext;
        if (nav != null) await Navigator.maybePop(nav);
      });
      addTearDown(() => RoomBackChannel.instance.release(holder));

      // 1. Secondary page stack: Home -> Level 1 -> Level 2.
      final nav = Navigator.of(AppNavigator.navigatorContext!)
        ..push<void>(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('tv-level-1'))));
      await settleFrames();
      nav.push<void>(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('tv-level-2'))));
      await settleFrames();
      expect(find.text('tv-level-2'), findsOneWidget);

      // Simulate Android 9 Sony TV delivering BOTH hardware goBack key AND onBackPressed backInvoked.
      _sendHardwareBack(ui.KeyEventType.down, now);
      now += const Duration(milliseconds: 20);
      await _sendNativeBack();
      _sendHardwareBack(ui.KeyEventType.up, now);
      await settleFrames();

      // Must pop strictly ONE page (Level 2 -> Level 1, NOT straight to Home).
      expect(find.text('tv-level-2'), findsNothing);
      expect(find.text('tv-level-1'), findsOneWidget);

      // 2. Next press (after duplicateWindow) pops Level 1 -> Home.
      now += const Duration(milliseconds: 250);
      _sendHardwareBack(ui.KeyEventType.down, now);
      now += const Duration(milliseconds: 20);
      await _sendNativeBack();
      _sendHardwareBack(ui.KeyEventType.up, now);
      await settleFrames();
      expect(find.text('tv-level-1'), findsNothing);

      // 3. On Home (menu focused): one Back press + duplicate backInvoked opens exit dialog and KEEPS it open.
      now += const Duration(milliseconds: 250);
      _sendHardwareBack(ui.KeyEventType.down, now);
      now += const Duration(milliseconds: 20);
      await _sendNativeBack();
      _sendHardwareBack(ui.KeyEventType.up, now);
      await settleFrames();
      expect(find.text(i18n('tv_exit_title')), findsOneWidget, reason: 'exit dialog must stay open, not flash away');

      // 4. Another genuine Back press dismisses ONLY the exit dialog.
      now += const Duration(milliseconds: 250);
      _sendHardwareBack(ui.KeyEventType.down, now);
      now += const Duration(milliseconds: 20);
      await _sendNativeBack();
      _sendHardwareBack(ui.KeyEventType.up, now);
      await settleFrames();
      expect(find.text(i18n('tv_exit_title')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('#357: MainActivity.kt tracks (deviceId, downTime), ignores repeats, and deduplicates onBackPressed', () {
    final kotlin = File('android/app/src/main/kotlin/com/mystyle/purelive/MainActivity.kt').readAsStringSync();
    expect(kotlin, contains('override fun dispatchKeyEvent(event: KeyEvent)'));
    expect(kotlin, contains('event.repeatCount > 0'));
    expect(kotlin, contains('activeBackDeviceId'));
    expect(kotlin, contains('activeBackDownTime'));
    expect(kotlin, contains('lastHandledBackDeviceId'));
    expect(kotlin, contains('lastHandledBackDownTime'));
    expect(kotlin, contains('BACK_DEDUP_WINDOW_MS'));
  });
}
