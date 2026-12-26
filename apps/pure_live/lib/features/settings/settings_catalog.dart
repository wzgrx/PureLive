import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/appearance_pages.dart';
import 'package:pure_live/features/settings/audience_pages.dart';
import 'package:pure_live/features/settings/background_guide_tiles.dart';
import 'package:pure_live/features/settings/custom_background_page.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/font_manager_page.dart';
import 'package:pure_live/features/settings/live_alert_tiles.dart';
import 'package:pure_live/features/settings/playback_hud_page.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/room_list_preferences_tile.dart';
import 'package:pure_live/features/settings/room_playback_preferences_tiles.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/features/settings/settings_editors.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/display_mode.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/danmaku/chat_list_settings.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings_content.dart';
import 'package:pure_live/shared/record/record_actions.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';

part 'settings_catalog_appearance.dart';
part 'settings_catalog_sources.dart';
part 'settings_catalog_video.dart';
part 'settings_catalog_player.dart';
part 'settings_catalog_general.dart';
part 'settings_catalog_danmaku.dart';
part 'settings_catalog_search.dart';

/// "30 分钟", "1.5 小时", "2 小时" (3.x's refresh interval labels).
String formatMinutes(int minutes) {
  if (minutes < 60) return '$minutes ${i18n('minute')}';
  if (minutes % 60 == 0) return '${minutes ~/ 60} ${i18n('hour')}';
  if (minutes % 30 == 0) return '${minutes / 60} ${i18n('hour')}';
  return '$minutes ${i18n('minute')}';
}

/// [formatMinutes] with whole days ("1 天", 3.x's sleep timer).
String formatDuration(int minutes) =>
    minutes >= 1440 && minutes % 1440 == 0 ? '${minutes ~/ 1440} ${i18n('day')}' : formatMinutes(minutes);

String _percent(double value) => '${(value * 100).round()}%';
String _whole(double value) => '${value.round()}';

/// Video fit names, by the index `videoFitIndex` stores (3.x
/// `AppConsts.videoFitType`).
const List<String> videoFitKeys = [
  'video_fit_default',
  'video_fit_crop_center',
  'video_fit_fill_screen',
  'video_fit_fit_height',
  'video_fit_fit_width',
  'video_fit_scale_down',
];

/// Quality names and their labels (3.x `PlayerConsts.resolutionLabelKeys`).
const Map<String, String> resolutionKeys = {
  '原画': 'prefer_resolution_option_original',
  '蓝光8M': 'prefer_resolution_option_blu_ray_8m',
  '蓝光4M': 'prefer_resolution_option_blu_ray_4m',
  '超清': 'prefer_resolution_option_super_hd',
  '流畅': 'prefer_resolution_option_smooth',
};

/// The follow refresh intervals (3.x `refresh_settings.dart`, 12 steps).
const List<int> followRefreshMinutes = [5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 360];

/// The cover refresh intervals (3.x, 8 steps).
const List<int> coverRefreshMinutes = [5, 10, 15, 30, 60, 120, 240, 360];

List<SettingsChoice<String>> _keyed(Map<String, String> labels, [Map<String, String> descriptions = const {}]) => [
  for (final MapEntry(:key, :value) in labels.entries)
    (value: key, label: i18n(value), description: descriptions[key] == null ? null : i18n(descriptions[key]!)),
];

List<SettingsChoice<int>> _minutes(List<int> values) => [
  for (final value in values) (value: value, label: formatMinutes(value), description: null),
];

bool _notIos(SettingsEnv env) => !env.isIOS;
bool _android(SettingsEnv env) => env.isAndroid;
bool _tv(SettingsEnv env) => env.isTelevision;
bool _windows(SettingsEnv env) => env.isWindows;

/// Where the desktop shell runs (title bar, tray, closing, start-up; X02.1).
bool _desktopShell(SettingsEnv env) => env.isWindows || env.isLinux;
bool _mac(SettingsEnv env) => env.platform == TargetPlatform.macOS;
bool _mobile(SettingsEnv env) => env.isMobile;
bool _desktop(SettingsEnv env) => !env.isMobile;
bool _refreshRate(SettingsEnv env) => env.hasRefreshRate;

/// What finds "后台播放设置" (O01.3): the vendors' and their systems' names too.
const List<String> _backgroundGuideWords = [
  '后台',
  '保活',
  '自启动',
  '省电',
  '电池',
  '冻结',
  '小米',
  'HyperOS',
  'MIUI',
  'OPPO',
  '一加',
  'ColorOS',
  'vivo',
  'OriginOS',
  '华为',
  '荣耀',
  '鸿蒙',
  '三星',
  'background',
  'battery',
];

