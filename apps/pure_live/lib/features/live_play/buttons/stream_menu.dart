import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/player/replay_control_focus.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/playback_lines.dart';

/// Minimum viewport width where the opt-in desktop split mode renders separate
/// quality and line pills (v6.0 Sheet 13 Form E).
const double desktopSplitPickersMinWidth = 1000;

/// Width thresholds for the merged quality·line pill's 3-tier degradation
/// (v6.0 Sheet 13 Form B: never clips left-pinned play/refresh controls).
const double mergedPickerFullMinWidth = 420;

/// See [mergedPickerFullMinWidth].
const double mergedPickerCompactMinWidth = 350;

/// Strips trailing codec parentheses (`线路1（H.265）` → `线路1`) so the
/// trigger pill stays compact while the expanded menu retains full metadata.
String _stripLineMeta(String label) {
  final idx = label.indexOf('（');
  if (idx > 0) return label.substring(0, idx).trim();
  final ascii = label.indexOf('(');
  if (ascii > 0) return label.substring(0, ascii).trim();
  return label.trim();
}

/// Shortens `线路1` → `线1` / `Line 1` → `L1` for the 350–419 px narrow tier.
String _compactLineName(String line) {
  final clean = _stripLineMeta(line);
  if (clean.startsWith('线路')) return '线${clean.substring(2)}';
  if (clean.startsWith('線路')) return '線${clean.substring(2)}';
  final english = RegExp(r'^Line\s+(\d+)$', caseSensitive: false).firstMatch(clean);
  if (english != null) return 'L${english.group(1)}';
  return clean;
}

/// Computes the 3-tier label for the unified quality·line pill:
/// - `≥420 px`: `原画 · 线路1`
/// - `350–419 px`: `原画·线1`
/// - `<350 px`: `原画`
/// Compact trigger-pill quality label: strips verbose gateway annotations
/// (`· 免登画质`) so narrow portrait bars (e.g. Douyu `蓝光8M · 免登画质`) stay crisp
/// while the opened menu/drawer still displays the full [platformQualityLabel].
String compactTriggerQualityLabel(LivePlayQuality quality) =>
    '${platformQualityName(quality.quality)}${quality.isPlaybackUnconfirmed ? '?' : ''}';

int _visualUnits(String text) {
  var units = 0;
  for (final rune in text.runes) {
    units += rune > 0x2E7F ? 2 : 1;
  }
  return units;
}

/// Builds the 3-tier unified quality·line trigger pill label with long-quality protection.
String mergedStreamPillLabel({required String quality, required String line, required double viewportWidth}) {
  final cleanLine = _stripLineMeta(line);
  // Long CJK quality names (e.g. Douyu `蓝光10M` = 7 units, `1080P 高清` = 10 units)
  // drop the line suffix below 420 px while concise labels (`原画`, `Source`) keep it.
  if (cleanLine.isEmpty ||
      viewportWidth < mergedPickerCompactMinWidth ||
      (viewportWidth < mergedPickerFullMinWidth && _visualUnits(quality) >= 7)) {
    return quality;
  }
  if (viewportWidth < mergedPickerFullMinWidth) return '$quality·${_compactLineName(cleanLine)}';
  return '$quality · $cleanLine';
}

/// Extracts short protocol/codec/host tags from [line] without exposing query
/// parameters or credentials.
List<String> streamLineTags(LivePlayLine? line, {String? detectedCodec}) {
  if (line == null) return const [];
  final tags = <String>[];
  final uri = Uri.tryParse(line.url);
  final path = uri?.path.toLowerCase() ?? '';
  if (path.endsWith('.flv')) {
    tags.add('FLV');
  } else if (path.endsWith('.m3u8')) {
    tags.add('HLS');
  } else if (path.endsWith('.mpd')) {
    tags.add('DASH');
  }
  final raw = line.lineId?.startsWith('raw|') ?? false;
  final codec = playbackCodecName(detectedCodec) ?? (raw ? null : playbackCodecName(line.codec));
  if (codec != null) tags.add(codec);
  if (raw) tags.add('RAW');
  return tags;
}

