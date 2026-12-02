import 'package:flutter/widgets.dart';

/// Acquires one active UI consumer without coupling shared widgets to transport.
typedef LiveImageRequestFactory = LiveImageRequestHandle Function({required String url, required String cacheKey});

/// One consumer of a managed image request. Each acquisition owns its handle.
abstract interface class LiveImageRequestHandle {
  /// Managed memory key; the application maps it to the original disk key.
  String get cacheKey;

  /// Private request hints, stripped by the application's transport bridge.
  Map<String, String> get headers;

  /// Whether this terminal error permits a bounded, targeted memory retry.
  bool canRetry(Object error);

  /// Releases this consumer without failing a normally paused shared request.
  void dispose();
}

/// Whether descendant images belong to the currently relevant page.
/// Nested scopes combine with AND; an inner page cannot activate a hidden one.
class LiveImageRequestScope extends StatelessWidget {
  /// Provides [active] relevance to [child].
  const new({required this.active, required this.child, super.key});

  /// Only a settled, visible page may acquire managed image work.
  final bool active;

  /// The page or subtree whose requests share this relevance.
  final Widget child;

  /// Current combined relevance, true outside an explicit scope.
  static bool isActiveOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ImageRequestActivity>()?.active ?? true;

  @override
  Widget build(BuildContext context) => _ImageRequestActivity(active: active && isActiveOf(context), child: child);
}

class _ImageRequestActivity extends InheritedWidget {
  const new({required this.active, required super.child});

  final bool active;

  @override
  bool updateShouldNotify(_ImageRequestActivity oldWidget) => active != oldWidget.active;
}
