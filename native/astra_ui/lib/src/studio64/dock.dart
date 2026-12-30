part of 'framework.dart';

const _actions = <String, (String, IconData)>{
  'search': ('搜索', AstraIcons.search),
  'sort': ('排序', Icons.sort_rounded),
  'filter': ('筛选', Icons.tune_rounded),
  'reload': ('刷新', AstraIcons.refresh),
  'clock': ('历史', AstraIcons.recent),
  'scan': ('识别链接', AstraIcons.frameScan),
  'look': ('外观', Icons.palette_outlined),
  'density': ('密度', AstraIcons.grid),
  'settings': ('设置', AstraIcons.prefs),
  'favorite': ('关注', AstraIcons.heart),
  'share': ('分享', Icons.ios_share_rounded),
};

bool validStudioRails64(Object? value) {
  if (value is! Map || value['rails'] is! List) return false;
  final rows = value['rails'] as List;
  if (rows.length != 4 ||
      !rows.every((r) => r is List && r.length <= _actions.length))
    return false;
  final all = rows.expand((r) => r as List).toList();
  return all.length == all.toSet().length &&
      all.every((id) => id is String && _actions.containsKey(id));
}

class _DockState {
  _DockState(this.items);
  final List<String> items;
  factory _DockState.from(Map json, bool left) {
    if (validStudioRails64(json)) {
      final rows = json['rails'] as List;
      return _DockState([for (final row in rows) ...List<String>.from(row)]);
    }
    return _DockState(left ? ['search', 'sort'] : ['sort', 'search']);
  }
  Map save() => {
    'rails': [List<String>.of(items), <String>[], <String>[], <String>[]],
  };
}

extension _Dock on _Frame {
  // The old query parameter, toolbar button and shortcut use one editor.
  void zoneSettings() {
    if (itemEnabled) openItems();
  }

  List<Widget> toolbarButtons(BuildContext context) {
    final actions = layout.items;
    if (itemEnabled) for (final id in actions) offerButton(context, id);
    return [
      for (final id in actions)
        inlineBit(
          toolKey(id),
          IconButton(
            tooltip: _actions[id]!.$1,
            icon: Icon(_actions[id]!.$2, size: 21),
            onPressed: () => invokeToolbar(context, id),
          ),
        ),
    ];
  }

