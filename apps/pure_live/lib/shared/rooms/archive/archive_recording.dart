import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/archive/archive_time.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

/// Public metadata passed between a creator catalog and the shared player.
@immutable
final class ArchiveRecording {
  /// No media credentials or URLs are retained here.
  const new(this.video, {required this.title, required this.cover, required this.date, required this.duration});

  /// Original platform metadata used to select its resolver.
  final Object video;

  /// Original title, before presentation-only cleanup.
  final String title;

  /// Public cover image.
  final String cover;

  /// Platform-supplied publish/record date when known.
  final DateTime? date;

  /// Known duration, never guessed from a title.
  final Duration duration;

  /// Stable public id.
  String get id => switch (video) {
    final PublicWebVideo v => v.id,
    final ChzzkArchiveVideo v => v.id,
    final SoopArchiveVideo v => v.id,
    final HuyaArchiveVideo v => v.id,
    final DouyuVodVideo v => v.id,
    final VodArchive v => v.bvid,
    _ => throw StateError('Unknown archive'),
  };

  /// Platform proxy/account namespace.
  String get platform => switch (video) {
    final PublicWebVideo v => v.site,
    ChzzkArchiveVideo() => SiteIds.chzzk,
    SoopArchiveVideo() => SiteIds.soop,
    HuyaArchiveVideo() => SiteIds.huya,
    DouyuVodVideo() => SiteIds.douyu,
    _ => SiteIds.bilibili,
  };

  /// Creator name supplied with metadata, if present.
  String get author => switch (video) {
    final PublicWebVideo v => v.author,
    final ChzzkArchiveVideo v => v.authorName,
    final SoopArchiveVideo v => v.authorName,
    final HuyaArchiveVideo v => v.authorName,
    final DouyuVodVideo v => v.authorName,
    final VodArchive v => v.owner.name,
    _ => '',
  };
}

/// Removes repeated replay/date wrappers only from visible titles.
String archiveDisplayTitle(String raw, {String author = ''}) {
  var title = raw.trim().replaceFirst(RegExp(r'^【直播回放】\s*'), '');
  title = title.replaceFirst(RegExp(r'\s*\d{4}年\d{2}月\d{2}日\d{2}点场\s*$'), '');
  title = title.replaceFirst(RegExp(r'^【\d{4}-\d{2}-\d{2}[^】]*】\s*'), '');
  if (author.isNotEmpty && title.startsWith('$author：')) title = title.substring(author.length + 1).trim();
  return title.isEmpty ? raw : title;
}

/// One compact, focusable recording row shared by player and catalog.
class ArchiveRecordingTile extends StatelessWidget {
  /// Creates a row, preserving complete metadata for playback.
  const new({
    required this.recording,
    required this.onTap,
    this.position,
    this.tv = false,
    this.autofocus = false,
    this.selected = false,
    this.showAuthor = false,
    super.key,
  });

  /// Public metadata.
  final ArchiveRecording recording;

  /// Opens this recording.
  final VoidCallback? onTap;

  /// Per-recording/part local position when known.
  final Duration? position;

  /// Uses the application's established TV focus ring.
  final bool tv;

  /// Initial remote target.
  final bool autofocus;

  /// Whether this recording is currently active in the player.
  final bool selected;

  /// Includes the public author in a mixed-creator ordinary video catalog.
  final bool showAuthor;

  @override
  Widget build(BuildContext context) {
    final date = recording.date;
    final subtitle = [
      if (showAuthor && recording.author.isNotEmpty) recording.author,
      if (date != null) '${date.month}.${date.day}',
      vodTime(recording.duration),
      if (position != null && position! > Duration.zero)
        i18n(
          recording.video is VodArchive ? 'archive_part_resume_position' : 'replay_position',
          args: {'position': vodTime(position!)},
        ),
    ].join('  ');
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      child: Row(
        children: [
          if (recording.cover.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(
                recording.cover,
                width: 100,
                height: 60,
                cacheWidth: 300,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(width: 100, height: 60, child: Icon(AppIcons.vodCatalog)),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  archiveDisplayTitle(recording.title, author: recording.author),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.t14,
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.t12.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final decorated = selected
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(8),
            ),
            child: content,
          )
        : content;
    return Semantics(
      selected: selected,
      child: tv
          ? TvFocusable(autofocus: autofocus, zoom: false, onTap: onTap, builder: (_, _) => decorated)
          : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: decorated),
    );
  }
}

/// A catalog choice, containing public metadata only.
@immutable
final class ArchiveSelection {
  /// The creator room is optional for standalone official-video catalogs.
  const new({required this.recording, this.recordings = const [], this.room, this.partId, this.resumeAt});

  /// Selected recording.
  final ArchiveRecording recording;

  /// Other loaded recordings by this creator.
  final List<ArchiveRecording> recordings;

  /// Verified invoking live room, when available.
  final LiveRoom? room;

  /// Optional part id to open directly (e.g. session reopen after mirror/decode toggle).
  final String? partId;

  /// Optional starting position to seek to during the initial archive open.
  final Duration? resumeAt;

  /// Keeps the recording and its catalog together with the requested part.
  ArchiveSelection withPlayback(String? part, Duration? position) =>
      ArchiveSelection(recording: recording, recordings: recordings, room: room, partId: part, resumeAt: position);

  /// Identity used only in memory when the catalog has no live-room id.
  LiveRoom get presenter =>
      room ??
      LiveRoom(
        platform: recording.platform,
        roomId: 'archive-${recording.id}',
        nick: recording.author,
        title: recording.title,
        cover: recording.cover,
        avatar: recording.video is VodArchive ? (recording.video as VodArchive).owner.face : '',
      );
}

/// Opens the existing room page directly in replay mode.
@immutable
final class ArchiveRoomArguments {
  /// Callbacks remain in memory and never enter platform links or storage.
  const new({required this.selection, this.onRetire, this.onProgress});

  /// Initial archive and presenter metadata.
  final ArchiveSelection selection;

  /// Completes only after the owning runtime actually releases playback.
  final ValueChanged<Future<void>>? onRetire;

  /// A catalog may refresh a known part label without tree-locked setState.
  final void Function(String id, int? part, Duration position)? onProgress;
}
