part of 'framework.dart';

/// Placement belongs to a device profile. Content preferences belong to a page.
const _main64 = <String, (String, IconData, IconData)>{
  'Favorite': ('关注', AstraIcons.heart, AstraIcons.heartActive),
  'Popular': ('热门', AstraIcons.hot, AstraIcons.hotActive),
  'Areas': ('分区', AstraIcons.area, AstraIcons.areaActive),
  'RecordPage': ('录制', AstraIcons.rec, AstraIcons.recActive),
  'History': ('观看历史', AstraIcons.recent, AstraIcons.recentActive),
  'Toolbox': ('链接解析', Icons.link_rounded, Icons.link_rounded),
  'Multiview': ('多画面', AstraIcons.grid, AstraIcons.gridActive),
  'ReplayArchives': ('直播回放', AstraIcons.rewind, AstraIcons.rewindActive),
  'Search': ('搜索', AstraIcons.search, AstraIcons.searchActive),
  'Settings': ('设置', AstraIcons.prefs, AstraIcons.prefsActive),
  'FavoriteAreas': ('关注分区', Icons.bookmarks_outlined, Icons.bookmarks_rounded),
  'Iptv': ('网络电视', AstraIcons.cast, AstraIcons.castActive),
  'About': ('关于', Icons.info_outline_rounded, Icons.info_rounded),
};
const _defaultMenu = [
  'History',
  'Toolbox',
  'Multiview',
  'ReplayArchives',
  'Settings',
];
const _defaultBar = ['Favorite', 'Popular', 'Areas', 'RecordPage'];
const _orgNames = ['界面与外观', '播放与互动', '平台与来源', '互联、数据与系统'];
const _barShort = {
  'ReplayArchives': '回放',
  'Toolbox': '链接',
  'Multiview': '多画面',
  'History': '历史',
  'FavoriteAreas': '关注区',
  'Iptv': '电视',
};
const _limits64 = {
  'density': 3,
  'recordDensity': 2,
  'batchBadge': 2,
  'batchCheck': 2,
  'batchDensity': 2,
  'recordButton': 2,
  'recordCover': 2,
  'headDock': 4,
  'frozen': 2,
  'counts': 2,
  'marks': 2,
  'head': 2,
  'filter': 2,
  'align': 3,
  'columns': 7,
  'card': 3,
  'gap': 3,
  'section': 2,
  'navSide': 5,
  'tvSide': 2,
  'labels': 2,
  'history': 2,
  'dock': 2,
  'cardTime': 2,
  'marquee': 2,
  'avatar': 2,
  'more': 2,
  'chatSide': 3,
  'chatWidth': 4,
  'size': 3,
  'chatRows': 3,
  'subCorner': 4,
  'wallAxis': 3,
  'wallGap': 3,
  'details': 2,
  'shape': 3,
  'meta': 2,
  'header': 2,
  'style': 3,
  'margin': 3,
  'read': 3,
  'name': 2,
  'controls': 2,
};
Map<String, dynamic> readLayout64(dynamic input) {
  final result = <String, dynamic>{};
  if (input is! Map) return result;
  for (final e in input.entries) {
    final k = e.key, v = e.value;
    if (k is! String) continue;
    if (k == 'cardBadge' ||
        k == 'cardState' ||
        k == 'cardHeader' ||
        k == 'cardInfo' ||
        k == 'cardFreeze') {
      if (v == 0 || v == 1) result[k] = v;
    }
    if (k == 'siteOrder' &&
        v is List &&
        v.length == _sources64.length &&
        v.toSet().containsAll(_sources64.keys))
      result[k] = List<String>.from(v);
    if (k == 'siteHidden' &&
        v is List &&
        v.length < _sources64.length &&
        v.every(_sources64.containsKey))
      result[k] = v.toSet().toList();
    if (k == 'zoneItems' && v is Map) result[k] = _validatePieces(v);
    if (_limits64.containsKey(k) && v is int && v >= 0 && v < _limits64[k]!)
      result[k] = v;
    if (k == 'start' && _sectionIds64.contains(v)) result[k] = v;
    if (k.startsWith('rails@') &&
        _sectionIds64.contains(k.substring(6)) &&
        validStudioRails64(v)) {
      result[k] = _DockState.from(v, false).save();
    }
    if (k.contains('@') && v is int) {
      final keys = k.split('@');
      if (keys.length == 2 &&
          _personalFields.contains(keys.first) &&
          _sectionIds64.contains(keys.last) &&
          v >= 0 &&
          v < _limits64[keys.first]!)
        result[k] = v;
    }
    if (v is List && v.toSet().length == v.length) {
      if (k == 'tabs' && v.isNotEmpty && v.every(_sectionIds64.contains))
        result[k] = List<String>.from(v);
      if ((k == 'menu' || k == 'bar') &&
          v.every((id) => _dest.containsKey(id)) &&
          (k == 'menu' || v.length >= 2 && v.length <= 7))
        result[k] = List<String>.from(v);
      if (k == 'groups' &&
          v.length == 4 &&
          v.every((a) => a is int && a >= 0 && a < 4))
        result[k] = List<int>.from(v);
    }
  }
  return result;
}

