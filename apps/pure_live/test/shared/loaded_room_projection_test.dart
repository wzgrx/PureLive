import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_feed.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';

import '../support.dart';

final class _LoadedSource implements RoomSource {
  new(this.rooms);
  final List<LiveRoom> rooms;
  int calls = 0;
  @override
  Future<RoomChunk> next(CancelToken cancel) async {
    calls++;
    return RoomChunk(rooms, hasMore: false);
  }

  @override
  RoomSource restart() => throw StateError('Local projection must not refresh the source');
}

Future<void> turn(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump();
}

void main() {
  testWidgets('loaded visible rooms sort before page slicing without refetch or cache mutation', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    await tester.runAsync(loadStrings);
    final source = _LoadedSource([
      LiveRoom(platform: SiteIds.bilibili, roomId: 'c', nick: 'Charlie'),
      LiveRoom(platform: SiteIds.bilibili, roomId: 'a', nick: 'Alpha'),
      LiveRoom(platform: SiteIds.bilibili, roomId: 'b', nick: 'Bravo'),
      LiveRoom(platform: SiteIds.bilibili, roomId: 'hidden', nick: 'A0 Hidden'),
      LiveRoom(platform: SiteIds.bilibili, roomId: 'd', nick: 'Delta'),
    ]);
    final feed = RoomFeed(platform: SiteIds.bilibili, source: source, visible: (room) => room.roomId != 'hidden');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 10));
      feed.dispose();
      await tester.runAsync(services.close);
    });
    await tester.runAsync(() => feed.open(count: 5));
    final cacheBefore = feed.allRooms;
    feed.page = 2;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().light,
            home: Scaffold(
              body: RoomFeedView(
                feed: feed,
                keyPrefix: 'loaded-sort',
                pageSize: 2,
                sortingSurface: RoomListSurface.popular,
                empty: (
                  icon: AppIcons.coverPlaceholder,
                  title: 'Generated empty',
                  subtitle: ({required desktop}) => 'Generated empty',
                ),
                hiddenNote: (count) => 'Generated hidden $count',
                onShowHidden: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await turn(tester);
    List<String> shown() =>
        tester.widgetList<RoomGridCard>(find.byType(RoomGridCard)).map((card) => card.room.roomId).toList();
    expect(shown(), ['b', 'd']);
    expect(feed.page, 2);
    expect(source.calls, 1);
    await tester.runAsync(
      () => services.store.roomListPreferences.setOrder(RoomListSurface.popular, RoomListOrder.nameAscending),
    );
    await turn(tester);
    expect(feed.page, 1);
    expect(shown(), ['a', 'b']);
    expect(shown(), isNot(contains('hidden')));
    expect(source.calls, 1);
    expect(identical(feed.allRooms, cacheBefore), isTrue);
    expect(feed.allRooms.map((room) => room.roomId), ['c', 'a', 'b', 'hidden', 'd']);
    expect(tester.takeException(), isNull);
  });
}
