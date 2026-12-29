part of 'framework.dart';

const _recordingCentres = {'route.RecordPage', 'route.Recorder'};

// Task identity remains stable over multiple recordings. Every saved take has
// a separate playlist identity, including earlier takes of the same channel.
class _RecordingClip64 {
  const _RecordingClip64(this.id, this.source, this.take);

  final int id, source, take;
  String get title {
    final name = _channelData[source].$2;
    return take == 1 ? name : '$name ($take)';
  }
}

const _savedFilter64 = 4;

const _workspaces = {
  'Backup',
  'RemoteSync',
  'ScreenMirror',
  'PlaybackRemote',
  'WebDavPage',
  'RecordPage',
  'Iptv',
  'Logs',
  'Recorder',
};

extension _Workspaces on _Frame {
  Widget workspace(BuildContext context) => switch (b.id) {
    'route.Logs' => diagnostics(context),
    'route.Iptv' => channelSources(context),
    'route.Recorder' || 'route.RecordPage' => captureShelf(context),
    _ => deviceWorkspace(context, b.id.substring(6)),
  };

  bool get isRecordingShelf => _recordingCentres.contains(b.id);

  List<int> get savedRecordingIds => const [3, 9];
  int recordingSeconds(int id) => (16 + id) * 60 + 28;

  List<_RecordingClip64> get recordingClips {
    final state = widget.visit?.recordingOrigin?.tasks ?? values;
    final takes = state['recordTakes'] as List<int>? ?? const <int>[];
    final counts = {for (final task in savedRecordingIds) task: 1};
    final added = <_RecordingClip64>[];
    for (final (index, task) in takes.indexed) {
      final number = (counts[task] ?? 0) + 1;
      counts[task] = number;
      added.add(_RecordingClip64(_channelData.length + index, task, number));
    }
    return [
      ...added.reversed,
      for (final i in savedRecordingIds) _RecordingClip64(i, i, 1),
    ];
  }

  // The first demo job is already recording unless it was explicitly stopped.
  bool _startedRecording(Map state, int i) =>
      (state['started:$i'] as bool?) ?? i == 0;

  bool get canFinishRecording {
    final origin = widget.visit?.recordingOrigin;
    final i = selectedRecording;
    return b.id == 'ui.record.task' &&
        origin != null &&
        origin.shelf != null &&
        i != null &&
        _startedRecording(origin.tasks, i);
  }

  Future<void> finishRecording(BuildContext context) async {
    if (!canFinishRecording) return;
    final origin = widget.visit!.recordingOrigin!;
    final state = origin.tasks;
    final i = selectedRecording!;
    final host = _channelData[i].$3;
    var done = false;
    await previewAction(
      context,
      '停止并保存？',
      '结束「$host」的录制，另存为新文件。已有录像会保留。',
      '确认保存',
      () {
        if (!_startedRecording(state, i)) return;
        state['recordTakes'] = <int>[
          ...?(state['recordTakes'] as List<int>?),
          i,
        ];
        state['started:$i'] = false;
        state['pause:$i'] = false;
        state['captureFilter'] = _savedFilter64;
        origin.recordTab = 'active';
        origin.shelfOffset = 0;
        done = true;
      },
    );
    if (done && mounted) fire('back');
  }

