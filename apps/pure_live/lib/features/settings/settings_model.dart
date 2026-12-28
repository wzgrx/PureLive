import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_path.dart';

/// The four navigation groups of the v6.0 4-Group × 12-Entry Settings IA.
enum SettingsNavGroup {
  /// Group 1: Appearance & theme, navigation & layout.
  interface('settings_nav_group_appearance'),

  /// Group 2: Playback & decoding, danmaku & filters, recording.
  playback('settings_nav_group_playback'),

  /// Group 3: Platform accounts, platforms & refresh, IPTV sources.
  sources('settings_nav_group_sources'),

  /// Group 4: Backup & sync, remote & cast, general & network, about & updates.
  system('settings_nav_group_system');

  new(this.titleKey);

  /// The group header translation key.
  final String titleKey;

  /// The top-level settings entries belonging to this group, in display order.
  List<SettingsCategory> get categories => [
    for (final category in SettingsCategory.values)
      if (category.group == this) category,
  ];
}

/// The fourteen top-level entries of the v6.1 4-Group × 14-Entry Settings IA.
enum SettingsCategory {
  /// 1. Theme, pure-black OLED, colors, fonts, cards, custom bg, native loaders.
  appearance(
    SettingsNavGroup.interface,
    'settings_cat_appearance',
    'settings_cat_appearance_desc',
    AppIcons.settingsAppearance,
  ),

  /// 2. Home bottom bar / desktop rail, MultiView entry, list pagination.
  navigation(
    SettingsNavGroup.interface,
    'settings_cat_navigation',
    'settings_cat_navigation_desc',
    AppIcons.settingsNavigation,
  ),

  /// 3. Quality, desktop split pickers, fit, mini-window/bg, MPV kernel, HUD.
  playback(SettingsNavGroup.playback, 'settings_cat_playback', 'settings_cat_playback_desc', AppIcons.settingsVideo),

  /// 4. Canonical 1-tap Danmaku, live preview, presets, shield, PiP, local interaction.
  danmaku(
    SettingsNavGroup.playback,
    'settings_cat_danmaku',
    'settings_cat_danmaku_desc',
    AppIcons.settingsDanmakuStyle,
  ),

  /// 5. Live bilingual captions, danmaku/chat translation, tiered offline & cloud engines.
  liveTranslation(
    SettingsNavGroup.playback,
    'settings_cat_live_translation',
    'settings_cat_live_translation_desc',
    AppIcons.settingsLanguage,
    rootRoute: RoutePath.kLiveTranslation,
  ),

  /// 6. Recording settings (22/22 controls, Basic + collapsible Advanced).
  recording(
    SettingsNavGroup.playback,
    'settings_cat_recording',
    'settings_cat_recording_desc',
    AppIcons.settingsRecording,
    rootRoute: RoutePath.kRecordSettings,
  ),

  /// 7. Platform accounts (Bilibili QR/multi-account, Douyu, Huya, etc.).
  accounts(
    SettingsNavGroup.sources,
    'settings_cat_accounts',
    'settings_cat_accounts_desc',
    AppIcons.platformAccounts,
    rootRoute: RoutePath.kSettingsAccount,
  ),

  /// 8. Platform display/order, preferred platform, refresh, live alerts, tags, audience.
  platforms(
    SettingsNavGroup.sources,
    'settings_cat_platforms',
    'settings_cat_platforms_desc',
    AppIcons.settingsPlatforms,
  ),

  /// 9. IPTV playlists, EPG guides, and source synchronization.
  iptv(
    SettingsNavGroup.sources,
    'settings_cat_iptv',
    'settings_cat_iptv_desc',
    AppIcons.settingsIptv,
    rootRoute: RoutePath.kIptv,
  ),

  /// 10. Built-in zero-TUN VPN subscriptions (V2Ray/Clash/sing-box) & auto best-node routing.
  proxyVpn(
    SettingsNavGroup.system,
    'settings_cat_proxy_vpn',
    'settings_cat_proxy_vpn_desc',
    AppIcons.settingsAppProxy,
    rootRoute: RoutePath.kProxySubscriptions,
  ),

