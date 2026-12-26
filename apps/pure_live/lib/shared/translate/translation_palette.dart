import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic palette for live translation UI across Light, Dark, OLED, and Android TV.
final class StudioTranslatePalette {
  /// Creates a palette snapshot.
  const new({
    required this.bg,
    required this.canvas,
    required this.bar,
    required this.ink,
    required this.dim,
    required this.sub,
    required this.line,
    required this.brand,
    required this.soft,
    required this.blue,
    required this.red,
    required this.redSoft,
    required this.warn,
    required this.warnSoft,
    required this.previewBg,
    required this.capScrim,
    required this.capTarget,
    required this.capSource,
    required this.capDraft,
    required this.overlayPill,
    required this.isOled,
  });

  /// Derives a palette from the ambient [ThemeData] and [LiveColorTokens].
  factory of(BuildContext context, {bool television = false}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.fromTheme(theme);
    final dark = scheme.brightness == Brightness.dark;
    final oled = tokens.isPureBlack || (dark && scheme.surface == LivePureBlack.surface);
    if (television) {
      return const StudioTranslatePalette(
        bg: CaptionOverlayColors.tvBg,
        canvas: CaptionOverlayColors.tvCanvas,
        bar: CaptionOverlayColors.tvBar,
        ink: CaptionOverlayColors.tvInk,
        dim: CaptionOverlayColors.tvDim,
        sub: CaptionOverlayColors.tvSub,
        line: CaptionOverlayColors.tvLine,
        brand: CaptionOverlayColors.tvBrand,
        soft: CaptionOverlayColors.tvSoft,
        blue: CaptionOverlayColors.tvBlue,
        red: CaptionOverlayColors.tvRed,
        redSoft: CaptionOverlayColors.tvRedSoft,
        warn: CaptionOverlayColors.tvWarn,
        warnSoft: CaptionOverlayColors.tvWarnSoft,
        previewBg: CaptionOverlayColors.tvBg,
        capScrim: CaptionOverlayColors.scrimTv,
        capTarget: CaptionOverlayColors.targetText,
        capSource: CaptionOverlayColors.sourceTextTv,
        capDraft: CaptionOverlayColors.draftTextTv,
        overlayPill: CaptionOverlayColors.tvCanvas,
        isOled: false,
      );
    }
    final activeTokens = oled ? LiveColorTokens.oledBlack : tokens;
    return StudioTranslatePalette(
      bg: oled ? activeTokens.canvas : (dark ? scheme.surface : activeTokens.canvas),
      canvas: oled ? activeTokens.surface : (dark ? scheme.surfaceContainerLow : activeTokens.surface),
      bar: oled ? activeTokens.surface2 : (dark ? scheme.surfaceContainer : activeTokens.surface2),
      ink: activeTokens.ink,
      dim: activeTokens.inkSecondary,
      sub: activeTokens.inkMuted,
      line: activeTokens.borderStrong,
      brand: scheme.primary,
      soft: oled
          ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.18), activeTokens.surface)
          : scheme.secondaryContainer,
      blue: activeTokens.info,
      red: activeTokens.error,
      redSoft: activeTokens.errorContainer,
      warn: activeTokens.warning,
      warnSoft: activeTokens.warningContainer,
      previewBg: CaptionOverlayColors.previewCanvas,
      capScrim: oled ? CaptionOverlayColors.scrimOled : CaptionOverlayColors.scrimDefault,
      capTarget: CaptionOverlayColors.targetText,
      capSource: CaptionOverlayColors.sourceText,
      capDraft: CaptionOverlayColors.draftText,
      overlayPill: oled ? CaptionOverlayColors.overlayPillOled : CaptionOverlayColors.overlayPillDark,
      isOled: oled,
    );
  }

  /// Tabular numeric typography for latency, timestamps, and offsets.
  static const TextStyle tabularFiguresStyle = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

  /// Page/sheet surface background.
  final Color bg;

  /// Elevated card surface.
  final Color canvas;

  /// Segment/pill container fill.
  final Color bar;

  /// Primary text ink.
  final Color ink;

  /// Secondary text ink.
  final Color dim;

  /// Muted caption ink.
  final Color sub;

  /// Hairline divider/border.
  final Color line;

  /// Theme accent brand color.
  final Color brand;

  /// Soft accent container fill.
  final Color soft;

  /// High-contrast edit/action blue.
  final Color blue;

  /// Error accent color.
  final Color red;

  /// Error container fill.
  final Color redSoft;

  /// Warning accent color.
  final Color warn;

  /// Warning container fill.
  final Color warnSoft;

  /// Pure preview canvas background (`#101520` on standard surfaces).
  final Color previewBg;

  /// Caption scrim backdrop color.
  final Color capScrim;

  /// Primary translated caption ink.
  final Color capTarget;

  /// Secondary original caption ink.
  final Color capSource;

  /// Draft hypothesis caption ink.
  final Color capDraft;

  /// Floating edit toolbar pill fill.
  final Color overlayPill;

  /// Whether true-black OLED surface is active.
  final bool isOled;
}
