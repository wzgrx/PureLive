import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/display_mode.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/danmaku/block_manager.dart';
import 'package:pure_live/shared/danmaku/chat_list_settings.dart';
import 'package:pure_live/shared/danmaku/connection_settings.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/danmaku_templates.dart';
import 'package:pure_live/shared/danmaku/pip_danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/setting_rows.dart';

/// 3.x's names of the font weights (`AppConsts.fontWeightLabels`).
const Map<int, String> danmakuFontWeightNames = {
  100: 'font_weight_thin',
  200: 'font_weight_extra_light',
  300: 'font_weight_light',
  400: 'font_weight_normal',
  500: 'font_weight_medium',
  600: 'font_weight_semi_bold',
  700: 'font_weight_bold',
  800: 'font_weight_extra_bold',
  900: 'font_weight_black',
};

/// The text key of what a template does (the line under the templates, U.2f
/// D2: it follows the chosen one); [preset] null is a look of the user's
/// own.
String danmakuTemplateDescription(String? preset) => switch (preset) {
  'danmaku_template_best' => 'danmaku_template_best_desc',
  'danmaku_template_comfort' => 'danmaku_template_comfort_desc',
  'danmaku_template_dense' => 'danmaku_template_dense_desc',
  'reset' => 'danmaku_template_reset_desc',
  _ => 'danmaku_template_custom_desc',
};

/// Unified danmaku settings component (RM-073..RM-087, Sheet 17):
/// - In live room and MultiView drawers (`tabbed: true`, or by default when
///   [hint] is null and [extra] is empty), renders the **3-Tab Danmaku &
///   Filter Drawer** (`外观` | `屏蔽管理` | `更多`) with compact live preview,
///   1-row preset strip, Basic 6 above the fold, unified Starred/Shield card,
///   collapsible Advanced accordions, and context gates
///   ([showChatListSettings], [showPipSettings], [platform]).
/// - When embedded in Wave 3 Settings / TV pages that pass [hint] or [extra]
///   (`tabbed: false`), preserves the flat single-list presentation.
class DanmakuSettingsContent extends ConsumerWidget {
  /// Creates the settings.
  const new({
    this.extra = const [],
    this.hint,
    this.tabbed,
    this.showChatListSettings = true,
    this.showPipSettings = true,
    this.addKeyword,
    this.blockedCount,
    this.platform,
    this.initialTab = 0,
    super.key,
  });

  /// Groups after the danmaku's own in flat mode (a [PanelGroupTitle] and a
  /// [PanelCard]).
  final List<Widget> extra;

  /// A note right of the first group's title where no panel header carries
  /// it ("改动立即生效" in flat Settings/TV pages, U.2e c8).
  final String? hint;

  /// Explicitly selects the 3-Tab drawer layout; defaults to true when [hint]
  /// is null and [extra] is empty.
  final bool? tabbed;

  /// Shows the `弹幕列表` section in Tab 3 (pass `false` in MultiView, RM-080).
  final bool showChatListSettings;

  /// Shows the `小窗弹幕` toggle & drill-in in Tab 3 (pass `false` in MultiView,
  /// RM-081).
  final bool showPipSettings;

  /// Optional room-scoped keyword blocker used by Tab 2 (`DanmakuBlockManager`).
  final Future<bool> Function(String word)? addKeyword;

  /// Optional room-scoped blocked count badge ("本场已屏蔽 N 条") in Tab 2.
  final ValueListenable<int>? blockedCount;

  /// Optional active room platform id for context-gating platform-specific
  /// filters (e.g. Douyu anti-bot filter, RM-086).
  final String? platform;

  /// Initial selected tab index (`0` = Basic, `1` = Filter & Starred,
  /// `2` = Advanced).
  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final useTabs = tabbed ?? (hint == null && extra.isEmpty);
    if (useTabs) {
      return _DanmakuThreeTabDrawer(
        showChatListSettings: showChatListSettings,
        showPipSettings: showPipSettings,
        addKeyword: addKeyword,
        blockedCount: blockedCount,
        platform: platform,
        initialTab: initialTab,
      );
    }
    return _FlatDanmakuSettings(hint: hint, extra: extra);
  }
}

/// Unified 3-Tab Danmaku & Filter Drawer (Sheet 17, RM-073..RM-087).
class _DanmakuThreeTabDrawer extends ConsumerStatefulWidget {
  const new({
    required this.showChatListSettings,
    required this.showPipSettings,
    this.addKeyword,
    this.blockedCount,
    this.platform,
    this.initialTab = 0,
  });

  final bool showChatListSettings;
  final bool showPipSettings;
  final Future<bool> Function(String word)? addKeyword;
  final ValueListenable<int>? blockedCount;
  final String? platform;
  final int initialTab;

  @override
  ConsumerState<_DanmakuThreeTabDrawer> createState() => _DanmakuThreeTabDrawerState();
}

class _DanmakuThreeTabDrawerState extends ConsumerState<_DanmakuThreeTabDrawer> {
  late int _tab = widget.initialTab.clamp(0, 2);
  bool _pipDetailOpen = false;
  final Set<String> _expanded = {};

  void _selectTab(int index) {
    if (_tab == index && !_pipDetailOpen) return;
    setState(() {
      _tab = index;
      _pipDetailOpen = false;
    });
  }

  void _toggleSection(String id) {
    setState(() {
      if (!_expanded.remove(id)) _expanded.add(id);
    });
  }

