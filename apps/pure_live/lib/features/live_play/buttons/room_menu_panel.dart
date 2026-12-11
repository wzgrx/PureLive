import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/buttons/room_menu_button.dart';
import 'package:pure_live/features/live_play/dialogs/player_dialogs.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/record/record_look.dart';
import 'package:pure_live/shared/record/record_state.dart';

export 'package:pure_live/features/live_play/buttons/stream_menu.dart' show RoomQualityLinePanel;

/// The smallest height of a row of [RoomMenuPanel].
const double roomMenuRowHeight = kMinInteractiveDimension;

/// The gap between the groups of [RoomMenuPanel].
const double roomMenuGroupGap = 8;

/// The unified 4-group room menu panel ([RoomPanelKind.menu], PureLive v6.0
/// Sheet 05 & 16, RM-041..RM-046):
/// - 4 cleanly titled groups (`画面与播放`, `互动与记录`, `投屏与外链`, `本地互动`)
///   inside hairline-divided [PanelCard]s
/// - Inline segmented selectors for `画面比例` and `画面方向` (ending nested
///   popups over drawers!)
/// - Concentric [RecordGlyph] icon for recording, distinct `play_circle` vs
///   `external_link` icons, non-truncating capture subtitle, and consistent
///   `>` disclosure chevrons.
class RoomMenuPanel extends ConsumerWidget {
  /// Creates the panel.
  const new({
    required this.controller,
    required this.onClose,
    this.onBars = const {},
    this.dragToClose = false,
    this.recordInMenu = false,
    this.audioOnlyInMenu = false,
    this.refreshInMenu = false,
    this.danmakuSettingsInMenu = false,
    this.pipInMenu = false,
    this.onPip,
    this.orientation,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// Closes the panel.
  final VoidCallback onClose;

  /// What the bars around the menu button already show ([menuEntriesOnBars]).
  final Set<RoomMenuEntry> onBars;

  /// A downward drag on the header closes it (portrait fullscreen).
  final bool dragToClose;

  /// Moved compact portrait recording action.
  final bool recordInMenu;

  /// Expose Audio-Only when omitted from the active fullscreen top bar.
  final bool audioOnlyInMenu;

  /// Expose Refresh when omitted from the active fullscreen bottom bar.
  final bool refreshInMenu;

  /// Expose 3-Tab Danmaku Settings when omitted from the Portrait-FS bottom bar.
  final bool danmakuSettingsInMenu;

  /// Expose PiP / Mini-window when omitted from the mobile Landscape-FS top bar.
  final bool pipInMenu;

  /// Enters PiP / Mini-window using the live room page context.
  final VoidCallback? onPip;

  /// Per-room orientation choice (rendered inline inside Group 0).
  final RoomOrientationChoice? orientation;

  Future<void> _choose(BuildContext row, WidgetRef ref, RoomMenuEntry entry) async {
    if (roomMenuOpensPanel(entry)) {
      await RoomMenuButton.run(row, ref, controller, entry);
      return;
    }
    if (entry == RoomMenuEntry.orientation) {
      final choice = orientation;
      if (choice == null) return;
      final before = choice.value;
      await showRoomOrientationMenu(row, choice, onVideo: Theme.of(row).brightness == Brightness.dark);
      if (choice.value != before) onClose();
      return;
    }
    if (entry == RoomMenuEntry.videoFit) {
      final settings = ref.read(storeProvider).settings;
      final before = (videoFitIndexOf(settings), settings.get(Settings.videoMirror));
      await showVideoFitMenu(row, settings);
      if ((videoFitIndexOf(settings), settings.get(Settings.videoMirror)) != before) onClose();
      return;
    }
    onClose();
    await RoomMenuButton.run(row, ref, controller, entry, onPip: onPip);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fitIndex = watchSetting(ref, Settings.videoFitIndex);
    watchSetting(ref, Settings.videoMirror);
    watchSetting(ref, Settings.localInteractionEnabled);
    final settings = ref.read(storeProvider).settings;
    final recording = ref.watch(recordingProvider);
    final canRecord = recording?.available ?? false;
    final recordTask = recording == null || !canRecord ? null : recording.taskFor(controller.room);
    final recordState = recordGlyphState(recordCardState(recordTask));
    return RoomSidePanel(
      key: const ValueKey('room-menu-panel'),
      title: i18n('menu'),
      onClose: onClose,
      dragToClose: dragToClose,
      child: ListenableBuilder(
        listenable: Listenable.merge([controller, ?orientation]),
        builder: (context, _) {
          final groups = roomMenuItems(
            controller,
            settings,
            onBars: onBars,
            record: recordInMenu && canRecord,
            audioOnly: audioOnlyInMenu,
            refresh: refreshInMenu,
            danmakuSettings: danmakuSettingsInMenu,
            pip: pipInMenu,
            orientation: orientation,
          );
          return SingleChildScrollView(
            key: const ValueKey('room-menu-list'),
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, group) in groups.indexed) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      index == 0 ? AppSpacing.xxs : AppSpacing.sm,
                      AppSpacing.md,
                      AppSpacing.xxs,
                    ),
                    child: Text(
                      roomMenuGroupTitle(roomMenuGroupOf(group.first.entry)),
                      style: Theme.of(context).textTheme.labelMedium?.emphasis
                          .copyWith(color: LiveColorTokens.of(context).inkSecondary),
                    ),
                  ),
                  PanelCard(
                    key: ValueKey('room-menu-group-$index'),
                    children: [
                      for (final (row, item) in group.indexed)
                        _buildEntry(
                          context,
                          ref,
                          item: item,
                          fitIndex: fitIndex,
                          recordState: recordState,
                          isFirst: row == 0,
                          isLast: row == group.length - 1,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildEntry(
    BuildContext context,
    WidgetRef ref, {
    required RoomMenuItem item,
    required int fitIndex,
    required RecordGlyphState recordState,
    required bool isFirst,
    required bool isLast,
  }) {
    final radius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(12) : Radius.zero,
      bottom: isLast ? const Radius.circular(12) : Radius.zero,
    );
    if (item.entry == RoomMenuEntry.videoFit) {
      return _InlineVideoFitRow(
        fitIndex: fitIndex,
        onSelect: (index) => unawaited(ref.read(storeProvider).settings.set(Settings.videoFitIndex, index)),
        onMore: (rowContext) => unawaited(_choose(rowContext, ref, item.entry)),
      );
    }
    if (item.entry == RoomMenuEntry.orientation && orientation != null) {
      return _InlineOrientationRow(
        choice: orientation!,
        onMore: (rowContext) => unawaited(_choose(rowContext, ref, item.entry)),
      );
    }
    return Builder(
      builder: (rowContext) => RoomMenuRow(
        item: item,
        leading: switch (item.entry) {
          RoomMenuEntry.record => RecordGlyph(state: recordState, size: 22),
          RoomMenuEntry.audioOnly when controller.audioOnly => Icon(
            item.icon,
            size: AppIconSizes.md,
            color: Theme.of(context).colorScheme.primary,
          ),
          _ => null,
        },
        borderRadius: radius,
        onTap: () => unawaited(_choose(rowContext, ref, item.entry)),
      ),
    );
  }
}

/// Inline segmented `画面比例` row directly inside Group 0 of [RoomMenuPanel]
/// (RM-044 / Sheet 16: ends nested popup-over-drawer stacking!).
class _InlineVideoFitRow extends StatelessWidget {
  const new({required this.fitIndex, required this.onSelect, required this.onMore});

  final int fitIndex;
  final ValueChanged<int> onSelect;
  final ValueChanged<BuildContext> onMore;

  // The 3 high-frequency fits shown directly inline: 默认(0), 铺满(1), 拉伸(2).
  static const List<int> _quickFits = [0, 1, 2];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    return Padding(
      key: const ValueKey('room-menu-videoFit'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
      child: Row(
        children: [
          Icon(AppIcons.aspectRatio, size: AppIconSizes.md, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: InkWell(
              key: const ValueKey('room-menu-videofit-more'),
              borderRadius: AppRadii.sm,
              onTap: () => onMore(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  i18n('settings_video_fit'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.emphasis.copyWith(color: scheme.onSurface),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          DecoratedBox(
            decoration: BoxDecoration(
              color: tokens.surface2,
              borderRadius: AppRadii.sm,
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final idx in _quickFits)
                    _MiniSegmentButton(
                      key: ValueKey('room-menu-videofit-$idx'),
                      label: _shortFitLabel(idx),
                      selected: fitIndex == idx,
                      onTap: () => onSelect(idx),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _shortFitLabel(int index) {
    final full = videoFitName(index);
    return switch (index) {
      0 when i18nChinese => '默认',
      1 when i18nChinese => '铺满',
      2 when i18nChinese => '拉伸',
      _ => full,
    };
  }
}

/// Inline segmented `画面方向` row directly inside Group 0 of [RoomMenuPanel]
/// (RM-044 / Sheet 16: zero nested popups!).
class _InlineOrientationRow extends StatelessWidget {
  const new({required this.choice, required this.onMore});

  final RoomOrientationChoice choice;
  final ValueChanged<BuildContext> onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final current = choice.value;
    final icon = switch (current) {
      RoomOrientation.automatic => AppIcons.orientationAuto,
      RoomOrientation.portrait => AppIcons.orientationPortrait,
      RoomOrientation.landscape => AppIcons.orientationLandscape,
    };
    return Padding(
      key: const ValueKey('room-menu-orientation'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
      child: Row(
        children: [
          Icon(icon, size: AppIconSizes.md, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: InkWell(
              key: const ValueKey('room-menu-orientation-more'),
              borderRadius: AppRadii.sm,
              onTap: () => onMore(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  i18n('portrait_room_override'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.emphasis.copyWith(color: scheme.onSurface),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          DecoratedBox(
            decoration: BoxDecoration(
              color: tokens.surface2,
              borderRadius: AppRadii.sm,
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in const [
                    RoomOrientation.automatic,
                    RoomOrientation.landscape,
                    RoomOrientation.portrait,
                  ])
                    _MiniSegmentButton(
                      key: ValueKey('room-menu-orientation-${option.name}'),
                      label: _shortOrientationLabel(option),
                      selected: current == option,
                      onTap: () => unawaited(choice.choose(option, remember: choice.remember)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _shortOrientationLabel(RoomOrientation option) {
    if (!i18nChinese) return roomOrientationName(option);
    return switch (option) {
      RoomOrientation.automatic => '自动',
      RoomOrientation.landscape => '横屏',
      RoomOrientation.portrait => '竖屏',
    };
  }
}

class _MiniSegmentButton extends StatelessWidget {
  const new({required this.label, required this.selected, required this.onTap, super.key});

  final String label;
  final bool selected;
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
      color: selected ? tokens.brandSoft : scheme.surface.withValues(alpha: 0),
      borderRadius: AppRadii.xs,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(
            label,
            maxLines: 1,
            style: (selected ? theme.textTheme.labelMedium?.emphasis : theme.textTheme.labelMedium?.regular)?.copyWith(
              color: selected ? selectedInk : tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// One row of [RoomMenuPanel] (key `room-menu-<entry>`).
class RoomMenuRow extends StatelessWidget {
  /// Creates the row.
  const new({required this.item, required this.onTap, this.leading, this.borderRadius, super.key});

  /// What the row shows.
  final RoomMenuItem item;

  /// Optional custom leading widget (e.g. concentric [RecordGlyph]).
  final Widget? leading;

  /// The corners of the ink (the card's at the first and last rows).
  final BorderRadius? borderRadius;

  /// Chooses it.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final off = scheme.onSurface.withValues(alpha: 0.38);
    final enabled = item.enabled;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: enabled,
        child: InkWell(
          key: ValueKey('room-menu-${item.entry.name}'),
          onTap: enabled ? onTap : null,
          borderRadius: borderRadius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: roomMenuRowHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
              child: Row(
                children: [
                  leading ?? Icon(item.icon, size: AppIconSizes.md, color: enabled ? scheme.onSurfaceVariant : off),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          style: theme.textTheme.bodyMedium?.emphasis.copyWith(color: enabled ? scheme.onSurface : off),
                        ),
                        if (item.description case final description?) ...[
                          const SizedBox(height: 2),
                          Text(
                            description,
                            style: theme.textTheme.bodySmall?.regular.copyWith(
                              color: enabled ? tokens.inkSecondary : off,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (roomMenuShowsChevron(item.entry)) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Icon(AppIcons.forward, size: 18, color: enabled ? tokens.inkMuted : off),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
