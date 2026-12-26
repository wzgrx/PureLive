import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:live_ui/src/theme/live_theme.dart';

/// Which screen size an appearance belongs to (3.x keeps one per size).
enum RoomCardViewport {
  /// Phones.
  mobile,

  /// Tablets and desktop windows.
  desktop,
}

/// Where the platform name shows on a card.
enum RoomCardPlatformBadgeMode {
  /// Beside the title when the card is wide enough.
  automatic,

  /// Always, on the cover.
  always,

  /// Never.
  hidden,
}

/// The card's layout.
enum RoomCardLayout {
  /// 16:9 cover, then avatar, title and streamer.
  cover,

  /// One row without the cover.
  compact,
}

/// The single card field allowed to scroll when its text overflows.
enum RoomCardTextScrollTarget {
  /// All card text stays still.
  none,

  /// The streamer's name, including a channel title that displays that name.
  anchorName,

  /// The live duration.
  duration,
}

/// The presets of the card settings, with their stored keys.
enum RoomCardPreset {
  /// [RoomCardAppearance.compact].
  compact('compact'),

  /// [RoomCardAppearance.standard].
  standard('normal'),

  /// [RoomCardAppearance.detailed].
  detailed('rich'),

  /// Anything else.
  custom('custom');

  new(this.storageKey);

  /// The stored key.
  final String storageKey;
}

/// How room cards look (3.x `RoomCardAppearance`, from the card settings).
@immutable
final class RoomCardAppearance {
  /// Creates an appearance.
  const new({
    required this.layout,
    required this.showAvatar,
    required this.showAnchorName,
    required this.showPlatformBadge,
    required this.automaticPlatformBadge,
    required this.showAudience,
    required this.showReplayBadge,
    required this.cornerRadius,
    this.showLiveDuration = false,
    this.textScrollTarget = RoomCardTextScrollTarget.none,
  });

  /// The appearance of [preset] ([RoomCardPreset.custom] gives the standard).
  factory fromPreset(RoomCardPreset preset) => switch (preset) {
    RoomCardPreset.compact => compact,
    RoomCardPreset.detailed => detailed,
    RoomCardPreset.standard || RoomCardPreset.custom => standard,
  };

