import 'package:flutter/widgets.dart';

/// Connects the page's remote keys to its existing, layout-stable player.
/// No player, focus node or playback resource is owned by this relay.
final class ReplayRemoteBinding {
  Object? _owner;
  KeyEventResult Function(KeyEvent, bool)? _key;
  bool Function()? _cancel;

  /// Only the attached player handles the surface's keys.
  void attach(
    Object owner, {
    required KeyEventResult Function(KeyEvent, bool) onKey,
    required bool Function() onCancel,
  }) {
    _owner = owner;
    _key = onKey;
    _cancel = onCancel;
  }

  /// A retiring old layout cannot detach its replacement.
  void detach(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _key = null;
    _cancel = null;
  }

  /// Focused controls get their own directions before the surface does.
  KeyEventResult handle(KeyEvent event, {required bool surfaceFocused}) =>
      _key?.call(event, surfaceFocused) ?? KeyEventResult.ignored;

  /// Back cancels an uncommitted preview before leaving fullscreen.
  bool cancelInteraction() => _cancel?.call() ?? false;
}
