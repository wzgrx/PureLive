part of 'framework.dart';

const _sources64 = <String, String>{
  'bilibili': '哔哩哔哩',
  'douyu': '斗鱼',
  'huya': '虎牙',
  'douyin': '抖音',
  'kuaishou': '快手',
  'xiaohongshu': '小红书',
  'yy': 'YY',
  'cc': '网易 CC',
  'twitch': 'Twitch',
  'soop': 'SOOP',
  'acfun': 'AcFun',
  'baidulive': '百度直播',
  'youtube': 'YouTube',
  'tiktok': 'TikTok',
  'weibo': '微博',
  'kick': 'Kick',
  'chzzk': 'CHZZK',
  'niconico': 'Niconico',
  'bigo': 'BIGO LIVE',
  '17live': '17LIVE',
  'twitcasting': 'TwitCasting',
  'showroom': 'SHOWROOM',
  'fc2live': 'FC2 Live',
  'inke': '映客',
  'jdlive': '京东直播',
  'kilakila': '克拉克拉',
  'kugoulive': '酷狗直播',
  'liveme': 'LiveMe',
  'looklive': 'LOOK 直播',
  'missevan': '猫耳 FM',
  'pandalive': 'PandaLive',
  'picarto': 'Picarto',
  'sixroom': '六间房',
  'steambroadcast': 'Steam 直播',
  'iptv': 'IPTV',
};
const _accountPaths64 = <String, String>{
  'bilibili': 'BiliBiliQRLogin',
  'douyu': 'DouyuAccountCookie',
  'huya': 'HuyaCookie',
  'douyin': 'DouyinCookie',
  'kuaishou': 'KuaishouCookie',
  'xiaohongshu': '',
  'yy': 'YyCookie',
  'twitch': 'TwitchCookie',
  'soop': 'Soop',
};

