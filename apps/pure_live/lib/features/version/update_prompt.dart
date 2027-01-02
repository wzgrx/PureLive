import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/version/markdown_text.dart';
import 'package:pure_live/features/version/update_download.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/app_prompts.dart';
import 'package:pure_live/shared/version/app_version.dart';
import 'package:pure_live/shared/version/update_feed.dart';

/// How long after home appears the start-up check runs (3.x
/// `HomePage.updateCheckDelay`).
const Duration startupUpdateCheckDelay = Duration(seconds: 2);

/// The start-up update check (3.x `HomePage._checkForStartupUpdate`): when
/// the setting `enableAutoCheckUpdate` is on and the repository has a newer
/// version the user did not skip ([Settings.skippedUpdateVersion]), shows
/// [NewVersionDialog] over [context]. Failures are quiet.
///
/// The dialog waits its turn among the app's prompts ([AppPrompts]: after a
/// share prompt) and opens only while the page of [context] is on top, so
/// it never covers a live room; it waits for home to come back (U.3c c7,
/// K2; 3.x opened it over whatever was there).
///
/// Home calls it once after its first frame (after
/// [startupUpdateCheckDelay]); 3.x fetched the files even with the setting
/// off, here nothing is fetched then.
Future<void> checkForUpdateOnStartup(
  BuildContext context, {
  required SettingsStore settings,
  required UpdateFeed feed,
  AppPrompts? prompts,
}) async {
  if (!settings.get(Settings.enableAutoCheckUpdate)) return;
  try {
    final snapshot = await feed.check();
    if (snapshot == null || !context.mounted || !_sourceCurrent(settings, feed)) return;
    final info = snapshot.info;
    // The about page shows "新版本 v…" from this (U.12b c3), also when the
    // version was skipped.
    noteCheckedUpdate(info);
    if (snapshot.lastKnown || !info.isInstallableUpdate || !_wanted(settings, info)) return;
    // Only this device's package (U.12b "本机") can be offered directly.
    // Missing native assets open the version page instead of another ABI.
    final packages = platformPackages(feed.platform, info, snapshot.files);
    final native = ProviderScope.containerOf(context, listen: false).read(nativePackageTitleProvider);
    // Missing this device's ABI is not permission to install another one.
    final package = packages.where((entry) => entry.$1 == native).firstOrNull?.$2;
    if (!context.mounted) return;
    final route = ModalRoute.of(context);
    await (prompts ?? AppPrompts.instance).show<void>(
      AppPromptKind.update,
      ready: () => context.mounted && (route?.isCurrent ?? true),
      () async {
        // The setting or the skip may have changed while it waited.
        if (!context.mounted ||
            !_sourceCurrent(settings, feed) ||
            !info.isInstallableUpdate ||
            !_wanted(settings, info)) {
          return;
        }
        final newer = foundUpdate.value;
        if (newer != null && newer.newerThan(info.version, info.buildNumber)) return;
        await showAppDialog<void>(
          context: context,
          builder: (_) => NewVersionDialog(
            info: info,
            package: package,
            settings: settings,
            sources: package == null
                ? const []
                : downloadSources(package.url, githubOrigin: settings.get(Settings.useGitHubOriginForUpdates)),
          ),
        );
      },
    );
  } on Object catch (error, stack) {
    log('Start-up update check skipped', name: 'Update', error: error, stackTrace: stack);
  }
}

bool _sourceCurrent(SettingsStore settings, UpdateFeed feed) =>
    feed.isActive && feed.githubOrigin == settings.get(Settings.useGitHubOriginForUpdates);

bool _wanted(SettingsStore settings, UpdateInfo info) =>
    settings.get(Settings.enableAutoCheckUpdate) && !info.skippedAs(settings.get(Settings.skippedUpdateVersion));

/// From this width the "skip" box sits at the left of the button row (U.3d
/// c5), so a landscape phone shows the whole log.
const double newVersionWideFrom = 480;

