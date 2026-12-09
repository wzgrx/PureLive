import 'package:live_core/live_core.dart';
import 'package:live_danmaku/src/gift_progress.dart';
import 'package:test/test.dart';

LiveMessage snapshot(String group, int total) => LiveMessage(
  type: LiveMessageType.gift,
  userName: 'Generated viewer',
  message: 'Same generated gift text',
  color: LiveMessageColor.white,
  data: LiveGift(name: 'Generated gift', id: 'same-gift', count: total, comboKey: group, comboTotal: total),
);

void main() {
  test('gift progress accepts distinct groups with identical text and only increases each retained total', () {
    final gate = GiftSnapshotGate(capacity: 2);
    expect(gate.accept(snapshot('group-a', 1)), isTrue);
    expect(gate.accept(snapshot('group-a', 1)), isFalse);
    expect(gate.accept(snapshot('group-a', 3)), isTrue);
    expect(gate.accept(snapshot('group-a', 2)), isFalse);
    expect(gate.accept(snapshot('group-b', 3)), isTrue);
    expect(gate.accept(snapshot('group-b', 3)), isFalse);
    expect(gate.length, 2);
  });

  test('gift cache stays bounded under rejected snapshots and forgets groups on explicit clear', () {
    final gate = GiftSnapshotGate(capacity: 2);
    expect(gate.accept(snapshot('group-a', 2)), isTrue);
    for (var index = 0; index < 1000; index++) {
      expect(gate.accept(snapshot('group-a', 1)), isFalse);
    }
    expect(gate.length, 1);
    for (var index = 0; index < 20; index++) {
      expect(gate.accept(snapshot('group-$index', 1)), isTrue);
      expect(gate.length, lessThanOrEqualTo(2));
    }
    gate.clear();
    expect(gate.length, 0);
    expect(gate.accept(snapshot('group-a', 1)), isTrue);
  });
}