  Widget tools(BuildContext context) => SingleChildScrollView(
    primary: false,
    scrollDirection: Axis.horizontal,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: toolbarButtons(context),
    ),
  );

  void invokeToolbar(BuildContext context, String id) {
    if (b.id == 'route.Search' ||
        isChannelPage ||
        id == 'sort' ||
        id == 'filter') {
      channelTool(context, id);
    } else {
      fire(id);
    }
  }

  Widget frame(
    BuildContext context,
    String title,
    Widget content, {
    bool nav = false,
    Widget? head,
    bool dock = true,
    bool hasToolRegion = false,
  }) {
    values['hasFrame'] = true;
    registerNavigation(context, nav, dock);
    final side = nav && sidePreferred;
    final inlineHeader = isRecordingShelf || inlineSettings;
    // An embedded search still returns to its exact calling category.
    final backToDirectory =
        widget.visit?._directoryDestination == widget.spec.id;
    final tokens = PureLiveTokens64.of(context);
    Widget appBar() => DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.canvas,
        border: Border(
          bottom: BorderSide(
            color: tokens.hairline.withValues(alpha: 0.52),
            width: 0.75,
          ),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          children: [
            if (!side || backToDirectory)
              nav && !backToDirectory
                  ? bitIcon(
                      'menu',
                      '主菜单',
                      IconButton(
                        tooltip: nav ? '主菜单' : '返回',
                        icon: Icon(
                          nav ? Icons.menu_rounded : Icons.arrow_back_rounded,
                          size: 22,
                        ),
                        onPressed: () => nav ? homeMenu(context) : fire('back'),
                      ),
                    )
                  : IconButton(
                      tooltip: '返回',
                      onPressed: () => fire('back'),
                      icon: const Icon(Icons.arrow_back_rounded, size: 22),
                    ),
            Expanded(
              child: LayoutBuilder(
                builder: (ctx, limits) {
                  final moved = inlineHeader
                      ? rowKeys(0).where(separated).toList()
                      : const <String>[];
                  final heading = Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: side && !backToDirectory ? 16 : 0,
                      vertical: 13,
                    ),
                    child: txt(title, bold: true, size: 18, color: tokens.ink),
                  );
                  if (moved.isEmpty) return heading;
                  if (moved.length > 1 && limits.maxWidth < 250) {
                    return Semantics(
                      header: true,
                      label: title,
                      child: zoneRow(0, moved),
                    );
                  }
                  // The header owns its shortcuts. Adding one must not create a new shelf.
                  final left = moved.every((k) => alignOf(k) == 0);
                  if (devicePanel && !b.wide && moved.length == 1) {
                    final shortcut = SizedBox(
                      width: math.min(60, limits.maxWidth),
                      child: zoneRow(0, moved),
                    );
                    return Row(
                      children: [
                        if (left) shortcut,
                        Expanded(child: heading),
                        if (!left) shortcut,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      if (!left) Flexible(child: heading),
                      Expanded(
                        flex: moved.length == 1 ? 1 : 2,
                        child: zoneRow(0, moved),
                      ),
                      if (left) Flexible(child: heading),
                    ],
                  );
                },
              ),
            ),
            if (dock) ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: b.width * .33),
                child: tools(context),
              ),
              if (itemEnabled)
                bitIcon(
                  'tools',
                  '编辑工具栏',
                  IconButton(
                    tooltip: '编辑工具栏',
                    onPressed: zoneSettings,
                    icon: const Icon(AstraIcons.roomMenu, size: 20),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
    return Scaffold(
      backgroundColor: colors.surface,
      body: Row(
        children: [
          if (side && !sideOnRight)
            zoneHost(3, navigation(context, true), vertical: true),
          if (headerSide && tabEdge == 2) categoryRail(context),
          Expanded(
            child: Column(
              children: [
                if (nav && !side && barAbove)
                  zoneHost(3, navigation(context, false)),
                if (tabEdge != 1 || head == null)
                  zoneHost(
                    0,
                    head ?? appBar(),
                    embedded: (inlineHeader && head == null) || roomList,
                  ),
                if (!feedZones &&
                    !hasToolRegion &&
                    bits.keys.any((k) => separated(k) && zoneOf(k) == 1))
                  zoneHost(1, const SizedBox.shrink()),
                Expanded(child: content),
                if (tabEdge == 1 && head != null) zoneHost(0, head),
                if (nav && !side && !barAbove)
                  zoneHost(3, navigation(context, false)),
              ],
            ),
          ),
          if (headerSide && tabEdge == 3) categoryRail(context),
          if (side && sideOnRight)
            zoneHost(3, navigation(context, true), vertical: true),
        ],
      ),
    );
  }

  Widget navigation(BuildContext context, bool side) {
    final visible = barItems
        .where((k) => !separated('nav:' + k))
        .take(side ? 7 : 5)
        .toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    final tokens = PureLiveTokens64.of(context);
    final cfg = InteractionConfig64.of(context);
    final compactSide = side && b.height < visible.length * 58 + 62;
    final labels =
        showNames && (!compactSide || b.height >= visible.length * 48 + 48);
    final route = b.id == 'route.FavoriteAreas'
        ? 'FavoriteAreas'
        : sectionFamily;
    // The squircle clamps to its painted bounds. Measure the label with
    // the active text scaler so the outer and inner capsules stay concentric.
    final labelHeight = labels ? MediaQuery.textScalerOf(context).scale(11) * 1.4 + 2 : 0.0;
    final radius = math.max(44.0, 12 + 24 + labelHeight) / 2;
    Widget cell(String key) {
      final label = _dest[key]!.$1;
      final active = activePin != null && visible.contains(activePin)
          ? activePin == key
          : route == key ||
                (route == 'FavoriteAreas' &&
                    key == 'Areas' &&
                    !visible.contains('FavoriteAreas'));
      final cellShape = SurfaceScale64.squircle(
        side ? 14 : radius,
        side: active
            ? BorderSide(
                color: tokens.accent.withValues(alpha: tokens.isDark ? 0.34 : 0.24),
                width: 0.8,
              )
            : BorderSide.none,
      );
      return Builder(
        builder: (target) => movable(
          target,
          'bar',
          key,
          label,
          Material(
            color: active ? tokens.accentSoft : Colors.transparent,
            shape: cellShape,
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              selected: active,
              label: label,
              child: InkWell(
                customBorder: cellShape,
                onTap: () => goDestination(key),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: side ? 5 : 2,
                      vertical: compactSide ? 2 : 6,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        destinationGlyph(key, active: active),
                        if (labels) ...[
                          const SizedBox(height: 2),
                          txt(
                            _barShort[key] ?? label,
                            size: 11,
                            bold: active,
                            color: active ? tokens.accent : tokens.inkMuted,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (side) {
      return SizedBox(
        width: b.width < 550 ? 67 : 78,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.surface,
            border: Border(
              right: sideOnRight
                  ? BorderSide.none
                  : BorderSide(
                      color: tokens.hairline.withValues(alpha: 0.65),
                      width: 0.75,
                    ),
              left: sideOnRight
                  ? BorderSide(
                      color: tokens.hairline.withValues(alpha: 0.65),
                      width: 0.75,
                    )
                  : BorderSide.none,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: ListView(
              primary: false,
              padding: EdgeInsets.symmetric(
                horizontal: b.width < 550 ? 4 : 9,
                vertical: compactSide ? 2 : 9,
              ),
              children: [
                IconButton(
                  tooltip: '编辑主导航',
                  icon: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tokens.surfaceSecondary,
                      shape: SurfaceScale64.squircle(
                        10,
                        side: BorderSide(
                          color: tokens.cardHairline,
                          width: 0.75,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Image(
                        image: img('brand.png'),
                        width: 28,
                        height: 28,
                      ),
                    ),
                  ),
                  onPressed: () => customize(context, section: 2),
                ),
                for (final key in visible)
                  Padding(
                    padding: EdgeInsets.only(bottom: compactSide ? 0 : 6),
                    child: labels
                        ? cell(key)
                        : Tooltip(message: _dest[key]!.$1, child: cell(key)),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      child: LiquidGlassSurface64(
        borderRadius: radius + 5,
        useSquircle: true,
        blurSigma: 12,
        frost: 0.55,
        enabled: cfg.materiality != MaterialityTier64.solidContrast,
        allowLiveBackdrop: cfg.materiality == MaterialityTier64.liquidGlass,
        tintColor: tokens.navCapsuleFill,
        borderColor: tokens.glassBorder,
        shadows: tokens.softShadows,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Row(
            children: [for (final key in visible) Expanded(child: cell(key))],
          ),
        ),
      ),
    );
  }
}