  Widget _tabBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tabs = [
      (key: 'basic', label: i18n('settings_appearance')),
      (key: 'filter', label: i18n('block_list')),
      (key: 'advanced', label: i18n('more')),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xxs, AppSpacing.sm, AppSpacing.xxs),
      child: DecoratedBox(
        key: const ValueKey('danmaku-drawer-tabs'),
        decoration: BoxDecoration(
          color: isDark ? tokens.canvas : tokens.surface2,
          borderRadius: AppRadii.md,
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Row(
            children: [
              for (final (index, item) in tabs.indexed)
                Expanded(
                  child: FocusRing(
                    borderRadius: AppRadii.sm,
                    gap: -1,
                    child: Semantics(
                      selected: _tab == index,
                      button: true,
                      child: InkWell(
                        key: ValueKey('danmaku-tab-${item.key}'),
                        borderRadius: AppRadii.sm,
                        onTap: () => _selectTab(index),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                          child: Center(
                            child: AnimatedContainer(
                              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppDurations.fast,
                              curve: AppCurves.standard,
                              width: double.infinity,
                              constraints: const BoxConstraints(minHeight: 38),
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 6),
                              decoration: BoxDecoration(
                                color: _tab == index ? (isDark ? tokens.brandSoft : tokens.surface) : null,
                                borderRadius: AppRadii.sm,
                                border: _tab == index
                                    ? Border.all(
                                        color: isDark ? scheme.primary.withValues(alpha: 0.45) : tokens.borderSubtle,
                                      )
                                    : null,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    (_tab == index
                                            ? theme.textTheme.bodyMedium?.emphasis
                                            : theme.textTheme.bodyMedium?.regular)
                                        ?.copyWith(color: _tab == index ? scheme.primary : tokens.inkSecondary),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _basicTab(BuildContext context) {
    final settings = ref.read(storeProvider).settings;
    void set<T extends Object>(Setting<T> setting, T value) => unawaited(settings.set(setting, value));
    final area = watchSetting(ref, Settings.danmakuArea);
    final opacity = watchSetting(ref, Settings.danmakuOpacity);
    final speed = watchSetting(ref, Settings.danmakuSpeed);
    final fontSize = watchSetting(ref, Settings.danmakuFontSize);
    final weight = watchSetting(ref, Settings.danmakuFontWeight);
    final stroke = watchSetting(ref, Settings.enableDanmakuStroke);
    final border = watchSetting(ref, Settings.danmakuFontBorder);
    final collapse = watchSetting(ref, Settings.collapseRepeatedDanmaku);
    watchSetting(ref, Settings.danmakuTopArea);
    watchSetting(ref, Settings.danmakuBottomArea);
    watchSetting(ref, Settings.danmakuAutoFps);
    return ListView(
      key: const ValueKey('live-play-danmaku-settings'),
      padding: const EdgeInsets.fromLTRB(0, AppSpacing.xxs, 0, AppSpacing.xl),
      children: [
        _DanmakuLivePreview(
          area: area,
          opacity: opacity,
          fontSize: fontSize,
          fontWeight: weight,
          stroke: stroke,
          strokeWidth: border,
        ),
        const SizedBox(height: AppSpacing.xs),
        _CompactPresetStrip(settings: settings),
        const SizedBox(height: AppSpacing.sm),
        // Basic 6 controls immediately visible above fold (Sheet 17 Tab 1).
        PanelCard(
          key: const ValueKey('danmaku-basic-card'),
          children: [
            SettingSliderRow(
              settingKey: 'area',
              title: i18n('danmaku_area'),
              value: area.clamp(0, 1).toDouble(),
              min: 0,
              max: 1,
              display: '${(area * 100).round()}%',
              onChanged: (value) => set(Settings.danmakuArea, value),
            ),
            SettingSliderRow(
              settingKey: 'opacity',
              title: i18n('opacity'),
              value: opacity.clamp(0, 1).toDouble(),
              min: 0,
              max: 1,
              display: '${(opacity * 100).round()}%',
              onChanged: (value) => set(Settings.danmakuOpacity, value),
            ),
            SettingSliderRow(
              settingKey: 'speed',
              title: i18n('speed'),
              value: speed.clamp(20, 400).toDouble(),
              min: 20,
              max: 400,
              display: '${speed.toStringAsFixed(0)} px/s',
              onChanged: (value) => set(Settings.danmakuSpeed, value),
            ),
            SettingSliderRow(
              settingKey: 'fontSize',
              title: i18n('font_size'),
              value: fontSize.clamp(10, 60).toDouble(),
              min: 10,
              max: 60,
              display: '${fontSize.toStringAsFixed(1)} px',
              onChanged: (value) => set(Settings.danmakuFontSize, value),
            ),
            _StrokeInlineRow(
              enabled: stroke,
              strokeWidth: border,
              onToggle: (value) => set(Settings.enableDanmakuStroke, value),
              onWidthChanged: (value) => set(Settings.danmakuFontBorder, value),
            ),
            SettingSwitchRow(
              settingKey: 'collapse',
              title: i18n('collapse_repeated_danmaku'),
              subtitle: i18n('collapse_repeated_danmaku_desc'),
              value: collapse,
              onChanged: (value) => set(Settings.collapseRepeatedDanmaku, value),
            ),
          ],
        ),
      ],
    );
  }

  Widget _filterTab(BuildContext context) => DanmakuBlockManager(
    addKeyword: widget.addKeyword,
    blockedCount: widget.blockedCount,
    platform: widget.platform,
    showDanmakuContentToggles: true,
  );

  Widget _pipDetailSubView(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    return Column(
      key: const ValueKey('danmaku-pip-detail-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xs, 0, AppSpacing.sm, AppSpacing.xs),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('danmaku-pip-detail-back'),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => setState(() => _pipDetailOpen = false),
                icon: const Icon(AppIcons.back),
              ),
              Expanded(
                child: Text(
                  i18n('pip_danmaku'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.emphasis.copyWith(color: tokens.ink),
                ),
              ),
            ],
          ),
        ),
        const Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: AppSpacing.xl),
            child: PipDanmakuSettings(),
          ),
        ),
      ],
    );
  }

  Widget _advancedTab(BuildContext context) {
    if (_pipDetailOpen) return _pipDetailSubView(context);
    final settings = ref.read(storeProvider).settings;
    void set<T extends Object>(Setting<T> setting, T value) => unawaited(settings.set(setting, value));
    final top = watchSetting(ref, Settings.danmakuTopArea);
    final bottom = watchSetting(ref, Settings.danmakuBottomArea);
    final weight = watchSetting(ref, Settings.danmakuFontWeight);
    final stroke = watchSetting(ref, Settings.enableDanmakuStroke);
    final border = watchSetting(ref, Settings.danmakuFontBorder);
    final collapse = watchSetting(ref, Settings.collapseRepeatedDanmaku);
    final window = watchSetting(ref, Settings.repeatedDanmakuWindowSeconds);
    final autoFps = watchSetting(ref, Settings.danmakuAutoFps);
    final fps = watchSetting(ref, Settings.danmakuFps);
    final refreshMode = watchSetting(ref, Settings.refreshRateMode);
    final paused = watchSetting(ref, Settings.danmakuPausedBehavior);
    final maxVisible = watchSetting(ref, Settings.danmakuMaxVisibleCount);
    final scrollEnabled = watchSetting(ref, Settings.danmakuScrollEnabled);
    final reverse = watchSetting(ref, Settings.danmakuReverse);
    final topEnabled = watchSetting(ref, Settings.danmakuTopEnabled);
    final bottomEnabled = watchSetting(ref, Settings.danmakuBottomEnabled);
    final listEnabled = watchSetting(ref, Settings.danmakuListEnabled);
    final seconds = watchSetting(ref, Settings.danmakuFixedSeconds);
    final listRows = watchSetting(ref, Settings.danmakuListRows);
    final hasSavedTemplate = watchSetting(ref, Settings.savedDanmakuTemplate).trim().isNotEmpty;
    final pipEnabled = watchSetting(ref, Settings.enablePipDanmaku);
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);

    return ListView(
      key: const ValueKey('danmaku-advanced-list'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xxs, AppSpacing.sm, AppSpacing.xl),
      children: [
        _AccordionSection(
          sectionKey: 'screen-styles',
          title: i18n('danmaku_group_screen_styles'),
          summary: [
            if (scrollEnabled) i18n('danmaku_style_scroll'),
            if (topEnabled) i18n('danmaku_style_top'),
            if (bottomEnabled) i18n('danmaku_style_bottom'),
            if (listEnabled) i18n('danmaku_style_list'),
          ].join(' · '),
          expanded: _expanded.contains('screen-styles'),
          onToggle: () => _toggleSection('screen-styles'),
          children: [
            SettingSwitchRow(
              settingKey: 'scrollEnabled',
              title: i18n('danmaku_style_scroll'),
              value: scrollEnabled,
              onChanged: (value) => set(Settings.danmakuScrollEnabled, value),
            ),
            if (scrollEnabled)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingRow(
                    settingKey: 'direction',
                    title: i18n('danmaku_style_direction'),
                    trailing: const SizedBox.shrink(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                    child: SegmentedButton<bool>(
                      key: const ValueKey('danmaku-scroll-direction'),
                      segments: [
                        ButtonSegment(
                          value: false,
                          label: Text(
                            i18n('danmaku_style_direction_default'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text(
                            i18n('danmaku_style_direction_reverse'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      selected: {reverse},
                      onSelectionChanged: (selection) => set(Settings.danmakuReverse, selection.first),
                    ),
                  ),
                ],
              ),
            SettingSwitchRow(
              settingKey: 'topEnabled',
              title: i18n('danmaku_style_top'),
              value: topEnabled,
              onChanged: (value) => set(Settings.danmakuTopEnabled, value),
            ),
            SettingSwitchRow(
              settingKey: 'bottomEnabled',
              title: i18n('danmaku_style_bottom'),
              value: bottomEnabled,
              onChanged: (value) => set(Settings.danmakuBottomEnabled, value),
            ),
            SettingSwitchRow(
              settingKey: 'listEnabled',
              title: i18n('danmaku_style_list'),
              subtitle: i18n('danmaku_style_list_desc'),
              value: listEnabled,
              onChanged: (value) => set(Settings.danmakuListEnabled, value),
            ),
            if (topEnabled || bottomEnabled || listEnabled)
              SettingCounterRow(
                settingKey: 'fixedSeconds',
                title: i18n('danmaku_style_seconds'),
                value: seconds.clamp(3, 15),
                min: 3,
                max: 15,
                onChanged: (value) => set(Settings.danmakuFixedSeconds, value),
              ),
            if (listEnabled)
              SettingCounterRow(
                settingKey: 'listRows',
                title: i18n('danmaku_style_list_rows'),
                value: listRows.clamp(1, 6),
                min: 1,
                max: 6,
                onChanged: (value) => set(Settings.danmakuListRows, value),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
              child: Text(
                i18n('danmaku_style_legacy_stacked'),
                style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        _AccordionSection(
          sectionKey: 'margins',
          title: '${i18n('danmaku_group_range')} · ${i18n('style')}',
          summary:
              '${top.toInt()}/${bottom.toInt()}px · ${i18n(danmakuFontWeightNames[weight] ?? 'font_weight_medium')}',
          expanded: _expanded.contains('margins'),
          onToggle: () => _toggleSection('margins'),
          children: [
            SettingCounterRow(
              settingKey: 'top',
              title: i18n('margin_top'),
              value: top.toInt().clamp(0, 300),
              min: 0,
              max: 300,
              onChanged: (value) => set(Settings.danmakuTopArea, value.toDouble()),
            ),
            SettingCounterRow(
              settingKey: 'bottom',
              title: i18n('margin_bottom'),
              value: bottom.toInt().clamp(0, 300),
              min: 0,
              max: 300,
              onChanged: (value) => set(Settings.danmakuBottomArea, value.toDouble()),
            ),
            SettingSliderRow(
              settingKey: 'fontWeight',
              title: i18n('font_weight'),
              value: weight.clamp(100, 900).toDouble(),
              min: 100,
              max: 900,
              divisions: 8,
              display: i18n(danmakuFontWeightNames[weight] ?? 'font_weight_medium'),
              onChanged: (value) => set(Settings.danmakuFontWeight, (value / 100).round() * 100),
            ),
            if (stroke)
              SettingSliderRow(
                settingKey: 'strokeWidth',
                title: i18n('stroke'),
                value: border.clamp(0, 4).toDouble(),
                min: 0,
                max: 4,
                display: '${border.toStringAsFixed(1)} px',
                onChanged: (value) => set(Settings.danmakuFontBorder, value),
              ),
            if (collapse)
              SettingCounterRow(
                settingKey: 'repeatWindow',
                title: i18n('repeated_danmaku_window'),
                value: window.clamp(1, 30),
                min: 1,
                max: 30,
                onChanged: (value) => set(Settings.repeatedDanmakuWindowSeconds, value),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingRow(
                  settingKey: 'pausedBehavior',
                  title: i18n('danmaku_paused_behavior'),
                  subtitle: i18n('danmaku_paused_behavior_desc'),
                  trailing: const SizedBox.shrink(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                  child: SegmentedButton<String>(
                    key: const ValueKey('danmaku-paused-behavior'),
                    segments: [
                      ButtonSegment(value: DanmakuPausedBehavior.pause, label: Text(i18n('danmaku_paused_pause'))),
                      ButtonSegment(value: DanmakuPausedBehavior.fly, label: Text(i18n('danmaku_paused_fly'))),
                    ],
                    selected: {
                      if (paused == DanmakuPausedBehavior.fly)
                        DanmakuPausedBehavior.fly
                      else
                        DanmakuPausedBehavior.pause,
                    },
                    onSelectionChanged: (selection) => set(Settings.danmakuPausedBehavior, selection.first),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        _AccordionSection(
          sectionKey: 'interaction',
          title: i18n('danmaku_group_interaction'),
          expanded: _expanded.contains('interaction'),
          onToggle: () => _toggleSection('interaction'),
          children: [
            SettingSwitchRow(
              settingKey: 'tap',
              title: i18n('danmaku_tap_action'),
              value: watchSetting(ref, Settings.enableDanmakuTapInteraction),
              onChanged: (value) => set(Settings.enableDanmakuTapInteraction, value),
            ),
            SettingSwitchRow(
              settingKey: 'longPress',
              title: i18n('danmaku_long_press_action'),
              value: watchSetting(ref, Settings.enableDanmakuLongPressInteraction),
              onChanged: (value) => set(Settings.enableDanmakuLongPressInteraction, value),
            ),
            SettingSwitchRow(
              settingKey: 'holdOnPress',
              title: i18n('danmaku_hold_on_press'),
              subtitle: i18n('danmaku_hold_on_press_desc'),
              value: watchSetting(ref, Settings.holdDanmakuOnPress),
              onChanged: (value) => set(Settings.holdDanmakuOnPress, value),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        _AccordionSection(
          sectionKey: 'smoothness',
          title: i18n('danmaku_group_smoothness'),
          summary: '${autoFps ? 'Auto' : '$fps FPS'} · $maxVisible',
          expanded: _expanded.contains('smoothness'),
          onToggle: () => _toggleSection('smoothness'),
          children: [
            SettingSwitchRow(
              settingKey: 'autoFps',
              title: i18n('settings_danmaku_auto_fps'),
              subtitle: i18n('danmaku_auto_fps_desc'),
              value: autoFps,
              onChanged: (value) => set(Settings.danmakuAutoFps, value),
            ),
            if (!autoFps)
              ValueListenableBuilder(
                valueListenable: DisplayMode.info,
                builder: (context, display, _) {
                  final shown = resolvedDanmakuFps(
                    automatic: false,
                    configured: fps,
                    mode: refreshMode,
                    maxRefreshRate: display?.maxRefreshRate,
                    currentRefreshRate: display?.currentRefreshRate,
                  );
                  return SettingSliderRow(
                    settingKey: 'fps',
                    title: i18n('danmaku_fps'),
                    value: fps.clamp(30, 240).toDouble(),
                    min: 30,
                    max: 240,
                    divisions: 210,
                    display: '$shown FPS',
                    onChanged: (value) => set(Settings.danmakuFps, value.round()),
                  );
                },
              ),
            SettingSliderRow(
              settingKey: 'maxVisible',
              title: i18n('danmaku_max_visible'),
              value: maxVisible.clamp(10, 120).toDouble(),
              min: 10,
              max: 120,
              divisions: 55,
              display: i18n('danmaku_max_visible_value', args: {'count': '$maxVisible'}),
              onChanged: (value) => set(Settings.danmakuMaxVisibleCount, value.round()),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        _AccordionSection(
          sectionKey: 'templates',
          title: i18n('danmaku_group_templates'),
          summary: hasSavedTemplate ? i18n('danmaku_template_use_mine') : null,
          expanded: _expanded.contains('templates'),
          onToggle: () => _toggleSection('templates'),
          children: [_CustomTemplateActions(settings: settings)],
        ),
        const SizedBox(height: AppSpacing.xs),
        _AccordionSection(
          sectionKey: 'connection',
          title: i18n('danmaku_connection_group'),
          expanded: _expanded.contains('connection'),
          onToggle: () => _toggleSection('connection'),
          child: const DanmakuConnectionSettings(showDiagnostics: false, showTitle: false, margin: EdgeInsets.zero),
        ),
        if (widget.showChatListSettings) ...[
          const SizedBox(height: AppSpacing.xs),
          _AccordionSection(
            sectionKey: 'chat-list',
            title: i18n('danmaku_list'),
            expanded: _expanded.contains('chat-list'),
            onToggle: () => _toggleSection('chat-list'),
            child: const ChatListSettings(margin: EdgeInsets.zero),
          ),
        ],
        if (widget.showPipSettings) ...[
          const SizedBox(height: AppSpacing.xs),
          _AccordionSection(
            sectionKey: 'pip',
            title: i18n('pip_danmaku'),
            summary: pipEnabled ? i18n('pip_danmaku_enable') : i18n('pip_danmaku_disabled'),
            expanded: _expanded.contains('pip'),
            onToggle: () => _toggleSection('pip'),
            child: PipDanmakuSettings(
              margin: EdgeInsets.zero,
              onOpenDetails: () => setState(() => _pipDetailOpen = true),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _tabBar(context),
      Expanded(
        child: switch (_tab) {
          0 => _basicTab(context),
          1 => _filterTab(context),
          _ => _advancedTab(context),
        },
      ),
    ],
  );
}

/// Compact live dark danmaku preview strip at top of Tab 1 (Sheet 17).
class _DanmakuLivePreview extends StatelessWidget {
  const new({
    required this.area,
    required this.opacity,
    required this.fontSize,
    required this.fontWeight,
    required this.stroke,
    required this.strokeWidth,
  });

  final double area;
  final double opacity;
  final double fontSize;
  final int fontWeight;
  final bool stroke;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final weight = fontWeight >= 600 ? FontWeight.w600 : FontWeight.w400;
    final shadows = stroke ? [Shadow(blurRadius: (strokeWidth * 2).clamp(1.0, 8.0))] : null;
    final scaleFactor = (fontSize / 18.0).clamp(0.75, 1.25);
    final lineStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: weight,
      color: OnVideoColors.foreground,
      shadows: shadows,
    );
    final clampedArea = area.clamp(0.15, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      child: ClipRRect(
        key: const ValueKey('danmaku-live-preview'),
        borderRadius: AppRadii.md,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: OnVideoColors.ground,
            borderRadius: AppRadii.md,
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 74),
            child: Stack(
              children: [
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.topCenter,
                    heightFactor: clampedArea,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.08),
                        border: Border(bottom: BorderSide(color: scheme.primary.withValues(alpha: 0.45))),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Opacity(
                        opacity: opacity.clamp(0.1, 1.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Transform.scale(
                              scale: scaleFactor,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                i18n('danmaku_connected'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: lineStyle,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Expanded(
                                  child: Transform.scale(
                                    scale: scaleFactor,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Text(
                                      i18n('danmaku_settings_live_hint'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: lineStyle?.copyWith(color: LiveSemanticColors.superChatGold),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Transform.scale(
                                  scale: scaleFactor,
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Text('666666', maxLines: 1, style: lineStyle?.copyWith(color: scheme.primary)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${i18n('local_danmaku_live_preview')} · ${(area * 100).round()}% · ${(opacity * 100).round()}% · ${fontSize.toStringAsFixed(0)}px',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.tabular.copyWith(color: OnVideoColors.secondary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Single horizontal 1-row preset pill strip (36-40 px high, RM-074).
class _CompactPresetStrip extends StatelessWidget {
  const new({required this.settings});

  final SettingsStore settings;

  Future<void> _apply(DanmakuTemplate template) async {
    await template.applyPreset(settings);
    AppNavigator.toast(i18n('danmaku_template_applied'));
  }

  @override
  Widget build(BuildContext context) {
    final chosen = DanmakuTemplate.presetOf(DanmakuTemplate.of(settings));
    return SingleChildScrollView(
      key: const ValueKey('danmaku-preset-strip'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      child: Row(
        spacing: AppSpacing.xs,
        children: [
          for (final (key, template) in DanmakuTemplate.presets)
            AppChip(
              key: ValueKey('danmaku-template-$key'),
              label: i18n(key),
              selected: chosen == key,
              onSelected: () => unawaited(_apply(template)),
            ),
        ],
      ),
    );
  }
}

/// Stroke switch with inline conditional `- 1.5px +` thickness stepper (Sheet 17 Tab 1).
class _StrokeInlineRow extends StatelessWidget {
  const new({required this.enabled, required this.strokeWidth, required this.onToggle, required this.onWidthChanged});

  final bool enabled;
  final double strokeWidth;
  final ValueChanged<bool> onToggle;
  final ValueChanged<double> onWidthChanged;

  void _step(double delta) {
    final next = ((strokeWidth + delta) * 2).round() / 2.0;
    onWidthChanged(next.clamp(0.0, 4.0));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final stepper = DecoratedBox(
      key: const ValueKey('danmaku-stroke-inline-stepper'),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: AppRadii.sm,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: const ValueKey('danmaku-stroke-dec'),
            borderRadius: AppRadii.sm,
            onTap: strokeWidth > 0 ? () => _step(-0.5) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              child: Center(
                child: Text(
                  '−',
                  style: theme.textTheme.bodyMedium?.emphasis.copyWith(
                    color: strokeWidth > 0 ? tokens.ink : tokens.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '${strokeWidth.toStringAsFixed(1)}px',
              key: const ValueKey('danmaku-value-strokeWidth-inline'),
              style: theme.textTheme.labelMedium?.emphasis.tabular.copyWith(color: scheme.primary),
            ),
          ),
          InkWell(
            key: const ValueKey('danmaku-stroke-inc'),
            borderRadius: AppRadii.sm,
            onTap: strokeWidth < 4.0 ? () => _step(0.5) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              child: Center(
                child: Text(
                  '+',
                  style: theme.textTheme.bodyMedium?.emphasis.copyWith(
                    color: strokeWidth < 4.0 ? tokens.ink : tokens.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return MergeSemantics(
      child: FocusRing(
        borderRadius: AppRadii.sm,
        gap: -2,
        child: InkWell(
          onTap: () => onToggle(!enabled),
          child: Padding(
            key: const ValueKey('danmaku-setting-stroke'),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xxs,
                    children: [
                      Text(
                        i18n('danmaku_stroke'),
                        style: theme.textTheme.bodyLarge?.regular.copyWith(color: tokens.ink),
                      ),
                      if (enabled) stepper,
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Switch(key: const ValueKey('danmaku-switch-stroke'), value: enabled, onChanged: onToggle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Collapsible accordion card used in Tab 3 (`更多`, Sheet 17).
class _AccordionSection extends StatelessWidget {
  const new({
    required this.sectionKey,
    required this.title,
    required this.expanded,
    required this.onToggle,
    this.summary,
    this.children,
    this.child,
  });

  final String sectionKey;
  final String title;
  final String? summary;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget>? children;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return DecoratedBox(
      key: ValueKey('danmaku-adv-$sectionKey'),
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Material(
        color: isDark ? tokens.surface2 : tokens.surface,
        borderRadius: AppRadii.card,
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FocusRing(
              borderRadius: AppRadii.sm,
              gap: -2,
              child: Semantics(
                expanded: expanded,
                button: true,
                child: InkWell(
                  key: ValueKey('danmaku-adv-toggle-$sectionKey'),
                  onTap: onToggle,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title, style: theme.textTheme.bodyLarge?.emphasis.copyWith(color: tokens.ink)),
                                if (summary case final text? when text.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Icon(
                            expanded ? AppIcons.foldUp : AppIcons.dropDown,
                            size: AppIconSizes.md,
                            color: tokens.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (expanded) ...[
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              if (child case final custom?)
                custom
              else if (children case final items?)
                for (final (index, item) in items.indexed) ...[
                  if (index > 0)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
                      child: Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                    ),
                  item,
                ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Save/load custom template actions relocated into Tab 3 (RM-074).
class _CustomTemplateActions extends StatelessWidget {
  const new({required this.settings});

  final SettingsStore settings;

  Future<void> _save() async {
    await settings.set(Settings.savedDanmakuTemplate, DanmakuTemplate.of(settings).encode());
    AppNavigator.toast(i18n('danmaku_template_saved'));
  }

  Future<void> _restore() async {
    final saved = settings.get(Settings.savedDanmakuTemplate);
    if (saved.trim().isEmpty) {
      AppNavigator.toast(i18n('danmaku_template_empty'));
      return;
    }
    final template = DanmakuTemplate.tryDecode(saved, DanmakuTemplate.of(settings));
    if (template == null) {
      AppNavigator.toast(i18n('danmaku_template_invalid'));
      return;
    }
    await template.apply(settings);
    AppNavigator.toast(i18n('danmaku_template_applied'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final chosen = DanmakuTemplate.presetOf(DanmakuTemplate.of(settings));
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            i18n(danmakuTemplateDescription(chosen)),
            key: const ValueKey('danmaku-template-description'),
            style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('danmaku-template-save'),
                onPressed: () => unawaited(_save()),
                icon: const Icon(AppIcons.templateSave, size: 18),
                label: Text(i18n('danmaku_template_save_mine')),
              ),
              OutlinedButton.icon(
                key: const ValueKey('danmaku-template-load'),
                onPressed: () => unawaited(_restore()),
                icon: const Icon(AppIcons.templateRestore, size: 18),
                label: Text(i18n('danmaku_template_use_mine')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Legacy flat single-scroll layout retained for Wave 3 Settings / TV pages
/// that pass [hint] or [extra].
class _FlatDanmakuSettings extends ConsumerWidget {
  const new({required this.extra, this.hint});

  final List<Widget> extra;
  final String? hint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(storeProvider).settings;
    void set<T extends Object>(Setting<T> setting, T value) => unawaited(settings.set(setting, value));
    final area = watchSetting(ref, Settings.danmakuArea);
    final top = watchSetting(ref, Settings.danmakuTopArea);
    final bottom = watchSetting(ref, Settings.danmakuBottomArea);
    final opacity = watchSetting(ref, Settings.danmakuOpacity);
    final speed = watchSetting(ref, Settings.danmakuSpeed);
    final fontSize = watchSetting(ref, Settings.danmakuFontSize);
    final weight = watchSetting(ref, Settings.danmakuFontWeight);
    final stroke = watchSetting(ref, Settings.enableDanmakuStroke);
    final border = watchSetting(ref, Settings.danmakuFontBorder);
    final noEmoji = watchSetting(ref, Settings.noEmojiMode);
    final collapse = watchSetting(ref, Settings.collapseRepeatedDanmaku);
    final window = watchSetting(ref, Settings.repeatedDanmakuWindowSeconds);
    final autoFps = watchSetting(ref, Settings.danmakuAutoFps);
    final fps = watchSetting(ref, Settings.danmakuFps);
    final refreshMode = watchSetting(ref, Settings.refreshRateMode);
    final paused = watchSetting(ref, Settings.danmakuPausedBehavior);
    final maxVisible = watchSetting(ref, Settings.danmakuMaxVisibleCount);
    final scrollEnabled = watchSetting(ref, Settings.danmakuScrollEnabled);
    final reverse = watchSetting(ref, Settings.danmakuReverse);
    final topEnabled = watchSetting(ref, Settings.danmakuTopEnabled);
    final bottomEnabled = watchSetting(ref, Settings.danmakuBottomEnabled);
    final listEnabled = watchSetting(ref, Settings.danmakuListEnabled);
    final seconds = watchSetting(ref, Settings.danmakuFixedSeconds);
    final listRows = watchSetting(ref, Settings.danmakuListRows);
    watchSetting(ref, Settings.savedDanmakuTemplate);
    return ListView(
      key: const ValueKey('live-play-danmaku-settings'),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        PanelGroupTitle(i18n('danmaku_group_templates'), trailing: hint),
        _Templates(settings: settings),
        PanelGroupTitle(i18n('danmaku_group_screen_styles')),
        PanelCard(
          children: [
            SettingSwitchRow(
              settingKey: 'scrollEnabled',
              title: i18n('danmaku_style_scroll'),
              value: scrollEnabled,
              onChanged: (value) => set(Settings.danmakuScrollEnabled, value),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingRow(
                  settingKey: 'direction',
                  title: i18n('danmaku_style_direction'),
                  enabled: scrollEnabled,
                  trailing: const SizedBox.shrink(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SegmentedButton<bool>(
                    key: const ValueKey('danmaku-scroll-direction'),
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text(
                          i18n('danmaku_style_direction_default'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text(
                          i18n('danmaku_style_direction_reverse'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    selected: {reverse},
                    onSelectionChanged: scrollEnabled
                        ? (selection) => set(Settings.danmakuReverse, selection.first)
                        : null,
                  ),
                ),
              ],
            ),
            SettingSwitchRow(
              settingKey: 'topEnabled',
              title: i18n('danmaku_style_top'),
              value: topEnabled,
              onChanged: (value) => set(Settings.danmakuTopEnabled, value),
            ),
            SettingSwitchRow(
              settingKey: 'bottomEnabled',
              title: i18n('danmaku_style_bottom'),
              value: bottomEnabled,
              onChanged: (value) => set(Settings.danmakuBottomEnabled, value),
            ),
            SettingSwitchRow(
              settingKey: 'listEnabled',
              title: i18n('danmaku_style_list'),
              subtitle: i18n('danmaku_style_list_desc'),
              value: listEnabled,
              onChanged: (value) => set(Settings.danmakuListEnabled, value),
            ),
            SettingCounterRow(
              settingKey: 'fixedSeconds',
              title: i18n('danmaku_style_seconds'),
              value: seconds.clamp(3, 15),
              min: 3,
              max: 15,
              onChanged: topEnabled || bottomEnabled || listEnabled
                  ? (value) => set(Settings.danmakuFixedSeconds, value)
                  : null,
            ),
            SettingCounterRow(
              settingKey: 'listRows',
              title: i18n('danmaku_style_list_rows'),
              value: listRows.clamp(1, 6),
              min: 1,
              max: 6,
              onChanged: listEnabled ? (value) => set(Settings.danmakuListRows, value) : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Text(i18n('danmaku_style_legacy_stacked'), style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
        PanelGroupTitle(i18n('danmaku_group_range')),
        PanelCard(
          children: [
            SettingSliderRow(
              settingKey: 'area',
              title: i18n('danmaku_area'),
              value: area.clamp(0, 1).toDouble(),
              min: 0,
              max: 1,
              display: '${(area * 100).toInt()}%',
              onChanged: (value) => set(Settings.danmakuArea, value),
            ),
            SettingCounterRow(
              settingKey: 'top',
              title: i18n('margin_top'),
              value: top.toInt().clamp(0, 300),
              min: 0,
              max: 300,
              onChanged: (value) => set(Settings.danmakuTopArea, value.toDouble()),
            ),
            SettingCounterRow(
              settingKey: 'bottom',
              title: i18n('margin_bottom'),
              value: bottom.toInt().clamp(0, 300),
              min: 0,
              max: 300,
              onChanged: (value) => set(Settings.danmakuBottomArea, value.toDouble()),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingRow(
                  settingKey: 'pausedBehavior',
                  title: i18n('danmaku_paused_behavior'),
                  subtitle: i18n('danmaku_paused_behavior_desc'),
                  trailing: const SizedBox.shrink(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SegmentedButton<String>(
                    key: const ValueKey('danmaku-paused-behavior'),
                    segments: [
                      ButtonSegment(value: DanmakuPausedBehavior.pause, label: Text(i18n('danmaku_paused_pause'))),
                      ButtonSegment(value: DanmakuPausedBehavior.fly, label: Text(i18n('danmaku_paused_fly'))),
                    ],
                    selected: {
                      if (paused == DanmakuPausedBehavior.fly)
                        DanmakuPausedBehavior.fly
                      else
                        DanmakuPausedBehavior.pause,
                    },
                    onSelectionChanged: (selection) => set(Settings.danmakuPausedBehavior, selection.first),
                  ),
                ),
              ],
            ),
            SettingSwitchRow(
              settingKey: 'showGifts',
              title: i18n('danmaku_show_gifts'),
              subtitle: i18n('danmaku_show_gifts_desc'),
              value: watchSetting(ref, Settings.danmakuShowGifts),
              onChanged: (value) => set(Settings.danmakuShowGifts, value),
            ),
          ],
        ),
        PanelGroupTitle(i18n('style')),
        PanelCard(
          children: [
            SettingSliderRow(
              settingKey: 'opacity',
              title: i18n('opacity'),
              value: opacity.clamp(0, 1).toDouble(),
              min: 0,
              max: 1,
              display: '${(opacity * 100).toInt()}%',
              onChanged: (value) => set(Settings.danmakuOpacity, value),
            ),
            SettingSliderRow(
              settingKey: 'speed',
              title: i18n('speed'),
              value: speed.clamp(20, 400).toDouble(),
              min: 20,
              max: 400,
              display: '${speed.toStringAsFixed(0)} px/s',
              onChanged: (value) => set(Settings.danmakuSpeed, value),
            ),
            SettingSliderRow(
              settingKey: 'fontSize',
              title: i18n('font_size'),
              value: fontSize.clamp(10, 60).toDouble(),
              min: 10,
              max: 60,
              display: '${fontSize.toStringAsFixed(1)} px',
              onChanged: (value) => set(Settings.danmakuFontSize, value),
            ),
            SettingSliderRow(
              settingKey: 'fontWeight',
              title: i18n('font_weight'),
              value: weight.clamp(100, 900).toDouble(),
              min: 100,
              max: 900,
              divisions: 8,
              display: i18n(danmakuFontWeightNames[weight] ?? 'font_weight_medium'),
              onChanged: (value) => set(Settings.danmakuFontWeight, (value / 100).round() * 100),
            ),
            SettingSwitchRow(
              settingKey: 'stroke',
              title: i18n('danmaku_stroke'),
              value: stroke,
              onChanged: (value) => set(Settings.enableDanmakuStroke, value),
            ),
            SettingSliderRow(
              settingKey: 'strokeWidth',
              title: i18n('stroke'),
              value: border.clamp(0, 4).toDouble(),
              min: 0,
              max: 4,
              display: '${border.toStringAsFixed(1)} px',
              onChanged: stroke ? (value) => set(Settings.danmakuFontBorder, value) : null,
            ),
            SettingSwitchRow(
              settingKey: 'noEmoji',
              title: i18n('danmaku_no_emoji'),
              value: noEmoji,
              onChanged: (value) => set(Settings.noEmojiMode, value),
            ),
          ],
        ),
        PanelGroupTitle(i18n('danmaku_group_repeat')),
        PanelCard(
          children: [
            SettingSwitchRow(
              settingKey: 'collapse',
              title: i18n('collapse_repeated_danmaku'),
              subtitle: i18n('collapse_repeated_danmaku_desc'),
              value: collapse,
              onChanged: (value) => set(Settings.collapseRepeatedDanmaku, value),
            ),
            SettingCounterRow(
              settingKey: 'repeatWindow',
              title: i18n('repeated_danmaku_window'),
              value: window.clamp(1, 30),
              min: 1,
              max: 30,
              onChanged: collapse ? (value) => set(Settings.repeatedDanmakuWindowSeconds, value) : null,
            ),
          ],
        ),
        PanelGroupTitle(i18n('danmaku_group_interaction')),
        PanelCard(
          children: [
            SettingSwitchRow(
              settingKey: 'tap',
              title: i18n('danmaku_tap_action'),
              value: watchSetting(ref, Settings.enableDanmakuTapInteraction),
              onChanged: (value) => set(Settings.enableDanmakuTapInteraction, value),
            ),
            SettingSwitchRow(
              settingKey: 'longPress',
              title: i18n('danmaku_long_press_action'),
              value: watchSetting(ref, Settings.enableDanmakuLongPressInteraction),
              onChanged: (value) => set(Settings.enableDanmakuLongPressInteraction, value),
            ),
            SettingSwitchRow(
              settingKey: 'holdOnPress',
              title: i18n('danmaku_hold_on_press'),
              subtitle: i18n('danmaku_hold_on_press_desc'),
              value: watchSetting(ref, Settings.holdDanmakuOnPress),
              onChanged: (value) => set(Settings.holdDanmakuOnPress, value),
            ),
          ],
        ),
        PanelGroupTitle(i18n('danmaku_group_smoothness')),
        PanelCard(
          children: [
            SettingSwitchRow(
              settingKey: 'autoFps',
              title: i18n('settings_danmaku_auto_fps'),
              subtitle: i18n('danmaku_auto_fps_desc'),
              value: autoFps,
              onChanged: (value) => set(Settings.danmakuAutoFps, value),
            ),
            ValueListenableBuilder(
              valueListenable: DisplayMode.info,
              builder: (context, display, _) {
                final shown = resolvedDanmakuFps(
                  automatic: autoFps,
                  configured: fps,
                  mode: refreshMode,
                  maxRefreshRate: display?.maxRefreshRate,
                  currentRefreshRate: display?.currentRefreshRate,
                );
                return SettingSliderRow(
                  settingKey: 'fps',
                  title: i18n('danmaku_fps'),
                  value: (autoFps ? shown : fps).clamp(30, 240).toDouble(),
                  min: 30,
                  max: 240,
                  divisions: 210,
                  display: '$shown FPS',
                  onChanged: autoFps ? null : (value) => set(Settings.danmakuFps, value.round()),
                );
              },
            ),
            SettingSliderRow(
              settingKey: 'maxVisible',
              title: i18n('danmaku_max_visible'),
              value: maxVisible.clamp(10, 120).toDouble(),
              min: 10,
              max: 120,
              divisions: 55,
              display: i18n('danmaku_max_visible_value', args: {'count': '$maxVisible'}),
              onChanged: (value) => set(Settings.danmakuMaxVisibleCount, value.round()),
            ),
          ],
        ),
        const DanmakuConnectionSettings(),
        ...extra,
      ],
    );
  }
}

/// The four templates (3.x's names), the line about the chosen one and
/// "save as mine" / "use mine" (3.x's save and restore, D2) for flat mode.
class _Templates extends StatelessWidget {
  const new({required this.settings});

  final SettingsStore settings;

  Future<void> _apply(DanmakuTemplate template, {required bool preset}) async {
    await (preset ? template.applyPreset(settings) : template.apply(settings));
    AppNavigator.toast(i18n('danmaku_template_applied'));
  }

  Future<void> _save() async {
    await settings.set(Settings.savedDanmakuTemplate, DanmakuTemplate.of(settings).encode());
    AppNavigator.toast(i18n('danmaku_template_saved'));
  }

  Future<void> _restore() async {
    final saved = settings.get(Settings.savedDanmakuTemplate);
    if (saved.trim().isEmpty) {
      AppNavigator.toast(i18n('danmaku_template_empty'));
      return;
    }
    final template = DanmakuTemplate.tryDecode(saved, DanmakuTemplate.of(settings));
    if (template == null) {
      AppNavigator.toast(i18n('danmaku_template_invalid'));
      return;
    }
    await _apply(template, preset: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final chosen = DanmakuTemplate.presetOf(DanmakuTemplate.of(settings));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (key, template) in DanmakuTemplate.presets)
                AppChip(
                  key: ValueKey('danmaku-template-$key'),
                  label: i18n(key),
                  selected: chosen == key,
                  onSelected: () => unawaited(_apply(template, preset: true)),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              i18n(danmakuTemplateDescription(chosen)),
              key: const ValueKey('danmaku-template-description'),
              style: theme.textTheme.bodyMedium?.regular.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Wrap(
            children: [
              TextButton.icon(
                key: const ValueKey('danmaku-template-save'),
                onPressed: () => unawaited(_save()),
                icon: const Icon(AppIcons.templateSave, size: 18),
                label: Text(i18n('danmaku_template_save_mine')),
              ),
              TextButton.icon(
                key: const ValueKey('danmaku-template-load'),
                onPressed: () => unawaited(_restore()),
                icon: const Icon(AppIcons.templateRestore, size: 18),
                label: Text(i18n('danmaku_template_use_mine')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