  Widget captureShelf(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final files = currentId == 'files';
    final compact = pref('recordDensity') == 1;
    // Fit both selectors and their management links alongside two visible
    // tasks on a short landscape phone. Keep full touch targets and order.
    final shortControls = b.width >= 780 && b.height < 470;
    // 360-high landscape windows have 181 dp below the polling control.
    // Keep two complete task rows visible without reducing the hit targets.
    final low = shortControls && b.height < 380;
    final rowGap = compact
        ? 6.0
        : low
        ? 8.0
        : 10.0;
    final rowInset = compact || low ? 6.0 : 10.0;
    final coverHeight = compact
        ? 58.0
        : low
        ? 72.0
        : 78.0;
    final mirror = pref('recordButton') == 1;
    final showCover = pref('recordCover') == 0;
    final available = ordered.where((k) => !separated('tab:' + k)).toList();
    // Keep the four existing layout IDs, including 3 for failed tasks.
    // A completed task is a job with an output, not an entry in a second
    // independent selection. Both views reference the same output IDs.
    const all = 0,
        active = 1,
        waiting = 2,
        failed = 3,
        saved = _savedFilter64,
        idle = 5;
    const labels = ['全部', '录制', '等待', '异常', '已保存', '闲置'];
    const order = [all, active, waiting, saved, idle, failed];
    final demo = <int, int>{
      0: active,
      for (final i in [1, 4, 7, 10]) i: waiting,
      for (final i in [2, 5, 8, 11]) i: failed,
      for (final i in savedRecordingIds) i: saved,
      6: idle,
    };
    final taskCount = b.stage == 'empty' ? 0 : demo.length;
    final int selected = values['captureFilter'] ?? all;
    String filterId(int i) => 'choice:全部:$i';
    bool paused(int i) => values['pause:$i'] == true;
    final outputs = taskCount == 0
        ? const <_RecordingClip64>[]
        : recordingClips;
    final byId = <int, _RecordingClip64>{};
    final latest = <int, _RecordingClip64>{};
    for (final file in outputs) {
      byId[file.id] = file;
      latest.putIfAbsent(file.source, () => file);
    }
    bool started(int i) => _startedRecording(values, i);
    int state(int i) => started(i)
        ? (paused(i) ? idle : active)
        : latest.containsKey(i)
        ? saved
        : demo[i]!;
    final counts = List.filled(labels.length, 0);
    final byState = List.generate(labels.length, (_) => <int>[]);
    for (int i = 0; i < taskCount; i++) {
      final current = state(i);
      counts[all]++;
      counts[current]++;
      byState[current].add(i);
    }
    // Paused tasks surface first within idle so the action remains reachable.
    final quiet = byState[idle];
    // Starting a new recording must not remove the previous file.
    final ids = files
        ? byId.keys.toList(growable: false)
        : [
            for (final stateId in [active, waiting, failed, saved, idle])
              if (selected == all || selected == stateId)
                if (stateId == saved)
                  ...latest.keys.where((i) => !started(i))
                else if (stateId == idle) ...[
                  ...quiet.where(paused),
                  ...quiet.where((i) => !paused(i)),
                ] else
                  ...byState[stateId],
          ];
    void select(int id) {
      // Filtered lists can be shorter than the original scene. A later
      // change in count must never make the demo anchor steal the scroll.
      recordingPreviewAligned = true;
      update(() => values['captureFilter'] = id);
      if (subpageScroll.hasClients) subpageScroll.jumpTo(0);
    }

    final settings = [
      setting(
        '录制设置',
        icon: AstraIcons.prefs,
        hint: shortControls ? null : '画质、容量与开播检测',
        to: 'route.RecordSettings',
      ),
      setting(
        '存储位置',
        icon: Icons.folder_open_rounded,
        hint: shortControls ? null : '录制目录 · 示例剩余 128 GB',
        to: 'ui.record.directory',
      ),
    ];
    final management = [
      if (!separated('setting:route.RecordSettings')) settings.first,
      if (!separated('setting:ui.record.directory')) settings.last,
    ];
    final visible = <int>[];
    if (!files && taskCount > 0) {
      const icons = [
        Icons.grid_view_rounded,
        AstraIcons.rec,
        AstraIcons.recent,
        Icons.error_outline_rounded,
        Icons.task_alt_rounded,
        Icons.pause_circle_outline_rounded,
      ];
      for (final id in order) {
        addBit(
          filterId(id),
          '${labels[id]} ${counts[id]}',
          icons[id],
          () => select(id),
          active: selected == id,
          words: true,
        );
        if (!separated(filterId(id))) visible.add(id);
      }
    }
    Widget filterBar() => LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
        final width = (box.maxWidth - 8) / visible.length;
        final stacked = width < 57 * scale;
        final allowScroll = width < math.max(44.0, 39.0 * scale + 4);
        Widget choice(int id) {
          final chosen = selected == id;
          final badgeColor = switch (id) {
            active when counts[id] > 0 => t64.liveDot,
            failed when counts[id] > 0 => t64.danger,
            saved when counts[id] > 0 => t64.success,
            _ => t64.accent,
          };
          final col = chosen ? t64.ink : t64.inkMuted;
          final numCol = chosen
              ? ensureContrast64(
                  badgeColor,
                  t64.surface,
                  minRatio: t64.highContrast ? 7.0 : 4.6,
                )
              : (id == active || id == failed) && counts[id] > 0
              ? ensureContrast64(
                  badgeColor,
                  t64.surfaceSecondary,
                  minRatio: t64.highContrast ? 7.0 : 4.5,
                )
              : t64.inkSubtle;
          final value = counts[id];
          final content = [
            txt(labels[id], size: 12.5, color: col, bold: chosen),
            if (!stacked) const SizedBox(width: 4),
            _ru64TabularTxt(
              '$value',
              size: 11.5,
              color: numCol,
              bold: chosen || (id == active || id == failed) && counts[id] > 0,
            ),
          ];
          return inlineBit(
            filterId(id),
            Semantics(
              selected: chosen,
              button: true,
              label: '${labels[id]}，$value 项',
              excludeSemantics: true,
              onTap: () => select(id),
              child: Material(
                color: chosen ? t64.surface : Colors.transparent,
                surfaceTintColor: Colors.transparent,
                shape: SurfaceScale64.squircle(
                  10,
                  side: chosen
                      ? BorderSide(
                          color: t64.cardHairline,
                          width: t64.borderWidth,
                        )
                      : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('record-filter-$id'),
                  onTap: () => select(id),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Center(
                      child: stacked
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: content,
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: content,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return DecoratedBox(
          decoration: ShapeDecoration(
            color: t64.surfaceSecondary,
            shape: SurfaceScale64.squircle(
              14,
              side: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: allowScroll
                ? SingleChildScrollView(
                    primary: false,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final id in visible)
                          SizedBox(
                            width: math.max(46.0, 39.0 * scale + 8),
                            child: choice(id),
                          ),
                      ],
                    ),
                  )
                : Row(
                    children: [
                      for (final id in visible) Expanded(child: choice(id)),
                    ],
                  ),
          ),
        );
      },
    );
    final actions = <Widget>[
      if (available.isNotEmpty)
        RoomSegments(
          [for (final k in available) sections[k]!],
          available.indexOf(currentId),
          (i) => switchSection(available[i]),
          decorate: (i, child) => inlineBit('tab:' + available[i], child),
        ),
      if (management.isNotEmpty) ...[
        if (available.isNotEmpty && shortControls) const SizedBox(height: 6),
        if (!shortControls) _ru64SectionTitle(t64, '录制管理'),
        _ru64Group(ctx, compact: shortControls, children: management),
      ],
      if (visible.isNotEmpty) ...[
        shortControls
            ? const SizedBox(height: 6)
            : _ru64SectionTitle(t64, '任务状态'),
        filterBar(),
      ],
    ];
    final detection = values['recordPolling'] == true;
    void togglePolling() => update(() => values['recordPolling'] = !detection);
    Widget listTitle() {
      if (files || counts[waiting] == 0) {
        return _ru64SectionTitle(
          t64,
          files ? '本地录像' : '录制任务',
          compact: shortControls,
        );
      }
      final title = detection ? '开播检测已开启' : '开播检测已关闭';
      final icon = detection
          ? Icons.notifications_active_outlined
          : Icons.notifications_off_outlined;
      return _ru64SectionTitle(
        t64,
        '录制任务',
        compact: shortControls,
        trailing: individual(
          'command:polling',
          title,
          icon,
          togglePolling,
          TextButton.icon(
            key: const ValueKey('record-polling'),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: detection ? t64.accentSoft : Colors.transparent,
              foregroundColor: detection ? t64.onAccentSoft : t64.inkMuted,
              shape: SurfaceScale64.squircle(10),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: togglePolling,
            icon: Icon(icon, size: 17),
            label: Text(title, style: const TextStyle(fontSize: 12)),
          ),
          active: detection,
          words: true,
        ),
      );
    }

    Widget task(int rowId) {
      final clip = files ? byId[rowId] : latest[rowId];
      final i = clip?.source ?? rowId;
      final (image, title, host, _, _) = _channelData[i];
      final bucket = files ? saved : state(i), holding = !files && paused(i);
      final error = bucket == failed;
      final running = bucket == active;
      final ready = bucket == saved;
      final resumable = bucket == idle;
      final status = switch (bucket) {
        active => '录制中',
        waiting => '等待开播',
        saved => files ? host : '已保存',
        idle => holding ? '已暂停' : '闲置',
        _ => '连接中断',
      };
      final statusTone = switch (bucket) {
        active => t64.liveDot,
        failed => t64.danger,
        waiting => t64.warning,
        saved => t64.success,
        _ => t64.inkMuted,
      };
      final seconds = recordingSeconds(i);
      final elapsed = Duration(seconds: seconds)
          .toString()
          .split('.')
          .first
          .padLeft(8, '0');
      final size = '${248 + i * 38} MB';
      final detail = running || ready || holding
          ? '$elapsed · $size'
          : error
          ? '查看原因'
          : resumable
          ? '可以开始录制'
          : detection
          ? '开播后自动开始'
          : '需手动录制';
      final target = ready
          ? 'ui.record.player'
          : error
          ? 'ui.record.reason'
          : 'ui.record.task';
      void toggle() => update(() {
        values['pause:$i'] = running;
        if (!running) values['started:$i'] = true;
      });
      void open() {
        widget.onRecordingSelected?.call(ready ? clip!.id : i);
        fire(target);
      }

      void recordAgain() {
        if (started(i)) {
          select(paused(i) ? idle : active);
          switchSection('active');
          return;
        }
        previewAction(ctx, '再录一次', '重新录制「$host」，保留已有文件。', '开始录制', () {
          values['started:$i'] = true;
          values['pause:$i'] = false;
        });
      }

      final shortcut = files
          ? (
              id: 'again',
              title: started(i) ? '查看任务' : '再录一次',
              icon: started(i) ? Icons.list_alt_rounded : AstraIcons.rec,
              run: recordAgain,
            )
          : error
          ? (id: 'retry', title: '重试', icon: AstraIcons.refresh, run: toggle)
          : bucket == waiting
          ? (id: 'start', title: '立即录制', icon: AstraIcons.rec, run: toggle)
          : null;
      final borderColor = running
          ? t64.liveDot.withValues(alpha: t64.isDark ? 0.42 : 0.30)
          : error
          ? t64.danger.withValues(alpha: t64.isDark ? 0.42 : 0.30)
          : t64.cardHairline;
      return Padding(
        key: ValueKey('record-row-$rowId'),
        padding: EdgeInsets.only(bottom: rowGap),
        child: _ru64Card(
          t64,
          radius: SurfaceScale64.card,
          borderColor: borderColor,
          elevated: !low,
          child: InkWell(
            onTap: open,
            child: Padding(
              padding: EdgeInsets.fromLTRB(10, rowInset, 6, rowInset),
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  textDirection: mirror ? TextDirection.rtl : TextDirection.ltr,
                  children: [
                    if (showCover && box.maxWidth >= 240) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Stack(
                          children: [
                            Image(
                              image: img(image + '.jpg'),
                              width: math.min(
                                compact ? 96 : 134,
                                box.maxWidth * .28,
                              ),
                              height: coverHeight,
                              fit: BoxFit.cover,
                            ),
                            Positioned(
                              top: 5,
                              left: 5,
                              child: Semantics(
                                label: _platformTitles[sourceFor(i)],
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: Colors.black12,
                                      width: 0.5,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(1.5),
                                    child: mark(sourceFor(i), 15),
                                  ),
                                ),
                              ),
                            ),
                            if (running)
                              Positioned(
                                right: 5,
                                bottom: 5,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC0D1119),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.18,
                                      ),
                                      width: 0.6,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 5.5,
                                          height: 5.5,
                                          decoration: BoxDecoration(
                                            color: t64.liveDot,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 3),
                                        const Text(
                                          'REC',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 11),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          txt(
                            files ? clip!.title : host,
                            bold: true,
                            size: 15,
                            color: t64.ink,
                            lines: files && box.maxWidth < 360 ? 2 : 1,
                          ),
                          if (!files && !compact && box.maxWidth >= 435)
                            txt(title, size: 12, color: t64.inkMuted),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: files
                                ? txt(status, color: t64.inkMuted, size: 12.5)
                                : _ru64StatusPill(
                                    t64,
                                    status,
                                    color: statusTone,
                                    dot: running || error || ready || bucket == waiting,
                                    glow: running,
                                    compact: true,
                                  ),
                          ),
                          _ru64TabularTxt(
                            files && box.maxWidth < 320
                                ? '$elapsed\n$size'
                                : running && box.maxWidth >= 480
                                ? '$detail · 原画 · 3.0 Mbps'
                                : detail,
                            color: error ? t64.danger : t64.inkMuted,
                            size: 12,
                            lines: 2,
                          ),
                        ],
                      ),
                    ),
                    if (shortcut != null)
                      if (box.maxWidth >= (files ? 400 : 435))
                        TextButton.icon(
                          key: ValueKey('record-${shortcut.id}-$rowId'),
                          style: TextButton.styleFrom(
                            shape: SurfaceScale64.squircle(10),
                          ),
                          onPressed: shortcut.run,
                          icon: Icon(shortcut.icon, size: 16),
                          label: Text(shortcut.title),
                        )
                      else
                        IconButton(
                          key: ValueKey('record-${shortcut.id}-$rowId'),
                          tooltip: shortcut.title,
                          onPressed: shortcut.run,
                          icon: Icon(
                            shortcut.icon,
                            color: t64.accent,
                            size: 20,
                          ),
                        ),
                    IconButton(
                      key: ValueKey('record-action-$rowId'),
                      tooltip: ready
                          ? '播放录像'
                          : running
                          ? '暂停录制'
                          : resumable
                          ? (holding ? '继续录制' : '开始录制')
                          : error
                          ? '查看原因'
                          : '任务操作',
                      icon: Icon(
                        ready
                            ? AstraIcons.play
                            : running
                            ? Icons.pause_rounded
                            : resumable
                            ? (holding
                                  ? Icons.play_arrow_rounded
                                  : AstraIcons.rec)
                            : error
                            ? Icons.info_outline
                            : Icons.more_horiz_rounded,
                        color: running
                            ? t64.liveDot
                            : error
                            ? t64.danger
                            : resumable && !holding || ready
                            ? t64.accent
                            : t64.inkMuted,
                        size: 22,
                      ),
                      onPressed: running || resumable ? toggle : open,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // The coarse offset only brings the target into the lazy list's cache.
    // Place the actual task boundary below the fixed header using its layout.
    final step = !files && selected == all && b.stage.startsWith('scroll')
        ? int.tryParse(b.stage.substring(6)) ?? 0
        : 0;
    final anchor = b.height < 470
        ? step * 2 - 1
        : b.width >= 780
        ? step * 3
        : (step - 1) * 5;
    Widget sceneTask(int index, int i) {
      if (step == 0 || index != anchor) return task(i);
      return Builder(
        builder: (row) {
          if (!recordingPreviewAligned) {
            recordingPreviewAligned = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!row.mounted ||
                  !subpageScroll.hasClients ||
                  currentId == 'files' ||
                  (values['captureFilter'] ?? all) != all)
                return;
              final box = row.findRenderObject();
              if (box != null && box.attached)
                subpageScroll.position.ensureVisible(box);
            });
          }
          return task(i);
        },
      );
    }

    final held = quiet.any(paused);
    final filtered = !files && taskCount > 0 && ids.isEmpty;
    final empty = files
        ? '暂无本地录像'
        : filtered
        ? (selected == active && held ? '录制已暂停' : '暂无${labels[selected]}任务')
        : '暂无录制任务';
    return taskPage(ctx, '录制中心', actions, [
      listTitle(),
      if (ids.isEmpty)
        _ru64Card(
          t64,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 18,
              vertical: shortControls ? 12 : 24,
            ),
            child: _ru64EmptyState(
              t64,
              compact: shortControls,
              icon: files
                  ? Icons.folder_open_rounded
                  : filtered
                  ? Icons.pause_circle_outline_rounded
                  : AstraIcons.rec,
              tone: filtered && held ? t64.warning : t64.accent,
              title: empty,
              subtitle: !filtered
                  ? (files ? '录制完成后，文件会显示在这里' : '在直播间的录制面板中添加任务')
                  : null,
              action: TextButton(
                onPressed: () {
                  if (filtered) {
                    select(held && selected == active ? idle : all);
                  } else {
                    fire(files ? 'ui.record.directory' : 'ui.record.panel');
                  }
                },
                child: Text(
                  files
                      ? '查看存储位置'
                      : !filtered
                      ? '预览录制面板'
                      : held && selected == active
                      ? '查看已暂停任务'
                      : '查看全部任务',
                ),
              ),
            ),
          ),
        )
      else
        for (final (index, i) in ids.indexed) sceneTask(index, i),
    ], nav: true);
  }

  Widget channelSources(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final sync = values['synced'] == true;
    void run() => previewAction(
      context,
      '同步全部来源',
      '将重新获取网络播放列表。本地文件保留。',
      '同步',
      () => values['synced'] = true,
    );
    final action = FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
        shape: SurfaceScale64.squircle(SurfaceScale64.control),
        backgroundColor: sync
            ? Color.alphaBlend(
                t64.success.withValues(alpha: t64.isDark ? 0.18 : 0.11),
                t64.surface,
              )
            : t64.accentSoft,
        foregroundColor: sync
            ? ensureContrast64(
                t64.success,
                t64.surface,
                minRatio: t64.highContrast ? 7.0 : 4.6,
              )
            : t64.onAccentSoft,
      ),
      onPressed: run,
      icon: Icon(sync ? Icons.check_rounded : Icons.sync_rounded, size: 19),
      label: Text(sync ? '已同步示例' : '同步全部网络来源'),
    );
    return taskPage(
      context,
      'IPTV 直播源',
      [
        _ru64SectionTitle(t64, '播放列表'),
        _ru64Group(
          context,
          children: [
            setting(
              '导入播放列表',
              icon: Icons.playlist_add_rounded,
              hint: '网络地址、文件或粘贴文本',
              to: 'ui.iptv.origin',
            ),
            setting(
              '热门页频道列表',
              icon: AstraIcons.hot,
              hint: '选择在热门页展示的频道',
              to: 'ui.iptv.popular',
            ),
          ],
        ),
        const SizedBox(height: 12),
        individual(
          'command:sync',
          '同步全部网络来源',
          Icons.sync_rounded,
          run,
          action,
          words: true,
        ),
        _ru64SectionTitle(t64, '节目单'),
        _ru64Group(
          context,
          children: [
            setting(
              '导入节目单',
              icon: Icons.calendar_today_outlined,
              hint: '匹配播放列表中的频道',
              to: 'ui.iptv.guide',
            ),
            setting(
              '今日节目',
              icon: Icons.view_list_outlined,
              hint: '预览频道和播出时间',
              to: 'ui.iptv.epg',
            ),
          ],
        ),
      ],
      [
        _ru64SectionTitle(t64, '已添加的来源'),
        for (final (i, label) in ['热门频道', '本地收藏', '纪录与自然'].indexed) ...[
          _ru64Group(
            context,
            children: [
              setting(
                label,
                icon: Icons.live_tv_rounded,
                hint: i == 1
                    ? '本地 · 18 个频道'
                    : sync
                    ? '刚刚同步'
                    : '网络 · ${64 - i * 20} 个频道',
                to: 'ui.iptv.channels',
              ),
              if (i != 1)
                setting(
                  '自动同步 ' + label + (i == 0 ? '+' : '-'),
                  hint: '仅在网络可用时更新',
                ),
              if (i != 1) setting('同步间隔 · ' + label, to: 'ui.iptv.interval'),
              ListTile(
                title: txt('管理来源', color: t64.ink),
                trailing: Icon(
                  Icons.more_horiz_rounded,
                  color: t64.inkMuted,
                ),
                onTap: () => fire('ui.iptv.source-action'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        _ru64SectionTitle(t64, '网络'),
        _ru64Group(
          context,
          children: [setting('请求标识', hint: '管理此设备上的频道请求', to: 'ui.iptv.ua')],
        ),
      ],
    );
  }

  Widget diagnostics(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final level = values['severity'] ?? 0;
    final filter = historySearch.text.trim().toLowerCase();
    const kinds = ['全部', '信息', '警告', '错误'];
    const lines = [
      '开始连接直播源',
      '网络波动，准备重试',
      '频道节目单加载失败',
      '切换清晰度完成',
      '弹幕连接短暂中断',
      '字幕模型暂不可用',
    ];
    final events = [
      for (int j = 0; j < 18; j++)
        if (values['cleared'] != true &&
            (level == 0 || level == j % 3 + 1) &&
            lines[j % 6].toLowerCase().contains(filter))
          j,
    ];
    void clear() => previewAction(
      context,
      '清除日志',
      '清除全部本地日志？此操作不可撤销。',
      '清除',
      () => values['cleared'] = true,
      destructive: true,
    );
    return taskPage(
      context,
      '日志管理',
      [
        taskSearch('搜索日志'),
        _ru64SectionTitle(t64, '事件级别'),
        looseSegments(kinds, level, (index) {
          update(() => values['severity'] = index);
          if (subpageScroll.hasClients) subpageScroll.jumpTo(0);
        }),
        _ru64SectionTitle(t64, '管理'),
        _ru64Group(
          context,
          children: [
            setting('记录等级', icon: Icons.tune_rounded, to: 'ui.data.log-level'),
            ListTile(
              leading: Icon(
                Icons.ios_share_rounded,
                size: 20,
                color: events.isEmpty ? t64.inkSubtle : t64.accent,
              ),
              title: txt(
                '导出日志',
                color: events.isEmpty ? t64.inkSubtle : t64.ink,
              ),
              onTap: events.isEmpty
                  ? null
                  : () => previewAction(
                      context,
                      '导出日志',
                      '已筛选 ${events.length} 条示例日志，导出前会隐藏账号和路径。',
                      '预览',
                      () => values['exported'] = true,
                    ),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                size: 20,
                color: values['cleared'] == true ? t64.inkSubtle : t64.danger,
              ),
              title: txt(
                '清除日志',
                color: values['cleared'] == true ? t64.inkSubtle : t64.danger,
              ),
              onTap: values['cleared'] == true ? null : clear,
            ),
          ],
        ),
        if (values['exported'] == true)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _ru64StatusPill(
              t64,
              '已生成脱敏预览 · 未写入设备',
              color: t64.success,
              icon: Icons.verified_user_outlined,
            ),
          ),
      ],
      [
        _ru64SectionTitle(t64, '本机示例 · ${events.length} 条'),
        if (events.isEmpty)
          _ru64Card(
            t64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              child: _ru64EmptyState(
                t64,
                icon: values['cleared'] == true
                    ? Icons.cleaning_services_outlined
                    : Icons.manage_search_rounded,
                title: values['cleared'] == true ? '日志已清除' : '没有匹配的事件',
              ),
            ),
          )
        else
          _ru64Group(
            context,
            children: [
              for (final i in events)
                ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: Icon(
                    [
                      Icons.info_outline_rounded,
                      Icons.warning_amber_rounded,
                      Icons.error_outline_rounded,
                    ][i % 3],
                    size: 20,
                    color: [t64.accent, t64.warning, t64.danger][i % 3],
                  ),
                  title: txt(lines[i % 6], lines: 2, color: t64.ink),
                  subtitle: _ru64TabularTxt(
                    '19:${47 - i} · ' + kinds[i % 3 + 1],
                    size: 12,
                    color: t64.inkMuted,
                  ),
                  children: [
                    ListTile(
                      title: _ru64TabularTxt(
                        '诊断事件 ${i + 1} · 会话标识已隐藏',
                        lines: 2,
                        size: 13,
                        color: t64.inkMuted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}