  /// Reads a stored appearance, with 3.x's older keys (`showPlatform`,
  /// `showSubtitle`, `showRecordBadge`, `cardBorderRadius`, `showAsListTile`)
  /// and its repair of the 3.1.4 compact snapshot. Missing or mistyped values
  /// take [fallback]'s; with [strict] (imports) they throw [FormatException].
  factory fromJson(Map<String, dynamic> json, {RoomCardAppearance fallback = standard, bool strict = false}) {
    bool readBool(String currentKey, String legacyKey, {required bool orElse}) {
      final value = json.containsKey(currentKey) ? json[currentKey] : json[legacyKey];
      if (value == null) return orElse;
      if (strict && value is! bool) throw FormatException('$currentKey must be a boolean');
      return value is bool ? value : orElse;
    }

    double readRadius() {
      final value = json['cornerRadius'] ?? json['cardBorderRadius'];
      if (value == null) return fallback.cornerRadius;
      if (strict && value is! num) throw const FormatException('cornerRadius must be numeric');
      if (value is! num) return fallback.cornerRadius;
      if (strict && !value.toDouble().isFinite) throw const FormatException('cornerRadius must be finite');
      return normalizeCornerRadius(value);
    }

    RoomCardLayout readLayout() {
      final value = json['layout'];
      if (value != null) {
        if (strict && value is! String) throw const FormatException('layout must be a string');
        if (value is String) {
          final normalized = value.trim().toLowerCase();
          if (normalized == RoomCardLayout.cover.name) return RoomCardLayout.cover;
          if (normalized == RoomCardLayout.compact.name || normalized == 'list' || normalized == 'listtile') {
            return RoomCardLayout.compact;
          }
          if (strict) throw const FormatException('layout must be cover or compact');
        }
        return fallback.layout;
      }
      final legacy = json['showAsListTile'];
      if (legacy == null) return fallback.layout;
      if (strict && legacy is! bool) throw const FormatException('showAsListTile must be a boolean');
      if (legacy is! bool) return fallback.layout;
      return legacy ? RoomCardLayout.compact : RoomCardLayout.cover;
    }

    bool readLiveDuration() {
      if (!json.containsKey('showLiveDuration')) return fallback.showLiveDuration;
      final value = json['showLiveDuration'];
      if (value is bool) return value;
      if (strict) throw const FormatException('showLiveDuration must be a boolean');
      return fallback.showLiveDuration;
    }

    RoomCardTextScrollTarget readScrollTarget() {
      if (!json.containsKey('textScrollTarget')) return fallback.textScrollTarget;
      final value = json['textScrollTarget'];
      if (value is String) {
        for (final target in RoomCardTextScrollTarget.values) {
          if (target.name == value) return target;
        }
      }
      if (strict) throw const FormatException('textScrollTarget must be none, anchorName or duration');
      return fallback.textScrollTarget;
    }

    // Read before the legacy repair so explicit modern fields are never lost
    // or allowed to bypass strict import validation.
    final showLiveDuration = readLiveDuration();
    final textScrollTarget = readScrollTarget();
    final hasExplicitPlatformValue = json.containsKey('showPlatformBadge') || json.containsKey('showPlatform');
    final showPlatformBadge = readBool('showPlatformBadge', 'showPlatform', orElse: fallback.showPlatformBadge);
    final automaticPlatformBadge = json.containsKey('automaticPlatformBadge')
        ? readBool('automaticPlatformBadge', 'automaticPlatformBadge', orElse: fallback.automaticPlatformBadge)
        : !hasExplicitPlatformValue && fallback.automaticPlatformBadge;

    // 3.1.4 stored the compact preset as visibility flags only; the preset key
    // proves the snapshot was not a custom layout, so restore the preset.
    final isBrokenCompactPresetSnapshot =
        fallback.layout == RoomCardLayout.compact &&
        !json.containsKey('layout') &&
        !json.containsKey('showAsListTile') &&
        !readBool('showAvatar', 'showAvatar', orElse: fallback.showAvatar) &&
        !readBool('showAnchorName', 'showSubtitle', orElse: fallback.showAnchorName) &&
        !showPlatformBadge &&
        !automaticPlatformBadge &&
        readBool('showAudience', 'showAudience', orElse: fallback.showAudience) &&
        readBool('showReplayBadge', 'showRecordBadge', orElse: fallback.showReplayBadge) &&
        readRadius() == compact.cornerRadius;
    if (isBrokenCompactPresetSnapshot) {
      return compact.copyWith(showLiveDuration: showLiveDuration, textScrollTarget: textScrollTarget);
    }

    return RoomCardAppearance(
      layout: readLayout(),
      showAvatar: readBool('showAvatar', 'showAvatar', orElse: fallback.showAvatar),
      showAnchorName: readBool('showAnchorName', 'showSubtitle', orElse: fallback.showAnchorName),
      showPlatformBadge: showPlatformBadge,
      automaticPlatformBadge: !showPlatformBadge && automaticPlatformBadge,
      showAudience: readBool('showAudience', 'showAudience', orElse: fallback.showAudience),
      showReplayBadge: readBool('showReplayBadge', 'showRecordBadge', orElse: fallback.showReplayBadge),
      cornerRadius: readRadius(),
      showLiveDuration: showLiveDuration,
      textScrollTarget: textScrollTarget,
    );
  }

  /// Default corner radius (`AppRadii.md` = 12 px).
  static const double defaultCornerRadius = 12;

  /// Smallest corner radius.
  static const double minCornerRadius = 0;

  /// Largest corner radius.
  static const double maxCornerRadius = 32;

  /// The compact preset.
  static const compact = RoomCardAppearance(
    layout: RoomCardLayout.compact,
    showAvatar: true,
    showAnchorName: true,
    showPlatformBadge: false,
    automaticPlatformBadge: false,
    showAudience: true,
    showReplayBadge: true,
    cornerRadius: 12,
  );

  /// The standard preset (the default).
  static const standard = RoomCardAppearance(
    layout: RoomCardLayout.cover,
    showAvatar: true,
    showAnchorName: true,
    showPlatformBadge: false,
    automaticPlatformBadge: true,
    showAudience: true,
    showReplayBadge: true,
    cornerRadius: defaultCornerRadius,
  );

