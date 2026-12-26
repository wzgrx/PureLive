import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_proxy/live_proxy.dart';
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
import 'package:pure_live/shared/pillars/pillar_preferences.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/record/record_look.dart';
import 'package:pure_live/shared/record/record_state.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

export 'package:pure_live/features/live_play/buttons/stream_menu.dart' show RoomQualityLinePanel;

/// Opens [RoomMenuPanel] inside PureLive's half-screen clear-scrim
/// [showLiveFluidSheet] (`58% <= 60%`, `alpha = 0` backdrop) with single-shell
/// [LiveSubTrayShell] sub-page navigation so upper live video stays unobstructed.
Future<void> showRoomMenuFluidSheet(
  BuildContext context, {
  required LiveRoomController controller,
  Set<RoomMenuEntry> onBars = const {},
  bool recordInMenu = false,
  bool audioOnlyInMenu = false,
  bool refreshInMenu = false,
  bool danmakuSettingsInMenu = false,
  bool pipInMenu = false,
  VoidCallback? onPip,
  RoomOrientationChoice? orientation,
}) => showLiveFluidSheet<void>(
  context,
  title: i18n('menu'),
  scrollableBody: false,
  forcedDark: Theme.of(context).brightness == Brightness.dark,
  body: (sheetContext) => _RoomMenuBody(
    controller: controller,
    onClose: () => Navigator.of(sheetContext).maybePop(),
    onBars: onBars,
    recordInMenu: recordInMenu,
    audioOnlyInMenu: audioOnlyInMenu,
    refreshInMenu: refreshInMenu,
    danmakuSettingsInMenu: danmakuSettingsInMenu,
    pipInMenu: pipInMenu,
    onPip: onPip,
    orientation: orientation,
  ),
);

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

  @override
  Widget build(BuildContext context, WidgetRef ref) => RoomSidePanel(
    key: const ValueKey('room-menu-panel'),
    title: i18n('menu'),
    onClose: onClose,
    dragToClose: dragToClose,
    child: LiveSubTrayShell(
      key: const ValueKey('room-menu-sub-tray'),
      showRootHeader: false,
      initialPage: LiveTrayPage(
        title: i18n('menu'),
        scrollableBody: false,
        builder: (trayContext) => _RoomMenuBody(
          controller: controller,
          onClose: onClose,
          onBars: onBars,
          recordInMenu: recordInMenu,
          audioOnlyInMenu: audioOnlyInMenu,
          refreshInMenu: refreshInMenu,
          danmakuSettingsInMenu: danmakuSettingsInMenu,
          pipInMenu: pipInMenu,
          onPip: onPip,
          orientation: orientation,
        ),
      ),
    ),
  );
}

class _RoomMenuBody extends ConsumerWidget {
  const new({
    required this.controller,
    required this.onClose,
    this.onBars = const {},
    this.recordInMenu = false,
    this.audioOnlyInMenu = false,
    this.refreshInMenu = false,
    this.danmakuSettingsInMenu = false,
    this.pipInMenu = false,
    this.onPip,
    this.orientation,
  });

  final LiveRoomController controller;
  final VoidCallback onClose;
  final Set<RoomMenuEntry> onBars;
  final bool recordInMenu;
  final bool audioOnlyInMenu;
  final bool refreshInMenu;
  final bool danmakuSettingsInMenu;
  final bool pipInMenu;
  final VoidCallback? onPip;
  final RoomOrientationChoice? orientation;

  Future<void> _choose(BuildContext row, WidgetRef ref, RoomMenuEntry entry) async {
    if (roomMenuOpensPanel(entry)) {
      await RoomMenuButton.run(row, ref, controller, entry);
      return;
    }
    if (entry == RoomMenuEntry.orientation) {
      final choice = orientation;
      if (choice == null) return;
      final tray = LiveTrayController.maybeOf(row);
      if (tray != null) {
        tray.pushPage(
          LiveTrayPage(
            title: i18n('portrait_room_override'),
            scrollableBody: false,
            builder: (_) => _OrientationSubTrayPage(choice: choice),
          ),
        );
        return;
      }
      final before = choice.value;
      await showRoomOrientationMenu(row, choice, onVideo: Theme.of(row).brightness == Brightness.dark);
      if (choice.value != before) onClose();
      return;
    }
    if (entry == RoomMenuEntry.videoFit) {
      final settings = ref.read(storeProvider).settings;
      final tray = LiveTrayController.maybeOf(row);
      if (tray != null) {
        tray.pushPage(
          LiveTrayPage(
            title: i18n('settings_video_fit'),
            scrollableBody: false,
            builder: (_) => _VideoFitSubTrayPage(settings: settings, onApplied: onClose),
          ),
        );
        return;
      }
      final before = (videoFitIndexOf(settings), settings.get(Settings.videoMirror));
      await showVideoFitMenu(row, settings);
      if ((videoFitIndexOf(settings), settings.get(Settings.videoMirror)) != before) onClose();
      return;
    }
    onClose();
    await RoomMenuButton.run(row, ref, controller, entry, onPip: onPip);
  }

