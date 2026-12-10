import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_path.dart';

/// The six top-level domains of the v6.0 Settings architecture (Wave 3,
/// Sheet 09, ST-001..ST-016).
enum SettingsDomain {
  /// D1: Theme, colors, fonts, cards, paging, navigation.
  appearance('D1', 'settings_domain_appearance', 'settings_domain_appearance_desc', AppIcons.settingsAppearance),

  /// D2: Platform accounts, display/order, refresh, IPTV, tags, audience.
  sources('D2', 'settings_domain_sources', 'settings_domain_sources_desc', AppIcons.settingsPlatforms),

  /// D3: Playback core, canonical Danmaku, PiP danmaku, decoder/MPV kernel.
  playback('D3', 'settings_domain_playback', 'settings_domain_playback_desc', AppIcons.settingsVideo),

  /// D4: Recording settings (22 controls, Basic + collapsible Advanced).
  recording('D4', 'settings_domain_recording', 'settings_domain_recording_desc', AppIcons.settingsRecording),

  /// D5: WebDAV cloud sync, LAN device sync, LAN playback remote & screen mirror.
  connect('D5', 'settings_domain_connect', 'settings_domain_connect_desc', AppIcons.deviceSync),

  /// D6: General, network proxy, local backup, cache, about/updates, diagnostics.
  general('D6', 'settings_domain_general', 'settings_domain_general_desc', AppIcons.settingsGeneral);

  new(this.code, this.titleKey, this.descriptionKey, this.icon);

  /// Short domain code (`D1`..`D6`).
  final String code;

  /// Domain title translation key.
  final String titleKey;

  /// Concise 1-line summary key for the 1-screen mobile overview.
  final String descriptionKey;

  /// Leading Remix icon.
  final IconData icon;

  /// Resolves [name] from a [SettingsDomain], domain name, or legacy
  /// [SettingsSection] / section name so old deep links never break.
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
/// settings, and catalog grouping while mapped onto [SettingsDomain] (`D1`..`D6`).
enum SettingsSection {
  /// Theme, colours, loading animation, cards, spacing, language, fonts
  /// (3.x "主题定制", U.6b).
  appearance(
    SettingsArea.interface,
    SettingsDomain.appearance,
    'settings_appearance',
    'settings_appearance_desc',
    AppIcons.settingsAppearance,
  ),

  /// The bottom navigation bar and the multi-view entry (U.6b).
  navigation(
    SettingsArea.interface,
    SettingsDomain.appearance,
    'navigation_display_settings',
    'settings_navigation_desc',
    AppIcons.settingsNavigation,
  ),

  /// Platforms, accounts, tags (U.6d).
  platforms(
    SettingsArea.sources,
    SettingsDomain.sources,
    'platform_settings',
    'settings_platforms_desc',
    AppIcons.settingsPlatforms,
  ),

  /// Follow and cover refresh, history (U.6d).
  refresh(
    SettingsArea.sources,
    SettingsDomain.sources,
    'refresh_settings',
    'refresh_settings_subtitle',
    AppIcons.settingsRefresh,
  ),

  /// IPTV sources (U.9).
  iptv(
    SettingsArea.sources,
    SettingsDomain.sources,
    'iptv_settings',
    'manage_iptv_sources',
    AppIcons.settingsIptv,
    route: RoutePath.kIptv,
  ),

  /// Video playback (U.6c).
  video(SettingsArea.playback, SettingsDomain.playback, 'video', 'settings_video_desc', AppIcons.settingsVideo),

  /// Danmaku (canonical single entry, harmonized Remix icon ST-008).
  danmaku(
    SettingsArea.playback,
    SettingsDomain.playback,
    'settings_section_danmaku',
    'settings_danmaku_desc',
    AppIcons.settingsDanmakuStyle,
  ),

  /// Danmaku of the floating windows (nested subpage under D3).
  pipDanmaku(
    SettingsArea.playback,
    SettingsDomain.playback,
    'pip_danmaku',
    'settings_pip_danmaku_page_desc',
    AppIcons.settingsPipDanmaku,
  ),

  /// The player and decoding (U.6c).
  playerKernel(
    SettingsArea.playback,
    SettingsDomain.playback,
    'player_kernel',
    'settings_player_kernel_desc',
    AppIcons.settingsPlayerKernel,
  ),