  /// The detailed preset.
  static const detailed = RoomCardAppearance(
    layout: RoomCardLayout.cover,
    showAvatar: true,
    showAnchorName: true,
    showPlatformBadge: true,
    automaticPlatformBadge: false,
    showAudience: true,
    showReplayBadge: true,
    cornerRadius: defaultCornerRadius,
  );

  /// Layout.
  final RoomCardLayout layout;

  /// Shows the streamer's avatar.
  final bool showAvatar;

  /// Shows the streamer's name.
  final bool showAnchorName;

  /// Shows the platform on the cover (or in the compact row).
  final bool showPlatformBadge;

  /// Shows the platform beside the title when there is room.
  final bool automaticPlatformBadge;

  /// Shows the audience while live.
  final bool showAudience;

  /// Shows the replay badge.
  final bool showReplayBadge;

  /// Corner radius.
  final double cornerRadius;

  /// Opts into a verified live duration without taking width from the name.
  final bool showLiveDuration;

  /// Which overflowing field may scroll; hidden fields retain the preference.
  final RoomCardTextScrollTarget textScrollTarget;

  /// The platform badge setting as one value.
  RoomCardPlatformBadgeMode get platformBadgeMode {
    if (automaticPlatformBadge) return RoomCardPlatformBadgeMode.automatic;
    return showPlatformBadge ? RoomCardPlatformBadgeMode.always : RoomCardPlatformBadgeMode.hidden;
  }

  /// The preset equal to [appearance], or [RoomCardPreset.custom].
  static RoomCardPreset presetOf(RoomCardAppearance appearance) {
    if (appearance == compact) return RoomCardPreset.compact;
    if (appearance == standard) return RoomCardPreset.standard;
    if (appearance == detailed) return RoomCardPreset.detailed;
    return RoomCardPreset.custom;
  }

  /// [value] within [minCornerRadius]–[maxCornerRadius]; not finite gives the
  /// default.
  static double normalizeCornerRadius(num value) {
    final converted = value.toDouble();
    if (!converted.isFinite) return defaultCornerRadius;
    return converted.clamp(minCornerRadius, maxCornerRadius);
  }

  /// A copy with the given fields replaced (the radius normalised).
  RoomCardAppearance copyWith({
    RoomCardLayout? layout,
    bool? showAvatar,
    bool? showAnchorName,
    bool? showPlatformBadge,
    bool? automaticPlatformBadge,
    bool? showAudience,
    bool? showReplayBadge,
    double? cornerRadius,
    bool? showLiveDuration,
    RoomCardTextScrollTarget? textScrollTarget,
  }) => RoomCardAppearance(
    layout: layout ?? this.layout,
    showAvatar: showAvatar ?? this.showAvatar,
    showAnchorName: showAnchorName ?? this.showAnchorName,
    showPlatformBadge: showPlatformBadge ?? this.showPlatformBadge,
    automaticPlatformBadge: automaticPlatformBadge ?? this.automaticPlatformBadge,
    showAudience: showAudience ?? this.showAudience,
    showReplayBadge: showReplayBadge ?? this.showReplayBadge,
    cornerRadius: normalizeCornerRadius(cornerRadius ?? this.cornerRadius),
    showLiveDuration: showLiveDuration ?? this.showLiveDuration,
    textScrollTarget: textScrollTarget ?? this.textScrollTarget,
  );

  /// A copy showing the platform as [mode] says.
  RoomCardAppearance withPlatformBadgeMode(RoomCardPlatformBadgeMode mode) => copyWith(
    showPlatformBadge: mode == RoomCardPlatformBadgeMode.always,
    automaticPlatformBadge: mode == RoomCardPlatformBadgeMode.automatic,
  );

  /// The stored form.
  Map<String, dynamic> toJson() => {
    'layout': layout.name,
    'showAvatar': showAvatar,
    'showAnchorName': showAnchorName,
    'showPlatformBadge': showPlatformBadge,
    'automaticPlatformBadge': automaticPlatformBadge,
    'showAudience': showAudience,
    'showReplayBadge': showReplayBadge,
    'cornerRadius': normalizeCornerRadius(cornerRadius),
    'showLiveDuration': showLiveDuration,
    'textScrollTarget': textScrollTarget.name,
  };

