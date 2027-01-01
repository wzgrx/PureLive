import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/remote/application_remote.dart';
import 'package:pure_live/shared/remote/remote_client.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';
import 'tv_follow_test_support.dart';

final class _RealHttp extends HttpOverrides;

final class _OfflineSite extends FakeSite {
  new(this.rooms) : super(rooms.first) {
    qualities = const [];
  }

  final List<LiveRoom> rooms;
  Completer<void>? nextDetail;
  LiveRoom? resolved;

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    detailCalls++;
    final pending = nextDetail;
    nextDetail = null;
    if (pending != null && !pending.isCompleted) pending.complete();
    return resolved ?? rooms.firstWhere((r) => r.roomId == roomId, orElse: () => rooms.first);
  }
}

LiveRoom _offlineRoom(String id, {String nick = '主播'}) => LiveRoom(
  platform: SiteIds.bilibili,
  roomId: id,
  nick: nick,
  title: 'Room $id',
  area: '英雄联盟',
  liveStatus: LiveStatus.offline,
  danmakuData: 'args-$id',
);

Key? _focusedButtonKey() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvButton>()?.key;

Key? _focusedOptionKey() =>
    FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvOptionRow>()?.key;

Future<void> _moveFocus(WidgetTester tester, LogicalKeyboardKey key, bool Function() reached, {int max = 6}) async {
  for (var i = 0; i < max && !reached(); i++) {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }
}

Future<({AppServices services, _OfflineSite site, List<LiveRoom> rooms, TvLivePlayPageState page})> _pumpOfflineTvRooms(
  WidgetTester tester, {
  List<LiveRoom>? rooms,
}) async {
  tester.view
    ..physicalSize = const Size(1280, 720)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(testServices))!;
  final strings = (await tester.runAsync(loadStrings))!;
  final playlist = rooms ?? [_offlineRoom('6')];
  final site = _OfflineSite(playlist);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
        danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
        playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(FakeEngine())),
      ],
      child: LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: const LiveTheme().dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
            child: LiveIslandHost(child: child!),
          ),
          home: TvTheme(
            palette: TvPalette.of(const LiveTheme().dark.colorScheme),
            child: TvLivePlayPage(
              route: RouteArgs(
                RoutePath.kLivePlay,
                arguments: LiveRoomArgs(room: playlist.first, playlist: playlist),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 7));
    await tester.runAsync(services.close);
  });

  final page = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage));
  await waitForChange(tester, page.controller!, () => page.controller!.stage == RoomStage.offline);
  await waitForChange(tester, page.follow, () => page.follow.loaded);
  return (services: services, site: site, rooms: playlist, page: page);
}