/// Hardware decoding is taken over by the compatibility mode (Android) and
/// by custom mpv drivers (U.6c c5, P8).
List<SettingRequirement> _hardwareDecodingFree() => [
  if (defaultTargetPlatform == TargetPlatform.android)
    (setting: Settings.playerCompatMode, value: false, reason: i18n('settings_taken_over_by_compat')),
  (setting: Settings.customPlayerOutput, value: false, reason: i18n('settings_taken_over_by_custom_output')),
];

/// The custom drivers do nothing in the compatibility mode (Android).
List<SettingRequirement> _customOutputFree() => [
  if (defaultTargetPlatform == TargetPlatform.android)
    (setting: Settings.playerCompatMode, value: false, reason: i18n('settings_taken_over_by_compat')),
];

List<SettingRequirement> _pipOn() => [needsOn(Settings.enablePipDanmaku, 'pip_danmaku_enable')];

typedef _Build = Widget Function(BuildContext context, SettingsEntry entry);
typedef _Requires = List<SettingRequirement> Function();

Widget _searchOnlyFallback(BuildContext context, SettingsEntry entry) => SettingsLinkRow(
  key: entry.rowKey,
  icon: entry.searchIcon ?? entry.section.icon ?? AppIcons.settings,
  title: entry.titleText,
  subtitle: entry.descriptionText,
  onTap: () => openOrReveal(context, entry, () {}),
);

/// A small builder for the catalogue: one section, tier, and group at a time.
final class _Catalog {
  final List<SettingsEntry> entries = [];

  /// The section of the entries added next.
  late SettingsSection section;

  /// The group title of the entries added next.
  late String group;

  /// The sub-page of the entries added next.
  SettingsSubpage? subpage;

  /// Progressive disclosure tier for entries added next.
  SettingsTier tier = SettingsTier.basic;

  void add(
    String id,
    String title,
    _Build build, {
    String? desc,
    List<Setting<Object>> settings = const [],
    List<String> keywords = const [],
    bool Function(SettingsEnv env)? when,
    bool opens = false,
    SettingsTier? tier,
    IconData? searchIcon,
  }) => entries.add(
    SettingsEntry(
      id: id,
      section: section,
      subpage: subpage,
      group: group,
      title: title,
      description: desc,
      build: build,
      settings: settings,
      keywords: keywords,
      when: when ?? (_) => true,
      opens: opens,
      tier: tier ?? this.tier,
      searchIcon: searchIcon,
    ),
  );

  void toggle(
    String id,
    String title,
    BoolSetting setting,
    IconData? icon, {
    String? desc,
    bool inverted = false,
    BoolSetting? enabledBy,
    _Requires? requires,
    List<String> keywords = const [],
    bool Function(SettingsEnv env)? when,
    SettingsTier? tier,
  }) => add(
    id,
    title,
    (context, entry) => SettingToggleTile(
      entry: entry,
      setting: setting,
      icon: icon,
      inverted: inverted,
      enabledBy: enabledBy,
      requires: requires?.call() ?? const [],
    ),
    desc: desc,
    settings: [setting],
    keywords: keywords,
    when: when,
    tier: tier,
    searchIcon: icon,
  );

  void slider(
    String id,
    String title,
    Setting<Object> setting,
    IconData? icon, {
    required double min,
    required double max,
    required String Function(double value) format,
    double? step,
    String? desc,
    BoolSetting? enabledBy,
    _Requires? requires,
    List<String> keywords = const [],
    bool Function(SettingsEnv env)? when,
    SettingsTier? tier,
  }) => add(
    id,
    title,
    (context, entry) => SettingSliderTile(
      entry: entry,
      setting: setting,
      icon: icon,
      min: min,
      max: max,
      step: step,
      format: format,
      enabledBy: enabledBy,
      requires: requires?.call() ?? const [],
    ),
    desc: desc,
    settings: [setting],
    keywords: keywords,
    when: when,
    tier: tier,
    searchIcon: icon,
  );

  void choice<T extends Object>(
    String id,
    String title,
    Setting<T> setting,
    IconData? icon,
    List<SettingsChoice<T>> Function() options, {
    String? desc,
    String? hint,
    BoolSetting? enabledBy,
    _Requires? requires,
    bool valueBelow = false,
    List<String> keywords = const [],
    bool Function(SettingsEnv env)? when,
    SettingsTier? tier,
  }) => add(
    id,
    title,
    (context, entry) => SettingChoiceTile<T>(
      entry: entry,
      setting: setting,
      icon: icon,
      options: options,
      hint: hint == null ? null : i18n(hint),
      enabledBy: enabledBy,
      requires: requires?.call() ?? const [],
      valueBelow: valueBelow,
    ),
    desc: desc,
    settings: [setting],
    keywords: keywords,
    when: when,
    tier: tier,
    searchIcon: icon,
  );

