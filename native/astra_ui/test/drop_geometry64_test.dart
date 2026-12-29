import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/src/layout64/drop_geometry64.dart';
import 'package:purelive_astra_ui/src/room64/plan.dart';

SlotSnapshot64 slot(
  String id,
  double x, {
  double width = 48,
  int row = 0,
  int? group,
  bool overflow = false,
}) => SlotSnapshot64(
  id: id,
  zone: 3,
  rect: Rect.fromLTWH(x, row * 48.0, width, 48),
  rowIndex: row,
  anchorGroup: group,
  isOverflow: overflow,
);

void main() {
  late RoomPlan plan;
  setUp(() => plan = RoomPlan.standard());

  DropResolution64 hover(
    String id,
    double x, {
    double y = 24,
    int zone = 3,
    int align = 0,
    bool dual = false,
    bool replay = false,
    double gap = 0,
    double viewport = 400,
    List<SlotSnapshot64> slots = const [],
    DropResolution64? previous,
  }) => DropGeometry64.resolve(
    plan: plan,
    dragId: id,
    snapshot: RoomDropSnapshot64(
      lanes: [
        LaneSnapshot64(
          zone: zone,
          bounds: Rect.fromLTWH(0, 0, 400, dual ? 96 : 48),
          slots: slots,
          align: align,
          dualRow: dual,
          safeGap: gap,
        ),
      ],
      viewportWidth: viewport,
      archiveRestricted: replay,
    ),
    pointer: Offset(x, y),
    previous: previous,
  );

  test('strict side thresholds, pixel hysteresis and degenerate widths', () {
    const box = Rect.fromLTWH(10, 0, 100, 48);
    for (final (x, side) in [(32, -1), (33, 0), (87, 0), (88, 1)]) {
      expect(DropGeometry64.sideForRect(box, x.toDouble()), side);
    }
    int side(double x, int was) => DropGeometry64.sideForRect(
      box, x, previousSide: was, hysteresisPx: 8,
    );
    expect(side(39, -1), -1);
    expect(side(42, -1), 0);
    expect(side(92, 0), 0);
    expect(side(96, 0), 1);
    expect(side(82, 1), 1);
    expect(side(24, 0), -1);
    for (final width in [0.0, 1e-7, double.nan, double.infinity]) {
      expect(DropGeometry64.sideForRect(Rect.fromLTWH(0, 0, width, 48), 5), 0);
    }
  });

  test('fields use their own zone and send uses the viewport center', () {
    for (final (x, left) in [(119, 1), (120, 0)]) {
      final r = hover('send', x.toDouble(), zone: 6, viewport: 240);
      expect(r.target!.intent, DropIntent64.fieldOption);
      expect(r.target!.dest, isNull);
      expect(r.nextPlan!.options['left'], left);
      expect(r.siblingOffsets, isEmpty);
    }
    expect(hover('send', 1, zone: 6, viewport: 0).target!.side, 0);
    for (final (id, zone, key) in [
      ('heading', 1, 'hostFirst'), ('tabs', 4, 'reverse'), ('fields', 5, 'nameFirst'),
    ]) {
      expect(hover(id, 10).target, isNull);
      expect(hover(id, 200, zone: zone).nextPlan!.flag(key), isTrue);
      plan.options[key] = 1;
      expect(hover(id, 200, zone: zone).nextPlan!.flag(key), isFalse);
    }
  });

  test('pill width and safe gap drive hits and shifts, overflow is excluded', () {
    final slots = [
      slot('tune', 0), slot('quality', 53, width: 92), slot('full', 145),
      slot('+', 193), slot('more', 241, overflow: true),
    ];
    final gap = hover('pip', 51, slots: slots, gap: 5);
    expect(hover('pip', 54, slots: slots, gap: 5).target!.dest, 'quality');
    expect(gap.target!.dest, 'tune');
    expect(gap.target!.intent, DropIntent64.insertAfter);
    expect(gap.siblingOffsets.keys, unorderedEquals(['quality', 'full']));
    final r = hover('quality', 3, slots: slots, gap: 5);
    expect(r.target!.intent, DropIntent64.insertBefore);
    expect(r.siblingOffsets, {'tune': 97.0});
    expect(r.pointer, const Offset(3, 24));
    final applied = DropGeometry64.applyTarget(plan, 'quality', r.target!);
    expect(DropGeometry64.plansEqual(r.nextPlan!, applied!), isTrue);
    expect(plan.rows[3].last, 'full');
    for (final x in [217.0, 260.0]) {
      expect(hover('pip', x, slots: slots).target!.dest, isNull);
    }
  });

  test('swap shifts intermediates by the difference in measured widths', () {
    plan.rows[3].insert(4, 'line');
    final slots = [
      slot('tune', 0), slot('line', 48, width: 70), slot('quality', 118, width: 86),
    ];
    final swap = hover('tune', 160, slots: slots);
    expect(swap.target!.intent, DropIntent64.swap);
    expect(swap.siblingOffsets, {'quality': -118.0, 'line': 38.0});
    expect(hover('pip', 160, slots: slots).siblingOffsets, isEmpty);
    final own = hover('quality', 122, slots: slots);
    expect(own.target!.dest, 'quality');
    expect(own.changed || own.canCommit, isFalse);
    expect(own.siblingOffsets, isEmpty);
  });

  test('group reorders stay local and open space picks the middle anchor', () {
    plan.options['lower'] = 4;
    final slots = [
      slot('play', 0, group: 0), slot('reload', 48, group: 0),
      slot('full', 352, group: 2),
    ];
    final r = hover('play', 94, align: 4, slots: slots);
    expect(r.siblingOffsets, {'reload': -48.0});
    final middle = hover('play', 200, align: 4, slots: slots);
    expect(middle.target, const DropTarget64(
      zone: 3, side: 0, group: 1, intent: DropIntent64.emptyLane,
    ));
    expect(middle.nextPlan!.anchor('play'), 1);
    expect(middle.siblingOffsets, isEmpty);
    expect(hover('play', 354, align: 4, slots: slots).siblingOffsets, isEmpty);
    expect(hover('play', 398, align: 4, slots: slots).siblingOffsets,
        {'full': -48.0});
  });

  test('dual rows isolate collision, swaps and insertion offsets', () {
    final slots = [
      slot('play', 0), slot('reload', 48),
      slot('dan', 0, row: 1), slot('tune', 48, row: 1),
    ];
    final top = hover('play', 94, slots: slots, dual: true);
    expect(top.siblingOffsets, {'reload': -48.0});
    final bottom = hover('play', 50, y: 75, slots: slots, dual: true);
    expect(bottom.target!.rowIndex, 1);
    expect(bottom.target!.dest, 'tune');
    expect(bottom.siblingOffsets, {'tune': 48.0});
    expect(hover('play', 72, y: 75, slots: slots, dual: true).siblingOffsets,
        isEmpty);
  });

  test('cross-lane insert follows alignment and clamps at the bounds', () {
    final slots = [slot('play', 8), slot('reload', 56), slot('full', 345)];
    for (final (align, expected) in [
      (0, {'reload': 48.0, 'full': 7.0}),
      (1, {'play': -8.0}),
      (2, {'play': -8.0, 'reload': 24.0, 'full': 7.0}),
      (3, {'play': -8.0, 'reload': 24.0, 'full': 7.0}),
    ]) {
      final r = hover('pip', 57, slots: slots, align: align);
      expect(r.siblingOffsets, expected);
    }
  });

  test('empty space preserves follow side and single-item alignment', () {
    expect(hover('follow', 12, zone: 1).nextPlan!.flag('followLeft'), isTrue);
    plan.rows[2] = ['pip'];
    plan.rows[3] = ['play', 'full'];
    for (final (x, align) in [(1, 0), (200, 2), (399, 1)]) {
      final r = hover('pip', x.toDouble(), zone: 2);
      expect(r.nextPlan!.getValue('upper'), align);
    }
    plan.rows[2].add('full');
    plan.rows[3].remove('full');
    final only = hover('play', 49, slots: [slot('play', 0)]);
    expect(only.target!.dest, isNull);
    expect(only.nextPlan!.getValue('lower'), 0);
  });

  test('first hover is immediate, then slot and side changes resist wobble', () {
    final slots = [slot('play', 0), slot('reload', 48)];
    DropResolution64 at(double x, [DropResolution64? previous]) =>
        hover('pip', x, slots: slots, previous: previous);
    final first = at(47);
    expect(first.target!.dest, 'play');
    expect(at(49).target!.dest, 'reload');
    expect(at(50, first).target, first.target);
    final switched = at(57, first);
    expect(switched.target!.dest, 'reload');
    expect(at(62, switched).target!.side, -1);
    expect(at(71, switched).target!.side, 0);
  });

  test('pins, required tools, replay and incompatible swaps are rejected', () {
    final slots = [slot('play', 0)];
    expect(hover('play', 1, zone: 0).target, isNull);
    expect(hover('pip', 1, zone: 0, replay: true).nextPlan!.zone('pip'), -1);
    expect(hover('pip', 1, zone: 1, replay: true).target, isNull);
    expect(hover('pip', 1, replay: true).canCommit, isTrue);
    expect(hover('pip', -1).target, isNull);
    plan.rows[1].add('cast');
    expect(hover('cast', 24, slots: slots).canCommit, isFalse);
    plan.pins.add('play');
    expect(hover('play', 10, zone: 2).target, isNull);
    final r = hover('pip', 24, slots: slots);
    expect(r.canCommit, isFalse);
    expect(r.nextPlan, isNull);
    expect(r.siblingOffsets, isEmpty);
  });
}
