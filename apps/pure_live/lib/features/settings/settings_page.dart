import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/account/account_page.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_editors.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_section_view.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/routes/settings_route_pages.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/version/app_version.dart';
import 'package:pure_live/shared/version/update_feed.dart';

/// From this width (of the page, not the screen) the compact 248 px rail and
/// the centered 820 px content pane sit side by side.
const double settingsTwoPaneBreakpoint = 840;

/// Compact desktop left navigation rail width (`248px`).
const double settingsOverviewWidth = 248;

/// Settings (4-Group × 12-Entry Architecture):
/// - Desktop (`>= 840px` or foldable hinge): compact `248px` left rail with 4
///   compact group headers + 12 single-line `38px` items (zero subtitles, zero
///   `>` chevrons, auto-scrolling active item via `Scrollable.ensureVisible` —
///   fits inside an `800px`-tall desktop window without scrolling) beside a
///   centered `820px` right detail pane (`SettingsPane`).
/// - Mobile (`< 840px`): top `SettingsSearchField` + 4 clean `SettingsGroup`
///   cards with group headers totaling 12 direct 1-tap entries.
/// - Universal Search (`Ctrl+F` / `Esc`): searches 100% of catalog + custom
///   settings controls with leading Remix icons and 4×12 group breadcrumbs.
///
/// Routes: `RoutePath.kSettings`; arguments may name any [SettingsCategory],
/// legacy [SettingsDomain], or legacy [SettingsSection] (e.g. `'appearance'`,
/// `'navigation'`, `'video'`, `'danmaku'`, `'playerKernel'`, `'recording'`,
/// `'accounts'`, `'platforms'`, `'iptv'`, `'backup'`, `'playbackRemote'`,
/// `'network'`, `'log'`, `'configPreview'`, `'pipDanmaku'`, `'about'`).
class SettingsPage extends ConsumerStatefulWidget {
  /// Creates the page for [route].
  const new({required this.route, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _content = GlobalKey<NavigatorState>();
  late final _contentObserver = _ContentObserver(_contentChanged);
  late SettingsCategory? _open = _initialCategory(widget.route.arguments);
  late final SettingsSection? _initialSection = SettingsSection.byName(widget.route.arguments);
  Object? _initialRouteArgs;
  String _query = '';
  bool _revealedFromSearch = false;
  String? _highlight;
  int _shown = 0;
  bool _contentCanPop = false;
  Timer? _debounce;

  static SettingsCategory? _initialCategory(Object? arguments) => SettingsCategory.byName(arguments);

  @override
  void initState() {
    super.initState();
    AutoExitTimer.instance.attach(ref.read(storeProvider).settings);
    _search.addListener(_searchChanged);
    _pushInitialLegacyTarget();
  }

  /// Preserves legacy deep links that target nested subpages (`log`,
  /// `configPreview`, `pipDanmaku`, `localInteraction`) while top-level
  /// route-backed entries (`recording`, `iptv`, `backup`, `playbackRemote`)
  /// already render directly as their category root.
  void _pushInitialLegacyTarget() {
    final section = _initialSection;
    if (section == null) return;
    final category = section.category;
    final isSpecialSubpage = section == SettingsSection.pipDanmaku || section == SettingsSection.configPreview;
    final route = section.route;
    final needsRoutePush = route != null && route != category.rootRoute;
    if (!needsRoutePush && !isSpecialSubpage) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _content.currentState;
      if (navigator == null || !navigator.mounted) return;
      if (section == SettingsSection.pipDanmaku) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => const PipDanmakuPage()));
      } else if (section == SettingsSection.configPreview) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => const ConfigPreviewPage()));
      } else if (needsRoutePush) {
        unawaited(openSettingsDestination<void>(navigator.context, route));
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _searchChanged() {
    final text = _search.text.trim();
    if (text == _query && !_revealedFromSearch) return;
    _debounce?.cancel();
    if (text.isEmpty) {
      setState(() {
        _query = '';
        _revealedFromSearch = false;
      });
    } else {
      _debounce = Timer(const Duration(milliseconds: 150), () {
        if (mounted) {
          setState(() {
            _query = _search.text.trim();
            _revealedFromSearch = false;
          });
        }
      });
    }
  }

  void _contentChanged() {
    final canPop = _content.currentState?.canPop() ?? false;
    if (canPop != _contentCanPop && mounted) setState(() => _contentCanPop = canPop);
  }

  void _openCategory(SettingsCategory category) {
    FocusScope.of(context).unfocus();
    if (_search.text.isNotEmpty) _search.clear();
    setState(() {
      _query = '';
      _revealedFromSearch = false;
      _open = category;
      _initialRouteArgs = null;
      _highlight = null;
      _shown++;
      _contentCanPop = false;
    });
  }

  /// Opens the exact category/subpage/route for a search result and highlights
  /// it, avoiding duplicate pushes when the target route is already the
  /// category's root page.
  void _reveal(SettingsEntry entry) {
    FocusScope.of(context).unfocus();
    final targetCategory = entry.category;
    final directRecordingArgs =
        entry.searchRoute == RoutePath.kRecordSettings && targetCategory == SettingsCategory.recording
        ? entry.searchRouteArgs
        : null;
    final routeMatchesRoot =
        entry.searchRoute != null &&
        entry.searchRoute == targetCategory.rootRoute &&
        (entry.searchRouteArgs == null || directRecordingArgs != null);

    setState(() {
      _revealedFromSearch = true;
      _open = targetCategory;
      _initialRouteArgs = directRecordingArgs;
      _highlight = (entry.subpage == null && entry.searchRoute == null && entry.searchPage == null) ? entry.id : null;
      _shown++;
      _contentCanPop = false;
    });

    if (routeMatchesRoot) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _content.currentState;
      if (navigator == null || !navigator.mounted) return;
      if (entry.subpage case final subpage?) {
        unawaited(openSettingsSubpage(navigator.context, subpage, highlight: entry.id));
      } else if (entry.searchPage case final pageBuilder?) {
        navigator.push(MaterialPageRoute<void>(builder: pageBuilder));
      } else if (entry.searchRoute case final routePath?) {
        unawaited(openSettingsDestination<void>(navigator.context, routePath, arguments: entry.searchRouteArgs));
      } else if (entry.section == SettingsSection.pipDanmaku) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => const PipDanmakuPage()));
      }
    });
  }

  void _closeCategory() => setState(() {
    _open = null;
    _initialRouteArgs = null;
    _highlight = null;
    _contentCanPop = false;
  });

  Widget _contentNavigator(SettingsCategory category, {required bool twoPane}) => SettingsContentNavigation(
    pageBuilder: buildSettingsRoutePage,
    child: HeroControllerScope.none(
      child: Navigator(
        key: _content,
        routeDirectionalTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
        observers: [_contentObserver],
        pages: [
          MaterialPage<void>(
            key: ValueKey('settings-content-${category.name}-$_shown'),
            child: SettingsCategoryPage(
              category: category,
              highlight: _highlight,
              initialRouteArgs: _initialRouteArgs,
              onBack: twoPane ? null : _closeCategory,
            ),
          ),
        ],
        onDidRemovePage: (_) {},
      ),
    ),
  );

  SettingsEnv _currentEnv() {
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode))
        .showsTv(television: ref.watch(televisionDeviceProvider));
    return SettingsEnv.current(isTelevision: tv);
  }

  Widget _overviewBody({required bool twoPane, required SettingsCategory? selected}) {
    if (twoPane || _query.isEmpty) {
      return _Overview(selected: selected, onOpen: _openCategory, twoPane: twoPane);
    }
    return SettingsReveal(
      reveal: _reveal,
      child: _SearchResults(query: _query, env: _currentEnv(), twoPane: false),
    );
  }

  Widget _twoPaneSearchScaffold(BuildContext context) => Scaffold(
    appBar: settingsAppBar(
      context,
      title: i18n('settings_search_hint'),
      actions: [IconButton(tooltip: i18n('clear'), icon: const Icon(AppIcons.close), onPressed: _search.clear)],
    ),
    body: SettingsReveal(
      reveal: _reveal,
      child: _SearchResults(query: _query, env: _currentEnv(), twoPane: true),
    ),
  );

  Widget _searchField() => SettingsSearchField(
    controller: _search,
    focusNode: _searchFocus,
    hint: i18n('settings_search_hint'),
    clearTooltip: i18n('clear'),
    fieldKey: const ValueKey('settings-search'),
    clearKey: const ValueKey('settings-search-clear'),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final padding = MediaQuery.paddingOf(context);
      final fold = DisplayHinge.maybeOf(context)
          ?.splitRow(left: padding.left, width: constraints.maxWidth - padding.horizontal);
      final twoPane = constraints.maxWidth >= settingsTwoPaneBreakpoint || fold != null;
      final tokens = LiveColorTokens.of(context);
      final Widget page;
      if (twoPane) {
        final category = _open ?? SettingsCategory.appearance;
        final short = WindowClass.of(constraints.biggest).isShort;
        final showTwoPaneSearch = _query.isNotEmpty && !_revealedFromSearch;
        page = Scaffold(
          body: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: fold?.start ?? settingsOverviewWidth,
                  child: ColoredBox(
                    color: tokens.canvas,
                    child: Column(
                      children: [
                        SizedBox(
                          height: short ? compactToolbarHeight : kToolbarHeight,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8, end: 12),
                            child: Row(
                              children: [
                                if (Navigator.of(context).canPop()) const BackButton() else const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    i18n('settings_title'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.t20.emphasis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 6), child: _searchField()),
                        Expanded(child: _overviewBody(twoPane: true, selected: showTwoPaneSearch ? null : category)),
                      ],
                    ),
                  ),
                ),
                if (fold == null) VerticalDivider(width: 1, color: tokens.borderSubtle) else SizedBox(width: fold.gap),
                Expanded(
                  child: SettingsPane(
                    child: showTwoPaneSearch
                        ? _twoPaneSearchScaffold(context)
                        : _contentNavigator(category, twoPane: true),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (_open case final category?) {
        page = _contentNavigator(category, twoPane: false);
      } else {
        page = Scaffold(
          appBar: settingsAppBar(context, title: i18n('settings_title')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
                  child: _searchField(),
                ),
              ),
              Expanded(child: _overviewBody(twoPane: false, selected: null)),
            ],
          ),
        );
      }
      return PopScope(
        canPop: !_contentCanPop && (twoPane || _open == null),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_contentCanPop) {
            _content.currentState?.maybePop();
          } else if (!twoPane && _open != null) {
            _closeCategory();
          }
        },
        child: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.keyF, control: true): _FindIntent(),
            SingleActivator(LogicalKeyboardKey.keyF, meta: true): _FindIntent(),
            SingleActivator(LogicalKeyboardKey.escape): _ClearSearchIntent(),
          },
          child: Actions(
            actions: {
              _FindIntent: CallbackAction<_FindIntent>(
                onInvoke: (_) {
                  if (!twoPane && _open != null) _closeCategory();
                  _searchFocus.requestFocus();
                  return null;
                },
              ),
              _ClearSearchIntent: _ClearSearchAction(_search),
            },
            child: page,
          ),
        ),
      );
    },
  );
}

