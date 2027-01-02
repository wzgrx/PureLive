import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/remote_receiver/playback_remote_page.dart';
import 'package:pure_live/features/remote_receiver/remote_text_field.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/remote/playback_remote.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

import '../../support.dart';

final class _RealHttp extends HttpOverrides;

void main() {
  setUpAll(loadStrings);

  testWidgets(
    'rebuilt PlaybackRemotePage renders SettingsGroup cards, non-colliding fields, and always-visible Screen Share',
    (tester) async {
      tester.view
        ..physicalSize = const Size(420, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final strings = (await tester.runAsync(loadStrings))!;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              theme: const LiveTheme().light,
              home: const PlaybackRemotePage(route: RouteArgs(RoutePath.kPlaybackRemote)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Uses SettingsGroup cards instead of raw SwitchListTile prototype layout.
      expect(find.byType(SettingsGroup), findsAtLeastNWidgets(3));
      expect(find.byType(SwitchListTile), findsNothing);

      // Non-colliding vertical gaps between discover, address, code, and pair CTA.
      final discover = tester.getRect(find.byKey(const ValueKey('remote-control-discover')));
      final address = tester.getRect(find.byKey(const ValueKey('remote-control-address')));
      final code = tester.getRect(find.byKey(const ValueKey('remote-control-code')));
      final pair = tester.getRect(find.byKey(const ValueKey('remote-control-pair')));
      expect(address.top - discover.bottom, greaterThanOrEqualTo(8));
      expect(code.top - address.bottom, greaterThanOrEqualTo(8));
      expect(pair.top - code.bottom, greaterThanOrEqualTo(8));

      // Screen Share card is ALWAYS visible even while receiver switch is off.
      expect(find.byKey(const ValueKey('screen-share-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('screen-share-receive')), findsOneWidget);
      expect(find.byKey(const ValueKey('screen-share-capture')), findsOneWidget);
    },
  );

  testWidgets('rebuilt PlaybackRemotePage renders true 3x3 D-Pad and Media Transport bar when paired', (tester) async {
    await HttpOverrides.runWithHttpOverrides(() async {
      tester.view
        ..physicalSize = const Size(900, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final strings = (await tester.runAsync(loadStrings))!;

      final commands = <String>[];
      final target = RemotePlaybackTarget(
        available: () => true,
        snapshot: () => {
          'title': 'Test Room',
          'nick': 'Streamer',
          'paused': false,
          'volume': 0.65,
          'commands': const [
            'up',
            'down',
            'left',
            'right',
            'ok',
            'back',
            'home',
            'refresh',
            'previous',
            'play',
            'pause',
            'next',
            'fullscreen',
            'danmaku',
            'mute',
            'volume',
          ],
        },
        execute: (command, value) async {
          commands.add(command);
          return true;
        },
      );
      final receiver = PlaybackRemote()..register(target);
      await tester.runAsync(() => receiver.start(bind: InternetAddress.loopbackIPv4, discovery: false));
      addTearDown(() => tester.runAsync(receiver.stop));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              theme: const LiveTheme().light,
              home: const PlaybackRemotePage(route: RouteArgs(RoutePath.kPlaybackRemote)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('remote-control-address')), 'http://127.0.0.1:${receiver.port}');
      await tester.enterText(find.byKey(const ValueKey('remote-control-code')), receiver.code);
      await tester.tap(find.byKey(const ValueKey('remote-control-pair')));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byKey(const ValueKey('remote-control-dpad')), findsOneWidget);
      expect(find.byKey(const ValueKey('remote-control-media')), findsOneWidget);

      // True 3x3 directional pad geometry: up above ok above down; left left of ok left of right.
      final up = tester.getCenter(find.byKey(const ValueKey('remote-cmd-up')));
      final down = tester.getCenter(find.byKey(const ValueKey('remote-cmd-down')));
      final left = tester.getCenter(find.byKey(const ValueKey('remote-cmd-left')));
      final ok = tester.getCenter(find.byKey(const ValueKey('remote-cmd-ok')));
      final right = tester.getCenter(find.byKey(const ValueKey('remote-cmd-right')));
      expect(up.dy, lessThan(ok.dy));
      expect(down.dy, greaterThan(ok.dy));
      expect((up.dx - ok.dx).abs(), lessThan(2));
      expect((down.dx - ok.dx).abs(), lessThan(2));
      expect(left.dx, lessThan(ok.dx));
      expect(right.dx, greaterThan(ok.dx));
      expect((left.dy - ok.dy).abs(), lessThan(2));
      expect((right.dy - ok.dy).abs(), lessThan(2));

      // Primary OK button uses crisp onPrimary text over primary fill (never dark ink).
      final okText = find.descendant(of: find.byKey(const ValueKey('remote-cmd-ok')), matching: find.text('OK'));
      final okElement = tester.element(okText);
      expect(DefaultTextStyle.of(okElement).style.color, Theme.of(okElement).colorScheme.onPrimary);
      expect(tester.widget<Text>(okText).style, isNull);

      // Sending OK reaches the paired playback target.
      await tester.tap(find.byKey(const ValueKey('remote-cmd-ok')));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(commands, contains('ok'));
      // Dispose the page cleanly so disconnect() and HttpClient idle/request timers settle.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(seconds: 20));
    }, _RealHttp());
  });

  testWidgets('#399: RemoteTextField preserves obscureText in TV prompt and discards stale contextToken edits', (
    tester,
  ) async {
    final controller = TextEditingController(text: 's3cr3t');
    addTearDown(controller.dispose);
    final strings = (await tester.runAsync(loadStrings))!;
    var token = ('target-1', 1);

    await tester.pumpWidget(
      LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp(
          theme: const LiveTheme().dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
            child: child!,
          ),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Column(
                children: [
                  RemoteTextField(
                    fieldKey: const ValueKey('secret-field'),
                    controller: controller,
                    label: '密码输入',
                    prefixIcon: AppIcons.password,
                    obscureText: true,
                    trimOnCommit: false,
                    contextToken: token,
                  ),
                  TextButton(
                    key: const ValueKey('switch-token'),
                    onPressed: () => setState(() => token = ('target-2', 2)),
                    child: const Text('switch'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Browse row masks existing secret value and opens TvInputDialog with obscureText=true.
    expect(find.text('s3cr3t'), findsNothing);
    expect(find.text('••••••'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('secret-field')));
    await tester.pumpAndSettle();

    final dialogField = tester.widget<TextField>(find.byKey(const ValueKey('tv-text-input')));
    expect(dialogField.obscureText, isTrue);
    expect(dialogField.enableSuggestions, isFalse);
    expect(dialogField.autocorrect, isFalse);

    await tester.enterText(find.byKey(const ValueKey('tv-text-input')), 'new-secret');
    await tester.tap(find.byKey(const ValueKey('tv-input-confirm')));
    await tester.pumpAndSettle();
    expect(controller.text, 'new-secret');

    // If contextToken changes while prompt is open, neither controller text nor focus is touched.
    final oldSecret = TvTextInput.secretPrompt;
    addTearDown(() => TvTextInput.secretPrompt = oldSecret);
    final pendingPrompt = Completer<String?>();
    TvTextInput.secretPrompt = (
      context, {
      required title,
      hint = '',
      text = '',
      subtitle,
      numeric = false,
      suffix,
      maxLength,
    }) => pendingPrompt.future;
    await tester.tap(find.byKey(const ValueKey('secret-field')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('switch-token')));
    await tester.pump();
    pendingPrompt.complete('stale-edit');
    await tester.pumpAndSettle();
    expect(controller.text, 'new-secret');
  });
}
