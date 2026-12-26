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

final class _ReloadClock extends _NativeClock implements ReloadingArchiveDecoder {}

final class _Comments implements CursorComments {
  final reads = <int>[];
  @override
  Future<CommentWindow> readFrom(int startMs) async {
    reads.add(startMs);
    return (rows: const <VideoComment>[], nextMs: null);
  }
}

final class _Cues implements VideoAnnotations {
  @override
  int get offsetMs => 0;
  @override
  bool get current => true;
  @override
  String get discussionId => 'test';
  @override
  VideoChapter? get chapter => null;
  @override
  Future<List<VideoComment>> comments(int segment) async => const [];
  @override
  Future<List<CaptionTrack>> captions() async => [
    (language: 'zh', label: '中文', automatic: false, load: () async => [
      (fromMs: 946000, untilMs: 948000, text: 'before'),
      (fromMs: 957000, untilMs: 958000, text: 'preview'),
      (fromMs: 958000, untilMs: 960000, text: 'actual'),
    ]),
  ];
}

final class _Windows implements ArchiveBoundaryIndex, ArchiveOriginMonitor {
  Duration? skipped;
  @override
  bool skippedOrigin(Duration offset) => skipped == offset;

  @override
  ArchiveSlice? restartAfter(Duration position, {required bool wrapped}) {
    // A six-second TS segment without an explicit discontinuity marker.
    if (!wrapped || position.inSeconds != 947) return null;
    return (entry: entry.resolve('158.m3u8'),
        offset: const Duration(seconds: 948), start: Duration.zero);
  }

  final prerolls = <bool>[];
  @override
  final entry = Uri.parse('http://127.0.0.1:8080/master.m3u8');
  @override
  Duration get length => const Duration(hours: 1);
  @override
  ArchiveSlice locate(Duration target, {bool preroll = true}) {
    prerolls.add(preroll);
    final offset = Duration(minutes: target.inMinutes);
    return (entry: entry.resolve('w${offset.inMinutes}.m3u8'),
        offset: offset, start: target - offset);
  }
  @override
  Future<void> close() async {}
}

