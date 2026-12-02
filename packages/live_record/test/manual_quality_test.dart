import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:test/test.dart';

void main() {
  test('manual source tiers require an explicit recording preference', () {
    const normal = [LivePlayQuality(quality: '原画', id: 0), LivePlayQuality(quality: '流畅', id: 1)];
    const choices = [...normal, HuyaApi.trueOriginal];
    expect(RecordStreamResolver.orderQualities(choices, '流畅').map((q) => q.selectionId), [1, 0]);
    expect(RecordStreamResolver.orderQualities(choices, '真原画').first.selectionId, -1);
  });
}
