part of 'framework.dart';

/// Extracted from the archived release manifest at 9e67030e1, not a live feed.
const _archiveNotes64 = [
  ('5.8.0', '5152', '2026-12-03', '修复快速切换平台时封面延迟的问题，优先加载当前页的图片。'),
  ('5.7.4', '5150', '2026-12-01', '更新构建工具、屏幕共享和文件选择相关依赖。'),
  ('5.7.3', '5149', '2026-11-26', '修复部分 Linux 桌面播放无声的问题，恢复默认音频设备探测。'),
  ('5.7.2', '5148', '2026-11-26', '修复 Windows 多画面切换时的崩溃，以及输入法焦点丢失的问题。'),
];

extension _JournalViews on _Frame {
  Widget aboutView(BuildContext ctx) =>
      b.id == 'route.About' ? aboutOverview(ctx) : releaseHistory(ctx);

  // Only the sample library is shared. Recent-room removal never erases
  // the opt-in event journal, and vice versa.
  bool get _events => b.id == 'route.WatchJournal';
  bool get _recordsEnabled => _preferences.watch['enabled'] != false;
  bool get _journalErased => _preferences.watch['erased'] == true;
  int get _recentLimit => _preferences.watch['limit'] ?? 50;
  bool get _reversed =>
      widget.visit?.tasks['historyReverse'] ??
      values['historyReverse'] ??
      false;
  Set<int> get _removed => _preferences.watch['removed'] ?? const <int>{};
  Set<int> get _subscribed => _preferences.watch['following'] ?? const <int>{};
  bool get _unread =>
      !_events &&
      const {'empty', 'error', 'loading'}.contains(b.stage) &&
      values['historyReady'] != true &&
      widget.visit?.tasks['historyReady'] != true;
  List<int> get _recent => [
    if (!_unread)
      for (var i = 0; i < _watchMinutes.length; i++)
        if (!_removed.contains(i) &&
            (widget.spec.id != 'detail.undoDelete' ||
                i != 0 ||
                values['undone'] == true))
          i,
  ];
  void _rememberWatch(String key, Object data) => update(() {
    values[key] = data;
    widget.visit?.tasks[key] = data;
  });
  void _flipWatch() => _rememberWatch('historyReverse', !_reversed);

  void _openWatch(int i) => fire(
    i.isEven ? 'route.LivePlay/history:$i' : 'route.ArchivePlayer/$i:5812:0',
  );

  Widget _watchIcon(
    String id,
    String title,
    IconData icon,
    VoidCallback run, {
    bool active = false,
    String? caption,
  }) => individual(
    id,
    title,
    icon,
    run,
    caption == null
        ? IconButton(
            key: ValueKey(id),
            tooltip: title,
            onPressed: run,
            icon: Icon(icon, size: 21, color: active ? colors.primary : null),
          )
        : TextButton.icon(
            key: ValueKey(id),
            onPressed: run,
            icon: Icon(icon, size: 18),
            label: Text(caption),
          ),
    active: active,
  );

