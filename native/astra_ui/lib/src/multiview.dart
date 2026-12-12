import 'package:material_ui/material_ui.dart';

enum MatrixLayout { single, duo, grid, overlay }

/// Stable room IDs are provided by the host, and include the platform ID.
@immutable
class Channel {
  const Channel(
    this.id,
    this.host,
    this.title, {
    this.preview,
    this.description,
    this.live = true,
  });
  final String id, host, title;
  final String? description;
  final bool live;
  final ImageProvider? preview;
}

@immutable
class ViewingSelection {
  ViewingSelection({
    required List<String?> slots,
    this.layout = MatrixLayout.grid,
    this.active = 0,
    this.sound = 0,
    this.full = false,
  }) : slots = List.unmodifiable(slots) {
    if (slots.length != 4 ||
        slots.whereType<String>().toSet().length !=
            slots.whereType<String>().length)
      throw ArgumentError('Expected four slots with distinct room IDs');
    if (active < 0 ||
        active >= count ||
        sound < -1 ||
        sound >= count ||
        sound >= 0 && slots[sound] == null)
      throw ArgumentError('Invalid selection or audio');
  }
  final List<String?> slots;
  final MatrixLayout layout;
  final int active, sound;
  final bool full;
  int get count => switch (layout) {
    MatrixLayout.single => 1,
    MatrixLayout.duo => 2,
    _ => 4,
  };
  ViewingSelection copy({
    int? active,
    int? sound,
    MatrixLayout? layout,
    bool? full,
    List<String?>? slots,
  }) => ViewingSelection(
    active: active ?? this.active,
    sound: sound ?? this.sound,
    layout: layout ?? this.layout,
    full: full ?? this.full,
    slots: slots ?? this.slots,
  );
  ViewingSelection select(int n) =>
      copy(active: n, full: slots[n] == null ? false : full);
  ViewingSelection changeLayout(MatrixLayout value) {
    final capacity = value == MatrixLayout.single
        ? 1
        : value == MatrixLayout.duo
        ? 2
        : 4;
    final next = value == MatrixLayout.single && active != 0 ? swap(0) : this;
    return next.copy(
      layout: value,
      active: next.active < capacity ? next.active : 0,
      sound: next.sound < capacity ? next.sound : -1,
    );
  }

  ViewingSelection swap(int i) {
    if (i < 0 || i >= count) throw RangeError.index(i, slots);
    final next = [...slots];
    next[active] = slots[i];
    next[i] = slots[active];
    return copy(
      slots: next,
      active: i,
      sound: sound == active
          ? i
          : sound == i
          ? active
          : sound,
    );
  }

  ViewingSelection replace(String? id) {
    final next = [...slots], before = id == null ? -1 : slots.indexOf(id);
    if (before == active) return this;
    if (before >= 0) next[before] = slots[active];
    next[active] = id;
    var audio = sound;
    if (sound >= 0 && before == sound) {
      audio = active;
    } else if (sound == active && id == null) {
      audio = -1;
    } else if (sound == active && before >= 0) {
      audio = before < count ? before : -1;
    }
    return copy(slots: next, sound: audio, full: id == null ? false : full);
  }
}

/// A controlled view. Decoder sessions, playlist data and keyboard navigation
/// across host windows stay with the owning application.
class MultiRoomPanel extends StatefulWidget {
  const MultiRoomPanel({
    super.key,
    required this.value,
    required this.onChange,
    required this.video,
    required this.sources,
    required this.catalogue,
    required this.onBack,
    required this.onSettings,
    this.immersive = false,
    this.mixed = false,
    this.onLink,
    this.onSource,
    this.onSlotMenu,
    this.obscureLabels = false,
    this.vertical = false,
  });
  final ViewingSelection value;
  final ValueChanged<ViewingSelection> onChange;
  final Widget Function(String id, bool audible) video;
  final List<Channel> catalogue;
  final Map<String, List<String>> sources;
  final VoidCallback onBack, onSettings;
  final bool immersive, mixed, obscureLabels, vertical;
  final ValueChanged<String>? onLink, onSource;
  final ValueChanged<int>? onSlotMenu;
  @override
  State<MultiRoomPanel> createState() => _MultiRoomPanelState();
}