  /// 11. Unified WebDAV cloud sync, LAN device sync, TV sync, local backup/restore.
  backupSync(
    SettingsNavGroup.system,
    'settings_cat_backup_sync',
    'settings_cat_backup_sync_desc',
    AppIcons.settingsBackup,
    rootRoute: RoutePath.kBackup,
  ),

  /// 12. Rebuilt 3×3 LAN playback remote & screen mirroring.
  remoteCast(
    SettingsNavGroup.system,
    'settings_cat_remote_cast',
    'settings_cat_remote_cast_desc',
    AppIcons.cast,
    rootRoute: RoutePath.kPlaybackRemote,
  ),

  /// 13. Refresh rate, manual proxy, timer, clipboard, cache, diagnostics.
  general(SettingsNavGroup.system, 'settings_cat_general', 'settings_cat_general_desc', AppIcons.settingsGeneral),

  /// 14. Current version, auto/manual online update, release history, licences.
  about(
    SettingsNavGroup.system,
    'settings_cat_about',
    'settings_cat_about_desc',
    AppIcons.about,
    rootRoute: RoutePath.kAbout,
  );

  new(this.group, this.titleKey, this.descriptionKey, this.icon, {this.rootRoute});

  /// Parent navigation group (`1`..`4`).
  final SettingsNavGroup group;

  /// Top-level entry title translation key.
  final String titleKey;

  /// Concise 1-line summary key for the mobile overview.
  final String descriptionKey;

  /// Leading Remix icon.
  final IconData icon;

  /// Optional standalone route whose page renders directly as this entry root.
  final String? rootRoute;

  /// Resolves [name] from a [SettingsCategory], legacy [SettingsDomain], or
  /// legacy [SettingsSection] (enum or string) so old deep links never break.
  static SettingsCategory? byName(Object? name) {
    if (name is SettingsCategory) return name;
    if (name is SettingsSection) return name.category;
    if (name is SettingsDomain) return name.category;
    if (name is String) {
      if (values.asNameMap()[name] case final category?) return category;
      if (SettingsSection.byName(name) case final section?) return section.category;
      if (SettingsDomain.values.asNameMap()[name] case final domain?) return domain.category;
    }
    return null;
  }
}

/// Legacy six-domain routing alias retained for backward compatibility with
/// Wave 3 deep-link arguments; maps each domain cleanly onto [SettingsCategory].
enum SettingsDomain {
  /// Appearance & theme.
  appearance(SettingsCategory.appearance),

  /// Platforms & refresh.
  sources(SettingsCategory.platforms),

  /// Playback & decoding.
  playback(SettingsCategory.playback),

  /// Recording settings.
  recording(SettingsCategory.recording),

  /// Unified backup & sync.
  connect(SettingsCategory.backupSync),

  /// General & network.
  general(SettingsCategory.general);

  new(this.category);

  /// Target top-level entry in the 4-Group × 12-Entry Settings IA.
  final SettingsCategory category;

  /// Title translation key delegated to [category].
  String get titleKey => category.titleKey;

  /// Description translation key delegated to [category].
  String get descriptionKey => category.descriptionKey;

  /// Leading Remix icon delegated to [category].
  IconData get icon => category.icon;

  /// Resolves [name] from a [SettingsDomain], domain name, or legacy
  /// [SettingsSection] / section name so old callers keep working.
  static SettingsDomain? byName(Object? name) {
    if (name is SettingsDomain) return name;
    if (name is SettingsSection) return name.domain;
    if (name is String) {
      if (values.asNameMap()[name] case final domain?) return domain;
      if (SettingsSection.byName(name) case final section?) return section.domain;
    }
    return null;
  }
}

/// Progressive disclosure tier for settings rows and groups.
enum SettingsTier {
  /// Default visible essentials.
  basic,

  /// Expert or power-user controls folded inside a collapsible disclosure.
  advanced,
}