class _FindIntent extends Intent {
  const new();
}

class _ClearSearchIntent extends Intent {
  const new();
}

/// Esc clears the search; with nothing typed it is not handled, so Esc
/// keeps going back.
class _ClearSearchAction extends Action<_ClearSearchIntent> {
  new(this.search);

  final TextEditingController search;

  @override
  bool isEnabled(_ClearSearchIntent intent) => search.text.isNotEmpty;

  @override
  Object? invoke(_ClearSearchIntent intent) {
    search.clear();
    return null;
  }
}

class _ContentObserver extends NavigatorObserver {
  new(this.changed);

  final VoidCallback changed;

  void _later() => WidgetsBinding.instance.addPostFrameCallback((_) => changed());

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();
}

/// 4-Group × 12-Entry Overview:
/// - In desktop two-pane mode (`248px` rail): 4 compact group headers + 12
///   single-line `38px` items (zero subtitles, zero `>` chevrons, auto-scrolling
///   active item via `Scrollable.ensureVisible` — ~600px total height fits
///   cleanly inside an `800px`-tall desktop window without scrolling).
/// - In mobile single-pane mode (`<840px`): 4 clean `SettingsGroup` cards with
///   group headers totaling 12 direct 1-tap entries, zero overflow at 2× scale.
class _Overview extends StatefulWidget {
  const new({required this.selected, required this.onOpen, required this.twoPane});

