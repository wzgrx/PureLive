import 'package:flutter/widgets.dart';
import 'layout64.dart';

export 'layout64.dart' show Part64, ZonePersistenceStore64;

class LayoutStoreScope64 extends InheritedWidget {
  const LayoutStoreScope64({super.key, required this.store, required super.child});
  final ZonePersistenceStore64 store;
  @override
  bool updateShouldNotify(LayoutStoreScope64 oldWidget) => store != oldWidget.store;
}

/// Embed the shared editor in a real scrolling surface. The app supplies
/// preferences above Navigator so sheets and pushed routes keep the same store.
class LayoutDock64 extends StatelessWidget {
  const LayoutDock64({
    super.key, required this.surface, required this.zones,
    required this.parts, required this.builder, this.compactHost = true,
  });
  final String surface;
  final Map<String,String> zones;
  final List<Part64> parts;
  final Widget Function(Widget Function(String) lane) builder;
  final bool compactHost;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LayoutStoreScope64>();
    return Workbench64(
      surface: surface, zones: zones, parts: parts, builder: builder,
      compactHost: compactHost, store: scope?.store,
    );
  }
}