extension _PlatformEditors on _Frame {
  Widget siteMark(String id) => ClipPath(
    clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(7)),
    child: Image(
      image: img('$id.webp'),
      width: 26,
      height: 26,
      fit: BoxFit.contain,
    ),
  );

  Widget sortPlatforms(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final order = <String>{
      ...?(personal['siteOrder'] as List?)?.whereType<String>().where(
        _sources64.containsKey,
      ),
      ..._sources64.keys,
    }.toList();
    final hidden = Set<String>.from(
      personal['siteHidden'] ?? _sources64.keys.skip(9),
    )..retainAll(_sources64.keys);
    if (hidden.length == order.length) hidden.remove(order.first);
    final visible = order.where((id) => !hidden.contains(id)).toList();
    final hiddenRows = order.where(hidden.contains).toList();
    final compact = b.height < 460;
    final anchor = b.stage == 'scroll2'
        ? 'twitch'
        : compact
        ? 'douyin'
        : 'cc';
    final bool expanded = values['includeHidden'] ?? true;
    void save() {
      update(() {
        personal['siteOrder'] = [...visible, ...hiddenRows];
        personal['siteHidden'] = hiddenRows.toList();
      });
      persist();
    }

    void move(int from, int to) {
      if (pageFrozen ||
          from == to ||
          from < 0 ||
          from >= visible.length ||
          to < 0 ||
          to >= visible.length)
        return;
      visible.insert(to, visible.removeAt(from));
      save();
    }

    void show(String id, bool value) {
      if (pageFrozen) return;
      if (value && hiddenRows.remove(id)) {
        visible.add(id);
      } else if (!value && visible.length > 1 && visible.remove(id)) {
        hiddenRows.insert(0, id);
      } else {
        return;
      }
      save();
    }

    void toggleHidden() => update(() => values['includeHidden'] = !expanded);
    void restore() => previewAction(
      context,
      '恢复平台默认设置？',
      '恢复默认显示的 9 个平台和排列顺序，保留关注与观看记录。',
      '恢复默认',
      () {
        personal.remove('siteOrder');
        personal.remove('siteHidden');
        values.remove('includeHidden');
        if (subpageScroll.hasClients) subpageScroll.jumpTo(0);
        persist();
      },
    );

    Widget entry(String id, int i) {
      final shown = i >= 0;
      final name = _sources64[id]!;
      final last = shown && visible.length == 1;
      final movable = shown && !last && !pageFrozen;
      final inline = Row(
        children: [
          siteMark(id),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: 15,
                fontWeight: shown ? FontWeight.w600 : FontWeight.w500,
                color: shown ? t64.ink : t64.inkMuted,
              ),
            ),
          ),
        ],
      );
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: '显示$name',
            child: Switch.adaptive(
              key: ValueKey('site-switch-$id'),
              value: shown,
              onChanged: pageFrozen || last ? null : (v) => show(id, v),
            ),
          ),
          SizedBox.square(
            dimension: 48,
            child: movable
                ? Semantics(
                    label: '移动$name',
                    value: '第 ${i + 1} 位',
                    increasedValue: i + 1 < visible.length
                        ? '第 ${i + 2} 位'
                        : null,
                    decreasedValue: i > 0 ? '第 $i 位' : null,
                    onIncrease: i + 1 < visible.length
                        ? () => move(i, i + 1)
                        : null,
                    onDecrease: i > 0 ? () => move(i, i - 1) : null,
                    child: ReorderableDragStartListener(
                      key: ValueKey('site-drag-$id'),
                      index: i,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          color: t64.inkSubtle,
                          size: 22,
                        ),
                      ),
                    ),
                  )
                : last || shown && pageFrozen
                ? Tooltip(
                    message: last ? '至少保留一个平台' : '布局已锁定',
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: t64.inkSubtle,
                    ),
                  )
                : null,
          ),
        ],
      );
      final details = Padding(
        padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
        child: LayoutBuilder(
          builder: (_, limits) {
            final large =
                limits.maxWidth < 290 && b.scale * widget.fontScale > 1.25;
            final row = movable
                ? ReorderableDelayedDragStartListener(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: inline,
                    ),
                  )
                : inline;
            if (large)
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  children: [
                    row,
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                ),
              );
            return ConstrainedBox(
              constraints: BoxConstraints(minHeight: b.desktop ? 50 : 56),
              child: Row(
                children: [
                  Expanded(child: row),
                  controls,
                ],
              ),
            );
          },
        ),
      );
      if (!shown)
        return KeyedSubtree(key: ValueKey('site-$id'), child: details);
      // One continuous surface for visible entries, independent drag keys.
      final radius = Radius.circular(SurfaceScale64.card);
      final shape = SurfaceScale64.squircleCorners(
        BorderRadius.vertical(
          top: i == 0 ? radius : Radius.zero,
          bottom: i == visible.length - 1 ? radius : Radius.zero,
        ),
        side: visible.length == 1
            ? BorderSide(color: t64.cardHairline, width: t64.borderWidth)
            : BorderSide.none,
      );
      final showTopRim = i == 0 &&
          t64.isDark &&
          !t64.highContrast &&
          t64.materiality != MaterialityTier64.solidContrast;
      final rowBody = moderationAnchor(
        Column(
          children: [
            if (i != 0)
              Divider(
                height: 0.75,
                thickness: 0.75,
                indent: 52,
                endIndent: 14,
                color: t64.hairline.withValues(alpha: t64.isDark ? 0.85 : 0.72),
              ),
            details,
          ],
        ),
        active: b.stage.startsWith('scroll') && id == anchor,
      );
      return Material(
        key: ValueKey('site-$id'),
        color: t64.surface,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: showTopRim
            ? Stack(
                fit: StackFit.passthrough,
                children: [
                  rowBody,
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 1,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(gradient: t64.topSpecularRim),
                      ),
                    ),
                  ),
                ],
              )
            : rowBody,
      );
    }

    final visibility = individual(
      'button:visibility',
      '已隐藏的平台',
      Icons.visibility_outlined,
      toggleHidden,
      IconButton(
        key: const ValueKey('site-hidden-toggle'),
        tooltip: expanded ? '折叠已隐藏的平台' : '展开已隐藏的平台',
        onPressed: toggleHidden,
        icon: Icon(
          expanded ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          size: 20,
          color: expanded ? t64.accent : t64.inkMuted,
        ),
      ),
      active: expanded,
    );
    final header = zoneHost(
      1,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: t64.surfaceSecondary,
                shape: SurfaceScale64.squircle(
                  12,
                  side: BorderSide(
                    color: t64.cardHairline,
                    width: t64.borderWidth,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 17,
                      color: t64.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        pageFrozen
                            ? '布局已锁定，解锁后可调整平台顺序。'
                            : '拖动手柄或长按平台排序，至少保留一个。',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: t64.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _s64TabText(
                  '已显示 · ${visible.length}',
                  size: 13,
                  bold: true,
                  color: t64.accent,
                  lines: 2,
                ),
              ),
              visibility,
              individual(
                'button:restorePlatforms',
                '恢复默认',
                Icons.restore_rounded,
                () {
                  if (!pageFrozen) restore();
                },
                TextButton(
                  key: const ValueKey('site-restore'),
                  onPressed: pageFrozen ? null : restore,
                  child: const Text('恢复默认'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return frame(
      context,
      '平台显示与排序',
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ReorderableListView.builder(
            key: const ValueKey('moderation-body'),
            scrollController: subpageScroll,
            primary: false,
            buildDefaultDragHandles: false,
            padding: EdgeInsets.fromLTRB(inset, 14, inset, 26),
            header: header,
            itemCount: visible.length,
            itemBuilder: (_, i) => entry(visible[i], i),
            onReorderItem: move,
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hiddenRows.isNotEmpty) ...[
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: toggleHidden,
                    child: Row(
                      children: [
                        Expanded(
                          child: _s64Heading(
                            context,
                            '已隐藏 · ${hiddenRows.length}',
                          ),
                        ),
                        Icon(
                          expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: t64.inkSubtle,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                  if (expanded)
                    _s64Group(context, [
                      for (final id in hiddenRows) entry(id, -1),
                    ]),
                ],
              ],
            ),
          ),
        ),
      ),
      hasToolRegion: true,
    );
  }

  Widget platformAccounts(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final overseas = const {'twitch', 'soop'};
    final int selected = values['accountGroup'] ?? 0;
    final source = _accountPaths64.keys.where(
      (id) => selected == 0 || (selected == 2) == overseas.contains(id),
    );
    final List<Widget> controls = [
      _s64Heading(context, '登录状态'),
      _s64Group(context, [
        ListTile(
          leading: DecoratedBox(
            decoration: ShapeDecoration(
              color: t64.accentSoft,
              shape: SurfaceScale64.squircle(10),
            ),
            child: SizedBox.square(
              dimension: 34,
              child: Icon(
                Icons.account_circle_outlined,
                color: t64.accent,
                size: 20,
              ),
            ),
          ),
          title: _s64TabText('已配置 0 个平台', size: 15, bold: true, color: t64.ink),
          subtitle: Text(
            'Studio 只预览操作，不读取设备账号。',
            style: TextStyle(color: t64.inkMuted, fontSize: 12),
          ),
        ),
      ]),
      _s64Heading(context, '平台范围'),
      looseSegments(
        ['全部', '国内', '海外'],
        selected,
        (v) => update(() {
          values['accountGroup'] = v;
          if (subpageScroll.hasClients) subpageScroll.jumpTo(0);
        }),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          '平台账号与旧版云账号相互独立。',
          style: TextStyle(
            color: t64.inkMuted,
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ),
    ];
    Widget account(String id) {
      void enter() {
        final to = _accountPaths64[id]!;
        if (to.isNotEmpty) {
          fire('route.' + to);
          return;
        }
        surface<void>(
          context,
          PanelMode64.confirm,
          _sources64[id]!,
          (ctx) {
            final mt = PureLiveTokens64.of(ctx);
            return Column(
              children: [
                PanelTitle64(_sources64[id]!, close: () => Navigator.pop(ctx)),
                Expanded(
                  child: ListView(
                    primary: false,
                    padding: const EdgeInsets.all(18),
                    children: [
                      Text(
                        '尚未配置账号',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: mt.ink,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '请在客户端登录${_sources64[id]}。',
                        style: TextStyle(color: mt.inkMuted),
                      ),
                      const SizedBox(height: 18),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          shape: SurfaceScale64.squircle(SurfaceScale64.control),
                          side: BorderSide(
                            color: mt.cardHairline,
                            width: mt.borderWidth,
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('返回平台列表'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      }

      final name = _sources64[id]!;
      return individual(
        'account:site:' + id,
        name,
        Icons.person_outline_rounded,
        enter,
        ListTile(
          key: ValueKey('site-row:' + id),
          // Keep both group labels and the last card intact whenever ten
          // rows fit. Preserve the natural touch height on shorter phones.
          minTileHeight: b.height < 460
              ? 60
              : b.height >= 744 && b.height < 880
              ? ((b.height - 164) / _accountPaths64.length).clamp(60.0, 72.0)
              : null,
          leading: siteMark(id),
          title: txt(name, bold: true, color: t64.ink),
          subtitle: txt('未配置', size: 12, color: t64.inkMuted),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: t64.inkSubtle,
          ),
          onTap: enter,
        ),
        words: true,
      );
    }

    final rows = <Widget>[
      for (final foreign in [false, true])
        if (source.any((id) => overseas.contains(id) == foreign)) ...[
          _s64Heading(context, foreign ? '海外平台' : '国内平台'),
          _s64Group(context, [
            for (final id in source.where(
              (id) => overseas.contains(id) == foreign,
            ))
              account(id),
          ]),
        ],
    ];
    // At most nine rows. Measure both groups before positioning a saved
    // viewport, otherwise a lazy list extrapolates from the taller group.
    Widget pane(List<Widget> items, {bool track = true}) =>
        SingleChildScrollView(
          primary: false,
          controller: track ? subpageScroll : null,
          padding: EdgeInsets.fromLTRB(inset, 0, inset, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items,
          ),
        );
    return frame(
      context,
      '平台账号',
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: b.width >= 680
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: pane(controls, track: false)),
                    Expanded(child: pane(rows)),
                  ],
                )
              : pane([...controls, ...rows]),
        ),
      ),
      dock: true,
    );
  }
}
