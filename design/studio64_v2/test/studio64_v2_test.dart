import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_studio64_v2/atlas.dart';
import 'package:purelive_studio64_v2/main.dart';
import 'package:purelive_studio64_v2/studio_theme.dart';

void main() {
  late Atlas64 atlas;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    atlas = await Atlas64.load();
  });

  test('loads complete 1,120 base + 51 extension identities (10,650 boards), 11 packs, and parity manifest', () {
    expect(atlas.baseEntryCount, 1120);
    expect(atlas.extensionEntryCount, 51);
    expect(atlas.byEntry.length, 1171);
    expect(atlas.baseBoardCount, 10139);
    expect(atlas.extensionBoardCount, 511);
    expect(atlas.boards.length, 10650);
    expect(atlas.extensionBoards.length, 511);
    expect(atlas.packs.length, 11);
    expect(atlas.groups.length, 31);
    expect(atlas.isExtensionKey('proxy.hub--android'), isTrue);
    expect(atlas.isExtensionKey('room.zone4_tabs--android'), isTrue);
    expect(atlas.isExtensionKey('platforms.badges_ranks--android'), isTrue);
    expect(atlas.isExtensionKey('system.resilience_matrix--android'), isTrue);
    expect(atlas.isExtensionKey('compliance.hymt_territory_notice--android'), isTrue);
    expect(atlas.isExtensionKey('iptv.epg_continuity--tv'), isTrue);
    expect(atlas.isExtensionKey('translation.pinned_settings--android'), isTrue);
    expect(atlas.isExtensionKey('mini.translated_window--android--compact_240'), isTrue);
    expect(atlas.isExtensionKey('route.Favorite--android'), isFalse);
    expect(atlas.review.observations.length, 10139);
    expect(atlas.review.nativeNotes.length, 2387);
    expect(atlas.review.paired.length, 1349);
    expect(atlas.review.compared64.length, 196);
    expect(atlas.review.extensionReviews.length, 511);
    final shaRe = RegExp(r'^[0-9a-fA-F]{64}$');
    expect(
      atlas.review.nativeNotes.values.any((v) => shaRe.hasMatch(v.trim())),
      isFalse,
      reason: 'P0-01 regression: nativeNotes must contain Chinese notes, never SHA-256 hashes',
    );
    expect(
      atlas.review.paired.keys.every((k) => atlas.keys.containsKey(k)),
      isTrue,
      reason: 'P0-02 regression: paired must be keyed by real board keys',
    );
    expect(atlas.loadWarnings, isEmpty);
    expect(atlas.parityManifest.isEmpty, isFalse);
    expect(atlas.parityManifest.platforms.length, 8);
    expect(atlas.parityManifest.issues.length, 5);
    expect(atlas.parityManifest.historicalClusters.length, 7);
    expect(atlas.parityManifest.mainlineFeatures.length, 3);
  });

  testWidgets('real in-canvas navigation, back trail, ZONES editor, and 36 overlays work', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      PureLiveStudioApp(atlas: atlas, initialBoardKey: 'route.Favorite--android'),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('1171/1171 · 10650图'), findsOneWidget);
    expect(find.byKey(const ValueKey('ribbon-zones')), findsOneWidget);

    // 1. Trigger real ZONES 区域布局 editor
    await tester.tap(find.byKey(const ValueKey('ribbon-zones')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('area-panel-null')), findsOneWidget);

    // Dismiss ZONES sheet via barrier/close
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // 2. Jump via quick-pin to LivePlay and confirm trail back button works
    await tester.tap(find.byKey(const ValueKey('pin-route.LivePlay')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ribbon-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('ribbon-room-edit')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ribbon-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ribbon-back')), findsNothing);

    // 3. Open 36 overlays picker (including unified LivePlay vpn choice panel)
    await tester.tap(find.byKey(const ValueKey('ribbon-overlays')));
    await tester.pumpAndSettle();
    expect(find.textContaining('36 个交互入口'), findsOneWidget);
  });

  testWidgets('all 5 modes (Live, Matrix, Gallery 10139, Compare, Lab & Map) render cleanly', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      PureLiveStudioApp(atlas: atlas, initialBoardKey: 'route.Favorite--android'),
    );
    await tester.pumpAndSettle();

    // Switch to 4-Screen Matrix
    await tester.tap(find.byKey(const ValueKey('stage-mode-matrix')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('matrix-phone-light')), findsOneWidget);
    expect(find.byKey(const ValueKey('matrix-phone-oled')), findsOneWidget);
    expect(find.byKey(const ValueKey('matrix-narrow-320')), findsOneWidget);
    expect(find.byKey(const ValueKey('matrix-wide-tablet')), findsOneWidget);

    // Switch to Gallery (10,650 boards = 10,139 + 511)
    await tester.tap(find.byKey(const ValueKey('stage-mode-gallery')));
    await tester.pumpAndSettle();
    expect(find.textContaining('10650 / 10650 张'), findsOneWidget);

    // Switch to Compare (10,139 review records)
    await tester.tap(find.byKey(const ValueKey('stage-mode-compare')));
    await tester.pumpAndSettle();
    expect(find.textContaining('逐图审阅档案 (10139 张记录'), findsOneWidget);

    // Switch to Lab & Map and test NumberFlow64 rolling button
    await tester.tap(find.byKey(const ValueKey('stage-mode-labMap')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lab-numberflow-pct')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lab-nf-carry')));
    await tester.pumpAndSettle();
  });

  test('StudioDeskState command routes and layout JSON round-trip cleanly', () async {
    final state = StudioDeskState(atlas, initialBoardKey: 'route.Favorite--android');
    addTearDown(state.dispose);

    state.command('route.LivePlay');
    expect(state.board.id, 'route.LivePlay');
    expect(state.trail.length, 1);

    state.goBack();
    expect(state.board.id, 'route.Favorite');
    expect(state.trail, isEmpty);

    final exported = state.exportLayoutJson();
    expect(exported, contains('studio64/1'));
    expect(state.importLayoutJson(exported), isTrue);

    // Wave 7B regression: clicking "全部" clears active group filter too; Wayland jump opens --wayland
    state.setGroupFilter('proxy');
    expect(state.groupFilter, 'proxy');
    state.setPackFilter('');
    expect(state.groupFilter, isEmpty);
    expect(state.packFilter, isEmpty);
    state.selectBoardById(
      'client.desktop_tray',
      preferredProfile: 'linux',
      preferredStage: 'wayland',
    );
    expect(state.board.key, 'client.desktop_tray--linux--wayland');

    // Phase 9 regressions: review JSON round-trip, onlyUnreviewed includes 需调整, refresh alias works
    state.setReviewStatus('需调整');
    state.setPersonalNote('验证本地持久化备注');
    state.setOnlyUnreviewed(true);
    expect(
      state.filteredGalleryBoards.any((b) => b.key == 'client.desktop_tray--linux--wayland'),
      isTrue,
    );
    final exportedRev = state.exportReviewsJson();
    expect(exportedRev, contains('studio64-reviews/1'));
    final state2 = StudioDeskState(atlas, initialBoardKey: 'route.Favorite--android');
    addTearDown(state2.dispose);
    expect(await state2.importReviewsJson(exportedRev), isTrue);
    expect(state2.reviews['client.desktop_tray--linux--wayland'], '需调整');
    expect(state2.notes['client.desktop_tray--linux--wayland'], '验证本地持久化备注');
    final revBefore = state2.revision;
    state2.command('refresh');
    expect(state2.revision, revBefore + 1);
  });

  testWidgets('Walkthrough progress, 1:1 native zoom modal, and keyboard shortcuts work cleanly', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      PureLiveStudioApp(atlas: atlas, initialBoardKey: 'route.Favorite--android'),
    );
    await tester.pumpAndSettle();

    // 1. 1-click "下一张待审" advances board across catalog
    expect(find.byKey(const ValueKey('sidebar-next-unreviewed')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sidebar-next-unreviewed')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 2. Open 1:1 Native Zoom & Multi-Version Inspection Modal from Live ribbon
    await tester.tap(find.byKey(const ValueKey('live-native-inspect')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('native-inspect-modal')), findsOneWidget);
    expect(find.byKey(const ValueKey('native-inspect-viewer')), findsOneWidget);

    // Toggle review status inside modal & fit/reset 1:1
    await tester.tap(find.byKey(const ValueKey('inspect-review-已审')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inspect-fit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inspect-reset-1to1')));
    await tester.pumpAndSettle();

    // Navigate next board inside modal via ArrowRight, then close via Escape
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('native-inspect-modal')), findsNothing);

    // 3. Global keyboard shortcuts: digit 5 switches to Lab & Map; [ / ] step boards
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lab-numberflow-pct')), findsOneWidget);

    // Focus search TextField and verify typing '1' does NOT hijack stage mode
    await tester.tap(find.byKey(const ValueKey('sidebar-search')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lab-numberflow-pct')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('P1-1/P1-2/P1-3: reset preserves room plan, spec-scoped saves isolate profiles, and import honors locks & pins', () {
    final state = StudioDeskState(atlas, initialBoardKey: 'route.LivePlay--android');
    addTearDown(state.dispose);

    // Save a custom portrait room plan with a pinned tool ('follow')
    final pinnedRoom = RoomPlan.standard().clone()..pins.add('follow');
    state.saveRoomPlan(pinnedRoom);
    expect(state.plans['room:portrait'], isNotNull);

    // P1-1: Switching to normal portrait page and resetting MUST NOT delete room:portrait
    state.jump('route.Favorite--android');
    state.savePlan({'rails': const [<String>[], <String>[], <String>[], <String>[]], 'workspace': const <String, dynamic>{}});
    state.resetCurrentPlan();
    expect(state.plans[state.scope], isNull);
    expect(state.plans['room:portrait'], isNotNull);

    // P1-2: Saving for a distinct Matrix cell spec (e.g. ipad) writes to ipad scope, never global android board
    final ipadFav = atlas.keys['route.Favorite--ipad']!;
    state.savePlanFor(ipadFav, {
      'rails': const [<String>[], <String>[], <String>[], <String>[]],
      'workspace': const {'columns@live': 4},
    });
    expect(state.plans['route.Favorite--ipad'], isNotNull);
    expect(state.plans['route.Favorite--android'], isNull);

    // P1-3a: Workspace frozen lock rejects conflicting layout import & null clear
    state.savePlan({
      'rails': const [<String>[], <String>[], <String>[], <String>[]],
      'workspace': const {'frozen': 1},
    });
    final unlockedImport = jsonEncode({
      'format': 'studio64/1',
      'board': 'route.Favorite--android',
      'layout': {
        'rails': const [<String>[], <String>[], <String>[], <String>[]],
        'workspace': const {'frozen': 0},
      },
    });
    expect(state.importLayoutJson(unlockedImport), isFalse);
    expect((state.plans[state.scope] as Map)['workspace']['frozen'], 1);

    // P1-3b: Per-item lock rejects import that moves or unlocks the locked item
    state.savePlan({
      'rails': const [<String>[], <String>[], <String>[], <String>[]],
      'workspace': const {
        'zoneItems': {
          'tab:live': [1, 2, 3, 1, 1, 1],
        },
      },
    });
    final conflictItemImport = jsonEncode({
      'format': 'studio64/1',
      'board': 'route.Favorite--android',
      'layout': {
        'rails': const [<String>[], <String>[], <String>[], <String>[]],
        'workspace': const {
          'zoneItems': {
            'tab:live': [0, 1, 1, 0, 0, 1],
          },
        },
      },
    });
    expect(state.importLayoutJson(conflictItemImport), isFalse);
    expect((state.plans[state.scope] as Map)['workspace']['zoneItems']['tab:live'][4], 1);

    // P1-3c: cardFreeze lock rejects clearing, unlocking, or mutating any card key (including key@section)
    state.savePlan({
      'rails': const [<String>[], <String>[], <String>[], <String>[]],
      'workspace': const {
        'cardFreeze': 1,
        'columns@live': 3,
        'density': 1,
      },
    });
    expect(
      state.importLayoutJson(
        jsonEncode({
          'format': 'studio64/1',
          'board': 'route.Favorite--android',
          'layout': null,
        }),
      ),
      isFalse,
    );
    expect(
      state.importLayoutJson(
        jsonEncode({
          'format': 'studio64/1',
          'board': 'route.Favorite--android',
          'layout': {
            'rails': const [<String>[], <String>[], <String>[], <String>[]],
            'workspace': const {
              'cardFreeze': 0,
              'columns@live': 3,
              'density': 1,
            },
          },
        }),
      ),
      isFalse,
    );
    expect(
      state.importLayoutJson(
        jsonEncode({
          'format': 'studio64/1',
          'board': 'route.Favorite--android',
          'layout': {
            'rails': const [<String>[], <String>[], <String>[], <String>[]],
            'workspace': const {
              'cardFreeze': 1,
              'columns@live': 2,
              'density': 1,
            },
          },
        }),
      ),
      isFalse,
    );
    expect(
      state.importLayoutJson(
        jsonEncode({
          'format': 'studio64/1',
          'board': 'route.Favorite--android',
          'layout': {
            'rails': const [<String>[], <String>[], <String>[], <String>[]],
            'workspace': const {
              'cardFreeze': 1,
              'columns@live': 3,
              'density': 1,
              'gap': 2,
            },
          },
        }),
      ),
      isFalse,
    );
    expect(
      state.importLayoutJson(
        jsonEncode({
          'format': 'studio64/1',
          'board': 'route.Favorite--android',
          'layout': {
            'rails': const [<String>[], <String>[], <String>[], <String>[]],
            'workspace': const {
              'cardFreeze': 1,
              'columns@live': 3,
              'density': 1,
              'start': 'rerun',
            },
          },
        }),
      ),
      isTrue,
    );
    expect((state.plans[state.scope] as Map)['workspace']['start'], 'rerun');

    // P1-3d: RoomPlan pins reject import that unpins or clears pinned room tools
    state.jump('route.LivePlay--android');
    final unpinnedRoomImport = jsonEncode({
      'format': 'studio64/1',
      'board': 'route.LivePlay--android',
      'layout': null,
      'room': RoomPlan.standard().toMap(),
    });
    expect(state.importLayoutJson(unpinnedRoomImport), isFalse);
    expect(RoomPlan.decode(state.plans['room:portrait'])!.pins, contains('follow'));
  });

  testWidgets('P1-4a: Unmounting Lab mid-flight async action does not throw setState after dispose', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      PureLiveStudioApp(atlas: atlas, initialBoardKey: 'route.Favorite--android'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('stage-mode-labMap')));
    await tester.pumpAndSettle();

    final asyncBtn = find.byType(AsyncActionButton64).first;
    await tester.ensureVisible(asyncBtn);
    await tester.tap(asyncBtn);
    await tester.pump(const Duration(milliseconds: 100));

    // Switch away and pump one frame to unmount Lab BEFORE the 480ms delayed callback finishes
    await tester.tap(find.byKey(const ValueKey('stage-mode-live')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Phase 4: pack filtering, quick pins, Motion Workbench, and Parity Matrix #1-#365 work cleanly', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      PureLiveStudioApp(atlas: atlas, initialBoardKey: 'route.Favorite--android'),
    );
    await tester.pumpAndSettle();

    // 1. Pack filter switches sidebar to 51 extension identities, then 4 proxy, then 7 blueprint compliance, then 5 mainline v6.1.1
    await tester.tap(find.byKey(const ValueKey('pack-filter-ext-side')));
    await tester.pumpAndSettle();
    expect(find.textContaining('51/1171 · 10650图'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pack-filter-proxy_vpn-side')));
    await tester.pumpAndSettle();
    expect(find.textContaining('4/1171 · 10650图'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pack-filter-blueprint_compliance-side')));
    await tester.pumpAndSettle();
    expect(find.textContaining('7/1171 · 10650图'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pack-filter-mainline_v611-side')));
    await tester.pumpAndSettle();
    expect(find.textContaining('5/1171 · 10650图'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pack-filter-all-side')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1171/1171 · 10650图'), findsOneWidget);

    // 2. Quick pins jump directly to mainline 6.1+ & Phase 5 surfaces
    for (final pinId in const ['proxy.hub', 'translation.zones4', 'room.zone4_tabs', 'platforms.badges_ranks']) {
      await tester.tap(find.byKey(ValueKey('pin-$pinId')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: pinId);
    }

    // 3. Motion Workbench & Client Config JSON exporter (incl. cancel Play decoupling)
    await tester.tap(find.byKey(const ValueKey('stage-mode-labMap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lab-tab-motion')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('motion-workbench-view')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('motion-kf-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('motion-play-toggle')));
    await tester.pump(const Duration(milliseconds: 220));
    expect(
      tester.widget<ChoiceChip>(find.byKey(const ValueKey('motion-kf-cancel'))).selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('motion-play-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('purelive-client-config/6.4'), findsOneWidget);

    // Embedded-child client config export preserves canonical key & activePack
    final embeddedState = StudioDeskState(atlas, initialBoardKey: 'proxy.hub--android');
    addTearDown(embeddedState.dispose);
    final synthetic = atlas.variantForProfile(
      'proxy.hub',
      'phone360',
      fallbackSize: const Size(360, 780),
      fallbackDark: false,
    );
    embeddedState.select(synthetic);
    expect(embeddedState.embeddedChild, isTrue);
    final embeddedJson = jsonDecode(embeddedState.buildClientConfigJson()) as Map;
    expect(embeddedJson['board'], atlas.byEntry['proxy.hub']!.first.key);
    expect((embeddedJson['extensions'] as Map)['activePack']['id'], 'proxy_vpn');

    // 4. Multi-Client & #1-#365 + Phase 5/7 Parity Matrix + clickable jump to live board
    await tester.tap(find.byKey(const ValueKey('lab-tab-parity')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('parity-matrix-view')), findsOneWidget);
    expect(find.textContaining('SDK 37.2'), findsOneWidget);
    expect(find.textContaining('SDK null'), findsNothing);
    expect(find.textContaining('263 / 358'), findsOneWidget);

    final parityScroll = find.descendant(
      of: find.byKey(const ValueKey('parity-matrix-view')),
      matching: find.byType(Scrollable),
    );
    final ecoSection = find.byKey(const ValueKey('parity-section-ecosystem35'));
    await tester.scrollUntilVisible(ecoSection, 400, scrollable: parityScroll);
    await tester.pumpAndSettle();
    expect(ecoSection, findsOneWidget);
    expect(find.byKey(const ValueKey('parity-section-room64')), findsOneWidget);

    final bpSection = find.byKey(const ValueKey('parity-section-blueprint64'));
    await tester.scrollUntilVisible(bpSection, 400, scrollable: parityScroll);
    await tester.pumpAndSettle();
    expect(bpSection, findsOneWidget);

    final blindJump = find.byKey(const ValueKey('parity-bp64-compliance.hymt_territory_notice'));
    await tester.scrollUntilVisible(blindJump, 400, scrollable: parityScroll);
    await tester.pumpAndSettle();
    await tester.tap(blindJump);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('parity-matrix-view')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
