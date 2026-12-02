import 'dart:math' as math;

import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/danmaku/chat_text.dart';
import 'package:pure_live/features/live_play/local_interaction/local_chat_line.dart';

/// Whether a badge uses the generic Bilibili gradient or a site's own tinted
/// block. Native medal RGB ignores this.
enum FanBadgeLook {
  /// The generic fallback: deep-to-light gradient, no outline.
  gradient,

  /// A site's own block: a light tint of its level colour and no outline.
  tinted,
}

/// The app's one fan-badge builder: "牌子名 等级" in the `ChatChip` block.
///
/// A site supplies only its data:
/// - [nativeColors] when its protocol carries medal RGB; they win.
/// - [color] when the site already resolved a base colour.
/// - [level] alone for the shared nine-band palette; no level and no colour
///   falls back to Bilibili blue.
/// - [look] to keep a site's own tinted block instead of the generic gradient.
///
/// The widget owns sizing and text. Fallback colours target 4.5:1 ink;
/// arbitrary native gradients keep their RGB and choose the more readable ink. The generic path draws Bilibili's
/// deep-to-light gradient; the tinted path keeps a site's own block. Only a
/// native medal's own border is kept; neither fallback adds one.
class FanBadgeView extends StatelessWidget {
  /// Creates the shared fan badge.
  const new({
    super.key,
    required this.theme,
    required this.name,
    this.level = '',
    this.nativeColors,
    this.color,
    this.look = FanBadgeLook.gradient,
    this.background,
    this.sizing = ChatSizing.standard,
    this.chipKey,
  });

  /// The list's theme, for the chip's text sizing and the default block.
  final ThemeData theme;

  /// The medal's name.
  final String name;

  /// The medal's level, empty when the platform has only a name.
  final String level;

  /// Native medal colours, when the protocol has them.
  final LiveFanBadgeColors? nativeColors;

  /// An explicit base colour. When null, [level] picks the shared nine-band
  /// palette; with neither, the badge uses Bilibili blue.
  final Color? color;

  /// The generic gradient or a site's own tinted block.
  final FanBadgeLook look;

  /// The surface behind a tinted block, used to pick readable words.
  final Color? background;

  /// The chat list's text sizing.
  final ChatSizing sizing;

  /// The key on the `ChatChip`, so callers and tests still find the badge.
  final Key? chipKey;

  /// Deep and light stops of the default Bilibili-blue medallion, for a site
  /// with neither native colours nor a level palette.
  static const Color defaultGradientStart = FanBadgeColors.defaultGradientStart;

  /// The lighter right stop of the default medallion.
  static const Color defaultGradientEnd = FanBadgeColors.defaultGradientEnd;

  @override
  Widget build(BuildContext context) {
    final label = name.trim();
    if (label.isEmpty) return const SizedBox.shrink();
    final tier = level.trim();
    final native = nativeColors;
    final text = tier.isEmpty ? label : '$label $tier';
    final style = ChatChip.styleOf(theme, sizing);

    if (native != null) {
      final start = _native(native.start);
      final end = native.end == null ? start : _native(native.end!);
      final ink = _nativeInk(start, end);
      return ChatChip(
        key: chipKey,
        text: text,
        background: start,
        gradient: end == start ? null : LinearGradient(colors: [start, end]),
        border: native.border == null ? null : Border.all(color: _native(native.border!)),
        style: style?.copyWith(color: ink, shadows: _nativeEdge(ink, start, end)),
      );
    }

    if (look == FanBadgeLook.tinted) {
      final base = color ?? theme.colorScheme.primary;
      final chipBackground = base.withValues(alpha: 0.16);
      final ground = background ?? theme.colorScheme.surface;
      return ChatChip(
        key: chipKey,
        text: text,
        background: chipBackground,
        style: style?.copyWith(color: _readableOn(base, Color.alphaBlend(chipBackground, ground))),
      );
    }

    final tierNumber = int.tryParse(tier);
    final dark = theme.brightness == Brightness.dark;
    final light = color ?? (tierNumber == null ? defaultGradientEnd : fanBadgeLevelColor(tierNumber, dark: dark));
    var deep = color == null && tierNumber == null ? defaultGradientStart : _deep(light);
    final ink = _gradientInk(deep, light);
    if (ink == FanBadgeColors.darkInk && _contrast(ink, deep) < 4.5) {
      deep = _raiseForBlack(deep);
    }

    return ChatChip(
      key: chipKey,
      text: text,
      background: deep,
      gradient: LinearGradient(colors: [deep, light]),
      style: style?.copyWith(color: ink),
    );
  }

