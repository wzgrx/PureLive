import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/playback_lines.dart';

/// Strips trailing codec parentheses (`线路1（H.265）` → `线路1`) so MultiView
/// trigger pills stay compact while the expanded menu retains full metadata.
String _stripCodecMeta(String label) {
  final fullWidth = label.indexOf('（');
  if (fullWidth > 0) return label.substring(0, fullWidth).trim();
  final ascii = label.indexOf('(');
  if (ascii > 0) return label.substring(0, ascii).trim();
  return label.trim();
}

/// Unified Sheet 13 Form E Quality + Line picker pill for MultiView cell
/// controls and focus control bars.
///
/// Renders one compact `8 px` trigger (`原画 · 线路1 ▾`) that opens a single
/// [AppAnchoredMenu] listing qualities, lines (with origin metadata), and a
/// hairline-separated reset action. Automatically adopts Forced-Dark Theater
/// styling when [onVideo] is true.
class MultiviewStreamPicker extends StatefulWidget {
  /// Creates the unified picker for cell [index].
  const new({
    required this.controller,
    required this.index,
    required this.cell,
    this.keyPrefix = 'multiview',
    this.onVideo = false,
    this.preferAbove = false,
    this.compactLabel = false,
    this.onMenu,
    super.key,
  });

  /// MultiView playback owner.
  final MultiviewController controller;

  /// Cell position in [controller].
  final int index;

  /// Snapshot of the cell being controlled.
  final MultiviewCell cell;

  /// Prefix for trigger and option keys (`multiview` or `multiview-bar`).
  final String keyPrefix;

  /// White trigger + Forced-Dark anchored menu over video.
  final bool onVideo;

  /// Prefer unfolding above the trigger (e.g. bottom focus control bar).
  final bool preferAbove;

  /// Shortens the pill label to quality only on tight widths.
  final bool compactLabel;

  /// Notified when the menu opens (`true`) and closes (`false`).
  final ValueChanged<bool>? onMenu;

  @override
  State<MultiviewStreamPicker> createState() => _MultiviewStreamPickerState();
}

class _MultiviewStreamPickerState extends State<MultiviewStreamPicker> {
  final GlobalKey _anchor = GlobalKey();
  bool _open = false;

  Future<void> _show({
    required List<LivePlayQuality> qualities,
    required int currentQuality,
    required PlaybackState playback,
    required PlaybackLineChoices lines,
  }) async {
    if (_open || qualities.isEmpty) return;
    setState(() => _open = true);
    widget.onMenu?.call(true);
    final entries = <AppMenuEntry<(String, int)>>[
      for (var i = 0; i < qualities.length; i++)
        AppMenuEntry<(String, int)>(
          key: ValueKey('${widget.keyPrefix}-quality-item-$i'),
          value: ('quality', i),
          label: platformQualityLabel(qualities[i]),
          sectionTitle: i == 0 ? i18n('select_quality') : null,
          trailing: i == currentQuality
              ? Builder(
                  builder: (menuContext) =>
                      Icon(AppIcons.selected, size: AppIconSizes.md, color: Theme.of(menuContext).colorScheme.primary),
                )
              : null,
        ),
      if (playback.lineCount > 0)
        for (var i = 0; i < lines.labels.length; i++)
          AppMenuEntry<(String, int)>(
            key: ValueKey('${widget.keyPrefix}-line-item-$i'),
            value: ('line', i),
            label: lines.labels[i],
            description: i < lines.origins.length && lines.origins[i].isNotEmpty ? lines.origins[i] : null,
            sectionTitle: i == 0 ? i18n('select_play_line') : null,
            trailing: i == playback.lineIndex
                ? Builder(
                    builder: (menuContext) => Icon(
                      AppIcons.selected,
                      size: AppIconSizes.md,
                      color: Theme.of(menuContext).colorScheme.primary,
                    ),
                  )
                : null,
          ),
      if (widget.cell.room != null && playback.lineCount > 0)
        AppMenuEntry<(String, int)>(
          key: ValueKey('${widget.keyPrefix}-line-reset'),
          value: ('resetLine', 0),
          label: i18n('playback_reset_room_line'),
          reset: true,
        ),
    ];
    final chosen = await AppAnchoredMenu.show<(String, int)>(
      _anchor.currentContext ?? context,
      entries: entries,
      preferAbove: widget.preferAbove,
      onVideo: widget.onVideo,
      semanticLabel: i18n('select_quality'),
    );
    if (mounted) setState(() => _open = false);
    widget.onMenu?.call(false);
    if (chosen == null || !mounted) return;
    final (kind, target) = chosen;
    switch (kind) {
      case 'quality':
        unawaited(widget.controller.selectQuality(widget.index, target));
      case 'line':
        if (target != playback.lineIndex) unawaited(widget.controller.selectLine(widget.index, target));
      case 'resetLine':
        unawaited(widget.controller.resetLinePreference(widget.index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.cell.session;
    final qualities = widget.cell.qualities;
    if (!widget.cell.playing || session == null || qualities.isEmpty) return const SizedBox.shrink();
    final currentQuality = widget.cell.qualityIndex.clamp(0, qualities.length - 1);
    final qualityText = platformQualityLabel(qualities[currentQuality]);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final onVideo = widget.onVideo;
    final ink = onVideo ? OnVideoColors.foreground : tokens.ink;
    final style = theme.textTheme.bodyMedium?.emphasis.copyWith(
      color: ink,
      shadows: onVideo ? OnVideoColors.shadows : null,
    );
    final enabled = !widget.cell.switching;
    return PlaybackLineBuilder(
      session: session,
      builder: (context, playback, lines) {
        final hasLine = playback.lineCount > 0;
        final rawLineName = hasLine ? lines.name(playback.lineIndex) : null;
        final lineName = rawLineName == null ? null : _stripCodecMeta(rawLineName);
        final pillText = hasLine && !widget.compactLabel && lineName != null && lineName.isNotEmpty
            ? '$qualityText · $lineName'
            : qualityText;
        return Tooltip(
          message: hasLine ? '${i18n('select_quality')} · ${i18n('select_play_line')}' : i18n('select_quality'),
          child: FocusRing(
            borderRadius: AppRadii.chip,
            color: onVideo ? OnVideoColors.foreground : null,
            child: InkWell(
              key: ValueKey('${widget.keyPrefix}-quality'),
              borderRadius: AppRadii.chip,
              onTap: enabled
                  ? () => unawaited(
                      _show(qualities: qualities, currentQuality: currentQuality, playback: playback, lines: lines),
                    )
                  : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                  minWidth: kMinInteractiveDimension,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Center(
                    widthFactor: 1,
                    child: SizedBox(
                      key: _anchor,
                      height: 32,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: onVideo ? OnVideoColors.surfaceChip : tokens.surface2,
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
                              if (widget.cell.switching) ...[
                                SizedBox.square(
                                  dimension: 12,
                                  child: CircularProgressIndicator(strokeWidth: 1.8, color: ink),
                                ),
                                const SizedBox(width: 5),
                              ],
                              Flexible(
                                child: Text(pillText, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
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
      },
    );
  }
}
