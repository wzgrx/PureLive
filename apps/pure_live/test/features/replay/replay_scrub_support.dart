import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_net/live_net.dart';
import 'package:live_player/live_player.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/shared/rooms/archive_playback.dart';

import '../live_play/live_play_support.dart';

VodStoryboard storyboardFixture(String name) => VodStoryboard(
  positions: const [Duration.zero, Duration(seconds: 30)],
  images: ['https://images.example.test/$name.jpg'],
  columns: 2,
  rows: 1,
  width: 160,
  height: 90,
);

Future<void> flushReplayMicrotasks() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.value();
  }
}

Future<ReplayTestArchive> newReplayArchive({String id = 'part1', bool cleanup = true}) async {
  final engine = FakeEngine();
  final session = fakeSession(engine);
  await session.open(
    PlaybackRequest(
      site: 'fixture',
      plan: PlaybackPlan.of(
        LivePlayUrlResolution(urls: const ['https://video.example.test/replay.mp4']),
        onDemand: true,
      ),
    ),
  );
  final archive = ReplayTestArchive(session, id: id, engine: engine);
  if (cleanup) {
    addTearDown(() async {
      archive.dispose();
      await session.dispose();
    });
  }
  return archive;
}

final class ReplayTestVideo implements ArchiveVideo {
  const new(this.id);
  @override
  final String id;
  @override
  String get title => 'Generated replay';
  @override
  Duration get duration => const Duration(minutes: 10);
}

final class ReplayTestArchive extends ArchivePlaybackController {
  new(this.session, {required String id, required this.engine}) : video = ReplayTestVideo(id);
  @override
  final PlaybackSession session;
  final FakeEngine engine;
  @override
  ArchiveVideo? video;
  @override
  Duration get position => at;
  @override
  Duration get duration => length;
  Duration at = const Duration(seconds: 100);
  Duration length = const Duration(minutes: 10);
  @override
  bool busy = false;
  @override
  Object? error;
  @override
  List<ArchiveQuality> get qualities => const [];
  @override
  String? get qualityId => null;
  @override
  Future<void> get retirement => Future.value();
  int records = 0;
  int loads = 0;
  final seeks = <Duration>[];
  final tokens = <CancelToken>[];
  Future<VodStoryboard?> Function(CancelToken?)? loader;
  @override
  Future<void> open(String id, {Duration? start}) async {}
  @override
  Future<void> selectQuality(String id) async {}
  @override
  Future<void> seek(Duration target) async {
    seeks.add(target);
    at = target;
    notifyListeners();
  }

  @override
  Future<void> record() async {
    records++;
  }

  @override
  Future<VodStoryboard?> loadStoryboard({CancelToken? cancel}) async {
    loads++;
    if (cancel != null) tokens.add(cancel);
    return await loader?.call(cancel);
  }
}
