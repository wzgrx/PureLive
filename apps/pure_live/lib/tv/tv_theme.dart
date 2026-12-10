import 'dart:math' as math;

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

// The TV look (docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件): the phone's dark colour roles seeded
// with the user's theme colour (choice A2), sizes drafted on the 960 x 540
// canvas of a 1080p television, text one step above the phone (at least 14),
// and room grids whose columns follow the text size.

/// The colours of the TV interface: the phone's dark colour roles (U.15a c4,
/// choice A2), so the TV and the phone are one palette seeded with the
/// user's theme colour. The TV is dark only (U.6b → U.15i).
@immutable
final class TvPalette {
  /// Creates the palette of [scheme] (a dark scheme).
  const new(this.scheme);

  /// The palette of [scheme]; a light scheme is replaced by the dark one of
  /// the same primary colour.
  factory of(ColorScheme scheme) => TvPalette(
    scheme.brightness == Brightness.dark
        ? scheme
        : ColorScheme.fromSeed(seedColor: scheme.primary, brightness: Brightness.dark),
  );

  /// The colour roles.
  final ColorScheme scheme;

  /// The page background (`surface`).
  Color get background => scheme.surface;

  /// The side menu and settings cards (`surfaceContainerLow`).
  Color get low => scheme.surfaceContainerLow;

  /// An idle card or tab (`surfaceContainer`).
  Color get card => scheme.surfaceContainer;

  /// A focused card, a dialog (`surfaceContainerHigh`).
  Color get raised => scheme.surfaceContainerHigh;

  /// A button, a focused row (`surfaceContainerHighest`).
  Color get highest => scheme.surfaceContainerHighest;

  /// Main text.
  Color get text => scheme.onSurface;

  /// Secondary text: names under titles, descriptions, idle icons (P5).
  Color get textSecondary => scheme.onSurfaceVariant;

  /// Accents: the main action's text, a current choice, progress.
  Color get accent => scheme.primary;

  /// Text and ticks on [accent].
  Color get onAccent => scheme.onPrimary;

  /// What is selected (the current tab, the destination): a fill (U.15a c3).
  Color get selected => scheme.primaryContainer;

  /// Text and icons on [selected].
  Color get onSelected => scheme.onPrimaryContainer;

  /// Deleting and unfollowing.
  Color get danger => scheme.error;

  /// Outlines (an unticked box, a switch that is off).
  Color get outline => scheme.outline;

  /// Separators.
  Color get divider => scheme.outlineVariant;

  /// The focus ring (near white, the same on every theme colour).
  Color get focusRing => TvColors.focusRing;

  /// Modal and drawer backdrop scrim (`rgba(0,0,0,0.56)`).
  Color get drawerScrim => AppScrims.modal;

  /// High-opacity forced-dark drawer surface (prevents HUD bleed-through).
  Color get drawerSurface => raised.withValues(alpha: 0.97);

  /// Cover badge translucent dark backing.
  Color get badgeScrim => OnVideoColors.scrim;

  /// Semantic status indicators on dark TV surfaces.
  Color get statusOk => scheme.primary;

  /// Warning accent on dark TV surfaces.
  Color get statusWarn => scheme.tertiary;

  /// Error accent on dark TV surfaces.
  Color get statusError => danger;

  @override
  bool operator ==(Object other) => other is TvPalette && other.scheme == scheme;

  @override
  int get hashCode => scheme.hashCode;
}

/// Sizes of the TV interface, scaled to the screen.
///
/// New components draw on the 960 x 540 canvas of a 1080p television ([px]:
/// the logical pixels of docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件); the room keeps pure_live_TV's
/// 1920 x 1080 drafts ([call]) until U.15d redraws it.
@immutable
final class TvScale {
  /// Creates the scale: [unit] logical pixels per design pixel and the
  /// text scale in force.
  const new({required this.unit, required this.textScale});

