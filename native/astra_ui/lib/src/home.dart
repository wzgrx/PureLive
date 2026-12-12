import 'package:material_ui/material_ui.dart';

/// Host shell. The page builder receives a callback that the following view
/// invokes on selection mode changes. Route state remains owned by the caller.
class AstraHomeShell extends StatefulWidget {
  const AstraHomeShell({
    super.key,
    required this.index,
    required this.onSelect,
    required this.body,
    this.selecting = false,
    this.showWallpaper = false,
  });
  final int index;
  final bool selecting;
  final bool showWallpaper;
  final ValueChanged<int> onSelect;
  final Widget Function(BuildContext context, ValueChanged<bool> onSelection)
  body;

  @override
  State<AstraHomeShell> createState() => _AstraHomeShellState();
}

class _AstraHomeShellState extends State<AstraHomeShell> {
  static const destinations = [
    (Icons.favorite_border, Icons.favorite, '关注'),
    (Icons.local_fire_department_outlined, Icons.local_fire_department, '热门'),
    (Icons.category_outlined, Icons.category, '分区'),
    (Icons.album_outlined, Icons.album, '录制中心'),
    (Icons.search, Icons.search, '搜索'),
    (Icons.history, Icons.history, '历史记录'),
    (Icons.settings_outlined, Icons.settings, '设置'),
  ];
  late bool selecting = widget.selecting;
  @override
  void didUpdateWidget(AstraHomeShell old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index || widget.selecting != old.selecting)
      selecting = widget.selecting;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final rail = media.width >= 600 || media.width > media.height;
    final bottom = !rail && !selecting;
    return Scaffold(
      backgroundColor: widget.showWallpaper ? Colors.transparent : null,
      bottomNavigationBar: !bottom
          ? null
          : SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(12, 4, 12, 14),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: NavigationBar(
                  height: 66,
                  selectedIndex: widget.index.clamp(0, 3),
                  onDestinationSelected: widget.onSelect,
                  destinations: [
                    for (final d in destinations.take(4))
                      NavigationDestination(
                        icon: Icon(d.$1),
                        selectedIcon: Icon(d.$2),
                        label: d.$3,
                      ),
                  ],
                ),
              ),
            ),
      body: SafeArea(
        bottom: !bottom,
        child: Row(
          children: [
            if (rail)
              SizedBox(
                width: media.height < 480 ? 64 : 78,
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    for (int i = 0; i < destinations.length; i++)
                      Semantics(
                        selected: i == widget.index,
                        button: true,
                        child: InkWell(
                          onTap: () => widget.onSelect(i),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: i == widget.index
                                  ? Theme.of(context)
                                        .colorScheme
                                        .secondaryContainer
                                  : null,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  i == widget.index
                                      ? destinations[i].$2
                                      : destinations[i].$1,
                                  size: 20,
                                ),
                                Text(
                                  destinations[i].$3,
                                  style: const TextStyle(fontSize: 11),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: widget.body(context, (v) {
                if (mounted && selecting != v) setState(() => selecting = v);
              }),
            ),
          ],
        ),
      ),
    );
  }
}
