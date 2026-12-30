part of 'framework.dart';

extension _HistoryActions64 on _Frame {
  Future<T?> _watchSheet<T>(
    BuildContext ctx,
    String title,
    WidgetBuilder body,
  ) => surface<T>(
    ctx,
    PanelMode64.tools,
    title,
    (c) {
      final t64 = PureLiveTokens64.of(c);
      return Column(
        children: [
          PanelTitle64(title),
          Divider(
            height: 1,
            thickness: t64.borderWidth,
            color: t64.hairline,
          ),
          Expanded(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 22),
              child: body(c),
            ),
          ),
        ],
      );
    },
    width: 398,
  );

  Future<bool> _watchConfirm(
    BuildContext ctx,
    String title,
    String detail,
    String verb,
  ) async {
    final result = await surface<bool>(
      ctx,
      PanelMode64.confirm,
      title,
      (c) {
        final t64 = PureLiveTokens64.of(c);
        return Column(
          children: [
            PanelTitle64(title, closable: false),
            Divider(
              height: 1,
              thickness: t64.borderWidth,
              color: t64.hairline,
            ),
            Expanded(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    detail,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: t64.inkMuted,
                    ),
                  ),
                ),
              ),
            ),
            Divider(
              height: 1,
              thickness: t64.borderWidth,
              color: t64.hairline,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 14, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: FilledButton(
                      key: const ValueKey('watch-confirm'),
                      style: FilledButton.styleFrom(
                        backgroundColor: t64.danger,
                        foregroundColor:
                            contrastRatio64(Colors.white, t64.danger) >= 4.5
                            ? Colors.white
                            : const Color(0xFF0A0D14),
                        shape: SurfaceScale64.squircle(SurfaceScale64.control),
                      ),
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(verb),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
      height: 224,
    );
    return result == true && mounted;
  }

  void _refreshHistory() {
    // A retry resolves the preview fixture. Never resurrect cleared records.
    if (b.stage != 'empty') _rememberWatch('historyReady', true);
    update(() => values['historyRead'] = true);
  }

  Future<void> _recentMenu(BuildContext ctx, List<int> ids) async {
    final filtered = ids.length != _recent.length;
    final action = await _watchSheet<String>(
      ctx,
      '历史管理',
      (c) {
        final t64 = PureLiveTokens64.of(c);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _s64Group(c, [
              ListTile(
                leading: Icon(AstraIcons.refresh, color: t64.accent),
                title: const Text('刷新历史'),
                onTap: () => Navigator.pop(c, 'refresh'),
              ),
              ListTile(
                key: const ValueKey('history-limit'),
                leading: Icon(Icons.history_rounded, color: t64.accent),
                title: const Text('保留条数'),
                subtitle: _s64TabText(
                  _recentLimit == 0 ? '不限数量' : '最近 $_recentLimit 条',
                  size: 12,
                  color: t64.inkMuted,
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: t64.inkSubtle,
                ),
                onTap: () => Navigator.pop(c, 'limit'),
              ),
              ListTile(
                key: const ValueKey('history-clear'),
                enabled: ids.isNotEmpty,
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: ids.isEmpty ? t64.inkSubtle : t64.danger,
                ),
                title: Text(filtered ? '清空筛选结果' : '清空观看历史'),
                subtitle: _s64TabText(
                  '共 ${ids.length} 条',
                  size: 12,
                  color: ids.isEmpty ? t64.inkSubtle : t64.inkMuted,
                ),
                textColor: ids.isEmpty ? null : t64.danger,
                onTap: ids.isEmpty ? null : () => Navigator.pop(c, 'clear'),
              ),
            ]),
            const SizedBox(height: 14),
            txt(
              '移除历史后仍会保留观看日志和已关注的主播。',
              size: 13,
              lines: 4,
              color: t64.inkMuted,
            ),
          ],
        );
      },
    );
    if (!ctx.mounted) return;
    switch (action) {
      case 'refresh':
        _refreshHistory();
      case 'limit':
        await _historyLimit(ctx);
      case 'clear':
        await _dropHistory(ctx, ids, bulk: true);
    }
  }

  Future<void> _dropHistory(
    BuildContext ctx,
    List<int> ids, {
    bool bulk = false,
  }) async {
    if (ids.isEmpty) return;
    final filtered = ids.length != _recent.length;
    final question = !bulk
        ? '移除这条记录？'
        : filtered
        ? '清空筛选结果？'
        : '清空观看历史？';
    final subject = !bulk
        ? '「${_stories[ids.first].$3}」的观看记录'
        : filtered
        ? '匹配筛选的 ${ids.length} 条记录'
        : '全部 ${ids.length} 条观看记录';
    if (!await _watchConfirm(
      ctx,
      question,
      '将移除$subject。观看日志和已关注的主播会保留。',
      bulk ? '清空' : '移除',
    ))
      return;
    update(() {
      _preferences.watch['removed'] = {..._removed, ...ids};
      if (_recent.isEmpty) historySearch.clear();
    });
  }

  Future<void> _historyLimit(BuildContext ctx) async {
    const presets = [20, 50, 100, 200, 500, 0];
    final all = _recent;
    var chosen = _recentLimit;
    var revision = 0;
    String input = presets.contains(chosen) ? '' : chosen.toString();
    final limit = await _watchSheet<int>(
      ctx,
      '保留条数',
      (c) => StatefulBuilder(
        builder: (context, refresh) {
          final t64 = PureLiveTokens64.of(context);
          final draft = input.isEmpty ? chosen : int.tryParse(input.trim());
          final invalid = draft == null || draft < 0;
          final reduced = draft != null && draft > 0 && draft < all.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (b.height < 460)
                _s64TabText(
                  '观看历史 · 当前 ${all.length} 条',
                  size: 13,
                  bold: true,
                  color: t64.accent,
                )
              else
                _s64Heading(context, '观看历史 · 当前 ${all.length} 条'),
              Wrap(
                spacing: 8,
                runSpacing: b.desktop ? 6 : 0,
                children: [
                  for (final number in presets)
                    ChoiceChip(
                      key: ValueKey('history-limit-$number'),
                      label: Text(
                        number == 0 ? '不限' : '$number 条',
                        style: const TextStyle(
                          fontFeatures: [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                      showCheckmark: false,
                      selected: number == draft,
                      onSelected: (_) => refresh(() {
                        revision++;
                        input = '';
                        chosen = number;
                      }),
                    ),
                ],
              ),
              SizedBox(height: b.height < 460 ? 9 : 16),
              KeyedSubtree(
                key: const ValueKey('history-limit-custom'),
                child: TextFormField(
                  key: ValueKey(revision),
                  initialValue: input,
                  keyboardType: TextInputType.number,
                  maxLength: 9,
                  style: TextStyle(
                    color: t64.ink,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    labelText: '自定义条数',
                    hintText: '输入 0 表示不限',
                    errorText: invalid ? '请输入非负整数' : null,
                    filled: true,
                    fillColor: t64.surfaceSecondary,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        SurfaceScale64.control,
                      ),
                      borderSide: BorderSide(
                        color: t64.cardHairline,
                        width: t64.borderWidth,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        SurfaceScale64.control,
                      ),
                      borderSide: BorderSide(
                        color: t64.cardHairline,
                        width: t64.borderWidth,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        SurfaceScale64.control,
                      ),
                      borderSide: BorderSide(color: t64.accent, width: 1.5),
                    ),
                  ),
                  onChanged: (s) => refresh(() => input = s),
                ),
              ),
              if (b.desktop) const SizedBox(height: 8),
              if (reduced)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: t64.danger.withValues(alpha: t64.isDark ? 0.14 : 0.08),
                      shape: SurfaceScale64.squircle(
                        10,
                        side: BorderSide(
                          color: t64.danger.withValues(alpha: 0.32),
                          width: 0.75,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: Text(
                        '只保留最近 $draft 条，将移除较早的 ${all.length - draft} 条。',
                        style: TextStyle(
                          color: t64.danger,
                          fontSize: 13,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              FilledButton(
                key: const ValueKey('history-limit-save'),
                style: FilledButton.styleFrom(
                  shape: SurfaceScale64.squircle(SurfaceScale64.control),
                ),
                onPressed: invalid ? null : () => Navigator.pop(c, draft),
                child: Text(reduced ? '继续确认' : '保存'),
              ),
            ],
          );
        },
      ),
    );
    if (limit == null || !ctx.mounted) return;
    final trimmed = limit == 0 ? const <int>[] : all.skip(limit).toList();
    if (trimmed.isNotEmpty &&
        !await _watchConfirm(
          ctx,
          '缩减保留条数？',
          '保留最近 $limit 条。较早的 ${trimmed.length} 条历史将被移除，观看日志仍保留。',
          '确认缩减',
        ))
      return;
    update(() {
      _preferences.watch['limit'] = limit;
      _preferences.watch['removed'] = {..._removed, ...trimmed};
    });
  }

  Future<void> _recentActions(BuildContext ctx, int i) async {
    final saved = _subscribed.contains(i);
    final action = await _watchSheet<String>(
      ctx,
      _stories[i].$3,
      (c) {
        final t64 = PureLiveTokens64.of(c);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (b.height < 460)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    ClipPath(
                      clipper: ShapeBorderClipper(
                        shape: SurfaceScale64.squircle(SurfaceScale64.control),
                      ),
                      child: SizedBox(width: 88, height: 50, child: photo(i)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: txt(
                        _stories[i].$2,
                        size: 14,
                        bold: true,
                        lines: 2,
                        color: t64.ink,
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              ClipPath(
                clipper: ShapeBorderClipper(
                  shape: SurfaceScale64.squircle(SurfaceScale64.card),
                ),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      photo(i),
                      const Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0.55, 1.0],
                              colors: [Color(0x00000000), Color(0x88070A12)],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _s64Heading(c, _stories[i].$2),
            ],
            _s64Group(c, [
              ListTile(
                key: const ValueKey('history-open'),
                leading: Icon(AstraIcons.play, color: t64.accent),
                title: Text(i.isEven ? '进入直播间' : '观看回放'),
                subtitle: Text(_watchSite(i)),
                onTap: () => Navigator.pop(c, 'open'),
              ),
              ListTile(
                key: const ValueKey('history-follow'),
                leading: Icon(AstraIcons.heart, color: t64.accent),
                title: Text(saved ? '取消关注' : '关注主播'),
                onTap: () => Navigator.pop(c, 'follow'),
              ),
              ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: t64.danger),
                title: Text(
                  '移除记录',
                  style: TextStyle(color: t64.danger),
                ),
                onTap: () => Navigator.pop(c, 'remove'),
              ),
            ]),
          ],
        );
      },
    );
    if (!ctx.mounted) return;
    switch (action) {
      case 'open':
        _openWatch(i);
      case 'follow':
        update(
          () => _preferences.watch['following'] = saved
              ? (_subscribed.toSet()..remove(i))
              : {..._subscribed, i},
        );
      case 'remove':
        await _dropHistory(ctx, [i]);
    }
  }

  Future<void> _followHistory(BuildContext ctx, List<int> ids) async {
    final saved = _subscribed;
    final options = ids.where((i) => !saved.contains(i)).toSet();
    final pending = <int>{};
    final compact =
        b.height < 460 && MediaQuery.textScalerOf(ctx).scale(14) <= 18;
    Widget commit(BuildContext c) => FilledButton(
      key: const ValueKey('history-follow-save'),
      style: FilledButton.styleFrom(
        shape: SurfaceScale64.squircle(SurfaceScale64.control),
      ),
      onPressed: pending.isEmpty ? null : () => Navigator.pop(c, true),
      child: Text(options.isEmpty ? '已全部关注' : '关注所选主播'),
    );
    final result = await _watchSheet<bool>(
      ctx,
      '批量关注',
      (c) => StatefulBuilder(
        builder: (context, refresh) {
          final t64 = PureLiveTokens64.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _s64TabText(
                      '已选 ${pending.length} 位',
                      size: 14,
                      bold: true,
                      color: t64.ink,
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('history-follow-all'),
                    onPressed: options.isEmpty
                        ? null
                        : () => refresh(() {
                            if (pending.length == options.length) {
                              pending.clear();
                            } else {
                              pending.addAll(options);
                            }
                          }),
                    child: Text(
                      pending.length == options.length && options.isNotEmpty
                          ? '取消全选'
                          : '全选',
                    ),
                  ),
                  if (compact) ...[const SizedBox(width: 12), commit(c)],
                ],
              ),
              _s64Group(context, [
                for (final i in ids)
                  CheckboxListTile(
                    key: ValueKey('history-check-$i'),
                    secondary: face(i, radius: 15),
                    title: txt(_stories[i].$3, bold: true, lines: 2, color: t64.ink),
                    subtitle: txt(
                      saved.contains(i) ? '已关注' : _watchSite(i),
                      size: 12,
                      color: saved.contains(i) ? t64.accent : t64.inkMuted,
                    ),
                    value: pending.contains(i) || saved.contains(i),
                    onChanged: saved.contains(i)
                        ? null
                        : (v) => refresh(() {
                            if (v == true) {
                              pending.add(i);
                            } else {
                              pending.remove(i);
                            }
                          }),
                  ),
              ]),
              if (!compact) ...[const SizedBox(height: 12), commit(c)],
            ],
          );
        },
      ),
    );
    if (result == true && mounted)
      update(() => _preferences.watch['following'] = {...saved, ...pending});
  }
}
