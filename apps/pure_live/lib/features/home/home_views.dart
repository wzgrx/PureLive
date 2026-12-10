import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/background/custom_background.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/navigation/home_menu_button.dart';

/// The phone layout (3.x `HomeMobileView`): the page and a bottom bar; the
/// bar is hidden with one destination.
///
/// With [glass] (A01.5, A01.6) the bar floats over the page as a frosted
/// capsule ([LiquidGlassBar]) backed by a subtle bottom fade mask and extra
/// scroll inset so cards and CTAs never smear beneath it. [compact] (V02.11)
/// lowers either bar.
class HomeMobileView extends StatelessWidget {
  /// Creates the layout.
  const new({
    required this.menus,
    required this.selected,
    required this.onSelected,
    required this.body,
    this.glass = false,
    this.glassBlur = true,
    this.compact = false,
    this.frost = 0.5,
    this.hidden = false,
    this.showLabels = true,
    super.key,
  });

  /// The destinations.
  final List<HomeMenu> menus;

  /// The destination shown.
  final HomeMenu? selected;

  /// A destination was tapped.
  final ValueChanged<HomeMenu> onSelected;

  /// The page.
  final Widget body;

  /// The bar is frosted glass.
  final bool glass;

  /// The glass blurs the page behind it.
  final bool glassBlur;

  /// The bar is lower (`Settings.homeBottomBarCompact`).
  final bool compact;

  /// How frosted the glass is (`Settings.liquidGlassFrost`).
  final double frost;

  /// Hides both plain and glass bottom navigation while reading content.
  final bool hidden;

