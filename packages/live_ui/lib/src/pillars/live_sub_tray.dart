import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/pillars/live_island_host.dart';
import 'package:live_ui/src/pillars/live_motion_bar.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/widgets/escape_back.dart';
import 'package:material_ui/material_ui.dart';

export 'package:live_ui/src/pillars/live_anchored_popover.dart';
export 'package:live_ui/src/pillars/live_inline_confirm.dart';

/// Descriptor for a page hosted inside a single-shell [LiveSubTrayShell] or
/// `showLiveFluidSheet` without spawning nested modals.
final class LiveTrayPage {
  /// Creates a sub-tray page descriptor.
  const new({
    required this.title,
    required this.builder,
    this.subtitle,
    this.heightFactor = 0.58,
    this.scrollableBody = true,
    this.footer,
    this.headerActions = const [],
  });

  /// Header title shown in the pinned breadcrumb header.
  final String title;

  /// Optional secondary caption under [title].
  final String? subtitle;

  /// Preferred viewport height fraction when hosted in a fluid sheet.
  final double heightFactor;

  /// Whether [builder] is wrapped in a scrollable container inside fluid sheets.
  final bool scrollableBody;

  /// Builds the active page body.
  final WidgetBuilder builder;

  /// Optional pinned bottom action bar kept visible inside the fold line.
  final Widget? footer;

  /// Optional compact trailing header controls.
  final List<Widget> headerActions;
}

/// Controller exposed via [LiveTrayScope] enabling single-shell multi-page
/// push/pop navigation with `<- 返回` breadcrumb and preserved parent context.
abstract interface class LiveTrayController {
  /// Current stack depth (`1` at root page).
  int get pageDepth;

  /// Whether at least one child sub-page can be popped back to the root page.
  bool get canPopPage;

  /// Currently visible top page.
  LiveTrayPage get currentPage;

  /// Pushes [page] onto the current single shell.
  void pushPage(LiveTrayPage page);

  /// Pops the top sub-page; returns `false` when already at depth `1`.
  bool popPage();

  /// Replaces the current top page in place.
  void replaceTopPage(LiveTrayPage page);

  /// Returns the enclosing [LiveTrayController], if any.
  static LiveTrayController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiveTrayScope>()?.controller;

  /// Pushes [page] inside the active shell and returns `true`, or `false` if none.
  static bool pushOrFalse(BuildContext context, LiveTrayPage page) {
    final controller = maybeOf(context);
    if (controller == null) return false;
    controller.pushPage(page);
    return true;
  }
}

/// Inherited scope exposing [controller] and stack [depth] to descendants.
class LiveTrayScope extends InheritedWidget {
  /// Provides [controller] at stack [depth] to [child].
  const new({required this.controller, required this.depth, required super.child, super.key});

  /// Active tray controller.
  final LiveTrayController controller;

  /// Current stack depth used to trigger rebuilds on push/pop.
  final int depth;

  @override
  bool updateShouldNotify(LiveTrayScope oldWidget) => oldWidget.depth != depth || oldWidget.controller != controller;
}

/// Standalone single-shell multi-page spring sub-tray host with `<- 返回` breadcrumb.
class LiveSubTrayShell extends StatefulWidget {
  /// Creates a single-shell multi-page tray rooted at [initialPage].
  const new({required this.initialPage, this.showRootHeader = true, this.onClose, this.backLabel = '返回', super.key});

  /// Root page at stack depth `1`.
  final LiveTrayPage initialPage;

  /// Whether to draw the built-in header at depth `1`.
  final bool showRootHeader;

  /// Optional close callback for the built-in close button.
  final VoidCallback? onClose;

  /// Text rendered inside the `<- 返回` breadcrumb button.
  final String backLabel;

  @override
  State<LiveSubTrayShell> createState() => _LiveSubTrayShellState();
}

class _LiveSubTrayShellState extends State<LiveSubTrayShell> implements LiveTrayController {
  late final List<LiveTrayPage> _pages = [widget.initialPage];
  int _direction = 1;
  bool _hasNavigated = false;

  @override
  int get pageDepth => _pages.length;

  @override
  bool get canPopPage => _pages.length > 1;

  @override
  LiveTrayPage get currentPage => _pages.last;

  @override
  void didUpdateWidget(LiveSubTrayShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pages.isNotEmpty) _pages[0] = widget.initialPage;
  }

  @override
  void pushPage(LiveTrayPage page) {
    if (!mounted) return;
    LiveHaptics.tick(context);
    setState(() {
      _hasNavigated = true;
      _direction = 1;
      _pages.add(page);
    });
  }

  @override
  bool popPage() {
    if (!mounted || _pages.length <= 1) return false;
    LiveHaptics.tick(context);
    setState(() {
      _hasNavigated = true;
      _direction = -1;
      _pages.removeLast();
    });
    return true;
  }

  @override
  void replaceTopPage(LiveTrayPage page) {
    if (!mounted || _pages.isEmpty) return;
    setState(() {
      _hasNavigated = true;
      _direction = 1;
      _pages[_pages.length - 1] = page;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final active = currentPage;
    final showHeader = canPopPage || widget.showRootHeader;
    final content = LiveTrayScope(
      controller: this,
      depth: _pages.length,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                children: [
                  if (canPopPage) ...[
                    LiveTactilePressable(
                      key: const ValueKey('live_tray_back_btn'),
                      onTap: popPage,
                      child: Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        decoration: BoxDecoration(
                          color: tokens.brandSoft,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: tokens.brand.withValues(alpha: 0.4), width: 0.8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(AppIcons.back, size: 14, color: tokens.brand),
                            const SizedBox(width: 4),
                            Text(
                              widget.backLabel,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tokens.brand),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          active.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tokens.ink),
                        ),
                        if (active.subtitle != null && active.subtitle!.isNotEmpty)
                          Text(
                            active.subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: tokens.inkSecondary),
                          ),
                      ],
                    ),
                  ),
                  ...active.headerActions,
                  if (widget.onClose != null && !canPopPage)
                    IconButton(
                      key: const ValueKey('live_tray_close_btn'),
                      onPressed: widget.onClose,
                      icon: Icon(AppIcons.close, size: 18, color: tokens.inkSecondary),
                    ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 0.8, color: tokens.borderSubtle),
          ],
          Expanded(
            child: _hasNavigated
                ? LiveStageSwitcher(
                    stageKey: 'tray_${_pages.length}_${active.title}',
                    slideOffsetX: _direction * 10,
                    child: Builder(builder: active.builder),
                  )
                : Builder(builder: active.builder),
          ),
          if (active.footer != null) ...[
            Divider(height: 1, thickness: 0.8, color: tokens.borderSubtle),
            Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8), child: active.footer),
          ],
        ],
      ),
    );
    return PopScope(
      canPop: !canPopPage,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canPopPage) popPage();
      },
      child: canPopPage ? EscapeBack(onEscape: popPage, child: content) : content,
    );
  }
}
