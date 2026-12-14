import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'translation_tokens.dart';

/// Android TV D-Pad live translation modal menu.
///
/// Guarantees:
/// - Strictly ONE `2px solid #FFFFFF` focus outline across the entire screen,
///   confined inside this topmost modal dialog (underlying controls must be
///   wrapped in `ExcludeFocus` while this dialog is open).
/// - Orthogonal rows: splits「输入来源」and「推理方式」completely.
/// - Dynamically filters「显示方式」according to [CaptionCapabilityFlags].
/// - Row minimum height >= 56px and grows naturally with [TextScaler].
class TvTranslationMenuDialog extends StatefulWidget {
  const TvTranslationMenuDialog({
    super.key,
    required this.enabled,
    required this.inputOrigin,
    required this.engineMode,
    required this.engineLabel,
    required this.targetLanguageLabel,
    required this.displayFormat,
    required this.capabilities,
    required this.offsetMs,
    this.availableEngines = const [
      TranslationEngineMode.companion,
      TranslationEngineMode.cloudByok,
    ],
    required this.onToggleEnabled,
    required this.onChangeInputOrigin,
    required this.onChangeEngineMode,
    required this.onCycleTargetLanguage,
    required this.onChangeDisplayFormat,
    required this.onAdjustOffsetMs,
    required this.onOpenCompanionPairing,
    required this.onClose,
  });

  final bool enabled;
  final TranslationInputOrigin inputOrigin;
  final TranslationEngineMode engineMode;
  final String engineLabel;
  final String targetLanguageLabel;
  final CaptionDisplayFormat displayFormat;
  final CaptionCapabilityFlags capabilities;
  final int offsetMs;
  final List<TranslationEngineMode> availableEngines;
  final ValueChanged<bool> onToggleEnabled;
  final ValueChanged<TranslationInputOrigin> onChangeInputOrigin;
  final ValueChanged<TranslationEngineMode> onChangeEngineMode;
  final ValueChanged<int> onCycleTargetLanguage;
  final ValueChanged<CaptionDisplayFormat> onChangeDisplayFormat;
  final ValueChanged<int> onAdjustOffsetMs;
  final VoidCallback onOpenCompanionPairing;
  final VoidCallback onClose;

  @override
  State<TvTranslationMenuDialog> createState() =>
      _TvTranslationMenuDialogState();
}

class _TvTranslationMenuDialogState extends State<TvTranslationMenuDialog> {
  final List<FocusNode> _nodes = List.generate(
    7,
    (i) => FocusNode(debugLabel: 'tv-tr-$i'),
  );
  int _focusedIndex = 0;

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  List<CaptionDisplayFormat> get _allowedFormats => [
    for (final f in CaptionDisplayFormat.values)
      if (widget.capabilities.supportsFormat(f)) f,
  ];

  void _cycleInput(int delta) {
    final values = TranslationInputOrigin.values;
    final idx = (values.indexOf(widget.inputOrigin) + delta) % values.length;
    widget.onChangeInputOrigin(values[idx < 0 ? idx + values.length : idx]);
  }

  void _cycleEngine(int delta) {
    final list = widget.availableEngines;
    if (list.length <= 1) return;
    final current = list.indexOf(widget.engineMode);
    final idx = ((current < 0 ? 0 : current) + delta) % list.length;
    widget.onChangeEngineMode(list[idx < 0 ? idx + list.length : idx]);
  }

  void _cycleFormat(int delta) {
    final allowed = _allowedFormats;
    if (allowed.length <= 1) return;
    final current = allowed.indexOf(widget.displayFormat);
    final idx = ((current < 0 ? 0 : current) + delta) % allowed.length;
    widget.onChangeDisplayFormat(allowed[idx < 0 ? idx + allowed.length : idx]);
  }

  String _inputLabel(TranslationInputOrigin o) => switch (o) {
    TranslationInputOrigin.autoPreferSubtitle => '自动（优先已有字幕）',
    TranslationInputOrigin.subtitleOnly => '仅已有字幕',
    TranslationInputOrigin.speechOnly => '语音识别',
  };

