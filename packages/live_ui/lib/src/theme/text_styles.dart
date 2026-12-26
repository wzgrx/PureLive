import 'dart:math' as math;

import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic 6-step text styles (`12 / 13 / 14 / 16 / 18 / 22`) plus
/// backward-compatible `t11..t20` aliases, read from the [Theme] in scope.
///
/// Weights are strictly `FontWeight.w400` and `FontWeight.w600`. All muted
/// variants resolve from `LiveColorTokens` / `colorScheme.onSurfaceVariant`
/// rather than legacy `theme.hintColor`.
@immutable
final class AppTextStyles {
  /// Styles of [theme].
  const new(this.theme);

  /// Styles of the theme in scope.
  factory of(BuildContext context) => AppTextStyles(Theme.of(context));

  /// The theme the styles come from.
  final ThemeData theme;

  TextTheme get _base => theme.textTheme;
  ColorScheme get _colors => theme.colorScheme;
  LiveColorTokens get _tokens => LiveColorTokens.fromTheme(theme);

  Color get _secondaryInk => _colors.onSurfaceVariant;
  Color get _mutedInk => _tokens.inkMuted;

  // ---- Canonical 6-step v6.0 semantic roles ----

  /// Caption (`12 px`, `w400`, line-height `1.45`).
  TextStyle get caption => (_base.bodySmall ?? const TextStyle()).copyWith(fontWeight: FontWeight.w400, height: 1.45);

  /// Caption in secondary ink.
  TextStyle get captionMuted => caption.copyWith(color: _secondaryInk);

  /// Caption in semi-bold (`w600`).
  TextStyle get captionStrong => caption.emphasis;

  /// Compact body / dense metadata (`13 px`, `w400`, line-height `1.45`).
  TextStyle get bodySm => (_base.bodyMedium ?? const TextStyle()).copyWith(fontWeight: FontWeight.w400, height: 1.45);

  /// Compact body in secondary ink.
  TextStyle get bodySmMuted => bodySm.copyWith(color: _secondaryInk);

  /// Compact body in semi-bold (`w600`).
  TextStyle get bodySmStrong => bodySm.emphasis;

  /// Base body (`14 px`, `w400`, line-height `1.50`) — minimum floor for
  /// menus, dialogs, settings rows, buttons, and TV text.
  TextStyle get body => (_base.bodyLarge ?? const TextStyle()).copyWith(fontWeight: FontWeight.w400, height: 1.50);

  /// Base body in secondary ink.
  TextStyle get bodyMuted => body.copyWith(color: _secondaryInk);

  /// Base body in semi-bold (`w600`).
  TextStyle get bodyStrong => body.emphasis;

  /// Small title (`16 px`, `w600`, line-height `1.40`): card & section titles.
  TextStyle get titleSm => (_base.titleMedium ?? const TextStyle()).copyWith(fontWeight: FontWeight.w600, height: 1.40);

  /// Canonical page / app bar / panel header title (`18 px`, `w600`, `1.35`).
  TextStyle get title => (_base.titleLarge ?? const TextStyle()).copyWith(fontWeight: FontWeight.w600, height: 1.35);

  /// Hero / TV display heading (`22 px`, `w600`, `1.30`).
  TextStyle get headline =>
      (_base.headlineSmall ?? const TextStyle()).copyWith(fontWeight: FontWeight.w600, height: 1.30);

  // ---- Backward-compatible aliases (retiring legacy theme.hintColor) ----

  /// Small helper text (`bodySmall`, 12 px).
  TextStyle get t11 => _base.bodySmall ?? const TextStyle();

  /// [t11] in muted ink (never double-faded).
  TextStyle get t11Muted => t11.copyWith(color: _mutedInk);

  /// [t11], primary colour, semi-bold.
  TextStyle get t11Primary => t11.copyWith(color: _colors.primary, fontWeight: FontWeight.w600);

  /// Small helper text (`bodySmall`, 12 px).
  TextStyle get t12 => _base.bodySmall ?? const TextStyle();

