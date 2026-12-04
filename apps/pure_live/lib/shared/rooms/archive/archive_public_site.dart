import 'package:live_core/live_core.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// A local presenter for an explicitly registered video-only resolver.
///
/// This object never enters the live-site registry. Its live lookup/stream
/// methods fail closed; the shared room shell resolves this selection only
/// through its existing archive factory.
final class PublicVideoArchiveSite extends LiveSite {
  new _(this.id);

  /// Returns no presenter for unregistered or non-public-video selections.
  static LiveSite? forSelection(ArchiveSelection selection, Map<String, PublicVideoSource> sources) {
    final video = selection.recording.video;
    if (selection.room != null || video is! PublicWebVideo || !sources.containsKey(video.site)) return null;
    return PublicVideoArchiveSite._(video.site);
  }

  @override
  final String id;

  @override
  String get name => platformName(id);

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async =>
      throw StreamUnavailable(id, 'This source provides ordinary videos only');

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async =>
      throw StreamUnavailable(id, 'This source provides ordinary videos only');

  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async =>
      throw StreamUnavailable(id, 'This source provides ordinary videos only');
}