  final SettingsCategory? selected;
  final ValueChanged<SettingsCategory> onOpen;
  final bool twoPane;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  final Map<SettingsCategory, GlobalKey> _itemKeys = {
    for (final category in SettingsCategory.values) category: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    _ensureSelectedVisible();
  }

  @override
  void didUpdateWidget(covariant _Overview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.twoPane && widget.selected != oldWidget.selected) {
      _ensureSelectedVisible();
    }
  }

  void _ensureSelectedVisible() {
    final selected = widget.selected;
    if (!widget.twoPane || selected == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _itemKeys[selected]?.currentContext;
      if (ctx != null && ctx.mounted) {
        final reduced = MediaQuery.disableAnimationsOf(ctx);
        Scrollable.ensureVisible(ctx, alignment: 0.5, duration: reduced ? Duration.zero : AppDurations.fast);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.twoPane) {
      final tokens = LiveColorTokens.of(context);
      return KeepScrollPosition(
        id: 'settings-overview',
        child: ListView(
          key: const ValueKey('settings-overview'),
          physics: const PureLiveScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          children: [
            for (final (groupIndex, group) in SettingsNavGroup.values.indexed) ...[
              Padding(
                key: ValueKey('settings-nav-group-${group.name}'),
                padding: EdgeInsets.fromLTRB(12, groupIndex == 0 ? 2 : 7, 12, 2),
                child: Text(
                  i18n(group.titleKey),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.t12.emphasis.copyWith(color: tokens.inkSecondary),
                ),
              ),
              for (final category in group.categories)
                KeyedSubtree(
                  key: _itemKeys[category],
                  child: _RailCategoryItem(
                    category: category,
                    selected: category == widget.selected,
                    onTap: () => widget.onOpen(category),
                  ),
                ),
            ],
          ],
        ),
      );
    }

    // Mobile 4-group × 12-entry overview.
    return KeepScrollPosition(
      id: 'settings-overview',
      child: ListView(
        key: const ValueKey('settings-overview'),
        physics: const PureLiveScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          for (final (groupIndex, group) in SettingsNavGroup.values.indexed)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
                child: SettingsGroup(
                  key: ValueKey('settings-nav-group-${group.name}'),
                  first: groupIndex == 0,
                  title: i18n(group.titleKey),
                  children: [
                    for (final category in group.categories)
                      _MobileCategoryRow(category: category, onTap: () => widget.onOpen(category)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One row of the mobile 4×14 overview; surfaces live status pills on
/// [SettingsCategory.liveTranslation], [SettingsCategory.proxyVpn],
/// [SettingsCategory.accounts], and version / update status on
/// [SettingsCategory.about].
class _MobileCategoryRow extends StatelessWidget {
  const new({required this.category, required this.onTap});

  final SettingsCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (category == SettingsCategory.liveTranslation) {
      return SettingsLinkRow(
        key: ValueKey('settings-category-${category.name}'),
        icon: category.icon,
        title: i18n(category.titleKey),
        subtitle: i18n(category.descriptionKey),
        subtitleMaxLines: 1,
        valueWidget: const _LiveTranslationStatusPill(),
        onTap: onTap,
      );
    }
    if (category == SettingsCategory.proxyVpn) {
      return SettingsLinkRow(
        key: ValueKey('settings-category-${category.name}'),
        icon: category.icon,
        title: i18n(category.titleKey),
        subtitle: i18n(category.descriptionKey),
        subtitleMaxLines: 1,
        valueWidget: const _ProxyVpnStatusPill(),
        onTap: onTap,
      );
    }
    if (category == SettingsCategory.accounts) {
      return SettingsLinkRow(
        key: ValueKey('settings-category-${category.name}'),
        icon: category.icon,
        title: i18n(category.titleKey),
        subtitle: i18n(category.descriptionKey),
        subtitleMaxLines: 1,
        valueWidget: const PlatformAccountsStatusPill(),
        onTap: onTap,
      );
    }
    if (category == SettingsCategory.about) {
      return ValueListenableBuilder<UpdateInfo?>(
        valueListenable: foundUpdate,
        builder: (context, update, _) {
          final hasNewer = update != null && update.isNewer;
          final colors = Theme.of(context).colorScheme;
          return SettingsLinkRow(
            key: ValueKey('settings-category-${category.name}'),
            icon: category.icon,
            title: i18n(category.titleKey),
            subtitle: i18n(category.descriptionKey),
            subtitleMaxLines: 1,
            value: hasNewer ? null : 'v$appVersion',
            valueWidget: hasNewer
                ? DecoratedBox(
                    decoration: BoxDecoration(color: colors.primary, borderRadius: AppRadii.sm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 3),
                      child: Text(
                        i18n('about_new_version', args: {'version': updateVersionLabel(update)}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textStyles.t12.emphasis.copyWith(color: colors.onPrimary),
                      ),
                    ),
                  )
                : null,
            onTap: onTap,
          );
        },
      );
    }
    return SettingsLinkRow(
      key: ValueKey('settings-category-${category.name}'),
      icon: category.icon,
      title: i18n(category.titleKey),
      subtitle: i18n(category.descriptionKey),
      subtitleMaxLines: 1,
      onTap: onTap,
    );
  }
}

/// Compact live status badge for the top-level Live Translation settings entry.
class _LiveTranslationStatusPill extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    final tokens = LiveColorTokens.of(context);
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final prefs = host.preferences;
        final active = prefs.enabled;
        final label = active
            ? switch (prefs.mode) {
                TranslationMode.localOffline => '离线已开',
                TranslationMode.cloudByok => '云端已开',
                TranslationMode.companion => '主机已开',
              }
            : i18n('settings_badge_new');
        final bg = active ? tokens.success.withValues(alpha: 0.14) : tokens.brandSoft;
        final fg = active ? tokens.success : tokens.brand;
        return DecoratedBox(
          key: const ValueKey('settings-live-translation-status-pill'),
          decoration: BoxDecoration(color: bg, borderRadius: AppRadii.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 3),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.t12.emphasis.copyWith(color: fg),
            ),
          ),
        );
      },
    );
  }
}

