part of 'danmaku_overlay.dart';

/// How the flying danmaku look (3.x's danmaku settings).
@immutable
final class DanmakuLook {
  /// Creates a look.
  const new({
    this.fontSize = 16,
    this.fontWeight = 500,
    this.speed = 120,
    this.opacity = 1,
    this.area = 1,
    this.topMargin = 0,
    this.bottomMargin = 0,
    this.stroke = true,
    this.strokeWidth = 1.5,
    this.laneHeight,
    this.fontFamily,
    this.textOnly = false,
    this.scrollEnabled = true,
    this.reverse = false,
    this.topEnabled = false,
    this.bottomEnabled = false,
    this.listEnabled = false,
    this.fixedSeconds = 6,
    this.listRows = 6,
  });

  /// Font size.
  final double fontSize;

  /// Font weight, 100–900.
  final int fontWeight;

  /// Speed in logical pixels per second.
  final double speed;

  /// Opacity 0–1.
  final double opacity;

  /// Share of the height the lanes may use, 0–1.
  final double area;

  /// Pixels kept free at the top.
  final double topMargin;

  /// Pixels kept free at the bottom.
  final double bottomMargin;

  /// Whether text has an outline.
  final bool stroke;

  /// Outline width.
  final double strokeWidth;

  /// The height of a lane the mini windows give (U.2j); null is 3.x's
  /// ([lane]).
  final double? laneHeight;

  /// The font (a downloaded font's id, M12.4); null for the system's.
  final String? fontFamily;

  /// 3.x's "纯文字模式": emoticons are left out.
  final bool textOnly;

  /// Remote scrolling messages; local composition keeps its own style.
  final bool scrollEnabled;

  /// Remote scrolling enters from the left without mirroring its glyphs.
  final bool reverse;

  /// Also display remote chat in a bounded, centered top lane.
  final bool topEnabled;

  /// Also display remote chat in a bounded, centered bottom lane.
  final bool bottomEnabled;

  /// Also display the shared read-only recent-message list.
  final bool listEnabled;

  /// Lifetime of fixed messages and recent list rows, clamped to 3–15 seconds.
  final int fixedSeconds;

  /// Readable recent-message row limit, clamped to 1–6.
  final int listRows;

  /// The height of a lane: [laneHeight], else 3.x's 1.55 × the font size
  /// (24–64) and at least the font size + 10 (`track_manager.dart:14`).
  double get lane => laneHeight ?? math.max(math.max(24, fontSize * 1.55), fontSize + 10);

  /// The height of an emoticon (3.x: 1.3 × the font size, 16–48).
  double get emoteSize => (fontSize * 1.3).clamp(16, 48).toDouble();

  /// A copy with [fontSize] and [area] replaced (a portrait stream's modes).
  DanmakuLook copyWith({
    double? fontSize,
    double? area,
    bool? scrollEnabled,
    bool? reverse,
    bool? topEnabled,
    bool? bottomEnabled,
    bool? listEnabled,
    int? fixedSeconds,
    int? listRows,
  }) => DanmakuLook(
    fontSize: fontSize ?? this.fontSize,
    fontWeight: fontWeight,
    speed: speed,
    opacity: opacity,
    area: area ?? this.area,
    topMargin: topMargin,
    bottomMargin: bottomMargin,
    stroke: stroke,
    strokeWidth: strokeWidth,
    laneHeight: laneHeight,
    fontFamily: fontFamily,
    textOnly: textOnly,
    scrollEnabled: scrollEnabled ?? this.scrollEnabled,
    reverse: reverse ?? this.reverse,
    topEnabled: topEnabled ?? this.topEnabled,
    bottomEnabled: bottomEnabled ?? this.bottomEnabled,
    listEnabled: listEnabled ?? this.listEnabled,
    fixedSeconds: fixedSeconds ?? this.fixedSeconds,
    listRows: listRows ?? this.listRows,
  );

  @override
  bool operator ==(Object other) =>
      other is DanmakuLook &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.speed == speed &&
      other.opacity == opacity &&
      other.area == area &&
      other.topMargin == topMargin &&
      other.bottomMargin == bottomMargin &&
      other.stroke == stroke &&
      other.strokeWidth == strokeWidth &&
      other.laneHeight == laneHeight &&
      other.fontFamily == fontFamily &&
      other.textOnly == textOnly &&
      other.scrollEnabled == scrollEnabled &&
      other.reverse == reverse &&
      other.topEnabled == topEnabled &&
      other.bottomEnabled == bottomEnabled &&
      other.listEnabled == listEnabled &&
      other.fixedSeconds == fixedSeconds &&
      other.listRows == listRows;

  @override
  int get hashCode => Object.hash(
    fontSize,
    fontWeight,
    speed,
    opacity,
    area,
    topMargin,
    bottomMargin,
    stroke,
    strokeWidth,
    laneHeight,
    fontFamily,
    textOnly,
    Object.hash(scrollEnabled, reverse, topEnabled, bottomEnabled, listEnabled, fixedSeconds, listRows),
  );
}

/// How many display refreshes pass between two paintings of the danmaku
/// (U.2h c3): the frame-rate [cap] as a whole fraction of the [refreshRate],
/// the largest one not above the cap (144 Hz with a cap of 60 paints every
/// third refresh, 48 times a second; 120 Hz every second one). Steps stay
/// even, where 3.x's cap of 60 on 90 or 144 Hz alternated one and two
/// refreshes. No cap paints every refresh.
int danmakuFrameDivisor({required double refreshRate, int? cap}) {
  if (cap == null || cap <= 0 || refreshRate <= 0) return 1;
  // A display that reports 120.3 Hz is still 120.
  return math.max(1, (refreshRate / cap - 0.02).ceil());
}

/// The width of a flying gift's frame (A08.12): a precious one's is
/// thicker, so the tiers differ without their colour (as the gift line's
/// marks, A08.11 c3).
double giftFrameWidth(LiveGiftTier tier) => tier == LiveGiftTier.precious ? 2 : 1.2;

/// Whether [message] is taken back by [retraction] (the flying layer).
bool retracts(LiveRetraction retraction, LiveMessage message) {
  if (retraction.isAll) return true;
  final messageId = retraction.messageId;
  if (messageId != null) return message.messageId == messageId;
  return retraction.userId != null && message.userId == retraction.userId;
}
