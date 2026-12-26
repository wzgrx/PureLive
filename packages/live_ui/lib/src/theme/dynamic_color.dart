import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';

/// Harmonizes the system palette while preserving every Material 3 role
/// directly (without enumerating fields manually so SDK upgrades never drop
/// new `ColorScheme` properties).
ColorScheme toFlutterColorScheme(ColorScheme source) => source.harmonized();

/// Compatibility pass-through retained for Wave 0 callers.
ColorScheme toMaterialUiColorScheme(ColorScheme source) => source;

/// Compatibility pass-through retained for Wave 0 callers.
ThemeData toMaterialUiThemeData(ThemeData source) => source;

/// Compatibility pass-through retained for Wave 0 callers (Flutter 3.50+
/// shares `material_ui`'s inherited theme directly).
class MaterialUiThemeBridge extends StatelessWidget {
  /// Leaves the complete inherited theme available to [child].
  const new({required this.child, super.key});

  /// The subtree.
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// [DynamicColorBuilder] with the system palettes harmonized via
/// [toFlutterColorScheme].
///
/// Both schemes are null where the platform has no dynamic colour or has not
/// answered yet; then the app builds its theme from the user's colour.
class LiveDynamicColorBuilder extends StatelessWidget {
  /// Builds [builder] with the system's light and dark palettes.
  const new({required this.builder, super.key});

  /// Builds the app from the palettes.
  final Widget Function(ColorScheme? light, ColorScheme? dark) builder;

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (light, dark) {
        if (light == null || dark == null) return builder(null, null);
        return builder(light.harmonized(), dark.harmonized());
      },
    );
  }
}
