import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A shared selection affordance over an existing room card or row. The whole
/// card remains a keyboard and touch target; nested playback actions pause.
class RoomSelectionFrame extends StatefulWidget {
  /// Creates the selection surface without changing the card's geometry.
  const new({
    required this.selected,
    required this.label,
    required this.onToggle,
    required this.child,
    this.radius = 24,
    super.key,
  });

  /// Whether this identity is selected.
  final bool selected;

  /// Accessible room identity text.
  final String label;

  /// Toggles this identity once.
  final VoidCallback onToggle;

  /// The existing card or row.
  final Widget child;

  /// Matches the configured card corners.
  final double radius;
  @override
  State<RoomSelectionFrame> createState() => _RoomSelectionFrameState();
}

class _RoomSelectionFrameState extends State<RoomSelectionFrame> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final corners = BorderRadius.circular(widget.radius);
    return Semantics(
      checked: widget.selected,
      label: widget.label,
      onTap: widget.onToggle,
      focusable: true,
      focused: _focused,
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: corners,
            onTap: widget.onToggle,
            onFocusChange: (value) => setState(() => _focused = value),
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                ExcludeFocus(child: IgnorePointer(child: widget.child)),
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: widget.selected ? colors.primary.withValues(alpha: 0.06) : null,
                        borderRadius: corners,
                        border: widget.selected || _focused
                            ? Border.all(color: colors.primary, width: _focused ? 3 : 2)
                            : null,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: colors.surface, shape: BoxShape.circle),
                      child: Icon(
                        widget.selected ? AppIcons.choiceOn : AppIcons.choiceOff,
                        color: widget.selected ? colors.primary : colors.onSurfaceVariant,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