  /// [t12] in secondary ink.
  TextStyle get t12Muted => t12.copyWith(color: _secondaryInk);

  /// [t12], primary colour, semi-bold.
  TextStyle get t12Primary => t12.copyWith(color: _colors.primary, fontWeight: FontWeight.w600);

  /// [t12], error colour.
  TextStyle get t12Error => t12.copyWith(color: _colors.error);

  /// Compact body text (`bodyMedium`, 13 px).
  TextStyle get t13 => _base.bodyMedium ?? const TextStyle();

  /// [t13], semi-bold.
  TextStyle get t13SemiBold => t13.copyWith(fontWeight: FontWeight.w600);

  /// [t13] in secondary ink.
  TextStyle get t13Muted => t13.copyWith(color: _secondaryInk);

  /// [t13], primary colour.
  TextStyle get t13Primary => t13.copyWith(color: _colors.primary);

  /// Base body text (`bodyLarge`, 14 px).
  TextStyle get t14 => _base.bodyLarge ?? const TextStyle();

  /// [t14], semi-bold.
  TextStyle get t14SemiBold => t14.copyWith(fontWeight: FontWeight.w600);

  /// [t14] in secondary ink.
  TextStyle get t14Muted => t14.copyWith(color: _secondaryInk);

  /// [t14], primary colour.
  TextStyle get t14Primary => t14.copyWith(color: _colors.primary);

  /// Card & section titles (`titleMedium`, 16 px default).
  TextStyle get t15 => _base.titleMedium ?? const TextStyle();

  /// [t15], semi-bold.
  TextStyle get t15SemiBold => t15.copyWith(fontWeight: FontWeight.w600);

  /// [t15], primary colour, semi-bold.
  TextStyle get t15Primary => t15.copyWith(color: _colors.primary, fontWeight: FontWeight.w600);

  /// Card & section titles (`titleMedium`, 16 px default).
  TextStyle get t16 => _base.titleMedium ?? const TextStyle();

  /// [t16], semi-bold.
  TextStyle get t16SemiBold => t16.copyWith(fontWeight: FontWeight.w600);

  /// [t16], primary colour.
  TextStyle get t16Primary => t16.copyWith(color: _colors.primary, fontWeight: FontWeight.w400);

  /// Canonical page / app bar titles (`titleLarge`, 18 px default).
  TextStyle get t18 => _base.titleLarge ?? const TextStyle();

  /// Page / app bar titles (`titleLarge`, 18 px default).
  TextStyle get t20 => _base.titleLarge ?? const TextStyle();
}

/// `context.textStyles.body`: the [AppTextStyles] of the theme in scope.
extension AppTextStylesContext on BuildContext {
  /// The named text styles of the theme in scope.
  AppTextStyles get textStyles => AppTextStyles.of(this);
}

/// The most the app's text grows: the system's text size and the app's
/// "文字大小" together (at most 2×).
const double appTextScaleLimit = 2;

/// The system's text size times the app's "文字大小", preserving non-linear
/// system scaling while capping combined growth at [maxScale].
final class AppTextScaler extends TextScaler {
  /// [system] scaled by [factor], at most [maxScale] times.
  const new(this.system, this.factor, {this.maxScale = appTextScaleLimit});

  /// The platform's text scaler.
  final TextScaler system;

  /// The app's own scale factor.
  final double factor;

  /// Maximum combined scale factor (2 by default).
  final double maxScale;

  @override
  double scale(double fontSize) => math.min(system.scale(fontSize) * factor, fontSize * maxScale);

  @override
  // ignore: deprecated_member_use (TextScaler still requires this getter)
  double get textScaleFactor => math.min(system.textScaleFactor * factor, maxScale);

  @override
  bool operator ==(Object other) =>
      other is AppTextScaler && other.system == system && other.factor == factor && other.maxScale == maxScale;

  @override
  int get hashCode => Object.hash(system, factor, maxScale);
}