  /// Visible destination labels; semantic names always remain available.
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    final index = selected == null ? 0 : menus.indexOf(selected!);
    NavigationBar bar({double? height, Color? background}) => NavigationBar(
      height: height,
      backgroundColor: background,
      elevation: background == null ? null : 0,
      surfaceTintColor: background,
      shadowColor: background,
      selectedIndex: index < 0 ? 0 : index,
      onDestinationSelected: (index) => onSelected(menus[index]),
      labelBehavior: showLabels
          ? NavigationDestinationLabelBehavior.alwaysShow
          : NavigationDestinationLabelBehavior.alwaysHide,
      destinations: [
        for (final menu in menus)
          NavigationDestination(
            key: ValueKey('home-nav-${menu.id}'),
            icon: Icon(menu.icon),
            selectedIcon: Icon(menu.selectedIcon),
            label: i18n(menu.shortTitleKey),
          ),
      ],
    );
    // The tab's AppBar normally consumes the status-bar inset. While it is
    // hidden, the shell owns all system insets instead. Keep this wrapper
    // mounted so changing visibility does not recreate a tab or its scroll.
    final content = SafeArea(top: hidden, bottom: hidden, left: hidden, right: hidden, child: body);
    if (menus.length <= 1) return Scaffold(body: content);
    if (!glass) {
      return Scaffold(
        bottomNavigationBar: hidden ? null : bar(height: compact ? GlassMetrics.plainBarHeightCompact : null),
        body: content,
      );
    }
    final barHeight = compact ? GlassMetrics.barHeightCompact : GlassMetrics.barHeight;
    final gap = GlassMetrics.barGap(
      safeBottom: MediaQuery.viewPaddingOf(context).bottom,
      ios: defaultTargetPlatform == TargetPlatform.iOS,
    );
    final background = CustomBackgroundFrame.activeOf(context);
    final canvasColor = Theme.of(context).scaffoldBackgroundColor;
    return Scaffold(
      extendBody: true,
      bottomNavigationBar: hidden
          ? null
          : Padding(
              key: const ValueKey('home-glass-bar'),
              padding: EdgeInsets.fromLTRB(GlassMetrics.barMargin, 0, GlassMetrics.barMargin, gap),
              child: Align(
                heightFactor: 1,
                child: SizedBox(
                  height: barHeight,
                  width: GlassMetrics.barMaxWidth,
                  child: LiquidGlassBar(
                    height: barHeight,
                    frost: frost,
                    blur: glassBlur,
                    refraction: glassBlur,
                    showLabels: showLabels,
                    selectedIndex: index < 0 ? 0 : index,
                    onSelected: (index) => onSelected(menus[index]),
                    items: [
                      for (final menu in menus)
                        LiquidGlassBarItem(
                          key: ValueKey('home-nav-${menu.id}'),
                          icon: menu.icon,
                          selectedIcon: menu.selectedIcon,
                          label: i18n(menu.shortTitleKey),
                        ),
                    ],
                  ),
                ),
              ),
            ),
      body: GlassBarInset(
        inset: hidden ? 0 : gap + barHeight + AppSpacing.sm,
        child: Stack(
          children: [
            Positioned.fill(child: content),
            if (!hidden)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: gap + barHeight + AppSpacing.lg,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('home-glass-bottom-mask'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          canvasColor.withValues(alpha: 0),
                          canvasColor.withValues(alpha: background ? 0.52 : 0.92),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Sizes of the collapsible side rail (BR-015, BR-021, BR-022).
abstract final class HomeRailMetrics {
  /// The collapsed rail width (88 px fits ZH/EN labels with zero truncation).
  static const double width = 88;

  /// The expanded drawer-rail width.
  static const double expandedWidth = 208;

  /// The toggle button row height.
  static const double menuHeight = 56;

  /// A collapsed tool button row height.
  static const double toolHeight = 64;

  /// The divider row height between primary destinations and utility tools.
  static const double separatorHeight = 21;

  /// A collapsed primary destination row height.
  static const double destinationHeight = 68;
}

/// The tablet and desktop layout (BR-015, BR-021, BR-022): a right-side-up
/// collapsible side rail (`88 px` collapsed / `208 px` expanded) with:
/// 1. The 4 primary destinations at the top,
/// 2. Utility tools below a hairline divider,
/// 3. Settings pinned directly at the bottom (retiring the top-left `☰` popup).
///
/// Top status-bar padding is applied inside each tab's `AppBar` rather than an
/// outer `SafeArea` around the body, so `CustomBackgroundFrame` spans edge-to-edge
/// cleanly on tablets.
class HomeTabletView extends ConsumerStatefulWidget {
  /// Creates the layout.
  const new({
    required this.menus,
    required this.selected,
    required this.onSelected,
    required this.body,
    this.initialExpanded = false,
    super.key,
  });

  /// The destinations.
  final List<HomeMenu> menus;

  /// The destination shown.
  final HomeMenu? selected;

  /// A destination was tapped.
  final ValueChanged<HomeMenu> onSelected;

  /// The page.
  final Widget body;

  /// Whether the rail opens expanded.
  final bool initialExpanded;

  @override
  ConsumerState<HomeTabletView> createState() => _HomeTabletViewState();
}

class _HomeTabletViewState extends ConsumerState<HomeTabletView> {
  late bool _expanded = widget.initialExpanded;

  void _toggleExpanded() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final multiView = watchSetting(ref, Settings.enableMultiView);
    final newWindow = DesktopWindow.canOpenNewWindow && watchSetting(ref, Settings.enableNewWindowPlay);
    final desktopLabels = watchSetting(ref, Settings.desktopNavigationLabels);
    final mobileLabels = watchSetting(ref, Settings.mobileNavigationLabels);
    final mobile = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    final showLabels = _expanded || (mobile ? mobileLabels : desktopLabels);
    final tokens = LiveColorTokens.of(context);
    final background = CustomBackgroundFrame.activeOf(context);
    final disableMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final railWidth = _expanded ? HomeRailMetrics.expandedWidth : HomeRailMetrics.width;

    final toggle = _RailToggle(expanded: _expanded, onTap: _toggleExpanded);

    final destinations = [
      for (final menu in widget.menus)
        _RailDestination(
          key: ValueKey('home-nav-${menu.id}'),
          menu: menu,
          selected: menu == widget.selected,
          onTap: () => widget.onSelected(menu),
          showLabels: showLabels,
          expanded: _expanded,
        ),
    ];

    final separator = Container(
      key: const ValueKey('home-rail-separator'),
      width: _expanded ? HomeRailMetrics.expandedWidth - AppSpacing.xl : 44,
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      color: tokens.borderSubtle,
    );

    final tools = [
      for (final action in homeActions(multiView: multiView))
        _RailTool(
          key: ValueKey('home-rail-${action.name}'),
          icon: action.icon,
          label: i18n(_expanded ? action.labelKey : action.shortLabelKey),
          tooltip: i18n(action.labelKey),
          onTap: () => unawaited(action.run()),
          showLabels: showLabels,
          expanded: _expanded,
        ),
      _RailTool(
        key: const ValueKey('home-rail-replay'),
        icon: AppIcons.vodCatalog,
        label: i18n('replay_title'),
        tooltip: i18n('replay_title'),
        onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kReplayArchives)),
        showLabels: showLabels,
        expanded: _expanded,
      ),
      if (newWindow)
        _RailTool(
          key: const ValueKey('home-menu-newWindow'),
          icon: AppIcons.newPlayerWindow,
          label: i18n('open_new_window'),
          tooltip: i18n('open_new_window'),
          onTap: () => unawaited(DesktopWindow.openNewWindow()),
          showLabels: showLabels,
          expanded: _expanded,
        ),
    ];

    final settingsFooter = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: _expanded ? HomeRailMetrics.expandedWidth - AppSpacing.xl : 44,
          height: 1,
          margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          color: tokens.borderSubtle,
        ),
        _RailTool(
          key: const ValueKey('home-rail-settings'),
          icon: AppIcons.settings,
          label: i18n('settings_title'),
          tooltip: i18n('settings_title'),
          onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kSettings)),
          showLabels: showLabels,
          expanded: _expanded,
        ),
        const SizedBox(height: AppSpacing.xs),
      ],
    );

    final rail = _HomeRailScroll(
      top: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: AppSpacing.xs),
          toggle,
          const SizedBox(height: AppSpacing.xxs),
          ...destinations,
          separator,
          ...tools,
        ],
      ),
      bottom: settingsFooter,
    );

    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Paint through this rail's safe areas so the status-bar corner
          // and bottom inset cannot reveal a different rectangle.
          CustomBackgroundSurface(
            key: const ValueKey('home-rail-surface'),
            child: SafeArea(
              right: false,
              child: PrimaryScrollController.none(
                child: Material(
                  key: const ValueKey('home-rail'),
                  color: background ? OnVideoColors.clear : tokens.surface,
                  child: AnimatedContainer(
                    duration: disableMotion ? Duration.zero : AppDurations.fast,
                    curve: AppCurves.standard,
                    width: railWidth,
                    child: FocusTraversalGroup(child: rail),
                  ),
                ),
              ),
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: tokens.borderSubtle),
          // Let each tab's AppBar consume top status-bar padding internally so
          // custom backgrounds never bleed as a strip above the AppBar (BR-015).
          Expanded(child: SafeArea(left: false, top: false, child: widget.body)),
        ],
      ),
    );
  }
}

