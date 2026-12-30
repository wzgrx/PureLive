part of 'framework.dart';

/// A result belongs to one Studio visit. It never enters the layout store.
class _ArchiveResult64 {
  const _ArchiveResult64({
    this.query,
    this.order,
    this.collection,
    this.period,
    this.days,
    this.cleared = false,
    this.speed,
    this.episode,
    this.clip,
  });

  final String? query, period, clip;
  final int? order, collection, episode;
  final RangeValues? days;
  final bool cleared;
  final double? speed;

  bool accepts(int slot) => switch (collection) {
    1 => const {2, 3, 6, 9, 10, 11, 17}.contains(slot),
    2 => const {0, 7, 8}.contains(slot),
    3 => const {4, 5, 12, 13, 14, 16}.contains(slot),
    _ => true,
  };

  void arrange(
    List<int> items,
    String Function(int) author,
    int Function(int) length,
  ) {
    if (order == null || order! < 2) return;
    items.sort((a, b) {
      final by = switch (order) {
        2 => b.compareTo(a),
        3 => length(b).compareTo(length(a)),
        4 => length(a).compareTo(length(b)),
        5 => author(a).compareTo(author(b)),
        6 => author(b).compareTo(author(a)),
        _ => 0,
      };
      return by == 0 ? a.compareTo(b) : by;
    });
  }
}

