import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/home/tv_home_page.dart';
import 'package:pure_live/tv/settings/tv_order_editor.dart';
import 'package:pure_live/tv/settings/tv_settings_section_page.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

/// "导航栏显示控制" of the TV (`TV-093`, Sheet 12): shows a top [TvTabBar]
/// switching across all three [TvMode]s (`直播模式` / `视频模式` / `音乐模式`)
/// so users always see which mode's rail they are customizing, preserves other
/// modes' order/visibility, and uses [TvIcons.menuChangeIcon] for icon choice.
class TvMenuSettingsPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<TvMenuSettingsPage> createState() => _TvMenuSettingsPageState();
}

class _TvMenuSettingsPageState extends ConsumerState<TvMenuSettingsPage> {
  TvMode? _selectedMode;

  @override
  Widget build(BuildContext context) {
    final settings = ref.read(storeProvider).settings;
    final activeMode = TvMode.of(watchSetting(ref, Settings.tvMode));
    final mode = _selectedMode ?? activeMode;
    final storedOrder = watchSetting(ref, Settings.tvMenuOrder);
    final storedHidden = watchSetting(ref, Settings.tvMenuHidden);
    final order = TvPane.orderOf(storedOrder, mode: mode);
    final modePaneIds = {for (final pane in TvPane.entriesOf(mode)) pane.name};
    final icons = watchSetting(ref, Settings.tvMenuIcons);
    final scale = TvScale.of(context);

    return TvSettingsScaffold(
      pageKey: const ValueKey('tv-settings-page-navigation'),
      title: i18n('navigation_display_settings'),
      child: TvSettingsColumn(
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: scale.px(12)),
            child: TvTabBar(
              key: const ValueKey('tv-menu-settings-mode-tabs'),
              tabs: [for (final m in TvMode.values) TvTab(id: m.name, label: i18n(m.labelKey), icon: m.icon)],
              selected: TvMode.values.indexOf(mode),
              onSelect: (index) => setState(() => _selectedMode = TvMode.values[index]),
            ),
          ),
          TvOrderEditor(
            key: ValueKey('tv-menu-order-${mode.name}'),
            items: [
              for (final pane in order)
                TvOrderItem(id: pane.name, label: i18n(pane.labelKey), icon: pane.iconIn(icons)),
            ],
            hidden: {
              for (final id in storedHidden)
                if (modePaneIds.contains(id)) id,
            },
            lastShownMessage: i18n('tv_menu_keep_one'),
            onChanged: (nextModeOrder, nextModeHidden) {
              final otherOrder = [
                for (final id in storedOrder)
                  if (!modePaneIds.contains(id)) id,
              ];
              final otherHidden = [
                for (final id in storedHidden)
                  if (!modePaneIds.contains(id)) id,
              ];
              unawaited(settings.set(Settings.tvMenuOrder, [...nextModeOrder, ...otherOrder]));
              unawaited(
                settings.set(Settings.tvMenuHidden, [
                  for (final id in nextModeOrder)
                    if (nextModeHidden.contains(id)) id,
                  ...otherHidden,
                ]),
              );
            },
          ),
          TvSettingsGroup(
            children: [
              TvLinkRow(
                id: 'menu-icons',
                icon: TvIcons.menuChangeIcon,
                title: i18n('tv_menu_icons'),
                subtitle: i18n('tv_menu_icons_desc'),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    settings: const RouteSettings(name: 'tv-settings-menu-icons'),
                    builder: (context) => TvMenuIconsPage(mode: mode),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "选择图标" (A17.9-31): each entry of the side menu with its icon; OK
/// offers the icons, the entry's own first.
class TvMenuIconsPage extends ConsumerWidget {
  /// Creates the page for [mode] (defaults to the active [TvMode]).
  const new({this.mode, super.key});

  /// Which mode's panes to customize; null follows [Settings.tvMode].
  final TvMode? mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(storeProvider).settings;
    final icons = watchSetting(ref, Settings.tvMenuIcons);
    final activeMode = mode ?? TvMode.of(watchSetting(ref, Settings.tvMode));
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    String? chosen(TvPane pane) {
      for (final pair in icons) {
        if (pair.startsWith('${pane.name}:')) return pair.substring(pane.name.length + 1);
      }
      return null;
    }

    Future<void> pick(TvPane pane) async {
      final value = await showTvChoice<String>(
        context,
        title: i18n(pane.labelKey),
        subtitle: i18n('tv_menu_icons'),
        current: chosen(pane) ?? '',
        options: [
          TvChoice(value: '', label: i18n('tv_menu_icon_default'), icon: pane.icon),
          for (final MapEntry(:key, :value) in TvIcons.menuChoices.entries)
            TvChoice(value: key, label: i18n('tv_icon_$key'), icon: value),
        ],
      );
      if (value == null) return;
      await settings.set(Settings.tvMenuIcons, [
        for (final pair in icons)
          if (!pair.startsWith('${pane.name}:')) pair,
        if (value.isNotEmpty) '${pane.name}:$value',
      ]);
    }

    return TvSettingsScaffold(
      pageKey: const ValueKey('tv-settings-page-menu-icons'),
      title: '${i18n('tv_menu_icons')} · ${i18n(activeMode.labelKey)}',
      child: TvSettingsColumn(
        children: [
          TvSettingsGroup(
            children: [
              for (final pane in TvPane.orderOf(watchSetting(ref, Settings.tvMenuOrder), mode: activeMode))
                TvSettingsRow(
                  id: 'icon-${pane.name}',
                  icon: pane.iconIn(icons),
                  title: i18n(pane.labelKey),
                  subtitle: chosen(pane) == null ? i18n('tv_menu_icon_default') : null,
                  trailing: (context, focused) =>
                      Icon(TvIcons.chevron, size: scale.pxTextCapped(22, maxScale: 1.15), color: palette.textSecondary),
                  onTap: () => unawaited(pick(pane)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