void main() {
  setUpAll(loadStrings);

  testWidgets('offline TV room OK opens controls on refresh, follows by D-pad, refreshes, and exposes tools Follow', (
    tester,
  ) async {
    final env = await _pumpOfflineTvRooms(tester);
    final room = env.rooms.first;
    final initialCalls = env.site.detailCalls;

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-room-controls')), findsOneWidget);
    expect(tester.widget<TvButton>(find.byKey(const ValueKey('tv-room-quality'))).onTap, isNull);
    expect(_focusedButtonKey(), const ValueKey('tv-room-refresh'));

    await _moveFocus(
      tester,
      LogicalKeyboardKey.arrowRight,
      () => _focusedButtonKey() == const ValueKey('tv-room-follow'),
    );
    expect(_focusedButtonKey(), const ValueKey('tv-room-follow'));
    final originalFollow = tester.widget<TvButton>(find.byKey(const ValueKey('tv-room-follow'))).onTap!;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await waitForMembership(tester, env.services.store, room, expected: true);
    await waitForChange(tester, env.page.follow, () => env.page.follow.followed && !env.page.follow.busy);
    expect(
      find.descendant(of: find.byKey(const ValueKey('tv-room-follow')), matching: find.text(i18n('followed'))),
      findsOneWidget,
    );

    // A queued click from the previous frame is still a Follow, never an Unfollow.
    originalFollow();
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-confirm-yes')), findsNothing);

    await _moveFocus(
      tester,
      LogicalKeyboardKey.arrowLeft,
      () => _focusedButtonKey() == const ValueKey('tv-room-refresh'),
    );
    final reloaded = Completer<void>();
    env.site.nextDetail = reloaded;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpUntilReady(tester, () => reloaded.isCompleted);
    expect(find.byKey(const ValueKey('tv-room-controls')), findsNothing);
    expect(env.site.detailCalls, greaterThan(initialCalls));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump();
    await _moveFocus(
      tester,
      LogicalKeyboardKey.arrowRight,
      () => FocusManager.instance.primaryFocus?.debugLabel == 'tab tools',
      max: 4,
    );
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tab tools');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(
      find.descendant(of: find.byKey(const ValueKey('tv-room-tools-follow')), matching: find.text(i18n('followed'))),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_focusedOptionKey(), const ValueKey('tv-room-tools-follow'));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(_focusedButtonKey(), const ValueKey('tv-confirm-no'));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => env.services.store.follows.contains(room)), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching rooms while controls are open closes controls and restores OK handling', (tester) async {
    final env = await _pumpOfflineTvRooms(
      tester,
      rooms: [
        _offlineRoom('10', nick: '一厅'),
        _offlineRoom('20', nick: '二厅'),
      ],
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-room-controls')), findsOneWidget);

    final oldAction = tester.widget<TvButton>(find.byKey(const ValueKey('tv-room-follow'))).onTap!;
    env.page.switchTo(1);
    expect(env.page.follow.canToggle, isFalse);
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-room-controls')), findsNothing);
    expect(find.byKey(const ValueKey('tv-room-banner')), findsOneWidget);
    await waitForChange(tester, env.page.controller!, () => env.page.controller!.stage == RoomStage.offline);
    await waitForChange(tester, env.page.follow, () => env.page.follow.loaded);
    oldAction();
    await tester.pump();
    expect(await tester.runAsync(env.services.store.follows.count), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-room-controls')), findsOneWidget);
    expect(_focusedButtonKey(), const ValueKey('tv-room-refresh'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a resolved room ID and a switch during confirmation invalidate old actions', (tester) async {
    final env = await _pumpOfflineTvRooms(tester, rooms: [_offlineRoom('10'), _offlineRoom('20')]);
    final channel = _offlineRoom('30');
    await tester.runAsync(() => env.services.store.follows.add(channel));
    env.site.resolved = channel;
    unawaited(env.page.controller!.load());
    await waitForChange(tester, env.page.controller!, () => env.page.controller!.room.hasSameIdentity(channel));
    await waitForChange(tester, env.page.follow, () => env.page.follow.loaded);
    expect(env.page.follow.followed, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump();
    await _moveFocus(
      tester,
      LogicalKeyboardKey.arrowRight,
      () => _focusedButtonKey() == const ValueKey('tv-room-follow'),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(_focusedButtonKey(), const ValueKey('tv-confirm-no'));
    env.site.resolved = null;
    env.page.switchTo(1);
    await waitForChange(tester, env.page.controller!, () => env.page.controller!.stage == RoomStage.offline);
    await waitForChange(tester, env.page.follow, () => env.page.follow.canToggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-confirm-yes')), findsNothing);
    expect(find.byKey(const ValueKey('tv-room-controls')), findsNothing);
    expect(env.page.follow.followed, isFalse);
    expect(await tester.runAsync(() => env.services.store.follows.contains(channel)), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resolving a new room under a prompt cancels it and restarts the toolbar timeout', (tester) async {
    final env = await _pumpOfflineTvRooms(tester);
    final original = env.rooms.first;
    await tester.runAsync(() => env.services.store.follows.add(original));
    await waitForChange(tester, env.page.follow, () => env.page.follow.followed);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tv-room-follow')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-confirm-no')), findsOneWidget);
    final resolved = _offlineRoom('42');
    env.site.resolved = resolved;
    unawaited(env.page.controller!.load());
    await waitForChange(tester, env.page.controller!, () => env.page.controller!.room.hasSameIdentity(resolved));
    await waitForChange(tester, env.page.follow, () => env.page.follow.canToggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-confirm-yes')), findsNothing);
    expect(await tester.runAsync(() => env.services.store.follows.contains(original)), isTrue);
    expect(find.byKey(const ValueKey('tv-room-controls')), findsOneWidget);
    await tester.pump(TvLivePlayPageState.controlsTimeout);
    expect(find.byKey(const ValueKey('tv-room-controls')), findsNothing);
  });

  testWidgets('LAN commands can answer the TV confirmation while the follow action is busy', (tester) async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final env = await _pumpOfflineTvRooms(tester);
      final room = env.rooms.first;
      final remote = env.services.remoteControl;
      final application = ApplicationRemote(
        revision: () => 1,
        available: () => true,
        back: () async => true,
        home: () {},
      );
      remote
        ..applicationTarget = application.target
        ..scopeRevision = () => application.focusRevision;
      addTearDown(application.dispose);
      await tester.runAsync(() => remote.start(bind: InternetAddress.loopbackIPv4, discovery: false));
      final client = PlaybackRemoteClient(Uri.parse('http://127.0.0.1:${remote.port}/'));
      addTearDown(client.close);
      await tester.runAsync(() => client.pair(remote.code));

      Future<Map<String, dynamic>> state() async =>
          (await tester.runAsync(client.status))!['state']! as Map<String, dynamic>;

      Future<void> send(String command, {double? value}) async {
        // The application changes its target ID when a dialog or focus changes.
        final id = (await tester.runAsync(client.status))!['targetId']! as String;
        await tester.runAsync(() => client.command(id, command, value: value));
        await tester.pump();
        await tester.pump();
      }

      final initial = await state();
      expect(initial['commands'], contains('follow'));
      expect(initial['followed'], isFalse);
      expect(initial['followReady'], isTrue);
      await send('follow', value: 1);
      await waitForMembership(tester, env.services.store, room, expected: true);
      expect((await state())['followed'], isTrue);
      await send('follow', value: 1);
      expect(find.byKey(const ValueKey('tv-confirm-yes')), findsNothing);

      await send('follow', value: 0);
      await tester.pumpAndSettle();
      expect(env.page.follow.busy, isTrue);
      expect((await state())['scope'], 'application');
      expect(_focusedButtonKey(), const ValueKey('tv-confirm-no'));
      await send('ok');
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => env.services.store.follows.contains(room)), isTrue);

      await send('follow', value: 0);
      await tester.pumpAndSettle();
      await send('right');
      expect(_focusedButtonKey(), const ValueKey('tv-confirm-yes'));
      await send('ok');
      await waitForMembership(tester, env.services.store, room, expected: false);
      await waitForChange(tester, env.page.follow, () => !env.page.follow.busy);
      await tester.pumpAndSettle();
      expect((await state())['followed'], isFalse);
      expect(find.byKey(const ValueKey('app-toast-action')), findsOneWidget);
      await send('ok');
      await waitForMembership(tester, env.services.store, room, expected: true);
      await waitForChange(tester, env.page.follow, () => env.page.follow.followed);
      expect(find.byKey(const ValueKey('app-toast-action')), findsNothing);

      await send('ok');
      expect(_focusedButtonKey(), const ValueKey('tv-room-refresh'));
      for (var step = 0; step < 6 && _focusedButtonKey() != const ValueKey('tv-room-follow'); step++) {
        await send('right');
      }
      expect(_focusedButtonKey(), const ValueKey('tv-room-follow'));
      // A host without app key synthesis can still activate the focused pill.
      remote.applicationTarget = null;
      await send('ok');
      remote.applicationTarget = application.target;
      await tester.pumpAndSettle();
      expect(_focusedButtonKey(), const ValueKey('tv-confirm-no'));
      await send('ok');
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => env.services.store.follows.contains(room)), isTrue);
      await tester.runAsync(client.disconnect);
      expect(tester.takeException(), isNull);
    }, _RealHttp());
  });
}