  void number(
    String id,
    String title,
    IntSetting setting,
    IconData icon, {
    required List<int> presets,
    required String Function(int value) label,
    String? desc,
    String? unit,
    String? hint,
    String? inputLabel,
    String? rangeText,
    BoolSetting? enabledBy,
    _Requires? requires,
    List<String> keywords = const [],
    bool Function(SettingsEnv env)? when,
    SettingsTier? tier,
  }) => add(
    id,
    title,
    (context, entry) => SettingNumberTile(
      entry: entry,
      setting: setting,
      icon: icon,
      presets: presets,
      label: label,
      unit: unit == null ? null : i18n(unit),
      hint: hint == null ? null : i18n(hint),
      inputLabel: inputLabel == null ? null : i18n(inputLabel),
      rangeText: rangeText == null ? null : i18n(rangeText),
      enabledBy: enabledBy,
      requires: requires?.call() ?? const [],
    ),
    desc: desc,
    settings: [setting],
    keywords: keywords,
    when: when,
    tier: tier,
    searchIcon: icon,
  );

  void link(
    String id,
    String title,
    IconData? icon, {
    String? route,
    Object? routeArguments,
    WidgetBuilder? page,
    SettingsSubpage? subpage,
    String? desc,
    _Requires? requires,
    List<Setting<Object>> settings = const [],
    List<String> keywords = const [],
    bool Function(SettingsEnv env)? when,
    SettingsTier? tier,
  }) => add(
    id,
    title,
    (context, entry) => SettingLinkTile(
      entry: entry,
      icon: icon,
      route: route,
      routeArguments: routeArguments,
      page: page,
      subpage: subpage,
      requires: requires?.call() ?? const [],
    ),
    desc: desc,
    settings: settings,
    keywords: keywords,
    when: when,
    opens: true,
    tier: tier,
    searchIcon: icon,
  );

  /// Registers a searchable metadata descriptor for a custom-rendered control
  /// (`RecordSettings`, `Accounts`, `IPTV`, `WebDAV`, `Remote`, `CustomBg`,
  /// `PlaybackHud`, `FontSizes`, `RoomCard`, `LocalInteraction`, `About`,
  /// `Diagnostics`) so 100% of settings are discoverable in Search (ST-004).
  void searchItem(
    String id,
    String title,
    IconData icon, {
    String? desc,
    String? route,
    Object? routeArgs,
    WidgetBuilder? page,
    SettingsCategory? category,
    SettingsDomain? domain,
    List<Setting<Object>> settings = const [],
    List<String> keywords = const [],
    bool Function(SettingsEnv env)? when,
  }) => entries.add(
    SettingsEntry(
      id: id,
      section: section,
      categoryOverride: category,
      domainOverride: domain,
      subpage: subpage,
      group: group,
      title: title,
      description: desc,
      build: _searchOnlyFallback,
      settings: settings,
      keywords: keywords,
      when: when ?? (_) => true,
      opens: true,
      tier: tier,
      searchOnly: true,
      searchIcon: icon,
      searchRoute: route,
      searchRouteArgs: routeArgs,
      searchPage: page,
    ),
  );
}

/// Lines above and under a group, by group title key: (above, under).
const Map<String, (String?, String?)> settingsGroupNotes = {
  'settings_nav_group_bar': ('settings_nav_hint', 'settings_nav_footer'),
  'settings_group_pager': (null, 'settings_paging_scroll_top_note'),
  'audience_display_mode': (null, 'audience_ranking_rule_desc'),
  'settings_group_audience_heat_only': (null, 'audience_metric_fallback_desc'),
  'settings_group_download': (null, 'settings_download_note'),
  'background_guide_group': ('background_guide_intro', null),
};

/// Something under a group other than a line of text, by group title key
/// (the MPV warning with its link, U.6c c10).
final Map<String, WidgetBuilder> settingsGroupFooters = {'mpv_advanced_settings': (context) => const MpvDocsNote()};

/// Group title keys that draw no title (a lone switch at the top of a page,
/// the "restore defaults" row at its end).
bool settingsUntitledGroup(String group) => group.startsWith('_');

/// Every settings row and searchable metadata descriptor across all 4 groups and 12 entries.
final List<SettingsEntry> settingsCatalog = _build();

List<SettingsEntry> _build() {
  final c = _Catalog();
  _addAppearanceAndNavigation(c);
  _addSourcesAndRefresh(c);
  _addVideoSettings(c);
  _addPlayerSettings(c);
  _addGeneralNetworkAndData(c);
  _addDanmakuAndRecording(c);
  _addUniversalSearchEntries(c);
  return List.unmodifiable(c.entries);
}
