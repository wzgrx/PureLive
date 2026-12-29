import 'package:material_ui/material_ui.dart';

import '../themes/astra_theme.dart';
import 'feedback_island_64.dart';
import 'interaction_64.dart';
import 'motion_64.dart';

/// Single shared PureLive 6.4 root app shell consumed identically by both
/// `packages/presentation` and `design/studio64_v2`.
///
/// Mounts [AstraTheme], [InteractionConfig64], [FeedbackIslandHost64], and
/// guarantees zero-midframe cross-polarity [themeAnimationDuration].
class PureLiveAppShell64 extends StatefulWidget {
  const PureLiveAppShell64({
    super.key,
    required this.child,
    this.brightness = Brightness.light,
    this.accent,
    this.oled = false,
    this.highContrast = false,
    this.fontFamily,
    this.platform,
    this.interaction = const InteractionConfigData64(),
    this.theme,
    this.themeBuilder,
    this.mountTheme = true,
    this.topClearance = 58.0,
  });

  final Widget child;
  final Brightness brightness;
  final Color? accent;
  final bool oled;
  final bool highContrast;
  final String? fontFamily;
  final TargetPlatform? platform;
  final InteractionConfigData64 interaction;

  /// Optional pre-built [ThemeData] (e.g., host-customized typography/routes).
  final ThemeData? theme;

  /// Optional post-processor applied to [AstraTheme.build] when [theme] is null.
  final ThemeData Function(ThemeData base)? themeBuilder;

  /// Set to false when an outer [MaterialApp] already owns [AnimatedTheme].
  final bool mountTheme;

  /// Top inset clearance forwarded to [FeedbackIslandHost64].
  final double topClearance;

  /// Zero-midframe cross-polarity duration helper shared by [MaterialApp] and
  /// nested preview frames: Light <-> Dark polarity flips, `ink` motion, and
  /// `reducedMotion` snap immediately in [Duration.zero].
  static Duration resolveThemeAnimationDuration({
    required Brightness? previousBrightness,
    required Brightness nextBrightness,
    required MotionProfile64 motionProfile,
    bool reducedMotion = false,
  }) {
    final polarityChanged =
        previousBrightness != null && previousBrightness != nextBrightness;
    if (polarityChanged ||
        reducedMotion ||
        motionProfile == MotionProfile64.ink) {
      return Duration.zero;
    }
    return kThemeAnimationDuration;
  }

  /// Builds the canonical [AstraTheme] for this shell configuration.
  static ThemeData buildTheme({
    required Brightness brightness,
    Color? accent,
    bool oled = false,
    bool highContrast = false,
    InteractionConfigData64 interaction = const InteractionConfigData64(),
    String? fontFamily,
    TargetPlatform? platform,
  }) => AstraTheme.build(
    brightness: brightness,
    accent: accent,
    oled: oled,
    television: interaction.television,
    highContrast: highContrast,
    materiality: interaction.materiality,
    fontFamily: fontFamily,
    platform: platform,
  );

  @override
  State<PureLiveAppShell64> createState() => _PureLiveAppShell64State();
}

class _PureLiveAppShell64State extends State<PureLiveAppShell64> {
  Brightness? _lastBrightness;

  @override
  Widget build(BuildContext context) {
    final mediaReduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final effectiveInteraction =
        (mediaReduced && !widget.interaction.reducedMotion)
            ? widget.interaction.copyWith(reducedMotion: true)
            : widget.interaction;

    final scoped = InteractionConfig64(
      data: effectiveInteraction,
      child: FeedbackIslandHost64(
        topClearance: widget.topClearance,
        child: widget.child,
      ),
    );

    if (!widget.mountTheme) return scoped;

    final baseTheme = widget.theme ??
        PureLiveAppShell64.buildTheme(
          brightness: widget.brightness,
          accent: widget.accent,
          oled: widget.oled,
          highContrast: widget.highContrast,
          interaction: effectiveInteraction,
          fontFamily: widget.fontFamily,
          platform: widget.platform,
        );
    final resolvedTheme = widget.themeBuilder?.call(baseTheme) ?? baseTheme;
    final duration = PureLiveAppShell64.resolveThemeAnimationDuration(
      previousBrightness: _lastBrightness,
      nextBrightness: resolvedTheme.brightness,
      motionProfile: effectiveInteraction.motionProfile,
      reducedMotion: effectiveInteraction.reducedMotion,
    );
    _lastBrightness = resolvedTheme.brightness;

    return AnimatedTheme(
      data: resolvedTheme,
      duration: duration,
      child: scoped,
    );
  }
}
