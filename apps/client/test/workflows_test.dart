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
  test('changed scope retires queued and late searches, pages and retries', () async {
    var current=true;
    final slow=Completer<List<Room>>();
    final late=Completer<List<Room>>();
    final requests=<String>[];
    final run=LiveLookup(() {},ensureChannels:() async {});
    final sources=[
      for(final id in ['a','b','c'])
        _LookupSite(id,(page) {
          requests.add('$id/$page');
          return (id=='a'?slow:late).future;
        }),
    ];
    final pending=run.start('first',sources,streamers:false,scopeCurrent:()=>current);
    expect(requests,['a/1','b/1']);
    current=false;
    slow.complete([Room(RoomId('a','1'),name:'stale',title:'stale')]);
    await pending.timeout(const Duration(seconds:2));
    late.complete([]);
    expect(run.scopeExpired,isTrue);
    expect(run.busy,isFalse);
    expect(run.size,0);
    expect(requests,['a/1','b/1']);

    for(final retry in [false,true]) {
      current=true;
      requests.clear();
      await run.start('next',[_LookupSite('a',(page) async {
        requests.add('a/$page');
        if(retry) throw const Failure(Problem.transport,'offline');
        return [Room(RoomId('a','1'),name:'kept',title:'kept')];
      })],streamers:false,scopeCurrent:()=>current);
      expect(run.scopeExpired,isFalse);
      expect(retry?run.failures.isNotEmpty:run.hasMore,isTrue);
      current=false;
      await run.next(retry:retry);
      expect(run.scopeExpired,isTrue);
      expect(requests,['a/1']);
    }
  });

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
  test('portrait rechecks total age before choosing the visible rows', () {
    final batch = PortraitFlightBatch<String>();
    // A message arrives after 2.5 s upstream, then misses 1.5 s of frames.
    batch.add('old', deadline: flightQueueLifetime, priority: false);
    batch.add('highlight', deadline: flightQueueLifetime * 2, priority: true);
    batch.add('new', deadline: const Duration(seconds: 7), priority: false);
    expect(batch.takeFrame(const Duration(seconds: 4), 3), ['highlight', 'new']);
    expect(batch.takeFrame(const Duration(seconds: 4), 3), isEmpty);
    batch.add('boundary', deadline: flightQueueLifetime, priority: false);
    expect(batch.takeFrame(flightQueueLifetime, 1), ['boundary']);
  });

  test('portrait burst preserves recent ordinary replacements and order', () {
    final batch = PortraitFlightBatch<int>();
    for (var i = 0; i < 80; i++) {
      batch.add(i, deadline: flightQueueLifetime, priority: i.isEven);
    }
    batch.removeWhere((i) => i.isEven && i != 78);
    expect(batch.takeFrame(Duration.zero, 4), [75, 77, 78, 79]);
    batch.add(1, deadline: const Duration(seconds: 6), priority: true);
    batch.add(2, deadline: const Duration(seconds: 8), priority: false);
    expect(batch.takeFrame(const Duration(seconds: 7), 1), [2]);
    batch.add(3, deadline: flightQueueLifetime, priority: true);
    batch.add(4, deadline: flightQueueLifetime, priority: false);
    expect(batch.takeFrame(Duration.zero, 1), [3]);
  });

  test('paused rows sleep until a local message can move or enter', () {
    final lanes = Lanes<int>(gap: 40);
    lanes.add(1, 80, 120);
    lanes.advance(Duration.zero, 360, 1);
    lanes.add(2, 80, 120, local: true);
    lanes.advance(const Duration(milliseconds: 1100), 360, 1);
    lanes.advanceClock(const Duration(seconds: 2), 360, localOnly: true);
    final follower = lanes.visible.last;
    expect(follower.value, 2);
    final before = follower.x(360, lanes.clockOf(follower));
    lanes.add(3, 90, 120, local: true);
    expect(lanes.canWaitForSpace(1, remoteFull: false), isTrue);
    expect(lanes.canWaitForSpace(2, remoteFull: true), isFalse);
    lanes.advance(const Duration(seconds: 4), 360, 1, localOnly: true);
    expect(follower.x(360, lanes.clockOf(follower)), before);
    lanes.removeWhere((id) => id == 1);
    expect(lanes.canWaitForSpace(1, remoteFull: true), isFalse);
    lanes.advance(const Duration(seconds: 5), 360, 1, localOnly: true);
    expect(lanes.visible.map((row) => row.value), [2, 3]);
    expect(lanes.visible.first.x(360, lanes.now), closeTo(before - 120, .001));
  });

  test('fixed emote wakeups reserve one display refresh without changing the frame cap', () {
    final slow = FlightCadence(60, 30);
    final fast = FlightCadence(120, 60);
    expect(slow.restBefore(100000), const Duration(microseconds: 83333));
    expect(fast.restBefore(100000), const Duration(microseconds: 91666));
    expect(slow.restBefore(30000), isNull);
    expect(fast.restBefore(30000), const Duration(microseconds: 21666));
    expect(fast.restBefore(0), isNull);
    expect(fast.restBefore(3000000), const Duration(milliseconds: 250));
    expect(fast.due(8334, 8334), isFalse);
    expect(fast.due(16667, 8333), isTrue);
  });

  test('sleeping pins never reopen the held row for a same-frame backlog', () {
    var elapsed = Duration.zero;
    final lanes = Lanes<int>(gap: 40, waitClock: () => elapsed);
    lanes.add(1, 80, 120);
    lanes.advance(Duration.zero, 360, 1);
    elapsed = const Duration(milliseconds: 1100);
    lanes.add(2, 60, 220);
    lanes.advance(elapsed, 360, 1);
    final lead = lanes.visible.first;
    lanes.press(lead);
    final before = lanes.visible.map((f) => f.x(360, lanes.clockOf(f))).toList();
    expect(before, hasLength(2));
    lanes.add(3, 80, 180);
    lanes.add(4, 90, 200, priority: true);
    // A pin becoming due can wake a held scroll lane. Age admission
    // independently of visible positions, also across a repeated tick.
    for (final ms in [1200, 1450, 1450, 4210]) {
      elapsed = Duration(milliseconds: ms);
      lanes.advance(elapsed, 360, 1);
      expect(lanes.visible.map((f) => f.x(360, lanes.clockOf(f))), before);
      expect(lanes.canWaitForSpace(1, remoteFull: false), isTrue);
    }
    expect(lanes.waitingCount, 1);
    lanes.release();
    elapsed += const Duration(milliseconds: 1100);
    lanes.advance(elapsed, 360, 1);
    final visible = lanes.visible.toList();
    expect(visible.map((f) => f.value), [1, 2, 4]);
    for (var i = 1; i < visible.length; i++) {
      final previous = visible[i - 1];
      final gap = visible[i].x(360, elapsed) - previous.x(360, elapsed) - previous.width;
      expect(gap, greaterThanOrEqualTo(39.999));
    }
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
