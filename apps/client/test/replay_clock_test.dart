import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

final class _NativeClock implements ArchiveDecoder {
  int ms = 947000;
  int duration = 3600000;
  final seeks = <int>[];
  final entries = <ArchiveSlice>[];
  @override
  Future<({Duration length, Duration position})> readPosition() async => (
    length: Duration(milliseconds: duration),
    position: Duration(milliseconds: ms),
  );
  @override
  Future<void> seek(Duration target) async {
    seeks.add(target.inMilliseconds);
  }
  @override
  Future<void> enterArchive(ArchiveSlice slice) async {
    entries.add(slice);
  }
  @override
  Future<void> rate(double value) async {}
}

final class _Windows implements ArchivePlaylist {
  @override
  final entry = Uri.parse('http://127.0.0.1:8080/master.m3u8');
  @override
  Duration get length => const Duration(hours: 1);
  @override
  ArchiveSlice locate(Duration target) {
    final offset = Duration(minutes: target.inMinutes);
    return (entry: entry.resolve('w${offset.inMinutes}.m3u8'),
        offset: offset, start: target - offset);
  }
  @override
  Future<void> close() async {}
}

void main() {
  late _NativeClock native;
  late RoomStore store;
  late ReplayProgress clock;
  bool playing = true;
  var failures = 0;

  Future<void> open({bool indexed = false}) async {
    native = _NativeClock();
    store = RoomStore.open(':memory:');
    addTearDown(store.close);
    playing = true;
    failures = 0;
    clock = ReplayProgress(
      native,
      Room(RoomId('replay', 'huya:123'), name: '主播', title: '回放'),
      store,
      archive: indexed ? _Windows() : null,
      wantsPlayback: () => playing,
      onWindowFailure: () => failures++,
      onResume: () {},
      onFinish: () => fail('unexpected EOF'),
    );
    addTearDown(clock.close);
    await clock.poll();
  }

  Future<void> samples(List<int> values) async {
    for (final ms in values) {
      native.ms = ms;
      await clock.poll();
    }
  }

  test('a delayed PTS reset does not change the +10s origin or resume mark', () async {
    await open();
    await samples([2000, 2480]);
    expect(native.seeks, isEmpty);
    expect(clock.chapterTarget, 947000);
    expect(store.preference(clock.saved), 947000);
    final move = clock.seekChapter(clock.chapterTarget + 10000);
    expect(clock.chapterTarget, 957000);
    expect(await move, isTrue);
    expect(native.seeks, [957000]);
    await samples([2960, 957000, 957480]);
    expect(clock.sampled, isTrue);
    expect(store.preference(clock.saved), 957480);
  });

  test('a sustained reset reanchors once and waits for moving samples', () async {
    await open(indexed: true);
    await samples([500, 980, 1460]);
    final slice = native.entries.single;
    expect(slice.offset, const Duration(minutes: 15));
    expect(slice.start, const Duration(seconds: 47));
    expect(clock.sampled, isFalse);
    await samples([0, 47000, 47480]);
    expect(clock.sampled, isTrue);
    expect(clock.position, 947480);
    expect(store.preference(clock.saved), 947480);
    expect(failures, 0);
  });

  test('a paused replay holds its mark and still accepts a drag to zero', () async {
    await open();
    playing = false;
    await samples([900, 900, 900, 900]);
    expect(native.seeks, isEmpty);
    expect(clock.replacementPosition, 947000);
    expect(await clock.seekChapter(0), isTrue);
    await samples([947000, 0]);
    expect(clock.sampled, isTrue);
    expect(clock.position, 0);
    expect(store.preference(clock.saved), 0);
  });

  test('a good sample breaks a bad streak and a stale EOF is ignored', () async {
    await open();
    await samples([500, 980, 947480, 1460, 1940]);
    expect(native.seeks, isEmpty);
    native.ms = native.duration;
    await clock.complete();
    expect(clock.ended, isFalse);
    expect(clock.position, 947480);
    native.duration = 5000;
    await samples([5000]);
    expect(clock.length, 3600000);
    expect(clock.chapterTarget, 947480);
  });

  test('rapid relative moves use the latest intention before native confirmation', () async {
    await open();
    final first = clock.seekChapter(clock.chapterTarget + 10000);
    final second = clock.seekChapter(clock.chapterTarget + 10000);
    expect(await first, isFalse);
    expect(await second, isTrue);
    expect(native.seeks.last, 967000);
    await samples([947000, 967000, 967480]);
    expect(clock.position, 967480);
  });
}