  void _openQuickSlotEditor(BuildContext context, WidgetRef ref) {
    final settings = ref.read(storeProvider).settings;
    final zh = i18nChinese;
    final page = LiveTrayPage(
      title: zh ? '快捷槽排序' : 'Quick Slots',
      subtitle: zh ? '4–5 个直播间高频快捷工具' : '4–5 customizable live room quick tools',
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Consumer(
          builder: (ctx, sheetRef, _) => LiveQuickSlotEditor(
            state: watchQuickSlotState(sheetRef),
            chinese: zh,
            onChanged: (next) => unawaited(saveQuickSlotState(settings, next)),
          ),
        ),
      ),
    );
    if (!LiveTrayController.pushOrFalse(context, page)) {
      unawaited(showLiveFluidTray<void>(context, initialPage: page));
    }
  }

  void _runQuickSlot(BuildContext context, WidgetRef ref, LiveQuickSlotId id) {
    final entry = switch (id) {
      LiveQuickSlotId.pip => RoomMenuEntry.pip,
      LiveQuickSlotId.record => RoomMenuEntry.record,
      LiveQuickSlotId.translate => RoomMenuEntry.liveTranslation,
      LiveQuickSlotId.capture => RoomMenuEntry.captureFrame,
      LiveQuickSlotId.audioOnly => RoomMenuEntry.audioOnly,
      LiveQuickSlotId.sleepTimer => RoomMenuEntry.timer,
      LiveQuickSlotId.cast => RoomMenuEntry.cast,
    };
    unawaited(_choose(context, ref, entry));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fitIndex = watchSetting(ref, Settings.videoFitIndex);
    watchSetting(ref, Settings.videoMirror);
    watchSetting(ref, Settings.localInteractionEnabled);
    final quickSlots = watchQuickSlotState(ref);
    final settings = ref.read(storeProvider).settings;
    final recording = ref.watch(recordingProvider);
    final canRecord = recording?.available ?? false;
    final recordTask = recording == null || !canRecord ? null : recording.taskFor(controller.room);
    final recordState = recordGlyphState(recordCardState(recordTask));
    final translationHost = ref.watch(translationHostProvider);
    final proxyHost = ref.watch(proxySubscriptionHostProvider);
    final activeQuickSlots = <LiveQuickSlotId>{
      if (controller.audioOnly) LiveQuickSlotId.audioOnly,
      if (recordState == RecordGlyphState.recording) LiveQuickSlotId.record,
      if (translationHost.preferences.enabled) LiveQuickSlotId.translate,
    };
    return ListenableBuilder(
      listenable: Listenable.merge([controller, ?orientation, translationHost, proxyHost]),
      builder: (context, _) {
        final groups = roomMenuItems(
          controller,
          settings,
          onBars: onBars,
          record: recordInMenu && canRecord,
          audioOnly: audioOnlyInMenu,
          refresh: refreshInMenu,
          danmakuSettings: danmakuSettingsInMenu,
          liveTranslation: false,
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
                        .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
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
              if (proxyHost.routingMode != ProxyRoutingMode.manual)
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
                  child: _RoomProxyNodeCard(site: controller.site.id, host: proxyHost),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
                child: LiveQuickSlotBar(
                  key: const ValueKey('room-menu-quick-slots'),
                  state: quickSlots,
                  activeSlots: activeQuickSlots,
                  chinese: i18nChinese,
                  onSlotTap: (id) => _runQuickSlot(context, ref, id),
                  onCustomize: () => _openQuickSlotEditor(context, ref),
                ),
              ),
            ],
          ),
        );
      },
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

class _OrientationSubTrayPage extends StatelessWidget {
  const new({required this.choice});

  final RoomOrientationChoice choice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    return ListenableBuilder(
      listenable: choice,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          for (var i = 0; i < RoomOrientation.values.length; i++) ...[
            ListTile(
              key: ValueKey('room-orientation-$i'),
              shape: const RoundedRectangleBorder(borderRadius: AppRadii.sm),
              title: Text(roomOrientationName(RoomOrientation.values[i])),
              subtitle: Text(
                roomOrientationDescription(RoomOrientation.values[i]),
                style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
              ),
              trailing: choice.value == RoomOrientation.values[i]
                  ? Icon(AppIcons.selected, color: scheme.primary)
                  : null,
              onTap: () => unawaited(choice.choose(RoomOrientation.values[i], remember: choice.remember)),
            ),
          ],
          const Divider(height: 16),
          SwitchListTile(
            key: const ValueKey('room-orientation-remember'),
            title: Text(i18n('portrait_remember_room_menu')),
            value: choice.remember,
            onChanged: (value) => unawaited(choice.setRemember(remember: value)),
          ),
        ],
      ),
    );
  }
}

