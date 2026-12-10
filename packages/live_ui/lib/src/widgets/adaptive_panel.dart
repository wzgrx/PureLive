import 'dart:math' as math;

import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/scope.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/live_theme.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Width of a desktop/landscape end-edge drawer panel.
const double sidePanelWidth = 360;

/// Screen width from which an adaptive panel opens as an end-edge drawer
/// instead of a mobile bottom sheet.
const double sidePanelBreakpoint = 600;

/// The canonical slide-over drawer / bottom sheet container (PureLive v6.0
/// Container 2).
///
/// On compact screens opens a bottom sheet (`top: 16 px` corners, drag handle,
/// 56% tap-outside scrim). On wide screens (`>= 600 px`) opens a directional
/// end-edge drawer (`BorderRadiusDirectional.horizontal(start: 16)`, 1 px
/// hairline edge, 56% tap-outside scrim). Honours
/// [MediaQuery.disableAnimationsOf] and supports `forcedDark` for overlays
/// over video.
abstract final class AppDrawerPanel {
  /// Shows [builder] inside the adaptive drawer / bottom sheet.
  static Future<T?> show<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    bool? side,
    String? barrierLabel,
    double? openHeight,
    double? width,
    bool forcedDark = false,
  }) => showAdaptivePanel<T>(
    context,
    builder: builder,
    side: side,
    barrierLabel: barrierLabel,
    openHeight: openHeight,
    width: width,
    forcedDark: forcedDark,
  );
}

/// Opens a panel adaptively: a bottom sheet with 16 px top corners, drag
/// handle and 56% tap-outside scrim on compact screens, or a directional
/// end-edge drawer (`BorderRadiusDirectional.horizontal(start: 16)`, 1 px
/// hairline edge, 56% scrim) when [side] is true (default when viewport width
/// is at least [sidePanelBreakpoint]).
///
/// Honours [MediaQuery.disableAnimationsOf]. When [forcedDark] is true, the
/// sheet/drawer subtree is wrapped in [LiveTheme.forcedDarkOverlay] using
/// Dark Theater surfaces (`#161922`/`#1E222E`) and `#F2F4F8` ink so overlays
/// above video never flash bright white in light mode.
Future<T?> showAdaptivePanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool? side,
  String? barrierLabel,
  double? openHeight,
  double? width,
  bool forcedDark = false,
}) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final darkOverlayTheme = forcedDark ? LiveTheme.forcedDarkOverlay(context) : null;
  final effectiveTheme = darkOverlayTheme ?? Theme.of(context);
  final effectiveTokens = effectiveTheme.liveColors;
  final surfaceColor = forcedDark ? effectiveTokens.surface : effectiveTokens.elevated;
  final borderColor = effectiveTokens.borderSubtle;

  Widget wrapForcedDark(Widget child) => darkOverlayTheme == null ? child : Theme(data: darkOverlayTheme, child: child);

  // Where the panel goes on a split window (DisplayFeatureSubScreen).
  final bottomAnchor = Offset(rtl ? double.maxFinite : 0, double.maxFinite);
  if (!(side ?? MediaQuery.sizeOf(context).width >= sidePanelBreakpoint)) {
    final height = MediaQuery.sizeOf(context).height;
    final animationStyle = still ? AnimationStyle.noAnimation : null;
    if (openHeight != null) {
      // The sheet's room: under the status bar, below the 48 of the handle.
      final room = height - MediaQuery.paddingOf(context).top - kMinInteractiveDimension;
      final open = room <= 0 ? 1.0 : ((height * openHeight - kMinInteractiveDimension) / room).clamp(0.3, 1.0);
      return showModalBottomSheet<T>(
        context: context,
        anchorPoint: bottomAnchor,
        isScrollControlled: true,
        showDragHandle: !forcedDark,
        useSafeArea: true,
        backgroundColor: surfaceColor,
        barrierColor: AppScrims.modal,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.panelTop),
        clipBehavior: Clip.antiAlias,
        sheetAnimationStyle: animationStyle,
        constraints: const BoxConstraints(),
        builder: (sheetContext) => wrapForcedDark(
          DraggableScrollableSheet(
            key: const ValueKey('panel-docked'),
            expand: false,
            initialChildSize: open,
            // Dragged below this the panel closes.
            minChildSize: open * 0.4,
            snap: true,
            snapSizes: [if (open < 1) open],
            builder: (innerContext, controller) => PrimaryScrollController(
              controller: controller,
              child: forcedDark
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _PanelDragHandle(color: effectiveTokens.inkMuted.withValues(alpha: 0.5)),
                        Expanded(child: Builder(builder: builder)),
                      ],
                    )
                  : Builder(builder: builder),
            ),
          ),
        ),
      );
    }
    return showModalBottomSheet<T>(
      context: context,
      anchorPoint: bottomAnchor,
      isScrollControlled: true,
      showDragHandle: !forcedDark,
      useSafeArea: true,
      backgroundColor: surfaceColor,
      barrierColor: AppScrims.modal,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.panelTop),
      clipBehavior: Clip.antiAlias,
      sheetAnimationStyle: animationStyle,
      constraints: BoxConstraints(maxHeight: height * 0.85),
      builder: (sheetContext) => wrapForcedDark(
        forcedDark
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PanelDragHandle(color: effectiveTokens.inkMuted.withValues(alpha: 0.5)),
                  Flexible(child: Builder(builder: builder)),
                ],
              )
            : Builder(builder: builder),
      ),
    );
  }
  final duration = AppMotion.duration(context, AppDurations.slow);
  return showGeneralDialog<T>(
    context: context,
    anchorPoint: Offset(rtl ? 0 : double.maxFinite, double.maxFinite),
    barrierDismissible: true,
    barrierLabel: barrierLabel ?? MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: AppScrims.modal,
    transitionDuration: duration,
    pageBuilder: (dialogContext, _, _) {
      final targetWidth = width ?? sidePanelWidth;
      final panelWidth = math.min(targetWidth, MediaQuery.sizeOf(dialogContext).width);
      final dialogRtl = Directionality.of(dialogContext) == TextDirection.rtl;
      final content = Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SizedBox(
          key: const ValueKey('side-panel'),
          width: panelWidth,
          height: double.infinity,
          child: Material(
            color: surfaceColor,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadii.panelSideDirectional,
              side: BorderSide(color: borderColor),
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              left: dialogRtl,
              right: !dialogRtl,
              child: Builder(builder: builder),
            ),
          ),
        ),
      );
      return wrapForcedDark(content);
    },
    transitionBuilder: (transitionContext, animation, _, child) {
      if (still || MediaQuery.disableAnimationsOf(transitionContext)) return child;
      final isRtl = Directionality.of(transitionContext) == TextDirection.rtl;
      return SlideTransition(
        position: Tween(begin: Offset(isRtl ? -1 : 1, 0), end: Offset.zero).animate(
          CurvedAnimation(parent: animation, curve: AppCurves.emphasizedDecelerate, reverseCurve: AppCurves.exit),
        ),
        child: child,
      );
    },
  );
}

