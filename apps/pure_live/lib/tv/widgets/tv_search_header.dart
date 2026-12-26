import 'dart:async';

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/phone_bridge.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

/// Unified TV search header shared across Live Search, Video Search, and Music
/// Search (`TV-057`, `TV-069`): single-row search input + primary Search CTA +
/// one-click Phone QR input (`PhoneBridge`) + optional trailing actions.
class TvSearchHeader extends StatefulWidget {
  /// Creates the unified search header.
  const new({
    required this.text,
    required this.hint,
    required this.onSubmitted,
    this.title,
    this.fieldKey,
    this.focusNode,
    this.autofocus = false,
    this.showSearchButton = true,
    this.onDown,
    this.onUp,
    this.onEditingStarted,
    this.trailing = const [],
    super.key,
  });

  /// Current query text.
  final String text;

  /// Placeholder shown when [text] is empty.
  final String hint;

  /// Dialog title for remote text entry and phone QR input.
  final String? title;

  /// Key for the [TvInputField] (preserving test keys).
  final Key? fieldKey;

  /// Focus node of the search input field.
  final FocusNode? focusNode;

  /// Focuses the input field initially when true.
  final bool autofocus;

  /// Whether to show a dedicated search trigger button beside the field.
  final bool showSearchButton;

  /// Invoked when a query is submitted from remote IME or phone QR.
  final ValueChanged<String> onSubmitted;

  /// Optional D-pad Down handoff from the header row.
  final VoidCallback? onDown;

  /// Optional D-pad Up handoff from the header row.
  final VoidCallback? onUp;

  /// Optional callback fired before remote text editing starts.
  final VoidCallback? onEditingStarted;

  /// Extra compact trailing actions (e.g., Search Filter/Scope button).
  final List<Widget> trailing;

  @override
  State<TvSearchHeader> createState() => _TvSearchHeaderState();
}

class _TvSearchHeaderState extends State<TvSearchHeader> {
  bool _phonePending = false;

  Future<void> _phoneInput(PhoneBridge bridge) async {
    if (_phonePending) return;
    _phonePending = true;
    Map<String, String>? values;
    try {
      values = await bridge.input(
        context,
        PhoneInputRequest(
          title: widget.title ?? widget.hint,
          fields: [
            PhoneInputField(
              key: 'query',
              label: widget.title ?? i18n('tv_menu_search'),
              initial: widget.text,
              hint: widget.hint,
            ),
          ],
        ),
      );
    } finally {
      _phonePending = false;
    }
    if (!mounted) return;
    if (values?['query'] case final query? when query.trim().isNotEmpty) {
      widget.onSubmitted(query.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final bridge = PhoneBridge.maybeOf(context);
    return TvFocusRegion(
      horizontal: true,
      onDown: widget.onDown,
      onUp: widget.onUp,
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: TvInputField(
              key: widget.fieldKey ?? const ValueKey('tv-search-field'),
              focusNode: widget.focusNode,
              autofocus: widget.autofocus,
              text: widget.text,
              hint: widget.hint,
              title: widget.title ?? widget.hint,
              onEditingStarted: widget.onEditingStarted,
              onSubmitted: widget.onSubmitted,
            ),
          ),
          if (widget.showSearchButton && widget.text.trim().isNotEmpty || bridge != null || widget.trailing.isNotEmpty)
            Flexible(
              flex: 4,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(vertical: scale.px(TvOverscan.focusOutset)),
                clipBehavior: Clip.none,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.showSearchButton && widget.text.trim().isNotEmpty) ...[
                      SizedBox(width: scale.px(10)),
                      TvButton(
                        key: const ValueKey('tv-search-go'),
                        icon: TvIcons.search,
                        label: i18n('tv_menu_search'),
                        kind: TvButtonKind.primary,
                        onTap: () => widget.onSubmitted(widget.text.trim()),
                      ),
                    ],
                    if (bridge != null) ...[
                      SizedBox(width: scale.px(10)),
                      TvButton(
                        key: const ValueKey('tv-search-phone'),
                        icon: TvIcons.phoneInput,
                        label: i18n('tv_search_phone'),
                        onTap: () => unawaited(_phoneInput(bridge)),
                      ),
                    ],
                    for (final action in widget.trailing) ...[SizedBox(width: scale.px(10)), action],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shared recent/hot keyword chip strip with optional destructive clear action.
class TvSearchWordStrip extends StatelessWidget {
  /// Creates a titled wrap of search word pills.
  const new({
    required this.title,
    required this.words,
    required this.onPick,
    this.onRemove,
    this.onClear,
    this.keyPrefix = 'tv-search-word',
    this.clearKey,
    this.onUp,
    super.key,
  });

  /// Section title.
  final String title;

  /// Word chips.
  final List<String> words;

  /// Tap on a word chip.
  final ValueChanged<String> onPick;

  /// Optional long-press remove handler.
  final ValueChanged<String>? onRemove;

  /// Optional clear-all handler.
  final VoidCallback? onClear;

  /// Key prefix for each chip.
  final String keyPrefix;

  /// Optional key for the clear button.
  final Key? clearKey;

  /// Optional D-pad Up key handler for first row.
  final TvKeyHandler? onUp;

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return const SizedBox.shrink();
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.only(top: scale.px(14), bottom: scale.px(8)),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: palette.accent),
                ),
              ),
              if (onClear != null)
                TvButton(
                  key: clearKey,
                  small: true,
                  icon: TvIcons.clearAll,
                  label: i18n('clear'),
                  kind: TvButtonKind.danger,
                  onTap: onClear,
                ),
            ],
          ),
        ),
        Wrap(
          spacing: scale.px(10),
          runSpacing: scale.px(10),
          children: [
            for (final word in words)
              TvButton(
                key: ValueKey('$keyPrefix-$word'),
                small: true,
                label: word,
                onKey: onUp,
                onTap: () => onPick(word),
                onLongPress: onRemove == null ? null : () => onRemove!(word),
              ),
          ],
        ),
      ],
    );
  }
}
