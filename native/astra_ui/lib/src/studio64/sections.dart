part of 'framework.dart';

// State, order and layout overrides use stable section IDs. A tile's current
// visual index is never used as a data source, a filter or a preference key.
const _feeds64 = {'live': '已开播', 'rerun': '录播', 'offline': '未开播'};
const _networks64 = {
  'bili': '哔哩哔哩',
  'douyu': '斗鱼',
  'huya': '虎牙',
  'douyin': '抖音',
  'kuaishou': '快手',
};
const _areaSections64 = {'all': '全部', 'saved': '已关注', 'iptv': '网络电视'};
const _files64 = {'active': '录制任务', 'files': '已保存文件'};
const _journey64 = {'all': '全部记录', 'live': '直播', 'archives': '回放'};
const _archive64 = {'all': '全部回放', 'recent': '最近观看'};
const _personalFields = {
  'margin',
  'columns',
  'density',
  'gap',
  'avatar',
  'cardTime',
  'marquee',
  'filter',
  'card',
};
final _sectionIds64 = <String>{
  for (final list in [
    _feeds64,
    _networks64,
    _areaSections64,
    _files64,
    _journey64,
    _archive64,
  ])
    ...list.keys,
};
typedef _Grab64 = ({String zone, String id});

extension _Tabs64 on _Frame {
  Map<String, String> get sections => switch (b.id) {
    'route.Initial' || 'route.Favorite' => _feeds64,
    'route.Popular' => _networks64,
    'route.Areas' || 'route.FavoriteAreas' => _areaSections64,
    'route.History' || 'route.WatchJournal' => _journey64,
    'route.RecordPage' || 'route.Recorder' => _files64,
    'route.ReplayArchives' when b.kind == 'replay' => _archive64,
    _ => const {},
  };
  bool get hasSections => sections.isNotEmpty;
  List<String> get ordered {
    final saved = List<String>.from(personal['tabs'] ?? const [])
        .where(sections.containsKey)
        .toList();
    if (!saved.any((id) => id != 'iptv')) return sections.keys.toList();
    final linked = widget.entrySection;
    if (linked != null &&
        sections.containsKey(linked) &&
        !saved.contains(linked) &&
        values['dismissLink'] != true)
      saved.add(linked);
    return saved;
  }

  List<String> get selectable => ordered.where((id) => id != 'iptv').toList();
  String get initialId => selectable.contains(personal['start'])
      ? personal['start']
      : sections.keys.where(selectable.contains).first;
  int get initialTab {
    if (!hasSections)
      return b.stage == 'files'
          ? 1
          : b.stage == 'offline'
          ? 2
          : 0;
    final linked = widget.entrySection;
    if (linked != null && selectable.contains(linked))
      return sections.keys.toList().indexOf(linked);
    final key = b.id == 'route.FavoriteAreas'
        ? 'saved'
        : b.stage == 'offline'
        ? 'offline'
        : b.stage == 'files'
        ? 'files'
        : initialId;
    return sections.keys.toList().indexOf(
      selectable.contains(key) ? key : initialId,
    );
  }

  String get currentId => sections.keys.elementAt(tab);
  void reconcile() {
    if (!hasSections) return;
    if (!selectable.contains(currentId)) tab = initialTab;
  }

  void switchSection(String id) {
    final pos = sections.keys.toList().indexOf(id);
    if (pos < 0) return;
    if (isChannelPage) {
      setChannelTab(pos);
    } else {
      update(() => tab = pos);
      if (isRecordingShelf && subpageScroll.hasClients) subpageScroll.jumpTo(0);
    }
  }

  bool get perSection => hasSections && isChannelPage;
  String storageKey(String name) =>
      perSection && _personalFields.contains(name) ? '$name@$currentId' : name;
  void reorderHere(String type, String source, String target) {
    final ids = type == 'bar' ? barItems : ordered;
    final prefix = type == 'bar' ? 'nav:' : 'tab:';
    if (pageFrozen || fixedHere(prefix + source) || fixedHere(prefix + target))
      return;
    final i = ids.indexOf(source), j = ids.indexOf(target);
    if (i < 0 || j < 0 || i == j) return;
    ids.insert(j, ids.removeAt(i));
    if (type == 'bar') {
      update(() => shared['bar'] = ids);
      widget.onChrome?.call(readLayout64(shared));
    } else {
      update(() => personal['tabs'] = ids);
      persist();
    }
  }

