import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/archive.dart';
import 'package:meta/meta.dart';

/// Public ordinary-video identity. Transient page context stays only in memory.
@immutable
final class PublicWebVideo {
  /// No media URL, account cookie or storage serialization.
  const new({
    required this.site,
    required this.id,
    required this.title,
    this.cover = '',
    this.authorId = '',
    this.author = '',
    this.duration = Duration.zero,
    this.publishedAt,
    this.pageToken = '',
    this.pageSource = '',
  });

  /// Platform namespace.
  final String site;

  /// Actual public video/note id, separate from live-room identity.
  final String id;

  /// Public caption.
  final String title;

  /// Public cover.
  final String cover;

  /// Author identity when explicitly returned.
  final String authorId;

  /// Author label.
  final String author;

  /// Known duration.
  final Duration duration;

  /// Actual publish time.
  final DateTime? publishedAt;

  /// Expiring official page context, never written to history, backup or logs.
  final String pageToken;

  /// Official selection source, bound to the selected id and transient token.
  final String pageSource;
}

/// One current permitted part; temporary media URLs exist only during playback.
@immutable
final class PublicVideoPart implements ArchiveVideo {
  /// The id is the exact parent public id plus a 1-based part suffix.
  const new({required this.id, required this.title, required this.qualities, this.duration = Duration.zero});
  @override
  final String id;
  @override
  final String title;
  @override
  final Duration duration;

  /// Fresh allowed renditions, without invented premium levels.
  final List<PublicVideoQuality> qualities;
}

/// Current rendition resolved by an official public page.
@immutable
final class PublicVideoQuality implements ArchiveQuality {
  /// Every URL is checked before this object enters the player.
  const new({
    required this.id,
    required this.label,
    required this.url,
    this.format = StreamFormat.other,
    this.headers = const {},
    this.backups = const [],
    this.codec,
  });
  @override
  final String id;
  @override
  final String label;

  /// Expiring native media input, never persisted.
  final String url;

  /// Same-rendition alternate servers, in the platform's original order.
  final List<String> backups;

  /// Explicit codec family, unknown when the platform did not identify it.
  final String? codec;

  /// Explicit container type where known.
  final StreamFormat format;

  /// Minimal platform media headers, without account credentials.
  final Map<String, String> headers;
  @override
  bool get playable => jsonUrl(url) != null;
}

/// A fixed, read-only guest-page operation; application owns its browser.
typedef PublicGuestOperation = Future<Object?> Function({
  required String site,
  required Uri page,
  required String capture,
  required String script,
  CancelToken? cancel,
});

/// Resolves selected ordinary videos without retaining their signed sources.
abstract interface class PublicVideoSource {
  /// Current permitted parts/renditions for this exact selected identity.
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel});
}
