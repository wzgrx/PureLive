import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/fonts.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/settings/font_manager_page.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/danmaku/danmaku_templates.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';

/// Canonical single Danmaku settings page (Wave 3 ST-124..ST-132, ST-149,
/// Sheet 09): built natively on [SettingsGroup] / [SettingsRow] with a dark
/// Noto CJK live preview banner, `#1` master switch, preset pills, Core 6,
/// chat list essentials, font/PiP/shield links, and a collapsible Advanced
/// section driven directly from [settingsCatalog] so Search and UI never drift.
///
/// Routes: `RoutePath.kDanmakuSettings`, or embedded inside D3 (`播放与弹幕`).
class DanmakuSettingsPage extends StatelessWidget {
  /// Creates the standalone or embedded page.
  const new({this.route, this.onBack, this.highlight, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs? route;

  /// Back callback for narrow one-column settings navigation.
  final VoidCallback? onBack;

  /// Optional catalog entry id to highlight and scroll into view.
  final String? highlight;

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('settings-page-danmaku'),
    appBar: settingsAppBar(
      context,
      title: i18n(SettingsCategory.danmaku.titleKey),
      embedded: SettingsPane.of(context),
      leading: onBack == null ? null : BackButton(onPressed: onBack),
    ),
    body: DanmakuSettingsBody(highlight: highlight),
  );
}

/// Reusable canonical Danmaku settings body shared by [DanmakuSettingsPage]
/// and D3 (`播放与弹幕 › 弹幕`).
class DanmakuSettingsBody extends ConsumerStatefulWidget {
  /// Creates the canonical Danmaku body.
  const new({this.highlight, this.topWidget, super.key});

  /// Optional catalog entry id to highlight and auto-expand if advanced.
  final String? highlight;

  /// Optional header widget (e.g. D3 domain segmented tab bar).
  final Widget? topWidget;

  @override
  ConsumerState<DanmakuSettingsBody> createState() => _DanmakuSettingsBodyState();
}

class _DanmakuSettingsBodyState extends ConsumerState<DanmakuSettingsBody> {
  final GlobalKey _highlighted = GlobalKey();

  @override
  void initState() {
    super.initState();
    _scrollToHighlight();
  }

  @override
  void didUpdateWidget(covariant DanmakuSettingsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlight != oldWidget.highlight) _scrollToHighlight();
  }

