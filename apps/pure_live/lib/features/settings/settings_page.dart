import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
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
import 'package:pure_live/shared/settings/settings_content_navigation.dart';

/// From this width (of the page, not the screen) the compact 248 px rail and
/// the centered 820 px content pane sit side by side (Wave 3 ST-001).
const double settingsTwoPaneBreakpoint = 840;

/// Compact desktop left navigation rail width (`248px`, down from 360px phone
/// cards, Wave 3 ST-001 & Sheet 09).
const double settingsOverviewWidth = 248;

/// Settings (Wave 3 6-Domain Architecture, Sheet 09, ST-001..ST-016):
/// - Desktop (`>= 840px` or foldable hinge): compact `248px` left rail with 6
///   single-line domain items (`D1`..`D6`, zero subtitles, zero `>` chevrons,
///   auto-scrolling active item via `Scrollable.ensureVisible`) beside a
///   centered `820px` right detail pane (`SettingsPane`).
/// - Mobile (`< 840px`): 6 clean domain cards fitting on ONE viewport without
///   scrolling; tapping any domain opens it cleanly in-place.
/// - Universal Search (`Ctrl+F` / `Esc`): searches 100% of catalog + custom
///   settings controls with leading Remix icons and domain breadcrumbs.
///
/// Routes: `RoutePath.kSettings`; arguments may name any [SettingsDomain] or
/// legacy [SettingsSection] (e.g. `'appearance'`, `'network'`, `'playerKernel'`,
/// `'danmaku'`, `'log'`, `'backup'`) to open directly.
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
  late SettingsDomain? _open = _initialDomain(widget.route.arguments);
  late int _playbackTab = _initialPlaybackTab(widget.route.arguments);
  late final SettingsSection? _initialSection = SettingsSection.byName(widget.route.arguments);
  String _query = '';
  bool _revealedFromSearch = false;
  String? _highlight;
  int _shown = 0;
  bool _contentCanPop = false;
  Timer? _debounce;

  static SettingsDomain? _initialDomain(Object? arguments) => SettingsDomain.byName(arguments);

  static int _initialPlaybackTab(Object? arguments) {
    final section = SettingsSection.byName(arguments);
    return switch (section) {
      SettingsSection.danmaku => 1,
      SettingsSection.playerKernel => 2,
      _ => 0,
    };
  }

  @override
  void initState() {
    super.initState();
    AutoExitTimer.instance.attach(ref.read(storeProvider).settings);
    _search.addListener(_searchChanged);
    _pushInitialLegacyTarget();
  }

  /// Preserves legacy deep links like `arguments: 'log'`, `'backup'`, `'iptv'`,
  /// `'pipDanmaku'`, `'configPreview'`, `'playbackRemote'`, `'localInteraction'`
  /// by pushing the exact requested screen inside the content navigator.
  void _pushInitialLegacyTarget() {
    final section = _initialSection;
    if (section == null) return;
    if (section == SettingsSection.recording) return; // D4 root IS RecordSettingsPage
    final route = section.route;
    final isSpecialSubpage = section == SettingsSection.pipDanmaku || section == SettingsSection.configPreview;
    if (route == null && !isSpecialSubpage) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _content.currentState;
      if (navigator == null || !navigator.mounted) return;
      if (section == SettingsSection.pipDanmaku) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => const PipDanmakuPage()));
      } else if (section == SettingsSection.configPreview) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => const ConfigPreviewPage()));
      } else if (route != null) {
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

  void _openDomain(SettingsDomain domain) {
    FocusScope.of(context).unfocus();
    if (_search.text.isNotEmpty) _search.clear();
    setState(() {
      _query = '';
      _revealedFromSearch = false;
      _open = domain;
      _playbackTab = 0;
      _highlight = null;
      _shown++;
      _contentCanPop = false;
    });
  }

  /// Opens the exact domain/tab/subpage/route for a search result and highlights it.
  void _reveal(SettingsEntry entry) {
    FocusScope.of(context).unfocus();
    final targetDomain = entry.domain;
    final targetPlaybackTab = switch (entry.section) {
      SettingsSection.danmaku => 1,
      SettingsSection.playerKernel => 2,
      _ => 0,
    };
    setState(() {
      _revealedFromSearch = true;
      _open = targetDomain;
      _playbackTab = targetPlaybackTab;
      _highlight = (entry.subpage == null && entry.searchRoute == null && entry.searchPage == null) ? entry.id : null;
      _shown++;
      _contentCanPop = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _content.currentState;
      if (navigator == null || !navigator.mounted) return;
      if (entry.subpage case final subpage?) {
        unawaited(openSettingsSubpage(navigator.context, subpage, highlight: entry.id));
      } else if (entry.searchPage case final pageBuilder?) {
        navigator.push(MaterialPageRoute<void>(builder: pageBuilder));
      } else if (entry.searchRoute case final routePath?) {
        if (routePath != RoutePath.kRecordSettings || entry.searchRouteArgs != null) {
          unawaited(openSettingsDestination<void>(navigator.context, routePath, arguments: entry.searchRouteArgs));
        }
      } else if (entry.section == SettingsSection.pipDanmaku) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => const PipDanmakuPage()));
      }
    });
  }

  void _closeDomain() => setState(() {
    _open = null;
    _highlight = null;
    _contentCanPop = false;
  });

  Widget _contentNavigator(SettingsDomain domain, {required bool twoPane}) => SettingsContentNavigation(
    pageBuilder: buildSettingsRoutePage,
    child: HeroControllerScope.none(
      child: Navigator(
        key: _content,
        routeDirectionalTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
        observers: [_contentObserver],
        pages: [
          MaterialPage<void>(
            key: ValueKey('settings-content-${domain.name}-$_shown'),
            child: SettingsDomainPage(
              domain: domain,
              highlight: _highlight,
              initialPlaybackTab: _playbackTab,
              onBack: twoPane ? null : _closeDomain,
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

  Widget _overviewBody({required bool twoPane, required SettingsDomain? selected}) {
    if (twoPane || _query.isEmpty) {
      return _Overview(selected: selected, onOpen: _openDomain, twoPane: twoPane);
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
        final domain = _open ?? SettingsDomain.appearance;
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
                                if (MediaQuery.textScalerOf(context).scale(14) <= 18) ...[
                                  const SizedBox(width: AppSpacing.xs),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 96),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: AppRadii.pill),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
                                        child: Text(
                                          i18n('settings_domains_badge'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context.textStyles.t12.emphasis.copyWith(color: tokens.brand),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), child: _searchField()),
                        Expanded(child: _overviewBody(twoPane: true, selected: showTwoPaneSearch ? null : domain)),
                      ],
                    ),
                  ),
                ),
                if (fold == null) VerticalDivider(width: 1, color: tokens.borderSubtle) else SizedBox(width: fold.gap),
                Expanded(
                  child: SettingsPane(
                    child: showTwoPaneSearch
                        ? _twoPaneSearchScaffold(context)
                        : _contentNavigator(domain, twoPane: true),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (_open case final domain?) {
        page = _contentNavigator(domain, twoPane: false);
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
            _closeDomain();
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
                  if (!twoPane && _open != null) _closeDomain();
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

/// 6-Domain Overview:
/// - In two-pane mode (`248px` rail): 6 compact single-line icon+title items
///   (zero subtitles, zero `>` chevrons, auto-scrolling active item via
///   `Scrollable.ensureVisible`, ST-001..ST-003).
/// - In mobile single-pane mode: 6 clean domain cards fitting on 1 viewport
///   without scrolling (ST-016).
class _Overview extends StatefulWidget {
  const new({required this.selected, required this.onOpen, required this.twoPane});

  final SettingsDomain? selected;
  final ValueChanged<SettingsDomain> onOpen;
  final bool twoPane;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  final Map<SettingsDomain, GlobalKey> _itemKeys = {for (final domain in SettingsDomain.values) domain: GlobalKey()};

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
      return KeepScrollPosition(
        id: 'settings-overview',
        child: ListView(
          key: const ValueKey('settings-overview'),
          physics: const PureLiveScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
          children: [
            for (final domain in SettingsDomain.values)
              KeyedSubtree(
                key: _itemKeys[domain],
                child: _RailDomainItem(
                  domain: domain,
                  selected: domain == widget.selected,
                  onTap: () => widget.onOpen(domain),
                ),
              ),
          ],
        ),
      );
    }

    // Mobile 1-screen 6-domain overview (ST-016).
    return KeepScrollPosition(
      id: 'settings-overview',
      child: ListView(
        key: const ValueKey('settings-overview'),
        physics: const PureLiveScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
              child: SettingsGroup(
                first: true,
                children: [
                  for (final domain in SettingsDomain.values)
                    SettingsLinkRow(
                      key: ValueKey('settings-domain-${domain.name}'),
                      icon: domain.icon,
                      title: i18n(domain.titleKey),
                      subtitle: i18n(domain.descriptionKey),
                      subtitleMaxLines: 1,
                      onTap: () => widget.onOpen(domain),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact single-line rail item (`40–44px` visual pill inside a `48px`
/// accessible hit target; zero subtitles, zero `>` chevrons, Sheet 09).
class _RailDomainItem extends StatelessWidget {
  const new({required this.domain, required this.selected, required this.onTap});

  final SettingsDomain domain;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    return Semantics(
      selected: selected,
      button: true,
      label: i18n(domain.titleKey),
      child: FocusRing(
        child: InkWell(
          key: ValueKey('settings-domain-${domain.name}'),
          borderRadius: AppRadii.md,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: DecoratedBox(
                decoration: BoxDecoration(color: selected ? tokens.brandSoft : null, borderRadius: AppRadii.md),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                  child: Row(
                    children: [
                      Icon(domain.icon, size: AppIconSizes.md, color: selected ? tokens.brand : tokens.inkSecondary),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          i18n(domain.titleKey),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textStyles.t14.copyWith(
                            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected ? tokens.brand : tokens.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      Text(
                        domain.code,
                        style: context.textStyles.t12.tabular.copyWith(
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected ? tokens.brand : tokens.inkMuted,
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

/// Universal Search results under domain-aware breadcrumbs (ST-004, ST-005).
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
