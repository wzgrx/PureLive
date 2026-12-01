import 'package:live_core/live_core.dart';
import 'package:test/test.dart';

void main() {
  test('official category URLs retain child type and parent without accepting lookalike hosts', () {
    final deep = DouyinApi.categoryFromLink('https://live.douyin.com/categorynew/4_103_1_2_1_1010016');
    expect(deep?.areaId, '1010016,1');
    expect(deep?.areaType, '103,4');
    expect(DouyinApi.categoryFromLink('https://live.douyin.com/category/1_1010016')?.areaId, '1010016,1');
    for (final bad in [
      'https://live.douyin.com.evil/category/1_1010016',
      'https://user@live.douyin.com/category/1_1010016',
      'file://live.douyin.com/category/1_1010016',
      'https://live.douyin.com/categorynew/1_2_3',
      'https://live.douyin.com/category/1_0',
      'https://live.douyin.com/category/1_2/extra',
    ]) {
      expect(DouyinApi.categoryFromLink(bad), isNull, reason: bad);
    }
  });
  test('room import uses typed partition metadata and preserves unknown identity', () {
    final area = DouyinApi.roomArea(
      {},
      roadMap: {
        'partition': {'id_str': '2', 'type': 1, 'title': '游戏'},
        'sub_partition': {
          'partition': {'id_str': '1010235', 'type': 1, 'title': '万象棋'},
        },
      },
    );
    expect(area?.areaId, '1010235,1');
    expect(area?.areaName, '万象棋');
    expect(area?.areaType, '2,1');
    expect(DouyinApi.roomArea({'title': '万象棋'}), isNull);
    expect(DouyinApi.normalizePartitionId(' 1010235, 1 '), '1010235,1');
    for (final bad in ['1010235', '-1,1', '0,1', '10,foo', '1,1,2', '1_2_bad']) {
      expect(DouyinApi.normalizePartitionId(bad), isNull, reason: bad);
    }
  });
}