/// The five groups of the settings overview (U.6a c2; retained for TV settings
/// and legacy test compatibility).
enum SettingsArea {
  /// Appearance and navigation.
  interface('settings_area_interface'),

  /// Platforms, refresh, IPTV.
  sources('settings_area_sources'),

  /// Video, danmaku, floating-window danmaku, player, recording.
  playback('settings_area_playback'),

  /// General, network, local interaction.
  general('settings_area_general'),

  /// Cache, backup, configuration preview.
  data('settings_area_data');

  new(this.titleKey);

  /// The group title's translation key.
  final String titleKey;
}

/// The settings pages: retained intact for legacy route deep links, TV
/// settings, and catalog grouping while mapped onto [SettingsCategory].
enum SettingsSection {
  /// Theme, colours, loading animation, cards, spacing, language, fonts.
  appearance(
    SettingsArea.interface,
    SettingsDomain.appearance,
    SettingsCategory.appearance,
    'settings_appearance',
    'settings_appearance_desc',
    AppIcons.settingsAppearance,
  ),

  /// The bottom navigation bar / desktop rail, MultiView entry, and list paging.
  navigation(
    SettingsArea.interface,
    SettingsDomain.appearance,
    SettingsCategory.navigation,
    'navigation_display_settings',
    'settings_navigation_desc',
    AppIcons.settingsNavigation,
  ),

  /// Platforms, display order, preferred platform, tags, audience metrics.
  platforms(
    SettingsArea.sources,
    SettingsDomain.sources,
    SettingsCategory.platforms,
    'platform_settings',
    'settings_platforms_desc',
    AppIcons.settingsPlatforms,
  ),

  /// Follow and cover refresh, live alerts.
  refresh(
    SettingsArea.sources,
    SettingsDomain.sources,
    SettingsCategory.platforms,
    'refresh_settings',
    'refresh_settings_subtitle',
    AppIcons.settingsRefresh,
  ),

  /// IPTV sources.
  iptv(
    SettingsArea.sources,
    SettingsDomain.sources,
    SettingsCategory.iptv,
    'iptv_settings',
    'manage_iptv_sources',
    AppIcons.settingsIptv,
    route: RoutePath.kIptv,
  ),

  /// Video playback.
  video(
    SettingsArea.playback,
    SettingsDomain.playback,
    SettingsCategory.playback,
    'video',
    'settings_video_desc',
    AppIcons.settingsVideo,
  ),

  /// Danmaku (canonical top-level entry).
  danmaku(
    SettingsArea.playback,
    SettingsDomain.playback,
    SettingsCategory.danmaku,
    'settings_section_danmaku',
    'settings_danmaku_desc',
    AppIcons.settingsDanmakuStyle,
  ),

  /// Danmaku of the floating windows (nested subpage under Danmaku).
  pipDanmaku(
    SettingsArea.playback,
    SettingsDomain.playback,
    SettingsCategory.danmaku,
    'pip_danmaku',
    'settings_pip_danmaku_page_desc',
    AppIcons.settingsPipDanmaku,
  ),

  /// The player and decoding.
  playerKernel(
    SettingsArea.playback,
    SettingsDomain.playback,
    SettingsCategory.playback,
    'player_kernel',
    'settings_player_kernel_desc',
    AppIcons.settingsPlayerKernel,
  ),

  /// Recording settings.
  recording(
    SettingsArea.playback,
    SettingsDomain.recording,
    SettingsCategory.recording,
    'settings_section_recording',
    'settings_recording_desc',
    AppIcons.settingsRecording,
    route: RoutePath.kRecordSettings,
  ),

  /// Refresh rate, start-up, window, exit timer, clipboard, diagnostics.
  general(
    SettingsArea.general,
    SettingsDomain.general,
    SettingsCategory.general,
    'general',
    'settings_general_desc',
    AppIcons.settingsGeneral,
  ),

  /// Network proxies.
  network(
    SettingsArea.general,
    SettingsDomain.general,
    SettingsCategory.general,
    'custom_network_proxy',
    'custom_network_proxy_desc',
    AppIcons.settingsNetwork,
  ),

