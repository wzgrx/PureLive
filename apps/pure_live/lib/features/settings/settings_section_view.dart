import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/account/account_page.dart';
import 'package:pure_live/features/record_settings/record_settings_page.dart';
import 'package:pure_live/features/settings/danmaku_page.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';

/// The groups and rows of one [section] (or its [subpage]), built from
/// [settingsCatalog]. Retained for TV settings and direct section views.
class SettingsSectionView extends ConsumerStatefulWidget {
  /// Creates the view; [highlight] (an entry id) is scrolled into view and
  /// flashes briefly.
  const new({required this.section, this.subpage, this.highlight, super.key});

  /// The page shown.
  final SettingsSection section;

  /// The sub-page of [section], or null.
  final SettingsSubpage? subpage;

  /// The entry to scroll to and flash.
  final String? highlight;

  @override
  ConsumerState<SettingsSectionView> createState() => _SettingsSectionViewState();
}

class _SettingsSectionViewState extends ConsumerState<SettingsSectionView> {
  final GlobalKey _highlighted = GlobalKey();

  @override
  void initState() {
    super.initState();
    _scroll();
  }

  @override
  void didUpdateWidget(SettingsSectionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlight != oldWidget.highlight ||
        widget.section != oldWidget.section ||
        widget.subpage != oldWidget.subpage) {
      _scroll();
    }
  }

  void _scroll() {
    if (widget.highlight == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _highlighted.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target, alignment: 0.35, duration: AppDurations.normal);
      }
    });
  }

  SettingsEnv _env(BuildContext context) {
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode))
        .showsTv(television: ref.watch(televisionDeviceProvider));
    return SettingsEnv.current(isTelevision: tv);
  }

  @override
  Widget build(BuildContext context) {
    final env = _env(context);
    final groups = groupsOf(settingsCatalog, widget.section, env, subpage: widget.subpage);
    return SettingsPageBody(
      key: ValueKey('settings-section-view-${widget.subpage?.name ?? widget.section.name}'),
      children: [
        for (final (index, (group, entries)) in groups.indexed)
          _catalogGroup(
            context,
            group: group,
            entries: entries,
            first: index == 0,
            highlight: widget.highlight,
            env: env,
          ),
      ],
    );
  }

  Widget _catalogGroup(
    BuildContext context, {
    required String group,
    required List<SettingsEntry> entries,
    required bool first,
    required String? highlight,
    required SettingsEnv env,
  }) => _buildSettingsGroup(
    context,
    group: group,
    entries: entries,
    first: first,
    highlight: highlight,
    highlightKey: _highlighted,
    env: env,
  );
}

Widget _buildSettingsGroup(
  BuildContext context, {
  required String group,
  required List<SettingsEntry> entries,
  required bool first,
  required String? highlight,
  required GlobalKey highlightKey,
  required SettingsEnv env,
}) {
  const note = settingsGroupNotes;
  final titleKey = group == 'settings_nav_group_bar' && !env.isMobile ? 'settings_nav_group_desktop_rail' : group;
  return SettingsGroup(
    first: first,
    title: settingsUntitledGroup(group) ? null : i18n(titleKey),
    note: switch (note[group]?.$1) {
      final key? => i18n(key),
      null => null,
    },
    footer: switch (note[group]?.$2) {
      final key? => i18n(key),
      null => null,
    },
    footerWidget: settingsGroupFooters[group]?.call(context),
    children: [
      for (final entry in entries)
        if (entry.id == highlight)
          _Flash(key: highlightKey, child: entry.build(context, entry))
        else
          entry.build(context, entry),
    ],
  );
}

/// A row highlighted for a moment (the target of a search result).
class _Flash extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.3, end: 0),
      duration: const Duration(milliseconds: 1500),
      curve: Curves.easeIn,
      child: child,
      builder: (context, alpha, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(color: primary.withValues(alpha: alpha)),
        child: child,
      ),
    );
  }
}