void main() {
  group('replay episode order', () {
    Room page(String suffix, String cid) => Room(
      RoomId('replay', 'bilibili:BV1234567890$suffix'),
      name: 'demo', title: suffix, episodeCid: cid, status: Broadcast.replay,
    );

    test('overlap collapses but separate pages sharing a CID remain selectable', () {
      final first = page('', '774'), second = page('~p2', '774');
      final rows = [first, page('~p1', '774'), second, page('~p3', '775')];
      final queue = EpisodeQueue.resolve(page('~p2~s3', '774'), rows);
      rows.clear();
      expect(queue.items, hasLength(3));
      expect(queue.index, 1);
      expect(queue.current, same(second));
      expect(queue.items.first, same(first));
      expect(first.sameEpisode(second), isTrue);
    });

    test('a moved CID follows only a unique match and conflicts require a reload', () {
      final playing = page('~p3', '774');
      final rows = [page('', '775'), page('~p2', '774'), page('~p3', '776')];
      expect(EpisodeQueue.resolve(playing, rows).index, 1);
      expect(EpisodeQueue.resolve(playing, [...rows, page('~p4', '774')]).items, isEmpty);
      expect(EpisodeQueue.resolve(playing, [...rows, page('~p2', '777')]).items, isEmpty);
      expect(EpisodeQueue.resolve(playing, [page('', '775')]).items, isEmpty);
    });

    test('recordings without CIDs retain provider order and file numbers', () {
      Room file(int n) => Room(RoomId('replay', 'soop:123~f$n'), name: 'demo', title: '$n');
      final queue = EpisodeQueue.resolve(file(3), [file(7), file(7), file(3), file(9)]);
      expect(queue.items.map((row) => row.title), ['7', '3', '9']);
      expect(queue.index, 1);
    });
  });

  late _NativeClock native;
  late RoomStore store;
  late ReplayProgress clock;
  bool playing = true;
  var failures = 0;
  var now = 0;

  Future<void> open({bool indexed = false, int? resumeMs, int? initialDuration,
      int? savedMs, void Function()? finished,
      bool paused = false, void Function()? pausedRetry, _NativeClock? decoder}) async {
    native = decoder ?? _NativeClock();
    if (initialDuration != null) {
      native.duration = initialDuration;
      native.ms = initialDuration;
    }
    store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final room = Room(RoomId('replay', 'huya:123'), name: '主播', title: '回放');
    if (savedMs != null) store.setPreference('resume.' + room.id.key, savedMs);
    playing = !paused;
    failures = 0;
    now = 0;
    clock = ReplayProgress(
      native,
      room,
      store,
      archive: indexed ? _Windows() : null,
      localStartMs: resumeMs,
      onPausedWindowFailure: pausedRetry,
      monotonicMs: () => now,
      wantsPlayback: () => playing,
      onWindowFailure: () => failures++,
      onResume: () {},
      onFinish: finished ?? () => fail('unexpected EOF'),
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

  test('subtitles and comment requests follow the observed landing, not the slider', () async {
    await open();
    final cursor = _Comments();
    VideoTextClock attach(VideoTextSource source) {
      final stream = VideoTextClock(clock, source, store, language: 'zh',
          present: (_) {}, resetScreen: () {});
      addTearDown(stream.close);
      stream.configure(visible: true, playing: true, globalChat: true, portraitHidden: false);
      return stream;
    }
    final cues = attach(_Cues());
    attach(cursor);
    await Future<void>.delayed(Duration.zero);
    expect(cues.caption, 'before');
    expect(cursor.reads, [947000]);

    expect(await clock.seek(957000), isTrue);
    expect(clock.target, 957000);
    expect(clock.presentationMs, isNull);
    await samples([947000, 957000]);
    await Future<void>.delayed(Duration.zero);
    expect(cues.caption, isEmpty);
    expect(cursor.reads, [947000]);
    await samples([958040]);
    await Future<void>.delayed(Duration.zero);
    expect(clock.presentationMs, 958040);
    expect(cues.caption, 'actual');
    expect(cursor.reads, [947000, 958040]);
  });

  test('paused seek waits for play, buffering waits for the decoder, empty is final', () async {
    await open();
    final cursor = _Comments();
    final text = VideoTextClock(clock, cursor, store, language: 'zh',
        present: (_) => fail('empty page'), resetScreen: () {});
    addTearDown(text.close);
    void show({bool buffering = false}) => text.configure(
      visible: true, playing: playing, buffering: buffering, globalChat: true, portraitHidden: false,
    );
    playing = false;
    show();
    expect(await clock.seek(957000), isTrue);
    await samples([957000, 957000]);
    await Future<void>.delayed(Duration.zero);
    expect(text.waitingForPlayback, isTrue);
    show(buffering: true);
    expect(text.waitingForPlayback, isFalse);
    expect(cursor.reads, isEmpty);
    playing = true;
    show();
    await Future<void>.delayed(Duration.zero);
    expect(cursor.reads, [957000]);
    expect(text.commentState, VideoTextStatus.absent);
    playing = false;
    show();
    expect(text.waitingForPlayback, isFalse);
  });

  test('a skipped first segment cannot confirm a paused seek or change its bookmark', () async {
    var attempts = 0;
    await open(indexed: true, paused: true, decoder: _ReloadClock(), pausedRetry: () => attempts++);
    final archive = clock.archive as _Windows;
    archive.skipped = const Duration(minutes: 20);
    expect(await clock.seek(1201500), isFalse);
    await samples([1500, 1500]);
    await clock.complete();
    clock.checkpoint();
    expect(attempts, 1);
    expect(clock.chapterTarget, 1201500);
    expect(clock.skippedArchiveOrigin, isTrue);
    expect(clock.replacementPosition, 1201500);
    expect(clock.presentationMs, isNull);
    expect(store.preference(clock.saved), 947000);
  });

  test('a late skipped segment is scoped to its own playback window', () async {
    await open(indexed: true, decoder: _ReloadClock());
    final archive = clock.archive as _Windows;
    archive.skipped = const Duration(minutes: 19);
    expect(await clock.seek(1201500), isTrue);
    await samples([1500, 1750]);
    expect(clock.presentationMs, 1201750);
    expect(clock.skippedArchiveOrigin, isFalse);
    expect(await clock.seek(1261500), isTrue);
    archive.skipped = const Duration(minutes: 21);
    await samples([1500, 1750]);
    expect(failures, 1);
    expect(clock.presentationMs, isNull);
    expect(clock.replacementPosition, 1261500);
    expect(store.preference(clock.saved), 1201750);
  });

  test('paused indexed mpv seeks reload even at the same window origin', () async {
    await open(indexed: true, paused: true, decoder: _ReloadClock());
    expect(await clock.seek(1205000), isTrue);
    await samples([5000]);
    expect(clock.presentationMs, 1205000);
    expect(await clock.seek(1200000), isTrue);
    expect(native.seeks, isEmpty);
    expect((clock.archive as _Windows).prerolls, [false, false]);
    expect(native.entries.map((e) => e.offset.inSeconds), [1200, 1200]);
    expect(native.entries.map((e) => e.start.inSeconds), [5, 0]);
    await samples([14023]);
    expect(clock.presentationMs, isNull);
    expect(clock.target, 1200000);
    await samples([0]);
    expect(clock.presentationMs, 1200000);
    expect(failures, 0);
  });

  test('a stable decoder can seek within its current indexed window', () async {
    await open(indexed: true, paused: true);
    expect(await clock.seek(1205000), isTrue);
    await samples([5000]);
    expect(await clock.seek(1200000), isTrue);
    expect(native.entries, hasLength(1));
    expect(native.seeks, [0]);
    expect((clock.archive as _Windows).prerolls, [true, true]);
    await samples([0]);
    expect(clock.presentationMs, 1200000);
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
    await samples([947000]);
    expect(clock.presentationMs, isNull);
    await samples([0]);
    expect(clock.presentationMs, 0);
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

  Future<void> timedSamples(List<int> values,{int interval=480}) async {
    for (final ms in values) {
      now+=interval;
      native.ms=ms;
      await clock.poll();
    }
  }

  test('continued playback after +10s reissues the intended move, not the bookmark', () async {
    await open();
    expect(await clock.seekChapter(clock.chapterTarget+10000),isTrue);
    await timedSamples([947480,947960,948440,948920]);
    expect(native.seeks,[957000,957000]);
    expect(clock.chapterTarget,957000);
    expect(clock.presentationMs,isNull);
    expect(store.preference(clock.saved),947000);
    await timedSamples([957010,957490]);
    expect(clock.presentationMs,957490);
    expect(store.preference(clock.saved),957490);
    expect(failures,0);
  });

  test('seek diagnostics use fixed categories and respect the local log level', () async {
    await open();
    store.setPreference('enableLocalLog',true);
    store.setPreference('logLevel','info');
    await clock.seekChapter(957000);
    await timedSamples([957000,957480]);
    List<SystemRow> seekEvents()=>store.entries(session:true)
        .where((row)=>row.event.name.startsWith('replaySeek')).toList();
    expect(seekEvents(),isEmpty);
    store.setPreference('logLevel','debug');
    await clock.seekChapter(947480);
    await timedSamples([947480,947960]);
    final events=seekEvents();
    expect(events.map((row)=>row.event),unorderedEquals([
      SystemEvent.replaySeekBack,SystemEvent.replaySeekDirect,SystemEvent.replaySeekConfirmed,
    ]));
    expect(events.every((row)=>row.status==null && row.playback==null),isTrue);
  });

  test('a second ignored seek hands off the target once and preserves the old mark', () async {
    await open();
    await clock.seekChapter(957000);
    await timedSamples(List.generate(16,(i)=>947000+(i+1)*480));
    expect(native.seeks,[957000,957000]);
    expect(failures,1);
    expect(clock.presentationMs,isNull);
    expect(clock.replacementPosition,957000);
    expect(store.preference(clock.saved),947000);
  });

  test('a new relative move supersedes the previous corrective move', () async {
    await open();
    await clock.seekChapter(957000);
    await timedSamples([947480,947960,948440,948920]);
    await clock.seekChapter(clock.chapterTarget+10000);
    await timedSamples([957000,957480,967120,967600]);
    expect(native.seeks,[957000,957000,967000]);
    expect(clock.presentationMs,967600);
    expect(failures,0);
  });

  test('a distant reset while entering an indexed window reopens the requested slice', () async {
    await open(indexed:true);
    await clock.seekChapter(957000);
    await timedSamples([0,480,960,1440]);
    expect(native.entries.length,2);
    for (final entry in native.entries) {
      expect(entry.offset,const Duration(minutes:15));
      expect(entry.start,const Duration(seconds:57));
    }
    expect(store.preference(clock.saved),947000);
    await timedSamples([57000,57480]);
    expect(clock.position,957480);
    expect(clock.sampled,isTrue);
    expect(failures,0);
  });

  test('a held buffer and sparse reads are not a moving old timeline', () async {
    await open();
    await clock.seekChapter(937000);
    await timedSamples(List.filled(5,947000));
    await timedSamples([947100,947290],interval:1600);
    await timedSamples([937000,937480]);
    expect(native.seeks,[937000]);
    expect(clock.presentationMs,937480);
    expect(failures,0);
  });

  test('a wrapped TS clock cannot strand the next +10s on an old frame', () async {
    await open(indexed: true, decoder: _ReloadClock());
    await timedSamples([944625, 95444280]);
    expect(native.entries, isEmpty);
    expect(clock.presentationMs, 947000);
    await timedSamples([95444760]);
    final restart = native.entries.single;
    expect(restart.entry.path, '/158.m3u8');
    expect(restart.start, Duration.zero);
    expect(clock.target, 948000);
    expect(clock.presentationMs, isNull);
    expect(store.preference(clock.saved), 947000);
    await timedSamples([0, 480, 960]);
    expect(clock.presentationMs, 948960);
    expect(await clock.seekChapter(clock.chapterTarget + 10000), isTrue);
    expect(clock.target, 958960);
    expect(failures, 0);
  });

  test('a wrap before seek confirmation uses the requested cut, never the old mark', () async {
    await open(indexed: true, decoder: _ReloadClock()..ms = 123000);
    await clock.seek(947990);
    await timedSamples([47875, 94544300, 94544780]);
    expect(native.entries, hasLength(1));
    await timedSamples([94545260]);
    expect(native.entries.last.entry.path, '/158.m3u8');
    expect(clock.target, 948000);
    expect(clock.presentationMs, isNull);
    expect(store.preference(clock.saved), 123000);
    await timedSamples([0, 480]);
    expect(clock.presentationMs, 948480);
    expect(await clock.seekChapter(clock.chapterTarget + 10000), isTrue);
    expect(clock.target, 958480);
    expect(failures, 0);
  });

  test('a pending wrap cannot skip on pause, stale samples or a distant cut', () async {
    await open(indexed: true, decoder: _ReloadClock());
    playing = false;
    await clock.seek(947990);
    await timedSamples([94544400, 94544880, 94545360]);
    playing = true;
    await timedSamples([94545840, 94546320, 6000000, 94546800]);
    expect(native.entries, hasLength(1));
    await clock.seek(941000);
    await timedSamples([94544400, 94544880, 94545360]);
    expect(native.entries, hasLength(2));
    expect(clock.target, 941000);
    await timedSamples([41000, 41480]);
    expect(clock.presentationMs, 941480);
    expect(failures, 0);
  });

  test('non-zero TS reset at a cut keeps the episode clock and following +10s', () async {
    await open(indexed: true, decoder: _ReloadClock());
    // mpv wrapped from 15:48 back to a 02:00 PTS, with no manifest tag.
    await timedSamples([95563718, 95564198]);
    expect(native.entries, isEmpty);
    await timedSamples([95564678]);
    expect(native.entries.single.entry.path, '/158.m3u8');
    expect(clock.target, 948000);
    expect(store.preference(clock.saved), 947000);
    await timedSamples([0, 480]);
    expect(await clock.seekChapter(clock.chapterTarget + 10000), isTrue);
    expect(clock.target, 958480);
    expect(failures, 0);
  });

  test('pending seek requires a moving non-zero wrap in the current window', () async {
    await open(indexed: true, decoder: _ReloadClock()..ms = 123000);
    expect(await clock.seek(947990), isTrue);
    // The decoder starts at 900 s. Frozen, mixed, and unrelated clocks
    // must not be combined into three observations of the same reset.
    const wrapped = 95443718 + 120000 - 900000;
    await timedSamples([wrapped, wrapped, wrapped]);
    await timedSamples([wrapped, wrapped + 480, wrapped + 9000]);
    await timedSamples([wrapped, wrapped + 480, 6000000]);
    expect(native.entries, hasLength(1));
    expect(clock.target, 947990);
    await timedSamples([wrapped, wrapped + 480, wrapped + 960]);
    expect(native.entries.last.entry.path, '/158.m3u8');
    expect(clock.target, 948000);
    expect(store.preference(clock.saved), 123000);
    expect(failures, 0);
  });

  test('a native PTS wrap remains detectable after changing the playlist origin', () async {
    await open(indexed: true, decoder: _ReloadClock());
    expect(await clock.seek(946000), isTrue);
    expect(native.entries.single.offset, const Duration(minutes: 15));
    await timedSamples([46000, 46480, 47000]);
    expect(clock.presentationMs, 947000);
    await timedSamples([95443800, 95444280, 95444760]);
    expect(native.entries.last.entry.path, '/158.m3u8');
    expect(clock.target, 948000);
    await timedSamples([0, 480, 960]);
    expect(clock.presentationMs, 948960);
    expect(failures, 0);
  });

  test('a running clock reset at an unmarked cut restarts without preroll', () async {
    await open(indexed: true, decoder: _ReloadClock());
    await timedSamples([0, 2648, 4398]);
    expect(native.entries.single.entry.path, '/158.m3u8');
    expect(clock.target, 948000);
    await timedSamples([0, 480, 960]);
    expect(await clock.seekChapter(clock.chapterTarget + 10000), isTrue);
    expect(clock.target, 958960);
    expect(failures, 0);
  });

  test('continuous playback crosses a non-zero TS reset without a PTS wrap', () async {
    await open(indexed: true,decoder: _ReloadClock());
    await timedSamples([120000,120480,120960]);
    expect(native.entries.single.entry.path,'/158.m3u8');
    expect(clock.target,948000);
    expect(store.preference(clock.saved),947000);
    await timedSamples([0,480]);
    expect(clock.presentationMs,948480);
    expect(await clock.seekChapter(clock.chapterTarget+10000),isTrue);
    expect(clock.target,958480);
    expect(failures,0);
  });

  test('old clock samples must advance together and never displace a pending seek', () async {
    await open(indexed: true,decoder: _ReloadClock());
    await timedSamples([120000,120480,300000]);
    expect(native.entries,isEmpty);
    playing=false;
    await timedSamples([120000,120480,120960]);
    expect(native.entries,isEmpty);
    playing=true;
    await clock.seek(947990);
    await timedSamples([120000,120480,120960]);
    expect(clock.target,947990);
    expect(native.entries.where((e)=>e.entry.path=='/158.m3u8'),isEmpty);
    expect(failures,0);
  });

  test('a frozen earlier position cannot prove a non-zero reset', () async {
    await open(indexed: true,decoder: _ReloadClock());
    await timedSamples([120000,120000,120000]);
    expect(clock.target,947000);
    expect(native.entries.where((e)=>e.entry.path=='/158.m3u8'),isEmpty);
  });

  test('a frozen zero does not prove an unmarked cut', () async {
    await open(indexed: true, decoder: _ReloadClock());
    await timedSamples([0, 0, 0]);
    expect(clock.target, 947000);
    expect(failures, 0);
  });

  test('transient, paused and superseded clock noise never skips a segment', () async {
    await open(indexed: true, decoder: _ReloadClock());
    await timedSamples([95443800, 95444280, 947480]);
    playing = false;
    await timedSamples([95444800, 95445280, 95445760]);
    expect(native.entries, isEmpty);
    expect(clock.presentationMs, 947480);
    playing = true;
    expect(await clock.seek(1300000), isTrue);
    await timedSamples([95446000, 95446500, 95447000]);
    expect(native.entries, hasLength(1));
    expect(clock.target, 1300000);
    await timedSamples([40000, 40480]);
    expect(clock.presentationMs, 1300480);
    expect(failures, 0);
  });

  test('a provisional segment cannot erase a stored resume point on cold open', () async {
    await open(savedMs: 947000, initialDuration: 5000);
    clock.checkpoint();
    expect(store.preference(clock.saved), 947000);
    await clock.complete();
    await timedSamples([5000, 5000]);
    expect(clock.presentationMs, isNull);
    expect(clock.ended, isFalse);
    native.duration = 3600000;
    await timedSamples([0, 947000, 947480]);
    expect(native.seeks, [947000]);
    expect(clock.presentationMs, 947480);
    expect(await clock.seekChapter(clock.chapterTarget + 10000), isTrue);
    expect(native.seeks.last, 957480);
    expect(failures, 0);
  });

  test('a genuinely shorter replay still finishes once after duration stabilizes', () async {
    var finished = 0;
    await open(savedMs: 947000, initialDuration: 5000, finished: () => finished++);
    await clock.complete();
    expect(finished, 0);
    await timedSamples(List.filled(14, 5000));
    expect(clock.ended, isTrue);
    expect(finished, 1);
    expect(store.preference(clock.saved), 0);
    expect(failures, 0);
    expect(native.seeks, isEmpty);
  });

  test('a seek reporting its target as duration cannot truncate subsequent jumps', () async {
    await open();
    await clock.seekChapter(957000);
    native.duration = 957000;
    await timedSamples([957000]);
    expect(clock.length, 3600000);
    expect(clock.presentationMs, isNull);
    expect(store.preference(clock.saved), 947000);
    await clock.seekChapter(clock.chapterTarget + 10000);
    expect(native.seeks.last, 967000);
    native.duration = 3600000;
    await timedSamples([967000, 967480]);
    expect(clock.presentationMs, 967480);
    expect(failures, 0);
  });

  test('a paused seek cannot commit the temporary end of a shortened timeline', () async {
    await open(paused: true);
    await clock.seekChapter(957000);
    native.duration = 957000;
    await timedSamples([957000, 957000]);
    clock.checkpoint();
    expect(clock.presentationMs, isNull);
    expect(store.preference(clock.saved), 947000);
    native.duration = 3600000;
    await timedSamples([957000]);
    expect(clock.presentationMs, 957000);
    expect(store.preference(clock.saved), 957000);
    expect(failures, 0);
  });

  test('a sustained duration and position reset can still recover the last good clock', () async {
    await open();
    native.duration = 5000;
    await timedSamples(List.filled(15, 5000));
    expect(native.seeks, [947000]);
    expect(clock.chapterTarget, 947000);
    expect(store.preference(clock.saved), 947000);
    native.duration = 3600000;
    await timedSamples([947000, 947480]);
    expect(clock.presentationMs, 947480);
    expect(failures, 0);
  });

  test('a paused handoff waits for the full duration before restoring or accepting EOF', () async {
    await open(resumeMs: 957000, initialDuration: 5000, paused: true);
    await clock.complete();
    await timedSamples([5000,5000]);
    expect(clock.ended, isFalse);
    expect(clock.replacementPosition, 957000);
    expect(native.seeks, isEmpty);
    expect(clock.presentationMs, isNull);
    native.duration = 3600000;
    await timedSamples([0,957000]);
    expect(native.seeks, [957000]);
    expect(clock.presentationMs, 957000);
    expect(store.preference(clock.saved), 957000);
    expect(failures, 0);
  });

  test('persistent short duration preserves the handoff instead of saving zero', () async {
    await open(resumeMs: 957000, initialDuration: 5000, paused: true);
    await timedSamples(List.filled(14,5000));
    expect(failures, 1);
    expect(clock.pausedSeekFailed, isTrue);
    expect(clock.replacementPosition, 957000);
    expect(clock.presentationMs, isNull);
    expect(native.seeks, isEmpty);
    expect(store.preference(clock.saved), isNull);
  });

  test('an ignored paused handoff never reopens a second decoder automatically', () async {
    var reopened = 0;
    await open(resumeMs: 957000, paused: true, pausedRetry: () => reopened++);
    await timedSamples(List.filled(14,947000));
    expect(reopened, 0);
    expect(failures, 1);
    expect(clock.pausedSeekFailed, isTrue);
    expect(clock.replacementPosition, 957000);
    expect(store.preference(clock.saved), isNull);
  });

  test('a paused manual seek may retry once and reports an abandoned reopen', () async {
    var reopened = 0;
    await open(paused: true, pausedRetry: () => reopened++);
    await clock.seekChapter(957000);
    await timedSamples(List.filled(14,947000));
    expect(reopened, 1);
    expect(clock.pausedSeekFailed, isFalse);
    clock.pausedRecoveryFailed();
    expect(clock.pausedSeekFailed, isTrue);
    expect(clock.replacementPosition, 957000);
    expect(store.preference(clock.saved), 947000);
    expect(failures, 0);
  });

  test('subsecond paused rounding releases the preview at the measured frame', () async {
    await open(paused: true);
    await clock.seekChapter(947600);
    await timedSamples([947000,947000]);
    expect(clock.presentationMs, isNull);
    await timedSamples(List.filled(5,947000));
    expect(clock.presentationMs, 947000);
    expect(clock.chapterTarget, 947000);
    expect(store.preference(clock.saved), 947000);
    expect(failures, 0);
  });

  test('paused samples never trigger an automatic playing seek', () async {
    await open();
    await clock.seekChapter(957000);
    playing=false;
    await timedSamples([947480,947960,948440,948920,949400]);
    expect(native.seeks,[957000]);
    expect(clock.presentationMs,isNull);
    await timedSamples([957000]);
    expect(clock.presentationMs,957000);
    expect(failures,0);
  });
}
