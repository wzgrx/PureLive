import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/features/live_play/logic/room_runtime.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive/douyu_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive/douyu_archive_progress.dart';
import 'package:pure_live/shared/rooms/archive/huya_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive/part_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive/soop_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive_playback.dart';

/// The Bilibili video-on-demand plumbing (M14.0 `live_vod`): the app's HTTP
/// client (same proxy and rate rules as the live platform, site id
/// `bilibili`) and the live login cookie, so signing in once serves live
/// rooms and videos alike.
final Provider<BilibiliVodClient> vodClientProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  return BilibiliVodClient(services.http, cookies: services.cookies);
});

/// Video (UGC) endpoints: catalogs, detail, streams, comments, spaces,
/// favourites, history, search.
final Provider<BilibiliUgcApi> vodUgcProvider = Provider((ref) => BilibiliUgcApi(ref.watch(vodClientProvider)));

/// PGC endpoints: anime and film index, seasons, episode streams, followed
/// seasons.
final Provider<BilibiliPgcApi> vodPgcProvider = Provider((ref) => BilibiliPgcApi(ref.watch(vodClientProvider)));

/// Douyu's official public replay/video endpoints share the live transport/login.
final Provider<DouyuVodSource> douyuVodProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  return DouyuVodApi(services.http, cookies: services.cookies);
});

/// Local-only bounded VOD resume history; signed URLs are never stored.
final Provider<DouyuVodProgressStore> douyuVodProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return DouyuVodProgressStore(
    read: () => meta.get('douyu-vod-history-v1'),
    write: (value) => meta.set('douyu-vod-history-v1', value),
  );
});

/// Public Huya broadcast recordings, resolved independently of live streams.
final Provider<HuyaArchiveSource> huyaArchiveProvider = Provider(
  (ref) => HuyaArchiveApi(ref.watch(appServicesProvider).http),
);

/// Separate local progress namespace; contains ids and millisecond positions only.
final Provider<HuyaArchiveProgress> huyaArchiveProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return HuyaArchiveProgress(
    read: () => meta.get('huya-archive-progress-v1'),
    write: (value) => meta.set('huya-archive-progress-v1', value),
  );
});

/// Official broadcast replay collections, sharing the local Bilibili account.
final Provider<BilibiliReplaySource> bilibiliReplayProvider = Provider(
  (ref) => BilibiliReplayApi(ref.watch(vodClientProvider)),
);

/// Public room identity lookup also works when a creator is offline.
final Provider<ReplayIdentityApi> replayIdentityProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  return ReplayIdentityApi(services.http, cookies: services.cookies);
});

/// Per-part positions; no signed URLs, cookies or names enter the progress store.
final Provider<HuyaArchiveProgress> bilibiliReplayProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return HuyaArchiveProgress(
    read: () => meta.get('bilibili-replay-progress-v1'),
    write: (value) => meta.set('bilibili-replay-progress-v1', value),
    idPattern: r'^BV[0-9A-Za-z]{10}:[1-9][0-9]{0,18}$',
  );
});

/// Public SOOP replay metadata and permitted playback files.
final Provider<SoopArchiveSource> soopArchiveProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  return SoopArchiveApi(services.http, cookies: services.cookies);
});

/// Per-part positions; never includes temporary CDN URLs.
final Provider<HuyaArchiveProgress> soopArchiveProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return HuyaArchiveProgress(
    read: () => meta.get('soop-archive-progress-v1'),
    write: (value) => meta.set('soop-archive-progress-v1', value),
    idPattern: r'^[1-9][0-9]{0,18}:[1-9][0-9]{0,5}$',
  );
});

/// Public CHZZK creator replays and HLS details.
final Provider<ChzzkArchiveApi> chzzkArchiveProvider = Provider(
  (ref) => ChzzkArchiveApi(ref.watch(appServicesProvider).http),
);

/// Separate local CHZZK resume positions.
final Provider<HuyaArchiveProgress> chzzkArchiveProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return HuyaArchiveProgress(
    read: () => meta.get('chzzk-archive-progress-v1'),
    write: (value) => meta.set('chzzk-archive-progress-v1', value),
    idPattern: r'^[1-9][0-9]{0,18}:1$',
  );
});