/// A 6-domain Settings view (`D1`..`D6`) with Basic/Advanced tiers, inline
/// Accounts summary card on D2, 3-tab Playback/Danmaku/Decoder hub on D3,
/// embedded Recording on D4, Devices & Sync hub on D5, and General/Data/About
/// + Advanced Diagnostics on D6 (Wave 3, Sheet 09).
class SettingsDomainPage extends ConsumerStatefulWidget {
  /// Creates the domain page.
  const new({required this.domain, this.highlight, this.initialPlaybackTab = 0, this.onBack, super.key});

  /// The domain shown (`D1`..`D6`).
  final SettingsDomain domain;

  /// Entry id to scroll to, expand if advanced, and flash.
  final String? highlight;

  /// Active tab index when [domain] is [SettingsDomain.playback]:
  /// `0` = Playback Core, `1` = Danmaku, `2` = Decoder Kernel.
  final int initialPlaybackTab;

  /// Back callback in single-pane mobile layout.
  final VoidCallback? onBack;

  @override
  ConsumerState<SettingsDomainPage> createState() => _SettingsDomainPageState();
}

class _SettingsDomainPageState extends ConsumerState<SettingsDomainPage> {
  final GlobalKey _highlighted = GlobalKey();
  late int _playbackTab = widget.initialPlaybackTab.clamp(0, 2);

  @override
  void initState() {
    super.initState();
    _scroll();
  }