  Widget movable(
    BuildContext ctx,
    String type,
    String id,
    String label,
    Widget child,
  ) => inlineBit((type == 'bar' ? 'nav:' : 'tab:') + id, child);
  Widget topicRow(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, c) {
        final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
        final roomy = c.maxWidth >= 260 * scale;
        final all = ordered.where((id) => !separated('tab:' + id)).toList();
        if (all.isEmpty)
          return Center(child: txt(b.title, size: 15, bold: true));
        final capacity = popular
            ? (roomy
                  ? (c.maxWidth < 285 * scale
                        ? 2
                        : c.maxWidth < 460 * scale
                        ? 3
                        : 5)
                  : 2)
            : all.length;
        final visible = all.take(capacity).toList();
        if (all.contains(currentId) && !visible.contains(currentId))
          visible.last = currentId;
        Widget item(String id) {
          final tokens = PureLiveTokens64.of(ctx);
          final cfg = InteractionConfig64.of(ctx);
          final active = currentId == id;
          final i = sections.keys.toList().indexOf(id);
          final color = active ? tokens.accent : tokens.inkMuted;
          final label = sections[id]!;
          final snap = widget.reduce ||
              cfg.reducedMotion ||
              cfg.motionProfile == MotionProfile64.ink;
          return Builder(
            builder: (target) => movable(
              target,
              'tabs',
              id,
              label,
              Semantics(
                selected: active,
                button: true,
                child: InkWell(
                  customBorder: SurfaceScale64.squircle(10),
                  onTap: () => switchSection(id),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 46,
                      minHeight: 48,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: roomy ? 10 : 5),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 13),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (popular && roomy && pref('marks') == 0) ...[
                                mark(i, 16),
                                const SizedBox(width: 4),
                              ],
                              txt(
                                label,
                                size: roomy ? 15 : 14,
                                bold: active,
                                color: color,
                              ),
                              if (following &&
                                  roomy &&
                                  pref('counts') == 0) ...[
                                const SizedBox(width: 4),
                                Text(
                                  unavailable && b.stage != 'empty'
                                      ? '–'
                                      : countFor(i).toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: active ? tokens.accent : tokens.inkSubtle,
                                    height: 1.4,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 9),
                          AnimatedContainer(
                            duration: snap
                                ? Duration.zero
                                : const Duration(milliseconds: 165),
                            curve: Curves.easeOutCubic,
                            height: 2.8,
                            width: active ? 26 : 0,
                            decoration: BoxDecoration(
                              color: tokens.accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Align(
          alignment: [
            Alignment.center,
            Alignment.centerLeft,
            Alignment.centerRight,
          ][pref('align')],
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  primary: false,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [for (final id in visible) item(id)],
                  ),
                ),
              ),
              if (visible.length < all.length)
                IconButton(
                  tooltip: '全部平台',
                  onPressed: () => choose(
                    ctx,
                    '切换直播平台',
                    [for (final id in all) sections[id]!],
                    all.indexOf(currentId),
                    (i) => switchSection(all[i]),
                  ),
                  icon: const Icon(Icons.expand_more_rounded, size: 19),
                ),
            ],
          ),
        );
      },
    );
  }
}

// The target overlay exists only during a drag, leaving taps and scrolling alone.
extension _HeaderLayout64 on _Frame {
  bool get supportsColumn =>
      hasSections && (isChannelPage || b.id == 'route.ReplayArchives');
  bool get narrowSplit => b.width < 555;
  bool get headerSide =>
      !feedZones &&
      supportsColumn &&
      pref('headDock') >= 2 &&
      b.width >= 320 &&
      (!narrowSplit || !sidePreferred);
  bool get barAbove => shared['navSide'] == 4;
  int get tabEdge => feedZones
      ? 0
      : headerSide
      ? pref('headDock')
      : pref('headDock') == 1
      ? 1
      : 0;