  void _scrollToHighlight() {
    if (widget.highlight == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _highlighted.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target, alignment: 0.35, duration: AppDurations.normal);
      }
    });
  }

  Widget _wrapRow(BuildContext context, SettingsEntry entry) {
    final row = entry.build(context, entry);
    if (entry.id != widget.highlight) return row;
    final primary = Theme.of(context).colorScheme.primary;
    return KeyedSubtree(
      key: _highlighted,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.28, end: 0),
        duration: const Duration(milliseconds: 1500),
        curve: Curves.easeIn,
        child: row,
        builder: (context, alpha, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(color: primary.withValues(alpha: alpha)),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final env = SettingsEnv.current();
    final basicGroups = groupsOf(settingsCatalog, SettingsSection.danmaku, env, tier: SettingsTier.basic);
    final advancedGroups = groupsOf(settingsCatalog, SettingsSection.danmaku, env, tier: SettingsTier.advanced);
    final advancedCount = advancedGroups.fold<int>(0, (sum, group) => sum + group.$2.length);
    final highlightInAdvanced =
        widget.highlight != null &&
        advancedGroups.any((group) => group.$2.any((entry) => entry.id == widget.highlight));
    final pipEnabled = watchSetting(ref, Settings.enablePipDanmaku);

    return SettingsPageBody(
      key: const ValueKey('settings-section-view-danmaku'),
      children: [
        ?widget.topWidget,
        const _DanmakuLivePreviewBanner(),
        for (final (index, (group, entries)) in basicGroups.indexed) ...[
          SettingsGroup(
            first: index == 0 && widget.topWidget == null,
            title: settingsUntitledGroup(group) ? null : i18n(group),
            children: [for (final entry in entries) _wrapRow(context, entry)],
          ),
          if (index == 0) const _DanmakuPresetsCard(),
        ],
        SettingsGroup(
          key: const ValueKey('danmaku-settings-more'),
          title: i18n('settings_danmaku_font_block_group'),
          children: [
            const _DanmakuFontLinkRow(),
            SettingsLinkRow(
              key: const ValueKey('danmaku-link-block'),
              icon: AppIcons.settingsDanmakuBlock,
              title: i18n('settings_danmaku_block'),
              subtitle: i18n('settings_block_list_desc'),
              onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kSettingsDanmuShield)),
            ),
            SettingsLinkRow(
              key: const ValueKey('danmaku-link-pip'),
              icon: AppIcons.settingsPipDanmaku,
              title: i18n('pip_danmaku'),
              subtitle: i18n('settings_pip_danmaku_page_desc'),
              value: i18n(pipEnabled ? 'enabled' : 'disabled'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PipDanmakuPage())),
            ),
            SettingsLinkRow(
              key: const ValueKey('danmaku-link-local-interaction'),
              icon: AppIcons.settingsLocalInteraction,
              title: i18n('local_interaction_title'),
              subtitle: i18n('local_interaction_settings_desc'),
              onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kLocalInteraction)),
            ),
            SettingsLinkRow(
              key: const ValueKey('danmaku-link-live-translation'),
              icon: AppIcons.localOverlay,
              title: '实时字幕与翻译',
              subtitle: '双语字幕、服务商预设、术语表与离线模型',
              onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kLiveTranslation)),
            ),
          ],
        ),
        if (advancedGroups.isNotEmpty)
          SettingsAdvancedSection(
            toggleKey: const ValueKey('danmaku-advanced-toggle'),
            count: advancedCount,
            title: i18n('settings_danmaku_advanced_group'),
            initiallyExpanded: highlightInAdvanced,
            children: [
              for (final (group, entries) in advancedGroups)
                SettingsGroup(
                  title: settingsUntitledGroup(group) ? null : i18n(group),
                  children: [for (final entry in entries) _wrapRow(context, entry)],
                ),
            ],
          ),
      ],
    );
  }
}