  /// Paired local-network playback remote & screen mirroring.
  playbackRemote(
    SettingsArea.general,
    SettingsDomain.connect,
    SettingsCategory.remoteCast,
    'remote_control_title',
    'remote_control_settings_desc',
    AppIcons.deviceSync,
    route: RoutePath.kPlaybackRemote,
  ),

  /// Local interaction (nested under Danmaku & Filters).
  localInteraction(
    SettingsArea.general,
    SettingsDomain.playback,
    SettingsCategory.danmaku,
    'local_interaction_title',
    'local_interaction_settings_desc',
    AppIcons.settingsLocalInteraction,
    route: RoutePath.kLocalInteraction,
  ),

  /// Cache and storage.
  cache(
    SettingsArea.data,
    SettingsDomain.general,
    SettingsCategory.general,
    'cache_and_data',
    'settings_cache_desc',
    AppIcons.settingsCache,
  ),

  /// Unified backup & sync (WebDAV, LAN device sync, local backup/restore).
  backup(
    SettingsArea.data,
    SettingsDomain.connect,
    SettingsCategory.backupSync,
    'backup_recover',
    'settings_backup_page_desc',
    AppIcons.settingsBackup,
    route: RoutePath.kBackup,
  ),

  /// The local configuration, read only (Diagnostics subpage).
  configPreview(
    SettingsArea.data,
    SettingsDomain.general,
    SettingsCategory.general,
    'settings_config_preview',
    'settings_config_preview_local_desc',
    AppIcons.settingsConfigPreview,
  ),

  /// The log (Diagnostics subpage).
  log(
    SettingsArea.data,
    SettingsDomain.general,
    SettingsCategory.general,
    'log_manage',
    'settings_log_desc',
    AppIcons.settingsLog,
    route: RoutePath.kLogs,
  );

  new(this.area, this.domain, this.category, this.titleKey, this.descriptionKey, this.icon, {this.route});

  /// The legacy overview group it is in (used by TV compatibility tests).
  final SettingsArea area;

  /// The legacy 6-domain mapping retained for compatibility.
  final SettingsDomain domain;

  /// The v6.0 4×12 top-level entry it belongs to.
  final SettingsCategory category;

  /// The title's translation key.
  final String titleKey;

  /// The explanation's translation key.
  final String descriptionKey;

  /// The Remix icon for this section.
  final IconData? icon;

  /// Another route of the app that is this page.
  final String? route;

  /// The section named [name] (route arguments), or null.
  static SettingsSection? byName(Object? name) => switch (name) {
    final SettingsSection section => section,
    final String text => values.asNameMap()[text],
    _ => null,
  };
}

/// A page inside a settings page (opened from one of its rows) whose rows
/// are in the catalogue too, so search finds them.
enum SettingsSubpage {
  /// Unified list pagination (desktop pager + favorites paging, under Navigation & Layout).
  paging(SettingsSection.navigation, 'page_settings'),

  /// Portrait streams (opened from Playback & Decoding).
  portrait(SettingsSection.video, 'portrait_live_settings'),

  /// Audience counts and ranking (opened from Platforms & Refresh).
  audience(SettingsSection.platforms, 'audience_metric_settings'),

  /// Background play: this phone's checks and the vendor's pages (Android).
  backgroundPlay(SettingsSection.video, 'background_play_settings'),

  /// Advanced diagnostics: logs + local config JSON preview (under General & Network).
  diagnostics(SettingsSection.general, 'settings_diagnostics_title');

  new(this.section, this.titleKey);

  /// The page it opens from.
  final SettingsSection section;

  /// Its title's translation key.
  final String titleKey;
}

/// What the page knows about where it runs: rows only for one platform
/// (Android's background play, Windows' window size, the pager of
/// computers, TV-only hardware flags) are left out elsewhere.
@immutable
final class SettingsEnv {
  /// Creates the environment.
  const new({required this.platform, this.fastDisplay = false, this.isTelevision = false});

