part of 'framework.dart';

// The preview exercises the same presentation states with local transitions.
// A change of preview cannot dispatch downloads or paid requests.
const _steps64 = <String, (String, String, String, String)>{
  'unpublished': ('暂无安装包', '当前平台尚未提供此模型，保留已安装项。', '查看设备要求', 'requirements'),
  'notInstalled': ('未安装', '安装前请确认磁盘空间和语言方向。', '下载模型', 'downloading'),
  'downloading': ('下载中', '正在下载模型', '暂停下载', 'paused'),
  'paused': ('已暂停', '已保留下载进度，可继续下载。', '继续下载', 'downloading'),
  'verifying': ('校验文件', '检查清单与文件摘要，完成后才可启用。', '查看校验结果', 'waitingForResource'),
  'waitingForResource': (
    '正在等待资源',
    '先让正在运行的录制完成，模型暂未载入。',
    '模拟资源就绪',
    'loadingTest',
  ),
  'loadingTest': ('正在加载自检', '检查识别与翻译所需内存。', '查看自检结果', 'ready'),
  'ready': ('已安装', '已通过本机自检。', '检查更新', 'updating'),
  'updating': ('正在更新', '新版本校验完成前保留原版本。', '查看校验', 'verifying'),
  'failed': ('安装失败', '下载的文件不完整，当前版本保留。', '重新下载', 'downloading'),
};

