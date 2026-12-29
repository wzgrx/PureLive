part of 'framework.dart';

// Only mounted after changing clips. Keep the Studio page and other scroll
// views still, including when this list is inside a scrollable design canvas.
class _SelectedRecording64 extends StatefulWidget {
  const _SelectedRecording64({required super.key, required this.child});
  final Widget child;

  @override
  State<_SelectedRecording64> createState() => _SelectedRecordingState64();
}

class _SelectedRecordingState64 extends State<_SelectedRecording64> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box == null || !box.attached) return;
      final position = Scrollable.of(context).position;
      // A fully visible tile needs neither correction.
      position.ensureVisible(
        box,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      position.ensureVisible(
        box,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

extension _UtilityMedia64 on _Frame {
  Widget stationScene(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final guide = b.kind == 'guide',
        miss = unit == 'iptvEmpty',
        stale = unit == 'iptvSync' && values['retried'] != true;
    final side = unit == 'epg-wide' || unit == 'catchup';
    final int day = values['day'] ?? (guide ? 1 : 0);
    final String query = historySearch.text.trim().toLowerCase();
    final hits = [
      for (int i = 0; i < 12; i++)
        if ((day == 0 || guide || i % 4 == day - 1) &&
            ('旅行频道 卫视 体育 纪录片'.split(' ')[i % 4] + _channelData[i].$2)
                .toLowerCase()
                .contains(query))
          i,
    ];
    final tools = <Widget>[
      if (side && b.width < 680)
        miniScene('旅行频道', unit == 'catchup' ? '回看中 · 13:00' : '正在直播'),
      if (!guide) taskSearch('查找频道'),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: looseSegments(b.items, day, (v) => setU('day', v)),
      ),
      if (stale) ...[
        _ru64Group(
          ctx,
          borderColor: t64.warning.withValues(alpha: t64.isDark ? 0.42 : 0.28),
          children: [
            actionU(
              '重试同步',
              AstraIcons.refresh,
              sub: advice,
              onTap: () => setU('retried', true),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
      if (!guide)
        _ru64Group(
          ctx,
          children: [
            actionU(
              '家庭电视',
              Icons.live_tv_rounded,
              sub: '${hits.length} 个频道 · ' + (stale ? '沿用缓存' : '本地列表'),
              onTap: () => fire('ui.iptv.source-action'),
            ),
          ],
        ),
    ];
    final results = <Widget>[
      if (miss)
        _ru64Group(
          ctx,
          children: [
            actionU(
              '选择节目单',
              Icons.event_note_rounded,
              sub: advice,
              onTap: () => fire('ui.iptv.guide'),
            ),
          ],
        )
      else if (hits.isEmpty)
        helpU('未找到频道，试试别的关键词。')
      else ...[
        _ru64SectionTitle(t64, guide ? '旅行频道 · ' + b.items[day] : '频道与当前节目'),
        _ru64Group(
          ctx,
          children: [
            for (final i in hits)
              actionU(
                guide
                    ? _channelData[(i + day * 2) % _channelData.length].$2
                    : ['旅行频道', '卫视', '体育', '纪录片'][i % 4] + ' ${i + 1}',
                guide ? Icons.schedule_rounded : Icons.live_tv_outlined,
                move: false,
                sub: guide
                    ? (i == 3 && day == 1
                          ? '直播中'
                          : day == 0 || day == 1 && i < 3
                          ? '可回看'
                          : '节目预告')
                    : _channelData[i].$2,
                leading: guide
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ru64TabularTxt(
                            '${(i + 10)}:00',
                            color: i == 3 && day == 1
                                ? ensureContrast64(
                                    t64.liveDot,
                                    t64.surface,
                                    minRatio: t64.highContrast ? 7.0 : 4.5,
                                  )
                                : i == 3
                                ? t64.accent
                                : t64.inkMuted,
                            bold: i == 3,
                            size: 13,
                          ),
                        ],
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: SizedBox(width: 52, height: 38, child: photo(i)),
                      ),
                onTap: () => fire(
                  guide
                      ? (day == 0 || day == 1 && i < 3
                            ? 'ui.iptv.catchup'
                            : 'site.iptv')
                      : 'ui.iptv.epg-wide',
                ),
              ),
          ],
        ),
      ],
    ];
    if (!side && !guide && b.wide)
      return taskPage(ctx, '网络电视', tools, results, fixed: true);
    final content = scroll([...tools, ...results]);
    return frame(
      ctx,
      guide ? '直播节目单' : '网络电视',
      (side || guide && !miss && b.wide) && b.width >= 680
          ? Row(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      film(),
                      Align(
                        alignment: Alignment.topLeft,
                        child: Padding(
                          padding: const EdgeInsets.all(15),
                          child: _ru64VideoGlass(
                            t64,
                            radius: 12,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6.5,
                                  height: 6.5,
                                  decoration: BoxDecoration(
                                    color: unit == 'catchup'
                                        ? t64.accent
                                        : t64.liveDot,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _ru64TabularTxt(
                                  unit == 'catchup'
                                      ? '回看中 · 13:00'
                                      : side
                                      ? '当前播放 · 旅行频道'
                                      : '节目预览 · 旅行频道',
                                  size: 12,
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
                ),
                _ru64VDivider(t64),
                SizedBox(width: math.min(410, b.width * .5), child: content),
              ],
            )
          : content,
      dock: false,
    );
  }

  Widget recordingTasks(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final status = switch (unit) {
      'recWait' => 5,
      'recFinish' => 2,
      'recFail' => 7,
      _ => 0,
    };
    final int filter = values['stateFilter'] ?? status;
    final warning = {'recLimit', 'recFail', 'polling'}.contains(unit);
    final list = b.items;
    final controls = [
      _ru64SectionTitle(t64, '任务状态'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (i, name) in list.indexed)
            individual(
              'choice:status:' + name,
              name,
              AstraIcons.rec,
              () => setU('stateFilter', i),
              ChoiceChip(
                label: Text(name),
                selected: filter == i,
                selectedColor: t64.accentSoft,
                backgroundColor: t64.surface,
                shape: _ru64ChipShape(t64, selected: filter == i),
                onSelected: (_) => setU('stateFilter', i),
              ),
              active: i == filter,
              words: true,
            ),
        ],
      ),
      if (advice.isNotEmpty) ...[
        const SizedBox(height: 10),
        _ru64Group(
          ctx,
          borderColor: warning
              ? t64.warning.withValues(alpha: t64.isDark ? 0.42 : 0.28)
              : t64.cardHairline,
          children: [
            actionU(
              warning ? '检查录制设置' : utilityTitle,
              warning ? Icons.warning_amber_rounded : Icons.info_outline,
              sub: advice,
              onTap: () => fire(
                unit == 'recFail'
                    ? 'ui.record.directory'
                    : 'route.RecordSettings',
              ),
            ),
            if (unit == 'recLimit')
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
                child: _ru64ProgressBar(
                  t64,
                  value: .96,
                  color: t64.warning,
                  height: 5,
                ),
              ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      _ru64Group(
        ctx,
        children: [
          actionU(
            '录制目录',
            Icons.folder_outlined,
            onTap: () => fire('ui.record.directory'),
          ),
        ],
      ),
    ];
    final cards = <Widget>[
      _ru64SectionTitle(t64, list[filter]),
      for (int i = 1; i < list.length; i++)
        if (i == filter || filter == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ru64Group(
              ctx,
              borderColor: i == 7
                  ? t64.danger.withValues(alpha: t64.isDark ? 0.42 : 0.30)
                  : i == 1
                  ? t64.liveDot.withValues(alpha: t64.isDark ? 0.40 : 0.28)
                  : t64.cardHairline,
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: SizedBox(width: 67, height: 48, child: photo(i - 1)),
                  ),
                  title: txt(_channelData[i - 1].$3, bold: true, color: t64.ink),
                  subtitle: _ru64TabularTxt(
                    list[i] +
                        (i == 1
                            ? ' · 04:16'
                            : i == 2
                            ? ' · 92%'
                            : i == 5
                            ? ' · 自动开始'
                            : i == 7
                            ? ' · 查看原因'
                            : ''),
                    color: i == 7
                        ? t64.danger
                        : i == 1
                        ? ensureContrast64(
                            t64.liveDot,
                            t64.surface,
                            minRatio: t64.highContrast ? 7.0 : 4.5,
                          )
                        : t64.inkMuted,
                    bold: i == 1 || i == 7,
                    size: 13,
                  ),
                  onTap: () => fire(
                    i == 7
                        ? 'ui.record.reason'
                        : i == 6
                        ? 'ui.record.player'
                        : 'ui.record.panel',
                  ),
                  trailing: IconButton(
                    tooltip: '任务菜单',
                    icon: Icon(Icons.more_horiz, color: t64.inkMuted),
                    onPressed: () => fire('ui.record.task'),
                  ),
                ),
                if (i == 2)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: _ru64ProgressBar(
                      t64,
                      value: .92,
                      color: t64.accent,
                      height: 4,
                    ),
                  ),
              ],
            ),
          ),
    ];
    return taskPage(ctx, '录制中心', controls, cards, fixed: true);
  }

  Widget mediaExample(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final kind = b.kind;
    final floating = kind == 'float' || kind == 'floating' || kind == 'mini',
        record = unit == 'badge';
    if (kind == 'remote' || kind == 'mirror') {
      final names = b.items;
      final icons = kind == 'mirror'
          ? [
              Icons.stop_rounded,
              Icons.photo_camera_outlined,
              AstraIcons.rec,
              Icons.save_outlined,
              Icons.fullscreen,
              Icons.link_off_rounded,
            ]
          : [
              Icons.skip_previous_rounded,
              AstraIcons.play,
              Icons.pause_rounded,
              Icons.skip_next_rounded,
              Icons.arrow_back_rounded,
              Icons.home_outlined,
              AstraIcons.refresh,
              Icons.fullscreen,
              Icons.volume_off_rounded,
            ];
      final buttons = [
        for (final (i, label) in names.indexed) remoteButton(label, icons[i]),
      ];
      return taskPage(
        ctx,
        utilityTitle,
        [
          miniScene(
            unit == 'web-remote' ? '网页遥控' : '客厅电视',
            values['sent'] ?? '已连接',
          ),
          helpU(advice),
          if (values['hint'] != null) feedbackLine(),
        ],
        [
          _ru64SectionTitle(t64, kind == 'mirror' ? '画面操作' : '播放控制'),
          LayoutBuilder(
            builder: (context, c) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final button in buttons)
                  SizedBox(width: (c.maxWidth - 16) / 3, child: button),
              ],
            ),
          ),
        ],
        fixed: true,
      );
    }
    if (kind == 'notification' ||
        kind == 'sharing' ||
        kind == 'lock' ||
        unit == 'media-notice') {
      final lock = kind == 'lock' || unit == 'media-notice';
      return Stack(
        fit: StackFit.expand,
        children: [
          if (lock)
            photo(0)
          else
            sampleBackground(kind == 'notification' ? 'Recorder' : 'Favorite'),
          ColoredBox(color: Colors.black.withValues(alpha: lock ? 0.52 : 0.30)),
          Align(
            alignment: lock ? Alignment.center : Alignment.topCenter,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _ru64Card(
                  t64,
                  radius: SurfaceScale64.panel,
                  elevated: true,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image(
                                image: img('brand.png'),
                                height: 22,
                                width: 22,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: txt(
                                'PureLive · 系统预览',
                                size: 12,
                                color: t64.inkMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        txt(utilityTitle, bold: true, color: t64.ink, lines: 2),
                        if (advice.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: txt(
                              advice,
                              lines: 3,
                              size: 13,
                              color: t64.inkMuted,
                            ),
                          ),
                        if (values['complete'] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _ru64StatusPill(
                              t64,
                              values['complete'],
                              color: t64.success,
                              icon: Icons.check_rounded,
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Wrap(
                              spacing: 8,
                              children: [
                                for (final name in b.items)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      shape: SurfaceScale64.squircle(10),
                                    ),
                                    onPressed: () {
                                      if (name == '暂停')
                                        update(() => paused = !paused);
                                      else if (name == '停止共享')
                                        finishTask('已停止演示');
                                      else if (name == '返回直播间')
                                        fire('route.LivePlay');
                                      else
                                        utilityRun(name);
                                    },
                                    child: Text(
                                      name == '暂停' && paused ? '播放' : name,
                                    ),
                                  ),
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
        ],
      );
    }
    if (kind == 'desktop') {
      final mac = unit == 'mac-title';
      return Column(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: t64.surface,
              border: Border(
                bottom: BorderSide(color: t64.hairline, width: 0.75),
              ),
            ),
            child: Row(
              children: [
                if (!mac)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: txt(utilityTitle, bold: true, color: t64.ink),
                    ),
                  ),
                for (final (i, name) in b.items.indexed)
                  IconButton(
                    tooltip: name,
                    onPressed: () => taskHint(name + ' · 窗口演示'),
                    icon: mac
                        ? Icon(
                            Icons.circle,
                            size: 13,
                            color: const [
                              Color(0xFFFF5F57),
                              Color(0xFFFEBC2E),
                              Color(0xFF28C840),
                            ][i],
                          )
                        : Icon(
                            [
                              Icons.push_pin_outlined,
                              Icons.remove,
                              Icons.crop_square_rounded,
                              Icons.close,
                            ][i],
                            size: 17,
                            color: t64.inkMuted,
                          ),
                  ),
                if (mac)
                  Expanded(
                    child: Center(
                      child: txt(utilityTitle, bold: true, color: t64.ink),
                    ),
                  ),
              ],
            ),
          ),
          if (values['hint'] != null)
            feedbackLine()
          else if (advice.isNotEmpty)
            helpU(advice),
          Expanded(child: sampleBackground('Favorite')),
        ],
      );
    }
    final local = unit == 'player';
    final double seek = values['seek'] ?? .25833;
    final labels = unit == 'mini-chat'
        ? ['恢复', '弹幕', '关闭']
        : b.items.isEmpty
        ? ['恢复', '暂停', '静音', '关闭']
        : b.items;
    final playlist = local ? _savedSelection : null;
    final int clip = values['clip'] ?? _initialClip(playlist);
    final current = playlist?[clip];
    final length = current == null ? 1920 : recordingSeconds(current.source);
    String filename(int i) =>
        playlist == null ? '旅行记录_0${i + 1}.mp4' : playlist[i].title + '.mp4';
    final media = Stack(
      fit: StackFit.expand,
      children: [
        if (unit == 'mini-chat')
          photo(0)
        else if (current != null)
          Image(
            image: img(_channelData[current.source].$1 + '.jpg'),
            fit: BoxFit.cover,
          )
        else
          film(),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.34, 0.65, 1.0],
                colors: [
                  Color(0x99080B12),
                  Color(0x00080B12),
                  Color(0x18080B12),
                  Color(0xCC080B12),
                ],
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: _ru64VideoGlass(
              t64,
              radius: 10,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (record)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Container(
                        width: 7.5,
                        height: 7.5,
                        decoration: BoxDecoration(
                          color: t64.liveDot,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  Flexible(
                    key: playlist == null
                        ? null
                        : const ValueKey('record-clip-title'),
                    child: _ru64TabularTxt(
                      record
                          ? advice
                          : local
                          ? filename(clip)
                          : utilityTitle,
                      size: 13,
                      color: Colors.white,
                      bold: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (unit == 'mini-chat' && dan)
          Center(
            child: _ru64VideoGlass(
              t64,
              radius: 11,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: txt('山野来信   今天的云好漂亮', size: 13, color: Colors.white),
            ),
          ),
        if (values['hint'] != null)
          Center(
            child: _ru64VideoGlass(
              t64,
              radius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: txt(
                values['hint'],
                size: 12.5,
                bold: true,
                color: Colors.white,
              ),
            ),
          ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (local)
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: seek,
                        activeColor: const Color(0xFF9AC5FF),
                        inactiveColor: Colors.white30,
                        onChanged: (v) => setU('seek', v),
                      ),
                    ),
                    _ru64TabularTxt(
                      _stamp64((length * seek).round()) +
                          ' / ' +
                          _stamp64(length),
                      color: Colors.white,
                      size: 12,
                      bold: true,
                    ),
                    const SizedBox(width: 14),
                  ],
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [for (final name in labels) mediaControl(name)],
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (floating) {
      final width = math.min(
        394.0,
        math.min(
          b.width - 16,
          math.max(248.0, math.min(b.width * .62, (b.height - 120) * 16 / 9)),
        ),
      );
      final Offset pos =
          values['offset'] ??
          Offset(
            b.width - width - (unit == 'floating' ? 8 : 16),
            b.height - width * 9 / 16 - 83,
          );
      return Stack(
        fit: StackFit.expand,
        children: [
          sampleBackground('Favorite'),
          Positioned(
            left: pos.dx,
            top: pos.dy,
            width: width,
            height: width * 9 / 16,
            child: GestureDetector(
              onPanEnd: (d) {
                final Offset end = values['offset'] ?? pos;
                setU(
                  'offset',
                  Offset(
                    end.dx + width / 2 < b.width / 2
                        ? 8.0
                        : b.width - width - 8,
                    end.dy,
                  ),
                );
              },
              onPanUpdate: (d) => setU(
                'offset',
                Offset(
                  (pos.dx + d.delta.dx).clamp(8.0, b.width - width - 8),
                  (pos.dy + d.delta.dy).clamp(
                    8.0,
                    b.height - width * 9 / 16 - (b.wide ? 12 : 80),
                  ),
                ),
              ),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: SurfaceScale64.squircle(SurfaceScale64.card),
                  shadows: const [
                    BoxShadow(
                      color: Color(0x66060911),
                      blurRadius: 20,
                      spreadRadius: -2,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.black,
                  clipBehavior: Clip.antiAlias,
                  shape: SurfaceScale64.squircle(
                    SurfaceScale64.card,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.9,
                    ),
                  ),
                  child: media,
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (values['full'] == true || b.height < 420) return media;
    Widget clipRow(int i) => actionU(
      filename(i),
      Icons.movie_outlined,
      sub: i == clip ? (paused ? '已暂停' : '正在播放') : '本地录像',
      move: false,
      onTap: () => setClip(i),
    );
    return frame(
      ctx,
      local ? '本地录像' : '直播间',
      Column(
        children: [
          Expanded(flex: b.wide ? 3 : 1, child: media),
          _ru64Divider(t64),
          Expanded(
            child: scroll([
              _ru64SectionTitle(t64, local ? '录像片段' : '播放状态'),
              if (playlist != null && values['clip'] != null)
                // Lay out this small sample queue together so that wrapping
                // from the first clip to the last can also locate a distant row.
                _ru64Card(
                  t64,
                  radius: SurfaceScale64.card,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (int i = 0; i < playlist.length; i++) ...[
                        if (i > 0)
                          _ru64Divider(t64, indent: 16, endIndent: 16),
                        if (i == clip)
                          _SelectedRecording64(
                            key: ValueKey(playlist[i].id),
                            child: clipRow(i),
                          )
                        else
                          clipRow(i),
                      ],
                    ],
                  ),
                )
              else if (local)
                _ru64Group(
                  ctx,
                  children: [
                    for (int i = 0; i < (playlist?.length ?? 3); i++) clipRow(i),
                  ],
                )
              else
                _ru64Group(
                  ctx,
                  children: [
                    actionU(
                      record ? '录制中 · 04:16' : '窗口已恢复',
                      record ? AstraIcons.rec : AstraIcons.play,
                      sub: advice,
                      onTap: () =>
                          fire(record ? 'ui.record.panel' : 'route.LivePlay'),
                    ),
                  ],
                ),
            ]),
          ),
        ],
      ),
      dock: false,
    );
  }

  Widget remoteButton(String label, IconData icon) {
    final t64 = _ru64Tokens();
    final active = values['sent'] == label;
    void run() => setU('sent', label);
    return individual(
      'button:transport' + label,
      label,
      icon,
      run,
      _ru64Card(
        t64,
        radius: 14,
        color: active ? t64.accentSoft : t64.surface,
        borderColor: active
            ? t64.accent.withValues(alpha: t64.isDark ? 0.50 : 0.36)
            : t64.cardHairline,
        child: InkWell(
          onTap: run,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: active ? t64.accent : t64.ink, size: 22),
                const SizedBox(height: 6),
                txt(
                  label,
                  size: 12.5,
                  bold: active,
                  color: active ? t64.onAccentSoft : t64.inkMuted,
                  lines: 2,
                ),
              ],
            ),
          ),
        ),
      ),
      active: active,
    );
  }

  List<_RecordingClip64>? get _savedSelection {
    if (b.id != 'ui.record.player') return null;
    final files = recordingClips;
    return files.any((clip) => clip.id == widget.recordingSelection)
        ? files
        : null;
  }

  int _initialClip(List<_RecordingClip64>? list) =>
      list?.indexWhere((item) => item.id == widget.recordingSelection) ?? 1;

  void setClip(int i) => update(() {
    values['clip'] = i;
    values['seek'] = 0.0;
    paused = false;
  });
  Widget mediaControl(String label) {
    final play = label == '暂停' || label == '继续播放';
    final (glyph, route) = switch (label) {
      '上一段' => (Icons.skip_previous_rounded, ''),
      '下一段' => (Icons.skip_next_rounded, ''),
      '1×' => (Icons.speed_rounded, 'ui.record.speed'),
      '全屏' => (Icons.fullscreen_rounded, ''),
      '关闭' => (Icons.close, 'back'),
      '恢复' || '返回' => (Icons.open_in_full_rounded, 'route.LivePlay'),
      '画中画' => (Icons.picture_in_picture_alt_rounded, 'ui.system.pip'),
      '收起' => (Icons.keyboard_arrow_down, 'back'),
      '静音' => (
        values['muted'] == true
            ? Icons.volume_up_rounded
            : Icons.volume_off_rounded,
        '',
      ),
      '弹幕' => (AstraIcons.dan, ''),
      '画质' => (Icons.hd_outlined, 'ui.room.quality-menu'),
      '播放设置' => (AstraIcons.prefs, 'category.playback'),
      _ => (
        paused || unit == 'desktopHide' && values['tapped'] != true
            ? AstraIcons.play
            : Icons.pause_rounded,
        '',
      ),
    };
    void run() {
      if (route.isNotEmpty) {
        fire(route);
        return;
      }
      if (label == '上一段' || label == '下一段') {
        final playlist = _savedSelection;
        final i = values['clip'] as int? ?? _initialClip(playlist);
        setClip((i + (label == '下一段' ? 1 : -1)) % (playlist?.length ?? 3));
        return;
      }
      if (play) {
        update(() {
          paused = unit == 'desktopHide' && values['tapped'] != true
              ? false
              : !paused;
          values['tapped'] = true;
        });
        return;
      }
      if (label == '弹幕') {
        update(() => dan = !dan);
        return;
      }
      if (label == '静音') {
        setU('muted', values['muted'] != true);
        return;
      }
      if (label == '全屏') {
        setU('full', values['full'] != true);
        return;
      }
      setU('hint', label + ' · 演示');
    }

    return individual(
      'button:transport' + label,
      label,
      glyph,
      run,
      IconButton(
        tooltip: label,
        icon: Icon(glyph, color: Colors.white),
        onPressed: run,
      ),
    );
  }
}

// Keep these offline controls scoped to the board. They never read the
// clipboard, change audio on the host, or connect to a receiver.
extension _PlaybackRemotePreview64 on _Frame {
  bool get _shortRemote =>
      b.width >= 684 && b.height < 460 && widget.fontScale * b.scale <= 1.2;
  Widget _remoteWorkspace(
    BuildContext ctx,
    List<Widget> primary,
    List<Widget> secondary,
  ) {
    final split =
        _shortRemote || b.width >= 790 && widget.fontScale * b.scale <= 1.35;
    Widget group(int z, List<Widget> children) => zoneHost(
      z,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    Widget pane(List<Widget> parts, {bool main = false}) =>
        SingleChildScrollView(
          primary: false,
          controller: main ? subpageScroll : null,
          padding: EdgeInsets.fromLTRB(
            inset,
            _shortRemote ? 4 : 8,
            inset,
            _shortRemote ? 6 : 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: parts,
          ),
        );
    final first = group(1, primary), second = group(2, secondary);
    return frame(
      ctx,
      utilityTitle,
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: split ? 1016 : 520),
          child: split
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: math.min(b.width * .43, 424),
                      child: pane([first]),
                    ),
                    Expanded(child: pane([second], main: true)),
                  ],
                )
              : pane([first, second], main: true),
        ),
      ),
      hasToolRegion: true,
    );
  }

  Widget _receivePage(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final enabled = values['开启接收-'] == true;
    final paired = enabled && values['samplePaired'] == true;
    const examples = ['82 64 10', '13 57 90', '48 20 62'];
    final int cycle = values['sampleCode'] ?? 0;
    void endPairing() {
      values.remove('samplePaired');
      values.remove('copyPreview');
      values['sampleCode'] = (cycle + 1) % examples.length;
    }

    final copied = values['copyPreview'] == true;
    final showHelp = values['pairHelp'] == true;
    void revoke() {
      if (!enabled || !paired) return;
      previewAction(ctx, '撤销此设备的配对？', '客厅电视将失去操作权限。下次连接需要重新配对。', '确认撤销', () {
        endPairing();
      }, destructive: true);
    }

    void toggle() {
      if (!enabled) {
        setU('开启接收-', true);
        return;
      }
      previewAction(ctx, '停止接收遥控？', '将断开所有设备并清除配对。再次开启后需用新的配对码连接。', '停止接收', () {
        values['开启接收-'] = false;
        endPairing();
        values.remove('pairHelp');
      }, destructive: true);
    }

    void explain() => setU('pairHelp', !showHelp);
    final copy = actionU(
      '复制配对码',
      Icons.copy_rounded,
      disabled: !enabled,
      onTap: () {
        if (enabled) setU('copyPreview', true);
      },
      trailing: copied
          ? Icon(Icons.check_rounded, size: 18, color: t64.success)
          : const SizedBox.shrink(),
    );
    final help = individual(
      'button:pairHelp',
      '如何配对',
      Icons.help_outline_rounded,
      explain,
      actionU(
        '如何配对',
        Icons.help_outline_rounded,
        move: false,
        onTap: explain,
        trailing: Icon(
          showHelp ? Icons.expand_less_rounded : Icons.expand_more_rounded,
          size: 20,
          color: t64.inkMuted,
        ),
      ),
    );
    return _remoteWorkspace(
      ctx,
      [
        _ru64Group(
          ctx,
          borderColor: enabled
              ? t64.success.withValues(alpha: t64.isDark ? 0.42 : 0.30)
              : t64.cardHairline,
          children: [
            ListTile(
              leading: _ru64IconWell(
                t64,
                enabled ? Icons.wifi_tethering_rounded : Icons.devices_rounded,
                color: enabled ? t64.success : t64.inkMuted,
                size: 40,
                iconSize: 21,
                radius: 12,
              ),
              title: txt(
                enabled ? '正在接收遥控' : '尚未开启接收',
                bold: true,
                size: 16,
                color: t64.ink,
                lines: 2,
              ),
              subtitle: Text(advice, style: TextStyle(color: t64.inkMuted)),
            ),
            ListTile(
              key: const ValueKey('receiver-power'),
              title: Text(
                '开启接收',
                style: TextStyle(color: t64.ink, fontWeight: FontWeight.w500),
              ),
              onTap: toggle,
              trailing: Switch(value: enabled, onChanged: (_) => toggle()),
            ),
          ],
        ),
        if (!separated('button:pairHelp') || showHelp) ...[
          const SizedBox(height: 12),
          _ru64Group(
            ctx,
            children: [
              if (!separated('button:pairHelp')) help,
              if (showHelp)
                Padding(
                  padding: const EdgeInsets.all(15),
                  child: Text(
                    '在另一台设备打开播放遥控，选择同一网络中的本机，再核对两端显示的六位数字。',
                    key: const ValueKey('receiver-steps'),
                    style: TextStyle(
                      height: 1.55,
                      fontSize: 13.5,
                      color: t64.inkMuted,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
      [
        _ru64SectionTitle(t64, '设备配对'),
        _ru64Group(
          ctx,
          children: [
            if (enabled)
              ListTile(
                leading: _ru64IconWell(
                  t64,
                  Icons.dialpad_rounded,
                  color: t64.accent,
                  size: 38,
                  iconSize: 20,
                  radius: 11,
                ),
                title: Text(
                  examples[cycle],
                  style: TextStyle(
                    color: t64.accent,
                    fontSize: 26,
                    letterSpacing: 2.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: _Ru64Optical._ru64Tabular,
                  ),
                ),
                subtitle: Semantics(
                  liveRegion: true,
                  child: Text(
                    copied ? '已演示复制，未写入系统剪贴板' : '仅用于 Studio 演示',
                    style: TextStyle(
                      color: copied ? t64.success : t64.inkMuted,
                    ),
                  ),
                ),
              )
            else
              ListTile(
                leading: _ru64IconWell(
                  t64,
                  Icons.lock_outline_rounded,
                  color: t64.inkMuted,
                  size: 38,
                  iconSize: 20,
                  radius: 11,
                ),
                title: Text('配对码已隐藏', style: TextStyle(color: t64.ink)),
                subtitle: Text(
                  '开启接收后显示六位数字',
                  style: TextStyle(color: t64.inkMuted),
                ),
              ),
            if (!enabled || !separated('task:复制配对码')) copy,
          ],
        ),
        _ru64SectionTitle(t64, paired ? '已配对设备 · 1' : '已配对设备 · 0'),
        _ru64Group(
          ctx,
          children: [
            if (paired) ...[
              ListTile(
                leading: _ru64IconWell(
                  t64,
                  Icons.tv_rounded,
                  color: t64.success,
                  size: 36,
                  iconSize: 19,
                  radius: 10,
                ),
                title: Text(
                  '客厅电视',
                  style: TextStyle(color: t64.ink, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '已配对 · 示例设备',
                  style: TextStyle(color: t64.inkMuted),
                ),
              ),
              actionU(
                '撤销配对',
                Icons.link_off_rounded,
                red: true,
                disabled: !enabled,
                onTap: revoke,
              ),
            ] else
              ListTile(
                leading: Icon(Icons.devices_rounded, color: t64.inkMuted),
                title: Text('暂无已配对设备', style: TextStyle(color: t64.inkMuted)),
              ),
            if (enabled && !paired)
              actionU(
                '模拟设备配对',
                Icons.add_link_rounded,
                sub: '客厅电视 · 仅在本页演示',
                move: false,
                onTap: () => setU('samplePaired', true),
              ),
          ],
        ),
      ],
    );
  }

  Widget _padPage(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final int channel =
        values['channel'] ?? widget.visit?.tasks['channel'] ?? 0;
    final bool playing =
        values['playing'] ?? widget.visit?.tasks['playing'] ?? true;
    final story = _stories[channel % _stories.length];
    final int volume = values['remoteVolume'] ?? 45;
    final bool muted = values['静音'] == true;
    final String? last = values['sent'];
    final short = _shortRemote;
    Widget heading(String title) =>
        _ru64SectionTitle(t64, title, compact: short);
    void send(String label) => update(() {
      values['sent'] = label;
      switch (label) {
        case '上一台':
        case '下一台':
          values['channel'] =
              (channel + (label == '上一台' ? -1 : 1)) % _stories.length;
          values['playing'] = true;
        case '暂停':
        case '播放':
          values['playing'] = label == '播放';
        case '弹幕':
        case '全屏':
        case '静音':
          values[label] = values[label] != true;
      }
      widget.visit?.tasks['channel'] = values['channel'] ?? channel;
      widget.visit?.tasks['playing'] = values['playing'] ?? playing;
    });
    Widget arrow(String label, IconData icon) {
      final confirm = label == '确认';
      final selected = last == label;
      final fg = confirm
          ? t64.onAccent
          : selected
          ? t64.onAccentSoft
          : t64.ink;
      final bg = confirm
          ? t64.accent
          : selected
          ? t64.accentSoft
          : t64.surface;
      final border = confirm
          ? t64.accent
          : selected
          ? t64.accent.withValues(alpha: t64.isDark ? 0.50 : 0.38)
          : t64.cardHairline;
      return SizedBox(
        width: 62,
        height: short ? 46 : 53,
        child: individual(
          'button:direction' + label,
          label,
          icon,
          () => send(label),
          Material(
            color: bg,
            surfaceTintColor: Colors.transparent,
            shape: SurfaceScale64.squircle(
              15,
              side: BorderSide(color: border, width: t64.borderWidth),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('pad-' + label),
              onTap: () => send(label),
              child: Tooltip(
                message: label,
                child: Center(
                  child: confirm
                      ? Text(
                          'OK',
                          style: TextStyle(
                            color: fg,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            letterSpacing: 0.5,
                          ),
                        )
                      : Icon(icon, color: fg, size: 28),
                ),
              ),
            ),
          ),
          active: selected,
        ),
      );
    }

    Widget media(String label, IconData glyph) {
      final active = switch (label) {
        '播放' => playing,
        '暂停' => !playing,
        '静音' || '全屏' || '弹幕' => values[label] == true,
        _ => last == label,
      };
      if (active && label == '弹幕') glyph = AstraIcons.danActive;
      if (active && label == '全屏') glyph = AstraIcons.fullActive;
      final tone = active ? t64.onAccent : t64.accent;
      return individual(
        'button:transport' + label,
        label,
        glyph,
        () => send(label),
        Material(
          color: active ? t64.accent : t64.surfaceSecondary,
          surfaceTintColor: Colors.transparent,
          shape: SurfaceScale64.squircle(
            13,
            side: BorderSide(
              color: active ? t64.accent : t64.cardHairline,
              width: t64.borderWidth,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('pad-' + label),
            onTap: () => send(label),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: short ? 4 : 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(glyph, color: tone, size: 22),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(
                      color: active ? t64.onAccent : t64.ink,
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        active: active,
      );
    }

    Widget commands(List<(String, IconData)> actions) {
      final visible = <Widget>[];
      for (final a in actions) {
        final item = media(a.$1, a.$2);
        if (!separated('button:transport' + a.$1)) visible.add(item);
      }
      if (visible.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, item) in visible.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: item),
            ],
          ],
        ),
      );
    }

    return _remoteWorkspace(
      ctx,
      [
        _ru64Group(
          ctx,
          compact: short,
          children: [
            ListTile(
              dense: short ? true : null,
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: short ? 54 : 64,
                  height: short ? 37 : 45,
                  child: photo(channel),
                ),
              ),
              title: txt(
                story.$2,
                size: 15,
                bold: true,
                color: t64.ink,
                lines: 2,
              ),
              subtitle: txt(
                story.$3 + (playing ? ' · 正在播放' : ' · 已暂停'),
                size: 12.5,
                lines: 2,
                color: playing ? t64.accent : t64.inkMuted,
              ),
            ),
          ],
        ),
        heading('方向控制'),
        _ru64Group(
          ctx,
          compact: short,
          children: [
            Padding(
              padding: EdgeInsets.all(short ? 8 : 12),
              child: Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: t64.surfaceSecondary,
                    shape: SurfaceScale64.squircle(
                      20,
                      side: BorderSide(
                        color: t64.cardHairline,
                        width: t64.borderWidth,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(short ? 8 : 11),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        arrow('向上', Icons.keyboard_arrow_up_rounded),
                        const SizedBox(height: 7),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            arrow('向左', Icons.keyboard_arrow_left_rounded),
                            const SizedBox(width: 7),
                            arrow('确认', Icons.check_rounded),
                            const SizedBox(width: 7),
                            arrow('向右', Icons.keyboard_arrow_right_rounded),
                          ],
                        ),
                        const SizedBox(height: 7),
                        arrow('向下', Icons.keyboard_arrow_down_rounded),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: short ? 6 : 10,
                ),
                child: _ru64TabularTxt(
                  last == null ? '已连接 · 本地演示' : '最近操作 · ' + last,
                  size: 12.5,
                  color: t64.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ],
      [
        heading('播放控制'),
        _ru64Group(
          ctx,
          compact: short,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(12, short ? 8 : 12, 12, 4),
              child: Column(
                children: [
                  commands(const [
                    ('返回', Icons.arrow_back_rounded),
                    ('首页', Icons.home_outlined),
                    ('刷新', AstraIcons.refresh),
                  ]),
                  commands(const [
                    ('上一台', AstraIcons.previous),
                    ('播放', AstraIcons.play),
                    ('暂停', Icons.pause_rounded),
                    ('下一台', AstraIcons.next),
                  ]),
                  commands(const [
                    ('全屏', AstraIcons.full),
                    ('弹幕', AstraIcons.dan),
                    ('静音', Icons.volume_off_rounded),
                  ]),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    muted || volume == 0
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_outlined,
                    color: muted ? t64.danger : t64.accent,
                    size: 21,
                  ),
                  Expanded(
                    child: Slider(
                      key: const ValueKey('pad-volume'),
                      value: muted ? 0 : volume.toDouble(),
                      max: 100,
                      divisions: 100,
                      semanticFormatterCallback: (v) => '音量 ${v.round()}%',
                      onChanged: (v) => update(() {
                        values['remoteVolume'] = v.round();
                        values['静音'] = false;
                        values['sent'] = '音量 ${v.round()}%';
                      }),
                    ),
                  ),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: muted
                          ? Color.alphaBlend(
                              t64.danger.withValues(
                                alpha: t64.isDark ? 0.16 : 0.10,
                              ),
                              t64.surface,
                            )
                          : t64.surfaceSecondary,
                      shape: SurfaceScale64.squircle(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      child: _ru64TabularTxt(
                        muted ? '已静音' : '$volume%',
                        bold: true,
                        size: 12.5,
                        color: muted ? t64.danger : t64.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
