import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/tv_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Harmonises dialog action buttons onto the v6.0 14/w600 role, unified 12 px
/// corner radius (`AppRadii.button`), consistent 40 px minimum height, and
/// high-contrast `TvColors.focusRing` borders under directional TV D-Pad
/// navigation (#398) across `TextButton`, `FilledButton`, `OutlinedButton`,
/// and `ElevatedButton`.
class DialogButtonsTheme extends StatelessWidget {
  /// Wraps [child].
  const new({required this.child, super.key});

  /// The dialog subtree.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final directional = MediaQuery.navigationModeOf(context) == NavigationMode.directional;
    final text = WidgetStatePropertyAll(
      (theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
        fontSize: theme.textTheme.bodyLarge?.fontSize,
        fontWeight: FontWeight.w600,
      ),
    );
    const shape = WidgetStatePropertyAll<OutlinedBorder>(RoundedRectangleBorder(borderRadius: AppRadii.button));
    const minSize = WidgetStatePropertyAll(Size(64, 40));

    ButtonStyle merge(ButtonStyle? existing) => (existing ?? const ButtonStyle()).copyWith(
      textStyle: text,
      shape: shape,
      minimumSize: minSize,
      side: directional
          ? WidgetStateBorderSide.resolveWith((states) {
              if (states.contains(WidgetState.focused) && !states.contains(WidgetState.disabled)) {
                return const BorderSide(color: TvColors.focusRing, width: 2.5);
              }
              return existing?.side?.resolve(states);
            })
          : existing?.side,
    );

    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(style: merge(theme.textButtonTheme.style)),
        filledButtonTheme: FilledButtonThemeData(style: merge(theme.filledButtonTheme.style)),
        outlinedButtonTheme: OutlinedButtonThemeData(style: merge(theme.outlinedButtonTheme.style)),
        elevatedButtonTheme: ElevatedButtonThemeData(style: merge(theme.elevatedButtonTheme.style)),
      ),
      child: child,
    );
  }
}
