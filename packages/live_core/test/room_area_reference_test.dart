import 'package:live_core/live_core.dart';
import 'package:test/test.dart';

class _Site extends LiveSite {
  new(this.id, {required this.room, this.catalog = const []});
  @override
  final String id;
  @override
  String get name => id;
  final LiveRoom room;
  final List<LiveCategory> catalog;
  int catalogCalls = 0;
  int detailCalls = 0;
  bool failFirstCatalog = false;
  @override
  Future<List<LiveCategory>> getCategories(int page, int pageSize) async {
    catalogCalls++;
    if (failFirstCatalog && catalogCalls == 1) throw StateError('temporary catalog failure');
    return catalog;
  }

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    detailCalls++;
    return room;
  }
}

void main() {
  const actual = LiveArea(platform: 'twitch', areaId: '509658', shortName: 'just-chatting', areaName: 'Just Chatting');
  test('a full reference survives JSON and retires on a new broadcast or incompatible name', () {
    final old = LiveRoom(
      platform: 'twitch',
      roomId: 'creator',
      broadcastId: 'old',
      liveStatus: LiveStatus.live,
      area: 'Just Chatting',
      areaId: 'just-chatting',
      areaReference: actual,
    );
    final restored = LiveRoom.fromJson(old.toJson());
    expect(restored.areaReference!.areaId, '509658');
    expect(restored.areaReference!.shortName, 'just-chatting');
    final changed = old.mergeFrom(
      LiveRoom(platform: 'twitch', roomId: 'creator', broadcastId: 'new', liveStatus: LiveStatus.live),
    );
    expect(changed.areaReference, isNull);
    expect(changed.areaId, isNull);
    final renamed = old.mergeFrom(LiveRoom(platform: 'twitch', roomId: 'creator', area: 'Another game'));
    expect(renamed.areaReference, isNull);
    expect(renamed.areaId, isNull);
    expect(old.copyWith(clearAreaReference: true).areaReference, isNull);
    expect(old.copyWith(area: 'Another game').areaReference, isNull);
    final unrelated = LiveRoom(platform: 'twitch', roomId: 'creator', broadcastId: 'new').fillFromDetail(old);
    expect(unrelated.areaReference, isNull);
    expect(unrelated.areaId, isNull);
  });
  test('a new target retires an old label and future JSON keys do not erase routing', () {
    final old = LiveRoom(
      platform: 'twitch',
      roomId: 'creator',
      area: 'Just Chatting',
      areaId: 'just-chatting',
      areaReference: actual,
    );
    final changed = old.mergeFrom(LiveRoom(platform: 'twitch', roomId: 'creator', areaId: 'another-game'));
    expect(changed.area, isNull);
    expect(changed.areaReference, isNull);
    expect(changed.areaId, 'another-game');
    final copied = old.copyWith(areaId: 'another-game');
    expect(copied.area, isNull);
    expect(copied.areaReference, isNull);
    final json = old.toJson();
    (json['areaReference']! as Map<String, Object?>)['futureField'] = {'version': 2};
    final restored = LiveRoom.fromJson(json);
    expect(restored.areaReference!.toJson(), actual.toJson());
    for (final value in ['https://example.com/id', 'bad\nkey', 'x' * 257]) {
      expect(LiveRoom.fromJson({'platform': 'twitch', 'roomId': 'creator', 'areaId': value}).areaId, isNull);
    }
  });
  test('browsing metadata preserves its type and slug without becoming a stored real area', () {
    final room = LiveRoom(platform: 'twitch', roomId: 'creator', areaReference: actual, areaId: 'just-chatting');
    const filter = LiveArea(
      platform: 'twitch',
      areaType: 'popular',
      areaId: '509658',
      shortName: 'just-chatting',
      areaName: 'Current filter',
    );
    final observed = room.copyWith(browseContext: filter);
    expect(observed.areaReference!.toJson(), room.areaReference!.toJson());
    expect(observed.areaId, 'just-chatting');
    expect(observed.browseContext!.areaType, 'popular');
    expect(observed.browseContext!.shortName, 'just-chatting');
    expect(observed.toJson().containsKey('browseContext'), isFalse);
    expect(observed.toJson().containsKey('areaReference'), isTrue);
  });
  test('Twitch direct reference keeps its canonical game id and request slug', () async {
    final room = LiveRoom(platform: 'twitch', roomId: 'creator', areaReference: actual);
    final site = _Site('twitch', room: room);
    final target = await resolveRoomAreaReference(site: site, room: room);
    expect(target!.areaId, '509658');
    expect(target.shortName, 'just-chatting');
    expect(site.catalogCalls, 0);
    expect(site.detailCalls, 0);
  });
  test('CHZZK and Missevan scalar metadata resolve with their actual routing namespace', () {
    final chzzk = knownRoomAreaReference(LiveRoom(platform: 'chzzk', roomId: 'creator', areaId: 'GAME,game-id'))!;
    expect((chzzk.areaType, chzzk.areaId), ('GAME', 'game-id'));
    final missevan = knownRoomAreaReference(LiveRoom(platform: 'missevan', roomId: 'creator', areaId: '1'))!;
    expect((missevan.areaType, missevan.areaId), ('catalog_id', '1'));
  });
  test('JD and LOOK retain the official typed target instead of an untyped id', () async {
    for (final pair in [(SiteIds.jdLive, JdLiveApi.area), (SiteIds.lookLive, LookLiveApi.audioArea)]) {
      final (id, area) = pair;
      final room = LiveRoom(platform: id, roomId: 'creator', areaId: area.areaId);
      final site = _Site(
        id,
        room: room,
        catalog: [
          LiveCategory(id: 'official', name: 'Official', children: [area]),
        ],
      );
      final target = await resolveRoomAreaReference(site: site, room: room);
      expect(target!.areaType, 'official');
      expect(target.areaId, area.areaId);
      expect(site.detailCalls, 0);
    }
  });
  test('a failed YY catalog is retryable and resolves a page rather than a module id', () async {
    const page = LiveArea(platform: 'yy', areaType: 'actual-type', areaId: 'actual-page', areaName: 'Known name');
    final room = LiveRoom(platform: 'yy', roomId: 'creator', areaId: 'module-key', area: 'Known name');
    final site = _Site(
      'yy',
      room: room,
      catalog: [
        LiveCategory(id: 'group', name: 'Group', children: const [page]),
      ],
    )..failFirstCatalog = true;
    await expectLater(resolveRoomAreaReference(site: site, room: room), throwsStateError);
    final target = await resolveRoomAreaReference(site: site, room: room);
    expect(target!.areaId, 'actual-page');
    expect(target.areaType, 'actual-type');
    expect(site.catalogCalls, 2);
  });
  test('same-name different targets are unavailable instead of selecting the first', () async {
    final room = LiveRoom(platform: 'yy', roomId: 'creator', area: 'Duplicate');
    final site = _Site(
      'yy',
      room: room,
      catalog: [
        LiveCategory(
          id: 'group',
          name: 'Group',
          children: const [
            LiveArea(platform: 'yy', areaId: 'one', areaName: 'Duplicate'),
            LiveArea(platform: 'yy', areaId: 'two', areaName: 'Duplicate'),
          ],
        ),
      ],
    );
    expect(await resolveRoomAreaReference(site: site, room: room), isNull);
  });
}
