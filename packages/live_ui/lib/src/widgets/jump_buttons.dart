import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/motion.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:material_ui/material_ui.dart';

/// How far a list scrolls before "to top" shows (3.x `BasePageView`: 400).
const double jumpButtonsThreshold = 400;

/// Floating "to top" and "to bottom" buttons for long scrolling lists
/// (`DS-078`): hidden until the list moves, honoring
/// `MediaQuery.disableAnimationsOf` (instant scale & `jumpTo`), framed with
/// L3 elevated surface + 1 px hairline + canonical [FocusRing].
class ScrollJumpButtons extends StatefulWidget {
  /// Creates the buttons for [controller].
  const new({
    required this.controller,
    required this.heroTag,
    required this.topTooltip,
    required this.bottomTooltip,
    super.key,
  });

  /// The list's position.
  final ScrollController controller;

  /// Unique per page (two lists may be alive at once).
  final String heroTag;

  /// "回到顶部".
  final String topTooltip;

  /// "到底部".
  final String bottomTooltip;

  @override
  State<ScrollJumpButtons> createState() => _ScrollJumpButtonsState();
}

class _ScrollJumpButtonsState extends State<ScrollJumpButtons> {
  bool _top = false;
  bool _bottom = false;

  /// Whether the list has moved since the buttons came: a list that opens
  /// at its top shows no "to bottom" until the user scrolls.
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void didUpdateWidget(ScrollJumpButtons oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
      _scrolled = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    _scrolled = true;
    _sync();
  }

  void _sync() {
    if (!mounted) return;
    final controller = widget.controller;
    if (!controller.hasClients || controller.positions.length != 1) {
      if (_top || _bottom) setState(() => _top = _bottom = false);
      return;
    }
    final position = controller.position;
    if (!_scrolled && position.hasPixels && position.pixels > position.minScrollExtent) _scrolled = true;
    final top = _scrolled && position.pixels > jumpButtonsThreshold;
    final bottom = _scrolled && position.maxScrollExtent - position.pixels > jumpButtonsThreshold;
    if (top != _top || bottom != _bottom) {
      setState(() {
        _top = top;
        _bottom = bottom;
      });
    }
  }

  void _jump({required bool up}) {
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final target = up ? 0.0 : controller.position.maxScrollExtent;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      controller.jumpTo(target);
      return;
    }
    final distance = (target - controller.offset).abs();
    controller.animateTo(
      target,
      duration: Duration(milliseconds: (180 + distance / 8).round().clamp(220, 520)),
      curve: AppCurves.standard,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final duration = AppMotion.duration(context, AppDurations.normal);
    Widget button({required bool shown, required bool up}) => AnimatedScale(
      scale: shown ? 1 : 0,
      duration: duration,
      curve: AppCurves.standard,
      child: ExcludeFocus(
        excluding: !shown,
        child: FocusRing(
          borderRadius: AppRadii.pill,
          child: FloatingActionButton.small(
            key: ValueKey(up ? 'jump-top' : 'jump-bottom'),
            heroTag: '${widget.heroTag}-${up ? 'top' : 'bottom'}',
            elevation: 3,
            focusElevation: 3,
            hoverElevation: 4,
            highlightElevation: 3,
            shape: CircleBorder(side: BorderSide(color: tokens.borderSubtle)),
            backgroundColor: tokens.elevated,
            foregroundColor: tokens.ink,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            tooltip: up ? widget.topTooltip : widget.bottomTooltip,
            onPressed: shown ? () => _jump(up: up) : null,
            child: Icon(up ? AppIcons.toTop : AppIcons.toBottom),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(shown: _top, up: true),
        button(shown: _bottom, up: false),
      ],
    );
  }
}
