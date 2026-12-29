import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'interaction_64.dart';
import 'motion_64.dart';
import 'tokens_64.dart';

enum CursorBarStyle64 { underline, capsule }

@immutable
class CursorTabItem64 {
  const CursorTabItem64({
    required this.id,
    required this.label,
    this.badgeCount,
    this.icon,
    this.activeIcon,
    this.key,
    this.focusNode,
    this.onFocusChange,
  });

  final String id;
  final String label;
  final int? badgeCount;
  final IconData? icon;
  final IconData? activeIcon;
  final Key? key;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
}

/// NF-Motion Rule 1 + NF-Spring: Strictly ONE opaque physical cursor glides
/// across slots using second-order Hooke [SpringSimulation] with 100% velocity
/// inheritance on mid-flight interruptions.
class SingleCursorTabBar64 extends StatefulWidget {
  const SingleCursorTabBar64({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.style = CursorBarStyle64.underline,
    this.compact = false,
    this.showCount = true,
    this.showZeroCount = false,
    this.centerItems = false,
    this.expandSlots = false,
    this.height = 44,
    this.onLongPressItem,
    this.itemWrapper,
  });

  final List<CursorTabItem64> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final CursorBarStyle64 style;
  final bool compact;
  final bool showCount;
  final bool showZeroCount;
  final bool centerItems;
  final bool expandSlots;
  final double height;
  final ValueChanged<int>? onLongPressItem;
  final Widget Function(
    BuildContext context,
    int index,
    CursorTabItem64 item,
    Widget child,
  )? itemWrapper;

  @override
  State<SingleCursorTabBar64> createState() => _SingleCursorTabBar64State();
}

