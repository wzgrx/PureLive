import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/danmaku/connection_health.dart';
import 'package:pure_live/shared/danmaku/connection_settings.dart';
import 'package:pure_live/shared/danmaku/managed_connection.dart';
import 'package:pure_live/shared/settings/settings_text_presenter.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';

import '../../qa_capture.dart';
import '../../support.dart';

final class _Protocol implements DanmakuConnection {
  Error? connectError;
  final controller = StreamController<DanmakuEvent>.broadcast(sync: true);
  @override
  DanmakuStatus status = DanmakuStatus.idle;
  @override
  Stream<DanmakuEvent> get events => controller.stream;
  @override
  bool get isConnected => status == DanmakuStatus.connected;
  @override
  Duration get heartbeatInterval => const Duration(seconds: 45);
  @override
  void heartbeat() {}
  @override
  Future<void> connect(Object? args) async {
    if (connectError case final error?) throw error;
    status = DanmakuStatus.connected;
    controller.add(const DanmakuReady());
  }

  @override
  Future<void> close() async {
    status = DanmakuStatus.idle;
  }
}

typedef _Fixture = ({
  AppServices services,
  DanmakuConnectionHub hub,
  ManagedDanmakuConnection connection,
  List<_Protocol> protocols,
});
Future<_Fixture> _pump(
  WidgetTester tester, {
  double width = 393,
  double height = 852,
  double scale = 1,
  bool enabled = false,
  bool active = false,
  bool tv = false,
  bool Function()? failConnect,
  Future<String?> Function(BuildContext, {required String title, required String initial, int? maxLength})? prompt,
}) async {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(() async {
    await services.store.settings.set(Settings.danmakuConnectionManaged, enabled);
    await services.store.settings.set(Settings.danmakuConnectionRetryEnabled, enabled);
    await services.store.settings.set(Settings.danmakuConnectionDailyEnabled, enabled);
  });
  final hub = DanmakuConnectionHub();
  final protocols = <_Protocol>[];
  final connection = ManagedDanmakuConnection(
    platform: 'douyu',
    settings: services.store.settings,
    hub: hub,
    factory: () {
      final inner = _Protocol();
      if (failConnect?.call() ?? false) inner.connectError = ArgumentError('SYNTHETIC_ONLY');
      protocols.add(inner);
      return inner;
    },
  );
  final registry = DanmakuRegistry({'douyu': () => connection});
  attachDanmakuConnectionHub(registry, hub);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await connection.close();
      await services.close();
    });
  });
  if (active) await tester.runAsync(() => connection.connect('SYNTHETIC_PRIVATE_ARGUMENT_NOT_FOR_UI'));
  Widget content = Scaffold(body: ListView(children: const [DanmakuConnectionSettings()]));
  if (prompt != null) content = SettingsTextPresenter(prompt: prompt, child: content);
  if (tv) content = TvSettingsStyle(child: content);
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services), danmakuProvider.overrideWithValue(registry)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: const LiveTheme().light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
              navigationMode: tv ? NavigationMode.directional : NavigationMode.traditional,
            ),
            child: child!,
          ),
          home: content,
        ),
      ),
    );
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  return (services: services, hub: hub, connection: connection, protocols: protocols);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  // Finish the field's pending showOnScreen before scrolling the next
  // action. Otherwise its late scroll animation can temporarily ignore taps.
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(finder);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStrings);
  setUp(() {
    WidgetController.hitTestWarningShouldBeFatal = true;
    addTearDown(() => WidgetController.hitTestWarningShouldBeFatal = false);
  });
  testWidgets('default off keeps subordinate settings disabled and an active connection stays visible', (tester) async {
    final f = await _pump(tester, active: true, height: 2400);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('danmaku-switch-connectionManaged'))).value, isFalse);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('danmaku-switch-connectionRetry'))).onChanged, isNull);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.textContaining('SYNTHETIC_PRIVATE_ARGUMENT'), findsNothing);
    await _tap(tester, find.text('立即重连'));
    expect(f.protocols, hasLength(2), reason: 'Manual action remains available while automatic policy is off');
    expect(find.textContaining('最近未收到消息不代表断线'), findsOneWidget);
  });
  testWidgets('bounded numeric input rejects zero and saves a nonpreset retry interval', (tester) async {
    final f = await _pump(tester, enabled: true);
    await _tap(tester, find.byKey(const ValueKey('danmaku-number-connectionRetrySeconds')));
    final input = find.byType(TextField);
    expect(input, findsOneWidget);
    await tester.enterText(input, '0');
    await _tap(tester, find.byKey(const ValueKey('settings-number-save')));
    expect(find.byType(TextField), findsOneWidget);
    expect(f.services.store.settings.get(Settings.danmakuConnectionRetrySeconds), 15);
    await tester.enterText(input, '7');
    await _tap(tester, find.byKey(const ValueKey('settings-number-save')));
    expect(f.services.store.settings.get(Settings.danmakuConnectionRetrySeconds), 7);
    expect(find.byType(TextField), findsNothing);
  });
  testWidgets('daily presenter validates 24-hour HH:mm and persists a minute of day', (tester) async {
    final answers = ['25:99', '21:30'];
    final titles = <String>[];
    final f = await _pump(
      tester,
      enabled: true,
      prompt: (_, {required title, required initial, maxLength}) async {
        titles.add(title);
        return answers.removeAt(0);
      },
    );
    await _tap(tester, find.widgetWithText(TextButton, '00:00'));
    expect(titles, hasLength(2));
    expect(titles.every((s) => s.contains('HH:mm')), isTrue);
    expect(f.services.store.settings.get(Settings.danmakuConnectionDailyMinute), 1290);
  });
  testWidgets('a later successful manual action clears the previous generic failure', (tester) async {
    var fail = false;
    await _pump(tester, active: true, height: 2400, failConnect: () => fail);
    fail = true;
    await _tap(tester, find.text('立即重连'));
    expect(find.text('操作未完成，请稍后重试'), findsOneWidget);
    expect(find.textContaining('SYNTHETIC_ONLY'), findsNothing);
    fail = false;
    await _tap(tester, find.text('立即重连'));
    expect(find.text('操作未完成，请稍后重试'), findsNothing);
    expect(find.text('已连接'), findsOneWidget);
  });
  for (final sample in [
    (name: 'phone', width: 393.0, height: 852.0, scale: 1.0, tv: false),
    (name: 'landscape', width: 740.0, height: 320.0, scale: 2.0, tv: false),
    (name: 'tv', width: 960.0, height: 540.0, scale: 2.0, tv: true),
  ]) {
    testWidgets('connection visual QA ${sample.name}', (tester) async {
      await _pump(
        tester,
        width: sample.width,
        height: sample.height,
        scale: sample.scale,
        enabled: true,
        active: true,
        tv: sample.tv,
      );
      await captureQaFrame(tester, 'issue326-${sample.name}-settings');
      if (!sample.tv) {
        await _tap(tester, find.byKey(const ValueKey('danmaku-number-connectionRetrySeconds')));
        if (sample.name == 'landscape') {
          tester.view.viewInsets = const FakeViewPadding(bottom: 120);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
        }
        await tester.enterText(find.byType(TextField), '0');
        await _tap(tester, find.byKey(const ValueKey('settings-number-save')));
        expect(find.byType(TextField).hitTestable(), findsOneWidget);
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.decoration?.errorText, isNotNull, reason: 'The Save action must actually validate zero');
        expect(
          find.text(field.decoration!.errorText!).hitTestable(),
          findsOneWidget,
          reason: 'The current range error must be visible',
        );
        expect(tester.takeException(), isNull);
        await captureQaFrame(tester, 'issue326-${sample.name}-invalid-input');
      } else {
        await tester.ensureVisible(find.text('立即重连'));
        await tester.pump(const Duration(seconds: 1));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(find.text('立即重连').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureQaFrame(tester, 'issue326-tv-health');
      }
    });
  }
}