  @override
  bool operator ==(Object other) =>
      other is RoomCardAppearance &&
      other.layout == layout &&
      other.showAvatar == showAvatar &&
      other.showAnchorName == showAnchorName &&
      other.showPlatformBadge == showPlatformBadge &&
      other.automaticPlatformBadge == automaticPlatformBadge &&
      other.showAudience == showAudience &&
      other.showReplayBadge == showReplayBadge &&
      other.cornerRadius == cornerRadius &&
      other.showLiveDuration == showLiveDuration &&
      other.textScrollTarget == textScrollTarget;

  @override
  int get hashCode => Object.hash(
    layout,
    showAvatar,
    showAnchorName,
    showPlatformBadge,
    automaticPlatformBadge,
    showAudience,
    showReplayBadge,
    cornerRadius,
    showLiveDuration,
    textScrollTarget,
  );
}

/// Card geometry shared by `RoomCard` and fixed-extent room grids (3.x
/// `RoomCardLayoutMetrics`), so a grid reserves the height a card takes.
///
/// Give the font settings' [LiveFontSizes]: 3.x measured the text at the
/// default sizes (15/13, dense 13/12) while the card drew it at the user's,
/// so larger font settings overflowed the grid cells.
abstract final class RoomCardLayoutMetrics {
  /// Height of a compact card.
  static double compactHeight({
    required RoomCardAppearance appearance,
    required bool dense,
    bool hasAction = false,
    TextScaler textScaler = TextScaler.noScaling,
    LiveFontSizes fontSizes = const LiveFontSizes(),
  }) {
    final verticalPadding = dense ? 8.0 : 10.0;
    final avatarHeight = appearance.showAvatar ? (dense ? 34.0 : 40.0) : 0.0;
    final minimumInteractiveContent = hasAction || !dense ? 48.0 : 40.0;
    final contentHeight = _textHeight(appearance: appearance, dense: dense, textScaler: textScaler, sizes: fontSizes);
    return math.max(minimumInteractiveContent, math.max(avatarHeight, contentHeight)) + verticalPadding * 2;
  }

  /// Height of the caption region beneath a 16:9 cover card.
  static double captionHeight({
    required bool dense,
    RoomCardAppearance appearance = RoomCardAppearance.standard,
    TextScaler textScaler = TextScaler.noScaling,
    LiveFontSizes fontSizes = const LiveFontSizes(),
  }) {
    final baseHeight = dense ? 64.0 : 72.0;
    final padding = dense ? 16.0 : 20.0;
    final textHeight = _textHeight(appearance: appearance, dense: dense, textScaler: textScaler, sizes: fontSizes);
    return math.max(baseHeight, textHeight + padding);
  }

  /// Height of a card [itemWidth] wide in a grid.
  static double gridMainAxisExtent({
    required double itemWidth,
    required RoomCardAppearance appearance,
    required bool dense,
    TextScaler textScaler = TextScaler.noScaling,
    LiveFontSizes fontSizes = const LiveFontSizes(),
  }) {
    if (appearance.layout == RoomCardLayout.compact) {
      return compactHeight(appearance: appearance, dense: dense, textScaler: textScaler, fontSizes: fontSizes);
    }
    return math.max(0, itemWidth) * 9 / 16 +
        captionHeight(dense: dense, appearance: appearance, textScaler: textScaler, fontSizes: fontSizes);
  }

  static double _textHeight({
    required RoomCardAppearance appearance,
    required bool dense,
    required TextScaler textScaler,
    required LiveFontSizes sizes,
  }) {
    // The card's styles: title bodyMedium/titleMedium, metadata bodySmall/bodyMedium.
    // Text rounds each laid-out line up to a logical pixel. Round each
    // budget separately too, rather than losing fractions across three rows.
    final titleHeight = (textScaler.scale(dense ? sizes.bodyMedium : sizes.titleMedium) * 1.3).ceilToDouble();
    final subtitleHeight = (textScaler.scale(dense ? sizes.bodySmall : sizes.bodyMedium) * 1.3).ceilToDouble();
    final gap = dense ? 2.0 : 3.0;
    var height = titleHeight;
    if (appearance.showAnchorName) height += gap + subtitleHeight;
    // Live duration sits in the caption metadata line in both cover and compact layouts.
    if (appearance.showLiveDuration) {
      height += gap + subtitleHeight;
    }
    return height;
  }
}