  /// The environment of this device: [defaultTargetPlatform], whether a
  /// display refreshes faster than 60 Hz, and whether it runs in TV mode.
  factory current({bool isTelevision = false}) => SettingsEnv(
    platform: defaultTargetPlatform,
    fastDisplay: WidgetsBinding.instance.platformDispatcher.displays.any((display) => display.refreshRate > 61),
    isTelevision: isTelevision,
  );

  /// The operating system.
  final TargetPlatform platform;

  /// A display above 60 Hz (an iPhone or iPad with ProMotion).
  final bool fastDisplay;

  /// Whether the app is currently targeting Android TV / TV UI mode.
  final bool isTelevision;

  /// Android.
  bool get isAndroid => platform == TargetPlatform.android;

  /// iOS.
  bool get isIOS => platform == TargetPlatform.iOS;

  /// Windows.
  bool get isWindows => platform == TargetPlatform.windows;

  /// Linux.
  bool get isLinux => platform == TargetPlatform.linux;

  /// A phone or tablet OS.
  bool get isMobile => platform == TargetPlatform.android || platform == TargetPlatform.iOS;

  /// Linux or macOS.
  bool get isOtherDesktop => platform == TargetPlatform.linux || platform == TargetPlatform.macOS;

  /// Android or Windows (the display-mode channel exists there), and iPhones
  /// and iPads with ProMotion (U.17a).
  bool get hasRefreshRate => isAndroid || isWindows || (isIOS && fastDisplay);
}

bool _always(SettingsEnv env) => true;

/// One row of the settings: where it lives, how it is found by search and
/// how it is drawn.
@immutable
final class SettingsEntry {
  /// Creates an entry.
  const new({
    required this.id,
    required this.section,
    required this.group,
    required this.title,
    required this.build,
    this.subpage,
    this.description,
    this.keywords = const [],
    this.settings = const [],
    this.when = _always,
    this.opens = false,
    this.tier = SettingsTier.basic,
    this.searchOnly = false,
    this.searchIcon,
    this.searchRoute,
    this.searchRouteArgs,
    this.searchPage,
    this.categoryOverride,
    this.domainOverride,
  });

  /// Unique id; the row's key is `settings-entry-<id>`.
  final String id;

  /// The page it is on.
  final SettingsSection section;

  /// Optional explicit 4×12 category override (for cross-section search descriptors).
  final SettingsCategory? categoryOverride;

  /// Optional legacy domain override.
  final SettingsDomain? domainOverride;

  /// The sub-page of [section] it is on, or null.
  final SettingsSubpage? subpage;

  /// The translation key of its group title.
  final String group;

  /// The title's translation key.
  final String title;

  /// The explanation's translation key.
  final String? description;

  /// More words that find it (both languages, as written).
  final List<String> keywords;

  /// The stored settings it changes.
  final List<Setting<Object>> settings;

  /// Whether it applies to [SettingsEnv].
  final bool Function(SettingsEnv env) when;

  /// Whether a tap opens another page (in search results such a row goes to
  /// its page instead, U.6a c8).
  final bool opens;

  /// Whether this entry belongs to the Basic or collapsible Advanced tier.
  final SettingsTier tier;

  /// True for searchable metadata descriptors of custom-rendered pages
  /// (`RecordSettingsPage`, `CustomBackgroundPage`, `AccountPage`, etc.) so
  /// they appear in Search without duplicating custom-page widgets.
  final bool searchOnly;

  /// Leading Remix icon used by search descriptors.
  final IconData? searchIcon;

  /// Optional route opened when tapped from Search.
  final String? searchRoute;

  /// Optional route arguments when opening [searchRoute] from Search.
  final Object? searchRouteArgs;

  /// Optional subpage widget opened when tapped from Search.
  final WidgetBuilder? searchPage;

  /// Draws the row.
  final Widget Function(BuildContext context, SettingsEntry entry) build;

  /// Resolved 4×12 top-level category of this entry.
  SettingsCategory get category => categoryOverride ?? domainOverride?.category ?? section.category;

