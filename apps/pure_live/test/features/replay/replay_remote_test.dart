import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/features/live_play/replay/replay_scrub.dart';

import 'replay_scrub_support.dart';

void main() {
  test('remote repeats accumulate with bounded acceleration and release commits once', () async {
    final archive = await newReplayArchive();
    final held = <bool>[];
    final scrub = ReplayScrubController(archive: () => archive, onInteract: () {}, onHolding: held.add);
    addTearDown(scrub.dispose);
    for (var i = 0; i < 8; i++) {
      expect(scrub.remoteStep(1), isTrue);
    }
    expect(scrub.preview!.target, const Duration(seconds: 220));
    expect(scrub.preview!.origin, const Duration(seconds: 100));
    expect(scrub.preview!.input, ReplayScrubInput.remote);
    expect(scrub.preview!.frame, isNull, reason: 'Missing platform storyboard is a truthful time-only preview');
    expect(archive.seeks, isEmpty);
    expect(await scrub.commit(), isTrue);
    expect(await scrub.commit(), isFalse);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(archive.seeks, [const Duration(seconds: 220)]);
    expect(held, [true, false]);
  });

  test('remote boundaries and reversal remain bounded and cancel never seeks', () async {
    final archive = await newReplayArchive();
    final scrub = ReplayScrubController(archive: () => archive, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    for (var i = 0; i < 100; i++) {
      scrub.remoteStep(1);
    }
    expect(scrub.preview!.target, archive.duration);
    scrub.remoteStep(-1);
    expect(scrub.preview!.target, archive.duration - const Duration(seconds: 10));
    for (var i = 0; i < 100; i++) {
      scrub.remoteStep(-1);
    }
    expect(scrub.preview!.target, Duration.zero);
    scrub.cancel();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(await scrub.commit(), isFalse);
    expect(archive.seeks, isEmpty);
  });

  test('a remote without key-up commits only once at idle and a later release is inert', () async {
    final archive = await newReplayArchive();
    final scrub = ReplayScrubController(archive: () => archive, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    scrub.remoteStep(1);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(archive.seeks, [const Duration(seconds: 110)]);
    expect(await scrub.commit(), isFalse);
    expect(scrub.preview, isNull);
  });

  test('part replacement or busy source invalidates the pending remote timer', () async {
    final archive = await newReplayArchive();
    final scrub = ReplayScrubController(archive: () => archive, onInteract: () {}, onHolding: (_) {});
    addTearDown(scrub.dispose);
    scrub.remoteStep(1);
    archive
      ..video = const ReplayTestVideo('another')
      ..notifyListeners();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(archive.seeks, isEmpty);
    expect(scrub.preview, isNull);
    archive.busy = true;
    expect(scrub.remoteStep(1), isFalse);
    expect(archive.seeks, isEmpty);
  });
}