extension _Personalize on _Frame {
  int pref(String name, [int fallback = 0]) =>
      personal[storageKey(name)] ?? personal[name] ?? fallback;
  int get density => pref('density', widget.density);

  bool get rightHandPanel =>
      pref('chatSide') == 0 ? !widget.hand : pref('chatSide') == 2;
  double get chatSize {
    final auto = PanelGeometry64.chatWidth(canvasSize);
    return pref('chatWidth') == 0
        ? auto
        : math.min(
            b.width * .46,
            [auto, 280.0, 340.0, 400.0][pref('chatWidth')],
          );
  }

  List<String> get tvItems {
    final items = List<String>.from(shared['bar'] ?? _tvOrder64)
        .where(_tvOrder64.contains)
        .toList();
    return items.length >= 2 ? items : [..._tvOrder64];
  }

  String get tvCurrent {
    if (b.id.startsWith('ui.tv.'))
      return values['tvItem'] ??
          const {
            'favorites': 'Favorite',
            'popular': 'Popular',
            'areas': 'Areas',
            'search': 'Search',
            'history': 'History',
          }[tvScene] ??
          'Settings';
    if (b.id == 'tv.route.Search') return 'Search';
    if (b.id == 'tv.route.AreaRooms') return 'Areas';
    if (b.id != 'tv.route.Initial') return 'Settings';
    final chosen = values['tvItem'] ?? widget.entrySection;
    return tvItems.contains(chosen) ? chosen : tvItems.first;
  }

  bool get sidePreferred => switch (shared['navSide']) {
    1 || 4 => false,
    2 || 3 => b.width >= 320,
    _ => b.wide || isChannelPage && b.width >= 620 && b.height < 500,
  };
  bool get sideOnRight => sidePreferred && shared['navSide'] == 3;
  List<String> get barItems => List<String>.from(
    shared['bar'] ??
        [
          ..._defaultBar,
          if (b.wide || b.width >= 620) ...[
            if (!isChannelPage) 'Search',
            'History',
            'Settings',
          ],
        ],
  );
  List<String> get menuItems =>
      List<String>.from(shared['menu'] ?? _defaultMenu);
  bool get showNames => shared['labels'] != 1;
  bool get gridPage =>
      isChannelPage ||
      b.kind == 'search' ||
      [
        'feed',
        'areas',
        'replay',
        'home',
        'history',
        'record',
        'channels',
      ].contains(b.kind);
  bool get playerPage => b.kind == 'live' || b.id == 'tv.route.LivePlay';
  bool get isWall => b.id == 'route.Multiview';
  bool get canBar =>
      isRecordingShelf ||
      isChannelPage ||
      b.kind == 'search' ||
      [
        'feed',
        'areas',
        'history',
        'replay',
        'record',
        'channels',
        'home',
      ].contains(b.kind);
  bool get memberNav => canBar && (!roomList || b.wide);
  Set<String> get primaryIds => {
    if (memberNav) ...barItems.take(sidePreferred ? 7 : 5),
    if (isChannelPage || b.id == 'route.Search') 'Search',
    if (b.id.startsWith('route.')) b.id.substring(6),
    for (final item in layout.items)
      if (_shortcutRoute.containsKey(item)) _shortcutRoute[item]!,
  };
  List<String> get menuDestinations {
    final showing = menuItems.where((e) => !primaryIds.contains(e)).toList();
    // All destinations stay reachable after removing a navigation item.
    for (final item in {
      ..._defaultBar,
      ...barItems.skip(sidePreferred ? 7 : 5),
    }) {
      if (!barItems.take(sidePreferred ? 7 : 5).contains(item) &&
          !showing.contains(item) &&
          !primaryIds.contains(item))
        showing.add(item);
    }
    return showing;
  }