class _SingleCursorTabBar64State extends State<SingleCursorTabBar64>
    with TickerProviderStateMixin {
  final List<GlobalKey> _slotKeys = [];
  final GlobalKey _trackKey = GlobalKey();

  late final AnimationController _leftCtrl;
  late final AnimationController _widthCtrl;
  bool _measured = false;
  double _targetLeft = 0;
  double _targetWidth = 0;

  @override
  void initState() {
    super.initState();
    _leftCtrl = AnimationController.unbounded(vsync: this, value: 0);
    _widthCtrl = AnimationController.unbounded(vsync: this, value: 0);
    _syncKeys();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure(animate: false));
  }

  @override
  void didUpdateWidget(covariant SingleCursorTabBar64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncKeys();
    final changedSelection = oldWidget.selectedIndex != widget.selectedIndex;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _measure(animate: changedSelection),
    );
  }

  @override
  void dispose() {
    _leftCtrl.dispose();
    _widthCtrl.dispose();
    super.dispose();
  }

  void _syncKeys() {
    while (_slotKeys.length < widget.items.length) {
      _slotKeys.add(GlobalKey());
    }
    if (_slotKeys.length > widget.items.length) {
      _slotKeys.removeRange(widget.items.length, _slotKeys.length);
    }
  }

  void _measure({required bool animate}) {
    if (!mounted) return;
    if (widget.items.isEmpty || widget.selectedIndex < 0) {
      _measured = false;
      return;
    }
    final idx = widget.selectedIndex.clamp(0, widget.items.length - 1);
    final trackBox = _trackKey.currentContext?.findRenderObject() as RenderBox?;
    final slotBox =
        _slotKeys[idx].currentContext?.findRenderObject() as RenderBox?;
    if (trackBox == null ||
        slotBox == null ||
        !trackBox.hasSize ||
        !slotBox.hasSize) {
      return;
    }
    final topLeft = slotBox.localToGlobal(Offset.zero, ancestor: trackBox);
    final nextLeft = topLeft.dx;
    final nextWidth = slotBox.size.width;

    final cfg = InteractionConfig64.of(context);
    final snapImmediate = !_measured ||
        !animate ||
        cfg.reducedMotion ||
        cfg.motionProfile == MotionProfile64.ink;

    if (!_measured) {
      _measured = true;
      _targetLeft = nextLeft;
      _targetWidth = nextWidth;
      _leftCtrl.value = nextLeft;
      _widthCtrl.value = nextWidth;
      setState(() {});
      return;
    }

    if ((nextLeft - _targetLeft).abs() < 0.4 &&
        (nextWidth - _targetWidth).abs() < 0.4) {
      return;
    }

    _targetLeft = nextLeft;
    _targetWidth = nextWidth;

    if (snapImmediate) {
      _leftCtrl.stop();
      _widthCtrl.stop();
      _leftCtrl.value = nextLeft;
      _widthCtrl.value = nextWidth;
      return;
    }

    final spring = MotionTokens64.springFor(cfg.motionProfile);
    _leftCtrl.animateWith(
      SpringSimulation(spring, _leftCtrl.value, nextLeft, _leftCtrl.velocity),
    );
    _widthCtrl.animateWith(
      SpringSimulation(spring, _widthCtrl.value, nextWidth, _widthCtrl.velocity),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final isCapsule = widget.style == CursorBarStyle64.capsule;

    Widget buildSlot(int i, CursorTabItem64 item) {
      final selected = i == widget.selectedIndex;
      final labelColor = selected ? tokens.accent : tokens.inkMuted;
      final countColor = selected ? tokens.accent : tokens.inkSubtle;
      final hPad = widget.compact ? 7.0 : 11.0;

      Widget inner = Container(
        key: _slotKeys[i],
        height: widget.height,
        padding: EdgeInsets.symmetric(horizontal: hPad),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.icon != null) ...[
              Icon(
                selected ? (item.activeIcon ?? item.icon!) : item.icon!,
                size: widget.compact ? 17 : 19,
                color: labelColor,
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: widget.compact ? 13.5 : 15,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: labelColor,
                  height: 1.2,
                ),
              ),
            ),
            if (widget.showCount &&
                item.badgeCount != null &&
                (widget.showZeroCount || item.badgeCount! > 0)) ...[
              const SizedBox(width: 4),
              Text(
                item.badgeCount! > 999 ? '999+' : '${item.badgeCount}',
                style: TextStyle(
                  fontSize: widget.compact ? 11.5 : 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: countColor,
                  height: 1.2,
                ),
              ),
            ],
          ],
        ),
      );

      inner = Semantics(
        key: item.key,
        selected: selected,
        button: true,
        label: item.badgeCount != null
            ? '${item.label} ${item.badgeCount}'
            : item.label,
        child: TactilePressable64(
          focusNode: item.focusNode,
          onFocusChange: item.onFocusChange,
          onTap: () {
            Haptics64.tick(context);
            widget.onSelect(i);
          },
          onLongPress: widget.onLongPressItem != null
              ? () {
                  Haptics64.confirm(context);
                  widget.onLongPressItem!(i);
                }
              : null,
          borderRadius: BorderRadius.circular(isCapsule ? 20 : 10),
          child: inner,
        ),
      );

      if (widget.itemWrapper != null) {
        inner = widget.itemWrapper!(context, i, item, inner);
      }
      return widget.expandSlots ? Expanded(child: inner) : inner;
    }

    final row = Row(
      mainAxisSize: widget.expandSlots ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: widget.centerItems
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [for (int i = 0; i < widget.items.length; i++) buildSlot(i, widget.items[i])],
    );

    final track = SizedBox(
      key: _trackKey,
      height: widget.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (_measured)
            AnimatedBuilder(
              animation: Listenable.merge([_leftCtrl, _widthCtrl]),
              builder: (context, _) {
                final curLeft = _leftCtrl.value;
                final curWidth = _widthCtrl.value.clamp(0.0, 2000.0);
                if (isCapsule) {
                  return Positioned(
                    left: curLeft + 2,
                    top: 3,
                    bottom: 3,
                    width: (curWidth - 4).clamp(0.0, 2000.0),
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.accentSoft,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: tokens.accent.withValues(alpha: 0.22),
                            width: 0.8,
                          ),
                        ),
                      ),
                    ),
                  );
                }
                final barWidth = (curWidth - 14).clamp(20.0, curWidth);
                return Positioned(
                  left: curLeft + (curWidth - barWidth) * 0.5,
                  bottom: 0,
                  width: barWidth,
                  height: 2.8,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                );
              },
            ),
          row,
        ],
      ),
    );

    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _measure(animate: false),
        );
        return false;
      },
      child: SizeChangedLayoutNotifier(child: track),
    );
  }
}
