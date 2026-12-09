import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/search/search_model.dart';
import 'package:pure_live/features/search/search_order.dart';

AnchorResult anchor(String id, String name, {String platform = SiteIds.bilibili}) =>
    AnchorResult(platform, LiveAnchorItem(roomId: id, avatar: '', userName: name, liveStatus: true));

void main() {
  test('loaded anchor names are stable, unknown-last and retain exact source DTOs', () {
    final beta = anchor('9999999999999999999', 'Beta');
    final empty = anchor('5238680898680107949', '');
    final alpha = anchor('5238680898680107950', 'alpha');
    final tie = anchor('5238680898680107951', ' ALPHA ');
    final source = [beta, empty, alpha, tie];
    final ascending = sortLoadedSearchAnchors(source, RoomListOrder.nameAscending);
    expect(ascending, [alpha, tie, beta, empty]);
    expect(sortLoadedSearchAnchors(source, RoomListOrder.nameDescending), [beta, alpha, tie, empty]);
    expect(source, [beta, empty, alpha, tie]);
    for (final result in ascending) {
      final original = source.singleWhere((item) => item.key == result.key);
      expect(identical(result, original), isTrue);
      expect(identical(result.item, original.item), isTrue);
    }
    expect(ascending[2].item.roomId, '9999999999999999999');
  });

  test('loaded anchor platforms preserve legacy and do not invent unsupported metrics', () {
    final huya = anchor('h', 'H', platform: SiteIds.huya);
    final unknown = anchor('u', 'U', platform: 'generated-unknown');
    final bili = anchor('b', 'B');
    final source = [huya, unknown, bili];
    expect(sortLoadedSearchAnchors(source, RoomListOrder.platform), [bili, huya, unknown]);
    for (final order in [RoomListOrder.legacy, RoomListOrder.watchedTime, RoomListOrder.followedAt]) {
      expect(sortLoadedSearchAnchors(source, order), source);
    }
  });
}
