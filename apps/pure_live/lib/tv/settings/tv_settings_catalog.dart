import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/tv/home/tv_home_page.dart';
import 'package:pure_live/tv/settings/tv_menu_settings_page.dart';
import 'package:pure_live/tv/settings/tv_platform_settings_page.dart';
import 'package:pure_live/tv/settings/tv_settings_section_page.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_nav_item.dart';
import 'package:pure_live/tv/widgets/tv_page_header.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';

/// Sections of the phone overview omitted on TV (no floating PiP windows).
const Set<SettingsSection> tvHiddenSettingsSections = {SettingsSection.pipDanmaku};

/// The 6 curated TV settings categories (`TV-085`, `TV-086`, Sheet 12).
enum TvSettingsCategory {
  /// Interface, wallpaper, brand color, language, typography.
  appearance('tv_settings_cat_appearance', AppIcons.settingsAppearance),

  /// Side rail, platform display, refresh, IPTV, tags.
  navigation('tv_settings_cat_navigation', TvIcons.menuExpand),

  /// TV playback quality/fit/audio/rewind, decoder kernel, recording.
  playback('tv_settings_cat_playback', AppIcons.settingsVideo),

  /// TV-native danmaku rendering, chat feed, and blocklist.
  danmaku('tv_settings_cat_danmaku', TvIcons.danmakuOn),

  /// Platform accounts, WebDAV, LAN sync, LAN playback remote, local backup.
  accountSync('tv_settings_cat_account_sync', AppIcons.deviceSync),

  /// General, proxy, local interaction, cache, config preview, logs, updates, about.
  system('tv_settings_cat_system', AppIcons.settingsGeneral);

  new(this.titleKey, this.icon);

  /// Localized category title key.
  final String titleKey;

  /// Leading Remix icon.
  final IconData icon;
}

/// Curated 6-Category 2-Pane TV Settings (`TV-085`, `TV-086`, Sheet 12).
///
/// Left pane lists the 6 TV categories (`TvNavItem`); Right pane displays the
/// selected category's native TV controls immediately with clean Left/Right
/// D-pad traversal and zero mobile-only settings leaks.
class TvSettingsCatalog extends ConsumerStatefulWidget {
  /// Creates the 2-pane settings view.
  const new({super.key});

  @override
  ConsumerState<TvSettingsCatalog> createState() => _TvSettingsCatalogState();
}

class _TvSettingsCatalogState extends ConsumerState<TvSettingsCatalog> {
  TvSettingsCategory _category = TvSettingsCategory.appearance;
  final Map<TvSettingsCategory, FocusNode> _catNodes = {
    for (final cat in TvSettingsCategory.values) cat: FocusNode(debugLabel: 'tv settings cat ${cat.name}'),
  };
  final FocusScopeNode _detailScope = FocusScopeNode(debugLabel: 'tv settings detail');
  final ScrollController _detailScroll = ScrollController();

  @override
  void dispose() {
    for (final node in _catNodes.values) {
      node.dispose();
    }
    _detailScope.dispose();
    _detailScroll.dispose();
    super.dispose();
  }