  /// Resolved legacy domain of this entry.
  SettingsDomain get domain => domainOverride ?? section.domain;

  /// The key of the drawn row.
  ValueKey<String> get rowKey => ValueKey('settings-entry-$id');

  /// The translated title.
  String get titleText => i18n(title);

  /// The translated explanation, or null.
  String? get descriptionText => switch (description) {
    final key? => i18n(key),
    null => null,
  };

  /// "分组 › 条目 › 小节" (matching the 4-Group × 12-Entry Settings hierarchy).
  String get crumb {
    final navGroupTitle = i18n(category.group.titleKey);
    final categoryTitle = i18n(category.titleKey);
    final subpageTitle = subpage == null ? null : i18n(subpage!.titleKey);
    final hasGroup = !group.startsWith('_') && group.isNotEmpty;
    final groupTitle = hasGroup ? i18n(group) : null;
    final parts = <String>[
      navGroupTitle,
      if (categoryTitle != navGroupTitle) categoryTitle,
      if (subpageTitle != null && subpageTitle != categoryTitle) subpageTitle,
      if (groupTitle != null &&
          groupTitle != navGroupTitle &&
          groupTitle != categoryTitle &&
          groupTitle != subpageTitle)
        groupTitle,
    ];
    return parts.join(' › ');
  }

  /// Whether [query] (lower case, trimmed, not empty) finds this entry.
  /// Filters `_`-prefixed internal untitled group keys out of search tokens.
  bool matches(String query) {
    final words = [
      titleText,
      ?descriptionText,
      ...keywords,
      if (!group.startsWith('_') && group.isNotEmpty) i18n(group),
      i18n(section.titleKey),
      i18n(category.titleKey),
      i18n(category.group.titleKey),
      if (subpage case final sub?) i18n(sub.titleKey),
    ];
    return words.any((word) => word.toLowerCase().contains(query));
  }
}

/// The lower-case words of [query].
List<String> searchWords(String query) =>
    query.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

/// The entries found by [query] in [entries], in catalogue order; nothing
/// for a blank query. Every word of the query must match (so "弹幕 速度"
/// finds the danmaku speed).
List<SettingsEntry> searchSettings(Iterable<SettingsEntry> entries, String query) {
  final words = searchWords(query);
  if (words.isEmpty) return const [];
  return [
    for (final entry in entries)
      if (words.every(entry.matches)) entry,
  ];
}

/// The non-search-only entries of [section] (or of its [subpage]) that apply
/// to [env], grouped by their group title in catalogue order.
List<(String group, List<SettingsEntry> entries)> groupsOf(
  Iterable<SettingsEntry> entries,
  SettingsSection section,
  SettingsEnv env, {
  SettingsSubpage? subpage,
  SettingsTier? tier,
}) {
  final groups = <String, List<SettingsEntry>>{};
  for (final entry in entries) {
    if (entry.searchOnly || entry.section != section || entry.subpage != subpage || !entry.when(env)) continue;
    if (tier != null && entry.tier != tier) continue;
    groups.putIfAbsent(entry.group, () => []).add(entry);
  }
  return [for (final MapEntry(:key, :value) in groups.entries) (key, value)];
}

/// Groups all non-search-only entries belonging to [sections] for [env]
/// (filtered by optional [tier]).
List<(String group, List<SettingsEntry> entries)> groupsOfSections(
  Iterable<SettingsEntry> entries,
  Iterable<SettingsSection> sections,
  SettingsEnv env, {
  SettingsTier? tier,
}) {
  final allowed = sections.toSet();
  final groups = <String, List<SettingsEntry>>{};
  for (final entry in entries) {
    if (entry.searchOnly || entry.subpage != null || !allowed.contains(entry.section) || !entry.when(env)) continue;
    if (tier != null && entry.tier != tier) continue;
    groups.putIfAbsent(entry.group, () => []).add(entry);
  }
  return [for (final MapEntry(:key, :value) in groups.entries) (key, value)];
}
