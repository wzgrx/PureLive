import 'package:live_core/live_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('renaming a custom followed area keeps identity, order and every other area', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    const one = LiveArea(platform: 'douyin', areaId: '1010016,1', areaType: '103,4', areaName: '旧名称');
    const two = LiveArea(platform: 'bilibili', areaId: '5', areaName: '音乐');
    await store.followAreas.add(one);
    await store.followAreas.add(two);
    expect(await store.followAreas.rename(one, '我的分类'), isTrue);
    final rows = await store.followAreas.all();
    expect(rows.map((a) => a.identityKey), [one.identityKey, two.identityKey]);
    expect(rows.first.areaName, '我的分类');
    expect(rows.first.areaType, '103,4');
    expect(rows.last.areaName, '音乐');
    expect(await store.followAreas.add(one), isFalse);
    expect(await store.followAreas.rename(one, ''), isFalse);
    await store.followAreas.remove(one);
    expect(await store.followAreas.rename(one, '不能复活'), isFalse);
    expect((await store.followAreas.all()).single.identityKey, two.identityKey);
  });
}