  String _formatLabel(CaptionDisplayFormat f) => switch (f) {
    CaptionDisplayFormat.bilingual => '双语',
    CaptionDisplayFormat.targetOnly => '仅译文',
    CaptionDisplayFormat.sourceOnly => '仅原文',
  };

  String _offsetLabel(int ms) {
    final s = (ms / 1000.0).toStringAsFixed(1);
    return ms >= 0 ? '+$s 秒' : '$s 秒';
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context, television: true);
    return FocusScope(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.escape ||
            key == LogicalKeyboardKey.goBack) {
          widget.onClose();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight) {
          final isRepeat = event is KeyRepeatEvent;
          final delta = key == LogicalKeyboardKey.arrowRight ? 1 : -1;
          switch (_focusedIndex) {
            case 0:
              // P2-10: never repeatedly toggle master switch on key repeat.
              if (!isRepeat) {
                widget.onToggleEnabled(!widget.enabled);
              }
              return KeyEventResult.handled;
            case 1:
              if (!isRepeat) _cycleInput(delta);
              return KeyEventResult.handled;
            case 2:
              if (!isRepeat) _cycleEngine(delta);
              return KeyEventResult.handled;
            case 3:
              if (!isRepeat) widget.onCycleTargetLanguage(delta);
              return KeyEventResult.handled;
            case 4:
              if (!isRepeat) _cycleFormat(delta);
              return KeyEventResult.handled;
            case 5:
              // Continuous offset adjustment allows key repeat.
              widget.onAdjustOffsetMs(delta * 100);
              return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Dialog(
        backgroundColor: const Color(0xFF151B28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(21),
          side: BorderSide(color: pal.line),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 580),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const StudioTranslateIcon(
                      StudioTranslateGlyph.translateCaption,
                      size: 22,
                      active: true,
                      onVideo: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '实时字幕与翻译',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                    ),
                    Semantics(
                      label: '推理方式 ${widget.engineLabel}',
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: pal.soft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            widget.engineLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: pal.brand,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _TvMenuItemRow(
                          key: const ValueKey('tv-tr-row-enabled'),
                          focusNode: _nodes[0],
                          autofocus: true,
                          label: '实时翻译',
                          value: widget.enabled ? '开启' : '关闭',
                          onFocus: () => setState(() => _focusedIndex = 0),
                          onActivate: () =>
                              widget.onToggleEnabled(!widget.enabled),
                        ),
                        _TvMenuItemRow(
                          key: const ValueKey('tv-tr-row-input'),
                          focusNode: _nodes[1],
                          label: '输入来源',
                          value: '◀ ${_inputLabel(widget.inputOrigin)} ▶',
                          onFocus: () => setState(() => _focusedIndex = 1),
                          onActivate: () => _cycleInput(1),
                        ),
                        _TvMenuItemRow(
                          key: const ValueKey('tv-tr-row-engine'),
                          focusNode: _nodes[2],
                          label: '推理方式',
                          value: '◀ ${widget.engineLabel} ▶',
                          onFocus: () => setState(() => _focusedIndex = 2),
                          onActivate: () => _cycleEngine(1),
                        ),
                        _TvMenuItemRow(
                          key: const ValueKey('tv-tr-row-lang'),
                          focusNode: _nodes[3],
                          label: '目标语言',
                          value: '◀ ${widget.targetLanguageLabel} ▶',
                          onFocus: () => setState(() => _focusedIndex = 3),
                          onActivate: () => widget.onCycleTargetLanguage(1),
                        ),
                        _TvMenuItemRow(
                          key: const ValueKey('tv-tr-row-format'),
                          focusNode: _nodes[4],
                          label: '显示方式',
                          value: '◀ ${_formatLabel(widget.displayFormat)} ▶',
                          onFocus: () => setState(() => _focusedIndex = 4),
                          onActivate: () => _cycleFormat(1),
                        ),
                        _TvMenuItemRow(
                          key: const ValueKey('tv-tr-row-offset'),
                          focusNode: _nodes[5],
                          label: '字幕偏移',
                          value: '◀ ${_offsetLabel(widget.offsetMs)} ▶',
                          tabular: true,
                          onFocus: () => setState(() => _focusedIndex = 5),
                          onActivate: () => widget.onAdjustOffsetMs(100),
                        ),
                        _TvMenuItemRow(
                          key: const ValueKey('tv-tr-row-companion'),
                          focusNode: _nodes[6],
                          label: '配置局域网翻译主机（扫码配对）',
                          value: '>',
                          onFocus: () => setState(() => _focusedIndex = 6),
                          onActivate: widget.onOpenCompanionPairing,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '上下移动 · 左右切换 · 确定操作 · 返回关闭菜单',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: pal.sub),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TvMenuItemRow extends StatefulWidget {
  const _TvMenuItemRow({
    super.key,
    required this.focusNode,
    required this.label,
    required this.value,
    required this.onFocus,
    required this.onActivate,
    this.autofocus = false,
    this.tabular = false,
  });

  final FocusNode focusNode;
  final String label;
  final String value;
  final VoidCallback onFocus;
  final VoidCallback onActivate;
  final bool autofocus;
  final bool tabular;

  @override
  State<_TvMenuItemRow> createState() => _TvMenuItemRowState();
}

class _TvMenuItemRowState extends State<_TvMenuItemRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context, television: true);
    final isPrimaryFocused = widget.focusNode.hasPrimaryFocus || _focused;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isPrimaryFocused ? pal.soft : pal.canvas,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: isPrimaryFocused ? Colors.white : Colors.transparent,
            width: 2.0,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(13),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            focusNode: widget.focusNode,
            autofocus: widget.autofocus,
            onFocusChange: (hasFocus) {
              setState(() => _focused = hasFocus);
              if (hasFocus) {
                widget.onFocus();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _focused) {
                    Scrollable.ensureVisible(context, alignment: 0.5);
                  }
                });
              }
            },
            onTap: widget.onActivate,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: _focused
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: pal.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      flex: 2,
                      child: Text(
                        widget.value,
                        textAlign: TextAlign.end,
                        style:
                            (widget.tabular
                                    ? StudioTranslatePalette.tabularFiguresStyle
                                    : const TextStyle())
                                .copyWith(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w500,
                                  color: _focused ? Colors.white : pal.sub,
                                ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Recording center post-processing bilingual `.srt` section rendered inside a
/// saved recording card, strictly decoupled from the video file status.
class RecordingSubtitleCardSection extends StatelessWidget {
  const RecordingSubtitleCardSection({
    super.key,
    required this.job,
    this.onStartConfigure,
    this.onPause,
    this.onResume,
    this.onCancel,
    this.onRetry,
    this.onOpenFolder,
    this.onShareSubtitles,
    this.onViewDetail,
  });

  final RecordingSubtitleView job;
  final VoidCallback? onStartConfigure;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenFolder;
  final VoidCallback? onShareSubtitles;
  final VoidCallback? onViewDetail;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    if (job.phase == StudioRecordingSubtitlePhase.idle) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Row(
          children: [
            const StudioTranslateIcon(
              StudioTranslateGlyph.srtExport,
              size: 18,
              active: true,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '可独立生成双语 .srt 字幕，不影响原录播成片',
                style: TextStyle(fontSize: 12, color: pal.sub),
              ),
            ),
            TextButton(
              onPressed: onStartConfigure,
              child: const Text('生成双语字幕'),
            ),
          ],
        ),
      );
    }

