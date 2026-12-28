import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/settings/danmaku_page.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/settings_route_pages.dart';
import 'package:pure_live/shared/pillars/pillar_settings_widgets.dart';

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
        if (widget.subpage == SettingsSubpage.diagnostics) const LiveFrameBudgetDiagnosticsCard(),
        for (final (index, (group, entries)) in groups.indexed)
          _buildSettingsGroup(
            context,
            group: group,
            entries: entries,
            first: index == 0,
            highlight: widget.highlight,
            highlightKey: _highlighted,
            env: env,
          ),
      ],
    );
  }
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

/// Detail page for one of the 12 top-level [SettingsCategory] entries in the
/// 4-Group × 12-Entry Settings architecture.
///
/// Route-backed entries (`recording`, `accounts`, `iptv`, `backupSync`,
/// `remoteCast`, `about`) mount directly via [buildSettingsRoutePage];
/// `danmaku` mounts [DanmakuSettingsPage]; catalog-driven entries render Basic
/// groups plus collapsible [SettingsAdvancedSection].
class SettingsCategoryPage extends ConsumerStatefulWidget {
  /// Creates the category detail page.
  const new({required this.category, this.highlight, this.initialRouteArgs, this.onBack, super.key});

  /// The top-level category shown (`1`..`12`).
  final SettingsCategory category;

  /// Entry id to scroll to, expand if advanced, and flash.
  final String? highlight;

  /// Optional route arguments forwarded to a direct route-backed entry root
  /// (e.g. `'advanced'` or `recordSettingsMaxTasks` for `RecordSettingsPage`).
  final Object? initialRouteArgs;

  /// Back callback in single-pane mobile layout.
  final VoidCallback? onBack;

  @override
  ConsumerState<SettingsCategoryPage> createState() => _SettingsCategoryPageState();
}

class _SettingsCategoryPageState extends ConsumerState<SettingsCategoryPage> {
  final GlobalKey _highlighted = GlobalKey();

  @override
  void initState() {
    super.initState();
    _scroll();
  }

  @override
  void didUpdateWidget(covariant SettingsCategoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlight != oldWidget.highlight || widget.category != oldWidget.category) {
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
    if (widget.category.rootRoute case final rootRoute?) {
      final direct = buildSettingsRoutePage(
        RouteArgs(rootRoute, arguments: widget.initialRouteArgs),
        onBack: widget.onBack,
      );
      if (direct != null) return direct;
    }
    if (widget.category == SettingsCategory.danmaku) {
      return DanmakuSettingsPage(onBack: widget.onBack, highlight: widget.highlight);
    }

    final env = _env();
    final embedded = SettingsPane.of(context);
    final body = switch (widget.category) {
      SettingsCategory.appearance => _tieredCategoryBody(
        context,
        env: env,
        viewKey: 'settings-section-view-appearance',
        sections: const [SettingsSection.appearance],
        advancedToggleKey: const ValueKey('settings-advanced-appearance'),
      ),
      SettingsCategory.navigation => _tieredCategoryBody(
        context,
        env: env,
        viewKey: 'settings-section-view-navigation',
        sections: const [SettingsSection.navigation],
        advancedToggleKey: const ValueKey('settings-advanced-navigation'),
      ),
      SettingsCategory.playback => _tieredCategoryBody(
        context,
        env: env,
        viewKey: 'settings-section-view-video',
        sections: const [SettingsSection.video, SettingsSection.playerKernel],
        advancedToggleKey: const ValueKey('settings-advanced-playback'),
      ),
      SettingsCategory.platforms => _tieredCategoryBody(
        context,
        env: env,
        viewKey: 'settings-section-view-platforms',
        sections: const [SettingsSection.platforms, SettingsSection.refresh],
        advancedToggleKey: const ValueKey('settings-advanced-platforms'),
      ),
      SettingsCategory.general => _tieredCategoryBody(
        context,
        env: env,
        viewKey: 'settings-section-view-general',
        sections: const [SettingsSection.general, SettingsSection.network, SettingsSection.cache],
        advancedToggleKey: const ValueKey('settings-advanced-general'),
      ),
      SettingsCategory.danmaku ||
      SettingsCategory.liveTranslation ||
      SettingsCategory.recording ||
      SettingsCategory.accounts ||
      SettingsCategory.iptv ||
      SettingsCategory.proxyVpn ||
      SettingsCategory.backupSync ||
      SettingsCategory.remoteCast ||
      SettingsCategory.about => const SizedBox.shrink(),
    };

    return Scaffold(
      key: ValueKey('settings-page-${widget.category.name}'),
      appBar: settingsAppBar(
        context,
        title: i18n(widget.category.titleKey),
        embedded: embedded,
        leading: widget.onBack == null ? null : BackButton(onPressed: widget.onBack),
      ),
      body: body,
    );
  }

  Widget _tieredCategoryBody(
    BuildContext context, {
    required SettingsEnv env,
    required String viewKey,
    required List<SettingsSection> sections,
    required Key advancedToggleKey,
  }) {
    final basic = groupsOfSections(settingsCatalog, sections, env, tier: SettingsTier.basic);
    final advanced = groupsOfSections(settingsCatalog, sections, env, tier: SettingsTier.advanced);
    final advancedCount = advanced.fold<int>(0, (sum, group) => sum + group.$2.length);
    final highlightInAdvanced =
        widget.highlight != null && advanced.any((group) => group.$2.any((entry) => entry.id == widget.highlight));

    return SettingsPageBody(
      key: ValueKey(viewKey),
      children: [
        for (final (index, (group, entries)) in basic.indexed)
          _buildSettingsGroup(
            context,
            group: group,
            entries: entries,
            first: index == 0,
            highlight: widget.highlight,
            highlightKey: _highlighted,
            env: env,
          ),
        if (widget.category == SettingsCategory.playback) const LiveRoomPillarsPreferencesCard(),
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
