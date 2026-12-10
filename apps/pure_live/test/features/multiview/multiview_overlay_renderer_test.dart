import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_geometry.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/features/multiview/widgets/cell_danmaku.dart';
import 'package:pure_live/features/multiview/widgets/cell_view.dart';
import 'package:pure_live/features/multiview/widgets/wall.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';

import '../../qa_capture.dart';
import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'multiview_support.dart';

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);
MultiviewOverlayProjection _projection({
  int main = 0,
  MultiviewOverlayShape shape = MultiviewOverlayShape.circle,
  int revision = 1,
}) => MultiviewOverlayProjection(
  mainCellId: 100 + main,
  mainIndex: main,
  auxiliaries: [
    MultiviewOverlayPlacement(
      slotIndex: 0,
      cellId: 100 + (1 - main),
      cellIndex: 1 - main,
      anchor: MultiviewOverlayAnchor.topRight,
      style: MultiviewOverlayStyle(shape: shape, scale: .4, inset: false),
    ),
  ],
  parkedCellIds: const {102, 103},
  revision: revision,
);

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 225, child: child),
      ),
    ),
  ),
);
Future<int> _pixel(WidgetTester tester, Offset point) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('mask-root')));
  final image = (await tester.runAsync(boundary.toImage))!;
  final bytes = (await tester.runAsync(image.toByteData))!;
  final at = (point.dy.floor() * image.width + point.dx.floor()) * 4;
  final value = bytes.getUint8(at) << 16 | bytes.getUint8(at + 1) << 8 | bytes.getUint8(at + 2);
  image.dispose();
  return value;
}

final class _Cell extends StatefulWidget {
  const new({required this.index, super.key});
  final int index;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  @override
  Widget build(BuildContext context) => ColoredBox(color: widget.index == 0 ? _red : _blue);
}