  /// The scale of [context]'s screen and text.
  factory of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final unit = math.min(size.width / designWidth, size.height / designHeight);
    return TvScale(unit: unit > 0 ? unit : 1, textScale: MediaQuery.textScalerOf(context).scale(1));
  }

  /// The panel the 1080p drafts are drawn for.
  static const double designWidth = 1920;

  /// The panel the 1080p drafts are drawn for.
  static const double designHeight = 1080;

  /// Logical pixels per design pixel.
  final double unit;

  /// The text scale in force (the user's size times the panel lift).
  final double textScale;

  /// [design] pixels (1920 x 1080 drafts) as logical pixels.
  double call(num design) => design * unit;

  /// [design] pixels of a box that holds text: grows with the text (3.x's
  /// `.ts(context)`), so labels are never clipped at a large text size.
  double text(num design) => design * unit * textScale;

  /// [canvas] pixels of the 960 x 540 canvas as logical pixels.
  double px(num canvas) => canvas * unit * 2;

  /// [canvas] pixels of a box that holds text (grows with the text).
  double pxText(num canvas) => canvas * unit * 2 * textScale;

  /// [canvas] pixels of a structural container whose text growth is capped
  /// at [maxScale] so 720p/large-font rails and drawers never clip.
  double pxTextCapped(num canvas, {double maxScale = 1.25}) => canvas * unit * 2 * math.min(textScale, maxScale);

  /// A text style of [size] design pixels.
  TextStyle style(num size, {FontWeight? weight, Color? color, double? height}) =>
      TextStyle(fontSize: size * unit, fontWeight: weight, color: color, height: height);

  /// A text style of [size] canvas pixels on the unified 960 × 540 logical dp
  /// coordinate grid (U.15a c5: enforced 14dp text floor).
  TextStyle font(num size, {FontWeight? weight, Color? color, double? height}) => TextStyle(
    fontSize: px(math.max(TvTextSize.small, size.toDouble())),
    fontWeight: weight,
    color: color,
    height: height,
  );

  /// Deprecated legacy 720p lift multiplier; always returns `1` now that
  /// [TvScale] operates on a single unified 960 × 540 logical dp coordinate
  /// grid with an enforced 14dp text floor (eliminates 1.5× double-scaling).
  static double legibilityLift(BuildContext context) => 1;
}

/// The text sizes of the TV (U.15a c5), in canvas pixels: one step above the
/// phone, never under 14.
abstract final class TvTextSize {
  /// Dialog titles, status titles, page titles.
  static const double title = 22;

  /// A room card's name (the streamer in the card dialog).
  static const double heading = 20;

  /// Settings row titles.
  static const double row = 17;

  /// Body text, buttons, card titles, options.
  static const double body = 16;

  /// Secondary lines: streamer names, descriptions, chips, counts.
  static const double small = 14;
}

/// Corner radii of the TV (U.15a), in canvas pixels.
abstract final class TvRadius {
  /// Cards, rows, options, inputs.
  static const double card = 12;

  /// Settings cards.
  static const double group = 16;

  /// Dialogs.
  static const double dialog = 24;

  /// Pills (buttons, tabs) are fully round.
  static const double pill = 999;
}

/// Global 5% TV overscan safe-area insets and focus-ring clearance on the
/// unified 960 × 540 logical dp grid (48dp H / 28dp V + 6dp focus outset).
abstract final class TvOverscan {
  /// 5% horizontal overscan inset (48dp on 960px canvas = 96px @1080p, 64px @720p).
  static const double horizontal = 48;

  /// 5% vertical overscan inset (28dp on 540px canvas = 56px @1080p, 37px @720p).
  static const double vertical = 28;

  /// Focus-ring + 1.05× zoom outset buffer so `#F1F3F9` 3px rings never clip.
  static const double focusOutset = 6;

  /// Standard 5% safe-area edge insets.
  static EdgeInsets padding(TvScale scale) =>
      EdgeInsets.symmetric(horizontal: scale.px(horizontal), vertical: scale.px(vertical));
}