    final (badgeText, badgeBg, badgeFg) = switch (job.phase) {
      StudioRecordingSubtitlePhase.queued => ('等待录制任务空闲', pal.bar, pal.dim),
      StudioRecordingSubtitlePhase.running => (
        job.stageLabel.isEmpty ? '正在生成字幕' : job.stageLabel,
        pal.soft,
        pal.brand,
      ),
      StudioRecordingSubtitlePhase.yieldedForRecording => (
        '已让渡 · 等待录制结束',
        pal.warnSoft,
        pal.warn,
      ),
      StudioRecordingSubtitlePhase.paused => ('已暂停 · 可继续', pal.bar, pal.dim),
      StudioRecordingSubtitlePhase.resuming => (
        '正在恢复 · 核验成片',
        pal.soft,
        pal.brand,
      ),
      StudioRecordingSubtitlePhase.completed => (
        '已生成双语字幕',
        pal.soft,
        pal.brand,
      ),
      StudioRecordingSubtitlePhase.partialCompleted => (
        '部分字幕已生成',
        pal.warnSoft,
        pal.warn,
      ),
      StudioRecordingSubtitlePhase.failed => ('字幕生成失败', pal.redSoft, pal.red),
      StudioRecordingSubtitlePhase.cancelled => ('已取消', pal.bar, pal.sub),
      StudioRecordingSubtitlePhase.idle => ('', pal.bar, pal.sub),
    };

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.line.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: badgeFg,
                  ),
                ),
              ),
              if (job.checkpointLabel != null &&
                  job.checkpointLabel!.isNotEmpty)
                Text(
                  '已保存分段检查点 ${job.checkpointLabel} · 不重复计费',
                  style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                    fontSize: 11.5,
                    color: pal.sub,
                  ),
                ),
              if (job.phase == StudioRecordingSubtitlePhase.running)
                Text(
                  '${(job.progress * 100).round()}%${job.progressTimeLabel.isEmpty ? '' : ' · ${job.progressTimeLabel}'}',
                  style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: pal.brand,
                  ),
                ),
              if (job.phase == StudioRecordingSubtitlePhase.completed &&
                  job.cueCount > 0)
                Text(
                  '共 ${job.cueCount} 条 · 逐文件原子提交',
                  style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                    fontSize: 12,
                    color: pal.sub,
                  ),
                ),
            ],
          ),
          if (job.phase == StudioRecordingSubtitlePhase.running) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: job.progress.clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: pal.line,
                color: pal.brand,
              ),
            ),
          ],
          if (job.phase ==
              StudioRecordingSubtitlePhase.yieldedForRecording) ...[
            const SizedBox(height: 6),
            Text(
              '新直播录制启动已立即抢占资源（录制零等待）；录制结束后核验成片续跑。',
              style: TextStyle(fontSize: 12, color: pal.dim),
            ),
          ],
          if (job.phase == StudioRecordingSubtitlePhase.failed) ...[
            const SizedBox(height: 6),
            Text(
              '${job.errorReason ?? '处理中断'} · 原录播视频完好无损',
              style: TextStyle(fontSize: 12, color: pal.red),
            ),
          ],
          if (job.files.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final f in job.files)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Icon(
                      f.succeeded
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      size: 14,
                      color: f.succeeded ? pal.brand : pal.red,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        f.succeeded
                            ? f.fileName
                            : '${f.fileName}（失败：${f.error ?? '写入异常'}）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: f.succeeded ? pal.dim : pal.red,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: [
              if (onViewDetail != null &&
                  job.phase != StudioRecordingSubtitlePhase.completed)
                TextButton(
                  onPressed: onViewDetail,
                  child: Text(
                    job.phase == StudioRecordingSubtitlePhase.failed
                        ? '查看原因'
                        : '查看详情',
                  ),
                ),
              if (job.phase == StudioRecordingSubtitlePhase.running &&
                  onPause != null)
                FilledButton.tonal(
                  onPressed: onPause,
                  child: const Text('暂停生成'),
                ),
              if (job.phase == StudioRecordingSubtitlePhase.paused &&
                  onResume != null)
                FilledButton.tonal(
                  onPressed: onResume,
                  child: const Text('继续'),
                ),
              if ((job.phase == StudioRecordingSubtitlePhase.queued ||
                      job.phase ==
                          StudioRecordingSubtitlePhase.yieldedForRecording ||
                      job.phase == StudioRecordingSubtitlePhase.paused ||
                      job.phase == StudioRecordingSubtitlePhase.resuming) &&
                  onCancel != null)
                TextButton(onPressed: onCancel, child: const Text('取消任务')),
              if (job.phase == StudioRecordingSubtitlePhase.completed &&
                  onShareSubtitles != null)
                TextButton(
                  onPressed: onShareSubtitles,
                  child: const Text('分享字幕'),
                ),
              if (job.phase == StudioRecordingSubtitlePhase.completed &&
                  onOpenFolder != null)
                FilledButton.tonal(
                  onPressed: onOpenFolder,
                  child: const Text('打开文件夹'),
                ),
              if ((job.phase == StudioRecordingSubtitlePhase.failed ||
                      job.phase ==
                          StudioRecordingSubtitlePhase.partialCompleted ||
                      job.phase == StudioRecordingSubtitlePhase.cancelled) &&
                  onRetry != null)
                FilledButton(
                  onPressed: onRetry,
                  child: Text(
                    job.phase == StudioRecordingSubtitlePhase.partialCompleted
                        ? '重试失败项'
                        : '重试',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Configuration dialog launched before starting an independent recording
/// `.srt` post-processing job.
class RecordingSubtitleConfigDialog extends StatefulWidget {
  const RecordingSubtitleConfigDialog({
    super.key,
    required this.recordingTitle,
    required this.capabilities,
    required this.engineSummary,
    this.initialTargetLanguage = 'zh-CN',
    this.supportsFastLogMode = false,
  });

  final String recordingTitle;
  final CaptionCapabilityFlags capabilities;
  final String engineSummary;
  final String initialTargetLanguage;
  final bool supportsFastLogMode;

  @override
  State<RecordingSubtitleConfigDialog> createState() =>
      _RecordingSubtitleConfigDialogState();
}

final class RecordingSubtitleExportOptions {
  const RecordingSubtitleExportOptions({
    required this.targetLanguage,
    required this.exportBilingual,
    required this.exportTargetOnly,
    required this.exportOriginalOnly,
    required this.preferFastLogReuse,
  });

  final String targetLanguage;
  final bool exportBilingual;
  final bool exportTargetOnly;
  final bool exportOriginalOnly;
  final bool preferFastLogReuse;
}

class _RecordingSubtitleConfigDialogState
    extends State<RecordingSubtitleConfigDialog> {
  late String _targetLang = widget.initialTargetLanguage;
  late bool _bilingual = widget.capabilities.supportsBilingual;
  bool _targetOnly = false;
  bool _originalOnly = false;
  late bool _fastMode = widget.supportsFastLogMode;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final canSubmit = _bilingual || _targetOnly || _originalOnly;
    return AlertDialog(
      title: const Text('生成双语字幕 (.srt)'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.recordingTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: pal.dim),
            ),
            const SizedBox(height: 8),
            Text(
              '当前引擎：${widget.engineSummary}（独立后处理，新录制启动时自动让渡）',
              style: TextStyle(fontSize: 12, color: pal.sub),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _targetLang,
              decoration: const InputDecoration(
                labelText: '目标语言',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'zh-CN', child: Text('简体中文')),
                DropdownMenuItem(value: 'zh-TW', child: Text('繁體中文')),
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'ja', child: Text('日本語')),
                DropdownMenuItem(value: 'ko', child: Text('한국어')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _targetLang = v);
              },
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _bilingual,
              onChanged: widget.capabilities.supportsBilingual
                  ? (v) => setState(() => _bilingual = v == true)
                  : null,
              title: const Text('双语对照 (.bilingual.srt)'),
              subtitle: widget.capabilities.supportsBilingual
                  ? null
                  : Text(
                      widget.capabilities.disabledReasonFor(
                            CaptionDisplayFormat.bilingual,
                          ) ??
                          '当前引擎不支持',
                    ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _targetOnly,
              onChanged: widget.capabilities.supportsTarget
                  ? (v) => setState(() => _targetOnly = v == true)
                  : null,
              title: Text('仅译文 (.$_targetLang.srt)'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _originalOnly,
              onChanged: widget.capabilities.supportsSource
                  ? (v) => setState(() => _originalOnly = v == true)
                  : null,
              title: const Text('仅原文 (.original.srt)'),
            ),
            if (widget.supportsFastLogMode)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _fastMode,
                onChanged: (v) => setState(() => _fastMode = v),
                title: const Text('快速模式：复用录制字幕日志'),
                subtitle: const Text('通过 6 项时间轴校验时复用，否则自动回退音轨后处理'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canSubmit
              ? () => Navigator.pop(
                  context,
                  RecordingSubtitleExportOptions(
                    targetLanguage: _targetLang,
                    exportBilingual: _bilingual,
                    exportTargetOnly: _targetOnly,
                    exportOriginalOnly: _originalOnly,
                    preferFastLogReuse: _fastMode,
                  ),
                )
              : null,
          child: const Text('开始生成'),
        ),
      ],
    );
  }
}
