import 'package:live_core/live_core.dart';

/// Explicit second-level sources, used only after primary follows are exhausted.
enum AutoRoomFallbackMode {
  /// Preserve the old behavior: stop without further requests.
  stop,

  /// User-selected ordered references, independent from follows.
  queue,

  /// One bounded page of a selected platform's current recommendations.
  popular,

  /// One bounded page of a selected platform/category.
  category,
}

/// Portable user preferences; invalid or incomplete remote targets fail closed.
final class AutoRoomFallback {
  /// Creates a validated source description.
  const new({this.mode = AutoRoomFallbackMode.stop, this.platform = '', this.area});

  /// Reads a setting without inventing a default platform or category.
  factory fromJson(Map<String, Object?> value) {
    final raw = value['mode'];
    final mode = raw is String ? AutoRoomFallbackMode.values.asNameMap()[raw] : null;
    if (mode == null || mode == AutoRoomFallbackMode.stop) return const AutoRoomFallback();
    if (mode == AutoRoomFallbackMode.queue) return const AutoRoomFallback(mode: AutoRoomFallbackMode.queue);
    final platform = value['platform'];
    if (platform is! String || !SiteIds.isSupported(platform)) return const AutoRoomFallback();
    if (mode == AutoRoomFallbackMode.popular) return AutoRoomFallback(mode: mode, platform: platform);
    final rawArea = value['area'];
    if (rawArea is! Map<String, Object?>) return const AutoRoomFallback();
    if (rawArea['platform'] is! String ||
        rawArea['areaId'] is! String ||
        rawArea['areaType'] != null && rawArea['areaType'] is! String) {
      return const AutoRoomFallback();
    }
    final area = LiveArea.fromJson(rawArea);
    if (area.platform != platform ||
        area.identityKey == null ||
        area.areaId.length > 256 ||
        area.areaType.length > 256) {
      return const AutoRoomFallback();
    }
    return AutoRoomFallback(mode: mode, platform: platform, area: area);
  }

  /// Current fallback policy.
  final AutoRoomFallbackMode mode;

  /// Explicit public platform, empty for stop/queue.
  final String platform;

  /// Explicit selected area, never an implicit first category.
  final LiveArea? area;

  /// The identity/settings only; no captured stream addresses or credentials.
  Map<String, Object?> toJson() => {
    'mode': mode.name,
    if (platform.isNotEmpty) 'platform': platform,
    if (area != null) 'area': area!.toJson(),
  };
}
