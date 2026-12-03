/// Ordering among currently verified, explicitly armed room presets.
enum RoomLiveOpenOrder {
  /// Earlier user presets first.
  forward,

  /// Later user presets first.
  reverse,
}

/// Portable selection preferences, separate from observations and claims.
final class RoomLiveOpenPolicy {
  /// Keeps a newly opened room stable for thirty seconds by default.
  const new({this.order = RoomLiveOpenOrder.forward, this.keyword = '', this.priorityTag = '', this.holdSeconds = 30});

  /// Unknown imported fields fail back to bounded, non-thrashing defaults.
  factory fromJson(Map<String, Object?> json) {
    final hold = json['holdSeconds'];
    final keyword = json['keyword'];
    final tag = json['priorityTag'];
    return RoomLiveOpenPolicy(
      order: json['order'] == 'reverse' ? RoomLiveOpenOrder.reverse : RoomLiveOpenOrder.forward,
      keyword: keyword is String && keyword.runes.length <= 100 ? keyword.trim() : '',
      priorityTag: tag is String && RegExp(r'^[A-Za-z0-9_.:-]{0,128}$').hasMatch(tag) ? tag : '',
      holdSeconds: hold is int && hold >= 0 && hold <= 3600 ? hold : 30,
    );
  }

  /// Stable preset order; never request completion order.
  final RoomLiveOpenOrder order;

  /// Optional case-insensitive title/streamer priority, not a new target rule.
  final String keyword;

  /// Optional existing followed-room tag priority, not another room list.
  final String priorityTag;

  /// Zero explicitly permits immediate consecutive interruptions.
  final int holdSeconds;

  /// Bounded even when constructed programmatically.
  Duration get hold => Duration(seconds: holdSeconds.clamp(0, 3600));

  /// No observations, media URLs or account data enter this setting.
  Map<String, Object?> toJson() => {
    'order': order.name,
    'keyword': keyword,
    'priorityTag': priorityTag,
    'holdSeconds': hold.inSeconds,
  };
}