/// Compact live status badge for the top-level Built-in VPN & Subscription entry.
class _ProxyVpnStatusPill extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(proxySubscriptionHostProvider);
    final tokens = LiveColorTokens.of(context);
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final mode = host.routingMode;
        final active = mode != ProxyRoutingMode.manual;
        final label = switch (mode) {
          ProxyRoutingMode.subscription =>
            host.embeddedCoreActive
                ? '内置已连'
                : host.nodes.isNotEmpty
                ? '${host.nodes.length} 节点'
                : '订阅模式',
          ProxyRoutingMode.localBridge => host.localRelayAlive ? '接管已连' : '接管模式',
          ProxyRoutingMode.system => '系统代理',
          ProxyRoutingMode.manual => i18n('settings_badge_new'),
        };
        final bg = active ? tokens.success.withValues(alpha: 0.14) : tokens.brandSoft;
        final fg = active ? tokens.success : tokens.brand;
        return DecoratedBox(
          key: const ValueKey('settings-proxy-vpn-status-pill'),
          decoration: BoxDecoration(color: bg, borderRadius: AppRadii.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 3),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.t12.emphasis.copyWith(color: fg),
            ),
          ),
        );
      },
    );
  }
}

/// Compact single-line desktop rail item (`34px` minHeight; zero subtitles,
/// zero `>` chevrons). Fits all 4 group headers + 14 entries inside an 800px
/// tall desktop window without scrolling.
class _RailCategoryItem extends StatelessWidget {
  const new({required this.category, required this.selected, required this.onTap});

