import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  test('all 168 proposed design cases preserve ordered identity on a move', () {
    final cases = File('../../design/blueprint64/room-cases.csv')
        .readAsLinesSync()
        .skip(1);
    expect(cases.length, 168);
    for (final line in cases) {
      final f = line.split(',');
      final before = RoomPlan.standard();
      before.rows[2] = f[8].split(' ');
      before.rows[3] = f[9].split(' ');
      final dst = f[5] == 'top' ? 2 : 3;
      final result = before.move(
        f[2],
        dst,
        target: f[6] == 'center' ? before.rows[dst][1] : null,
        side: f[6] == 'center'
            ? 0
            : f[6] == 'left'
            ? -1
            : 1,
      );
      expect(result?.rows[2].join(' '), f[10], reason: f.first);
      expect(result?.rows[3].join(' '), f[11], reason: f.first);
      expect(RoomPlan.decode(result!.toMap())!.rows, result.rows);
    }
  });
  test('protected actions, pins and invalid layouts', () {
    final p = RoomPlan.standard();
    expect(p.move('play', 0), isNull);
    expect(p.move('full', 1), isNull);
    expect(p.exchange()!.exchange()!.rows, p.rows);
    expect(p.move('follow', 2), isNull);
    p.pins.add('full');
    expect(p.exchange(), isNull);
    expect(p.move('pip', 3, target: 'full'), isNull);
    p.rows[2].add('pip');
    expect(RoomPlan.decode(p.toMap()), isNull);
  });
  testWidgets(
    'one production page: direct drag, undo, cancel, action dispatch and local draft',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(400, 870);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      var saves = 0;
      final taps = <String>[];
      var plan = RoomPlan.standard();
      await t.pumpWidget(
        MaterialApp(
          home: PortraitRoom64(
            title: '雪山',
            host: '户外',
            quality: '原画1080P60',
            video: const ColoredBox(color: Colors.black),
            discussion: LiveDiscussionPanel(
              messagesLabel: '弹幕列表',
              onMessages: () {},
              onHighlights: () {},
              featured: false,
              settings: DiscussionAction(
                '设置',
                const Icon(Icons.settings),
                () {},
              ),
              messages: const Text('消息'),
              composer: LocalMessageBar(onSend: (s) => taps.add(s)),
            ),
            onBack: () {},
            onMore: () {},
            actions: {
              for (final id in RoomPlan.allowed.keys) id: () => taps.add(id),
            },
            onSave: (p) {
              plan = p;
              saves++;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      Finder locate(String id) => find.byKey(ValueKey('room64-drag-$id'));
      Future<void> drag(String a, String b) async {
        final start = t.getCenter(locate(a)), end = t.getCenter(locate(b));
        final g = await t.startGesture(start);
        await t.pump(const Duration(milliseconds: 260));
        await t.pump();
        await g.moveTo(end);
        await t.pump();
        await g.up();
        await t.pumpAndSettle();
      }

      await drag('pip', 'full');
      expect(taps, isEmpty);
      expect(saves, 1);
      expect(plan.zone('pip'), 3);
      expect(plan.zone('full'), 2);
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(plan.zone('pip'), 2);
      expect(plan.zone('full'), 3);
      await t.tap(locate('tune'));
      await t.pump();
      await t.tap(locate('quality'));
      await t.pump();
      expect(taps, ['tune', 'quality']);
      await t.enterText(find.byType(TextField), 'hello');
      await drag('send', 'style');
      expect(plan.flag('left'), true);
      await t.pump(const Duration(seconds:5));
      await t.pumpAndSettle();
      expect(find.byType(SnackBar),findsNothing);
      expect(find.text('hello'), findsOneWidget);
      await t.longPress(find.byKey(const ValueKey('room64-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('room64-zone-3')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('room64-swap')));
      await t.pumpAndSettle();
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(plan.zone('full'), 3);
      expect(find.text('hello'), findsOneWidget);
    },
  );
  testWidgets('drag each supported tool in both directions on a narrow phone', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 680);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final taps = <String>[];
    var directions = 0;
    for (final id in RoomPlan.allowed.keys.where(
      (id) => RoomPlan.allowed[id]!.contains('23'),
    )) {
      final peer = id == 'play' ? 'full' : 'play';
      final plan = RoomPlan.standard();
      plan.rows[2] = [id];
      plan.rows[3] = [
        peer,
        if (![peer, id].contains('full')) 'full',
      ];
      expect(plan.valid, true);
      RoomPlan result = plan;
      await t.pumpWidget(
        MaterialApp(
          home: PortraitRoom64(
            key: ValueKey(id),
            title: '房间',
            host: '主播',
            initial: plan,
            quality: '原画1080P60',
            onSave: (v) => result = v,
            video: const ColoredBox(color: Colors.black),
            discussion: const SizedBox(),
            onBack: () {},
            onMore: () {},
            actions: {
              for (final a in RoomPlan.allowed.keys) a: () => taps.add(a),
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final dst in [3, 2]) {
        final home = find.byKey(ValueKey('room64-drag-$id'));
        final away = find.byKey(ValueKey('room64-drag-$peer'));
        final start = t.getCenter(home), end = t.getCenter(away);
        final g = await t.startGesture(start);
        await t.pump(const Duration(milliseconds: 280));
        await g.moveTo(end);
        await t.pump();
        await g.up();
        await t.pumpAndSettle();
        expect(result.zone(id), dst, reason: id);
        expect(result.zone(peer), 5 - dst);
        expect(t.takeException(), isNull);
        directions++;
      }
    }
    expect(directions, 30);
    expect(taps, isEmpty);
  });

  testWidgets(
    'live sibling displacement previews before drop without mutating plan, and cancel rolls back cleanly',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(400, 870);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);

      final roomKey = GlobalKey<PortraitRoom64State>();
      var saves = 0;
      var savedPlan = RoomPlan.standard();

      await t.pumpWidget(
        MaterialApp(
          home: PortraitRoom64(
            key: roomKey,
            title: '雪山',
            host: '户外',
            quality: '原画1080P60',
            video: const ColoredBox(color: Colors.black),
            discussion: const SizedBox(),
            onBack: () {},
            onMore: () {},
            actions: {for (final id in RoomPlan.allowed.keys) id: () {}},
            onSave: (p) {
              savedPlan = p;
              saves++;
            },
          ),
        ),
      );
      await t.pumpAndSettle();

      double slideX(String id) => t
          .widget<Transform>(find.byKey(ValueKey('room64-slide-$id')))
          .transform
          .getTranslation()
          .x;

      final playCenter = t.getCenter(find.byKey(const ValueKey('room64-drag-play')));
      final danRect = t.getRect(find.byKey(const ValueKey('room64-drag-dan')));
      // Hover near dan's left edge to trigger insertBefore live displacement.
      final hoverPoint = Offset(danRect.left + 4, danRect.center.dy);

      final gesture = await t.startGesture(playCenter);
      await t.pump(const Duration(milliseconds: 260));
      await t.pump();
      await gesture.moveTo(hoverPoint);
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));

      // Plan must NOT be mutated while hovering, while sibling 'reload' shifts left.
      expect(saves, 0);
      expect(roomKey.currentState!.plan.rows[3], [
        'play',
        'reload',
        'dan',
        'tune',
        'quality',
        'full',
      ]);
      expect(roomKey.currentState!.siblingOffsetFor('reload'), lessThan(-10));
      expect(slideX('reload'), lessThan(-10));

      // Move far away from any lane and release -> cancel rollback.
      await gesture.moveTo(const Offset(200, 620));
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();

      expect(saves, 0);
      expect(savedPlan.rows[3], [
        'play',
        'reload',
        'dan',
        'tune',
        'quality',
        'full',
      ]);
      expect(roomKey.currentState!.siblingOffsetFor('reload'), 0.0);
      expect(slideX('reload'), closeTo(0.0, 0.05));

      // Drag again to the same edge and drop -> commits exact previewed insertBefore.
      final commitGesture = await t.startGesture(playCenter);
      await t.pump(const Duration(milliseconds: 260));
      await t.pump();
      await commitGesture.moveTo(hoverPoint);
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      final previewOrder =
          roomKey.currentState!.previewResolution!.nextPlan!.rows[3];
      await commitGesture.up();
      await t.pumpAndSettle();

      expect(saves, 1);
      expect(savedPlan.rows[3], previewOrder);
      expect(savedPlan.rows[3], [
        'reload',
        'play',
        'dan',
        'tune',
        'quality',
        'full',
      ]);
      expect(slideX('reload'), closeTo(0.0, 0.05));
    },
  );

  testWidgets(
    'session guard rejects stale-revision commits, late post-cancel callbacks, and preserves 240ms stationary edit',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(400, 870);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);

      final roomKey = GlobalKey<PortraitRoom64State>();
      var saves = 0;

      await t.pumpWidget(
        MaterialApp(
          home: PortraitRoom64(
            key: roomKey,
            title: '雪山',
            host: '户外',
            quality: '原画1080P60',
            video: const ColoredBox(color: Colors.black),
            discussion: const SizedBox(),
            onBack: () {},
            onMore: () {},
            actions: {for (final id in RoomPlan.allowed.keys) id: () {}},
            onSave: (_) => saves++,
          ),
        ),
      );
      await t.pumpAndSettle();

      // 1. Mid-drag external revision bump must reject commit on drop.
      final pipCenter = t.getCenter(find.byKey(const ValueKey('room64-drag-pip')));
      final fullCenter = t.getCenter(find.byKey(const ValueKey('room64-drag-full')));
      final g1 = await t.startGesture(pipCenter);
      await t.pump(const Duration(milliseconds: 260));
      await g1.moveTo(fullCenter);
      await t.pump();
      // Simulate external plan update incrementing revision mid-drag.
      final mutated = roomKey.currentState!.plan.clone()..options['badge'] = 0;
      roomKey.currentState!.apply(mutated, save: false);
      await t.pump();
      await g1.up();
      await t.pumpAndSettle();

      expect(saves, 0);
      expect(roomKey.currentState!.plan.zone('pip'), 2);
      expect(roomKey.currentState!.plan.zone('full'), 3);

      // 2. Cancelling active drag ignores release drop cleanly.
      final g2 = await t.startGesture(pipCenter);
      await t.pump(const Duration(milliseconds: 260));
      await g2.moveTo(fullCenter);
      await t.pump();
      roomKey.currentState!.cancelDrag();
      await t.pump();
      await g2.up();
      await t.pumpAndSettle();
      expect(saves, 0);
      expect(roomKey.currentState!.plan.zone('pip'), 2);

      // 3. 240ms stationary long-press without movement still opens layout editor.
      final g3 = await t.startGesture(pipCenter);
      await t.pump(const Duration(milliseconds: 260));
      await g3.up();
      await t.pumpAndSettle();
      expect(find.text('布局与操作'), findsOneWidget);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'scaled canvas (Transform.scale 0.55) preserves edge insert, center swap, sibling displacement, and undo',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 960);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);

      final roomKey = GlobalKey<PortraitRoom64State>();
      var saves = 0;
      var savedPlan = RoomPlan.standard();

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: Transform.scale(
                scale: 0.55,
                child: SizedBox(
                  width: 400,
                  height: 870,
                  child: PortraitRoom64(
                    key: roomKey,
                    title: '雪山',
                    host: '户外',
                    quality: '原画1080P60',
                    video: const ColoredBox(color: Colors.black),
                    discussion: const SizedBox(),
                    onBack: () {},
                    onMore: () {},
                    actions: {for (final id in RoomPlan.allowed.keys) id: () {}},
                    onSave: (p) {
                      savedPlan = p;
                      saves++;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      double slideX(String id) => t
          .widget<Transform>(find.byKey(ValueKey('room64-slide-$id')))
          .transform
          .getTranslation()
          .x;

      // 1. Edge insert: drag 'full' into the right edge of 'play' under 0.55x scale.
      final fullCenter = t.getCenter(find.byKey(const ValueKey('room64-drag-full')));
      final playRect = t.getRect(find.byKey(const ValueKey('room64-drag-play')));
      expect(playRect.width, closeTo(48 * 0.55, 1.5));
      final playRightEdge = Offset(playRect.right - 2, playRect.center.dy);

      final gInsert = await t.startGesture(fullCenter);
      await t.pump(const Duration(milliseconds: 260));
      await t.pump();
      await gInsert.moveTo(playRightEdge);
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));

      final preview = roomKey.currentState!.previewResolution;
      expect(preview, isNotNull);
      expect(preview!.target?.dest, 'play');
      expect(preview.target?.intent, DropIntent64.insertAfter);
      expect(saves, 0);
      expect(roomKey.currentState!.siblingOffsetFor('reload'), greaterThan(10));
      expect(slideX('reload'), greaterThan(10));

      await gInsert.up();
      await t.pumpAndSettle();

      expect(saves, 1);
      expect(savedPlan.rows[3], [
        'play',
        'full',
        'reload',
        'dan',
        'tune',
        'quality',
      ]);
      expect(slideX('reload'), closeTo(0.0, 0.05));

      // 2. Undo restores exact original order.
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(saves, 2);
      expect(savedPlan.rows[3], [
        'play',
        'reload',
        'dan',
        'tune',
        'quality',
        'full',
      ]);

      // 3. Center swap: drag 'pip' onto exact center of 'full' under 0.55x scale.
      final pipCenter = t.getCenter(find.byKey(const ValueKey('room64-drag-pip')));
      final fullCenter2 = t.getCenter(find.byKey(const ValueKey('room64-drag-full')));
      final gSwap = await t.startGesture(pipCenter);
      await t.pump(const Duration(milliseconds: 260));
      await t.pump();
      await gSwap.moveTo(fullCenter2);
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));

      final swapPreview = roomKey.currentState!.previewResolution;
      expect(swapPreview?.target?.dest, 'full');
      expect(swapPreview?.target?.intent, DropIntent64.swap);

      await gSwap.up();
      await t.pumpAndSettle();

      expect(saves, 3);
      expect(savedPlan.zone('pip'), 3);
      expect(savedPlan.zone('full'), 2);

      // 4. Undo swap cleanly restores zones.
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(savedPlan.zone('pip'), 2);
      expect(savedPlan.zone('full'), 3);
      expect(t.takeException(), isNull);
    },
  );
}