/// Full-width dark theater Noto CJK live preview stage reflecting opacity,
/// font size, stroke, area, and enabled state in real time (Sheet 09 & 19).
class _DanmakuLivePreviewBanner extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = watchSetting(ref, Settings.enableDanmakuDisplay) && !watchSetting(ref, Settings.hideDanmaku);
    final opacity = watchSetting(ref, Settings.danmakuOpacity).clamp(0.15, 1.0);
    final fontSize = watchSetting(ref, Settings.danmakuFontSize).clamp(12.0, 26.0);
    final weight = watchSetting(ref, Settings.danmakuFontWeight);
    final stroke = watchSetting(ref, Settings.enableDanmakuStroke);
    final area = (watchSetting(ref, Settings.danmakuArea) * 100).round();
    final pipOn = watchSetting(ref, Settings.enablePipDanmaku);
    final darkTheme = LiveTheme(primaryColor: Theme.of(context).colorScheme.primary).dark;
    final darkTokens = darkTheme.extension<LiveColorTokens>()!;
    final inheritedFont = DefaultTextStyle.of(context).style.fontFamily;
    final inheritedFallback = DefaultTextStyle.of(context).style.fontFamilyFallback;
    final previewSize = fontSize;
    final previewWeight = weight >= 500 ? FontWeight.w600 : FontWeight.w400;

    TextStyle sampleStyle(Color color) => TextStyle(
      fontFamily: inheritedFont,
      fontFamilyFallback: inheritedFallback,
      fontSize: previewSize,
      fontWeight: previewWeight,
      color: color.withValues(alpha: opacity),
      shadows: stroke ? OnVideoColors.shadows : null,
    );

    return Theme(
      data: darkTheme,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.xs),
        child: DecoratedBox(
          key: const ValueKey('danmaku-live-preview'),
          decoration: BoxDecoration(
            color: darkTokens.canvas,
            borderRadius: AppRadii.card,
            border: Border.all(color: darkTokens.borderSubtle),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.xs,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.settingsDanmakuStyle, size: AppIconSizes.sm, color: darkTokens.brand),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        i18n('settings_danmaku_preview_title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: darkTheme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: darkTokens.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        '$area% · ${(opacity * 100).round()}%${pipOn ? ' · PiP' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: darkTheme.textTheme.bodySmall?.tabular.copyWith(color: darkTokens.inkSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                if (!enabled)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Center(
                      child: Text(
                        i18n('disabled'),
                        style: darkTheme.textTheme.bodyMedium?.copyWith(color: darkTokens.inkSecondary),
                      ),
                    ),
                  )
                else ...[
                  Text(
                    i18n('settings_danmaku_preview_sample_1'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sampleStyle(darkTokens.ink),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      i18n('settings_danmaku_preview_sample_2'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sampleStyle(darkTokens.brand),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick presets & personal template actions on unified [SettingsGroup].
class _DanmakuPresetsCard extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.read(storeProvider).settings;
    // Watch the template fields so active preset chip updates live.
    watchSetting(ref, Settings.danmakuArea);
    watchSetting(ref, Settings.danmakuSpeed);
    watchSetting(ref, Settings.danmakuFontSize);
    watchSetting(ref, Settings.danmakuOpacity);
    watchSetting(ref, Settings.enableDanmakuStroke);
    watchSetting(ref, Settings.danmakuAutoFps);
    final savedRaw = watchSetting(ref, Settings.savedDanmakuTemplate);
    final current = DanmakuTemplate.of(store);
    final activePreset = DanmakuTemplate.presetOf(current);
    final saved = savedRaw.isEmpty ? null : DanmakuTemplate.tryDecode(savedRaw, current);

    return SettingsGroup(
      title: i18n('settings_danmaku_presets_group'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.xs,
            children: [
              SettingsChoiceChips<String>(
                options: [
                  for (final (key, _) in DanmakuTemplate.presets)
                    (value: key, label: i18n(key), key: ValueKey('danmaku-preset-$key')),
                ],
                selected: activePreset,
                onSelected: (key) {
                  final match = DanmakuTemplate.presets.firstWhere((item) => item.$1 == key);
                  unawaited(match.$2.applyPreset(store));
                },
              ),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  TextButton.icon(
                    key: const ValueKey('danmaku-save-template'),
                    onPressed: () {
                      unawaited(store.set(Settings.savedDanmakuTemplate, current.encode()));
                      AppNavigator.toast(i18n('danmaku_template_saved'));
                    },
                    icon: const Icon(AppIcons.save, size: AppIconSizes.sm),
                    label: Text(i18n('danmaku_template_save_mine')),
                  ),
                  if (saved != null)
                    TextButton.icon(
                      key: const ValueKey('danmaku-apply-template'),
                      onPressed: () => unawaited(saved.apply(store)),
                      icon: const Icon(AppIcons.restoreDefault, size: AppIconSizes.sm),
                      label: Text(i18n('danmaku_template_use_mine')),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Canonical danmaku font row using unified [SettingsLinkRow] with right-aligned
/// current font name (ST-114, ST-132).
class _DanmakuFontLinkRow extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = watchSetting(ref, Settings.danmakuFontFamilyName);
    final library = ref.watch(fontLibraryProvider);
    final isDefault = id.isEmpty || id == Settings.danmakuFontFamilyName.defaultValue;
    final systemName = !kIsWeb && Platform.isWindows ? 'Microsoft YaHei' : i18n('font_system_default');
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) => FutureBuilder<FontFamily?>(
        future: isDefault ? null : library.family(id),
        builder: (context, snapshot) {
          final name = isDefault ? systemName : (snapshot.data?.name ?? id);
          return SettingsLinkRow(
            key: const ValueKey('danmaku-link-font'),
            icon: AppIcons.settingsDanmakuFont,
            title: i18n('change_danmaku_font_family'),
            value: name,
            onTap: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => const FontManagerPage(danmaku: true))),
          );
        },
      ),
    );
  }
}