extension _ArchiveSamples on _Frame {
  // The underlying catalog or player owns the movable actions. This transient
  // surface keeps dismissal, form input and confirmation fixed. Episode tabs
  // retain their individual identities through looseSegments.
  Widget archiveOverlay64(BuildContext ctx) {
    final k = b.kind;
    final player = k == 'speed' || k == 'episodes';
    final confirm = k == 'wipe';
    final dates = k == 'dates';
    final fine = unit == 'speed-panel';
    final input = k == 'filter';
    final owner = confirm
        ? 'DouyuVod'
        : player
        ? 'ArchivePlayer'
        : b.group == 'media'
        ? 'VideoCatalog'
        : 'ReplayArchives';
    final result = values['archiveResult'] as _ArchiveResult64?;
    final variant = confirm ? 'history' : 'main';
    if (result != null) {
      return sampleBackground(owner, variant: variant, result: result);
    }

    final size = canvasSize;
    final height = math.max(
      1.0,
      size.height - (input ? MediaQuery.viewInsetsOf(ctx).bottom : 0),
    );
    final short = height < 460;
    final side = PanelGeometry64.side(size);
    final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
    final width = switch (k) {
      'collection' => 258.0,
      'sort' => 288.0,
      'episodes' => short ? 338.0 : 370.0,
      'dates' => short && size.width >= 560 && scale <= 1.2 ? 556.0 : 376.0,
      'wipe' => 392.0,
      _ => 354.0,
    };
    final preferred = switch (k) {
      'collection' ||
      'sort' => 78.0 + b.items.length * 46.0 + (k == 'sort' ? 32 : 0),
      'datePick' => 275.0,
      'filter' => b.desktop ? 178.0 : 188.0,
      'speed' => b.desktop ? (fine ? 306.0 : 295.0) : 318.0,
      'episodes' => values['season'] == 1 ? 678.0 : 422.0,
      'dates' =>
        b.desktop
            ? 514.0
            : b.wide
            ? 532.0
            : 570.0,
      'wipe' => b.desktop ? 158.0 : 170.0,
      _ => 300.0,
    };
    final usable = Size(size.width, height);
    final anchor = Offset(
      widget.hand ? 54 : size.width - (player && b.wide ? 168 : 76),
      player
          ? short
                ? height - 82
                : b.wide
                ? 143
                : size.width * 9 / 16 + 155
          : short
          ? 75
          : size.width >= 840
          ? 76
          : 122,
    );
    final bounds = PanelGeometry64.bounds(
      usable,
      confirm ? PanelMode64.confirm : PanelMode64.choice,
      origin: anchor,
      preferredWidth: width,
      preferredHeight: preferred * math.max(1.0, scale),
    );
    // On short screens keep all controls visible where possible. The list
    // can still scroll independently at large system text scales.
    final rect = side && short && !confirm
        ? Rect.fromLTWH(
            widget.hand ? 10 : size.width - bounds.width - 10,
            (height - bounds.height) / 2,
            bounds.width,
            bounds.height,
          )
        : bounds;

    // The modal owns its entire lane in short landscape. The normal split
    // reserves less width for details than the picker needs. Reuse the
    // player's video-only view in the remaining lane so the preview's
    // timeline, ten-second actions and live shortcut stay together.
    final gutter = size.width - rect.width >= 180 ? rect.width + 20 : 0.0;
    final splitPlayer = player && side && short;
    final room = size.width - gutter;
    final playerMode = room >= 380 * math.max(1.0, scale) ? 'full' : 'clean';
    return Stack(
      fit: StackFit.expand,
      children: [
        if (splitPlayer) ...[
          ColoredBox(color: colors.surface),
          Positioned.fill(
            left: widget.hand ? gutter : 0,
            right: widget.hand ? 0 : gutter,
            child: sampleBackground(owner, variant: playerMode),
          ),
        ] else
          sampleBackground(owner, variant: variant),
        GestureDetector(
          onTap: () => fire('back'),
          behavior: HitTestBehavior.opaque,
          child: ColoredBox(
            color: confirm ? const Color(0x59050810) : const Color(0x33050810),
          ),
        ),
        Positioned.fromRect(
          rect: rect,
          child: SurfacePanel64(
            bounds: rect,
            available: usable,
            elevation: 0,
            compact: !confirm && !dates && k != 'episodes',
            child: confirm
                ? _clearHistory64()
                : Column(
                    children: [
                      PanelTitle64(
                        k == 'speed'
                            ? fine
                                  ? '精细调速'
                                  : '回放速度'
                            : utilityTitle,
                        close: () => fire('back'),
                        action: k == 'speed'
                            ? TextButton(
                                key: const ValueKey('archive-speed-apply'),
                                onPressed: () => _showResult64(
                                  _ArchiveResult64(speed: _speedDraft64),
                                ),
                                child: const Text('应用'),
                              )
                            : null,
                      ),
                      Divider(
                        height: 1,
                        thickness: PureLiveTokens64.of(ctx).borderWidth,
                        color: PureLiveTokens64.of(ctx).hairline,
                      ),
                      Expanded(child: replayTools(ctx)),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  void _showResult64(_ArchiveResult64 result) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (result.order != null) writeSetting64('archiveOrder', result.order);
    if (result.collection != null) {
      writeSetting64('archiveCollection', result.collection);
    }
    if (result.period != null) writeSetting64('archivePeriod', result.period);
    if (result.cleared) {
      replayProgress.clear();
      _preferences.watch['replayProgressCleared'] = true;
    }
    setU('archiveResult', result);
  }

  Widget _clearHistory64() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(utilityTitle, style: SurfaceScale64.title),
                const SizedBox(height: 10),
                Text(
                  advice,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => fire('back'),
              child: Text(b.items.first),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () =>
                  _showResult64(const _ArchiveResult64(cleared: true)),
              child: Text(b.items.last),
            ),
          ],
        ),
      ],
    ),
  );

  double get _speedDraft64 =>
      values['speedValue'] ?? (b.stage == 'scroll1' ? 2.5 : 1.0);

  Widget replayTools(BuildContext ctx) {
    switch (b.kind) {
      case 'filter':
        const field = '标题或作者';
        return scroll([
          inputU(field, '旅行'),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => fillU(field, ''),
                child: const Text('清除筛选'),
              ),
              FilledButton(
                onPressed: () => _showResult64(
                  _ArchiveResult64(query: draft(field, '旅行').trim()),
                ),
                child: const Text('查看视频'),
              ),
            ],
          ),
        ], padding: 12);
      case 'collection':
      case 'sort':
        final order = b.kind == 'sort';
        final int selected = readSetting64(
          order ? 'archiveOrder' : 'archiveCollection', 0,
        );
        return ListView(
          primary: false,
          padding: const EdgeInsets.all(8),
          children: [
            if (order)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 10, 9),
                child: txt(
                  advice,
                  size: 13,
                  color: colors.onSurfaceVariant,
                  lines: 2,
                ),
              ),
            for (final (i, label) in b.items.indexed)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                minTileHeight: 46,
                selected: i == selected,
                title: Text(label, style: const TextStyle(fontSize: 14)),
                trailing: i == selected
                    ? const Icon(Icons.check_rounded, size: 20)
                    : null,
                onTap: () => _showResult64(
                  order
                      ? _ArchiveResult64(order: i)
                      : _ArchiveResult64(collection: i),
                ),
              ),
          ],
        );
      case 'speed':
        return _rateSelection64(ctx);
      case 'datePick':
        return _rangeOptions64(ctx);
      case 'dates':
        return _customDates64(ctx);
      default:
        return _sceneList64();
    }
  }

  Widget _presetGrid64(
    BuildContext ctx,
    List<String> labels,
    int columns,
    int selected,
    ValueChanged<int> choose,
  ) {
    final tokens = PureLiveTokens64.of(ctx);
    final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
    return LayoutBuilder(
      builder: (ctx, box) {
        final count = scale > 1.32 || box.maxWidth < 285
            ? math.max(2, columns - 1)
            : columns;
        final width = (box.maxWidth - 6 * (count - 1)) / count;
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (i, label) in labels.indexed)
              Semantics(
                button: true,
                selected: i == selected,
                child: Material(
                  color: i == selected
                      ? tokens.accentSoft
                      : tokens.surfaceSecondary,
                  shape: SurfaceScale64.squircle(
                    SurfaceScale64.control,
                    side: BorderSide(
                      color: i == selected
                          ? tokens.accent.withValues(alpha: 0.36)
                          : tokens.cardHairline,
                      width: tokens.borderWidth,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => choose(i),
                    child: Container(
                      width: width,
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: i == selected
                              ? tokens.onAccentSoft
                              : tokens.ink,
                          fontWeight: i == selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _rateSelection64(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final rate = _speedDraft64;
    void set(double speed) =>
        setU('speedValue', (speed * 20).round().clamp(5, 80) / 20);
    final rates = b.items.map(double.parse).toList();
    final selected = rates.indexWhere((r) => (r - rate).abs() < .005);
    return ListView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: '减速',
              onPressed: rate <= .25 ? null : () => set(rate - .05),
              icon: const Icon(Icons.remove_rounded),
            ),
            Flexible(
              child: TextButton(
                onPressed: () => set(1),
                style: TextButton.styleFrom(
                  backgroundColor: tokens.accentSoft,
                  shape: SurfaceScale64.squircle(12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                ),
                child: Tooltip(
                  message: '恢复默认',
                  child: NumberFlow64(
                    text: '${rate.toStringAsFixed(2)}×',
                    throttle: Duration.zero,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: tokens.onAccentSoft,
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '加速',
              onPressed: rate >= 4 ? null : () => set(rate + .05),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        if (unit == 'speed-panel')
          Slider(
            value: rate,
            min: .25,
            max: 4,
            divisions: 75,
            onChanged: set,
            semanticFormatterCallback: (s) => '${s.toStringAsFixed(2)} 倍',
          )
        else
          Center(
            child: TextButton(
              onPressed: () => fire('ui.replay.speed-panel'),
              child: const Text('精细调速'),
            ),
          ),
        _presetGrid64(
          ctx,
          [for (final r in b.items) '$r×'],
          4,
          selected,
          (i) => set(rates[i]),
        ),
      ],
    );
  }

  Widget _rangeOptions64(BuildContext ctx) {
    final labels = b.items;
    final String period = readSetting64('archivePeriod', '近 30 天');
    final selected = labels.indexOf(period == '自定范围' ? '自定义日期' : period);
    return ListView(
      primary: false,
      padding: const EdgeInsets.all(12),
      children: [
        _presetGrid64(ctx, labels, 3, selected, (i) {
          final label = labels[i];
          if (label.contains('自定义')) {
            fire('ui.replay.date-range');
            return;
          }
          final today = DateUtils.dateOnly(DateTime.now());
          final yearDays = DateTime.utc(
            today.year,
            today.month,
            today.day,
          ).difference(DateTime.utc(today.year)).inDays;
          final days = switch (label) {
            '今天' => const RangeValues(0, 0),
            '昨天' => const RangeValues(1, 1),
            '今年' => RangeValues(0, yearDays.toDouble()),
            '去年全年' => RangeValues(
              yearDays + 1.0,
              yearDays +
                  (DateUtils.getDaysInMonth(today.year - 1, 2) == 29
                      ? 366.0
                      : 365.0),
            ),
            _ => RangeValues(
              0,
              (int.tryParse(label.replaceAll(RegExp('[^0-9]'), '')) ?? 731) -
                  1.0,
            ),
          };
          _showResult64(_ArchiveResult64(period: label, days: days));
        }),
      ],
    );
  }

  Widget _customDates64(BuildContext ctx) {
    final limit = DateUtils.dateOnly(DateTime.now());
    DateTime capped(DateTime date) => date.isAfter(limit) ? limit : date;
    final begin = capped(values['start'] ?? DateTime.parse(b.items.first));
    final end = capped(values['end'] ?? DateTime.parse(b.items.last));
    final bool editingEnd = values['editingEnd'] ?? false;
    String label(DateTime d) => '${d.year}/${d.month}/${d.day}';
    int days(DateTime d) =>
        DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final valid = !end.isBefore(begin);
    void select(DateTime day) => update(() {
      values[editingEnd ? 'end' : 'start'] = day;
      values['editingEnd'] = true;
      values.remove('monthCursor');
    });
    final apply = SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: !valid
            ? null
            : () {
                final today = days(DateTime.now());
                _showResult64(
                  _ArchiveResult64(
                    period: '自定范围',
                    days: RangeValues(
                      (today - days(end)).toDouble(),
                      (today - days(begin)).toDouble(),
                    ),
                  ),
                );
              },
        child: Text(
          valid ? '应用范围 · 共 ${days(end) - days(begin) + 1} 天' : '应用范围',
        ),
      ),
    );
    // Keep the entire month visible on a short screen. Day cells occupy the
    // available height. Moving between months never commits a different date.
    if (canvasSize.height < 460 &&
        canvasSize.width >= 560 &&
        MediaQuery.textScalerOf(ctx).scale(14) <= 16.8) {
      final DateTime current = editingEnd ? end : begin;
      final DateTime month =
          values['monthCursor'] ?? DateTime(current.year, current.month);
      final offset = month.weekday - 1;
      final count = DateUtils.getDaysInMonth(month.year, month.month);
      void step(int by) =>
          setU('monthCursor', DateTime(month.year, month.month + by));
      final tokens = PureLiveTokens64.of(ctx);
      Widget cell(int n) {
        if (n < 1 || n > count) return const SizedBox();
        final date = DateTime(month.year, month.month, n);
        final endpoint =
            DateUtils.isSameDay(date, begin) || DateUtils.isSameDay(date, end);
        final ranged = !date.isBefore(begin) && !date.isAfter(end);
        return Semantics(
          label: label(date),
          selected: endpoint,
          button: true,
          child: Padding(
            padding: const EdgeInsets.all(1.5),
            child: Material(
              shape: SurfaceScale64.squircle(9),
              clipBehavior: Clip.antiAlias,
              color: endpoint
                  ? tokens.accent
                  : ranged
                  ? tokens.accentSoft
                  : Colors.transparent,
              child: InkWell(
                onTap: date.isAfter(limit) ? null : () => select(date),
                child: Center(
                  child: Text(
                    '$n',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: endpoint ? FontWeight.w700 : FontWeight.w500,
                      color: date.isAfter(limit)
                          ? tokens.inkSubtle
                          : endpoint
                          ? tokens.onAccent
                          : ranged
                          ? tokens.onAccentSoft
                          : tokens.ink,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Row(
          children: [
            SizedBox(
              width: 185,
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: '上个月',
                          onPressed: month.year <= 2010 && month.month == 1
                              ? null
                              : () => step(-1),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: Center(
                            child: txt(
                              '${month.year}/${month.month}',
                              size: 14,
                              bold: true,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '下个月',
                          onPressed: DateUtils.isSameMonth(month, limit)
                              ? null
                              : () => step(1),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    for (final last in [false, true])
                      TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: editingEnd == last
                              ? colors.primaryContainer
                              : null,
                        ),
                        onPressed: () => update(() {
                          values['editingEnd'] = last;
                          values.remove('monthCursor');
                        }),
                        child: Text(
                          (last ? '止  ' : '起  ') + label(last ? end : begin),
                        ),
                      ),
                    if (!valid) helpU('结束日期早于开始日期', warn: true),
                    const SizedBox(height: 8),
                    apply,
                  ],
                ),
              ),
            ),
            const VerticalDivider(width: 20),
            Expanded(
              child: Column(
                key: const ValueKey('archive-calendar-short'),
                children: [
                  Row(
                    children: [
                      for (final d in '一二三四五六日'.split(''))
                        Expanded(
                          child: Center(
                            child: txt(
                              d,
                              size: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                  for (int week = 0; week < (count + offset + 6) ~/ 7; week++)
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int col = 0; col < 7; col++)
                            Expanded(child: cell(week * 7 + col - offset + 1)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Column(
        children: [
          RoomSegments(
            ['起 ${label(begin)}', '止 ${label(end)}'],
            editingEnd ? 1 : 0,
            (i) => setU('editingEnd', i == 1),
          ),
          Expanded(
            child: SingleChildScrollView(
              primary: false,
              child: Localizations.override(
                context: ctx,
                locale: const Locale('zh', 'CN'),
                delegates: GlobalMaterialLocalizations.delegates,
                child: CalendarDatePicker(
                  key: ValueKey(editingEnd),
                  initialDate: editingEnd ? end : begin,
                  firstDate: DateTime(2010),
                  lastDate: limit,
                  onDateChanged: select,
                ),
              ),
            ),
          ),
          if (!valid) helpU('结束日期应晚于或等于开始日期', warn: true),
          apply,
        ],
      ),
    );
  }

  Widget _sceneList64() {
    final tokens = tokens64;
    final int active = values['season'] ?? 0;
    const chapters = ['清晨出发', '穿过云海', '日照金山', '下山路上'];
    final episodes = active == 0;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: looseSegments(b.items, active, (i) => setU('season', i)),
        ),
        Expanded(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              for (
                int i = 0;
                i < (episodes ? chapters.length : _stories.length);
                i++
              )
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    horizontalTitleGap: 10,
                    selected: episodes ? i == 2 : i == 0,
                    selectedTileColor: tokens.accentSoft,
                    shape: SurfaceScale64.squircle(
                      SurfaceScale64.control,
                      side: (episodes ? i == 2 : i == 0)
                          ? BorderSide(
                              color: tokens.accent.withValues(alpha: 0.34),
                              width: tokens.borderWidth,
                            )
                          : BorderSide.none,
                    ),
                    leading: ClipPath(
                      clipper: ShapeBorderClipper(
                        shape: SurfaceScale64.squircle(9),
                      ),
                      child: SizedBox(
                        width: 60,
                        height: 40,
                        child: photo(episodes ? const [7, 6, 0, 2][i] : i),
                      ),
                    ),
                    title: txt(
                      episodes ? chapters[i] : _stories[i].$2,
                      bold: true,
                      lines: 2,
                      color: (episodes ? i == 2 : i == 0)
                          ? tokens.onAccentSoft
                          : tokens.ink,
                    ),
                    subtitle: Text(
                      episodes ? '第 ${i + 1} 集' : '12 月 ${19 - i} 日',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkMuted,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    trailing: (episodes ? i == 2 : i == 0)
                        ? Icon(Icons.play_arrow_rounded, color: tokens.accent)
                        : null,
                    onTap: () => _showResult64(
                      episodes
                          ? _ArchiveResult64(
                              episode: i,
                              clip: '0:5812:${i == 2 ? 33 : 0}',
                            )
                          : _ArchiveResult64(clip: '$i:1900:0'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