  Widget categoryRail(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final rightEdge = tabEdge == 3;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(
          right: rightEdge
              ? BorderSide.none
              : BorderSide(
                  color: tokens.hairline.withValues(alpha: 0.6),
                  width: 0.75,
                ),
          left: rightEdge
              ? BorderSide(
                  color: tokens.hairline.withValues(alpha: 0.6),
                  width: 0.75,
                )
              : BorderSide.none,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: b.width >= 600 ? 92 : 68,
          child: Align(
            alignment: [
              Alignment.center,
              Alignment.topCenter,
              Alignment.bottomCenter,
            ][pref('align')],
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final id in ordered.where(
                    (id) => !separated('tab:' + id),
                  ))
                    Builder(
                      builder: (target) {
                        final isOn = id == currentId;
                        final i = sections.keys.toList().indexOf(id);
                        final tileShape = SurfaceScale64.squircle(
                          13,
                          side: isOn
                              ? BorderSide(
                                  color: tokens.accent.withValues(
                                    alpha: tokens.isDark ? 0.34 : 0.24,
                                  ),
                                  width: 0.8,
                                )
                              : BorderSide.none,
                        );
                        return movable(
                          target,
                          'tabs',
                          id,
                          sections[id]!,
                          Semantics(
                            selected: isOn,
                            button: true,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Material(
                                color: isOn
                                    ? tokens.accentSoft
                                    : Colors.transparent,
                                shape: tileShape,
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  customBorder: tileShape,
                                  onTap: () => switchSection(id),
                                  child: Container(
                                    width: double.infinity,
                                    constraints: const BoxConstraints(
                                      minHeight: 52,
                                    ),
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 9,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (popular && pref('marks') == 0) ...[
                                          mark(i, 18),
                                          const SizedBox(height: 4),
                                        ],
                                        Text(
                                          sections[id]!,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontWeight: isOn
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            fontSize: 13,
                                            color: isOn
                                                ? tokens.accent
                                                : tokens.inkMuted,
                                          ),
                                        ),
                                        if (following && pref('counts') == 0)
                                          Text(
                                            unavailable && b.stage != 'empty'
                                                ? '–'
                                                : countFor(i).toString(),
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: isOn
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                              color: isOn
                                                  ? tokens.accent
                                                  : tokens.inkSubtle,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Qualified IDs disambiguate identical labels (e.g. 全部 in two different feeds).
const _deep64 = <String, Map<String, String>>{
  'Favorite': _feeds64,
  'Popular': _networks64,
  'Areas': _areaSections64,
  'History': _journey64,
  'RecordPage': _files64,
  'ReplayArchives': _archive64,
};
const _uniquePins = <String, IconData>{
  'Favorite/live': Icons.sensors_rounded,
  'Favorite/rerun': Icons.replay_rounded,
  'Favorite/offline': Icons.bedtime_outlined,
  'Areas/all': Icons.apps_rounded,
  'Areas/saved': Icons.bookmarks_outlined,
  'History/all': Icons.history_rounded,
  'History/live': Icons.live_tv_rounded,
  'History/archives': Icons.video_library_outlined,
  'RecordPage/active': Icons.radio_button_checked_rounded,
  'RecordPage/files': Icons.folder_outlined,
  'ReplayArchives/all': Icons.subscriptions_outlined,
  'ReplayArchives/recent': Icons.update_rounded,
};
final _quick64 = <String, (String, IconData, IconData)>{
  for (final e in _deep64.entries)
    for (final k in e.value.entries)
      if (k.key != 'iptv')
        e.key + '/' + k.key: (
          k.value,
          _uniquePins[e.key + '/' + k.key] ?? _main64[e.key]!.$2,
          _uniquePins[e.key + '/' + k.key] ?? _main64[e.key]!.$3,
        ),
};
final _dest = {..._main64, ..._quick64};

extension _Pins64 on _Frame {
  Widget destinationGlyph(String id, {bool active = false, double size = 21}) {
    if (id.startsWith('Popular/'))
      return mark(_networks64.keys.toList().indexOf(id.split('/').last), size);
    final item = _dest[id]!;
    return Icon(
      active ? item.$3 : item.$2,
      color: active ? colors.primary : colors.onSurfaceVariant,
      size: size,
    );
  }

  String get sectionFamily => switch (b.id) {
    'route.Initial' => 'Favorite',
    'route.FavoriteAreas' || 'route.AreaRooms' => 'Areas',
    'route.WatchJournal' => 'History',
    'route.Recorder' => 'RecordPage',
    _ => b.id.split('.').last,
  };
  String pinFor(String item) =>
      item == 'iptv' ? 'Iptv' : '$sectionFamily/$item';
  String? get activePin => hasSections ? pinFor(currentId) : null;
  void goDestination(String key) {
    if (key.startsWith('$sectionFamily/') &&
        hasSections &&
        ordered.contains(key.split('/').last)) {
      switchSection(key.split('/').last);
    } else {
      fire('route.' + key);
    }
  }
}
