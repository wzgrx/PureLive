import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/backup_preview_dialog.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';
import 'package:pure_live/shared/backup/sync_parts_picker.dart';

import '../../support.dart';

LiveRoom _room(String id) => LiveRoom(platform: 'douyu', roomId: id, title: 'Title $id', nick: 'Nick $id');

Map<String, Object?> _backup({String alertRoom = 'douyu:3', bool includeTag = false}) => {
  'backupVersion': 4,
  'favorite': {
    'favoriteRooms': [_room('2').toJson()],
  },
  'refresh': {
    'liveAlertEnabled': true,
    'liveAlertRoomKeys': [alertRoom],
    if (includeTag) 'liveAlertTagIds': ['group'],
  },
  if (includeTag)
    'tags': {
      'tags': [const StoreTag(id: 'group', name: 'Group').toJson(0)],
    },
};

Future<({LiveStore store, Future<RestorePreviewOutcome> result})> _open(
  WidgetTester tester,
  Map<String, Object?> data, {
  BackupScope scope = BackupScope.all,
  Future<void> Function(LiveStore)? seed,
}) async {
  tester.view
    ..physicalSize = const Size(500, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = (await tester.runAsync(() => LiveStore.memory(cipher: FakeCipher())))!;
  addTearDown(() => tester.runAsync(store.close));
  await tester.runAsync(() async {
    await store.follows.add(_room('1'));
    await store.settings.setAll({
      Settings.liveAlertEnabled: true,
      Settings.liveAlertRoomKeys: ['douyu:1'],
    });
    if (seed != null) await seed(store);
  });
  final strings = (await tester.runAsync(loadStrings))!;
  await tester.pumpWidget(
    LiveUiScope(
      config: LiveUiConfig(strings: strings.ui),
      child: MaterialApp(theme: const LiveTheme().light, home: const Scaffold()),
    ),
  );
  final result = restoreWithPreviewResult(
    tester.element(find.byType(Scaffold)),
    service: BackupService(store),
    store: store,
    fileName: 'purelive_test.json.gz',
    scope: scope,
    read: () async => data,
    readFailedKey: 'backup_read_failed',
    showSuccessToast: false,
  );
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('backup-preview')), findsOneWidget);
  return (store: store, result: result);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _part(SyncPart part) => find.byKey(ValueKey('backup-part-${part.name}'));
Finder get _restore => find.byKey(const ValueKey('backup-restore-confirm'));
Finder get _replace => find.byKey(const ValueKey('backup-replace-confirm'));
Finder get _preserved => find.text(i18n('backup_preview_live_alert_preserved'));

void _expectWarnings({required bool shown, bool? pauses}) {
  final removed = i18n('backup_replace_live_alert_pruned', args: {'count': '1'});
  final paused = i18n('backup_replace_live_alert_paused');
  expect(find.textContaining(removed), shown ? findsOneWidget : findsNothing);
  expect(find.textContaining(paused), (pauses ?? shown) ? findsOneWidget : findsNothing);
}

Future<List<String>> _followIds(WidgetTester tester, LiveStore store) async {
  final rooms = (await tester.runAsync(store.follows.all))!;
  return [for (final room in rooms) room.roomId];
}