extension _CaptionJobs on _Frame {
  Widget ccModels() {
    final tokens = tokens64;
    final modelId = modelId64;
    final stage = readSetting64('ccModel.$modelId', phase64) as String;
    final now = _steps64[stage]!;
    final size = _packages64[modelId]!.$3;
    final progress = progress64(stage);
    final ids = _packages64.keys.toList();
    if (b.height < 540) ids.insert(0, ids.removeAt(ids.indexOf(modelId)));
    int count = 0;
    double disk = 0;
    void select(String id, String next) {
      update(() {
        setModel64(modelId, stage);
        writeSetting64('ccModelId', id);
        setModel64(id, next);
      });
      fire(next == 'unpublished' ? 'translation.models' : 'stage:tr_3_$next');
    }

    void go(String target) {
      if (target == 'requirements') {
        fire('translation.protection--' + b.profile + '--tr_1_unsupported');
        return;
      }
      select(modelId, target);
    }

    final fail = stage == 'failed',
        busy =
            stage == 'downloading' || stage == 'paused' || stage == 'updating';
    final progressPct = (progress * 100).round();
    final rows = <Widget>[];
    Widget statusPill(String text, {bool isFail = false, bool isReady = false, bool isActive = false}) {
      final fg = isFail
          ? tokens.danger
          : isReady
          ? tokens.success
          : isActive
          ? tokens.onAccentSoft
          : tokens.inkMuted;
      final bg = isFail
          ? tokens.danger.withValues(alpha: tokens.isDark ? 0.16 : 0.10)
          : isReady
          ? tokens.success.withValues(alpha: tokens.isDark ? 0.16 : 0.10)
          : isActive
          ? tokens.accentSoft
          : tokens.surfaceSecondary;
      return DecoratedBox(
        decoration: ShapeDecoration(
          color: bg,
          shape: SurfaceScale64.squircle(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      );
    }

    final compactRow =
        b.width < 380 || MediaQuery.textScalerOf(context).scale(14) >= 18;
    for (final id in ids) {
      final item = _packages64[id]!;
      final selected = id == modelId;
      final state = selected ? stage : modelStage64(id);
      final installed = installed64(id, state);
      if (installed) {
        count++;
        disk += item.$3;
      }
      final status = _steps64[state]!.$1;
      final pill = !selected
          ? statusPill(status, isReady: installed, isFail: state == 'failed')
          : statusPill(
              status,
              isFail: fail,
              isReady: stage == 'ready',
              isActive: !fail && stage != 'ready',
            );
      final trailingIcon = Icon(
        selected
            ? Icons.expand_more
            : installed
            ? Icons.check_circle_outline
            : Icons.download_outlined,
        size: 18,
        color: selected && fail
            ? tokens.danger
            : installed
            ? tokens.success
            : tokens.accent,
      );
      rows.add(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          leading: DecoratedBox(
            decoration: ShapeDecoration(
              color: selected ? tokens.accentSoft : tokens.surfaceSecondary,
              shape: SurfaceScale64.squircle(10),
            ),
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Icon(
                id != 'hy-mt3' ? Icons.graphic_eq : Icons.translate_rounded,
                size: 19,
                color: selected ? tokens.accent : tokens.inkMuted,
              ),
            ),
          ),
          title: txt(item.$1, bold: true, lines: 2, color: tokens.ink),
          subtitle: compactRow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.$2 + ' · ' + item.$3.round().toString() + ' MB',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkMuted,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    pill,
                  ],
                )
              : Text(
                  item.$2 + ' · ' + item.$3.round().toString() + ' MB',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.inkMuted,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
          trailing: compactRow
              ? trailingIcon
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    pill,
                    const SizedBox(width: 4),
                    trailingIcon,
                  ],
                ),
          onTap: () => selected ? go(now.$4) : select(id, state),
        ),
      );
      if (selected)
        rows.add(
          DecoratedBox(
            decoration: BoxDecoration(
              color: fail
                  ? tokens.danger.withValues(alpha: tokens.isDark ? 0.14 : 0.08)
                  : tokens.accentSoft,
              border: Border.symmetric(
                horizontal: BorderSide(
                  color: (fail ? tokens.danger : tokens.accent).withValues(
                    alpha: 0.24,
                  ),
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: txt(
                          status,
                          bold: true,
                          color: fail ? tokens.danger : tokens.onAccentSoft,
                          lines: 2,
                        ),
                      ),
                      if (busy)
                        NumberFlow64(
                          text: '$progressPct%',
                          throttle: Duration.zero,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: tokens.accent,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    busy
                        ? '${now.$2} · ${(size * progress).toStringAsFixed(1)} / ${size.round()} MB'
                        : now.$2,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: tokens.ink,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  if (busy)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 6,
                        color: tokens.accent,
                        backgroundColor: tokens.surface,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    children: [
                      if (stage == 'downloading')
                        TextButton(
                          onPressed: () => go('verifying'),
                          child: const Text('模拟完成'),
                        ),
                      if (stage == 'updating' || stage == 'ready')
                        TextButton(
                          onPressed: () => go(
                            stage == 'updating' ? 'ready' : 'notInstalled',
                          ),
                          child: Text(stage == 'updating' ? '取消更新' : '卸载预览'),
                        ),
                      FilledButton.tonal(
                        onPressed: () => go(now.$4),
                        child: Text(now.$3),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
    }
    final capacity = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        note('本机资源'),
        RoomSettingGroup(
          children: [
            ListTile(
              leading: Icon(Icons.shield_outlined, color: colors.primary),
              title: const Text('温控与内存保护'),
              subtitle: const Text('始终开启 · 离线失败时保持离线'),
              onTap: () => fire('translation.protection'),
            ),
            ListTile(
              title: const Text('模型占用空间'),
              subtitle: Text('${disk.round()} MB · 已安装 $count 项'),
            ),
          ],
        ),
        helpU('PureLive AI · 本机预览，免下载。'),
      ],
    );
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        note('语音与翻译 · 5 项'),
        RoomSettingGroup(children: rows),
      ],
    );
    return ccPage(
      '离线模型',
      [
        ccButton(
          '设备保护',
          Icons.shield_outlined,
          () => fire('translation.protection'),
        ),
        ccButton(
          '字幕设置',
          AstraIcons.prefs,
          () => fire('translation.settings--' + b.profile + '--tr_2_ai'),
        ),
      ],
      scroll([
        if (b.width >= 835)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 4, child: capacity),
              const SizedBox(width: 16),
              Expanded(flex: 6, child: list),
            ],
          )
        else ...[
          list,
          capacity,
        ],
      ]),
    );
  }

  Widget ccRecord() {
    final job = phase64 == 'preempted'
        ? StudioRecordingSubtitlePhase.yieldedForRecording
        : StudioRecordingSubtitlePhase.values.byName(phase64);
    final done = phase64 == 'completed',
        partial = phase64 == 'partialCompleted';
    final progress = done
        ? 1.0
        : partial
        ? 0.93
        : phase64 == 'running'
        ? 0.68
        : .42;
    final retained = partial || (!done && phase64 != 'idle' &&
        readSetting64('ccKeepSource', false) == true);
    final files = [
      if (done || retained)
        const StudioRecordingSubtitleFile(fileName: 'sunrise.zh.srt', succeeded: true),
      if (done || partial)
        StudioRecordingSubtitleFile(
          fileName: 'sunrise.bilingual.srt',
          succeeded: done,
          error: partial ? '译文缺失' : null,
        ),
    ];
    void go(String step) {
      writeSetting64('ccKeepSource', retained && step != 'completed');
      fire('stage:tr_4_$step');
    }

    final card = RoomSettingGroup(
      children: [
        ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(width: 64, height: 46, child: photo(0)),
          ),
          title: txt('风起雪山 · 日照金山', bold: true, lines: 2),
          subtitle: const Text('已保存 · 42:08 · MP4'),
        ),
        RecordingSubtitleCardSection(
          job: RecordingSubtitleView(
            recordingId: 'demo',
            phase: job,
            stageLabel: b.label,
            progress: progress,
            progressTimeLabel: done
                ? '42:08'
                : partial
                ? '39:11 / 42:08'
                : phase64 == 'running'
                ? '28:39 / 42:08'
                : '17:42 / 42:08',
            checkpointLabel: phase64 == 'preempted' || phase64 == 'paused'
                ? '17:42'
                : null,
            errorReason: phase64 == 'failed'
                ? '音轨读取中断，已保留录制文件。'
                : partial
                ? '原文已保存，部分译文稍后重试。'
                : null,
            cueCount: done
                ? 386
                : partial
                ? 304
                : 0,
            files: files,
            fallbackNotice: retained && !partial ? '原文已保留，仅重试译文' : null,
          ),
          onStartConfigure: () => go('queued'),
          onPause: () => go('paused'),
          onCancel: () => go('cancelled'),
          onRetry: () => go('queued'),
          onResume: () => go('resuming'),
          onOpenFolder: () => setU('ccNote', '预览位置 · 录制目录 / 字幕'),
          onShareSubtitles: () => setU('ccNote', '字幕导出预览 · ' +
              files.where((f) => f.succeeded).map((f) => f.fileName).join('、')),
          onViewDetail: () => setU('logOpen', values['logOpen'] != true),
        ),
        if (values['logOpen'] == true) helpU(b.label + ' · 成片独立保留，字幕只写入伴随文件。'),
      ],
    );
    final tokens = tokens64;
    final showPreview = b.height > 500;
    final footage = DecoratedBox(
      decoration: ShapeDecoration(
        shape: SurfaceScale64.squircle(
          16,
          side: BorderSide(
            color: tokens.cardHairline,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(16)),
        child: AspectRatio(
          aspectRatio: 16 / 8.3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              photo(0),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.56, 1.0],
                    colors: [
                      Colors.transparent,
                      Color(0x24060910),
                      Color(0xCC060910),
                    ],
                  ),
                ),
              ),
              if (done || partial) captionLayer(bare: true, bottom: 33),
              Positioned(
                left: 12,
                right: 12,
                bottom: 10,
                child: Row(
                  children: [
                    const Icon(
                      Icons.movie_outlined,
                      color: Colors.white,
                      size: 16,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: txt(
                        '录制成片',
                        size: 13,
                        bold: true,
                        color: Colors.white,
                      ),
                    ),
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: const Color(0x9E0C1018),
                        shape: SurfaceScale64.squircle(
                          8,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2),
                            width: 0.6,
                          ),
                        ),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Text(
                          '42:08',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontFeatures: [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final ops = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        note('字幕文件'),
        RoomSettingGroup(
          children: [
            ListTile(
              title: const Text('输出语言'),
              trailing: Text(lang64),
              onTap: nextLang,
            ),
            if (files.isEmpty)
              const ListTile(title: Text('双语 SRT'), subtitle: Text('生成完成后可用'), enabled: false),
            for (final file in files)
              ListTile(
                title: Text(file.fileName.endsWith('.bilingual.srt') ? '双语 SRT' : '原文 SRT'),
                subtitle: Text(file.error ?? file.fileName),
                enabled: file.succeeded,
                onTap: file.succeeded
                    ? () => fire('translation.history--${b.profile}--tr_0_replay')
                    : null,
              ),
          ],
        ),
        if ({
          'queued',
          'resuming',
          'preempted',
          'running',
          'cancelled',
        }.contains(phase64))
          TextButton(
            onPressed: () => go(
              phase64 == 'running'
                  ? 'completed'
                  : phase64 == 'cancelled'
                  ? 'queued'
                  : 'running',
            ),
            child: Text(
              phase64 == 'running'
                  ? '模拟生成完成'
                  : phase64 == 'cancelled'
                  ? '重新加入队列'
                  : '模拟资源就绪',
            ),
          ),
        helpU('字幕后处理预览 · 优先保留运行中的录制。'),
      ],
    );
    return ccPage(
      '录制字幕',
      [
        ccButton('录制中心', AstraIcons.rec, () => fire('route.Recorder')),
        ccButton('翻译设置', AstraIcons.prefs, () => fire('translation.settings')),
      ],
      scroll([
        note('本地录制 · ' + b.label),
        if (b.width >= 880)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  children: [
                    if (showPreview) ...[footage, const SizedBox(height: 10)],
                    card,
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(flex: 4, child: ops),
            ],
          )
        else ...[
          if (showPreview) ...[footage, const SizedBox(height: 10)],
          card,
          ops,
        ],
      ]),
    );
  }
}