void main() {
  testWidgets('issue325 circular mask clips painting and lets transparent corners hit the main cell', (tester) async {
    var mainTaps = 0;
    var auxTaps = 0;
    final projection = _projection();
    final frame = MultiviewOverlayGeometry.of(
      mainRect: const Rect.fromLTWH(0, 0, 400, 225),
      projection: projection,
    ).auxiliaries.single.rect;
    await _pump(
      tester,
      RepaintBoundary(
        key: const ValueKey('mask-root'),
        child: MultiviewWall(
          layout: MultiviewLayout.quad,
          count: 4,
          focused: 0,
          padding: 0,
          gap: 0,
          overlayProjection: projection,
          onOffscreen: (_) {},
          cellBuilder: (index, {required large, required nameInset}) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (index == 0) {
                mainTaps++;
              } else {
                auxTaps++;
              }
            },
            child: ColoredBox(color: index == 0 ? _red : _blue),
          ),
        ),
      ),
    );
    await tester.pump();
    final corner = frame.topLeft + const Offset(1, 1);
    expect(await _pixel(tester, corner), 0xff0000);
    expect(await _pixel(tester, frame.center), 0x0000ff);
    await tester.tapAt(corner);
    await tester.pump();
    expect(mainTaps, 1);
    expect(auxTaps, 0);
    await tester.tapAt(frame.center);
    await tester.pump();
    expect(mainTaps, 1);
    expect(auxTaps, 1);
  });
  testWidgets('issue325 lifted main controls paint and receive input above bottom auxiliaries', (tester) async {
    var footerTaps = 0;
    const green = Color(0xff00ff00);
    final original = _projection(shape: MultiviewOverlayShape.rectangle);
    final slot = original.auxiliaries.single;
    final projection = MultiviewOverlayProjection(
      mainCellId: 100,
      mainIndex: 0,
      auxiliaries: [
        MultiviewOverlayPlacement(
          slotIndex: slot.slotIndex,
          cellId: slot.cellId,
          cellIndex: slot.cellIndex,
          anchor: MultiviewOverlayAnchor.bottomRight,
          style: slot.style,
        ),
      ],
      parkedCellIds: original.parkedCellIds,
      revision: 1,
    );
    await _pump(
      tester,
      RepaintBoundary(
        key: const ValueKey('mask-root'),
        child: MultiviewWall(
          layout: MultiviewLayout.quad,
          count: 4,
          focused: 0,
          gap: 0,
          padding: 0,
          overlayProjection: projection,
          overlayMainFooter: GestureDetector(
            onTap: () => footerTaps++,
            child: const SizedBox(height: 40, width: 400, child: ColoredBox(color: green)),
          ),
          onOffscreen: (_) {},
          cellBuilder: (index, {required large, required nameInset}) => ColoredBox(color: index == 0 ? _red : _blue),
        ),
      ),
    );
    await tester.pump();
    const point = Offset(350, 205);
    expect(await _pixel(tester, point), 0x00ff00);
    await tester.tapAt(point);
    expect(footerTaps, 1);
    expect(await _pixel(tester, const Offset(350, 150)), 0x0000ff);
  });
  testWidgets('issue325 shape and main promotion preserve the exact keyed cell elements', (tester) async {
    final keys = [GlobalKey(), GlobalKey()];
    final hidden = <Set<int>>[];
    Widget wall(MultiviewOverlayProjection p) => MultiviewWall(
      layout: MultiviewLayout.quad,
      count: 4,
      focused: 0,
      overlayProjection: p,
      visibilityToken: p.revision,
      onOffscreen: hidden.add,
      cellBuilder: (index, {required large, required nameInset}) => _Cell(key: keys[index], index: index),
    );
    await _pump(tester, wall(_projection(shape: MultiviewOverlayShape.rounded)));
    await tester.pump();
    final first = [keys[0].currentState, keys[1].currentState];
    expect(hidden.last, {2, 3});
    await _pump(tester, wall(_projection(main: 1, revision: 2)));
    await tester.pump();
    expect(keys[0].currentState, same(first[0]));
    expect(keys[1].currentState, same(first[1]));
    expect(find.byType(_Cell), findsNWidgets(2));
    expect(hidden.last, {2, 3});
  });
  testWidgets('issue325 compact auxiliary chat really enters a lane under the global 20 percent preset', (
    tester,
  ) async {
    final messages = StreamController<LiveMessage>.broadcast();
    addTearDown(messages.close);
    const base = DanmakuLook(area: .2, topMargin: 30, bottomMargin: 30, speed: 20);
    final compact = multiviewOverlayDanmakuLook(base, const Size(120, 66));
    expect(base.area, .2);
    expect(base.topMargin, 30);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SizedBox(
            width: 120,
            height: 66,
            child: DanmakuOverlay(
              key: const ValueKey('aux-chat'),
              messages: messages.stream,
              retractions: const Stream<LiveRetraction>.empty(),
              look: compact,
              fps: 60,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    messages.add(
      const LiveMessage(
        type: LiveMessageType.chat,
        userName: 'u',
        message: 'aux-only',
        color: LiveMessageColor.white,
        messageId: 'aux-one',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final state = tester.state<DanmakuOverlayState>(find.byKey(const ValueKey('aux-chat')));
    expect(state.debugFlying.map((item) => item.$1.message), contains('aux-only'));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final (size, fill, scale, textScale) in [
    (const Size(393, 852), true, .28, 1.0),
    (const Size(852, 393), true, .28, 1.0),
    (const Size(1280, 720), true, .28, 1.0),
    (const Size(960, 540), true, .28, 1.0),
    (const Size(393, 852), false, .28, 1.0),
    (const Size(740, 320), false, .28, 1.0),
    (const Size(320, 852), true, .45, 2.0),
  ]) {
    testWidgets(
      'issue325 circular real cell states and whole-cell actions remain reachable at $size fill:$fill scale:$scale text:$textScale',
      (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await prepareQaFonts(tester);
        await tester.runAsync(loadStrings);
        final services = (await tester.runAsync(testServices))!;
        final site = RoomsSite()..failing.add('failed');
        final controller = MultiviewController(
          store: services.store,
          siteOf: (_) => site,
          persistSession: false,
          maxCells: 4,
          newSession: ({config}) => fakeSession(FakeEngine()),
          danmakuFor: (_) => FakeDanmaku(),
          danmakuSupports: (_) => false,
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
          controller.dispose();
          await tester.runAsync(services.close);
        });
        await tester.runAsync(() async {
          await controller.assign(0, pickRoom('main'));
          await controller.assign(2, pickRoom('failed'));
          await controller.assign(3, pickRoom('playing'));
        });
        expect(controller.cells.map((cell) => cell.stage), [
          CellStage.playing,
          CellStage.empty,
          CellStage.failed,
          CellStage.playing,
        ]);
        final taps = <int>[];
        final menus = <int>[];
        final projection = MultiviewOverlayProjection(
          mainCellId: controller.cells[0].id,
          mainIndex: 0,
          auxiliaries: [
            for (final (index, anchor) in [
              (1, MultiviewOverlayAnchor.topLeft),
              (2, MultiviewOverlayAnchor.topRight),
              (3, MultiviewOverlayAnchor.bottomRight),
            ])
              MultiviewOverlayPlacement(
                slotIndex: index - 1,
                cellId: controller.cells[index].id,
                cellIndex: index,
                anchor: anchor,
                style: MultiviewOverlayStyle(shape: MultiviewOverlayShape.circle, borderEnabled: true, scale: scale),
              ),
          ],
          parkedCellIds: const {},
          revision: 1,
        );
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Scaffold(
              body: MultiviewWall(
                layout: MultiviewLayout.quad,
                count: 4,
                focused: 0,
                fillAvailable: fill,
                padding: 0,
                gap: 0,
                overlayProjection: projection,
                onOffscreen: (_) {},
                cellBuilder: (index, {required large, required nameInset}) => MultiviewCellView(
                  key: ValueKey('state-cell-$index'),
                  cell: controller.cells[index],
                  nameInset: nameInset,
                  position: index + 1,
                  audible: index == 0,
                  pickTarget: index == 1,
                  keepScreenOn: false,
                  onTap: () => taps.add(index),
                  onLongPress: index == 1 ? null : () => menus.add(index),
                  onRetry: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        final frames = MultiviewOverlayGeometry.of(
          mainRect: WallGeometry.of(
            MultiviewLayout.single,
            width: size.width,
            height: size.height,
            padding: 0,
            gap: 0,
            fillAvailable: fill,
          ).cells.single,
          projection: projection,
        ).auxiliaries;
        final topLeft = frames.singleWhere((frame) => frame.placement.cellIndex == 1).rect;
        final mainMarks = tester.getRect(find.byKey(const ValueKey('multiview-corner-marks-1')));
        expect(
          mainMarks.left,
          greaterThanOrEqualTo(topLeft.right),
          reason: 'the real main identity row must clear the top-left auxiliary instead of peeking out behind it',
        );
        final topRight = frames.singleWhere((frame) => frame.placement.cellIndex == 2).rect;
        expect(
          mainMarks.right,
          lessThanOrEqualTo(topRight.left),
          reason: 'the main identity row must also stay clear of the top-right auxiliary',
        );
        await tester.tapAt(frames.singleWhere((frame) => frame.placement.cellIndex == 1).rect.center);
        await tester.pump(const Duration(seconds: 1));
        expect(taps, [1]);
        for (final index in [2, 3]) {
          await tester.longPressAt(frames.singleWhere((frame) => frame.placement.cellIndex == index).rect.center);
          await tester.pump(const Duration(seconds: 1));
        }
        expect(menus, [2, 3]);
        expect(tester.takeException(), isNull);
        if (scale > .4) {
          final semantics = tester.ensureSemantics();
          try {
            await tester.pump();
            final mainSemantics = tester.getSemantics(find.byKey(const ValueKey('multiview-cell-1')));
            expect(
              mainSemantics.getSemanticsData().label,
              contains('主播main'),
              reason: 'even when the legal maximum windows leave no caption width, the full main identity remains available',
            );
          } finally {
            semantics.dispose();
          }
        }
        if (!fill && size.width == 393) {
          final failed = find.byKey(const ValueKey('state-cell-2'));
          expect(
            find.descendant(of: failed, matching: find.text(i18n('multiview_play_failed'))),
            findsNothing,
            reason: 'a 62px circle uses a readable state symbol instead of shrinking a full status row',
          );
          expect(
            find.descendant(
              of: failed,
              matching: find.byWidgetPredicate(
                (widget) => widget is Semantics && widget.properties.label == i18n('multiview_play_failed'),
              ),
            ),
            findsOneWidget,
          );
        }
        // Real cell state widgets with a fake playback engine: this is no native
        // decoded-video, actual-device or frame-rate acceptance claim.
        await captureQaFrame(
          tester,
          'issue325-cell-states-${size.width.toInt()}x${size.height.toInt()}${fill ? '' : '-default'}',
        );
      },
    );
  }

  testWidgets('A07.51 circular cell paints outer anti-aliased ring outside ClipPath and shows docked bottom pill', (
    tester,
  ) async {
    await tester.runAsync(loadStrings);
    final services = (await tester.runAsync(testServices))!;
    final site = RoomsSite();
    final controller = MultiviewController(
      store: services.store,
      siteOf: (_) => site,
      persistSession: false,
      maxCells: 4,
      newSession: ({config}) => fakeSession(FakeEngine()),
      danmakuFor: (_) => FakeDanmaku(),
      danmakuSupports: (_) => false,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      controller.dispose();
      await tester.runAsync(services.close);
    });
    await tester.runAsync(() async {
      await controller.assign(0, pickRoom('main'));
      await controller.assign(1, pickRoom('aux'));
    });

    Widget buildWall({required bool showBadge, required bool auxAudible}) {
      final projection = MultiviewOverlayProjection(
        mainCellId: controller.cells[0].id,
        mainIndex: 0,
        auxiliaries: [
          MultiviewOverlayPlacement(
            slotIndex: 0,
            cellId: controller.cells[1].id,
            cellIndex: 1,
            anchor: MultiviewOverlayAnchor.topRight,
            style: MultiviewOverlayStyle(
              shape: MultiviewOverlayShape.circle,
              borderEnabled: true,
              borderWidth: 2,
              showBadge: showBadge,
            ),
          ),
        ],
        parkedCellIds: const {},
        revision: showBadge ? 1 : 2,
      );
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SizedBox(
            width: 480,
            height: 270,
            child: MultiviewWall(
              layout: MultiviewLayout.quad,
              count: 2,
              focused: 0,
              padding: 0,
              gap: 0,
              overlayProjection: projection,
              isCellAudible: (i) => auxAudible ? i == 1 : i == 0,
              onOffscreen: (_) {},
              cellBuilder: (index, {required large, required nameInset}) => MultiviewCellView(
                key: ValueKey('ring-cell-$index'),
                cell: controller.cells[index],
                nameInset: nameInset,
                position: index + 1,
                audible: auxAudible ? index == 1 : index == 0,
                pickTarget: false,
                keepScreenOn: false,
                onTap: () {},
                onLongPress: null,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(buildWall(showBadge: true, auxAudible: true));
    await tester.pump();
    // Single merged outer audio ring sits OUTSIDE ClipPath (not a descendant of ClipPath).
    final outerRing = find.byKey(const ValueKey('multiview-audio-outline'));
    expect(outerRing, findsOneWidget);
    expect(
      find.ancestor(of: outerRing, matching: find.byType(ClipPath)),
      findsNothing,
      reason: 'A07.51 outer anti-aliased ring must paint outside ClipPath',
    );
    // Docked bottom-arc pill identifies cell number and audio source.
    final pill = find.byKey(const ValueKey('multiview-circle-pill-2'));
    expect(pill, findsOneWidget);
    expect(find.descendant(of: pill, matching: find.text('2')), findsOneWidget);
    expect(find.descendant(of: pill, matching: find.byKey(const ValueKey('multiview-audio-badge'))), findsOneWidget);

    // Non-audible circular cell paints user border outside ClipPath and hides audio icon on pill.
    await tester.pumpWidget(buildWall(showBadge: true, auxAudible: false));
    await tester.pump();
    final userBorder = find.byKey(const ValueKey('multiview-overlay-border'));
    expect(userBorder, findsOneWidget);
    expect(find.ancestor(of: userBorder, matching: find.byType(ClipPath)), findsNothing);
    expect(find.descendant(of: pill, matching: find.byKey(const ValueKey('multiview-audio-badge'))), findsNothing);

    // Toggling showBadge off hides the circular pill cleanly.
    await tester.pumpWidget(buildWall(showBadge: false, auxAudible: false));
    await tester.pump();
    expect(pill, findsNothing);
  });
}