  static Color _native(LiveMessageColor color) => Color.fromARGB(255, color.r, color.g, color.b);

  /// Black or white, whichever stays more readable across both native stops.
  static Color _nativeInk(Color start, Color end) {
    const white = FanBadgeColors.lightInk;
    const black = FanBadgeColors.darkInk;
    final whiteWorst = math.min(_contrast(white, start), _contrast(white, end));
    final blackWorst = math.min(_contrast(black, start), _contrast(black, end));
    return whiteWorst >= blackWorst ? white : black;
  }

  /// A thin opposite-colour edge keeps words distinct on an extreme native
  /// gradient without changing the platform's actual medal colours.
  static List<Shadow>? _nativeEdge(Color ink, Color start, Color end) {
    if (math.min(_contrast(ink, start), _contrast(ink, end)) >= 4.5) return null;
    final edge = ink == FanBadgeColors.darkInk ? FanBadgeColors.lightInk : FanBadgeColors.darkInk;
    return [
      for (final offset in const [Offset(-0.75, 0), Offset(0.75, 0), Offset(0, -0.75), Offset(0, 0.75)])
        Shadow(color: edge, offset: offset),
    ];
  }

  /// The deep left stop: twelve points darker in the same hue.
  static Color _deep(Color light) {
    final hsl = HSLColor.fromColor(light);
    return hsl.withLightness((hsl.lightness - 0.12).clamp(0.0, 1.0)).toColor();
  }

  /// A dark stop that still clears 4.5:1 with black, for a bright level colour
  /// whose twelve-point-deep stop would fall just short.
  static Color _raiseForBlack(Color deep) {
    final hsl = HSLColor.fromColor(deep);
    var lightness = hsl.lightness;
    var raised = deep;
    while (_contrast(FanBadgeColors.darkInk, raised) < 4.5 && lightness < 1) {
      lightness = (lightness + 0.004).clamp(0.0, 1.0);
      raised = hsl.withLightness(lightness).toColor();
    }
    return raised;
  }

  /// The colour itself when it reads at 4.5:1, else darker step by step on a
  /// light ground (lighter on a dark one) until it does.
  static Color _readableOn(Color color, Color ground) {
    if (_contrast(color, ground) >= 4.5) return color;
    final luminance = ground.computeLuminance();
    final darker = (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05);
    final hsl = HSLColor.fromColor(color);
    var lightness = hsl.lightness;
    while (true) {
      lightness = (lightness + (darker ? -0.01 : 0.01)).clamp(0.0, 1.0);
      final next = hsl.withLightness(lightness).toColor();
      if (_contrast(next, ground) >= 4.5 || lightness == 0 || lightness == 1) return next;
    }
  }

  static Color _gradientInk(Color deep, Color light) {
    const white = FanBadgeColors.lightInk;
    const black = FanBadgeColors.darkInk;
    final whiteWorst = math.min(_contrast(white, deep), _contrast(white, light));
    final blackWorst = math.min(_contrast(black, deep), _contrast(black, light));
    return whiteWorst >= blackWorst ? white : black;
  }

  static double _contrast(Color a, Color b) {
    final la = a.withValues(alpha: 1).computeLuminance();
    final lb = b.withValues(alpha: 1).computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }
}
