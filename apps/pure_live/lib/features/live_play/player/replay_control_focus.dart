import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Enables the existing custom focus frame only inside directional replay controls.
class ReplayControlFocusScope extends InheritedWidget {
  /// Touch, ordinary rooms and controls outside this scope retain their theme.
  const new({required super.child, super.key});

  /// Whether a control is in the local directional replay bar.
  static bool enabledOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReplayControlFocusScope>() != null;

  @override
  bool updateShouldNotify(ReplayControlFocusScope oldWidget) => false;
}

/// Keeps the same button size and focus owner; the frame observes descendant focus.
Widget replayControlFocusFrame(BuildContext context, Widget button) => ReplayControlFocusScope.enabledOf(context)
    ? FocusRing(color: OnVideoColors.foreground, gap: 0, borderRadius: BorderRadius.circular(18), child: button)
    : button;
