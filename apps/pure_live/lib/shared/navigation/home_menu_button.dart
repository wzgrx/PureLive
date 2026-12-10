import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';

/// The entries of the app menu ([MenuButton]) in their order (U.3a c3: the
/// watch history moved to "more").
enum AppMenuItem {
  /// Settings.
  settings(AppIcons.settings, 'settings_title'),

  /// About.
  about(AppIcons.about, 'about'),

  /// Backup and restore.
  backup(AppIcons.backup, 'backup_recover'),

  /// An independent player window (a desktop that opens windows, with the
  /// setting on; U.13 c12).
  newWindow(AppIcons.newPlayerWindow, 'open_new_window');

  new(this.icon, this.labelKey);

  /// The icon.
  final IconData icon;

  /// The label's translation key.
  final String labelKey;
}

/// The app menu's entries; [newWindow] where the desktop opens windows and
/// the setting "新建独立播放窗口" is on (U.13 c12). Redundant About/Backup
/// shortcuts live cleanly under Settings in v6.0.
List<AppMenuItem> appMenuItems({required bool newWindow}) => [
  AppMenuItem.settings,
  if (newWindow) AppMenuItem.newWindow,
];

enum _HomeMenuExtra { replay }

/// The 2-section home menu at the top left of phone / narrow-window tabs
/// (`AppAnchoredMenu`, BR-016): Section 1 holds browse & utility shortcuts
/// (Watch History, Link Parser, Multiview, Live Replays); Section 2 holds
/// system entries (Settings, and desktop New Player Window when enabled).
class MenuButton extends ConsumerWidget {
  /// Creates the button.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final newWindow = DesktopWindow.canOpenNewWindow && watchSetting(ref, Settings.enableNewWindowPlay);
    final multiView = watchSetting(ref, Settings.enableMultiView);
    final tools = [
      for (final action in homeActions(multiView: multiView))
        if (action != HomeAction.search) action,
    ];
    final system = appMenuItems(newWindow: newWindow);
    return AppMenuButton<Object>(
      key: const ValueKey('home-menu'),
      tooltip: i18n('menu'),
      icon: const Icon(AppIcons.appMenu),
      entries: () => [
        for (var i = 0; i < tools.length; i++)
          AppMenuEntry<Object>(
            key: ValueKey('home-menu-${tools[i].name}'),
            value: tools[i],
            sectionTitle: i == 0 ? i18n('settings_group_discover') : null,
            icon: tools[i].icon,
            label: i18n(tools[i].labelKey),
          ),
        AppMenuEntry<Object>(
          key: const ValueKey('home-menu-replay'),
          value: _HomeMenuExtra.replay,
          sectionTitle: tools.isEmpty ? i18n('settings_group_discover') : null,
          icon: AppIcons.vodCatalog,
          label: i18n('replay_title'),
        ),
        for (var i = 0; i < system.length; i++)
          AppMenuEntry<Object>(
            key: ValueKey('home-menu-${system[i].name}'),
            value: system[i],
            divider: i == 0,
            sectionTitle: i == 0 ? i18n('local_danmaku_font_system') : null,
            icon: system[i].icon,
            label: i18n(system[i].labelKey),
          ),
      ],
      onSelected: (entry) {
        if (entry case final HomeAction action) unawaited(action.run());
        if (entry == _HomeMenuExtra.replay) unawaited(AppNavigator.toNamed<void>(RoutePath.kReplayArchives));
        if (entry case final AppMenuItem item) unawaited(_run(ref, item));
      },
    );
  }

  static Future<void> _run(WidgetRef ref, AppMenuItem item) async {
    switch (item) {
      case AppMenuItem.settings:
        await AppNavigator.toNamed<void>(RoutePath.kSettings);
      case AppMenuItem.about:
        await AppNavigator.toNamed<void>(RoutePath.kAbout);
      case AppMenuItem.backup:
        await AppNavigator.toNamed<void>(RoutePath.kBackup);
      case AppMenuItem.newWindow:
        // A new home window over the same data (U.13 c14).
        await DesktopWindow.openNewWindow();
    }
  }
}

/// The ways to find a room that every home layout offers, in their order
/// (U.3a c4, U.3b c4): search is always one tap away in the phone AppBar and
/// on the rail; the rest sit in the 2-section home menu on phones and in the
/// rail utility section on tablets/desktops.
enum HomeAction {
  /// Search rooms.
  search(AppIcons.search, 'search_live', 'tv_icon_search'),

  /// The watch history (U.5c Z1: "观看记录").
  history(AppIcons.watchHistory, 'watch_history', 'tv_icon_history'),

  /// Open a shared link (U.3a c5: "链接解析" everywhere).
  openLink(AppIcons.openLink, 'toolbox_title', 'tv_icon_link'),

  /// Multi-view (when the setting is on).
  multiview(AppIcons.multiview, 'multiview_title', 'multiview_title');

  new(this.icon, this.labelKey, this.shortLabelKey);

  /// The icon.
  final IconData icon;

  /// The label's translation key.
  final String labelKey;

  /// Concise label key for the collapsed 88 px side rail.
  final String shortLabelKey;

  /// Opens its page.
  Future<void> run() => switch (this) {
    HomeAction.search => AppNavigator.toNamed<void>(RoutePath.kSearch),
    HomeAction.history => AppNavigator.toNamed<void>(RoutePath.kHistory),
    HomeAction.openLink => AppNavigator.toNamed<void>(RoutePath.kToolbox),
    HomeAction.multiview => AppNavigator.toMultiview(),
  };
}

/// The home actions shown with [multiView] on or off.
List<HomeAction> homeActions({required bool multiView}) => [
  for (final action in HomeAction.values)
    if (action != HomeAction.multiview || multiView) action,
];

/// Top-right action on phone / narrow home tabs (BR-016, BR-018): always
/// restores one-tap Search (`🔍`) without adding a duplicate `⋮` overflow
/// menu beside the top-left `☰` menu.
class CommonAppBarActions extends StatelessWidget {
  /// Creates the action button.
  const new({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: AppSpacing.xxs),
    child: IconButton(
      key: const ValueKey('home-search'),
      tooltip: i18n(HomeAction.search.labelKey),
      onPressed: () => unawaited(HomeAction.search.run()),
      icon: const Icon(AppIcons.search),
    ),
  );
}