  @override
  void didUpdateWidget(covariant SettingsDomainPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.domain != oldWidget.domain || widget.initialPlaybackTab != oldWidget.initialPlaybackTab) {
      _playbackTab = widget.initialPlaybackTab.clamp(0, 2);
    }
    if (widget.highlight != oldWidget.highlight || widget.domain != oldWidget.domain) {
      _scroll();
    }
  }

  void _scroll() {
    if (widget.highlight == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _highlighted.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target, alignment: 0.35, duration: AppDurations.normal);
      }
    });
  }

  SettingsEnv _env() {
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode))
        .showsTv(television: ref.watch(televisionDeviceProvider));
    return SettingsEnv.current(isTelevision: tv);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.domain == SettingsDomain.recording) {
      return RecordSettingsPage(route: const RouteArgs(RoutePath.kRecordSettings), onBack: widget.onBack);
    }

    final env = _env();
    final embedded = SettingsPane.of(context);
    final body = switch (widget.domain) {
      SettingsDomain.appearance => _tieredDomainBody(
        context,
        env: env,
        viewKey: 'settings-section-view-appearance',
        sections: const [SettingsSection.appearance, SettingsSection.navigation],
        advancedToggleKey: const ValueKey('settings-advanced-appearance'),
      ),
      SettingsDomain.sources => _tieredDomainBody(
        context,
        env: env,
        viewKey: 'settings-section-view-sources',
        sections: const [SettingsSection.platforms, SettingsSection.refresh],
        advancedToggleKey: const ValueKey('settings-advanced-sources'),
        leading: [
          PlatformAccountsSummaryCard(
            onOpenAccounts: () => unawaited(openSettingsDestination<void>(context, RoutePath.kSettingsAccount)),
            onOpenPlatform: (siteId) =>
                unawaited(openSettingsDestination<void>(context, RoutePath.kSettingsAccount, arguments: siteId)),
          ),
        ],
      ),
      SettingsDomain.playback => _playbackBody(context, env),
      SettingsDomain.recording => const SizedBox.shrink(),
      SettingsDomain.connect => _connectBody(context),
      SettingsDomain.general => _tieredDomainBody(
        context,
        env: env,
        viewKey: 'settings-section-view-general',
        sections: const [SettingsSection.general, SettingsSection.network, SettingsSection.cache],
        advancedToggleKey: const ValueKey('settings-advanced-general'),
      ),
    };

    return Scaffold(
      key: ValueKey('settings-page-${widget.domain.name}'),
      appBar: settingsAppBar(
        context,
        title: i18n(widget.domain.titleKey),
        embedded: embedded,
        leading: widget.onBack == null ? null : BackButton(onPressed: widget.onBack),
      ),
      body: body,
    );
  }

  Widget _tieredDomainBody(
    BuildContext context, {
    required SettingsEnv env,
    required String viewKey,
    required List<SettingsSection> sections,
    required Key advancedToggleKey,
    List<Widget> leading = const [],
    Widget? topWidget,
  }) {
    final basic = groupsOfSections(settingsCatalog, sections, env, tier: SettingsTier.basic);
    final advanced = groupsOfSections(settingsCatalog, sections, env, tier: SettingsTier.advanced);
    final advancedCount = advanced.fold<int>(0, (sum, group) => sum + group.$2.length);
    final highlightInAdvanced =
        widget.highlight != null && advanced.any((group) => group.$2.any((entry) => entry.id == widget.highlight));

    return SettingsPageBody(
      key: ValueKey(viewKey),
      children: [
        ?topWidget,
        ...leading,
        for (final (index, (group, entries)) in basic.indexed)
          _buildSettingsGroup(
            context,
            group: group,
            entries: entries,
            first: index == 0 && leading.isEmpty && topWidget == null,
            highlight: widget.highlight,
            highlightKey: _highlighted,
            env: env,
          ),
        if (advanced.isNotEmpty)
          SettingsAdvancedSection(
            toggleKey: advancedToggleKey,
            count: advancedCount,
            initiallyExpanded: highlightInAdvanced,
            children: [
              for (final (group, entries) in advanced)
                _buildSettingsGroup(
                  context,
                  group: group,
                  entries: entries,
                  first: false,
                  highlight: widget.highlight,
                  highlightKey: _highlighted,
                  env: env,
                ),
            ],
          ),
      ],
    );
  }

  Widget _playbackBody(BuildContext context, SettingsEnv env) {
    final tabBar = _PlaybackTabStrip(
      selected: _playbackTab,
      onSelected: (index) => setState(() => _playbackTab = index),
    );
    return switch (_playbackTab) {
      1 => DanmakuSettingsBody(highlight: widget.highlight, topWidget: tabBar),
      2 => _tieredDomainBody(
        context,
        env: env,
        viewKey: 'settings-section-view-playerKernel',
        sections: const [SettingsSection.playerKernel],
        advancedToggleKey: const ValueKey('settings-advanced-kernel'),
        topWidget: tabBar,
      ),
      _ => _tieredDomainBody(
        context,
        env: env,
        viewKey: 'settings-section-view-video',
        sections: const [SettingsSection.video],
        advancedToggleKey: const ValueKey('settings-advanced-video'),
        topWidget: tabBar,
      ),
    };
  }

  Widget _connectBody(BuildContext context) => SettingsPageBody(
    key: const ValueKey('settings-section-view-connect'),
    children: [
      SettingsGroup(
        first: true,
        title: i18n('settings_connect_cloud_group'),
        children: [
          SettingsLinkRow(
            key: const ValueKey('settings-connect-webdav'),
            icon: AppIcons.backup,
            title: i18n('webdav'),
            subtitle: i18n('backup_to_webdav'),
            onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kWebDavPage)),
          ),
        ],
      ),
      SettingsGroup(
        title: i18n('settings_connect_lan_group'),
        children: [
          SettingsLinkRow(
            key: const ValueKey('settings-connect-lan-sync'),
            icon: AppIcons.deviceSync,
            title: i18n('remote_sync'),
            subtitle: i18n('remote_sync_subtitle'),
            onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kRemoteSync)),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-connect-playback-remote'),
            icon: AppIcons.cast,
            title: i18n('remote_control_title'),
            subtitle: i18n('remote_control_settings_desc'),
            onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kPlaybackRemote)),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-connect-screen-mirror'),
            icon: AppIcons.castDevice,
            title: i18n('settings_connect_screen_mirror'),
            subtitle: i18n('settings_connect_screen_mirror_desc'),
            onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kPlaybackRemote)),
          ),
        ],
      ),
    ],
  );
}