String? _lineDescription(PlaybackLineChoices lines, int index, {required bool isCurrent}) {
  final meta = lines.presentation?.lines;
  final line = meta != null && index < meta.length ? meta[index] : null;
  final tags = streamLineTags(line, detectedCodec: isCurrent ? lines.presentation?.detectedCodec : null);
  final host = index < lines.origins.length ? lines.origins[index] : '';
  final parts = <String>[...tags, if (host.isNotEmpty) host];
  return parts.isEmpty ? null : parts.join(' · ');
}

@immutable
sealed class _StreamChoice {
  const new();
}

@immutable
final class _QualityChoice extends _StreamChoice {
  const new(this.index);
  final int index;

  @override
  bool operator ==(Object other) => other is _QualityChoice && other.index == index;

  @override
  int get hashCode => Object.hash(_QualityChoice, index);
}

final class _LineChoice extends _StreamChoice {
  const new(this.index);
  final int index;
}

final class _ResetLineChoice extends _StreamChoice {
  const new();
}

final class _ResetQualityChoice extends _StreamChoice {
  const new();
}

/// The quality and line picker (v6.0 Sheet 13, RM-047/RM-048).
///
/// By default on ALL platforms, merges Quality + Line into ONE compact 8 px
/// pill (`原画 · 线路1 ▾`) with 3-tier width degradation (`≥420` → `350–419` →
/// `<350`) so left-pinned playback buttons are never clipped.
///
/// Tapping opens ONE unified Quality + Line chooser (`AppAnchoredMenu` inline;
/// Forced-Dark `RoomQualityLinePanel` in fullscreen with continuous line
/// switching). When the desktop-only setting
/// [Settings.livePlayDesktopSplitPickers] is enabled on wide desktop screens
/// (`≥1000 px`), renders two separate 8 px pills `[原画 ▾] [线路1 ▾]`.
class StreamPickers extends ConsumerWidget {
  /// Creates the pickers.
  const new({
    required this.controller,
    this.onVideo = false,
    this.preferAbove = false,
    this.fullscreen = false,
    this.compactLabel = false,
    this.availableWidth,
    this.onReopen,
    this.onMenu,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// White on the video stage; uses Dark Theater styling for popovers.
  final bool onVideo;

  /// Open anchored menus above the trigger when there is room.
  final bool preferAbove;

  /// When true inside a [RoomPanelScope], opens the Forced-Dark
  /// [RoomPanelKind.qualityLine] drawer for continuous line switching.
  final bool fullscreen;

  /// Shortens the merged pill label to quality only (e.g. Portrait-FS Plan A
  /// zero-scroll bar); tapping still opens the full Quality + Line chooser.
  final bool compactLabel;

  /// Optional bar width override for the 3-tier pill degradation.
  final double? availableWidth;

  /// Called before the user asks for another quality or line.
  final VoidCallback? onReopen;

  /// Told when a menu opens (true) and closes (false): the player keeps its
  /// controls up meanwhile.
  final ValueChanged<bool>? onMenu;

  static bool get _isDesktop {
    final p = defaultTargetPlatform;
    return p == TargetPlatform.windows || p == TargetPlatform.macOS || p == TargetPlatform.linux;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktopSplit = watchSetting(ref, Settings.livePlayDesktopSplitPickers);
    final windowWidth = MediaQuery.sizeOf(context).width;
    final viewportWidth = availableWidth ?? windowWidth;
    final split = desktopSplit && _isDesktop && windowWidth >= desktopSplitPickersMinWidth;

    return ListenableSelector<(RoomStage, int, int, bool, bool, String)>(
      listenable: controller,
      selector: () => (
        controller.stage,
        controller.qualities.length,
        controller.qualityIndex,
        controller.switching,
        controller.switchingLine,
        controller.qualities
            .map((quality) => '${quality.quality}${quality.isPlaybackUnconfirmed ? '?' : ''}')
            .join('|'),
      ),
      builder: (context, value, _) {
        final (stage, count, _, switchingQuality, switchingLine, _) = value;
        if (stage != RoomStage.playing || count == 0) return const SizedBox.shrink();
        final qualities = controller.qualities;
        final index = controller.qualityIndex.clamp(0, qualities.length - 1);
        final current = qualities[index];
        final roomKey = controller.room.identityKey;
        final switching = switchingQuality || switchingLine;
        return PlaybackLineBuilder(
          session: controller.session,
          telemetry: controller.telemetry,
          builder: (context, playback, lines) {
            final plan = controller.session.plan;
            if (split) {
              return _buildSplit(
                context,
                qualities: qualities,
                qualityIndex: index,
                current: current,
                playback: playback,
                lines: lines,
                plan: plan,
                roomKey: roomKey,
                switchingQuality: switchingQuality,
                switchingLine: switchingLine,
                switching: switching,
              );
            }
            return _MergedStreamButton(
              controller: controller,
              qualities: qualities,
              qualityIndex: index,
              current: current,
              playback: playback,
              lines: lines,
              plan: plan,
              roomKey: roomKey,
              switching: switching,
              onVideo: onVideo,
              preferAbove: preferAbove,
              fullscreen: fullscreen,
              compactLabel: compactLabel,
              viewportWidth: viewportWidth,
              onReopen: onReopen,
              onMenu: onMenu,
            );
          },
        );
      },
    );
  }

  Widget _buildSplit(
    BuildContext context, {
    required List<LivePlayQuality> qualities,
    required int qualityIndex,
    required LivePlayQuality current,
    required PlaybackState playback,
    required PlaybackLineChoices lines,
    required PlaybackPlan? plan,
    required String roomKey,
    required bool switchingQuality,
    required bool switchingLine,
    required bool switching,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: replayControlFocusFrame(
          context,
          StreamMenuButton(
            key: const ValueKey('live-play-quality'),
            entryKey: 'live-play-quality-item',
            tooltip: i18n('select_quality'),
            label: platformQualityLabel(current),
            entries: [
              for (final quality in qualities) platformQualityLabel(quality),
              if (!controller.isArchive) i18n('playback_reset_room_quality'),
            ],
            resetIndex: !controller.isArchive ? qualities.length : null,
            current: qualityIndex,
            busy: switchingQuality,
            enabled: !switching,
            onVideo: onVideo,
            preferAbove: preferAbove,
            onMenu: onMenu,
            onSelected: (selected) {
              if (controller.room.identityKey != roomKey) return;
              if (selected == qualities.length) {
                unawaited(controller.resetQualityPreference());
                return;
              }
              if (selected != qualityIndex) onReopen?.call();
              final at = controller.qualities.indexWhere(
                (quality) => quality.selectionId == qualities[selected].selectionId,
              );
              if (at >= 0) unawaited(controller.selectQuality(at));
            },
          ),
        ),
      ),
      if (playback.lineCount > 0)
        Flexible(
          child: replayControlFocusFrame(
            context,
            StreamMenuButton(
              key: const ValueKey('live-play-line'),
              entryKey: 'live-play-line-item',
              tooltip: i18n('select_play_line'),
              label: lines.name(playback.lineIndex),
              entries: [...lines.labels, if (!controller.isArchive) i18n('playback_reset_room_line')],
              descriptions: [
                for (var i = 0; i < lines.labels.length; i++)
                  _lineDescription(lines, i, isCurrent: i == playback.lineIndex) ?? '',
                if (!controller.isArchive) '',
              ],
              resetIndex: !controller.isArchive ? playback.lineCount : null,
              current: playback.lineIndex,
              busy: switchingLine,
              enabled: !switching,
              onVideo: onVideo,
              preferAbove: preferAbove,
              onMenu: onMenu,
              onSelected: (selected) {
                if (controller.room.identityKey != roomKey) return;
                if (selected == playback.lineCount) {
                  unawaited(controller.resetLinePreference());
                  return;
                }
                if (selected != playback.lineIndex) onReopen?.call();
                if (!identical(controller.session.plan, plan)) return;
                unawaited(controller.selectLine(selected));
              },
            ),
          ),
        ),
    ],
  );
}

class _MergedStreamButton extends StatefulWidget {
  const new({
    required this.controller,
    required this.qualities,
    required this.qualityIndex,
    required this.current,
    required this.playback,
    required this.lines,
    required this.plan,
    required this.roomKey,
    required this.switching,
    required this.onVideo,
    required this.preferAbove,
    required this.fullscreen,
    required this.compactLabel,
    required this.viewportWidth,
    this.onReopen,
    this.onMenu,
  });

