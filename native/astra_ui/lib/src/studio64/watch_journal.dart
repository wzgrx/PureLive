part of 'framework.dart';

const _periods64 = ['今天', '本周', '本月', '本季度', '全部保留记录'];
const _eventKinds64 = ['全部', '开始', '停止'];
typedef _Event64 = ({int room, bool stopped});

extension _WatchJournal64 on _Frame {
  int get _period =>
      widget.visit?.tasks['watchPeriod'] ?? values['watchPeriod'] ?? 0;
  int get _kind => widget.visit?.tasks['watchKind'] ?? values['watchKind'] ?? 0;
  // Both sample dates (2 and 3 December 2026) fall in this week, month and quarter.
  List<int> get _journalIds => [
    if (!_journalErased)
      for (int i = 0; i < _watchMinutes.length; i++)
        if (_period != 0 || i < 3) i,
  ];
  List<_Event64> _timeline(List<int> ids) => [
    for (final i in ids)
      for (final end in _reversed ? [false, true] : [true, false])
        if (_kind == 0 || _kind == (end ? 2 : 1)) (room: i, stopped: end),
  ];

  Widget _periodButton(BuildContext ctx) {
    Future<void> select() async {
      final chosen = await shortChoice(ctx, '日志时间', _periods64, _period);
      if (chosen != null && mounted) _rememberWatch('watchPeriod', chosen);
    }

    return individual(
      'journal:period',
      '日志时间',
      Icons.date_range_rounded,
      select,
      TextButton(
        key: const ValueKey('journal:period'),
        onPressed: select,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            txt(
              _period == 4 ? '全部' : _periods64[_period],
              color: colors.primary,
              bold: true,
              size: 13,
            ),
            const Icon(Icons.expand_more_rounded, size: 17),
          ],
        ),
      ),
    );
  }

  Future<void> _journalMenu(BuildContext ctx, List<int> ids) async {
    final entries = _timeline(ids);
    final action = await _watchSheet<String>(
      ctx,
      '日志选项',
      (c) => StatefulBuilder(
        builder: (context, refresh) {
          Widget toggle(String id, String label, {bool parent = false}) =>
              SwitchListTile(
                key: ValueKey('watch-journal-$id'),
                title: Text(label, style: const TextStyle(fontSize: 14)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                value: _preferences.watch[id] != false,
                onChanged: !parent && !_recordsEnabled
                    ? null
                    : (value) {
                        update(() => _preferences.watch[id] = value);
                        refresh(() {});
                      },
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RoomSettingGroup(
                children: [
                  toggle('enabled', '记录观看日志', parent: true),
                  toggle('starts', '记录开始时间'),
                  toggle('stops', '记录停止时间'),
                ],
              ),
              const SizedBox(height: 12),
              txt(
                _recordsEnabled ? '开关只影响之后的事件，已有日志会保留。' : '已暂停记录。仍可查看以前的日志。',
                size: 13,
                lines: 4,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 8),
              txt(
                '仅在本机保留最近一年，最多 10,000 条。普通备份和同步不包含这些日志或开关。',
                size: 13,
                lines: 6,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              RoomSettingGroup(
                children: [
                  ListTile(
                    key: const ValueKey('watch-journal-export'),
                    enabled: entries.isNotEmpty,
                    leading: const Icon(Icons.ios_share_rounded),
                    title: const Text('导出预览'),
                    subtitle: Text('当前筛选 · ${entries.length} 条事件'),
                    onTap: entries.isEmpty
                        ? null
                        : () => Navigator.pop(c, 'export'),
                  ),
                  ListTile(
                    key: const ValueKey('watch-journal-clear'),
                    enabled: !_journalErased,
                    leading: const Icon(Icons.delete_outline_rounded),
                    textColor: _journalErased ? null : colors.error,
                    title: const Text('清空全部日志'),
                    onTap: _journalErased
                        ? null
                        : () => Navigator.pop(c, 'clear'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    if (!ctx.mounted) return;
    if (action == 'export') {
      final payload = entries
          .map((event) {
            final i = event.room;
            return '2026-12-0${3 - i ~/ 3} ${_watchClock(i, event.stopped)}  '
                '${_watchSite(i)}  房间 ${i + 1}  '
                '${event.stopped ? "停止观看 · 离开或切换了观看画面" : "开始观看"}';
          })
          .join('\n');
      await _watchSheet<void>(
        ctx,
        '导出预览',
        (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            note('${_periods64[_period]} · ${entries.length} 条事件'),
            txt(
              '已隐藏昵称和房间标识。可选取文字复制，预览不会写入文件。',
              size: 13,
              lines: 4,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            SelectableText(
              payload,
              key: const ValueKey('watch-export-body'),
              style: const TextStyle(fontSize: 13, height: 1.7),
            ),
          ],
        ),
      );
    } else if (action == 'clear' &&
        await _watchConfirm(
          ctx,
          '清空全部日志？',
          '将移除所有日期的开始和停止事件，包括当前筛选以外的日志。观看历史仍保留。',
          '清空',
        )) {
      update(() => _preferences.watch['erased'] = true);
    }
  }

  Widget _eventPane(BuildContext context, List<int> ids) {
    final tokens = PureLiveTokens64.of(context);
    final entries = _timeline(ids);
    final total = ids.fold<int>(0, (n, i) => n + _watchMinutes[i]);
    final orderedByTime = ids.toList()
      ..sort((a, b) => _watchMinutes[b].compareTo(_watchMinutes[a]));
    final split = b.width >= 690;
    final status =
        !_recordsEnabled ||
            (_preferences.watch['starts'] == false &&
                _preferences.watch['stops'] == false)
        ? '已暂停记录'
        : '本机记录';
    Widget heading(String text, String value) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 9),
      child: Row(
        children: [
          Expanded(child: txt(text, size: 15, bold: true, color: tokens.ink)),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              color: tokens.inkMuted,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('观看日志与统计', status),
        RoomSettingGroup(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_periods64[_period]} · ${ids.length} 个直播间',
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkMuted,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      DecoratedBox(
                        decoration: ShapeDecoration(
                          color: tokens.accentSoft,
                          shape: SurfaceScale64.squircle(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: Icon(
                            Icons.timelapse_rounded,
                            color: tokens.accent,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          total > 59
                              ? '${total ~/ 60} 小时 ${total % 60} 分钟'
                              : '$total 分钟',
                          key: const ValueKey('journal-duration'),
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                            color: tokens.ink,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            for (final i in orderedByTime)
              InkWell(
                key: ValueKey('watch-row-$i'),
                onTap: () => _openWatch(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.cardHairline,
                            width: 0.8,
                          ),
                        ),
                        child: face(i, radius: 15),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: txt(
                                    _stories[i].$3,
                                    bold: true,
                                    size: 13.5,
                                    color: tokens.ink,
                                  ),
                                ),
                                Text(
                                  '${_watchMinutes[i]} 分钟',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.accent,
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                              value: _watchMinutes[i] / math.max(total, 1),
                              minHeight: 5,
                              borderRadius: BorderRadius.circular(4),
                              color: tokens.accent,
                              backgroundColor: tokens.surfaceSecondary,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );

    Widget kindButton(int i) {
      void pick() => _rememberWatch('watchKind', i);
      final selected = i == _kind;
      return individual(
        'journal:contentKind$i',
        _eventKinds64[i] + '事件',
        Icons.schedule_rounded,
        pick,
        Semantics(
          selected: selected,
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton(
              key: ValueKey('journal:contentKind$i'),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: 11),
                shape: SurfaceScale64.squircle(
                  10,
                  side: selected
                      ? BorderSide(
                          color: tokens.accent.withValues(alpha: 0.34),
                          width: tokens.borderWidth,
                        )
                      : BorderSide.none,
                ),
                foregroundColor: selected
                    ? tokens.onAccentSoft
                    : tokens.inkMuted,
                backgroundColor: selected ? tokens.accentSoft : null,
              ),
              onPressed: pick,
              child: Text(
                _eventKinds64[i],
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
        active: selected,
        words: true,
      );
    }

    final timeline = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('起止事件', '${entries.length} 条'),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                primary: false,
                child: Row(
                  children: [for (var i = 0; i < 3; i++) kindButton(i)],
                ),
              ),
            ),
            _watchIcon(
              'button:direction',
              _reversed ? '最新在前' : '最早在前',
              _reversed ? Icons.arrow_upward_rounded : Icons.sort_rounded,
              _flipWatch,
              active: _reversed,
            ),
          ],
        ),
        const SizedBox(height: 4),
        RoomSettingGroup(
          children: [
            for (final e in entries)
              ListTile(
                key: ValueKey(
                  'watch-event-${e.room}-${e.stopped ? "end" : "start"}',
                ),
                minLeadingWidth: 18,
                horizontalTitleGap: 10,
                leading: mark(e.room, 19),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                title: txt(_stories[e.room].$3, bold: true, size: 14, lines: 2),
                subtitle: Text(
                  (e.room < 3 ? '今天' : '昨天') +
                      '  ' +
                      _watchClock(e.room, e.stopped) +
                      (e.stopped ? '  ·  停止观看\n离开或切换了观看画面' : '  ·  开始观看'),
                  style: TextStyle(
                    height: 1.5,
                    fontSize: 12,
                    color: tokens.inkMuted,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                isThreeLine: e.stopped,
                onTap: () => _openWatch(e.room),
              ),
          ],
        ),
      ],
    );
    Widget pane(Widget content) => SingleChildScrollView(
      primary: false,
      padding: EdgeInsets.fromLTRB(inset, 4, inset, 22),
      child: content,
    );
    if (_journalErased)
      return Center(
        child: pane(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AstraIcons.recent, size: 36, color: colors.primary),
              const SizedBox(height: 10),
              txt('还没有观看日志', bold: true),
              txt(
                _recordsEnabled ? '下次观看时会记录新的事件' : '可在日志选项里重新开启记录',
                color: colors.onSurfaceVariant,
                lines: 2,
                size: 13,
              ),
            ],
          ),
        ),
      );
    if (ids.isEmpty) return Center(child: pane(_noWatchResults()));
    return split
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: math.min(b.width * .43, 460),
                child: pane(summary),
              ),
              VerticalDivider(
                color: tokens.hairline,
                thickness: tokens.borderWidth,
                width: 1,
              ),
              Expanded(child: pane(timeline)),
            ],
          )
        : pane(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [summary, timeline],
            ),
          );
  }
}
