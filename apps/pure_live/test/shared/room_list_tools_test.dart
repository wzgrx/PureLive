import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_list_tools.dart';
import 'package:pure_live/shared/rooms/room_switch_preferences_dialog.dart';
import 'package:pure_live/tv/pages/tv_history_pane.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_grid.dart';

import '../qa_capture.dart';
import '../support.dart';

LiveRoom _room(String id, String nick) =>
    LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: nick, title: '本地生成的直播间标题 $id', liveStatus: LiveStatus.live);
final List<LiveRoom> _rooms = [_room('a', '甲主播 Alpha'), _room('b', '乙主播 Bravo'), _room('c', '丙主播 Charlie')];

final class _Site extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Fixture';
  final requests = <String>[];
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    requests.add(roomId);
    return _rooms.firstWhere((room) => room.roomId == roomId);
  }
}

Future<void> _turn(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _tap(WidgetTester tester, Finder finder, {bool real = false}) async {
  Future<void> act() async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder.hitTestable());
    await tester.pump(const Duration(seconds: 1));
    if (real) await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  }

  if (real) {
    await tester.runAsync(act);
  } else {
    await act();
  }
  await tester.pump(const Duration(seconds: 1));
}

Finder get _save => find.widgetWithText(DialogActionButton, i18n('save')).last;
Finder get _cancel => find.widgetWithText(DialogActionButton, i18n('cancel')).last;
Finder _option(String name) => find.byKey(ValueKey('room-list-option-$name'));

final class _Harness {
  new(this.services, this.site, this.rooms, this.tag);
  final AppServices services;
  final _Site site;
  final List<LiveRoom> rooms;
  final StoreTag tag;
  bool loadedCompleted = false;
  RoomListOrder? loadedChoice;
  LiveStore get store => services.store;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  bool history = false,
  bool preferences = false,
  bool loaded = false,
  bool tvHistory = false,
  Size size = const Size(393, 852),
  double scale = 1,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final site = _Site();
  final sites = SiteRegistry({SiteIds.bilibili: () => site});
  final result = (await tester.runAsync(() async {
    await loadStrings();
    final services = await testServices();
    final tag = (await services.store.tags.add('运动'))!;
    if (history || tvHistory) {
      for (final room in _rooms) {
        await services.store.history.record(room);
      }
    } else {
      for (final room in _rooms) {
        await services.store.follows.add(room);
      }
    }
    final rooms = history || tvHistory ? await services.store.history.all() : await services.store.follows.all();
    return _Harness(services, site, rooms, tag);
  }))!;
  addTearDown(() async {
    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
      await result.services.close();
    });
    await tester.pump(const Duration(seconds: 1));
  });
  final theme = tvHistory ? const LiveTheme(fontFamily: 'Roboto').dark : const LiveTheme(fontFamily: 'Roboto').light;
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(result.services), sitesProvider.overrideWithValue(sites)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: tvHistory ? TvTheme(palette: TvPalette.of(theme.colorScheme), child: child!) : child!,
          ),
          home: Scaffold(
            body: tvHistory
                ? const TvHistoryPane()
                : loaded
                ? Builder(
                    builder: (context) => TextButton(
                      key: const ValueKey('open-loaded'),
                      onPressed: () async {
                        result.loadedChoice = await chooseLoadedRoomListOrder(
                          context,
                          store: result.store,
                          surface: RoomListSurface.video,
                        );
                        result.loadedCompleted = true;
                      },
                      child: const Text('Loaded order'),
                    ),
                  )
                : preferences
                ? TextButton(
                    key: const ValueKey('open-preferences'),
                    onPressed: () => unawaited(
                      showRoomSwitchPreferences(tester.element(find.byType(TextButton)), store: result.store),
                    ),
                    child: const Text('Preferences'),
                  )
                : RoomListSortButton(
                    key: const ValueKey('open-sort'),
                    store: result.store,
                    surface: history ? RoomListSurface.history : RoomListSurface.favorites,
                    rooms: () => result.rooms,
                  ),
          ),
        ),
      ),
    );
    await tester.pump();
  });
  await _turn(tester);
  return result;
}

Future<void> _organizer(WidgetTester tester) async {
  await _tap(tester, find.byKey(const ValueKey('open-sort')), real: true);
  await _tap(tester, _option('@organize'), real: true);
}