class _MultiRoomPanelState extends State<MultiRoomPanel> {
  ViewingSelection get v => widget.value;
  final input = TextEditingController();
  String? source;
  String get sound => v.sound < 0
      ? '已静音'
      : widget.mixed
      ? '多路声音'
      : '声音 · ' + (v.sound + 1).toString() + ' 号';
  String get caption =>
      (v.slots[v.active] == null ? '添加到第 ' : '更换第 ') +
      (v.active + 1).toString() +
      ' 格';
  Map<String, Channel> get catalogue => {
    for (final item in widget.catalogue) item.id: item,
  };
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Widget button(IconData i, String tip, VoidCallback action) =>
      IconButton(tooltip: tip, icon: Icon(i), onPressed: action);
  Widget modes(bool portrait) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final layout in MatrixLayout.values)
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: v.layout == layout
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : null,
              minimumSize: const Size(40, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () => widget.onChange(v.changeLayout(layout)),
            child: Text(
              [
                '单画面',
                portrait ? '上下' : '左右双画面',
                portrait ? '四格' : '四宫格',
                portrait ? '主辅' : '主辅叠加',
              ][layout.index],
            ),
          ),
      ],
    ),
  );
  Widget get soundPicker => PopupMenuButton<int>(
    tooltip: '声音来源',
    icon: Icon(v.sound < 0 ? Icons.volume_off : Icons.volume_up),
    onSelected: (slot) => widget.onChange(v.copy(sound: slot)),
    itemBuilder: (_) => [
      for (int i = 0; i < v.count; i++)
        if (v.slots[i] != null)
          PopupMenuItem(
            value: i,
            child: Text(
              (i + 1).toString() +
                  ' 号 · ' +
                  (catalogue[v.slots[i]]?.host ?? '直播间'),
            ),
          ),
      const PopupMenuItem(value: -1, child: Text('全部静音')),
    ],
  );
  Widget get actions => PopupMenuButton<int>(
    tooltip: '当前画面设置',
    icon: const Icon(Icons.tune),
    onSelected: (i) => widget.onChange(i < 0 ? v.replace(null) : v.swap(i)),
    itemBuilder: (_) => [
      for (int i = 0; i < v.count; i++)
        if (i != v.active)
          PopupMenuItem(
            value: i,
            child: Text('和第 ' + (i + 1).toString() + ' 格交换'),
          ),
      if (v.slots[v.active] != null)
        const PopupMenuItem(value: -1, child: Text('移除当前画面')),
    ],
  );
  Widget get expand => button(
    v.full ? Icons.fullscreen_exit : Icons.fullscreen,
    v.full ? '退出全屏' : '全屏',
    () => widget.onChange(v.copy(full: !v.full)),
  );
  Widget picker() {
    final group = widget.sources.containsKey(source)
        ? source
        : widget.sources.keys.firstOrNull;
    final candidates = widget.sources[group]?.toSet() ?? <String>{};
    final query = input.text.trim().toLowerCase();
    final items = widget.catalogue
        .where(
          (c) =>
              candidates.contains(c.id) &&
              [
                c.host,
                c.title,
                c.id,
              ].any((s) => s.toLowerCase().contains(query)),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 42,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(sound, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
          TextField(
            controller: input,
            onSubmitted: widget.onLink,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.search),
              hintText: '主播、标题或房间号',
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final name in widget.sources.keys)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        source = name;
                        input.clear();
                      });
                      widget.onSource?.call(name);
                    },
                    child: Text(
                      name,
                      style: TextStyle(
                        fontWeight: group == name
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: TextButton(
                      onPressed: () => setState(input.clear),
                      child: Text(query.isEmpty ? '暂无直播间' : '清除搜索'),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey((group, query)),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final room = items[i],
                          slot = v.slots
                              .take(v.count)
                              .toList()
                              .indexOf(room.id);
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        dense: true,
                        key: ValueKey('candidate-' + room.id),
                        selected: slot == v.active,
                        selectedTileColor: Theme.of(context)
                            .colorScheme
                            .secondaryContainer,
                        leading: room.preview == null
                            ? const Icon(Icons.live_tv)
                            : Image(
                                image: room.preview!,
                                width: 64,
                                height: 36,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const Icon(Icons.live_tv),
                              ),
                        title: Text(
                          room.title,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                        subtitle: Text(
                          (slot < 0
                                  ? room.live
                                        ? '直播中'
                                        : '选台'
                                  : '第 ' + (slot + 1).toString() + ' 格') +
                              ' · ' +
                              (room.description ?? room.id),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Icon(
                          slot < 0
                              ? Icons.add_circle_outline
                              : slot == v.active
                              ? Icons.check_circle
                              : Icons.swap_horiz,
                        ),
                        onTap: () {
                          input.clear();
                          widget.onChange(v.replace(room.id));
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget tile(int i) {
    final id = v.slots[i];
    final isMain = v.layout == MatrixLayout.overlay && i == 0;
    return Semantics(
      selected: v.active == i,
      label: '第 ' + (i + 1).toString() + ' 格',
      button: true,
      child: InkWell(
        key: ValueKey('slot-' + i.toString()),
        onTap: () => widget.onChange(v.select(i)),
        onSecondaryTap: widget.onSlotMenu == null
            ? null
            : () => widget.onSlotMenu!(i),
        onLongPress: widget.onSlotMenu == null
            ? null
            : () => widget.onSlotMenu!(i),
        child: Container(
          margin: const EdgeInsets.all(2),
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(
            border: Border.all(
              color: v.active == i && !widget.immersive
                  ? const Color(0xff68adff)
                  : Colors.transparent,
              width: 2,
            ),
            borderRadius: BorderRadius.circular(6),
          ),
          decoration: BoxDecoration(
            color: const Color(0xff101620),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (id != null)
                IgnorePointer(child: widget.video(id, v.sound == i))
              else
                const Center(
                  child: Icon(Icons.add_circle_outline, color: Colors.white),
                ),
              if (!widget.immersive && !widget.obscureLabels)
                Positioned(
                  top: 4,
                  left: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: v.active == i
                          ? const Color(0xff235bc6)
                          : Colors.black54,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        (i + 1).toString(),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              if (id != null && !widget.immersive && !widget.obscureLabels)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: FractionallySizedBox(
                    widthFactor: isMain ? 0.67 : 1.0,
                    child: ColoredBox(
                      color: Colors.black54,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                catalogue[id]?.host ?? id,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Icon(
                              v.sound == i || (widget.mixed && v.sound >= 0)
                                  ? Icons.volume_up
                                  : Icons.volume_off,
                              color: Colors.white,
                              size: 17,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget wall(bool portrait) => Material(
    color: Colors.black,
    child: LayoutBuilder(
      builder: (_, c) {
        final overlay = v.layout == MatrixLayout.overlay;
        final count = v.count;
        final cols =
            widget.vertical || portrait && (v.full || count == 2) || count == 1
            ? 1
            : 2;
        final w = c.maxWidth / cols, h = c.maxHeight / (count / cols);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (overlay) ...[
              tile(0),
              for (int i = 1; i < 4; i++)
                Positioned(
                  width: c.maxWidth * .29,
                  height: c.maxHeight * .30,
                  top: c.maxHeight * (.025 + (i - 1) * .325),
                  right: c.maxWidth * .02,
                  child: tile(i),
                ),
            ] else
              for (int i = 0; i < count; i++)
                Positioned(
                  left: (i % cols) * w,
                  top: (i ~/ cols) * h,
                  width: w,
                  height: h,
                  child: tile(i),
                ),
          ],
        );
      },
    ),
  );
  @override
  Widget build(BuildContext context) => Material(
    child: SafeArea(
      child: LayoutBuilder(
        builder: (_, c) {
          final portrait =
              c.maxWidth < 600 && c.maxWidth <= c.maxHeight || c.maxWidth < 480;
          if (c.maxHeight < 285) return wall(portrait);
          if (v.full && widget.immersive) return wall(portrait);
          if (v.full)
            return Column(
              children: [
                Expanded(child: wall(portrait)),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => widget.onChange(v.copy(full: false)),
                        child: Text(
                          '第 ' + (v.active + 1).toString() + ' 格选台',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    Text(sound, style: const TextStyle(fontSize: 12)),
                    soundPicker,
                    if (widget.onSlotMenu != null)
                      button(Icons.more_horiz, '更多', widget.onSettings),
                    actions,
                    expand,
                  ],
                ),
              ],
            );
          return Column(
            children: [
              Row(
                children: [
                  button(Icons.arrow_back, '返回', widget.onBack),
                  const Expanded(
                    child: Text(
                      '多画面',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  button(Icons.more_vert, '多画面设置', widget.onSettings),
                  actions,
                  expand,
                ],
              ),
              Row(
                children: [
                  Expanded(child: modes(portrait)),
                  soundPicker,
                ],
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, body) {
                    if (portrait)
                      return Column(
                        children: [
                          SizedBox(
                            height: (c.maxWidth * .65).clamp(
                              0.0,
                              (body.maxHeight - 161).clamp(
                                0.0,
                                body.maxHeight * .48,
                              ),
                            ),
                            child: wall(true),
                          ),
                          Expanded(child: picker()),
                        ],
                      );
                    return Row(
                      children: [
                        Expanded(child: wall(false)),
                        SizedBox(
                          width: (body.maxWidth * .31).clamp(286.0, 398.0),
                          child: picker(),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