class _PanelDragHandle extends StatelessWidget {
  const new({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('panel-drag-handle'),
    height: AppSpacing.xl,
    child: Center(
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(color: color, borderRadius: AppRadii.pill),
      ),
    ),
  );
}

/// The unified top header of a panel (PureLive v6.0 Container 2): canonical
/// 18/w600 title, optional [subtitle], optional [actions], and a 48 px `✕`
/// close button.
class PanelHeader extends StatelessWidget {
  /// Creates the header.
  const new({
    required this.title,
    this.subtitle,
    this.closeTooltip,
    this.actions = const [],
    this.onClose,
    this.leading,
    this.titleKey = const ValueKey('panel-title'),
    this.subtitleKey = const ValueKey('panel-subtitle'),
    this.closeKey = const ValueKey('panel-close'),
    super.key,
  });

  /// The panel's name (18/w600).
  final String title;

  /// Optional secondary subtitle line under [title].
  final String? subtitle;

  /// The ✕ button's tooltip; "关闭" by default.
  final String? closeTooltip;

  /// Between the title and ✕.
  final List<Widget> actions;

  /// Closes the panel; null pops the route.
  final VoidCallback? onClose;

  /// Before the title.
  final Widget? leading;

  /// The title's key.
  final Key titleKey;

  /// The subtitle's key.
  final Key subtitleKey;

  /// ✕'s key.
  final Key closeKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: leading == null ? AppSpacing.lg : AppSpacing.xxs,
        end: AppSpacing.xxs,
        top: hasSubtitle ? AppSpacing.xxs : 0,
        bottom: hasSubtitle ? AppSpacing.xxs : 0,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension + 4),
        child: Row(
          children: [
            ?leading,
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      key: titleKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.emphasis.copyWith(color: tokens.ink),
                    ),
                  ),
                  if (hasSubtitle)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle!,
                        key: subtitleKey,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
                      ),
                    ),
                ],
              ),
            ),
            ...actions,
            IconButton(
              key: closeKey,
              tooltip: closeTooltip ?? LiveUiScope.of(context).strings.close,
              color: tokens.inkSecondary,
              onPressed: onClose ?? () => Navigator.of(context).maybePop(),
              icon: const Icon(AppIcons.close, size: AppIconSizes.md),
            ),
          ],
        ),
      ),
    );
  }
}

/// A panel's [header] over its [child]: once the content has scrolled, a 1 px
/// hairline appears under the pinned header. With [expand] the content fills
/// the available height; otherwise the panel sizes to its content.
class PanelFrame extends StatefulWidget {
  /// Creates the frame.
  const new({required this.header, required this.child, this.expand = true, super.key});

  /// The [PanelHeader] (or a drag-wrapper around one).
  final Widget header;

  /// The content.
  final Widget child;

  /// Whether the content fills the panel's height.
  final bool expand;

  @override
  State<PanelFrame> createState() => _PanelFrameState();
}

class _PanelFrameState extends State<PanelFrame> {
  bool _scrolled = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      final scrolled = notification.metrics.extentBefore > 0.5;
      if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final content = NotificationListener<ScrollNotification>(onNotification: _onScroll, child: widget.child);
    return Column(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.header,
        Divider(
          key: const ValueKey('panel-header-line'),
          height: 1,
          thickness: 1,
          color: _scrolled ? LiveColorTokens.of(context).borderSubtle : Colors.transparent,
        ),
        if (widget.expand) Expanded(child: content) else Flexible(child: content),
      ],
    );
  }
}
