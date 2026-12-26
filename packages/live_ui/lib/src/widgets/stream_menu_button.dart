import 'dart:async';

import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/widgets/app_menu.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:material_ui/material_ui.dart';

// Shared quality/line menu trigger used by live room and multi-view bars;
// delegates directly to [AppAnchoredMenu] / [showAppMenu] (Container 1).

/// The width a stream menu never goes below.
const double streamMenuMinWidth = appMenuMinWidth;

/// A compact 8 px trigger chip with the current choice and a drop-down chevron
/// that opens [AppAnchoredMenu] ([showSmallMenu]) next to itself.
///
/// When [onVideo] is true, both the trigger and the opened anchored menu
/// automatically adopt Dark Theater styling so light-mode themes never flash
/// bright white over video.
class StreamMenuButton extends StatefulWidget {
  /// Creates the button.
  const new({
    required this.label,
    required this.entries,
    required this.current,
    required this.onSelected,
    required this.tooltip,
    this.entryKey = 'stream-menu-item',
    this.busy = false,
    this.enabled = true,
    this.onVideo = false,
    this.preferAbove = false,
    this.onMenu,
    this.descriptions,
    this.dividers,
    this.resetIndex,
    this.footer,
    super.key,
  });

  /// The current choice.
  final String label;

  /// The choices, in the platform's order.
  final List<String> entries;

  /// Optional source details under each choice, in the same order.
  final List<String>? descriptions;

  /// Optional hairline divider flags before each entry.
  final List<bool>? dividers;

  /// Optional index styled as a separated reset/auto-select row.
  final int? resetIndex;

  /// Optional footer widget shown under a hairline divider.
  final Widget? footer;

  /// The index of the current choice.
  final int current;

  /// Receives the chosen index.
  final ValueChanged<int> onSelected;

  /// What the button does.
  final String tooltip;

  /// The key prefix of the menu rows (`<prefix>-<index>`).
  final String entryKey;

  /// A switch resolves: a spinner, no taps.
  final bool busy;

  /// Whether the button takes taps.
  final bool enabled;

  /// White on the video stage; also switches the opened menu to Dark Theater.
  final bool onVideo;

  /// Open above the button when the menu fits there.
  final bool preferAbove;

  /// Told when the menu opens and closes.
  final ValueChanged<bool>? onMenu;

  @override
  State<StreamMenuButton> createState() => _StreamMenuButtonState();
}

class _StreamMenuButtonState extends State<StreamMenuButton> {
  // The outline the menu sits next to (not the 48-high tap area around it).
  final GlobalKey _outline = GlobalKey();

  bool _open = false;

  Future<void> _show() async {
    if (_open || widget.entries.isEmpty) return;
    setState(() => _open = true);
    widget.onMenu?.call(true);
    final chosen = await showSmallMenu(
      _outline.currentContext ?? context,
      entries: widget.entries,
      descriptions: widget.descriptions,
      current: widget.current,
      entryKey: widget.entryKey,
      preferAbove: widget.preferAbove,
      onVideo: widget.onVideo,
      dividers: widget.dividers,
      resetIndex: widget.resetIndex,
      footer: widget.footer,
    );
    if (mounted) setState(() => _open = false);
    widget.onMenu?.call(false);
    if (chosen != null) widget.onSelected(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final onVideo = widget.onVideo;
    final ink = onVideo ? OnVideoColors.foreground : tokens.ink;
    final style = theme.textTheme.bodyMedium?.regular.copyWith(
      color: ink,
      shadows: onVideo ? OnVideoColors.shadows : null,
    );
    final enabled = widget.enabled && !widget.busy;
    return Tooltip(
      message: widget.tooltip,
      child: FocusRing(
        borderRadius: AppRadii.chip,
        color: onVideo ? OnVideoColors.foreground : null,
        child: InkWell(
          borderRadius: AppRadii.chip,
          onTap: enabled ? () => unawaited(_show()) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kMinInteractiveDimension, minWidth: kMinInteractiveDimension),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Center(
                child: SizedBox(
                  key: _outline,
                  height: 32,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: onVideo ? OnVideoColors.surfaceChip : null,
                      border: Border.all(
                        color: _open && !onVideo
                            ? scheme.primary
                            : (onVideo ? OnVideoColors.borderSubtle : tokens.borderSubtle),
                      ),
                      borderRadius: AppRadii.chip,
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 10, end: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.busy) ...[
                            SizedBox.square(
                              key: const ValueKey('stream-menu-busy'),
                              dimension: 12,
                              child: CircularProgressIndicator(strokeWidth: 1.8, color: ink),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Flexible(
                            child: Text(widget.label, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 2),
                          Icon(_open ? AppIcons.foldUp : AppIcons.dropDown, size: 18, color: ink),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a choice menu anchored to [anchor] via [AppAnchoredMenu] /
/// [showAppMenu], returning the chosen entry index or null.
///
/// Keeps full backward compatibility with existing callers while gaining the
/// v6.0 `L3 Elevated` surface, 12 px radius, 1 px hairline border, 14 px
/// minimum title floor, 20 px checkmark, auto-height descriptions, optional
/// [dividers]/[resetIndex], and automatic Dark Theater styling when [onVideo]
/// is true.
Future<int?> showSmallMenu(
  BuildContext anchor, {
  required List<String> entries,
  required int current,
  List<String>? descriptions,
  List<String>? tooltips,
  List<bool>? dividers,
  int? resetIndex,
  String? title,
  String? semanticLabel,
  String entryKey = 'stream-menu-item',
  bool preferAbove = false,
  bool onVideo = false,
  double? width,
  Widget? footer,
}) {
  if (entries.isEmpty) return Future.value();
  final hasSelected = current >= 0 && current < entries.length;
  return showAppMenu<int>(
    anchor,
    entries: [
      for (final (index, entry) in entries.indexed)
        AppMenuEntry<int>(
          key: ValueKey('$entryKey-$index'),
          value: index,
          label: entry,
          description: descriptions != null && index < descriptions.length ? descriptions[index] : null,
          tooltip: tooltips != null && index < tooltips.length ? tooltips[index] : null,
          divider: dividers != null && index < dividers.length && dividers[index],
          reset: resetIndex == index,
        ),
    ],
    selected: hasSelected ? current : null,
    title: title,
    titleKey: const ValueKey('small-menu-title'),
    semanticLabel: semanticLabel,
    preferAbove: preferAbove,
    onVideo: onVideo,
    width: width,
    footer: footer,
  );
}