/// 3-tab segmented switcher for D3 (`播放核心 | 弹幕 | 解码内核`, Sheet 09).
class _PlaybackTabStrip extends StatelessWidget {
  const new({required this.selected, required this.onSelected});

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final tabs = [
      (0, 'settings_playback_tab_core', AppIcons.settingsVideo),
      (1, 'settings_playback_tab_danmaku', AppIcons.settingsDanmakuStyle),
      (2, 'settings_playback_tab_decoder', AppIcons.settingsKernel),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.sm),
      child: DecoratedBox(
        key: const ValueKey('settings-playback-tabs'),
        decoration: BoxDecoration(
          color: tokens.surface2,
          borderRadius: AppRadii.md,
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxs),
          child: Row(
            children: [
              for (final (index, key, icon) in tabs)
                Expanded(
                  child: Semantics(
                    selected: selected == index,
                    button: true,
                    label: i18n(key),
                    child: FocusRing(
                      borderRadius: AppRadii.sm,
                      child: Material(
                        type: selected == index ? MaterialType.canvas : MaterialType.transparency,
                        color: selected == index ? tokens.surface : null,
                        borderRadius: AppRadii.sm,
                        child: InkWell(
                          key: ValueKey('settings-playback-tab-$index'),
                          borderRadius: AppRadii.sm,
                          onTap: () => onSelected(index),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                spacing: AppSpacing.xxs,
                                children: [
                                  Icon(
                                    icon,
                                    size: AppIconSizes.sm,
                                    color: selected == index ? tokens.brand : tokens.inkSecondary,
                                  ),
                                  Flexible(
                                    child: Text(
                                      i18n(key),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textStyles.t14.copyWith(
                                        fontWeight: selected == index ? FontWeight.w600 : FontWeight.w400,
                                        color: selected == index ? tokens.brand : tokens.ink,
                                      ),
                                    ),
                                  ),
                                ],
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
}

/// A settings page of the catalogue on its own page (or in the right pane
/// of the wide layout, [SettingsPane]). Retained for backward-compatible
/// callers and TV settings.
class SettingsSectionPage extends StatelessWidget {
  /// Creates the page.
  const new({required this.section, this.highlight, this.onBack, super.key});

  /// The page.
  final SettingsSection section;

  /// The entry to highlight.
  final String? highlight;

  /// The back button of the one-column layout's first page (back to the
  /// overview); null uses the navigator's.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    if (section == SettingsSection.configPreview) return ConfigPreviewPage(onBack: onBack);
    if (section == SettingsSection.pipDanmaku) return PipDanmakuPage(onBack: onBack);
    if (section == SettingsSection.danmaku) return DanmakuSettingsPage(onBack: onBack, highlight: highlight);
    final embedded = SettingsPane.of(context);
    return Scaffold(
      key: ValueKey('settings-page-${section.name}'),
      appBar: settingsAppBar(
        context,
        title: i18n(section.titleKey),
        embedded: embedded,
        leading: onBack == null ? null : BackButton(onPressed: onBack),
      ),
      body: SettingsSectionView(section: section, highlight: highlight),
    );
  }
}

/// A sub-page of the catalogue (paging, portrait, audience, background play,
/// diagnostics).
class SettingsSubpagePage extends StatelessWidget {
  /// Creates the sub-page.
  const new({required this.subpage, this.highlight, super.key});

  /// The sub-page.
  final SettingsSubpage subpage;

  /// The entry to highlight.
  final String? highlight;

  @override
  Widget build(BuildContext context) => Scaffold(
    key: ValueKey('settings-subpage-${subpage.name}'),
    appBar: settingsAppBar(context, title: i18n(subpage.titleKey), embedded: SettingsPane.of(context)),
    body: SettingsSectionView(section: subpage.section, subpage: subpage, highlight: highlight),
  );
}
