import 'dart:async';
import 'dart:convert';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

final room = Room(RoomId('local', '1'), name: 'A', title: 'Live');

final class Example implements Source, VariantSource {
  final pending = Completer<StreamInfo>();
  @override
  String get id => 'local';
  @override
  String get title => 'local';
  @override
  Set<Capability> get capabilities => {Capability.playback};
  @override
  Room? recognize(String text) => null;
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async => [];
  @override
  Future<StreamInfo> resolve(Room r) async => StreamInfo(r, [
    for (final host in ['a', 'b', 'c', 'd'])
      Line(
        Uri.https(host + '.invalid', '/index'),
        codec: host == 'a' ? 'hevc' : 'avc',
      ),
  ]);
  @override
  Future<StreamInfo> variant(
    Room r, {
    required String level,
    required String route,
    required String codec,
  }) => pending.future;
}

class Output implements Decoder {
  Output(this.fail);
  final bool fail;
  bool disposed = false;
  @override
  Future<void> open(Line line) async {
    if (fail) throw const Failure(Problem.decoder, 'No video');
  }

  @override
  Future<void> get rendered => Future.value();
  @override
  Future<void> volume(double percent) async {}
  @override
  Stream<Failure> get failures => const Stream.empty();
  @override
  Future<void> pause(bool paused) async {}
  @override
  Future<void> close() async {
    disposed = true;
  }
}

final class _VideoResponse implements Transport {
  _VideoResponse(this.ids, this.split);
  final bool split;
  final List<int> ids;
  @override
  Future<String> read(Uri url, {Map<String, String> headers = const {},
      Map<String, String>? form, int maxBytes = 0}) async {
    final data = switch (url.path) {
      '/x/web-interface/view' => {
        'bvid': url.queryParameters['bvid'], 'aid': 42, 'title': 'archive',
        'pages': [for (final (i, cid) in ids.indexed)
          {'page': i+1, 'cid': cid, 'part': 'Part ${i+1}', 'duration': 120}],
      },
      '/x/player/playurl' => {
        'cid': url.queryParameters['cid'], 'quality': 80,
        'durl': [
          if (split) {'length': 20000, 'url': 'https://media.invalid/start.mp4'},
          {'length': split ? 100000 : 120000, 'url': 'https://media.invalid/video.mp4'},
        ],
      },
      _ => throw StateError('Unexpected call ${url.path}'),
    };
    return jsonEncode({'code': 0, 'data': data});
  }
}

final class _VideoOutput extends Output implements Timeline {
  _VideoOutput() : super(false);
  Duration position = Duration.zero;
  final seeks = <Duration>[];
  @override
  Future<({Duration position, Duration length})> readPosition() async =>
      (position: position, length: const Duration(minutes: 2));
  @override
  Future<void> seek(Duration target) async {
    seeks.add(target);
    position = target;
  }
  @override
  Future<void> rate(double value) async {}
}

void main() {
  for (final (shared, split) in [(true, false), (false, false), (true, true), (false, true)]) {
    final kind = split ? 'segmented' : 'single file';
    test(shared ? '$kind reused CID cannot restore or replace another page bookmark'
        : '$kind moved CID still restores and saves at its new page', () async {
      const series = 'BV1234567890';
      const mark = VideoBookmark(series: series, page: 1, cid: '774', episode: '',
          positionMs: 30000, durationMs: 120000, updated: 1000);
      final db = RoomStore.open(':memory:');
      addTearDown(db.close);
      db.setPreference(VideoBookmark.key, {series: mark.encode()});
      final parts = ReplayParts.of(RoomId('replay', 'bilibili:$series'))!;
      db.setPreference(parts.positionKey('774'), 30000);
      db.setPreference(parts.recentKey, '774');
      final api = ReplayArchive(_VideoResponse([shared ? 774 : 773, 774, 775], split));
      final output = _VideoOutput();
      final session = WatchSession(Catalog([api]), db, () => output, () {}, singleRoom: true);
      addTearDown(session.dispose);
      final requested = Room(RoomId('replay', 'bilibili:$series~p2'), name: 'author',
          title: 'Part 2', status: Broadcast.replay, episodeCid: '774', fromArchive: true);
      await session.enter(requested);
      await Future<void>.delayed(Duration.zero);
      expect(session.stage, Stage.playing, reason: session.problem?.toString());
      expect(session.info!.annotations!.chapter!.page, 2);
      expect(session.info!.episodeContentIds, hasLength(3));
      expect(session.info!.videoFiles?.index, split ? (shared ? 0 : 1) : null);
      expect(output.seeks, shared ? isEmpty : [Duration(seconds: split ? 10 : 30)]);
      final clock = session.replay!;
      await clock.poll();
      final target = shared && split ? 12000 : 42000;
      expect(await clock.seekChapter(target), isTrue);
      await clock.poll();
      // The first sample may echo the requested timestamp. Only an advancing
      // second sample confirms a seek during playback.
      output.position += const Duration(milliseconds: 250);
      await clock.poll();
      expect(clock.sampled, isTrue);
      expect(clock.chapterTarget, target + 250);
      clock.checkpoint();
      final saved = VideoBookmark.read(db.preference(VideoBookmark.key))[series]!;
      expect(saved.page, shared ? 1 : 2);
      expect(saved.positionMs, shared ? 30000 : 42250);
      expect(db.preference(parts.positionKey('774')), saved.positionMs);
    });
  }
  test('decoder fallback stops after one software retry and two alternate sources, no false watch', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final devices = <Output>[];
    int soft = 0;
    Output make() {
      expect(devices.every((d) => d.disposed), isTrue);
      final d = Output(true);
      devices.add(d);
      return d;
    }

    final player = WatchSession(
      Catalog([Example()]),
      db,
      make,
      () {},
      software: () {
        soft++;
        return make();
      },
    );
    await player.enter(room);
    await Future<void>.delayed(Duration.zero);
    expect(soft, 1);
    expect(devices.length, 4);
    expect(player.stage, Stage.failed);
    expect(db.history, isEmpty);
    await player.dispose();
    expect(devices.every((d) => d.disposed), isTrue);
  });
  test(
    'late quality response cannot replace a manual line or a new room',
    () async {
      final db = RoomStore.open(':memory:');
      addTearDown(db.close);
      db.setPreference('preferredVideoCodec', 'h264');
      final provider = Example();
      var attempts = 0;
      final player = WatchSession(
        Catalog([provider]),
        db,
        () => Output(attempts++ == 0),
        () {},
      );
      await player.enter(room);
      await Future<void>.delayed(Duration.zero);
      expect(player.selected, 2);
      expect(player.stage, Stage.playing);
      final late = player.changeVariant(level: 'high');
      await player.choose(3);
      provider.pending.complete(await provider.resolve(room));
      await late;
      expect(player.selected, 3);
      expect(db.history.single.id, room.id);
      await player.dispose();
    },
  );
}