  void _selectCategory(TvSettingsCategory category, {bool jumpToDetail = false}) {
    final changed = _category != category;
    if (changed) {
      setState(() => _category = category);
      if (_detailScroll.hasClients) _detailScroll.jumpTo(0);
    }
    if (jumpToDetail) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focusDetailFirst();
      });
    }
  }

  void _focusDetailFirst() {
    for (final node in _detailScope.traversalDescendants) {
      if (node is! FocusScopeNode && node.canRequestFocus && node.context != null) {
        node.requestFocus();
        return;
      }
    }
  }

  void _focusCurrentCategory() {
    _catNodes[_category]?.requestFocus();
  }

  KeyEventResult _categoryKey(int index, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      if (index == 0) return KeyEventResult.handled;
      final prev = TvSettingsCategory.values[index - 1];
      _selectCategory(prev);
      _catNodes[prev]?.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (index + 1 >= TvSettingsCategory.values.length) return KeyEventResult.handled;
      final next = TvSettingsCategory.values[index + 1];
      _selectCategory(next);
      _catNodes[next]?.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _focusDetailFirst();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _detailKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _focusCurrentCategory();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildDetail(BuildContext context) => switch (_category) {
    TvSettingsCategory.appearance => SingleChildScrollView(
      key: const ValueKey('tv-settings-detail-appearance'),
      controller: _detailScroll,
      child: const TvAppearanceSettingsBody(),
    ),
    TvSettingsCategory.navigation => SingleChildScrollView(
      key: const ValueKey('tv-settings-detail-navigation'),
      controller: _detailScroll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TvSettingsGroup(
            title: i18n('tv_settings_cat_navigation'),
            children: [
              TvLinkRow(
                id: 'section-navigation',
                icon: SettingsSection.navigation.icon,
                title: i18n(SettingsSection.navigation.titleKey),
                subtitle: i18n(tvSectionDescriptions[SettingsSection.navigation]!),
                onTap: () => openTvSettingsSection(context, SettingsSection.navigation),
              ),
              TvLinkRow(
                id: 'section-platforms',
                icon: SettingsSection.platforms.icon,
                title: i18n('platform_display'),
                subtitle: i18n(SettingsSection.platforms.descriptionKey),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    settings: const RouteSettings(name: 'tv-settings-platforms'),
                    builder: (_) => const TvPlatformSettingsPage(),
                  ),
                ),
              ),
              TvLinkRow(
                id: 'section-platforms-more',
                icon: AppIcons.settingsPlatforms,
                title: i18n(SettingsSection.platforms.titleKey),
                subtitle: i18n(SettingsSection.platforms.descriptionKey),
                onTap: () => openTvSettingsSection(context, SettingsSection.platforms),
              ),
              TvLinkRow(
                id: 'section-refresh',
                icon: SettingsSection.refresh.icon,
                title: i18n(SettingsSection.refresh.titleKey),
                subtitle: i18n(SettingsSection.refresh.descriptionKey),
                onTap: () => openTvSettingsSection(context, SettingsSection.refresh),
              ),
              TvLinkRow(
                id: 'section-iptv',
                icon: SettingsSection.iptv.icon,
                title: i18n(SettingsSection.iptv.titleKey),
                subtitle: i18n(SettingsSection.iptv.descriptionKey),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kIptv)),
              ),
              TvLinkRow(
                id: 'tags',
                icon: TvIcons.tags,
                title: i18n('tag_management'),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kSettingsTags)),
              ),
            ],
          ),
        ],
      ),
    ),
    TvSettingsCategory.playback => SingleChildScrollView(
      key: const ValueKey('tv-settings-detail-playback'),
      controller: _detailScroll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const TvPlaybackSettingsBody(),
          TvSettingsGroup(
            title: i18n('player_kernel'),
            children: [
              TvLinkRow(
                id: 'section-liveTranslation',
                icon: AppIcons.settingsLanguage,
                title: i18n('settings_cat_live_translation'),
                subtitle: i18n('settings_cat_live_translation_desc'),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kLiveTranslation)),
              ),
              TvLinkRow(
                id: 'section-playerKernel',
                icon: SettingsSection.playerKernel.icon,
                title: i18n(SettingsSection.playerKernel.titleKey),
                subtitle: i18n(SettingsSection.playerKernel.descriptionKey),
                onTap: () => openTvSettingsSection(context, SettingsSection.playerKernel),
              ),
              TvLinkRow(
                id: 'section-recording',
                icon: SettingsSection.recording.icon,
                title: i18n(SettingsSection.recording.titleKey),
                subtitle: i18n(SettingsSection.recording.descriptionKey),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kRecordSettings)),
              ),
            ],
          ),
        ],
      ),
    ),
    TvSettingsCategory.danmaku => const KeyedSubtree(
      key: ValueKey('tv-settings-detail-danmaku'),
      child: TvDanmakuSettingsBody(),
    ),
    TvSettingsCategory.accountSync => SingleChildScrollView(
      key: const ValueKey('tv-settings-detail-accountSync'),
      controller: _detailScroll,
      child: TvSettingsGroup(
        title: i18n('tv_settings_cat_account_sync'),
        children: [
          TvLinkRow(
            id: 'account',
            icon: TvIcons.videoMine,
            title: i18n('account_title'),
            subtitle: i18n('account_intro'),
            onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kMine)),
          ),
          TvLinkRow(
            id: 'webdav',
            icon: AppIcons.backup,
            title: i18n('webdav'),
            onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kWebDavPage)),
          ),
          TvLinkRow(
            id: 'remote-sync',
            icon: AppIcons.deviceSync,
            title: i18n('remote_sync'),
            onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kRemoteSync)),
          ),
          TvLinkRow(
            id: 'section-playbackRemote',
            icon: SettingsSection.playbackRemote.icon,
            title: i18n(SettingsSection.playbackRemote.titleKey),
            subtitle: i18n(SettingsSection.playbackRemote.descriptionKey),
            onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kPlaybackRemote)),
          ),
          TvLinkRow(
            id: 'section-backup',
            icon: SettingsSection.backup.icon,
            title: i18n(SettingsSection.backup.titleKey),
            subtitle: i18n(SettingsSection.backup.descriptionKey),
            onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kBackup)),
          ),
        ],
      ),
    ),
    TvSettingsCategory.system => SingleChildScrollView(
      key: const ValueKey('tv-settings-detail-system'),
      controller: _detailScroll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TvSettingsGroup(
            title: i18n('general'),
            children: [
              TvLinkRow(
                id: 'section-proxyVpn',
                icon: AppIcons.settingsAppProxy,
                title: i18n('settings_cat_proxy_vpn'),
                subtitle: i18n('settings_cat_proxy_vpn_desc'),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kProxySubscriptions)),
              ),
              TvLinkRow(
                id: 'section-general',
                icon: SettingsSection.general.icon,
                title: i18n(SettingsSection.general.titleKey),
                subtitle: i18n(SettingsSection.general.descriptionKey),
                onTap: () => openTvSettingsSection(context, SettingsSection.general),
              ),
              TvLinkRow(
                id: 'section-network',
                icon: SettingsSection.network.icon,
                title: i18n(SettingsSection.network.titleKey),
                subtitle: i18n(SettingsSection.network.descriptionKey),
                onTap: () => openTvSettingsSection(context, SettingsSection.network),
              ),
              TvLinkRow(
                id: 'section-localInteraction',
                icon: SettingsSection.localInteraction.icon,
                title: i18n(SettingsSection.localInteraction.titleKey),
                subtitle: i18n(SettingsSection.localInteraction.descriptionKey),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kLocalInteraction)),
              ),
              TvLinkRow(
                id: 'section-cache',
                icon: SettingsSection.cache.icon,
                title: i18n(SettingsSection.cache.titleKey),
                subtitle: i18n(SettingsSection.cache.descriptionKey),
                onTap: () => openTvSettingsSection(context, SettingsSection.cache),
              ),
            ],
          ),
          TvSettingsGroup(
            title: i18n('about'),
            children: [
              TvLinkRow(
                id: 'section-configPreview',
                icon: SettingsSection.configPreview.icon,
                title: i18n(SettingsSection.configPreview.titleKey),
                subtitle: i18n(SettingsSection.configPreview.descriptionKey),
                onTap: () => openTvSettingsSection(context, SettingsSection.configPreview),
              ),
              TvLinkRow(
                id: 'section-log',
                icon: SettingsSection.log.icon,
                title: i18n(SettingsSection.log.titleKey),
                subtitle: i18n(SettingsSection.log.descriptionKey),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kLogs)),
              ),
              TvLinkRow(
                id: 'version-check',
                icon: AppIcons.install,
                title: i18n('check_update'),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kVersionPage)),
              ),
              TvLinkRow(
                id: 'version-history',
                icon: TvIcons.menuHistory,
                title: i18n('version_history'),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kVersionHistory)),
              ),
              TvLinkRow(
                id: 'about',
                icon: AppIcons.about,
                title: i18n('about'),
                subtitle: i18n('tv_settings_about_desc'),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kAbout)),
              ),
            ],
          ),
        ],
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    final railWidth = scale.pxTextCapped(210, maxScale: 1.15);
    final standalone = TvHomeScope.maybeOf(context) == null;
    final content = Column(
      key: const ValueKey('tv-settings-catalog'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TvPageHeader(title: i18n('tv_menu_settings')),
        SizedBox(height: scale.px(12)),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: railWidth,
                child: ListView.builder(
                  key: const ValueKey('tv-settings-category-rail'),
                  padding: EdgeInsets.all(scale.px(TvOverscan.focusOutset)),
                  itemCount: TvSettingsCategory.values.length,
                  itemBuilder: (context, index) {
                    final cat = TvSettingsCategory.values[index];
                    return Padding(
                      padding: EdgeInsets.only(bottom: scale.px(4)),
                      child: TvNavItem(
                        key: ValueKey('tv-settings-cat-${cat.name}'),
                        focusNode: _catNodes[cat],
                        icon: cat.icon,
                        label: i18n(cat.titleKey),
                        selected: _category == cat,
                        onFocusChange: (focused) {
                          if (focused) _selectCategory(cat);
                        },
                        onKey: (node, event) => _categoryKey(index, event),
                        onTap: () => _selectCategory(cat, jumpToDetail: true),
                      ),
                    );
                  },
                ),
              ),
              Container(
                width: 1,
                margin: EdgeInsets.symmetric(horizontal: scale.px(16)),
                color: palette.outline.withValues(alpha: 0.45),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(scale.px(TvOverscan.focusOutset)),
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: _detailKey,
                    child: FocusScope(node: _detailScope, child: _buildDetail(context)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return standalone ? TvSafeArea(child: content) : content;
  }
}

/// The words under a section whose TV page differs from the phone's: "导航栏"
/// manages the TV's side rail, not the phone's bottom bar.
const Map<SettingsSection, String> tvSectionDescriptions = {SettingsSection.navigation: 'tv_settings_navigation_desc'};

/// Opens [section]: a page of the catalogue in its TV look, or the screen
/// that is the page (its route, or the TV-native settings screen for
/// navigation, danmaku, and configuration preview).
void openTvSettingsSection(BuildContext context, SettingsSection section) {
  if (section.route case final route?) {
    unawaited(AppNavigator.toNamed<void>(route));
    return;
  }
  if (section == SettingsSection.navigation) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'tv-settings-navigation'),
        builder: (context) => const TvMenuSettingsPage(),
      ),
    );
    return;
  }
  if (section == SettingsSection.danmaku) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'tv-settings-danmaku'),
        builder: (context) => const TvDanmakuSettingsPage(),
      ),
    );
    return;
  }
  if (section == SettingsSection.configPreview) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'tv-settings-configPreview'),
        builder: (context) => TvSettingsScaffold(
          title: i18n(section.titleKey),
          contentHasHeader: true,
          pageKey: const ValueKey('tv-settings-page-configPreview'),
          child: const ConfigPreviewPage(),
        ),
      ),
    );
    return;
  }
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: RouteSettings(name: 'tv-settings-${section.name}'),
      builder: (context) => TvSettingsSectionPage(section: section),
    ),
  );
}
