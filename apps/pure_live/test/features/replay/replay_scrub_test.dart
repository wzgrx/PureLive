import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/features/live_play/replay/replay_scrub.dart';
import 'package:pure_live/shared/rooms/archive_playback.dart';

import 'replay_scrub_support.dart';

void main() {
  test('picture movement previews only, clamps deltas, and commits one owner seek on release', () async {
    final a = await newReplayArchive();
    final held = <bool>[];
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: held.add);
    addTearDown(scrub.dispose);
    final status = a.session.state.status;
    expect(scrub.begin(input: ReplayScrubInput.picture), isTrue);
    for (var i = 1; i <= 50; i++) {
      scrub.updateDelta(i.toDouble(), 100);
    }
    expect(scrub.preview!.target, const Duration(seconds: 160));
    expect(a.seeks, isEmpty);
    expect(a.records, 0);
    expect(a.session.state.status, status);
    expect(await scrub.commit(), isTrue);
    expect(await scrub.commit(), isFalse);
    expect(a.seeks, [const Duration(seconds: 160)]);
    expect(held, [true, false]);
  });

  test('buffering keeps the existing known-duration seek escape available', () async {
    final a = await newReplayArchive();
    a.engine.emit(const EngineBuffering(buffering: true));
    await flushReplayMicrotasks();
    expect(a.session.state.status, PlaybackStatus.buffering);
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    expect(scrub.begin(input: ReplayScrubInput.picture), isTrue);
    scrub.update(const Duration(seconds: 150));
    expect(await scrub.commit(), isTrue);
    expect(a.seeks, [const Duration(seconds: 150)]);
  });

  test('a cancelled drag and hover never seek, including an end callback after cancellation', () async {
    final a = await newReplayArchive();
    final held = <bool>[];
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: held.add);
    addTearDown(scrub.dispose);
    scrub
      ..begin(input: ReplayScrubInput.slider, target: const Duration(seconds: 200))
      ..update(const Duration(seconds: 300))
      ..cancel();
    expect(await scrub.commit(), isFalse);
    scrub.hover(const Duration(seconds: 400));
    expect(scrub.preview!.input, ReplayScrubInput.hover);
    expect(await scrub.commit(), isFalse);
    expect(a.seeks, isEmpty);
    expect(held, [true, false, true, false]);
  });

  test('missing duration, busy source and live playback stay inert without requesting metadata', () async {
    final a = await newReplayArchive();
    ArchivePlaybackController? current;
    final scrub = ReplayScrubController(archive: () => current, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    expect(scrub.begin(input: ReplayScrubInput.picture), isFalse);
    current = a;
    a.busy = true;
    expect(scrub.begin(input: ReplayScrubInput.picture), isFalse);
    a
      ..busy = false
      ..length = Duration.zero;
    expect(scrub.begin(input: ReplayScrubInput.slider), isFalse);
    expect(a.loads, 0);
    expect(a.seeks, isEmpty);
  });

  test('part replacement while held cancels the old intention and its metadata token', () async {
    final a = await newReplayArchive();
    final pending = Completer<VodStoryboard?>();
    a.loader = (_) => pending.future;
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    scrub
      ..begin(input: ReplayScrubInput.picture)
      ..update(const Duration(seconds: 400));
    a
      ..video = const ReplayTestVideo('part2')
      ..notifyListeners();
    expect(a.tokens.single.isCancelled, isTrue);
    expect(scrub.preview, isNull);
    pending.complete(storyboardFixture('old'));
    await flushReplayMicrotasks();
    expect(await scrub.commit(), isFalse);
    expect(a.seeks, isEmpty);
  });

  test('late metadata from another owner never replaces a new owner preview', () async {
    final a = await newReplayArchive(id: 'a');
    final b = await newReplayArchive(id: 'b');
    final pending = Completer<VodStoryboard?>();
    a.loader = (_) => pending.future;
    b.loader = (_) async => storyboardFixture('new');
    ArchivePlaybackController current = a;
    final scrub = ReplayScrubController(archive: () => current, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    scrub.begin(input: ReplayScrubInput.picture);
    current = b;
    scrub
      ..syncOwner()
      ..hover(const Duration(seconds: 35));
    await flushReplayMicrotasks();
    expect(scrub.preview!.frame!.image, endsWith('new.jpg'));
    pending.complete(storyboardFixture('old'));
    await flushReplayMicrotasks();
    expect(scrub.preview!.frame!.image, endsWith('new.jpg'));
    expect(a.tokens.single.isCancelled, isTrue);
  });

  test('many moves reuse one transient part index and a real nonuniform snapshot', () async {
    final a = await newReplayArchive();
    a.loader = (_) async => storyboardFixture('actual');
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    scrub.hover(const Duration(seconds: 35));
    await flushReplayMicrotasks();
    expect(scrub.preview!.frame!.position, const Duration(seconds: 30));
    for (var i = 0; i < 100; i++) {
      scrub.hover(Duration(seconds: i));
    }
    await flushReplayMicrotasks();
    expect(a.loads, 1);
    scrub
      ..cancel()
      ..begin(input: ReplayScrubInput.slider);
    await flushReplayMicrotasks();
    expect(a.loads, 1);
    expect(a.seeks, isEmpty);
  });

  test('unavailable or failed optional metadata keeps truthful time-only seeking', () async {
    final a = await newReplayArchive();
    a.loader = (_) async => throw const FormatException('no platform index');
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    scrub.begin(input: ReplayScrubInput.slider, target: const Duration(seconds: 50));
    await flushReplayMicrotasks();
    expect(scrub.preview!.frame, isNull);
    expect(scrub.preview!.target, const Duration(seconds: 50));
    expect(await scrub.commit(), isTrue);
    expect(a.seeks, [const Duration(seconds: 50)]);
  });

  test('busy transition invalidates release and disposal balances holds without late callbacks', () async {
    final a = await newReplayArchive();
    final pending = Completer<VodStoryboard?>();
    a.loader = (_) => pending.future;
    final held = <bool>[];
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: held.add)
      ..begin(input: ReplayScrubInput.picture);
    a
      ..busy = true
      ..notifyListeners();
    expect(await scrub.commit(), isFalse);
    a
      ..busy = false
      ..notifyListeners();
    scrub
      ..begin(input: ReplayScrubInput.picture)
      ..dispose();
    expect(held, [true, false, true, false]);
    expect(a.tokens.single.isCancelled, isTrue);
    pending.complete(storyboardFixture('late'));
    await flushReplayMicrotasks();
    expect(scrub.preview, isNull);
    expect(a.seeks, isEmpty);
  });

  test('invalid geometry cannot create an invalid target and both duration boundaries clamp', () async {
    final a = await newReplayArchive();
    final scrub = ReplayScrubController(archive: () => a, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    scrub
      ..begin(input: ReplayScrubInput.picture)
      ..updateDelta(double.nan, 100)
      ..updateDelta(20, 0);
    expect(scrub.preview!.target, const Duration(seconds: 100));
    scrub.updateDelta(-1e300, 100);
    expect(scrub.preview!.target, Duration.zero);
    scrub.update(const Duration(hours: 100));
    expect(scrub.preview!.target, a.duration);
    scrub.update(const Duration(seconds: -1));
    expect(scrub.preview!.target, Duration.zero);
  });
}