class _VideoFitSubTrayPage extends ConsumerWidget {
  const new({required this.settings, required this.onApplied});

  final SettingsStore settings;
  final VoidCallback onApplied;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = watchSetting(ref, Settings.videoFitIndex);
    final mirrored = watchSetting(ref, Settings.videoMirror);
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      children: [
        for (var i = 0; i < videoFits.length; i++)
          ListTile(
            key: ValueKey('video-fit-$i'),
            dense: true,
            visualDensity: VisualDensity.compact,
            shape: const RoundedRectangleBorder(borderRadius: AppRadii.sm),
            title: Text(videoFitName(i)),
            trailing: current == i ? Icon(AppIcons.selected, color: scheme.primary) : null,
            onTap: () {
              unawaited(settings.set(Settings.videoFitIndex, i));
              onApplied();
            },
          ),
        const Divider(height: 8),
        SwitchListTile(
          key: ValueKey('video-fit-${videoFits.length}'),
          dense: true,
          visualDensity: VisualDensity.compact,
          title: Text(i18n('video_mirror')),
          value: mirrored,
          onChanged: (value) {
            unawaited(settings.set(Settings.videoMirror, value));
            onApplied();
          },
        ),
      ],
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
          LiveSlidingSegmentBar<int>(
            compact: true,
            variableWidth: true,
            trackPadding: 2,
            selected: _quickFits.contains(fitIndex) ? fitIndex : _quickFits.first,
            onChanged: onSelect,
            options: [
              for (final idx in _quickFits)
                LiveSegmentOption<int>(
                  key: ValueKey('room-menu-videofit-$idx'),
                  value: idx,
                  label: _shortFitLabel(idx),
                ),
            ],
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
          LiveSlidingSegmentBar<RoomOrientation>(
            compact: true,
            variableWidth: true,
            trackPadding: 2,
            selected: current,
            onChanged: (option) => unawaited(choice.choose(option, remember: choice.remember)),
            options: [
              for (final option in const [
                RoomOrientation.automatic,
                RoomOrientation.landscape,
                RoomOrientation.portrait,
              ])
                LiveSegmentOption<RoomOrientation>(
                  key: ValueKey('room-menu-orientation-${option.name}'),
                  value: option,
                  label: _shortOrientationLabel(option),
                ),
            ],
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

class _RoomProxyNodeCard extends StatelessWidget {
  const new({required this.site, required this.host});

  final String site;
  final ProxySubscriptionHost host;

  @override
  Widget build(BuildContext context) {
    final active = host.activeNodeFor(site);
    final probe = active == null ? null : host.probeResultFor(active.id, site: site);
    final subtitle = active == null
        ? (SiteRoutingDefaults.requiresProxyByDefault(site) ? '自动选优就绪（点此测速切换）' : '当前平台默认直连')
        : '${active.name}${probe?.ttfbMs != null ? ' · ${probe!.ttfbMs} ms' : ''}';
    return PanelCard(
      key: const ValueKey('room-menu-proxy-node'),
      children: [
        ListTile(
          dense: true,
          leading: const Icon(AppIcons.settingsAppProxy, size: AppIconSizes.md),
          title: const Text('代理节点线路'),
          subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: const Icon(AppIcons.forward, size: 18),
          onTap: () {
            final tray = LiveTrayController.maybeOf(context);
            if (tray == null) return;
            tray.pushPage(
              LiveTrayPage(
                title: '代理节点 · ${site.toUpperCase()}',
                scrollableBody: false,
                builder: (_) => _RoomProxySubTrayPage(site: site, host: host),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _RoomProxySubTrayPage extends StatelessWidget {
  const new({required this.site, required this.host});

  final String site;
  final ProxySubscriptionHost host;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: host,
    builder: (context, _) {
      final active = host.activeNodeFor(site);
      final nodes = host.nodes;
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FilledButton.tonalIcon(
            key: const ValueKey('room-proxy-reselect-btn'),
            onPressed: host.busy ? null : () => unawaited(host.selectBestForSite(site, forceReprobe: true)),
            icon: const Icon(AppIcons.localInteraction, size: 18),
            label: const Text('自动测速并切最快节点'),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final node in nodes.take(20))
            ListTile(
              dense: true,
              title: Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${node.protocolBadge} · ${node.regionCode}'),
              trailing: active?.id == node.id
                  ? Icon(AppIcons.selected, color: Theme.of(context).colorScheme.primary)
                  : null,
              onTap: () => unawaited(
                host
                    .setSiteRule(SiteProxyRule(site: site, mode: SiteRouteMode.pinnedNode, pinnedNodeId: node.id))
                    .then((_) => host.selectBestForSite(site)),
              ),
            ),
        ],
      );
    },
  );
}