/// "A new version is out" (3.x `NewVersionDialog`, docs/A-界面设计/A06-首页和全局/A06.3-全局弹窗):
/// "发现新版本 v…", the installed version and the project link (which keeps
/// the dialog open), the update notes under "更新内容" (scrolling on their
/// own when long), "不再提醒这个版本" when [settings] are given, and the
/// buttons "其他下载方式" (the version page), "取消" and "下载并安装" (the
/// in-app download of [package], [showUpdateDownload]). Without a package
/// the main button is "更新" and opens the version page.
///
/// Enter presses the main button, Esc and Back cancel.
class NewVersionDialog extends StatefulWidget {
  /// Shows [info]; [package] and its [sources] enable the in-app download.
  const new({required this.info, this.package, this.sources = const [], this.settings, super.key});

  /// The newer version.
  final UpdateInfo info;

  /// This platform's package, or null.
  final ReleaseFile? package;

  /// Its download mirrors ([downloadSources]).
  final List<String> sources;

  /// Where "不再提醒这个版本" is kept; without it the box is not shown.
  final SettingsStore? settings;

  @override
  State<NewVersionDialog> createState() => _NewVersionDialogState();
}

class _NewVersionDialogState extends State<NewVersionDialog> {
  final ScrollController _notesScroll = ScrollController();
  final FocusNode _projectFocus = FocusNode(debugLabel: 'update open project');
  final FocusNode _notesFocus = FocusNode(debugLabel: 'update notes');
  final FocusNode _skipFocus = FocusNode(debugLabel: 'update skip version');
  final FocusNode _detailsFocus = FocusNode(debugLabel: 'update other ways');
  final FocusNode _cancelFocus = FocusNode(debugLabel: 'update cancel');
  final FocusNode _primaryFocus = FocusNode(debugLabel: 'update primary');
  FocusNode? _lastFooterFocus;
  bool _projectFocused = false;
  bool _notesFocused = false;
  bool _skipFocused = false;

  @override
  void dispose() {
    _notesScroll.dispose();
    _projectFocus.dispose();
    _notesFocus.dispose();
    _skipFocus.dispose();
    _detailsFocus.dispose();
    _cancelFocus.dispose();
    _primaryFocus.dispose();
    super.dispose();
  }

  static List<FocusNode> _focusable(Iterable<FocusNode?> nodes) => [
    for (final node in nodes)
      if (node != null && node.context != null && node.context!.mounted && node.canRequestFocus) node,
  ];

  KeyEventResult _onDirectionalKey(KeyEvent event, {required bool wide, required bool hasLog, required bool rtl}) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isUp = key == LogicalKeyboardKey.arrowUp;
    final isDown = key == LogicalKeyboardKey.arrowDown;
    final isLeft = key == LogicalKeyboardKey.arrowLeft;
    final isRight = key == LogicalKeyboardKey.arrowRight;
    if (!isUp && !isDown && !isLeft && !isRight) return KeyEventResult.ignored;