  Widget journal(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final query = historySearch.text.trim().toLowerCase();
    final source = _events ? _journalIds : _recent;
    final matches = [
      for (final i in _reversed ? source.reversed : source)
        if ((tab == 0 || tab == 1 && i.isEven || tab == 2 && i.isOdd) &&
            (_stories[i].$2 + _stories[i].$3 + _watchSite(i))
                .toLowerCase()
                .contains(query))
          i,
    ];
    final narrow = b.width < 360;
    final roomy = b.width >= 700;
    final short = b.height < 460;
    final other = _events ? '观看历史' : '观看日志';
    final controls = zoneHost(
      1,
      Padding(
        padding: EdgeInsets.fromLTRB(
          narrow ? 10 : inset,
          short ? 4 : 9,
          narrow ? 4 : inset,
          2,
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('history-filter-field'),
                controller: historySearch,
                textInputAction: TextInputAction.search,
                onChanged: (_) => update(() {}),
                style: TextStyle(fontSize: 14, color: t64.ink),
                decoration: _s64SearchDecoration(
                  context,
                  hintText: _events ? '搜索日志' : '搜索历史',
                  radius: 22,
                  dense: true,
                  prefixIcon: Icon(
                    AstraIcons.search,
                    size: 18,
                    color: t64.inkMuted,
                  ),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          onPressed: () => update(historySearch.clear),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 17,
                            color: t64.inkMuted,
                          ),
                        ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                ).copyWith(
                  prefixIconConstraints: const BoxConstraints(minWidth: 38),
                  constraints: const BoxConstraints(minHeight: 44),
                ),
              ),
            ),
            const SizedBox(width: 4),
            _watchIcon(
              'button:journal',
              other,
              _events ? AstraIcons.recent : Icons.bar_chart_rounded,
              () => fire(_events ? 'route.History' : 'route.WatchJournal'),
              caption: roomy ? other : null,
            ),
            if (_events) _periodButton(context),
            _watchIcon(
              _events ? 'journal:more' : 'history:more',
              _events ? '日志选项' : '历史管理',
              Icons.more_horiz_rounded,
              () => _events
                  ? _journalMenu(context, matches)
                  : _recentMenu(context, matches),
            ),
          ],
        ),
      ),
    );
    return frame(
      context,
      b.title,
      sampleResult(
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1168),
            child: Column(
              children: [
                controls,
                Expanded(
                  child: _events
                      ? _eventPane(context, matches)
                      : _recentPane(context, matches),
                ),
              ],
            ),
          ),
        ),
      ),
      head: DecoratedBox(
        decoration: BoxDecoration(
          color: t64.surface,
          border: Border(
            bottom: BorderSide(color: t64.hairline, width: 0.75),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: () => fire('back'),
                icon: Icon(
                  Icons.arrow_back_rounded,
                  size: 20,
                  color: t64.ink,
                ),
              ),
              Expanded(child: topicRow(context)),
              if (itemEnabled)
                bitIcon(
                  'tools',
                  '编辑工具栏',
                  IconButton(
                    tooltip: '编辑工具栏',
                    onPressed: () => openItems(),
                    icon: Icon(
                      AstraIcons.roomMenu,
                      size: 20,
                      color: t64.inkMuted,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      nav: true,
      hasToolRegion: true,
    );
  }

  Widget _noWatchResults() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
    child: Builder(
      builder: (ctx) {
        final t64 = PureLiveTokens64.of(ctx);
        return _s64Card(
          ctx,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: t64.accentSoft,
                    shape: SurfaceScale64.squircle(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(11),
                    child: Icon(
                      AstraIcons.search,
                      size: 26,
                      color: t64.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                txt(
                  _events ? '没有匹配的日志' : '没有匹配的观看记录',
                  bold: true,
                  color: t64.ink,
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () {
                    update(() {
                      tab = selectable.contains('all') ? 0 : initialTab;
                      historySearch.clear();
                    });
                  },
                  child: const Text('清空筛选'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _recentPane(BuildContext context, List<int> ids) {
    final t64 = PureLiveTokens64.of(context);
    final missing = _unread && b.stage == 'error';
    final loading = _unread && b.stage == 'loading';
    final empty = _recent.isEmpty && !missing && !loading;
    final total = _recent.length;
    final hidden = ids.length != total;
    final count = hidden
        ? '匹配 ${ids.length} / $total 条'
        : _recentLimit == 0
        ? '已保存 $total 条'
        : '$total / $_recentLimit 条';
    final title = missing
        ? '读取失败'
        : loading
        ? '正在读取'
        : count;
    final summary = Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '观看历史  ',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: t64.ink,
                  ),
                ),
                TextSpan(
                  text: title,
                  style: TextStyle(
                    fontSize: 12,
                    color: t64.inkMuted,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            key: const ValueKey('history-count'),
          ),
        ),
        if (ids.isNotEmpty) ...[
          _watchIcon(
            'button:direction',
            _reversed ? '最新在前' : '最早在前',
            _reversed ? Icons.arrow_upward_rounded : Icons.sort_rounded,
            _flipWatch,
            active: _reversed,
          ),
          _watchIcon(
            'history:contentFollow',
            '批量关注',
            Icons.playlist_add_check_rounded,
            () => _followHistory(context, ids),
            caption: b.width >= 700 ? '批量关注' : null,
          ),
        ],
        _watchIcon(
          'history:contentRefresh',
          values['historyRead'] == true ? '已刷新，重新读取' : '刷新历史',
          values['historyRead'] == true
              ? Icons.check_rounded
              : AstraIcons.refresh,
          _refreshHistory,
        ),
      ],
    );
    final scrollKey = ValueKey((
      tab,
      historySearch.text.trim(),
      _reversed,
      loading,
    ));
    Widget content() {
      if (empty || missing) {
        final compact = b.height < 460;
        final tone = empty ? t64.accent : t64.danger;
        final icon = DecoratedBox(
          decoration: ShapeDecoration(
            color: tone.withValues(alpha: t64.isDark ? 0.16 : 0.10),
            shape: SurfaceScale64.squircle(16),
          ),
          child: Padding(
            padding: EdgeInsets.all(compact ? 10 : 14),
            child: Icon(
              empty ? AstraIcons.recent : AstraIcons.loadError,
              size: compact ? 26 : 34,
              color: tone,
            ),
          ),
        );
        final message = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: compact
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            txt(
              empty ? '还没有观看记录' : '观看记录读取失败',
              size: 16,
              bold: true,
              color: t64.ink,
            ),
            const SizedBox(height: 4),
            txt(
              empty ? '看过的直播和回放会出现在这里' : '本次读取没有修改历史记录',
              size: 13,
              color: t64.inkMuted,
              lines: 2,
            ),
          ],
        );
        final action = FilledButton.tonal(
          style: FilledButton.styleFrom(
            shape: SurfaceScale64.squircle(SurfaceScale64.control),
          ),
          onPressed: empty ? () => fire('route.Popular') : _refreshHistory,
          child: Text(empty ? '去热门看看' : '重新读取'),
        );
        return Center(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(10),
            child: _s64Card(
              context,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 16 : 28,
                  vertical: compact ? 14 : 26,
                ),
                child: compact
                    ? Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.center,
                        spacing: 16,
                        runSpacing: 8,
                        children: [icon, message, action],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          icon,
                          const SizedBox(height: 12),
                          message,
                          const SizedBox(height: 12),
                          action,
                        ],
                      ),
              ),
            ),
          ),
        );
      }
      if (!loading && ids.isEmpty)
        return Center(
          child: SingleChildScrollView(
            primary: false,
            child: _noWatchResults(),
          ),
        );
      return LayoutBuilder(
        builder: (ctx, bounds) {
          final usable = bounds.maxWidth - 2 * inset;
          final scale = math.max(
            1.0,
            MediaQuery.textScalerOf(ctx).scale(14) / 14,
          );
          final compact = b.height < 460;
          // In short landscape a separate day heading would displace the
          // second row. Keep the date beside its cards and reflow for zoom.
          final rail = compact && usable >= 650 ? 42.0 * scale : 0.0;
          final gap = rail > 0 ? 8.0 : 12.0;
          final columns = ((usable - rail) / ((compact ? 233 : 236) * scale))
              .floor()
              .clamp(1, 3);
          final cardWidth = (usable - rail - gap * (columns - 1)) / columns;
          final stacked = !compact && columns > 1;
          Widget group(List<int> items) => Wrap(
            spacing: gap,
            runSpacing: 10,
            children: [
              for (final i in items)
                SizedBox(
                  width: cardWidth,
                  child: _recentCard(context, i, stacked, loading, cardWidth),
                ),
            ],
          );
          Widget dayRow(int day) {
            final items = loading
                ? [0, 1, 2]
                : ids.where((i) => i ~/ 3 == day).toList();
            final name = day == 0 ? '今天' : '昨天';
            final top = day == (_reversed ? 1 : 0)
                ? 0.0
                : rail > 0
                ? 6.0
                : 14.0;
            return Padding(
              padding: EdgeInsets.only(top: top),
              child: rail > 0
                  ? Row(
                      children: [
                        SizedBox(
                          width: rail,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: loading
                                ? _blankWatch(30, 16)
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      txt(
                                        name,
                                        size: 13,
                                        color: t64.accent,
                                        bold: true,
                                      ),
                                      _s64TabText(
                                        '${items.length} 条',
                                        size: 11,
                                        color: t64.inkMuted,
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        Expanded(child: group(items)),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        loading
                            ? _blankWatch(64, 16)
                            : _s64TabText(
                                '$name · ${items.length}',
                                size: 12.5,
                                color: t64.accent,
                                bold: true,
                              ),
                        const SizedBox(height: 7),
                        group(items),
                      ],
                    ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => _refreshHistory(),
            child: ListView(
              key: scrollKey,
              primary: false,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(inset, 2, inset, 20),
              children: [
                for (final day in _reversed ? [1, 0] : [0, 1])
                  if (loading || ids.any((i) => i ~/ 3 == day)) dayRow(day),
              ],
            ),
          );
        },
      );
    }

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: summary,
        ),
        Expanded(child: content()),
      ],
    );
  }

  Widget _blankWatch(double width, double height) => DecoratedBox(
    decoration: ShapeDecoration(
      color: colors.surfaceContainer,
      shape: SurfaceScale64.squircle(7),
    ),
    child: SizedBox(height: height, width: width),
  );

  Widget _recentCard(
    BuildContext context,
    int i,
    bool stacked,
    bool loading,
    double width,
  ) {
    final t64 = PureLiveTokens64.of(context);
    final story = _stories[i];
    final landscape = b.height < 460;
    final coverWidth = stacked
        ? width
        : math.min(119.0, width * (width < 310 ? .29 : .318));
    final live = i.isEven;
    final type = live ? '直播' : '回放';
    final cover = SizedBox(
      width: coverWidth,
      height: stacked
          ? width * .49
          : b.height < 460
          ? 63
          : 78,
      child: loading
          ? _blankWatch(coverWidth, 78)
          : Stack(
              fit: StackFit.expand,
              children: [
                photo(i),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.46, 1.0],
                        colors: [Color(0x00000000), Color(0x9A070A12)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  left: 6,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: const Color(0xEBFFFFFF),
                      shape: SurfaceScale64.squircle(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2.5),
                      child: mark(i, 15),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 5,
                  right: 5,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: const Color(0xBF121620),
                      shape: SurfaceScale64.squircle(
                        7,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.22),
                          width: 0.5,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (live) ...[
                            Container(
                              width: 5.5,
                              height: 5.5,
                              decoration: BoxDecoration(
                                color: t64.liveDot,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          txt(
                            type,
                            size: 10.5,
                            bold: true,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
    final remove = IconButton(
      key: ValueKey('history-remove-$i'),
      onPressed: () => _dropHistory(context, [i]),
      tooltip: '移除' + story.$3,
      style: landscape
          ? IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size.square(42),
            )
          : null,
      icon: Icon(Icons.close_rounded, size: 17, color: t64.inkSubtle),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (stacked) ...[face(i, radius: 9), const SizedBox(width: 5)],
            Expanded(child: txt(story.$3, size: 12, color: t64.inkMuted)),
            if (_subscribed.contains(i))
              Icon(AstraIcons.heart, size: 14, color: t64.accent),
          ],
        ),
        if (_recordsEnabled && !_journalErased)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _s64TabText(
              '${_watchClock(i, false)}–${_watchClock(i, true)} · ${_watchMinutes[i]}分',
              size: 11,
              lines: 2,
              color: t64.inkSubtle,
            ),
          ),
      ],
    );
    final caption = Padding(
      padding: EdgeInsets.fromLTRB(
        stacked ? 12 : 9,
        landscape ? 3 : 6,
        0,
        landscape ? 0 : 6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading) ...[
            _blankWatch(width * .34, 13),
            const SizedBox(height: 9),
            _blankWatch(width * .23, 11),
            const SizedBox(height: 9),
            _blankWatch(width * .30, 11),
          ] else ...[
            Padding(
              padding: EdgeInsets.only(right: landscape ? 6 : 0),
              child: txt(
                story.$2,
                bold: true,
                size: width < 310 ? 13 : 14,
                lines: 2,
                color: t64.ink,
              ),
            ),
            if (landscape)
              Row(
                children: [
                  Expanded(child: info),
                  remove,
                ],
              )
            else ...[
              const SizedBox(height: 2),
              info,
            ],
          ],
        ],
      ),
    );
    final metadata = Row(
      children: [
        if (!stacked) cover,
        Expanded(child: caption),
        if (!loading && !landscape) remove,
      ],
    );
    return _s64Card(
      context,
      radius: SurfaceScale64.card,
      child: InkWell(
        key: loading ? null : ValueKey('watch-row-$i'),
        onTap: loading ? null : () => _openWatch(i),
        onLongPress: loading ? null : () => _recentActions(context, i),
        child: stacked
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [cover, metadata],
              )
            : metadata,
      ),
    );
  }
}

// Same frozen local clock and start/stop pairs as the comparison fixture.
// Always derive displayed times and aggregates from the same session data.
const _watchMinutes = [52, 38, 26, 19, 12, 7];
String _watchSite(int i) => _networks64.values.elementAt(i % _sites.length);
String _watchClock(int i, bool stopped) {
  final elapsed =
      (20 - 2 * (i % 3)) * 60 + 50 - (stopped ? 0 : _watchMinutes[i]);
  return '${elapsed ~/ 60}:${(elapsed % 60).toString().padLeft(2, '0')}';
}