/// Stops an existing floating decoder before a standalone catalog starts another.
final beforeArchivePlaybackProvider = Provider<Future<void> Function()>((ref) => FloatingRoom.instance.close);

/// Captures app-owned services before the creating page can enter a mini window.
ArchivePlaybackController Function(ArchiveRecording) roomArchiveFactory(
  WidgetRef ref,
  PlaybackSession session, {
  double? firstVolume,
}) {
  final huya = ref.read(huyaArchiveProvider);
  final huyaProgress = ref.read(huyaArchiveProgressProvider);
  final douyu = ref.read(douyuVodProvider);
  final douyuProgress = ref.read(douyuVodProgressProvider);
  final bili = ref.read(bilibiliReplayProvider);
  final biliProgress = ref.read(bilibiliReplayProgressProvider);
  final chzzk = ref.read(chzzkArchiveProvider);
  final chzzkProgress = ref.read(chzzkArchiveProgressProvider);
  final soop = ref.read(soopArchiveProvider);
  final soopProgress = ref.read(soopArchiveProgressProvider);
  final proxy = ref.read(appServicesProvider).proxy;
  final publicSources = ref.read(publicVideoSourcesProvider);
  final publicProgress = ref.read(publicVideoProgressProvider);
  var initial = firstVolume;
  return (recording) {
    final volume = initial ?? session.state.volume;
    initial = null;
    return switch (recording.video) {
      final PublicWebVideo video when publicSources.containsKey(video.site) && publicProgress.containsKey(video.site) =>
        PartArchiveController<PublicVideoPart, PublicVideoQuality>(
          site: video.site,
          recordingId: video.id,
          loadParts: (id, {cancel}) {
            final source = publicSources[video.site];
            if (source == null || id != video.id) {
              throw StreamUnavailable(video.site, 'Public video backend unavailable');
            }
            return source.detail(video, cancel: cancel);
          },
          qualitiesOf: (part) => part.qualities,
          lineFor: (q) => LivePlayLine(q.url, format: q.format, headers: q.headers, codec: q.codec),
          sourcesFor: (q) => [
            for (final url in [q.url, ...q.backups])
              LineSource(LivePlayLine(url, format: q.format, headers: q.headers, codec: q.codec)),
          ],
          session: session,
          progress: publicProgress[video.site]!,
          initialVolume: volume,
          ownsSession: false,
        ),
      final ChzzkArchiveVideo video => PartArchiveController<ChzzkArchivePart, ChzzkArchiveQuality>(
        site: SiteIds.chzzk,
        recordingId: video.id,
        loadParts: chzzk.detail,
        qualitiesOf: (part) => part.qualities,
        lineFor: (q) => LivePlayLine(q.url, headers: ChzzkArchiveApi.headers, format: q.format),
        sourcesFor: (q) => [
          if (q.segments case final segments?)
            LineSource(
              LivePlayLine(
                segments.firstUrl,
                headers: ChzzkArchiveApi.headers,
                format: StreamFormat.hls,
                codec: 'avc',
                lineId: 'chzzk-segments:${q.id}',
              ),
              vodPlaylist: segments.render(),
            ),
          if (q.segments == null || q.format == StreamFormat.other)
            LineSource(LivePlayLine(q.url, headers: ChzzkArchiveApi.headers, format: q.format)),
        ],
        session: session,
        progress: chzzkProgress,
        initialVolume: volume,
        ownsSession: false,
        restoreOnQualityFailure: true,
      ),
      final SoopArchiveVideo video => SoopArchiveController(
        source: soop,
        session: session,
        recording: video,
        progress: soopProgress,
        initialVolume: volume,
        ownsSession: false,
      ),
      final HuyaArchiveVideo video => HuyaArchiveController(
        source: huya,
        proxy: proxy,
        session: session,
        video: video,
        progress: huyaProgress,
        initialVolume: volume,
        ownsSession: false,
      ),
      VodArchive() => BilibiliArchiveController(
        source: bili,
        session: session,
        progress: biliProgress,
        initialVolume: volume,
        ownsSession: false,
      ),
      DouyuVodVideo() => DouyuVodController(
        source: douyu,
        session: session,
        progress: douyuProgress,
        initialVolume: volume,
        ownsSession: false,
      ),
      _ => throw UnsupportedError('Unknown archive metadata type'),
    };
  };
}