void main() {
  for (final loaded in [false, true]) {
    testWidgets('initial preference read failure is visible and never escapes the sort action loaded=$loaded', (
      tester,
    ) async {
      final app = await _mount(tester, loaded: loaded);
      final original = AppNavigator.toast;
      final notices = <String>[];
      AppNavigator.toast = notices.add;
      addTearDown(() => AppNavigator.toast = original);
      await tester.runAsync(() => app.store.database.run('DROP TABLE meta'));
      await _tap(tester, find.byKey(ValueKey(loaded ? 'open-loaded' : 'open-sort')), real: true);
      expect(tester.takeException(), isNull, reason: 'the action owns its initial read failure');
      expect(notices, [i18n('room_list_changed')]);
      if (loaded) {
        expect(app.loadedCompleted, isTrue);
        expect(app.loadedChoice, isNull, reason: 'read failure is not default-order success');
      }
      expect(app.site.requests, isEmpty);
    });
  }

  testWidgets('organizer retains disclosed hidden selections and tags only the selected subset', (tester) async {
    final app = await _mount(tester);
    await _organizer(tester);
    await _tap(tester, find.byKey(const ValueKey('room-list-organize-select-all')));
    await tester.enterText(find.byKey(const ValueKey('room-list-organize-picker-search')), 'Alpha');
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('room-list-organize-hidden-selected')), findsOneWidget);
    expect(find.text(i18n('room_list_selected_hidden', args: {'count': '2'})), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('room-list-organize-invert')));
    await captureQaFrame(tester, 'issue329-organizer-hidden-selected');
    await _tap(tester, find.byKey(const ValueKey('room-list-organize-confirm-many')));
    await _turn(tester);
    await _tap(tester, _option('room_list_tag_add'), real: true);
    await _tap(tester, find.text('运动'));
    await _tap(tester, find.byKey(const ValueKey('room-tags-save')), real: true);
    final assignments = (await tester.runAsync(app.store.tags.assignments))!;
    expect(assignments[_rooms[0].identityKey] ?? const [], isEmpty);
    expect(assignments[_rooms[1].identityKey], [app.tag.id]);
    expect(assignments[_rooms[2].identityKey], [app.tag.id]);
    // Organizer closes cleanly on apply instead of reopening infinitely (BR-118).
    expect(find.byKey(const ValueKey('room-list-option-room_list_tag_add')), findsNothing);
    expect(find.text(i18n('favorite_bulk_tags_done', args: {'count': '2'})), findsOneWidget);
    await captureQaFrame(tester, 'issue329-organizer-tags-applied');
    expect(app.site.requests, isEmpty);
  });

  testWidgets('history follow-and-tag confirmation cancels without writes and only then can commit', (tester) async {
    final app = await _mount(tester, history: true);
    await _organizer(tester);
    await _tap(tester, find.byKey(ValueKey('room-list-organize-pick-${_rooms[0].identityKey}')));
    await _tap(tester, find.byKey(const ValueKey('room-list-organize-confirm-many')));
    await _turn(tester);
    await _tap(tester, _option('room_list_tag_add'), real: true);
    expect(find.text(i18n('room_list_follow_tag_confirm', args: {'count': '1'})), findsOneWidget);
    await _tap(tester, find.widgetWithText(DialogCancelButton, i18n('cancel')).last, real: true);
    expect(await tester.runAsync(app.store.follows.all), isEmpty);
    expect(await tester.runAsync(app.store.tags.assignments), isEmpty);
    await _tap(tester, _option('room_list_tag_add'), real: true);
    await _tap(tester, find.widgetWithText(DialogActionButton, i18n('room_list_follow_tag_action')).last, real: true);
    await _tap(tester, find.text('运动'));
    await _tap(tester, find.byKey(const ValueKey('room-tags-save')), real: true);
    expect((await tester.runAsync(app.store.follows.all))!.map((room) => room.identityKey), [_rooms[0].identityKey]);
    expect(await tester.runAsync(() => app.store.tags.tagsOf(_rooms[0])), [app.tag.id]);
    expect(find.byKey(const ValueKey('room-list-option-room_list_tag_add')), findsNothing);
    expect(find.text(i18n('favorite_bulk_tags_done', args: {'count': '1'})), findsOneWidget);
    expect(app.site.requests, isEmpty);
  });

  testWidgets('two-level draft stays private until save and stale edits retain their input', (tester) async {
    final app = await _mount(tester, preferences: true);
    await _tap(tester, find.byKey(const ValueKey('open-preferences')), real: true);
    await _tap(tester, find.widgetWithText(DialogActionButton, '${i18n('room_switch_preference_keywords')} (0)').first);
    await tester.enterText(find.byKey(const ValueKey('room-list-text-input')), 'sport\nfitness');
    await _tap(tester, _save);
    expect((await tester.runAsync(app.store.roomListPreferences.read))!.primary.isEmpty, isTrue);
    await _tap(tester, find.widgetWithText(DialogActionButton, '${i18n('room_switch_preference_keywords')} (0)').last);
    await tester.enterText(find.byKey(const ValueKey('room-list-text-input')), 'music');
    await _tap(tester, _save);
    await _tap(tester, _save, real: true);
    final saved = (await tester.runAsync(app.store.roomListPreferences.read))!;
    expect(saved.primary.keywords, ['sport', 'fitness']);
    expect(saved.secondary.keywords, ['music']);
    expect(app.store.settings.get(Settings.autoSwitchLiveFollows), isFalse);
    await _tap(tester, find.byKey(const ValueKey('open-preferences')), real: true);
    await _tap(tester, find.widgetWithText(DialogActionButton, '${i18n('room_switch_preference_keywords')} (2)').first);
    await tester.enterText(find.byKey(const ValueKey('room-list-text-input')), 'changed');
    await _tap(tester, _save);
    await tester.runAsync(
      () => app.store.roomListPreferences.setOrder(RoomListSurface.history, RoomListOrder.nameAscending),
    );
    await _tap(tester, _save, real: true);
    expect(find.byKey(const ValueKey('room-preference-error')), findsOneWidget);
    expect((await tester.runAsync(app.store.roomListPreferences.read))!.primary.keywords, ['sport', 'fitness']);
    await _tap(tester, find.widgetWithText(DialogActionButton, '${i18n('room_switch_preference_keywords')} (1)').first);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('room-list-text-input'))).controller!.text, 'changed');
    await _tap(tester, _cancel);
    await captureQaFrame(tester, 'issue329-preferences-stale-draft');
  });

  testWidgets('short landscape IME keeps text/focus, exposes invalid keywords and saves a correction', (tester) async {
    final app = await _mount(tester, preferences: true, size: const Size(740, 320), scale: 2);
    await _tap(tester, find.byKey(const ValueKey('open-preferences')), real: true);
    await _tap(tester, find.widgetWithText(DialogActionButton, '${i18n('room_switch_preference_keywords')} (0)').first);
    final invalid = [for (var i = 0; i < 21; i++) 'word$i'].join('\n');
    await tester.enterText(find.byKey(const ValueKey('room-list-text-input')), invalid);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    tester.view.viewInsets = const FakeViewPadding(bottom: 80);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.state<EditableTextState>(find.byType(EditableText)), same(field));
    expect(field.widget.focusNode.hasFocus, isTrue);
    await _tap(tester, _save);
    expect(find.byKey(const ValueKey('room-list-text-error')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('room-list-text-error')));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(find.byKey(const ValueKey('room-list-text-error'))).bottom, lessThanOrEqualTo(240.5));
    expect(field.widget.controller.text, invalid);
    await captureQaFrame(tester, 'issue329-preferences-ime-error-740x320-2x');
    await tester.enterText(find.byKey(const ValueKey('room-list-text-input')), 'sport\nfitness');
    await tester.pump();
    await tester.ensureVisible(_save);
    await tester.pump(const Duration(seconds: 1));
    // EditableText starts its caret reveal in a post-frame callback. Drive
    // the subsequent animation frame before testing the unchanged Save hit.
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, _save);
    await _tap(tester, _save, real: true);
    expect((await tester.runAsync(app.store.roomListPreferences.read))!.primary.keywords, ['sport', 'fitness']);
    expect(app.site.requests, isEmpty);
  });

  testWidgets('TV history sorts through the actual remote choice and keeps header/card identities', (tester) async {
    final app = await _mount(tester, tvHistory: true, size: const Size(960, 540), scale: 2);
    final sort = find.byKey(const ValueKey('tv-history-sort'));
    final nodes = find
        .descendant(of: sort, matching: find.byType(Focus))
        .evaluate()
        .map((element) => (element.widget as Focus).focusNode)
        .whereType<FocusNode>();
    nodes.first.requestFocus();
    await tester.pump();
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await tester.pump(const Duration(seconds: 1));
    expect(
      (await tester.runAsync(app.store.roomListPreferences.read))!.orderFor(RoomListSurface.history),
      RoomListOrder.nameAscending,
    );
    expect(
      tester.widget<TvRoomGrid>(find.byType(TvRoomGrid)).rooms.map((room) => room.identityKey).toSet(),
      _rooms.map((room) => room.identityKey).toSet(),
    );
    expect(tester.getSize(find.byKey(const ValueKey('tv-history-count'))).width, greaterThan(80));
    expect(tester.takeException(), isNull);
    await captureQaFrame(tester, 'issue329-tv-history-sorted-960x540-2x');
  });
}
