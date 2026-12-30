part of 'surface.dart';

TextStyle _qualityStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .labelMedium!
    .copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.2,
    );

double? _measureVpnPillWidth(BuildContext context, String tag) {
  final measure = TextPainter(
    text: TextSpan(
      text: tag,
      style: _qualityStyle(context).copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final fitsHeight = measure.height <= 28;
  final width = math.max(48.0, measure.width.ceilToDouble() + 52);
  measure.dispose();
  return fitsHeight ? width : null;
}

MenuStyle _toolMenu(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return MenuStyle(
    backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerLow),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    elevation: const WidgetStatePropertyAll(2),
    shadowColor: const WidgetStatePropertyAll(Color(0x30091120)),
    side: WidgetStatePropertyAll(SurfaceScale64.line(colors)),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(vertical: 5, horizontal: 4),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SurfaceScale64.menu),
      ),
    ),
  );
}

extension _RoomTools on PortraitRoom64State {
  Widget tool(
    String id,
    int zone, {
    double width = 48,
    String? caption,
    int rowIndex = 0,
    int? anchorGroup,
  }) {
    final x = widget;
    final overlay =
        zone == 2 ||
        zone == 3 ||
        zone == 1 && x.videoOnly && !x.splitDiscussion;
    final colors = Theme.of(context).colorScheme;
    final tokens = PureLiveTokens64.of(context);
    final (name, icon) = _tools[id]!;
    final active =
        x.active == id ||
        id == 'cap' && x.translate ||
        id == 'vpn' && x.vpnActive;
    final glyph = switch (id) {
      'play' when !x.paused => Icons.pause_rounded,
      'listen' when x.audio => AstraIcons.videoMode,
      'dan' when x.dan => AstraIcons.danActive,
      'tune' when active => AstraIcons.tuneActive,
      'pip' when active => AstraIcons.pipActive,
      'follow' when x.following => AstraIcons.heartActive,
      'full' when x.fullscreen || x.archiveFullscreen == true =>
        AstraIcons.fullActive,
      _ => icon,
    };
    final label = switch (id) {
      'play' => x.paused ? '继续播放' : '暂停',
      'dan' => x.dan ? '隐藏弹幕' : '显示弹幕',
      'listen' => x.audio ? '恢复视频' : '仅音频播放',
      'pip' => '画中画',
      'follow' when x.following => '取消关注',
      'full' when x.fullscreen || x.archiveFullscreen == true =>
        '退出全屏',
      'quality' => '画质 · ${x.quality}',
      'line' => '线路 · ${x.line}',
      'vpn' =>
        x.vpnLabel != null && x.vpnLabel!.trim().isNotEmpty
            ? '代理节点 · ${x.vpnLabel!.trim()}'
            : (x.vpnActive ? '代理节点 · 已启用' : name),
      _ => name,
    };
    final color = overlay
        ? (active ? const Color(0xffaed5ff) : Colors.white)
        : (id == 'vpn' && !active ? tokens.inkMuted : colors.primary);
    void invoke() {
      final action = x.actions[id];
      if (action == null) {
        message('当前来源或设备暂不支持此操作');
        return;
      }
      action();
    }

    final merged =
        id == 'quality' && plan.zone('line') < 0 && x.line.isNotEmpty;
    final key = switch (id) {
      'quality' =>
        merged && caption == null ? 'live-compact-stream' : 'live-quality',
      'line' => 'live-line',
      'play' => 'live-control-playPause',
      'dan' => 'live-control-toggleChat',
      'tune' => 'live-control-chatSettings',
      'reload' => 'live-control-refresh',
      _ => 'live-control-$id',
    };
    Widget makeButton(VoidCallback tap) => id == 'record' && x.record != null
        ? x.record!
        : Material(
            type: MaterialType.transparency,
            child: Tooltip(
              message: ClientWords.of(context, label),
              triggerMode: TooltipTriggerMode.manual,
              child: InkWell(
                key: ValueKey(key),
                autofocus: x.tv && id == 'play',
                focusColor: x.tv ? Colors.white.withValues(alpha: .32) : null,
                onTap: tap,
                borderRadius: BorderRadius.circular(24),
                child: _RoomControlFocus64(
                  enabled: x.tv,
                  child: Semantics(
                    label: ClientWords.of(context, label),
                    button: true,
                    excludeSemantics: true,
                    child: Center(
                      child: id == 'vpn' && caption != null
                          ? DecoratedBox(
                              key: const ValueKey('live-vpn-pill'),
                              decoration: ShapeDecoration(
                                color: overlay
                                    ? (active
                                          ? const Color(0xC2132544)
                                          : const Color(0x9E0E121B))
                                    : (active
                                          ? tokens.accentSoft
                                          : tokens.surfaceSecondary),
                                shape: SurfaceScale64.squircle(
                                  10,
                                  side: BorderSide(
                                    color: overlay
                                        ? (active
                                              ? const Color(0x8A75C4FF)
                                              : Colors.white.withValues(
                                                  alpha: 0.22,
                                                ))
                                        : (active
                                              ? tokens.accent.withValues(
                                                  alpha: 0.36,
                                                )
                                              : tokens.cardHairline),
                                    width: 0.8,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: active
                                            ? tokens.success
                                            : (overlay
                                                  ? Colors.white54
                                                  : tokens.inkSubtle),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      glyph,
                                      size: 15,
                                      color: overlay
                                          ? Colors.white
                                          : (active
                                                ? tokens.onAccentSoft
                                                : tokens.inkMuted),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      caption,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _qualityStyle(context).copyWith(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: overlay
                                            ? Colors.white
                                            : (active
                                                  ? tokens.onAccentSoft
                                                  : tokens.ink),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : caption == null
                          ? Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(
                                  glyph,
                                  size: x.tv
                                      ? (id == 'play' ? 32 : 27)
                                      : id == 'play'
                                      ? 27
                                      : 22,
                                  color: color,
                                  shadows: overlay
                                      ? const [
                                          Shadow(
                                            color: Colors.black45,
                                            blurRadius: 4,
                                          ),
                                        ]
                                      : null,
                                ),
                                if (id == 'vpn' && x.vpnActive)
                                  Positioned(
                                    right: -2,
                                    top: -2,
                                    child: Container(
                                      key: const ValueKey('live-vpn-active-dot'),
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: tokens.success,
                                        border: Border.all(
                                          color: overlay
                                              ? const Color(0xFF0A0E16)
                                              : tokens.surface,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            )
                          : StreamPill64(
                              label: caption, active: active,
                              accent: colors.primary, gap: 2, inset: 9, vertical: 5,
                              arrow: Icon(Icons.expand_more, size: 15, color: color),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
    final hit = merged
        ? MenuAnchor(
            style: _toolMenu(context),
            onOpen: () => x.onHold?.call(true),
            onClose: () => x.onHold?.call(false),
            menuChildren: [
              for (final t in ['quality', 'line'])
                MenuItemButton(
                  leadingIcon: Icon(_tools[t]!.$2),
                  onPressed: x.actions[t],
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .58,
                    ),
                    child: Text(
                      ClientWords.of(context, _tools[t]!.$1) +
                          ' · ' +
                          (t == 'quality' ? x.quality : x.line),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
            ],
            builder: (ctx, controller, child) => makeButton(
              () => controller.isOpen ? controller.close() : controller.open(),
            ),
          )
        : makeButton(invoke);
    return target(
      zone,
      id,
      draggable(id, SizedBox(width: width, height: 48, child: hit)),
      rowIndex: rowIndex,
      anchorGroup: anchorGroup,
    );
  }
}

// D-pad focus must remain visible over light video and after a menu closes.
class _RoomControlFocus64 extends StatelessWidget {
  const _RoomControlFocus64({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (!enabled || !Focus.of(context).hasPrimaryFocus) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black54,
        border: Border.all(color: Colors.white, width: 2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

BoxDecoration _videoScrim(bool top) => BoxDecoration(
  gradient: LinearGradient(
    begin: top ? Alignment.topCenter : Alignment.bottomCenter,
    end: top ? Alignment.bottomCenter : Alignment.topCenter,
    colors: const [Color(0x99000000), Color(0x55000000), Colors.transparent],
  ),
);

class _Lane extends StatelessWidget {
  const _Lane(
    this.owner,
    this.z, {
    required this.width,
    this.canExpand = false,
  });
  final PortraitRoom64State owner;
  final int z;
  final double width;
  final bool canExpand;
  @override
  Widget build(BuildContext context) {
    final p = owner.plan, x = owner.widget;
    final queue = p.rows[z], video = z == 2 || z == 3, top = z == 2;
    final available = math.max(0.0, width - (video ? 16 : 0));
    final sidebar = z == 3 && x.splitDiscussion;
    final slots = math.max(1, available ~/ 48 - (sidebar ? 1 : 0));
    final dual = video && p.dual(z, width, canExpand);
    final cap = slots * (dual ? 2 : 1);
    final more = queue.length > cap;
    final kept = queue.where(RoomPlan.required.contains).toSet();
    for (final t in queue) {
      if (kept.length >= cap - (more ? 1 : 0)) break;
      kept.add(t);
    }
    final items = queue.where(kept.contains).toList();
    final hidden = queue.where((t) => !kept.contains(t)).toList();
    if (hidden.isNotEmpty) items.add('+');
    if (items.isEmpty && owner.drag == null) return const SizedBox.shrink();
    final pad = video ? 8.0 : 0.0;
    final align = video ? p.getValue(p.alignKey(z)) : 0;
    var laneSafeGap = 0.0;
    Widget row(List<String> list, int rowIndex) {
      if (sidebar && rowIndex == 0) {
        final full = list.indexOf('full');
        list.insert(full < 0 ? list.length : full, 'sidebar');
      }
      final widths = {for (final a in list) a: 48.0};
      final labels = <String, String>{};
      final safeGap =
          list.contains('tune') &&
          list.contains('quality') &&
          available - list.length * 48 >= 5 &&
          p.getValue(p.alignKey(z)) != 4;
      if (safeGap) laneSafeGap = 5.0;
      double free = available - list.length * 48 - (safeGap ? 5 : 0);
      for (final t in ['quality', 'line']) {
        if (!list.contains(t) || p.getValue('quality') == 1) continue;
        final title = t == 'line' ? x.line : x.quality;
        final short = title
            .replaceFirst(RegExp(r'\s*\d{3,4}[pP](?=\d{2}\b)'), ' ')
            .replaceFirstMapped(RegExp(r' (\d{2})$'), (m) => ' ${m[1]}帧');
        final tier = t == 'quality'
            ? RegExp(r'^(原画|蓝光|超清|高清|标清|流畅)').firstMatch(short)?.group(0)
            : null;
        for (final name in [
          if (p.getValue('quality') == 2) title,
          short,
          if (tier != null && tier != short) tier,
        ]) {
          final measure = TextPainter(
            text: TextSpan(text: name, style: _qualityStyle(context)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final req = math.max(48.0, measure.width.ceilToDouble() + 48);
          final fits =
              name.isNotEmpty && req - 48 <= free && measure.height <= 30;
          measure.dispose();
          if (fits) {
            labels[t] = name;
            widths[t] = req;
            free -= req - 48;
            break;
          }
        }
      }
      if (list.contains('vpn') &&
          x.vpnLabel != null &&
          x.vpnLabel!.trim().isNotEmpty) {
        final tag = x.vpnLabel!.trim();
        final req = _measureVpnPillWidth(context, tag);
        if (req != null && req - 48 <= free) {
          labels['vpn'] = tag;
          widths['vpn'] = req;
          free -= req - 48;
        }
      }
      Widget cell(String t) => t == 'sidebar'
          ? owner._sidebarButton()
          : t == '+'
          ? _SlotAnchor64(
              owner: owner,
              id: '+',
              zone: z,
              rowIndex: rowIndex,
              isOverflow: true,
              child: SizedBox.square(
                dimension: 48,
                child: MenuAnchor(
                  style: _toolMenu(context),
                  onOpen: () => x.onHold?.call(true),
                  onClose: () => x.onHold?.call(false),
                  menuChildren: [
                    for (final a in hidden)
                      if (a == 'record' && x.record != null)
                        ColoredBox(color: Colors.black87, child: x.record!)
                      else
                        MenuItemButton(
                          leadingIcon: Icon(_tools[a]!.$2),
                          onPressed: x.actions[a],
                          child: AstraText(_tools[a]!.$1),
                        ),
                    MenuItemButton(
                      leadingIcon: const Icon(
                        Icons.dashboard_customize_outlined,
                      ),
                      onPressed: () => owner.edit(z),
                      child: const AstraText('布局与操作'),
                    ),
                  ],
                  builder: (ctx, ctl, _) => IconButton(
                    tooltip: ClientWords.of(context, '更多操作'),
                    color: video ? Colors.white : null,
                    onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
                    icon: const Icon(Icons.more_horiz_rounded),
                  ),
                ),
              ),
            )
          : owner.tool(
              t,
              z,
              width: widths[t]!,
              caption: labels[t],
              rowIndex: rowIndex,
              anchorGroup: align == 4 ? p.anchor(t) : null,
            );
      if (z == 3 && align == 3 && width >= 600) {
        const end = {'quality', 'line', 'record', 'sidebar', 'full', '+'};
        return Row(
          children: [
            ...list.where((id) => !end.contains(id)).map(cell),
            const Spacer(),
            ...list.where(end.contains).map(cell),
          ],
        );
      }
      if (align == 4) {
        List<String> group(int a) =>
            list.where((t) => p.anchor(t) == a).toList();
        final left = group(0), mid = group(1), right = group(2);
        double extent(List<String> keys) =>
            keys.fold(0.0, (s, x) => s + widths[x]!);
        final start = ((available - extent(mid)) / 2)
            .clamp(
              extent(left),
              math.max(extent(left), available - extent(right) - extent(mid)),
            )
            .toDouble();
        return Row(
          children: [
            ...left.map(cell),
            SizedBox(width: start - extent(left)),
            ...mid.map(cell),
            const Spacer(),
            ...right.map(cell),
          ],
        );
      }
      return Row(
        mainAxisAlignment: [
          MainAxisAlignment.start,
          MainAxisAlignment.end,
          MainAxisAlignment.center,
          MainAxisAlignment.spaceBetween,
        ][align],
        children: [
          for (final t in list) ...[
            if (t == 'quality' && safeGap) const SizedBox(width: 5),
            cell(t),
          ],
        ],
      );
    }

    final leading = items.take(slots).toList();
    final trailing = items.skip(slots).toList();
    final leadingRow = row(leading, 0);
    final trailingRow = trailing.isNotEmpty ? row(trailing, 1) : null;
    return owner.target(
      z,
      null,
      Container(
        key: ValueKey('room64-lane-$z'),
        width: width,
        padding: EdgeInsets.symmetric(horizontal: pad),
        // Replay combines the title and tools into one continuous scrim.
        decoration:
            video &&
                !(top && x.archiveFullscreen != null) &&
                !(x.providerVideo && (top || x.tv))
            ? _videoScrim(top)
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 48, child: leadingRow),
            if (trailingRow != null) SizedBox(height: 48, child: trailingRow),
          ],
        ),
      ),
      align: align,
      dualRow: trailing.isNotEmpty,
      safeGap: laneSafeGap,
      isLaneWidget: true,
    );
  }
}
