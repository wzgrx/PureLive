import 'package:flutter/widgets.dart';

/// Owned transient modes handle Back before a home shell backgrounds the app.
/// The active page key prevents a cached, hidden tab from consuming it.
final class PageBackHandlers {
  final Map<Object, ({String page, bool Function() consume})> _entries = {};

  /// Registers or replaces one owner's current handler.
  void register(Object owner, {required String page, required bool Function() consume}) =>
      _entries[owner] = (page: page, consume: consume);

  /// Removes only this owner when it leaves its scope.
  void remove(Object owner) => _entries.remove(owner);

  /// Gives the visible page's most recent handler first refusal.
  bool consume(String page) {
    for (final entry in _entries.values.toList().reversed) {
      if (entry.page == page && entry.consume()) return true;
    }
    return false;
  }

  /// Releases every child reference when the shell leaves.
  void clear() => _entries.clear();
}

/// The local home route's Back owner; separate windows/routes stay independent.
class PageBackScope extends InheritedWidget {
  /// Supplies this shell's handlers to its cached pages.
  const new({required this.handlers, required super.child, super.key});

  /// Handlers owned by this shell.
  final PageBackHandlers handlers;

  /// The nearest shell, null for standalone pages.
  static PageBackHandlers? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageBackScope>()?.handlers;
  @override
  bool updateShouldNotify(PageBackScope oldWidget) => !identical(handlers, oldWidget.handlers);
}
