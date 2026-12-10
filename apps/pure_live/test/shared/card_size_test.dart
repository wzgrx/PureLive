import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:pure_live/shared/rooms/room_cards.dart';

/// The columns a room grid gets for [size] at a [window] wide window whose
/// grid content is [content] wide (V02.47, BR-112).
int _columns(RoomCardSize size, {required double window, required double content}) => GridColumns.count(
  width: content,
  minItemWidth: (window >= 1200 ? 220 : GridColumns.roomMinWidth(window)) * size.scale,
  spacing: window >= 600 ? AppSpacing.md : AppSpacing.sm,
  padding: window >= 600 ? AppSpacing.md : AppSpacing.sm,
  max: size.maxColumns,
);

void main() {
  test('standard desktop grid caps cleanly at 4–5 readable columns (BR-112)', () {
    expect(RoomCardSize.standard.scale, 1);
    expect(RoomCardSize.standard.maxColumns, 5);
    expect(_columns(RoomCardSize.standard, window: 393, content: 393), 2);
    expect(_columns(RoomCardSize.standard, window: 1280, content: 1191), 4);
    expect(_columns(RoomCardSize.standard, window: 1920, content: 1831), 5);
    expect(_columns(RoomCardSize.standard, window: 2560, content: 2471), 5);
  });

  test('the six presets give distinct readable card densities on wide windows', () {
    expect([for (final size in RoomCardSize.values) _columns(size, window: 1920, content: 1831)], [7, 6, 5, 4, 3, 2]);
    expect([for (final size in RoomCardSize.values) _columns(size, window: 1280, content: 1191)], [6, 5, 4, 4, 3, 2]);
  });

  test('the large follows cards scale from their own smallest width', () {
    int favorites(RoomCardSize size) => GridColumns.count(
      width: 1831,
      minItemWidth: 300 * size.scale,
      spacing: AppSpacing.md,
      padding: AppSpacing.md,
      max: size.maxColumns,
    );
    expect(favorites(RoomCardSize.standard), 5);
    expect(favorites(RoomCardSize.large), 4);
    expect(favorites(RoomCardSize.xlarge), 3);
    expect(favorites(RoomCardSize.xxlarge), 2);
  });

  test('an unknown stored size reads as standard', () {
    expect(RoomCardSize.of('xlarge'), RoomCardSize.xlarge);
    expect(RoomCardSize.of('xxlarge'), RoomCardSize.xxlarge);
    expect(RoomCardSize.of('nonsense'), RoomCardSize.standard);
  });
}