  Widget navigationContent(
    BuildContext c,
    List<String> showing,
    ValueChanged<String?> choose, {
    bool sample = false,
  }) {
    final tokens = PureLiveTokens64.of(c);
    Widget buildEntry(String key, Widget child) => sample
        ? individual(
            'menu:' + key,
            _dest[key]!.$1,
            _dest[key]!.$2,
            () => choose(key),
            child,
            words: true,
          )
        : menuEntry(c, key, child);
    final tileShape = SurfaceScale64.squircle(
      13,
      side: BorderSide(
        color: tokens.cardHairline.withValues(alpha: 0.72),
        width: tokens.borderWidth,
      ),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 9, 5, 8),
          child: Row(
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: tokens.surfaceSecondary,
                  shape: SurfaceScale64.squircle(
                    8,
                    side: BorderSide(
                      color: tokens.cardHairline,
                      width: 0.75,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2.5),
                  child: Image(
                    image: img('brand.png'),
                    width: 22,
                    height: 22,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: txt('PureLive', size: 17, bold: true, color: tokens.ink),
              ),
              IconButton(
                tooltip: '编辑菜单',
                icon: const Icon(Icons.tune_rounded, size: 19),
                onPressed: () => choose('organize'),
              ),
              IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => choose(null),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: tokens.hairline.withValues(alpha: 0.75)),
        Expanded(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(9, 7, 9, 10),
            children: [
              if (showing.isEmpty)
                TextButton(
                  onPressed: () => choose('organize'),
                  child: const Text('选择常用入口'),
                ),
              for (final key in showing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: buildEntry(
                    key,
                    Material(
                      color: tokens.surface,
                      shape: tileShape,
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        minTileHeight: b.tv ? 65 : 48,
                        horizontalTitleGap: 10,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                        ),
                        minLeadingWidth: 32,
                        shape: tileShape,
                        autofocus: key == showing.first && b.tv,
                        leading: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: tokens.surfaceSecondary,
                            shape: SurfaceScale64.squircle(9),
                          ),
                          child: SizedBox.square(
                            dimension: 32,
                            child: Center(
                              child: destinationGlyph(key, size: 18),
                            ),
                          ),
                        ),
                        title: txt(
                          _dest[key]!.$1,
                          size: b.tv ? 20 : 14.5,
                          bold: true,
                          color: tokens.ink,
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: tokens.inkSubtle,
                        ),
                        onTap: () => choose(key),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> homeMenu(BuildContext context) async {
    final showing = menuDestinations
        .where((k) => !separated('menu:' + k))
        .toList();
    final width = b.tv ? 430.0 : 266.0;
    final choice = await surface<String>(
      context,
      PanelMode64.navigation,
      '主菜单',
      (c) => navigationContent(c, showing, (value) => Navigator.pop(c, value)),
      width: width,
      height: 80.0 + math.max(1, showing.length) * 50 * widget.fontScale,
      left: pref('head') == 0,
    );
    if (!context.mounted || choice == null) return;
    if (choice.startsWith('single:')) {
      await openItems(choice.substring(7));
      return;
    }
    if (choice == 'organize') {
      await customize(context, section: 1);
    } else {
      goDestination(choice);
    }
  }

  Future<void> customize(BuildContext context, {int section = 0}) async {
    if (pageFrozen) {
      openItems();
      return;
    }
    if (opened) return;
    final savedTab = tab;
    final wasLinked = values['dismissLink'];
    final saved = readLayout64(personal), previous = readLayout64(shared);
    final result = await surface<String>(
      context,
      PanelMode64.tools,
      '自定义布局',
      (_) => _CustomizeShell(this, section),
      width: 380,
    );
    if (!mounted) return;
    if (result == null) {
      update(() {
        tab = savedTab;
        values['dismissLink'] = wasLinked;
        _tabDocks.clear();
        personal
          ..clear()
          ..addAll(saved);
        shared
          ..clear()
          ..addAll(previous);
      });
      return;
    }
    persist();
    widget.onChrome?.call(readLayout64(shared));
    if (!context.mounted) return;
    if (result == 'items') {
      openItems();
      return;
    }
    if (result == 'room') {
      (widget.roomKey ?? _roomKey).currentState?.edit(3);
    }
  }
}

const _shortcutRoute = {
  'search': 'Search',
  'clock': 'History',
  'favorite': 'Favorite',
  'settings': 'Settings',
};

class _CustomizeShell extends StatefulWidget {
  const _CustomizeShell(this.model, this.section);
  final _Frame model;
  final int section;
  @override
  State<_CustomizeShell> createState() => _CustomizeState();
}

class _CustomizeState extends State<_CustomizeShell> {
  _Frame get m => widget.model;
  late int section = widget.section;
  final history = <List<Map<String, dynamic>>>[],
      future = <List<Map<String, dynamic>>>[];
  List<Map<String, dynamic>> snap() => [
    {...readLayout64(m.personal), 'selected': m.tab},
    readLayout64(m.shared),
  ];
  void repaint(VoidCallback op) {
    m.update(() {
      op();
      m.reconcile();
      m._tabDocks.clear();
    });
    setState(() {});
  }

  void commit(VoidCallback op) {
    history.add(snap());
    if (history.length > 50) history.removeAt(0);
    future.clear();
    repaint(op);
  }

  void restore(bool forward) {
    final from = forward ? future : history;
    if (from.isEmpty) return;
    (forward ? history : future).add(snap());
    final data = from.removeLast();
    repaint(() {
      m.tab = data.first.remove('selected');
      m.personal
        ..clear()
        ..addAll(data.first);
      m.shared
        ..clear()
        ..addAll(data.last);
    });
  }

  ColorScheme get c => m.colors;
  Widget sectionTitle(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(3, 18, 3, 8),
    child: m.txt(
      title,
      bold: true,
      size: m.b.tv ? 17 : 13,
      color: c.primary,
      lines: 2,
    ),
  );
  Widget choice(
    String field,
    String title,
    List<String> labels, {
    int initial = 0,
    bool global = false,
  }) {
    final map = global ? m.shared : m.personal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionTitle(title),
        RoomSegments(
          labels,
          global ? map[field] ?? initial : m.pref(field, initial),
          (i) => commit(() => map[global ? field : m.storageKey(field)] = i),
        ),
      ],
    );
  }

  Widget link(String text, IconData icon, String to) => ListTile(
    leading: Icon(icon, color: c.primary, size: 20),
    title: m.txt(text, lines: 2),
    trailing: const Icon(Icons.chevron_right_rounded, size: 18),
    onTap: () => Navigator.pop(context, to),
  );
  Widget toggle(
    String key,
    String title, {
    bool invert = false,
    bool global = false,
  }) {
    final map = global ? m.shared : m.personal;
    return SwitchListTile.adaptive(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      title: m.txt(title, lines: 2),
      value: ((global ? map[key] : m.pref(key)) == 1) != invert,
      onChanged: (v) => commit(
        () => map[global ? key : m.storageKey(key)] = (v != invert) ? 1 : 0,
      ),
    );
  }

  Widget arrangement(
    String field,
    List<Object> current,
    Map<Object, String> catalog, {
    bool editable = true,
  }) {
    final shared = field == 'menu' || field == 'bar';
    bool pinned(Object id) => switch (field) {
      'tabs' => m.fixedHere('tab:' + id.toString()),
      'bar' => m.fixedHere((m.b.tv ? 'tv:' : 'nav:') + id.toString()),
      'menu' => m.fixedHere('menu:' + id.toString()),
      _ => false,
    };
    void apply(List<Object> value) => commit(() {
      if (field == 'tabs') m.values['dismissLink'] = true;
      (shared ? m.shared : m.personal)[field] = value;
    });
    void move(int i, int dest) {
      if (pinned(current[i]) || pinned(current[dest])) return;
      final values = [...current];
      final id = values.removeAt(i);
      values.insert(dest, id);
      apply(values);
    }

    final pool = catalog.keys.where((k) => !current.contains(k));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReorderableListView.builder(
          primary: false,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: current.length,
          onReorderItem: (a, b) => move(a, b),
          itemBuilder: (ctx, i) {
            final tokens = PureLiveTokens64.of(ctx);
            final id = current[i];
            final name = catalog[id]!;
            final duplicate = field == 'menu' && m.primaryIds.contains(id);
            final fixed =
                pinned(id) ||
                field == 'bar' && current.length <= 2 ||
                field == 'tabs' && id != 'iptv' && m.selectable.length <= 1;
            return Padding(
              key: ValueKey((field, id)),
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: tokens.surface,
                shape: SurfaceScale64.squircle(
                  13,
                  side: BorderSide(
                    color: tokens.cardHairline.withValues(alpha: 0.8),
                    width: tokens.borderWidth,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 14,
                        ),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 19,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ReorderableDelayedDragStartListener(
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              m.txt(
                                name + (pinned(id) ? ' · 已锁定' : ''),
                                bold: true,
                                lines: 2,
                                color: tokens.ink,
                              ),
                              if (duplicate)
                                m.txt(
                                  '当前页已有入口',
                                  size: 11,
                                  color: tokens.inkMuted,
                                  lines: 2,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '上移',
                      onPressed: i > 0 ? () => move(i, i - 1) : null,
                      icon: const Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 19,
                      ),
                    ),
                    IconButton(
                      tooltip: '下移',
                      onPressed: i + 1 < current.length
                          ? () => move(i, i + 1)
                          : null,
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 19,
                      ),
                    ),
                    if (editable)
                      IconButton(
                        tooltip: '移除入口',
                        onPressed: fixed
                            ? null
                            : () => apply([...current]..remove(id)),
                        icon: const Icon(
                          Icons.remove_circle_outline_rounded,
                          size: 18,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        if (editable && pool.isNotEmpty) ...[
          sectionTitle('可添加'),
          Builder(
            builder: (chipCtx) {
              final tokens = PureLiveTokens64.of(chipCtx);
              return Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  for (final id in pool)
                    ActionChip(
                      label: Text(catalog[id]!),
                      avatar: const Icon(Icons.add_rounded, size: 16),
                      backgroundColor: tokens.surface,
                      side: BorderSide(
                        color: tokens.cardHairline,
                        width: tokens.borderWidth,
                      ),
                      shape: SurfaceScale64.squircle(10),
                      onPressed:
                          field == 'bar' &&
                              current.length >=
                                  (m.b.tv
                                      ? 6
                                      : m.sidePreferred
                                      ? 7
                                      : 5)
                          ? null
                          : () => apply([...current, id]),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  List<Widget> content() {
    final catalog = {
      for (final e in _main64.entries) e.key: e.value.$1,
      for (final key in {
        ...m.menuItems,
        ...m.barItems,
        if (m.hasSections) ...m.ordered.map(m.pinFor),
      })
        if (_quick64.containsKey(key))
          key: _main64[key.split('/').first]!.$1 + ' · ' + _quick64[key]!.$1,
    };
    if (m.b.tv && section == 2)
      return [
        choice('tvSide', '电视导航位置', ['左侧', '右侧'], global: true),
        sectionTitle('电视导航 · 遥控器可选上下移动'),
        arrangement('bar', m.tvItems, {
          for (final key in _tvOrder64) key: _main64[key]!.$1,
        }),
      ];
    if (section == 1)
      return [
        sectionTitle('主菜单 · 当前设备'),
        m.txt(
          '按住排序，已有的导航和快捷入口自动去重。',
          size: 12,
          lines: 3,
          color: c.onSurfaceVariant,
        ),
        arrangement('menu', m.menuItems, catalog),
      ];
    if (section == 2)
      return [
        choice('navSide', '导航位置', ['自动', '底部', '左侧', '右侧', '顶部'], global: true),
        if (m.b.width < 320)
          m.txt(
            '窄屏自动保留底栏，避免挤压内容。',
            size: 12,
            lines: 3,
            color: c.onSurfaceVariant,
          ),
        toggle('labels', '显示导航名称', invert: true, global: true),
        sectionTitle('主导航 · 当前设备'),
        if (m.barItems.length >= (m.sidePreferred ? 7 : 5))
          m.txt(
            '导航已满，先移除一项即可添加。',
            lines: 2,
            size: 12,
            color: c.onSurfaceVariant,
          ),
        arrangement('bar', m.barItems, catalog),
      ];
    return [
      if (m.playerPage && !['pip', 'lock', 'clean'].contains(m.b.stage))
        link('直播间分区与工具', AstraIcons.tune, 'room'),
      if (m.itemEnabled && m.bits.isNotEmpty)
        link('区域布局', Icons.dashboard_customize_outlined, 'items'),
      if (m.hasSections) ...[
        sectionTitle(
          m.popular
              ? '平台顺序'
              : m.following
              ? '开播状态 · 长按拖动'
              : '栏目顺序',
        ),
        arrangement('tabs', m.ordered, m.sections),
        if (m.selectable.length > 1) ...[
          sectionTitle('默认打开'),
          RoomSegments(
            [for (final id in m.selectable) m.sections[id]!],
            m.selectable.indexOf(m.initialId),
            (i) => commit(() {
              final id = m.selectable[i];
              m.personal['start'] = id;
              m.tab = m.sections.keys.toList().indexOf(id);
            }),
          ),
        ],
        if (m.popular) toggle('marks', '显示平台图标', invert: true),
        if (m.following) toggle('counts', '显示数量 · 空间充足时', invert: true),
        choice(
          'align',
          '栏目对齐',
          m.headerSide ? ['居中', '靠上', '靠下'] : ['居中', '靠左', '靠右'],
        ),
      ],
      if (!m.feedZones && (m.isChannelPage || m.b.id == 'route.ReplayArchives'))
        choice(
          'headDock',
          '栏目位置',
          m.supportsColumn ? ['顶部', '底部', '左侧', '右侧'] : ['顶部', '底部'],
        ),
      if (!m.feedZones && m.supportsColumn && m.narrowSplit && m.sidePreferred)
        m.txt(
          '窄屏只保留一列侧栏。主导航在侧面时，栏目自动横排。',
          size: 12,
          lines: 3,
          color: c.onSurfaceVariant,
        ),
      if (m.isChannelPage && !m.roomList) ...[
        choice('head', '菜单与搜索', ['菜单在左', '菜单在右']),
      ],
      if (m.perSection) ...[
        sectionTitle('单独设置栏目'),
        RoomSegments(
          [for (final id in m.selectable) m.sections[id]!],
          m.selectable.indexOf(m.currentId),
          (i) => repaint(
            () => m.tab = m.sections.keys.toList().indexOf(m.selectable[i]),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => commit(() {
              m.personal.removeWhere(
                (key, v) => key.endsWith('@' + m.currentId),
              );
            }),
            child: Text('恢复「' + m.sections[m.currentId]! + '」默认布局'),
          ),
        ),
      ],
      if (m.isChannelPage) ...[
        choice('filter', '筛选与快捷工具', ['上方', '下方']),
      ],
      if (m.gridPage ||
          m.b.id == 'route.Settings' ||
          !m.playerPage && !m.isWall) ...[
        choice('density', '内容密度', [
          '宽松',
          '均衡',
          '紧凑',
        ], initial: m.widget.density),
        choice('margin', '页面边距', ['自适应', '窄', '宽']),
      ],
      if (m.isChannelPage || m.b.id == 'route.Search') ...[
        sectionTitle('每行卡片 · 空间不足时自动收窄'),
        LayoutBuilder(
          builder: (ctx, box) {
            final maxCols = m.isChannelPage
                ? m.availableColumns
                : math.max(
                    1,
                    math.min(
                      6,
                      ((m.b.width -
                                  (m.sidePreferred ? 78 : 0) -
                                  (m.headerSide ? 68 : 0) -
                                  12) /
                              (m.density == 2 ? 247 : 139))
                          .floor(),
                    ),
                  );
            final selected = m.pref('columns');
            return Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (int i = 0; i <= math.max(maxCols, selected); i++)
                  ChoiceChip(
                    label: Text(i == 0 ? '自动' : i.toString()),
                    showCheckmark: false,
                    selected: selected == i,
                    onSelected: i <= maxCols
                        ? (_) => commit(
                            () => m.personal[m.storageKey('columns')] = i,
                          )
                        : null,
                  ),
              ],
            );
          },
        ),
        choice('gap', '卡片间隔', ['自动', '紧密', '宽松']),
      ],
      if (m.isChannelPage && !m.channelAreas) ...[
        sectionTitle('房间信息'),
        toggle('avatar', '显示主播头像', invert: true),
        if (m.following) ...[
          toggle('cardTime', '显示已播时长'),
          toggle('marquee', '长昵称滚动'),
        ],
      ],
      if (m.b.id == 'route.Search') ...[
        choice('history', '最近搜索', ['标签', '列表']),
        choice('controls', '筛选工具位置', ['上方', '下方']),
      ],
      if (m.b.id == 'route.Settings') ...[
        sectionTitle('设置分组'),
        arrangement(
          'groups',
          List<int>.from(m.personal['groups'] ?? [0, 1, 2, 3]),
          {for (final e in _orgNames.indexed) e.$1: e.$2},
          editable: false,
        ),
      ],
      if (m.isWall) ...[
        choice('size', '主辅画面比例', ['标准', '较小', '较大']),
        choice('subCorner', '小窗初始位置', ['右下', '左下', '右上', '左上']),
        if (m.b.width < 620) choice('controls', '选台区域', ['下方', '上方']),
      ],
      if ((m.isWall || m.splitRoom) && m.b.width >= 620) ...[
        choice('chatSide', m.isWall ? '选台栏' : '聊天栏', ['随手偏好', '左侧', '右侧']),
        choice('chatWidth', '栏宽', ['自动', '280', '340', '400']),
      ],
      if (m.playerPage) ...[
        choice('chatRows', '消息间距', ['随直播间', '宽松', '紧凑']),
        choice('read', '画面弹幕大小', ['标准', '较小', '较大']),
      ],
      if (m.b.protected || m.b.tv)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: m.txt(
            m.b.tv ? '保留遥控器的返回与焦点路径。' : '身份、授权、确认和退出保持固定。',
            lines: 3,
            size: 12,
            color: c.onSurfaceVariant,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              Expanded(
                child: Center(child: m.txt('自定义布局', size: 16, bold: true)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'apply'),
                child: const Text('完成'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
          child: RoomSegments(
            m.b.tv ? ['本页', '电视导航'] : ['本页', '主菜单', '主导航'],
            m.b.tv && section == 2 ? 1 : section,
            (i) => setState(() => section = m.b.tv && i == 1 ? 2 : i),
            keyPrefix: 'layout-section-',
          ),
        ),
        Expanded(
          child: ListView(
            key: ValueKey(section),
            primary: false,
            padding: const EdgeInsets.fromLTRB(15, 0, 15, 22),
            children: content(),
          ),
        ),
        Divider(height: 1, color: c.outlineVariant),
        Row(
          children: [
            IconButton(
              onPressed: history.isEmpty ? null : () => restore(false),
              tooltip: '撤销',
              icon: const Icon(Icons.undo_rounded, size: 20),
            ),
            IconButton(
              onPressed: future.isEmpty ? null : () => restore(true),
              tooltip: '重做',
              icon: const Icon(Icons.redo_rounded, size: 20),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => commit(() {
                if (section == 0)
                  m.personal.removeWhere(
                    (k, v) => k != 'zoneItems' && k != 'frozen',
                  );
                if (section == 1) m.shared.remove('menu');
                if (section == 2) {
                  for (final k in ['bar', 'navSide', 'labels', 'tvSide'])
                    m.shared.remove(k);
                }
              }),
              child: const Text('恢复本区默认'),
            ),
          ],
        ),
      ],
    );
  }
}