/// One owned controller connects desktop thumb gestures to this rail only,
/// keeping the Settings footer pinned to the bottom when height allows while
/// scrolling smoothly as a single column in short windows.
class _HomeRailScroll extends StatefulWidget {
  const new({required this.top, required this.bottom});

  final Widget top;
  final Widget bottom;

  @override
  State<_HomeRailScroll> createState() => _HomeRailScrollState();
}

class _HomeRailScrollState extends State<_HomeRailScroll> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        primary: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [widget.top, widget.bottom]),
        ),
      ),
    ),
  );
}

/// The state a rail item draws: the hover or press layer and the keyboard
/// focus.
typedef _RailState = ({Color? layer, bool focused});

/// Hover, focus (keyboard only) and press of a rail item, drawn by the item
/// on its indicator rather than over the whole cell.
class _RailItem extends StatefulWidget {
  const new({
    required this.label,
    required this.onTap,
    required this.builder,
    this.tooltip,
    this.selected,
    this.showTooltip = false,
  });

  final String label;
  final String? tooltip;
  final VoidCallback onTap;
  final bool? selected;
  final bool showTooltip;

  /// Builds the item from its state: the layer to put on the indicator and
  /// whether the keyboard focus is here.
  final Widget Function(BuildContext context, _RailState state) builder;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final keyboard = _focused && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final layer = _pressed || keyboard
        ? scheme.onSurface.withValues(alpha: 0.1)
        : (_hovered ? scheme.onSurface.withValues(alpha: 0.06) : null);
    final item = Semantics(
      button: true,
      selected: widget.selected,
      label: widget.tooltip ?? widget.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (value) => setState(() => _hovered = value),
        onHighlightChanged: (value) => setState(() => _pressed = value),
        onFocusChange: (value) => setState(() => _focused = value),
        overlayColor: WidgetStatePropertyAll(scheme.onSurface.withValues(alpha: 0)),
        splashFactory: NoSplash.splashFactory,
        child: widget.builder(context, (layer: layer, focused: keyboard)),
      ),
    );
    return widget.showTooltip
        ? Tooltip(message: widget.tooltip ?? widget.label, excludeFromSemantics: true, child: item)
        : item;
  }
}

/// Collapse / expand toggle at the top of the side rail.
class _RailToggle extends StatelessWidget {
  const new({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final label = i18n(expanded ? 'room_tags_collapse' : 'live_play_details_expand');
    return Align(
      alignment: expanded ? AlignmentDirectional.centerStart : Alignment.center,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: expanded ? AppSpacing.sm : AppSpacing.xs),
        child: _RailItem(
          label: label,
          tooltip: label,
          showTooltip: true,
          onTap: onTap,
          builder: (context, state) => Container(
            key: const ValueKey('home-rail-toggle'),
            width: kMinInteractiveDimension,
            height: kMinInteractiveDimension,
            decoration: BoxDecoration(
              color: state.layer,
              borderRadius: AppRadii.md,
              border: state.focused ? Border.all(color: tokens.focus, width: 2) : null,
            ),
            child: Icon(AppIcons.chatColumn, size: 20, color: tokens.inkSecondary),
          ),
        ),
      ),
    );
  }
}

