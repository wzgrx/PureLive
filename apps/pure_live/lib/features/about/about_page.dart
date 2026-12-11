import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/version/version_page.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';
import 'package:pure_live/shared/version/app_version.dart';
import 'package:pure_live/shared/version/update_feed.dart';

/// About (3.x `lib/modules/about`, docs/A-界面设计/A15-小页面/A15.2-关于和版本).
///
/// Routes: `RoutePath.kAbout` ([AboutView]) and `RoutePath.kVersionHistory`
/// (the version feature's [VersionPage], which holds the history next to
/// the update check it shares the release files and the download with).
class AboutPage extends StatelessWidget {
  /// Creates the page for [route].
  const new({required this.route, this.onBack, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  /// Returns to the settings overview in the narrow form of an embedded page.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => switch (route.path) {
    RoutePath.kVersionHistory => VersionPage(route: route, onBack: onBack),
    _ => AboutView(onBack: onBack),
  };
}

/// The app's logo, name and tappable diagnostic version badge, integrated D6
/// "关于与更新" group (auto-check toggle, online update, version history,
/// licences) and "项目" group (project page, open-source disclaimer).
class AboutView extends ConsumerStatefulWidget {
  /// Creates the view.
  const new({this.onBack, super.key});

  /// Returns to the settings overview in the narrow form of an embedded page.
  final VoidCallback? onBack;

  @override
  ConsumerState<AboutView> createState() => _AboutViewState();
}

class _AboutViewState extends ConsumerState<AboutView> {
  bool _openingProject = false;

  Future<void> _openProject() async {
    if (_openingProject) return;
    _openingProject = true;
    try {
      final opened = await AppNavigator.openExternal(projectUrl);
      if (!opened) AppNavigator.toast(i18n('external_browser_not_opened'));
    } on Object {
      AppNavigator.toast(i18n('external_browser_not_opened'));
    } finally {
      _openingProject = false;
    }
  }

  Future<void> _copyVersion() async {
    await Clipboard.setData(ClipboardData(text: 'v$appVersion+$appBuild'));
    AppNavigator.toast(i18n('copied_to_clipboard'));
  }

  void _openLicenses() => showLicensePage(
    context: context,
    applicationName: i18n('app_name'),
    applicationLegalese: i18n('about_legalese'),
    applicationVersion: appVersion,
    useRootNavigator: true,
    applicationIcon: Padding(
      padding: const EdgeInsets.all(12),
      child: Image.asset('assets/icons/icon.png', width: 60, height: 60),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final styles = context.textStyles;
    final autoUpdate = watchSetting(ref, Settings.enableAutoCheckUpdate);
    return Scaffold(
      appBar: settingsPageAppBar(context, title: i18n('about'), onBack: widget.onBack),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final logoSize = constraints.maxWidth < 600 ? 80.0 : 96.0;
          return ListView(
            key: const ValueKey('about-scroll'),
            physics: const PureLiveScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xxl),
            children: [
              for (final child in [
                Center(
                  child: Container(
                    key: const ValueKey('about-logo'),
                    width: logoSize,
                    height: logoSize,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: AppRadii.card,
                      border: Border.all(color: colors.primary.withValues(alpha: 0.1)),
                      boxShadow: [
                        BoxShadow(
                          color: colors.primary.withValues(alpha: 0.06),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Image.asset('assets/icons/icon.png', fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  i18n('app_name'),
                  textAlign: TextAlign.center,
                  style: styles.t20.emphasis.copyWith(letterSpacing: 0.5),
                ),
                Center(
                  child: Tooltip(
                    message: i18n('copy'),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        key: const ValueKey('about-version-copy'),
                        borderRadius: AppRadii.sm,
                        onTap: () => unawaited(_copyVersion()),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          child: Center(
                            widthFactor: 1,
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(color: colors.surfaceContainerHigh, borderRadius: AppRadii.sm),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                child: Text(
                                  'v$appVersion',
                                  key: const ValueKey('about-version'),
                                  style: styles.t12.tabular.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SettingsGroup(
                  title: i18n('about'),
                  children: [
                    SettingsSwitchRow(
                      key: const ValueKey('about-auto-update'),
                      icon: AppIcons.settingsAutoUpdate,
                      title: i18n('enable_auto_check_update'),
                      value: autoUpdate,
                      onChanged: (value) =>
                          unawaited(ref.read(storeProvider).settings.set(Settings.enableAutoCheckUpdate, value)),
                    ),
                    ValueListenableBuilder<UpdateInfo?>(
                      valueListenable: foundUpdate,
                      builder: (context, update, _) => SettingsLinkRow(
                        key: const ValueKey('about-online-update'),
                        icon: AppIcons.onlineUpdate,
                        title: i18n('online_update'),
                        subtitle: i18n('about_update_subtitle'),
                        valueWidget: update == null || !update.isNewer
                            ? null
                            : _NewVersionBadge(updateVersionLabel(update)),
                        onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kVersionPage)),
                      ),
                    ),
                    SettingsLinkRow(
                      key: const ValueKey('about-version-history'),
                      icon: AppIcons.versionHistory,
                      title: i18n('version_history'),
                      subtitle: i18n('history_desc'),
                      onTap: () => unawaited(openSettingsDestination<void>(context, RoutePath.kVersionHistory)),
                    ),
                    SettingsLinkRow(
                      key: const ValueKey('about-licenses'),
                      icon: AppIcons.licenses,
                      title: i18n('license'),
                      onTap: _openLicenses,
                    ),
                  ],
                ),
                SettingsGroup(
                  title: i18n('project'),
                  children: [
                    SettingsRow(
                      key: const ValueKey('about-project-page'),
                      icon: AppIcons.projectPage,
                      title: i18n('project_page'),
                      subtitle: projectUrl.toString(),
                      trailing: Icon(AppIcons.openExternal, size: 22, color: colors.onSurfaceVariant),
                      stackTrailing: false,
                      onTap: () => unawaited(_openProject()),
                    ),
                    SettingsRow(
                      key: const ValueKey('about-statement'),
                      leading: Icon(AppIcons.infoLine, size: 22, color: colors.onSurfaceVariant),
                      title: i18n('project_alert'),
                      below: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          i18n('about_legalese'),
                          style: styles.t13.copyWith(color: colors.onSurface, height: 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ])
                ReadableContent(
                  child: SizedBox(width: double.infinity, child: child),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// "新版本 v…" at the end of "在线更新".
class _NewVersionBadge extends StatelessWidget {
  const new(this.version);

  final String version;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const ValueKey('about-new-version'),
      decoration: BoxDecoration(color: colors.primary, borderRadius: AppRadii.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          i18n('about_new_version', args: {'version': version}),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.textStyles.t13.copyWith(color: colors.onPrimary, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