  /// Recording settings (D4).
  recording(
    SettingsArea.playback,
    SettingsDomain.recording,
    'settings_section_recording',
    'settings_recording_desc',
    AppIcons.settingsRecording,
    route: RoutePath.kRecordSettings,
  ),

  /// Refresh rate, start-up, updates, window, exit timer (D6).
  general(SettingsArea.general, SettingsDomain.general, 'general', 'settings_general_desc', AppIcons.settingsGeneral),

  /// Proxies (merged into D6).
  network(
    SettingsArea.general,
    SettingsDomain.general,
    'custom_network_proxy',
    'custom_network_proxy_desc',
    AppIcons.settingsNetwork,
  ),

  /// Paired local-network playback control (D5).
  playbackRemote(
    SettingsArea.general,
    SettingsDomain.connect,
    'remote_control_title',
    'remote_control_settings_desc',
    AppIcons.deviceSync,
    route: RoutePath.kPlaybackRemote,
  ),

  /// Local interaction (D6 advanced).
  localInteraction(
    SettingsArea.general,
    SettingsDomain.general,
    'local_interaction_title',
    'local_interaction_settings_desc',
    AppIcons.settingsLocalInteraction,
    route: RoutePath.kLocalInteraction,
  ),

  /// Cache and data (D6).
  cache(SettingsArea.data, SettingsDomain.general, 'cache_and_data', 'settings_cache_desc', AppIcons.settingsCache),

  /// Backup and restore (D6 local backup / D5 cloud & LAN sync).
  backup(
    SettingsArea.data,
    SettingsDomain.general,
    'backup_recover',
    'settings_backup_page_desc',
    AppIcons.settingsBackup,
    route: RoutePath.kBackup,
  ),

  /// The local configuration, read only (D6 Diagnostics subpage).
  configPreview(
    SettingsArea.data,
    SettingsDomain.general,
    'settings_config_preview',
    'settings_config_preview_local_desc',
    AppIcons.settingsConfigPreview,
  ),

  /// The log (D6 Diagnostics subpage).
  log(
    SettingsArea.data,
    SettingsDomain.general,
    'log_manage',
    'settings_log_desc',
    AppIcons.settingsLog,
    route: RoutePath.kLogs,
  );

  new(this.area, this.domain, this.titleKey, this.descriptionKey, this.icon, {this.route});

  /// The legacy overview group it is in (used by TV compatibility tests).
  final SettingsArea area;

  /// The v6.0 6-domain category it belongs to.
  final SettingsDomain domain;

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
  /// Unified list pagination (desktop pager + favorites paging, D1 Advanced).
  paging(SettingsSection.appearance, 'page_settings'),

  /// Portrait streams (opened from D3 Playback).
  portrait(SettingsSection.video, 'portrait_live_settings'),

  /// Audience counts and ranking (moved from Video to D2 Sources, ST-104).
  audience(SettingsSection.platforms, 'audience_metric_settings'),

  /// Background play: this phone's checks and the vendor's pages (D3 Android).
  backgroundPlay(SettingsSection.video, 'background_play_settings'),

  /// Advanced diagnostics: logs + local config JSON preview (D6).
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
    this.domainOverride,
  });

  /// Unique id; the row's key is `settings-entry-<id>`.
  final String id;

  /// The page it is on.
  final SettingsSection section;

  /// Optional explicit domain override (for cross-section search descriptors).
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

  /// Resolved domain of this entry.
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

  /// "领域 › 分组" (or "领域 › 子页 › 分组") of a search result (ST-005).
  String get crumb {
    final domainTitle = i18n(domain.titleKey);
    final pageTitle = i18n(subpage?.titleKey ?? section.titleKey);
    final hasGroup = !group.startsWith('_') && group.isNotEmpty;
    final groupTitle = hasGroup ? i18n(group) : null;
    final parts = <String>[
      domainTitle,
      if (subpage != null && pageTitle != domainTitle) pageTitle,
      if (groupTitle != null && groupTitle != domainTitle && groupTitle != pageTitle) groupTitle,
    ];
    return parts.join(' › ');
  }

  /// Whether [query] (lower case, trimmed, not empty) finds this entry.
  /// Filters `_`-prefixed internal untitled group keys out of search tokens
  /// (ST-005).
  bool matches(String query) {
    final words = [
      titleText,
      ?descriptionText,
      ...keywords,
      if (!group.startsWith('_') && group.isNotEmpty) i18n(group),
      i18n(section.titleKey),
      i18n(domain.titleKey),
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
