import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Two-stage TV D-Pad text field for `PlaybackRemotePage` (#399):
/// - Traditional touch/desktop mode: renders the inline [TextField] directly.
/// - Directional TV mode (`NavigationMode.directional`): renders a single-focus
///   row ringed with [TvColors.focusRing] so D-Pad Up/Down scrolls smoothly to
///   the bottom of the page without auto-popping the system IME; pressing OK
///   opens [TvTextInput.prompt], and Back exits input without leaving the page.
class RemoteTextField extends StatefulWidget {
  /// Creates the adaptive text field.
  const new({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.prefixIcon,
    this.keyboardType,
    this.maxLength,
    this.style,
    this.enabled = true,
    this.obscureText = false,
    this.numeric = false,
    this.trimOnCommit = true,
    this.contextToken,
    super.key,
  });

  /// Key applied to the interactive field widget (`TextField` or TV browse row).
  final Key fieldKey;

  /// Bound text controller.
  final TextEditingController controller;

  /// Field label and TV prompt title.
  final String label;

  /// Leading icon inside the field box.
  final IconData prefixIcon;

  /// Keyboard type in traditional inline mode.
  final TextInputType? keyboardType;

  /// Optional maximum character length.
  final int? maxLength;

  /// Optional value text style.
  final TextStyle? style;

  /// Whether input is currently enabled.
  final bool enabled;

  /// Masks non-empty text in display and inline input.
  final bool obscureText;

  /// Restricts TV input prompt to digits only.
  final bool numeric;

  /// Trims surrounding whitespace when committing from [TvTextInput.prompt].
  final bool trimOnCommit;

  /// Optional identity token (e.g. `(targetId, inputId)`); discards stale async
  /// TV prompt edits if the active target changed while the prompt was open.
  final Object? contextToken;

  @override
  State<RemoteTextField> createState() => _RemoteTextFieldState();
}

class _RemoteTextFieldState extends State<RemoteTextField> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'remote text field');
  bool _focused = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _openTvPrompt() async {
    if (!widget.enabled) return;
    final token = widget.contextToken;
    final open = widget.obscureText ? TvTextInput.secretPrompt : TvTextInput.prompt;
    final result = await open(
      context,
      title: widget.label,
      hint: widget.label,
      text: widget.controller.text,
      numeric: widget.numeric,
      maxLength: widget.maxLength,
    );
    if (!mounted || !widget.enabled || widget.contextToken != token) return;
    if (result != null) {
      widget.controller.text = widget.trimOnCommit ? result.trim() : result;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.enabled &&
          widget.contextToken == token &&
          _focusNode.context != null &&
          _focusNode.canRequestFocus) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final directional = MediaQuery.navigationModeOf(context) == NavigationMode.directional;
    if (!directional) {
      return TextField(
        key: widget.fieldKey,
        controller: widget.controller,
        enabled: widget.enabled,
        obscureText: widget.obscureText,
        keyboardType: widget.keyboardType,
        maxLength: widget.maxLength,
        style: widget.style,
        decoration: dialogFieldDecoration(
          context,
          label: widget.label,
        ).copyWith(prefixIcon: Icon(widget.prefixIcon, size: AppIconSizes.md)),
      );
    }

    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final valueStyle = (widget.style ?? styles.t14).copyWith(
      color: widget.enabled ? tokens.ink : tokens.ink.withValues(alpha: 0.38),
    );
    final labelStyle = styles.t12.copyWith(
      color: widget.enabled ? tokens.inkSecondary : tokens.inkSecondary.withValues(alpha: 0.38),
    );

    return ExcludeFocus(
      excluding: !widget.enabled,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller,
        builder: (context, value, _) {
          final raw = value.text;
          final hasValue = raw.isNotEmpty;
          final display = !hasValue
              ? widget.label
              : (widget.obscureText ? List.filled(raw.characters.length.clamp(1, 16), '•').join() : raw);
          return Semantics(
            textField: true,
            button: true,
            enabled: widget.enabled,
            label: widget.label,
            value: hasValue ? display : '',
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: AppRadii.input,
                border: Border.all(
                  color: _focused && widget.enabled ? TvColors.focusRing : tokens.borderSubtle,
                  width: _focused && widget.enabled ? 2.5 : 1,
                ),
              ),
              child: Material(
                color: tokens.surface2,
                borderRadius: AppRadii.input,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: widget.fieldKey,
                  focusNode: _focusNode,
                  canRequestFocus: widget.enabled,
                  borderRadius: AppRadii.input,
                  onFocusChange: (focused) {
                    if (_focused != focused) setState(() => _focused = focused);
                    if (focused && context.mounted) {
                      Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 150));
                    }
                  },
                  onTap: widget.enabled ? _openTvPrompt : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          Icon(
                            widget.prefixIcon,
                            size: AppIconSizes.md,
                            color: widget.enabled ? tokens.inkSecondary : tokens.inkSecondary.withValues(alpha: 0.38),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: hasValue
                                ? Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: labelStyle,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(display, maxLines: 1, overflow: TextOverflow.ellipsis, style: valueStyle),
                                    ],
                                  )
                                : Text(
                                    widget.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: styles.t14.copyWith(color: labelStyle.color),
                                  ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Icon(
                            AppIcons.edit,
                            size: AppIconSizes.sm,
                            color: widget.enabled ? tokens.inkSecondary : tokens.inkSecondary.withValues(alpha: 0.38),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