/// Unified TV grid layout metrics on the 960 × 540 coordinate grid.
abstract final class TvGridMetrics {
  /// Standard cross-axis and main-axis card grid gap (16dp on 960px canvas).
  static const double gap = 16;

  /// Minimum readable TV card width (prevents 2-character truncation in IPTV).
  static const double minCardWidth = 175;
}

/// Applies standardized 5% TV overscan padding (`48dp` H / `28dp` V) plus
/// focus-ring clearance around a full-screen TV page or pane.
class TvSafeArea extends StatelessWidget {
  /// Wraps [child] inside the 5% TV overscan safe area.
  const new({required this.child, this.left = true, this.top = true, this.right = true, this.bottom = true, super.key});

  /// Content protected from physical TV overscan and focus-ring clipping.
  final Widget child;

  /// Whether to apply the left 5% overscan inset.
  final bool left;

  /// Whether to apply the top 5% overscan inset.
  final bool top;

  /// Whether to apply the right 5% overscan inset.
  final bool right;

  /// Whether to apply the bottom 5% overscan inset.
  final bool bottom;

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final h = scale.px(TvOverscan.horizontal);
    final v = scale.px(TvOverscan.vertical);
    return Padding(
      padding: EdgeInsets.fromLTRB(left ? h : 0, top ? v : 0, right ? h : 0, bottom ? v : 0),
      child: child,
    );
  }
}

/// How long the focus takes to arrive (U.15a c1); leaving does not animate,
/// so a held arrow never leaves a trail of half-lit items.
const Duration tvFocusDuration = Duration(milliseconds: 120);

/// Room grid columns at the user's [textScale] (pure_live_TV
/// `ThemeSettingsController.cardGridDelegate`: four columns, one fewer up
/// to 130 %, two fewer above).
int tvRoomColumns(double textScale, {int base = 4}) {
  final fewer = textScale > 1.3 ? 2 : (textScale > 1.0 ? 1 : 0);
  return math.max(1, base - fewer);
}

/// The palette of the TV interface below it, and whether focused items grow
/// (the `tvFocusZoom` setting, U.15a c2).
class TvTheme extends InheritedWidget {
  /// Provides [palette].
  const new({required this.palette, required super.child, this.zoom = true, this.backdrop = false, super.key});

  /// The colours.
  final TvPalette palette;

  /// Focused cards, buttons and tabs grow by 5 % (off on slow boxes).
  final bool zoom;

  /// A background is set (A17.8): pages paint no colour of their own, so it
  /// shows through; panels, rows and cards keep theirs.
  final bool backdrop;

  /// The colour a page paints below [context]: the theme's background, or
  /// none over a background.
  static Color pageOf(BuildContext context) {
    final theme = context.dependOnInheritedWidgetOfExactType<TvTheme>();
    return theme?.backdrop ?? false ? OnVideoColors.clear : of(context).background;
  }

  /// The palette of [context] (derived from the theme when no [TvTheme] is
  /// above, so components also work on their own in tests).
  static TvPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvTheme>()?.palette ?? TvPalette.of(Theme.of(context).colorScheme);

  /// Whether focused items grow below [context].
  static bool zoomOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<TvTheme>()?.zoom ?? true;

  @override
  bool updateShouldNotify(TvTheme oldWidget) =>
      palette != oldWidget.palette || zoom != oldWidget.zoom || backdrop != oldWidget.backdrop;
}

/// The default text and icon colours of the palette, over the page
/// background.
class TvBackground extends StatelessWidget {
  /// Paints the background under [child].
  const new({required this.child, super.key});

  /// The content.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    return ColoredBox(
      color: TvTheme.pageOf(context),
      child: IconTheme(
        data: IconThemeData(color: palette.textSecondary, size: scale.px(24)),
        child: DefaultTextStyle(
          style: scale.font(TvTextSize.body, color: palette.text),
          child: child,
        ),
      ),
    );
  }
}
