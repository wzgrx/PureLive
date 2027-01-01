part of 'settings_row.dart';

/// An RTL-safe slider row with a right-aligned (end-aligned) tabular value
/// pill that never overlaps the subtitle, directional track stop markers, and
/// two-stage Android TV remote adjustment (focus row -> press OK -> Left/Right).
class SettingsSliderRow extends StatefulWidget {
  /// Creates the row.
  const new({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
    this.onChangeEnd,
    this.divisions,
    this.marks = const [],
    this.icon,
    this.leading,
    this.subtitle,
    this.below,
    this.enabled = true,
    this.disabledReason,
    this.tvConfirmToAdjust = false,
    super.key,
  });

  /// The title.
  final String title;

  /// The value shown.
  final double value;

  /// The minimum bound.
  final double min;

  /// The maximum bound.
  final double max;

  /// The pill's text ("100%", "12px", "-6.0 dB").
  final String label;

  /// Invoked on every value move.
  final ValueChanged<double>? onChanged;

  /// Invoked at the end of a drag or TV step.
  final ValueChanged<double>? onChangeEnd;

  /// Discrete steps of the slider.
  final int? divisions;

  /// Values marked on the track (the usual stops).
  final List<double> marks;

  /// The leading icon.
  final IconData? icon;

  /// A widget instead of [icon].
  final Widget? leading;

  /// The explanation under [title].
  final String? subtitle;

  /// Shown under the slider (an example text).
  final Widget? below;

  /// See `SettingsRow.enabled`.
  final bool enabled;

  /// See `SettingsRow.disabledReason`.
  final String? disabledReason;

  /// When true on television (`SettingsRowStyle.tvOf(context)`), requires
  /// pressing OK/Enter on the row before Left/Right changes [value] (matching
  /// `TvSliderRow` on multi-column / chip-rich TV settings screens).
  final bool tvConfirmToAdjust;

  @override
  State<SettingsSliderRow> createState() => _SettingsSliderRowState();
}

class _SettingsSliderRowState extends State<SettingsSliderRow> {
  bool _tvAdjusting = false;

  double get _step {
    final span = widget.max - widget.min;
    if (span <= 0) return 0;
    final count = (widget.divisions != null && widget.divisions! > 0) ? widget.divisions! : 20;
    return span / count;
  }

  KeyEventResult _handleTvKey(FocusNode node, KeyEvent event) {
    if (!_tvAdjusting) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.browserBack) {
      if (event is KeyDownEvent) setState(() => _tvAdjusting = false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyDownEvent) setState(() => _tvAdjusting = false);
      return KeyEventResult.ignored;
    }
    if (key != LogicalKeyboardKey.arrowLeft && key != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) return KeyEventResult.handled;
    final step = _step;
    if (step <= 0 || !widget.enabled || widget.onChanged == null) return KeyEventResult.handled;
    final delta = key == LogicalKeyboardKey.arrowLeft ? -step : step;
    final raw = (widget.value + delta).clamp(widget.min, widget.max);
    final next = widget.divisions != null && widget.divisions! > 0
        ? (widget.min + ((raw - widget.min) / step).round() * step).clamp(widget.min, widget.max)
        : raw;
    if ((next - widget.value).abs() > 1e-6) {
      widget.onChanged!(next);
      widget.onChangeEnd?.call(next);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final sizes = LiveFontSizes.of(theme.textTheme);
    final tv = SettingsRowStyle.tvOf(context);
    final twoStageTv = tv && widget.tvConfirmToAdjust;
    final usable = widget.enabled && widget.onChanged != null;
    final adjusting = twoStageTv && _tvAdjusting && usable;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final pill = DecoratedBox(
      key: const ValueKey('settings-slider-pill'),
      decoration: BoxDecoration(
        color: adjusting ? colors.primary : tokens.brandSoft,
        borderRadius: adjusting ? AppRadii.pill : AppRadii.sm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (adjusting && widget.value > widget.min)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(AppIcons.back, size: 14, color: colors.onPrimary),
                ),
              Text(
                widget.label,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.end,
                style: (theme.textTheme.bodyMedium ?? const TextStyle()).tabular.copyWith(
                  fontSize:
                      SettingsRowStyle.maybeOf(context)?.valueFontSize ?? (tv ? sizes.titleMedium : sizes.bodyMedium),
                  fontWeight: FontWeight.w600,
                  color: adjusting ? colors.onPrimary : colors.primary,
                ),
              ),
              if (adjusting && widget.value < widget.max)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(AppIcons.navigate, size: 14, color: colors.onPrimary),
                ),
            ],
          ),
        ),
      ),
    );
    final span = widget.max - widget.min;
    final slider = SliderTheme(
      data: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: colors.primary,
        inactiveTrackColor: colors.primary.withValues(alpha: 0.18),
        thumbColor: adjusting ? colors.onPrimary : colors.primary,
        overlayColor: colors.primary.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(elevation: 0, pressedElevation: 0),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        showValueIndicator: ShowValueIndicator.never,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.marks.isNotEmpty && span > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  child: LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      children: [
                        for (final mark in widget.marks)
                          PositionedDirectional(
                            start: constraints.maxWidth * ((mark - widget.min) / span).clamp(0, 1) - 3,
                            top: constraints.maxHeight / 2 - 3,
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.45),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ExcludeFocus(
            excluding: twoStageTv,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
              child: Slider(
                value: widget.value.clamp(widget.min, widget.max),
                min: widget.min,
                max: widget.max,
                divisions: widget.divisions,
                onChanged: widget.enabled ? widget.onChanged : null,
                onChangeEnd: widget.enabled ? widget.onChangeEnd : null,
              ),
            ),
          ),
        ],
      ),
    );
    final row = SettingsRow(
      title: widget.title,
      icon: widget.icon,
      leading: widget.leading,
      subtitle: widget.subtitle,
      enabled: widget.enabled,
      disabledReason: widget.disabledReason,
      stackTrailing: false,
      onTap: twoStageTv && usable ? () => setState(() => _tvAdjusting = !_tvAdjusting) : null,
      onKeyEvent: twoStageTv ? _handleTvKey : null,
      onFocusChanged: twoStageTv
          ? (focused) {
              if (!focused && _tvAdjusting && mounted) setState(() => _tvAdjusting = false);
            }
          : null,
      trailing: pill,
      below: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Transform.translate(offset: Offset(rtl ? 14 : -14, 0), child: slider),
          ?widget.below,
        ],
      ),
    );
    if (!twoStageTv) return row;
    return PopScope(
      canPop: !_tvAdjusting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tvAdjusting) setState(() => _tvAdjusting = false);
      },
      child: row,
    );
  }
}

