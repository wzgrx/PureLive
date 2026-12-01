import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';

import '../../support.dart';
import '../multiview/multiview_support.dart';
import 'live_play_support.dart';

class _SelectionSite extends FakeSite implements LiveSiteSelectedRoomResolver {
  new() : super(liveRoom());
  final selected = <(String?, bool)>[];
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async =>
      throw StateError('ID alone loses the selected broadcast');
  @override
  Future<LiveRoom> getSelectedRoomDetail(LiveRoom request, {bool refresh = false}) async {
    selected.add((request.link, refresh));
    return room.copyWith(link: request.link);
  }
}

class _SelectedRooms extends RoomsSite implements LiveSiteSelectedRoomResolver {
  int selected = 0;
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async =>
      throw StateError('ID alone loses the selected broadcast');
  @override
  Future<LiveRoom> getSelectedRoomDetail(LiveRoom request, {bool refresh = false}) async {
    selected++;
    return (await super.getRoomDetail(roomId: request.roomId)).copyWith(link: request.link);
  }
}

void main() {
  setUpAll(loadStrings);
  test('single-room entry and visible refresh retain the selected card context', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final site = _SelectionSite();
    final session = fakeSession(FakeEngine());
    final selected = liveRoom(link: 'https://live.example.invalid/selected-broadcast');
    final controller = LiveRoomController(
      room: selected,
      site: site,
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: false,
      store: store,
      refreshInterval: Duration.zero,
    );
    addTearDown(() async {
      controller.dispose();
      await session.dispose();
      await store.close();
    });
    await controller.start();
    await controller.refreshDetail();
    expect(site.selected, [(selected.link, false), (selected.link, true)]);
    expect(controller.room.link, selected.link);
  });
  test('a multiview assignment uses its own selected card instead of an ID-only lookup', () async {
    final store = await memoryStore();
    final site = _SelectedRooms();
    final controller = MultiviewController(
      siteOf: (_) => site,
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) => FakeDanmaku(),
      danmakuSupports: (_) => false,
      store: store,
    );
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    await controller.start();
    final selected = pickRoom('a').copyWith(link: 'https://live.example.invalid/selected-broadcast');
    await controller.assign(0, selected);
    expect(site.selected, 1);
    expect(controller.cells.first.room?.link, selected.link);
  });
}