void main() {
  testWidgets('merge restores exactly the checked parts and reports an immutable selection', (tester) async {
    final incoming = <String, Object?>{
      ..._backup(),
      'history': {
        'historyRooms': [_room('8').toJson()],
      },
      'danmaku': {'hideDanmaku': true},
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'preferences': const RoomListPreferencesSnapshot(
          orders: {RoomListSurface.favorites: RoomListOrder.nameDescending},
        ).toJson(),
      },
      TranslationStore.backupSection: {'translationTargetLanguage': 'ja'},
    };
    final (:store, :result) = await _open(
      tester,
      incoming,
      seed: (store) async {
        await store.history.record(_room('9'));
        await store.roomListPreferences.setOrder(RoomListSurface.favorites, RoomListOrder.nameAscending);
        await store.translation.save(const TranslationPreferences(targetLanguage: 'en'));
      },
    );
    expect(_preserved, findsOneWidget);
    await _tap(tester, _part(SyncPart.settings));
    expect(_preserved, findsNothing);
    await _tap(tester, _part(SyncPart.history));
    await _tap(tester, _restore);
    final outcome = await result;
    expect(outcome.restored, isTrue);
    expect(outcome.mode, RestoreMode.merge);
    expect(outcome.parts, {SyncPart.follows});
    expect(outcome.parts!.clear, throwsUnsupportedError);
    expect(await _followIds(tester, store), ['1', '2']);
    expect((await tester.runAsync(store.history.all))!.single.roomId, '9');
    expect(store.settings.get(Settings.hideDanmaku), isFalse);
    expect(store.settings.get(Settings.liveAlertRoomKeys), ['douyu:1']);
    expect(
      (await tester.runAsync(store.roomListPreferences.read))!.orderFor(RoomListSurface.favorites),
      RoomListOrder.nameAscending,
    );
    expect((await tester.runAsync(store.translation.load))!.targetLanguage, 'en');
  });

  testWidgets('replace checks the incoming alert targets when settings are checked', (tester) async {
    final (:store, :result) = await _open(tester, _backup(alertRoom: 'douyu:2'));
    await _tap(tester, find.text(i18n(RestoreMode.replace.labelKey)));
    _expectWarnings(shown: false);
    await _tap(tester, _restore);
    _expectWarnings(shown: false);
    await _tap(tester, _replace);
    expect((await result).restored, isTrue);
    expect(store.settings.get(Settings.liveAlertRoomKeys), ['douyu:2']);
    expect(store.settings.get(Settings.liveAlertEnabled), isTrue);
  });

  testWidgets('an unchecked tag cannot prevent the last alert target from being removed', (tester) async {
    final (:store, :result) = await _open(tester, _backup(includeTag: true));
    await _tap(tester, find.text(i18n(RestoreMode.replace.labelKey)));
    _expectWarnings(shown: true, pauses: false);
    await _tap(tester, _part(SyncPart.tags));
    _expectWarnings(shown: true);
    await _tap(tester, _restore);
    _expectWarnings(shown: true);
    await _tap(tester, _replace);
    final outcome = await result;
    expect(outcome.restored, isTrue);
    expect(outcome.parts, {SyncPart.settings, SyncPart.follows});
    expect(store.settings.get(Settings.liveAlertEnabled), isFalse);
  });

  testWidgets('flat 3.x maps are values and the whole file restores without checkboxes', (tester) async {
    final (:store, :result) = await _open(tester, {
      'favoriteRooms': {
        'list': [_room('2').toJson()],
      },
      'hideDanmaku': true,
    });
    expect(find.byType(SyncPartsPicker), findsNothing);
    expect(find.textContaining(i18n('backup_part_follows')), findsOneWidget);
    await _tap(tester, _restore);
    final outcome = await result;
    expect(outcome.restored, isTrue);
    expect(outcome.parts, isNull);
    expect(await _followIds(tester, store), ['1', '2']);
    expect(store.settings.get(Settings.hideDanmaku), isTrue);
  });

  testWidgets('a sectioned v3 file reports the full set even when every box stays checked', (tester) async {
    final (:store, :result) = await _open(tester, {..._backup(), 'backupVersion': 3});
    await _tap(tester, find.text(i18n(RestoreMode.replace.labelKey)));
    expect(_preserved, findsNothing);
    _expectWarnings(shown: true);
    await _tap(tester, _restore);
    _expectWarnings(shown: true);
    await _tap(tester, _replace);
    final outcome = await result;
    expect(outcome.restored, isTrue);
    expect(outcome.mode, RestoreMode.replace);
    expect(outcome.parts, {SyncPart.settings, SyncPart.follows});
    expect(await _followIds(tester, store), ['2']);
    expect(store.settings.get(Settings.liveAlertRoomKeys), isEmpty);
    expect(store.settings.get(Settings.liveAlertEnabled), isFalse);
  });

  for (final unchecked in [SyncPart.settings, SyncPart.follows]) {
    testWidgets('unchecking ${unchecked.name} suppresses both warnings and skips pruning', (tester) async {
      final (:store, :result) = await _open(tester, _backup());
      await _tap(tester, find.text(i18n(RestoreMode.replace.labelKey)));
      _expectWarnings(shown: true);
      await _tap(tester, _part(unchecked));
      _expectWarnings(shown: false);
      await _tap(tester, _restore);
      _expectWarnings(shown: false);
      await _tap(tester, _replace);
      final outcome = await result;
      final roomsOnly = unchecked == SyncPart.settings;
      expect(outcome.restored, isTrue);
      expect(outcome.parts, {if (roomsOnly) SyncPart.follows else SyncPart.settings});
      expect(await _followIds(tester, store), [if (roomsOnly) '2' else '1']);
      expect(store.settings.get(Settings.liveAlertRoomKeys), [if (roomsOnly) 'douyu:1' else 'douyu:3']);
      expect(store.settings.get(Settings.liveAlertEnabled), isTrue);
    });
  }

  testWidgets('follows-only scope leaves alerts untouched and still requires confirmation', (tester) async {
    final (:store, :result) = await _open(tester, _backup(), scope: BackupScope.follows);
    expect(_part(SyncPart.settings), findsNothing);
    expect(_preserved, findsNothing);
    await _tap(tester, find.text(i18n(RestoreMode.replace.labelKey)));
    _expectWarnings(shown: false);
    await _tap(tester, _restore);
    _expectWarnings(shown: false);
    await _tap(tester, _replace);
    final outcome = await result;
    expect(outcome.restored, isTrue);
    expect(outcome.parts, {SyncPart.follows});
    expect(await _followIds(tester, store), ['2']);
    expect(store.settings.get(Settings.liveAlertRoomKeys), ['douyu:1']);
    expect(store.settings.get(Settings.liveAlertEnabled), isTrue);
  });

  testWidgets('cancelling the preview returns an empty selection', (tester) async {
    final (:store, :result) = await _open(tester, _backup());
    await _tap(tester, find.text(i18n('cancel')));
    final outcome = await result;
    expect(outcome.restored, isFalse);
    expect(outcome.parts, isEmpty);
    expect(await _followIds(tester, store), ['1']);
  });

  testWidgets('declining the second confirmation retains the choice without writing', (tester) async {
    final (:store, :result) = await _open(tester, _backup());
    await _tap(tester, _part(SyncPart.settings));
    await _tap(tester, find.text(i18n(RestoreMode.replace.labelKey)));
    await _tap(tester, _restore);
    expect(_replace, findsOneWidget);
    await _tap(tester, find.text(i18n('cancel')));
    final outcome = await result;
    expect(outcome.restored, isFalse);
    expect(outcome.preview, isNotNull);
    expect(outcome.mode, RestoreMode.replace);
    expect(outcome.parts, {SyncPart.follows});
    expect(await _followIds(tester, store), ['1']);
  });

  testWidgets('a stale preview retains the choice and reports the conflict without writing', (tester) async {
    final previous = AppNavigator.toast;
    final messages = <String>[];
    AppNavigator.toast = messages.add;
    addTearDown(() => AppNavigator.toast = previous);
    final (:store, :result) = await _open(tester, _backup());
    await _tap(tester, _part(SyncPart.settings));
    await tester.runAsync(() => store.follows.add(_room('4')));
    await _tap(tester, _restore);
    final outcome = await result;
    expect(outcome.restored, isFalse);
    expect(outcome.mode, RestoreMode.merge);
    expect(outcome.parts, {SyncPart.follows});
    expect(messages, [i18n('backup_restore_stale')]);
    expect(await _followIds(tester, store), unorderedEquals(['1', '4']));
  });
}
