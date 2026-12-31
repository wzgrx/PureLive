import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/remote_receiver/playback_remote_page.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/remote/playback_remote.dart';
import 'package:pure_live/shared/remote/remote_web.dart';
import 'package:pure_live/tv/room/tv_room_follow_remote.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';
import 'tv_follow_test_support.dart';

final class _RealHttp extends HttpOverrides;

LiveRoom _room(String id, String nick) =>
    LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: nick, title: 'Room $id', liveStatus: LiveStatus.offline);

void main() {
  setUpAll(loadStrings);

  testWidgets('TvRoomFollowCoordinator guards pre-first-frame race, logs errors, and confirms + undoes unfollow', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    final strings = (await tester.runAsync(loadStrings))!;
    final first = _room('1', '主播一');
    final target = _room('2', '主播二');
    final last = _room('3', '主播三');
    await tester.runAsync(() async {
      await services.store.follows.add(first);
      await services.store.follows.add(target);
      await services.store.follows.add(last);
    });

    final stream = StreamController<bool>();
    final coordinator = TvRoomFollowCoordinator(store: services.store, watchContains: (_) => stream.stream)
      ..sync(target);
    final session = fakeSession(FakeEngine());
    addTearDown(stream.close);
    addTearDown(coordinator.dispose);
    addTearDown(() => tester.runAsync(session.dispose));

    final host = GlobalKey();
    final remoteTarget = buildTvRoomRemoteTarget(
      available: () => true,
      room: () => target,
      session: () => session,
      refresh: () async {},
      volume: (_) async {},
      onKey: (_) async => true,
      onToggleDanmaku: () async => true,
      follow: coordinator,
      onSetFollow: ({required desired, required asyncConfirm}) =>
          coordinator.setFollowed(host.currentContext!, room: target, desired: desired, asyncConfirm: asyncConfirm),
    );

    await tester.pumpWidget(
      LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp(
          theme: const LiveTheme().dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
            child: LiveIslandHost(child: child!),
          ),
          home: TvTheme(
            palette: TvPalette.of(const LiveTheme().dark.colorScheme),
            child: Scaffold(key: host),
          ),
        ),
      ),
    );

    // Pre-first-frame: follow state is unloaded, so both UI and LAN remote refuse mutation.
    expect(coordinator.loaded, isFalse);
    expect(coordinator.canToggle, isFalse);
    expect(remoteTarget.snapshot()['followReady'], isFalse);
    expect(await coordinator.setFollowed(host.currentContext!, room: target, desired: false), isFalse);
    expect(await coordinator.setFollowed(host.currentContext!, room: target, desired: true), isFalse);
    expect(await remoteTarget.execute('follow', 0), isFalse);
    expect(await remoteTarget.execute('follow', 1), isFalse);
    expect(await tester.runAsync(() => services.store.follows.contains(target)), isTrue);

    // Stream errors are caught via onError without throwing unhandled zone exceptions.
    stream.addError(StateError('transient follow watch error'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(coordinator.loaded, isFalse);

    // Once initial emission arrives, desired=true is a safe no-op that never unfollows.
    stream.add(true);
    await tester.pump();
    expect(coordinator.loaded, isTrue);
    expect(coordinator.followed, isTrue);
    expect(remoteTarget.snapshot()['followReady'], isTrue);
    expect(await coordinator.setFollowed(host.currentContext!, room: target, desired: true), isTrue);
    expect(await tester.runAsync(() => services.store.follows.contains(target)), isTrue);

    expect(await remoteTarget.execute('follow', null), isFalse);
    expect(await remoteTarget.execute('follow', 0.5), isFalse);
    expect(await remoteTarget.execute('follow', 1), isTrue);
    expect(coordinator.busy, isFalse);
    stream.addError(StateError('lost membership'));
    await tester.pump();
    expect(remoteTarget.snapshot()['followReady'], isFalse);
    expect(await remoteTarget.execute('follow', 0), isFalse);
    stream.add(true);
    await tester.pump();

    // LAN remote unfollow returns immediately, opens TV confirm, and blocks concurrent calls.
    expect(await remoteTarget.execute('follow', 0), isTrue);
    expect(coordinator.busy, isTrue);
    expect(remoteTarget.snapshot()['followReady'], isFalse);
    expect(await remoteTarget.execute('follow', 0), isFalse);
    expect(await remoteTarget.execute('follow', 1), isFalse);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-confirm-no')), findsOneWidget);
    expect(await tester.runAsync(() => services.store.follows.contains(target)), isTrue);

    // Cancel preserves follow.
    await tester.tap(find.byKey(const ValueKey('tv-confirm-no')));
    await tester.pumpAndSettle();
    expect(coordinator.busy, isFalse);
    expect(await tester.runAsync(() => services.store.follows.contains(target)), isTrue);

    // Confirm removes follow and shows undo toast restoring the exact list position.
    expect(await remoteTarget.execute('follow', 0), isTrue);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tv-confirm-yes')));
    await waitForMembership(tester, services.store, target, expected: false);
    await waitForChange(tester, coordinator, () => !coordinator.busy);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-toast-action')), findsOneWidget);

    // A second client still showing Followed cannot accidentally add it back.
    expect(await remoteTarget.execute('follow', 0), isTrue);
    expect(await tester.runAsync(() => services.store.follows.contains(target)), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await waitForMembership(tester, services.store, target, expected: true);
    final restored = (await tester.runAsync(services.store.follows.all))!;
    expect(restored.map((r) => r.roomId).toList(), [first.roomId, target.roomId, last.roomId]);

    stream.add(true);
    await tester.pump();
    expect(await remoteTarget.execute('follow', 0), isTrue);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tv-confirm-yes')));
    await waitForChange(tester, coordinator, () => !coordinator.busy);
    await tester.pump(const Duration(milliseconds: 3999));
    expect(find.byKey(const ValueKey('app-toast-action')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byKey(const ValueKey('app-toast-action')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pending write stays locked across a room switch and cannot update the new room', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    final first = _room('10', 'First');
    final second = _room('20', 'Second');
    final a = StreamController<bool>(sync: true);
    final b = StreamController<bool>(sync: true);
    addTearDown(a.close);
    addTearDown(b.close);
    final follow = TvRoomFollowCoordinator(
      store: services.store,
      watchContains: (room) => room.hasSameIdentity(first) ? a.stream : b.stream,
    )..sync(first);
    addTearDown(follow.dispose);
    final host = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: Scaffold(key: host)));
    a.add(false);
    var resumes = 0;
    final writing = follow.setFollowed(
      host.currentContext!,
      room: first,
      desired: true,
      onResumeTimeout: () => resumes++,
    );
    expect(follow.busy, isTrue);
    follow.sync(second);
    expect(follow.loaded, isFalse);
    b.add(false);
    expect(follow.canToggle, isFalse);
    final blocked = follow.setFollowed(host.currentContext!, room: second, desired: true);
    await waitForChange(tester, follow, () => !follow.busy);
    expect(await writing, isTrue);
    expect(await blocked, isFalse);
    expect(follow.canToggle, isTrue);
    expect(follow.followed, isFalse);
    expect(resumes, 0);
    expect(await tester.runAsync(() => services.store.follows.contains(second)), isFalse);
  });

  testWidgets('unmounting a room cancels only its own prompt and never resumes its controls', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    final room = _room('7', 'Room 7');
    await tester.runAsync(() => services.store.follows.add(room));
    final stream = StreamController<bool>();
    addTearDown(stream.close);
    final coordinator = TvRoomFollowCoordinator(store: services.store, watchContains: (_) => stream.stream)..sync(room);
    final host = ValueNotifier<bool>(true);
    addTearDown(host.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      LiveUiScope(
        config: LiveUiConfig(strings: currentStrings!.ui),
        child: MaterialApp(
          navigatorKey: navigator,
          home: ValueListenableBuilder<bool>(
            valueListenable: host,
            builder: (_, visible, _) => visible ? const Scaffold() : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    stream.add(true);
    await tester.pump();
    var resumes = 0;
    final question = coordinator.setFollowed(
      tester.element(find.byType(Scaffold)),
      room: room,
      desired: false,
      onResumeTimeout: () => resumes++,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-confirm-no')), findsOneWidget);
    final other = navigator.currentState!.push<void>(
      MaterialPageRoute<void>(builder: (_) => const Text('Other route')),
    );
    await tester.pumpAndSettle();
    host.value = false;
    coordinator.dispose();
    await tester.pumpAndSettle();
    expect(await question, isFalse);
    expect(find.text('Other route'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await other;
    expect(find.byKey(const ValueKey('tv-confirm-no')), findsNothing);
    expect(coordinator.canToggle, isFalse);
    expect(resumes, 0);
    expect(await tester.runAsync(() => services.store.follows.contains(room)), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PlaybackRemotePage and web remote expose Follow state, readiness, and command', (tester) async {
    final html = remoteControlHtml();
    expect(html, allOf(contains("command('follow',followed?0:1)"), contains('"followed"'), contains('followReady')));
    await HttpOverrides.runWithHttpOverrides(() async {
      tester.view
        ..physicalSize = const Size(900, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final strings = (await tester.runAsync(loadStrings))!;

      var followed = false;
      var followReady = false;
      final desired = <double?>[];
      final target = RemotePlaybackTarget(
        available: () => true,
        snapshot: () => {
          'title': 'Offline Room',
          'nick': 'Streamer',
          'paused': false,
          'volume': 0.5,
          'followed': followed,
          'followReady': followReady,
          'commands': const ['up', 'down', 'left', 'right', 'ok', 'back', 'home', 'refresh', 'follow'],
        },
        execute: (command, value) async {
          if (command == 'follow') {
            desired.add(value);
            followed = value == 1;
          }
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

      final followBtn = find.byKey(const ValueKey('remote-cmd-follow'));
      await pumpUntilReady(tester, () => followBtn.evaluate().isNotEmpty);
      expect(tester.widget<OutlinedButton>(followBtn).onPressed, isNull);

      followReady = true;
      await tester.tap(find.byKey(const ValueKey('remote-cmd-refresh')));
      await pumpUntilReady(tester, () => tester.widget<OutlinedButton>(followBtn).onPressed != null);

      await tester.tap(followBtn);
      await pumpUntilReady(
        tester,
        () => find.descendant(of: followBtn, matching: find.text(i18n('followed'))).evaluate().isNotEmpty,
      );
      expect(desired, [1]);
      await tester.tap(followBtn);
      await pumpUntilReady(tester, () => tester.widget<Widget>(followBtn) is OutlinedButton);
      expect(desired, [1, 0]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(pumpEventQueue);
      await tester.runAsync(receiver.stop);
      await tester.pump(const Duration(seconds: 20));
    }, _RealHttp());
  });
}