  final LiveRoomController controller;
  final List<LivePlayQuality> qualities;
  final int qualityIndex;
  final LivePlayQuality current;
  final PlaybackState playback;
  final PlaybackLineChoices lines;
  final PlaybackPlan? plan;
  final String roomKey;
  final bool switching;
  final bool onVideo;
  final bool preferAbove;
  final bool fullscreen;
  final bool compactLabel;
  final double viewportWidth;
  final VoidCallback? onReopen;
  final ValueChanged<bool>? onMenu;

  @override
  State<_MergedStreamButton> createState() => _MergedStreamButtonState();
}

class _MergedStreamButtonState extends State<_MergedStreamButton> {
  final GlobalKey _outline = GlobalKey();
  bool _open = false;

  Future<void> _tap() async {
    if (_open || widget.switching) return;
    final panels = widget.fullscreen && MediaQuery.navigationModeOf(context) != NavigationMode.directional
        ? RoomPanelScope.maybeOf(context)
        : null;
    if (panels != null) {
      if (panels.value == RoomPanelKind.qualityLine) {
        panels.close();
      } else {
        panels.open(RoomPanelKind.qualityLine);
      }
      return;
    }
    final anchor = _outline.currentContext;
    if (anchor == null) return;
    setState(() => _open = true);
    widget.onMenu?.call(true);
    _StreamChoice? chosen;
    try {
      final menuTheme = widget.onVideo ? LiveTheme.forcedDarkOverlay(context) : Theme.of(context);
      final selectedColor = menuTheme.colorScheme.primary;
      final qualities = widget.qualities;
      final lines = widget.lines;
      final lineCount = widget.playback.lineCount;
      final entries = <AppMenuEntry<_StreamChoice>>[
        for (var i = 0; i < qualities.length; i++)
          AppMenuEntry<_StreamChoice>(
            key: ValueKey('live-play-quality-item-$i'),
            value: _QualityChoice(i),
            sectionTitle: i == 0 ? i18n('select_quality') : null,
            label: platformQualityLabel(qualities[i]),
          ),
        if (lineCount > 0)
          for (var i = 0; i < lines.labels.length; i++)
            AppMenuEntry<_StreamChoice>(
              key: ValueKey('live-play-line-item-$i'),
              value: _LineChoice(i),
              divider: i == 0,
              sectionTitle: i == 0 ? i18n('select_play_line') : null,
              label: lines.labels[i],
              description: _lineDescription(lines, i, isCurrent: i == widget.playback.lineIndex),
              trailing: i == widget.playback.lineIndex
                  ? Icon(AppIcons.selected, size: AppIconSizes.md, color: selectedColor)
                  : null,
            ),
        if (!widget.controller.isArchive) ...[
          if (lineCount > 0)
            AppMenuEntry<_StreamChoice>(
              key: const ValueKey('live-play-line-reset'),
              value: const _ResetLineChoice(),
              label: i18n('playback_reset_room_line'),
              reset: true,
            ),
          AppMenuEntry<_StreamChoice>(
            key: const ValueKey('live-play-quality-reset'),
            value: const _ResetQualityChoice(),
            label: i18n('playback_reset_room_quality'),
            icon: AppIcons.restoreDefault,
            reset: lineCount == 0,
          ),
        ],
      ];
      chosen = await AppAnchoredMenu.show<_StreamChoice>(
        anchor,
        entries: entries,
        selected: _QualityChoice(widget.qualityIndex),
        preferAbove: widget.preferAbove,
        onVideo: widget.onVideo,
        semanticLabel: i18n('quality_and_line'),
      );
    } finally {
      widget.onMenu?.call(false);
      if (mounted) setState(() => _open = false);
    }
    if (!mounted || chosen == null) return;
    if (widget.controller.room.identityKey != widget.roomKey) return;
    switch (chosen) {
      case _QualityChoice(:final index):
        if (index != widget.qualityIndex) widget.onReopen?.call();
        final at = widget.controller.qualities.indexWhere(
          (quality) => quality.selectionId == widget.qualities[index].selectionId,
        );
        if (at >= 0) unawaited(widget.controller.selectQuality(at));
      case _LineChoice(:final index):
        if (index != widget.playback.lineIndex) widget.onReopen?.call();
        if (!identical(widget.controller.session.plan, widget.plan)) return;
        unawaited(widget.controller.selectLine(index));
      case _ResetLineChoice():
        unawaited(widget.controller.resetLinePreference());
      case _ResetQualityChoice():
        unawaited(widget.controller.resetQualityPreference());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final qualityLabel = compactTriggerQualityLabel(widget.current);
    final lineLabel = !widget.compactLabel && widget.playback.lineCount > 1
        ? widget.lines.name(widget.playback.lineIndex)
        : '';
    final label = mergedStreamPillLabel(quality: qualityLabel, line: lineLabel, viewportWidth: widget.viewportWidth);
    final pillMaxWidth = widget.compactLabel ? 112.0 : (widget.viewportWidth < 460 ? 128.0 : 188.0);
    final active = !widget.switching;
    final ink = widget.onVideo
        ? (active ? OnVideoColors.foreground : OnVideoColors.disabled)
        : (active ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.38));
    final style = theme.textTheme.labelLarge?.emphasis.copyWith(
      color: ink,
      shadows: widget.onVideo ? OnVideoColors.shadows : null,
    );
    return replayControlFocusFrame(
      context,
      Tooltip(
        message: i18n('quality_and_line'),
        child: FocusRing(
          borderRadius: AppRadii.chip,
          child: InkWell(
            key: const ValueKey('live-play-quality'),
            borderRadius: AppRadii.chip,
            onTap: active ? () => unawaited(_tap()) : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: kMinInteractiveDimension,
                minWidth: kMinInteractiveDimension,
                maxWidth: pillMaxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Center(
                  child: SizedBox(
                    key: _outline,
                    height: 32,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: widget.onVideo ? OnVideoColors.surfaceChip : tokens.surface2,
                        border: Border.all(
                          color: _open && !widget.onVideo
                              ? scheme.primary
                              : (widget.onVideo ? OnVideoColors.borderSubtle : tokens.borderSubtle),
                        ),
                        borderRadius: AppRadii.chip,
                      ),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 10, end: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.switching) ...[
                              SizedBox.square(
                                key: const ValueKey('stream-menu-busy'),
                                dimension: 12,
                                child: CircularProgressIndicator(strokeWidth: 1.8, color: ink),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(label, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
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
      ),
    );
  }
}

/// Fullscreen Forced-Dark unified Quality & Line drawer (v6.0 Sheet 13 Forms
/// C & D): displays a 2-column quality pill grid, a divided line list with
/// protocol/codec/origin metadata, and a separated bottom reset section.
/// Switching lines updates live without forcibly dismissing the drawer so
/// users can test CDN lines continuously.
class RoomQualityLinePanel extends StatelessWidget {
  /// Creates the drawer panel.
  const new({required this.controller, required this.onClose, this.dragToClose = false, super.key});

  /// The room.
  final LiveRoomController controller;

  /// Closes the drawer.
  final VoidCallback onClose;

  /// Pull down header to close (Portrait-FS).
  final bool dragToClose;

  @override
  Widget build(BuildContext context) => RoomSidePanel(
    key: const ValueKey('room-quality-line-panel'),
    title: i18n('quality_and_line'),
    onClose: onClose,
    dragToClose: dragToClose,
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final qualities = controller.qualities;
        if (qualities.isEmpty) {
          return Center(
            child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Text(i18n('toolbox_quality_failed'))),
          );
        }
        final qualityIndex = controller.qualityIndex.clamp(0, qualities.length - 1);
        final switching = controller.switching || controller.switchingLine;
        final roomKey = controller.room.identityKey;
        return PlaybackLineBuilder(
          session: controller.session,
          telemetry: controller.telemetry,
          builder: (context, playback, lines) {
            final plan = controller.session.plan;
            final theme = Theme.of(context);
            final scheme = theme.colorScheme;
            final tokens = LiveColorTokens.of(context);
            return ListView(
              key: const ValueKey('quality-line-drawer-list'),
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              children: [
                PanelGroupTitle(i18n('select_quality')),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final tileWidth = (box.maxWidth - AppSpacing.xs) / 2;
                      return Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (var i = 0; i < qualities.length; i++)
                            SizedBox(
                              width: tileWidth,
                              child: _QualityChipTile(
                                key: ValueKey('live-play-quality-item-$i'),
                                label: platformQualityLabel(qualities[i]),
                                selected: i == qualityIndex,
                                enabled: !switching,
                                onTap: () {
                                  if (controller.room.identityKey != roomKey) return;
                                  final at = controller.qualities.indexWhere(
                                    (q) => q.selectionId == qualities[i].selectionId,
                                  );
                                  if (at >= 0) unawaited(controller.selectQuality(at));
                                },
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (playback.lineCount > 0) ...[
                  PanelGroupTitle(i18n('select_play_line')),
                  PanelCard(
                    children: [
                      for (var i = 0; i < lines.labels.length; i++)
                        _LineOptionTile(
                          key: ValueKey('live-play-line-item-$i'),
                          label: lines.labels[i],
                          tags: streamLineTags(
                            lines.presentation != null && i < lines.presentation!.lines.length
                                ? lines.presentation!.lines[i]
                                : null,
                            detectedCodec: i == playback.lineIndex ? lines.presentation?.detectedCodec : null,
                          ),
                          host: i < lines.origins.length ? lines.origins[i] : '',
                          selected: i == playback.lineIndex,
                          enabled: !switching,
                          onTap: () {
                            if (controller.room.identityKey != roomKey) return;
                            if (!identical(controller.session.plan, plan)) return;
                            // Continuous line switching: stay open so users can compare lines smoothly.
                            unawaited(controller.selectLine(i));
                          },
                        ),
                    ],
                  ),
                ],
                if (!controller.isArchive) ...[
                  const SizedBox(height: AppSpacing.md),
                  Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                  const SizedBox(height: AppSpacing.xs),
                  if (playback.lineCount > 0)
                    _ResetActionTile(
                      key: const ValueKey('live-play-line-reset'),
                      label: i18n('playback_reset_room_line'),
                      enabled: !switching,
                      onTap: () => unawaited(controller.resetLinePreference()),
                    ),
                  _ResetActionTile(
                    key: const ValueKey('live-play-quality-reset'),
                    label: i18n('playback_reset_room_quality'),
                    enabled: !switching,
                    onTap: () => unawaited(controller.resetQualityPreference()),
                  ),
                  if (controller.switching || controller.switchingLine)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
                      child: LinearProgressIndicator(minHeight: 2, color: scheme.primary),
                    ),
                ],
              ],
            );
          },
        );
      },
    ),
  );
}

class _QualityChipTile extends StatelessWidget {
  const new({required this.label, required this.selected, required this.enabled, required this.onTap, super.key});

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final selectedInk = theme.brightness == Brightness.dark
        ? Color.lerp(scheme.primary, tokens.ink, 0.36)!
        : scheme.primary;
    return Material(
      color: selected ? tokens.brandSoft : tokens.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.chip,
        side: BorderSide(color: selected ? scheme.primary : tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 42),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (selected ? theme.textTheme.bodyMedium?.emphasis : theme.textTheme.bodyMedium?.regular)
                        ?.copyWith(color: selected ? selectedInk : scheme.onSurface),
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: AppSpacing.xxs),
                  Icon(AppIcons.selected, size: AppIconSizes.sm, color: selectedInk),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LineOptionTile extends StatelessWidget {
  const new({
    required this.label,
    required this.tags,
    required this.host,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final List<String> tags;
  final String host;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    return InkWell(
      onTap: enabled ? onTap : null,
      child: ColoredBox(
        color: selected ? tokens.brandSoft : scheme.surface.withValues(alpha: 0),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (selected ? theme.textTheme.bodyMedium?.emphasis : theme.textTheme.bodyMedium?.regular)
                          ?.copyWith(color: selected ? scheme.primary : scheme.onSurface),
                    ),
                    if (tags.isNotEmpty || host.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Wrap(
                        spacing: AppSpacing.xxs,
                        runSpacing: AppSpacing.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final tag in tags)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: tokens.surface2,
                                borderRadius: AppRadii.xs,
                                border: Border.all(color: tokens.borderSubtle),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                child: Text(
                                  tag,
                                  style: theme.textTheme.labelSmall?.emphasis.copyWith(color: tokens.inkSecondary),
                                ),
                              ),
                            ),
                          if (host.isNotEmpty)
                            Text(
                              host,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: AppSpacing.sm),
                Icon(AppIcons.selected, size: AppIconSizes.md, color: scheme.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ResetActionTile extends StatelessWidget {
  const new({required this.label, required this.enabled, required this.onTap, super.key});

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        child: Row(
          children: [
            Icon(AppIcons.restoreDefault, size: AppIconSizes.md, color: tokens.inkSecondary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(label, style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.inkSecondary)),
            ),
          ],
        ),
      ),
    );
  }
}
