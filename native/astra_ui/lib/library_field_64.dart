import 'package:material_ui/material_ui.dart';

const BorderRadius _kLibraryFieldRadius64 = BorderRadius.all(Radius.circular(14));

OutlineInputBorder _libraryFieldOutline64(Color color, double width) =>
    OutlineInputBorder(
      borderRadius: _kLibraryFieldRadius64,
      borderSide: BorderSide(color: color, width: width),
    );

InputDecoration libraryField64(InputDecoration base, ColorScheme colors) {
  final bool isDark = colors.brightness == Brightness.dark;
  final bool isEnabled = base.enabled;
  final bool isCollapsed = base.isCollapsed == true;
  final bool isDense = base.isDense ?? true;
  final bool hasError = base.errorText != null || base.error != null;
  final bool isBorderless = isCollapsed ||
      base.border == InputBorder.none ||
      (base.border == null &&
          base.enabledBorder == InputBorder.none &&
          base.focusedBorder == InputBorder.none);
  final bool useOutline = !isBorderless && base.border == null;

  final Color activeFill = isDark
      ? Color.alphaBlend(
          colors.onSurface.withValues(alpha: 0.045),
          colors.surfaceContainer,
        )
      : Color.alphaBlend(
          colors.surfaceContainerHighest.withValues(alpha: 0.36),
          colors.surface,
        );
  final Color disabledFill = colors.onSurface.withValues(alpha: isDark ? 0.03 : 0.04);
  final Color idleStroke = colors.outlineVariant.withValues(alpha: isDark ? 0.52 : 0.78);
  final Color focusedStroke = colors.primary.withValues(alpha: isDark ? 0.90 : 0.88);
  final Color disabledStroke = colors.outlineVariant.withValues(alpha: isDark ? 0.26 : 0.42);
  final Color errorStroke = colors.error.withValues(alpha: isDark ? 0.86 : 0.82);

  final Color disabledFg = colors.onSurface.withValues(alpha: 0.38);
  final Color secondaryFg = isEnabled
      ? colors.onSurfaceVariant.withValues(alpha: isDark ? 0.82 : 0.78)
      : disabledFg;
  final Color hintFg = isEnabled
      ? colors.onSurfaceVariant.withValues(alpha: isDark ? 0.62 : 0.60)
      : disabledFg;
  final Color floatingLabelFg = !isEnabled
      ? disabledFg
      : (hasError ? colors.error : colors.primary);

  final bool? resolvedFilled = isBorderless ? base.filled : (base.filled ?? true);
  final Color? resolvedFillColor = resolvedFilled == true
      ? (base.fillColor ?? (isEnabled ? activeFill : disabledFill))
      : base.fillColor;
  final double textSize = isDense ? 13.5 : 14;
  final EdgeInsetsGeometry? padding = isCollapsed
      ? base.contentPadding
      : (base.contentPadding ??
          EdgeInsets.symmetric(horizontal: 14, vertical: isDense ? 10 : 12));
  final BoxConstraints? prefixConstraints = isCollapsed
      ? base.prefixIconConstraints
      : (base.prefixIconConstraints ??
          BoxConstraints(minWidth: isDense ? 40 : 44, minHeight: isDense ? 36 : 40));
  final BoxConstraints? suffixConstraints = isCollapsed
      ? base.suffixIconConstraints
      : (base.suffixIconConstraints ??
          BoxConstraints(minWidth: isDense ? 38 : 42, minHeight: isDense ? 36 : 40));

  return base.copyWith(
    isDense: isCollapsed ? base.isDense : isDense,
    filled: resolvedFilled,
    fillColor: resolvedFillColor,
    hoverColor: base.hoverColor ??
        (isEnabled ? colors.onSurface.withValues(alpha: isDark ? 0.05 : 0.035) : Colors.transparent),
    focusColor: base.focusColor ??
        (isEnabled ? colors.primary.withValues(alpha: isDark ? 0.10 : 0.06) : Colors.transparent),
    contentPadding: padding,
    border: useOutline ? _libraryFieldOutline64(idleStroke, 1.0) : null,
    enabledBorder: base.enabledBorder ?? (useOutline ? _libraryFieldOutline64(idleStroke, 1.0) : null),
    focusedBorder: base.focusedBorder ?? (useOutline ? _libraryFieldOutline64(focusedStroke, 1.4) : null),
    disabledBorder: base.disabledBorder ?? (useOutline ? _libraryFieldOutline64(disabledStroke, 1.0) : null),
    errorBorder: base.errorBorder ?? (useOutline ? _libraryFieldOutline64(errorStroke, 1.1) : null),
    focusedErrorBorder: base.focusedErrorBorder ?? (useOutline ? _libraryFieldOutline64(colors.error, 1.5) : null),
    iconColor: base.iconColor ?? secondaryFg,
    prefixIconColor: base.prefixIconColor ?? secondaryFg,
    suffixIconColor: base.suffixIconColor ?? secondaryFg,
    prefixIconConstraints: prefixConstraints,
    suffixIconConstraints: suffixConstraints,
    hintStyle: base.hintStyle ?? TextStyle(color: hintFg, fontSize: textSize, height: 1.25),
    labelStyle: base.labelStyle ?? TextStyle(color: secondaryFg, fontSize: textSize),
    floatingLabelStyle: base.floatingLabelStyle ??
        TextStyle(color: floatingLabelFg, fontSize: 12, fontWeight: FontWeight.w500),
    helperStyle: base.helperStyle ?? TextStyle(color: hintFg, fontSize: 11.5, height: 1.25),
    errorStyle: base.errorStyle ?? TextStyle(color: colors.error, fontSize: 11.5, height: 1.25),
    counterStyle: base.counterStyle ?? TextStyle(color: hintFg, fontSize: 11.5),
    prefixStyle: base.prefixStyle ?? TextStyle(color: secondaryFg, fontSize: textSize),
    suffixStyle: base.suffixStyle ?? TextStyle(color: secondaryFg, fontSize: textSize),
  );
}