  final SettingsCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    return Semantics(
      selected: selected,
      button: true,
      label: i18n(category.titleKey),
      child: FocusRing(
        child: InkWell(
          key: ValueKey('settings-category-${category.name}'),
          borderRadius: AppRadii.md,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: DecoratedBox(
                decoration: BoxDecoration(color: selected ? tokens.brandSoft : null, borderRadius: AppRadii.md),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 5),
                  child: Row(
                    children: [
                      Icon(category.icon, size: AppIconSizes.md, color: selected ? tokens.brand : tokens.inkSecondary),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          i18n(category.titleKey),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textStyles.t14.copyWith(
                            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected ? tokens.brand : tokens.ink,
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
    );
  }
}

/// Universal Search results under 4×12 group/entry breadcrumbs.
class _SearchResults extends StatelessWidget {
  const new({required this.query, required this.env, required this.twoPane});

  final String query;
  final SettingsEnv env;
  final bool twoPane;

  @override
  Widget build(BuildContext context) {
    final found = searchSettings(settingsCatalog.where((entry) => entry.when(env)), query);
    if (found.isEmpty) {
      return AppStatusView(
        key: const ValueKey('settings-search-empty'),
        type: AppStatusType.empty,
        icon: AppIcons.search,
        title: i18n('settings_search_empty'),
        subtitle: i18n('settings_search_empty_hint'),
      );
    }
    final byCrumb = <String, List<SettingsEntry>>{};
    for (final entry in found) {
      byCrumb.putIfAbsent(entry.crumb, () => []).add(entry);
    }
    final reveal = SettingsReveal.maybeOf(context);
    return SettingsHighlight(
      words: searchWords(query),
      child: KeepScrollPosition(
        id: 'settings-search:$query',
        child: ListView(
          key: const ValueKey('settings-search-results'),
          physics: const PureLiveScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(twoPane ? 24 : 16, 0, twoPane ? 24 : 16, 32),
          children: [
            for (final (index, MapEntry(key: crumb, value: entries)) in byCrumb.entries.indexed)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
                  child: SettingsGroup(
                    first: index == 0,
                    title: crumb,
                    children: [
                      for (final entry in entries)
                        if (entry.searchOnly ||
                            entry.id == 'app_proxy' ||
                            entry.id == 'player_proxy' ||
                            entry.id == 'home_menus')
                          SettingsLinkRow(
                            key: entry.rowKey,
                            icon: entry.searchIcon ?? entry.section.icon ?? AppIcons.settings,
                            title: entry.titleText,
                            subtitle: entry.descriptionText,
                            value: i18n('settings_search_direct_open'),
                            onTap: () => reveal?.reveal(entry),
                          )
                        else
                          entry.build(context, entry),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