/// Collapsed rail caption label: 12 pt, single line, horizontal padding so
/// labels stay centered and crisp inside the 88 px rail.
Widget _railLabel(BuildContext context, String label, {required Color color, FontWeight? weight}) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
  child: Text(
    label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.center,
    style: context.textStyles.t12.copyWith(color: color, fontWeight: weight),
  ),
);

/// A utility tool button in the rail's lower section or bottom footer.
class _RailTool extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.showLabels = true,
    this.expanded = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool showLabels;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    if (expanded) {
      return _RailItem(
        label: label,
        tooltip: tooltip,
        onTap: onTap,
        builder: (context, state) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
          child: Container(
            height: kMinInteractiveDimension,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            decoration: BoxDecoration(
              color: state.layer,
              borderRadius: AppRadii.md,
              border: state.focused ? Border.all(color: tokens.focus, width: 2) : null,
            ),
            child: Row(
              children: [
                Icon(icon, size: 20, color: tokens.inkSecondary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textStyles.t14.copyWith(color: tokens.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _RailItem(
      label: label,
      tooltip: tooltip,
      onTap: onTap,
      showTooltip: !showLabels || tooltip != label,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: HomeRailMetrics.width, minHeight: kMinInteractiveDimension),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: kMinInteractiveDimension,
                height: showLabels ? 40 : kMinInteractiveDimension,
                decoration: BoxDecoration(
                  color: state.layer,
                  borderRadius: AppRadii.md,
                  border: state.focused ? Border.all(color: tokens.focus, width: 2) : null,
                ),
                child: Icon(icon, size: 20, color: tokens.inkSecondary),
              ),
              if (showLabels) ...[const SizedBox(height: 2), _railLabel(context, label, color: tokens.inkSecondary)],
            ],
          ),
        ),
      ),
    );
  }
}

/// A primary destination at the top of the rail.
class _RailDestination extends StatelessWidget {
  const new({
    required this.menu,
    required this.selected,
    required this.onTap,
    this.showLabels = true,
    this.expanded = false,
    super.key,
  });

  final HomeMenu menu;
  final bool selected;
  final VoidCallback onTap;
  final bool showLabels;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final disableMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final label = i18n(expanded ? menu.titleKey : menu.shortTitleKey);
    final fullLabel = i18n(menu.titleKey);
    final activeBg = tokens.brandSoft;
    final activeIcon = scheme.primary;
    if (expanded) {
      return _RailItem(
        label: label,
        tooltip: fullLabel,
        selected: selected,
        onTap: onTap,
        builder: (context, state) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
          child: AnimatedContainer(
            duration: disableMotion ? Duration.zero : AppDurations.fast,
            curve: AppCurves.standard,
            height: kMinInteractiveDimension,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            decoration: BoxDecoration(
              color: selected ? activeBg : null,
              borderRadius: AppRadii.md,
              border: state.focused ? Border.all(color: tokens.focus, width: 2) : null,
            ),
            foregroundDecoration: state.layer == null
                ? null
                : BoxDecoration(color: state.layer, borderRadius: AppRadii.md),
            child: Row(
              children: [
                Icon(
                  selected ? menu.selectedIcon : menu.icon,
                  size: 22,
                  color: selected ? activeIcon : tokens.inkSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textStyles.t14.copyWith(
                      color: tokens.ink,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _RailItem(
      label: label,
      tooltip: fullLabel,
      selected: selected,
      showTooltip: !showLabels,
      onTap: onTap,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: HomeRailMetrics.width, minHeight: kMinInteractiveDimension),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: disableMotion ? Duration.zero : AppDurations.fast,
                curve: AppCurves.standard,
                width: 56,
                height: 32,
                decoration: BoxDecoration(
                  color: selected ? activeBg : null,
                  borderRadius: AppRadii.lg,
                  border: state.focused ? Border.all(color: tokens.focus, width: 2) : null,
                ),
                foregroundDecoration: state.layer == null
                    ? null
                    : BoxDecoration(color: state.layer, borderRadius: AppRadii.lg),
                child: Icon(
                  selected ? menu.selectedIcon : menu.icon,
                  size: 22,
                  color: selected ? activeIcon : tokens.inkSecondary,
                ),
              ),
              if (showLabels) ...[
                const SizedBox(height: AppSpacing.xxs),
                _railLabel(
                  context,
                  label,
                  color: selected ? tokens.ink : tokens.inkSecondary,
                  weight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