    final hasSkip = widget.settings != null;
    if (wide) {
      final footer = _focusable([if (hasSkip) _skipFocus, if (_inApp) _detailsFocus, _cancelFocus, _primaryFocus]);
      final rememberedFooter = _focusable([_lastFooterFocus]).firstOrNull ?? footer.lastOrNull;
      if (_projectFocus.hasPrimaryFocus) {
        if (isDown) (hasLog ? _notesFocus : rememberedFooter)?.requestFocus();
        return KeyEventResult.handled;
      }
      if (_notesFocus.hasPrimaryFocus) {
        if (isUp) {
          _projectFocus.requestFocus();
        } else if (isDown) {
          rememberedFooter?.requestFocus();
        }
        return KeyEventResult.handled;
      }
      final idx = footer.indexWhere((node) => node.hasPrimaryFocus);
      if (idx >= 0) {
        if (isLeft || isRight) {
          final next = idx + ((isRight != rtl) ? 1 : -1);
          if (next >= 0 && next < footer.length) footer[next].requestFocus();
        } else if (isUp) {
          (hasLog ? _notesFocus : _projectFocus).requestFocus();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final buttons = _focusable([if (_inApp) _detailsFocus, _cancelFocus, _primaryFocus]);
    final skipNode = hasSkip ? _focusable([_skipFocus]).firstOrNull : null;
    final rememberedButton = _focusable([_lastFooterFocus]).where(buttons.contains).firstOrNull ?? buttons.lastOrNull;
    if (_projectFocus.hasPrimaryFocus) {
      if (isDown) (hasLog ? _notesFocus : (skipNode ?? rememberedButton))?.requestFocus();
      return KeyEventResult.handled;
    }
    if (_notesFocus.hasPrimaryFocus) {
      if (isUp) {
        _projectFocus.requestFocus();
      } else if (isDown) {
        (skipNode ?? rememberedButton)?.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (skipNode != null && skipNode.hasPrimaryFocus) {
      if (isUp) {
        (hasLog ? _notesFocus : _projectFocus).requestFocus();
      } else if (isDown) {
        (rememberedButton ?? buttons.firstOrNull)?.requestFocus();
      }
      return KeyEventResult.handled;
    }
    final idx = buttons.indexWhere((node) => node.hasPrimaryFocus);
    if (idx >= 0) {
      if (isLeft || isRight) {
        final next = idx + ((isRight != rtl) ? 1 : -1);
        if (next >= 0 && next < buttons.length) buttons[next].requestFocus();
      } else if (isUp) {
        (skipNode ?? (hasLog ? _notesFocus : _projectFocus)).requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onNotesKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final direction = switch (key) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      _ => 0,
    };
    if (direction != 0 && _notesScroll.hasClients) {
      final position = _notesScroll.position;
      final next = (position.pixels + direction * position.viewportDimension * 0.8).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((next - position.pixels).abs() > 0.5) {
        _notesScroll.jumpTo(next);
        return KeyEventResult.handled;
      }
      // At either end the directional traversal reaches the project link
      // or footer. The notes must never hold the remote in an invisible node.
    }
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  late bool _skip = widget.info.skippedAs(widget.settings?.get(Settings.skippedUpdateVersion) ?? '');

  bool get _inApp =>
      widget.info.isInstallableUpdate &&
      widget.package != null &&
      widget.package!.hasIntegrity &&
      fileMatchesUpdate(widget.info, widget.package!) &&
      widget.sources.isNotEmpty;

  // iOS installs the IPA with AltStore, SideStore or TrollStore, not from the
  // app: the main button opens the release page (A18.1 c13).
  Uri? get _releasePage => defaultTargetPlatform == TargetPlatform.iOS ? Uri.tryParse(widget.info.releaseUrl) : null;

  void _toggleSkip(bool? value) {
    final skip = value ?? false;
    setState(() => _skip = skip);
    unawaited(widget.settings?.set(Settings.skippedUpdateVersion, skip ? widget.info.skipToken : ''));
  }

  void _otherWays() {
    Navigator.pop(context);
    unawaited(AppNavigator.toNamed<void>(RoutePath.kVersionPage));
  }

  void _primary() {
    final navigator = Navigator.of(context);
    if (_releasePage case final page?) {
      navigator.pop();
      unawaited(AppNavigator.openExternal(page));
      return;
    }
    if (widget.package case final file? when _inApp) {
      final host = navigator.context;
      navigator.pop();
      unawaited(showUpdateDownload(host, file: file, sources: widget.sources, update: widget.info));
      return;
    }
    navigator.pop();
    unawaited(AppNavigator.toNamed<void>(RoutePath.kVersionPage));
  }

  @override
  Widget build(BuildContext context) {
    final directional = MediaQuery.navigationModeOf(context) == NavigationMode.directional;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final styles = context.textStyles;
    final body = styles.t14.copyWith(color: scheme.onSurface);
    final subtle = styles.t14.copyWith(color: scheme.onSurfaceVariant);
    final log = widget.info.log.trim();
    final skip = widget.settings == null
        ? null
        : DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: directional && _skipFocused ? Border.all(color: TvColors.focusRing, width: 2.5) : null,
            ),
            child: InkWell(
              key: const ValueKey('new-version-skip'),
              focusNode: _skipFocus,
              onFocusChange: (focused) {
                if (focused) _lastFooterFocus = _skipFocus;
                if (_skipFocused != focused) setState(() => _skipFocused = focused);
              },
              onTap: () => _toggleSkip(!_skip),
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeFocus(
                      child: IgnorePointer(
                        child: Checkbox(value: _skip, onChanged: _toggleSkip),
                      ),
                    ),
                    Text(i18n('update_skip_version'), style: body),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
          );
    final other = _inApp
        ? TextButton(
            key: const ValueKey('new-version-details'),
            focusNode: _detailsFocus,
            onFocusChange: (focused) {
              if (focused) _lastFooterFocus = _detailsFocus;
            },
            onPressed: _otherWays,
            child: Text(i18n('update_other_ways')),
          )
        : null;
    final cancel = TextButton(
      key: const ValueKey('new-version-cancel'),
      focusNode: _cancelFocus,
      onFocusChange: (focused) {
        if (focused) _lastFooterFocus = _cancelFocus;
      },
      onPressed: () => Navigator.pop(context),
      child: Text(i18n('cancel')),
    );
    final primary = FilledButton(
      key: const ValueKey('new-version-update'),
      focusNode: _primaryFocus,
      autofocus: directional,
      onFocusChange: (focused) {
        if (focused) _lastFooterFocus = _primaryFocus;
      },
      onPressed: _primary,
      child: Text(
        i18n(_releasePage != null ? 'update_go_download_page' : (_inApp ? 'update_download_install' : 'update')),
      ),
    );
    final tokens = LiveColorTokens.of(context);
    final wide = MediaQuery.sizeOf(context).width - 2 * appDialogMargin >= newVersionWideFrom;

    Widget notes = SingleChildScrollView(
      key: const ValueKey('new-version-log'),
      controller: _notesScroll,
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            i18n('update_log_title'),
            style: styles.t13.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Theme(
            data: theme.copyWith(textTheme: theme.textTheme.copyWith(bodyMedium: body.copyWith(height: 1.5))),
            child: MarkdownText(log),
          ),
        ],
      ),
    );
    if (directional) {
      notes = Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
        child: Focus(
          key: const ValueKey('new-version-log-focus'),
          focusNode: _notesFocus,
          onKeyEvent: _onNotesKey,
          onFocusChange: (focused) => setState(() => _notesFocused = focused),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: AppRadii.listRow,
              border: _notesFocused ? Border.all(color: TvColors.focusRing, width: 3) : null,
            ),
            // SelectionArea consumes bare arrows for text selection. Keep
            // pointer selection, but give the remote a visible scroll target.
            child: ExcludeFocus(child: notes),
          ),
        ),
      );
    }

    final dialog = AppModalDialog(
      key: const ValueKey('new-version-dialog'),
      title: i18n('update_new_version_title', args: {'version': updateVersionLabel(widget.info)}),
      wide: true,
      scrollable: false,
      autofocus: !directional,
      onEnter: _primary,
      contentPadding: EdgeInsets.zero,
      leading: wide ? skip : other,
      actions: [if (wide) ?other, cancel, primary],
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.sm),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(i18n('version_installed', args: {'version': appVersion}), style: subtle),
                DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: AppRadii.xs,
                    border: directional && _projectFocused ? Border.all(color: TvColors.focusRing, width: 2.5) : null,
                  ),
                  child: InkWell(
                    key: const ValueKey('new-version-open-project'),
                    focusNode: _projectFocus,
                    onFocusChange: (focused) {
                      if (_projectFocused != focused) setState(() => _projectFocused = focused);
                    },
                    borderRadius: AppRadii.xs,
                    // The dialog stays (U.3d c2; 3.x closed it first).
                    onTap: () => unawaited(AppNavigator.openExternal(projectUrl)),
                    child: Padding(
                      padding: directional ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2) : EdgeInsets.zero,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(i18n('open_source_free'), style: subtle.copyWith(color: scheme.primary)),
                          const SizedBox(width: 2),
                          Icon(AppIcons.openExternal, size: AppIconSizes.sm, color: scheme.primary),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (log.isNotEmpty) ...[
            Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
            Flexible(child: notes),
            Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
          ],
          if (skip != null && !wide)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, AppSpacing.xs, AppSpacing.xl, 0),
              child: Align(alignment: Alignment.centerLeft, child: skip),
            ),
        ],
      ),
    );
    if (!directional) return dialog;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => _onDirectionalKey(event, wide: wide, hasLog: log.isNotEmpty, rtl: rtl),
      child: dialog,
    );
  }
}