/// A counter row: the outlined [CounterControl] at the end; − and + change
/// the value by one step (held, they repeat), the number opens a field to
/// type it ([onValueTap]).
class SettingsCounterRow extends StatefulWidget {
  /// Creates the row.
  const new({
    required this.title,
    required this.value,
    required this.onDecrease,
    required this.onIncrease,
    required this.decreaseTooltip,
    required this.increaseTooltip,
    this.onValueTap,
    this.icon,
    this.leading,
    this.subtitle,
    this.enabled = true,
    this.disabledReason,
    this.valueKey,
    this.decreaseKey,
    this.increaseKey,
    this.subtitleMaxLines = 3,
    super.key,
  });

  /// The title.
  final String title;

  /// See `SettingsRow.subtitleMaxLines`.
  final int? subtitleMaxLines;

  /// The value as shown ("6 px").
  final String value;

  /// One step down; null at the minimum.
  final VoidCallback? onDecrease;

  /// One step up; null at the maximum.
  final VoidCallback? onIncrease;

  /// The − button's name.
  final String decreaseTooltip;

  /// The + button's name.
  final String increaseTooltip;

  /// A tap on the number.
  final VoidCallback? onValueTap;

  /// The icon.
  final IconData? icon;

  /// A widget instead of [icon].
  final Widget? leading;

  /// The explanation.
  final String? subtitle;

  /// See `SettingsRow.enabled`.
  final bool enabled;

  /// See `SettingsRow.disabledReason`.
  final String? disabledReason;

  /// Key of the number pill.
  final Key? valueKey;

  /// Key of the − button.
  final Key? decreaseKey;

  /// Key of the + button.
  final Key? increaseKey;

  @override
  State<SettingsCounterRow> createState() => _SettingsCounterRowState();
}

class _SettingsCounterRowState extends State<SettingsCounterRow> {
  @override
  Widget build(BuildContext context) => SettingsRow(
    title: widget.title,
    icon: widget.icon,
    leading: widget.leading,
    subtitle: widget.subtitle,
    enabled: widget.enabled,
    disabledReason: widget.disabledReason,
    subtitleMaxLines: widget.subtitleMaxLines,
    trailing: CounterControl(
      value: widget.value,
      semanticLabel: widget.title,
      decreaseTooltip: widget.decreaseTooltip,
      increaseTooltip: widget.increaseTooltip,
      onDecrease: widget.onDecrease,
      onIncrease: widget.onIncrease,
      onValueTap: widget.onValueTap,
      enabled: widget.enabled,
      valueKey: widget.valueKey,
      decreaseKey: widget.decreaseKey,
      increaseKey: widget.increaseKey,
    ),
  );
}
