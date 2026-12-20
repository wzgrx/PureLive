import 'dart:async';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeDecoder implements Decoder {
  final ready = Completer<void>();
  bool closed = false;
  @override
  Future<void> open(Line line) async {}
  @override
  Future<void> get rendered => ready.future;
  @override
  Stream<Failure> get failures => const Stream.empty();
  @override
  Future<void> volume(double percent) async {}
  @override
  Future<void> pause(bool paused) async {}
  @override
  Future<void> close() async {
    closed = true;
  }
}

final class _LookupSite implements LocalizedDirectory, ListingRevisions {
  _LookupSite(this.id, this.load);
  final Future<List<Room>> Function(int page) load;
  @override
  final String id;
  @override
  String get title => id;
  @override
  String catalogLanguage = 'zh';
  @override
  String get broadcastFilter => '';
  @override
  Set<Capability> get capabilities => {Capability.search};
  @override
  Room? recognize(String input) => null;
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) => load(page);
  @override
  Future<StreamInfo> resolve(Room room) => throw UnsupportedError('search only');
  @override
  Room? reviseListing(Room previous, Room incoming, {required bool search}) =>
      previous.name == incoming.name ? incoming : null;
}

void main() {
  test('switching profiles releases a slow search and language refresh keeps other sites', () async {
    final stale = Completer<List<Room>>();
    var revision = 0;
    final run = LiveLookup(() {}, ensureChannels: () async {},
        profileRevision: (id) => id == 'a' ? revision : 0);
    Room hit(String id, String label) =>
        Room(RoomId(id, '1'), name: label, title: label);
    final a = _LookupSite('a', (page) async {
      expect(page, 1);
      if (revision == 0) return stale.future;
      return [hit('a', 'new')];
    });
    final b = _LookupSite('b', (_) async => [hit('b', 'kept')]);
    final first = run.start('live', [a, b], streamers: false);
    await Future<void>.delayed(Duration.zero);
    revision++;
    expect(run.invalidateSite('a'), isTrue);
    await first.timeout(const Duration(seconds: 2));
    expect(run.busy, isFalse);
    await run.next(retry: true, only: 'a');
    final rows = run.sorted(LookupOrder.platform, offline: true);
    expect(rows.map((r) => r.name), ['new', 'kept']);
    stale.complete([hit('a', 'old')]);
    await Future<void>.delayed(Duration.zero);
    expect(run.sorted(LookupOrder.platform, offline: true), same(rows));
    a.catalogLanguage = 'en';
    expect(run.invalidateLanguages(), {'a'});
    expect(run.sorted(LookupOrder.platform, offline: true).single.name, 'kept');
    expect(run.failures.keys, ['a']);
    await run.next(retry: true, only: 'a');
    expect(run.size, 2);
  });

  test('a replaced search row counts as progress even when the total stays flat', () async {
    Room hit(String key, String name) => Room(RoomId('a', key), name: name, title: name);
    final source = _LookupSite('a', (page) async => switch (page) {
      1 || 2 => [hit('1', 'first')],
      3 => [hit('1', 'conflict'), hit('2', 'second')],
      _ => [hit('3', 'third')],
    });
    final run = LiveLookup(() {}, ensureChannels: () async {});
    await run.start('live', [source], streamers: false);
    await run.next();
    await run.next();
    expect(run.sorted(LookupOrder.smart, offline: true).single.name, 'second');
    expect(run.hasMore, isTrue);
    await run.next();
    expect(run.size, 2);
  });

  test(
    'A slow first frame cannot change a later visit or create phantom history',
    () async {
      final lib = RoomStore.open(':memory:');
      addTearDown(lib.close);
      final devices = <FakeDecoder>[];
      final s = WatchSession(Catalog([const DirectSource()]), lib, () {
        final out = FakeDecoder();
        devices.add(out);
        return out;
      }, () {});
      final a = DirectSource.media(Uri.parse('https://example.org/a.mp4'));
      final b = DirectSource.media(Uri.parse('https://example.org/b.mp4'));
      final call1 = s.enter(a);
      await Future<void>.delayed(Duration.zero);
      final call2 = s.enter(b);
      await Future<void>.delayed(Duration.zero);
      expect(lib.history, isEmpty);
      expect(devices.first.closed, isTrue);
      devices.last.ready.complete();
      await call2;
      devices.first.ready.complete();
      await call1;
      expect(s.room?.id, b.id);
      expect(lib.history.single.id, b.id);
      await s.leave();
      expect(devices.every((v) => v.closed), isTrue);
    },
  );
  test('repeated favorites merge preserves newer local preferences and rejects malformed data', () {
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    store.setPreference('language', 'zh');
    final plan = store.previewBackup(
      '{"backupVersion":4,"favorite":{"favoriteRooms":[{"platform":"Twitch","roomId":"ABC"},{"platform":"twitch","roomId":"abc"},{"platform":"huya","roomId":"ABC"},{"platform":"huya","roomId":"abc"}]},"settings":{"languageName":"en","preferH264":"false","videoFitIndex":6,"pageSizeOptions":[20,40]}}',
    );
    expect(store.merge(plan), isTrue);
    expect(store.merge(plan), isFalse);
    expect(store.preference('language'), 'zh');
    expect(store.preference('videoFitIndex'), 0);
    expect(store.preference('preferredVideoCodec'), 'auto');
    expect(store.preference('page_size_options_raw'), '20,40');
    expect(store.favorites.length, 3);
    expect(
      () => store.previewBackup('{"backupVersion":5}'),
      throwsFormatException,
    );
    expect(
      () => store.previewBackup('{"favoriteRooms":[{}]}'),
      throwsFormatException,
    );
    expect(store.favorites.length, 3);
  });
  test('waiting rows sleep only while no flight can move or enter', () {
    final lanes = Lanes<int>(gap: 40);
    lanes.add(1, 80, 120);
    lanes.advance(Duration.zero, 360, 0, retainRows: 2);
    expect(lanes.canWaitForSpace(0, remoteFull: false), isTrue);
    expect(lanes.canWaitForSpace(1, remoteFull: false), isFalse);
    lanes.advance(const Duration(milliseconds: 250), 360, 1);
    final first = lanes.visible.single;
    expect(lanes.canWaitForSpace(0, remoteFull: true), isFalse);

    lanes.press(first);
    lanes.add(2, 90, 160);
    expect(lanes.canWaitForSpace(1, remoteFull: false), isTrue);
    expect(lanes.canWaitForSpace(2, remoteFull: false), isFalse);
    expect(lanes.canWaitForSpace(2, remoteFull: true), isTrue);
    lanes.add(3, 60, 110, local: true);
    expect(lanes.canWaitForSpace(2, remoteFull: true), isFalse);

    // A wakeup settles the held interval before the release is applied.
    final x = first.x(360, lanes.clockOf(first));
    lanes.advanceClock(const Duration(milliseconds: 3500), 360);
    lanes.release();
    final resumed = lanes.visible.single;
    expect(resumed.x(360, lanes.clockOf(resumed)), x);
    expect(lanes.waitingCount, 1); // ordinary message expired, local retained
    lanes.admit(2);
    expect(lanes.visible.map((item) => item.value), [1, 3]);
  });

  test(
    'burst, variable speeds and duplicate frames retain 16 pixels of clearance',
    () {
      final lanes = Lanes<int>();
      for (var i = 0; i < 900; i++) {
        if (i % 26 == 0)
          for (var j = 0; j < 5; j++) {
            lanes.add(
              i + j,
              27.0 + ((i + j) * 7) % 280,
              40.0 + (i + j) * 13 % 255,
            );
          }
        final now = Duration(
          milliseconds: (i ~/ 2) * 34 + (i < 185 ? 0 : 1900),
        );
        lanes.advance(now, 358, 4);
        final ends = <int, double>{};
        for (final m in lanes.visible) {
          final x = m.x(358, lanes.now);
          if (ends.containsKey(m.lane))
            expect(x - ends[m.lane]!, greaterThanOrEqualTo(15.999));
          ends[m.lane] = x + m.width;
        }
      }
    },
  );
  test('mixed playlists keep ownership, switch immediately and ignore untrusted local paths', () {
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final a = PlaylistSource.parse(
      '#EXTM3U\n#EXTINF:-1 tvg-id="One" group-title="电影",频道一\nvideo/live.m3u8\nfile:///secret',
      'a',
      base: Uri.parse('https://example.org/live/test.m3u'),
    );
    final b = PlaylistSource.parse('音乐,#genre#\n频道二,rtp://239.1.1.1:2345', 'b');
    store.savePlaylist('a', '列表一', a);
    store.savePlaylist('b', '列表二', b);
    expect(
      store.channels('a').single.link.toString(),
      'https://example.org/live/video/live.m3u8',
    );
    expect(store.channels('b').single.group, '音乐');
    expect(store.preference('playlist'), 'b');
    store.deletePlaylist('b');
    expect(store.preference('playlist'), 'a');
  });
}
