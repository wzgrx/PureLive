import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens/surface_scale.dart';

import 'translation_tokens.dart';
import 'words.dart' show ClientWords;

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
    this.sourceLanguageLabel = '自动检测',
    this.onCycleSourceLanguage,
    required this.onChangeDisplayFormat,
    required this.onAdjustOffsetMs,
    required this.onOpenCompanionPairing,
    this.guardBanner,
    this.onGuardAction,
    required this.onClose,
    this.systemBack = false,
    this.dialogRadius = 21,
    this.rowStyle,
    this.headingStyle,
  });

  /// Physical Back is dispatched by the Android embedding.
  final bool systemBack;
  final double dialogRadius;
  final TextStyle? rowStyle;
  final TextStyle? headingStyle;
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
  final String sourceLanguageLabel;
  final ValueChanged<int>? onCycleSourceLanguage;
  final ValueChanged<CaptionDisplayFormat> onChangeDisplayFormat;
  final ValueChanged<int> onAdjustOffsetMs;
  final VoidCallback onOpenCompanionPairing;
  final GuardBannerModel? guardBanner;
  final VoidCallback? onGuardAction;
  final VoidCallback onClose;

  @override
  State<TvTranslationMenuDialog> createState() =>
      _TvTranslationMenuDialogState();
}

class _TvTranslationMenuDialogState extends State<TvTranslationMenuDialog> {
  final List<FocusNode> _nodes = List.generate(
    9,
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
    TranslationInputOrigin.autoPreferSubtitle => ClientWords.of(context, '自动（优先已有字幕）'),
    TranslationInputOrigin.subtitleOnly => ClientWords.of(context, '仅已有字幕'),
    TranslationInputOrigin.speechOnly => ClientWords.of(context, '语音识别'),
  };

  String _formatLabel(CaptionDisplayFormat f) => switch (f) {
    CaptionDisplayFormat.bilingual => ClientWords.of(context, '双语'),
    CaptionDisplayFormat.targetOnly => ClientWords.of(context, '仅译文'),
    CaptionDisplayFormat.sourceOnly => ClientWords.of(context, '仅原文'),
  };

  String _offsetLabel(int ms) {
    final s = (ms / 1000.0).toStringAsFixed(1);
    return ClientWords.of(context, '{seconds} 秒', args: {'seconds': ms >= 0 ? '+$s' : s});
  }

  bool _enabled(int index) => switch (index) {
    2 => widget.availableEngines.length > 1,
    4 => _allowedFormats.length > 1,
    7 => widget.onCycleSourceLanguage != null,
    8 => widget.guardBanner != null && widget.onGuardAction != null,
    _ => true,
  };

  // Read a wrapped value to its edge before handing focus to the next row.
  bool _readTallRow(bool down) {
    final node = _nodes[_focusedIndex];
    final row = node.context;
    if (!node.hasPrimaryFocus || row == null || !row.mounted) return false;
    final scroll = Scrollable.maybeOf(row, axis: Axis.vertical);
    if (scroll == null) return false;
    final position = scroll.position;
    final box = row.findRenderObject();
    final view = scroll.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize ||
        view == null || !view.attached || !position.hasContentDimensions ||
        !position.hasViewportDimension || !position.hasPixels) return false;
    final height = position.viewportDimension;
    if (height <= 0 || box.size.height <= height) return false;
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    final hidden = down ? top + box.size.height - height : -top;
    if (!hidden.isFinite || hidden < 1) return false;
    final step = hidden.clamp(0.0, height * .8).toDouble();
    final target = (position.pixels + (down ? step : -step))
        .clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    if ((target - position.pixels).abs() < 1) return false;
    position.jumpTo(target);
    return true;
  }

  void _move(int delta) {
    final current = _nodes.indexWhere((n) => n.hasPrimaryFocus);
    const order = [8, 0, 1, 2, 7, 3, 4, 5, 6];
    final from = order.indexOf(current < 0 ? _focusedIndex : current);
    for (var i = from + delta; i >= 0 && i < order.length; i += delta) {
      if (_enabled(order[i])) {
        _nodes[order[i]].requestFocus();
        return;
      }
    }
  }

  @override
  void didUpdateWidget(TvTranslationMenuDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = _focusedIndex;
    if (_enabled(index)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) == false ||
          _focusedIndex != index || _enabled(index)) return;
      _move(1);
    });
  }

  void _activate(int index, int delta) {
    if (!_enabled(index) || ModalRoute.isCurrentOf(context) == false) return;
    switch (index) {
      case 0:
        widget.onToggleEnabled(!widget.enabled);
      case 1:
        _cycleInput(delta);
      case 2:
        _cycleEngine(delta);
      case 3:
        widget.onCycleTargetLanguage(delta);
      case 4:
        _cycleFormat(delta);
      case 5:
        widget.onAdjustOffsetMs(delta * 100);
      case 6:
        widget.onOpenCompanionPairing();
      case 7:
        widget.onCycleSourceLanguage?.call(delta);
      case 8:
        widget.onGuardAction?.call();
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (widget.systemBack && key == LogicalKeyboardKey.goBack) {
      return KeyEventResult.ignored;
    }
    if (event.synthesized || ModalRoute.isCurrentOf(context) == false) {
      return KeyEventResult.handled;
    }
    final repeat = event is KeyRepeatEvent;
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack || key == LogicalKeyboardKey.gameButtonB) {
      if (!repeat) widget.onClose();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      final down = key == LogicalKeyboardKey.arrowDown;
      if (!_readTallRow(down)) _move(down ? 1 : -1);
      return KeyEventResult.handled;
    }
    final horizontal = key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight;
    final confirm = key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA;
    if (!horizontal && !confirm) return KeyEventResult.ignored;
    // Only horizontal presses on the offset row may repeat. Consume left
    // and right on the last row too, so focus cannot leave this menu.
    final index = _nodes.indexWhere((node) => node.hasPrimaryFocus);
    if (index < 0 || (horizontal && (index == 6 || index == 8))) return KeyEventResult.handled;
    if (!repeat || (horizontal && index == 5)) {
      _activate(index, key == LogicalKeyboardKey.arrowLeft ? -1 : 1);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context, television: true);
    final size = MediaQuery.sizeOf(context);
    final rowStyle = widget.rowStyle ??
        const TextStyle(fontSize: 18, fontWeight: FontWeight.w500);
    final heading = widget.headingStyle ??
        const TextStyle(fontSize: 22, fontWeight: FontWeight.w700);
    final scaled = MediaQuery.textScalerOf(context).scale(rowStyle.fontSize ?? 18);
    final compact = size.width < 660 || size.height < 470 || scaled > 26;
    final source = widget.sourceLanguageLabel == '自动检测'
        ? ClientWords.of(context, '自动检测') : widget.sourceLanguageLabel;
    final formats = _allowedFormats;
    final currentFormat = formats.contains(widget.displayFormat)
        ? widget.displayFormat : formats.firstOrNull;
    return FocusScope(
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Dialog(
        backgroundColor: const Color(0xFF151B28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.dialogRadius),
          side: BorderSide(color: pal.line),
        ),
        insetPadding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 48,
          vertical: compact ? 12 : 24,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 580),
          child: Padding(
            padding: EdgeInsets.all(compact ? 12 : 22),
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
                        ClientWords.of(context, '实时字幕与翻译'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: heading.copyWith(color: pal.ink),
                      ),
                    ),
                    if (!compact) Semantics(
                      label: "${ClientWords.of(context, '推理方式')} ${widget.engineLabel}",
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
                        if (_enabled(8))
                          _TvMenuItemRow(
                            style: rowStyle,
                            key: const ValueKey('tv-tr-row-recovery'),
                            focusNode: _nodes[8],
                            autofocus: true,
                            label: widget.guardBanner!.title,
                            value: widget.guardBanner!.actionLabel,
                            onFocus: () => _focusedIndex = 8,
                            onActivate: () => _activate(8, 1),
                          ),
                        _TvMenuItemRow(
                          style: rowStyle,
                          key: const ValueKey('tv-tr-row-enabled'),
                          focusNode: _nodes[0],
                          autofocus: !_enabled(8),
                          label: ClientWords.of(context, '实时翻译'),
                          value: ClientWords.of(context, widget.enabled ? '开' : '关'),
                          onFocus: () => _focusedIndex = 0,
                          onActivate: () => _activate(0, 1),
                        ),
                        _TvMenuItemRow(
                          style: rowStyle,
                          key: const ValueKey('tv-tr-row-input'),
                          focusNode: _nodes[1],
                          label: ClientWords.of(context, '输入来源'),
                          value: '◀ ${_inputLabel(widget.inputOrigin)} ▶',
                          onFocus: () => _focusedIndex = 1,
                          onActivate: () => _activate(1, 1),
                        ),
                        _TvMenuItemRow(
                          style: rowStyle,
                          key: const ValueKey('tv-tr-row-engine'),
                          focusNode: _nodes[2],
                          label: ClientWords.of(context, '推理方式'),
                          value: _enabled(2) ? '◀ ${widget.engineLabel} ▶' : widget.engineLabel,
                          onFocus: () => _focusedIndex = 2,
                          onActivate: _enabled(2) ? () => _activate(2, 1) : null,
                        ),
                        if (_enabled(7))
                          _TvMenuItemRow(
                            style: rowStyle,
                            key: const ValueKey('tv-tr-row-source'),
                            focusNode: _nodes[7],
                            label: ClientWords.of(context, '源语言'),
                            value: '◀ $source ▶',
                            onFocus: () => _focusedIndex = 7,
                            onActivate: () => _activate(7, 1),
                          ),
                        _TvMenuItemRow(
                          style: rowStyle,
                          key: const ValueKey('tv-tr-row-lang'),
                          focusNode: _nodes[3],
                          label: ClientWords.of(context, '目标语言'),
                          value: '◀ ${widget.targetLanguageLabel} ▶',
                          onFocus: () => _focusedIndex = 3,
                          onActivate: () => _activate(3, 1),
                        ),
                        _TvMenuItemRow(
                          style: rowStyle,
                          key: const ValueKey('tv-tr-row-format'),
                          focusNode: _nodes[4],
                          label: ClientWords.of(context, '显示方式', role: 'caption'),
                          value: currentFormat == null ? ClientWords.of(context, '暂无可用格式')
                              : formats.length == 1 ? _formatLabel(currentFormat)
                              : '◀ ${_formatLabel(currentFormat)} ▶',
                          onFocus: () => _focusedIndex = 4,
                          onActivate: _enabled(4) ? () => _activate(4, 1) : null,
                        ),
                        _TvMenuItemRow(
                          style: rowStyle,
                          key: const ValueKey('tv-tr-row-offset'),
                          focusNode: _nodes[5],
                          label: ClientWords.of(context, '字幕偏移'),
                          value: '◀ ${_offsetLabel(widget.offsetMs)} ▶',
                          tabular: true,
                          onFocus: () => _focusedIndex = 5,
                          onActivate: () => _activate(5, 1),
                        ),
                        _TvMenuItemRow(
                          style: rowStyle,
                          key: const ValueKey('tv-tr-row-companion'),
                          focusNode: _nodes[6],
                          label: ClientWords.of(context, '配置局域网翻译主机'),
                          value: '›',
                          onFocus: () => _focusedIndex = 6,
                          onActivate: () => _activate(6, 1),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!compact) const SizedBox(height: 12),
                if (!compact) Text(
                  ClientWords.of(context, '上下移动 · 左右切换 · 确定操作 · 返回关闭菜单'),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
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
  final TextStyle style;

  const _TvMenuItemRow({
    super.key,
    required this.style,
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
  final VoidCallback? onActivate;
  final bool autofocus;
  final bool tabular;

  @override
  State<_TvMenuItemRow> createState() => _TvMenuItemRowState();
}

class _TvMenuItemRowState extends State<_TvMenuItemRow> {
  bool _focused = false;
  bool _pendingReveal = false;

  void _reveal() {
    if (!_focused || _pendingReveal) return;
    _pendingReveal = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingReveal = false;
      if (!mounted || !_focused || !widget.focusNode.hasPrimaryFocus ||
          ModalRoute.isCurrentOf(context) == false) return;
      final box = context.findRenderObject();
      final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
      if (box is! RenderBox || !box.attached || !box.hasSize ||
          position == null || !position.hasViewportDimension) return;
      position.ensureVisible(box,
          alignment: box.size.height > position.viewportDimension ? 0 : .5);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    _reveal();
  }

  @override
  void didUpdateWidget(_TvMenuItemRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value || oldWidget.label != widget.label ||
        oldWidget.style != widget.style) _reveal();
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context, television: true);
    final isPrimaryFocused = widget.onActivate != null &&
        ModalRoute.isCurrentOf(context) != false && widget.focusNode.hasPrimaryFocus;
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
            canRequestFocus: widget.onActivate != null,
            autofocus: widget.autofocus,
            onFocusChange: (hasFocus) {
              if (!mounted) return;
              setState(() => _focused = hasFocus);
              if (hasFocus) {
                widget.onFocus();
                _reveal();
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
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      widget.label,
                      textWidthBasis: TextWidthBasis.longestLine,
                      style: widget.style.copyWith(color: pal.ink),
                    ),
                    Text(
                      widget.value,
                      textAlign: TextAlign.end,
                      textWidthBasis: TextWidthBasis.longestLine,
                      style: widget.style.copyWith(
                        fontFeatures: widget.tabular
                            ? StudioTranslatePalette.tabularFiguresStyle.fontFeatures
                            : widget.style.fontFeatures,
                        color: isPrimaryFocused ? Colors.white : pal.sub,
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
        '字幕已生成',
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
      decoration: ShapeDecoration(
        color: pal.bg,
        shape: SurfaceScale64.squircle(
          14,
          side: BorderSide(color: pal.line.withValues(alpha: 0.7)),
        ),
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
                  '已保存至 ${job.checkpointLabel}',
                  style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                    fontSize: 11.5,
                    color: pal.sub,
                  ),
                ),
              if (job.phase == StudioRecordingSubtitlePhase.running && job.progressTimeLabel.isNotEmpty)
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
                  '共 ${job.cueCount} 条字幕',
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
                value: job.progressTimeLabel.isEmpty ? null : job.progress.clamp(0.0, 1.0),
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
              '正在优先录制直播，结束后会自动核对文件并继续生成字幕。',
              style: TextStyle(fontSize: 12, color: pal.dim),
            ),
          ],
          if (job.fallbackNotice case final String reason) ...[
            const SizedBox(height: 6),
            Text(reason, style: TextStyle(fontSize: 12, color: pal.dim)),
          ],
          if (job.phase == StudioRecordingSubtitlePhase.paused &&
              job.errorReason != null) ...[
            const SizedBox(height: 6),
            Text(job.errorReason!, style: TextStyle(fontSize: 12, color: pal.dim)),
          ],
          if (job.phase == StudioRecordingSubtitlePhase.failed) ...[
            const SizedBox(height: 6),
            Text(
              job.errorReason ?? '生成字幕时中断',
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
                        maxLines: f.succeeded ? 2 : null,
                        overflow: f.succeeded ? TextOverflow.ellipsis : null,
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
              if ((job.phase == StudioRecordingSubtitlePhase.completed ||
                      job.phase == StudioRecordingSubtitlePhase.partialCompleted) &&
                  onShareSubtitles != null)
                TextButton(
                  onPressed: onShareSubtitles,
                  child: const Text('导出字幕'),
                ),
              if ((job.phase == StudioRecordingSubtitlePhase.completed ||
                      job.phase == StudioRecordingSubtitlePhase.partialCompleted) &&
                  onOpenFolder != null)
                FilledButton.tonal(
                  onPressed: onOpenFolder,
                  child: const Text('打开文件夹'),
                ),
              if ((job.phase == StudioRecordingSubtitlePhase.failed ||
                      job.phase == StudioRecordingSubtitlePhase.cancelled) &&
                  onStartConfigure != null)
                TextButton(onPressed: onStartConfigure, child: const Text('重新配置')),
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
    this.dailyBudgetCents,
    this.initialSourceLanguage = 'auto',
    this.initialTargetLanguage = 'zh-CN',
    this.supportsFastLogMode = false,
    this.canTranscribe = true,
    this.languageProblem,
  });

  final String recordingTitle;
  final CaptionCapabilityFlags capabilities;
  final String engineSummary;
  /// Set only for the paid cloud mode. Zero means no daily ceiling.
  final int? dailyBudgetCents;
  final String initialSourceLanguage;
  final String initialTargetLanguage;
  final bool supportsFastLogMode;
  final bool canTranscribe;
  final String? Function(String source, String target, bool translate)? languageProblem;

  @override
  State<RecordingSubtitleConfigDialog> createState() =>
      _RecordingSubtitleConfigDialogState();
}

final class RecordingSubtitleExportOptions {
  const RecordingSubtitleExportOptions({
    this.jobBudgetCents = 0,
    this.logOnly = false,
    this.sourceLanguage = 'auto',
    required this.targetLanguage,
    required this.exportBilingual,
    required this.exportTargetOnly,
    required this.exportOriginalOnly,
    required this.preferFastLogReuse,
  });

  final int jobBudgetCents;
  final bool logOnly;
  final String sourceLanguage;
  final String targetLanguage;
  final bool exportBilingual;
  final bool exportTargetOnly;
  final bool exportOriginalOnly;
  final bool preferFastLogReuse;
}

class _RecordingSubtitleConfigDialogState
    extends State<RecordingSubtitleConfigDialog> {
  static const _languages = {
    'zh-CN': '简体中文', 'zh-TW': '繁體中文', 'en': 'English',
    'ja': '日本語', 'ko': '한국어',
  };
  late String _sourceLang = widget.initialSourceLanguage.trim().isEmpty
      ? 'auto' : widget.initialSourceLanguage.trim();
  late final _targetLanguages = {
    ..._languages,
    if (!_languages.containsKey(widget.initialTargetLanguage) &&
        RegExp(r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$').hasMatch(widget.initialTargetLanguage) &&
        widget.initialTargetLanguage.toLowerCase() != 'auto')
      widget.initialTargetLanguage: widget.initialTargetLanguage,
  };
  late String _targetLang = _targetLanguages.containsKey(widget.initialTargetLanguage)
      ? widget.initialTargetLanguage : 'zh-CN';
  late bool _bilingual = widget.capabilities.supportsBilingual;
  bool _targetOnly = false;
  bool _originalOnly = false;
  late bool _fastMode = widget.supportsFastLogMode;
  int? _budget = 0;

  void _setBudget(String raw) {
    final amount = raw.trim();
    final cents = parseTranslationBudgetCents(amount, maxCents: 99999999);
    setState(() => _budget = amount.isEmpty ? 0 : cents);
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final problem = widget.canTranscribe
        ? widget.languageProblem?.call(_sourceLang, _targetLang, _bilingual || _targetOnly)
        : null;
    final canSubmit = problem == null && _budget != null &&
        (_bilingual || _targetOnly || _originalOnly);
    return AlertDialog(
      title: Text(widget.canTranscribe ? '生成双语字幕 (.srt)' : '导出原文字幕'),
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
            if (widget.supportsFastLogMode) ...[
              OutlinedButton.icon(
                icon: const Icon(Icons.subtitles_outlined),
                label: const Text('从本地日志导出原文'),
                onPressed: () => Navigator.pop(
                  context,
                  RecordingSubtitleExportOptions(
                    logOnly: true,
                    targetLanguage: _targetLang,
                    exportBilingual: false,
                    exportTargetOnly: false,
                    exportOriginalOnly: true,
                    preferFastLogReuse: true,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '仅保存 .original.srt。日志校验失败即停止，不上传音频，不调用识别服务。',
                style: TextStyle(fontSize: 12, color: pal.sub),
              ),
              if (widget.canTranscribe) const Divider(height: 24),
            ],
            if (widget.canTranscribe) ...[
              Text(
                '当前引擎：${widget.engineSummary}（独立后处理，新录制启动时自动让渡）',
                style: TextStyle(fontSize: 12, color: pal.sub),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _sourceLang,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '原声语言',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: 'auto', child: Text('自动检测')),
                  for (final entry in _languages.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                  if (_sourceLang != 'auto' && !_languages.containsKey(_sourceLang))
                    DropdownMenuItem(value: _sourceLang, child: Text(_sourceLang)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _sourceLang = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _targetLang,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '目标语言',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final entry in _targetLanguages.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _targetLang = v);
                },
              ),
              const SizedBox(height: 8),
              if (problem != null)
                Semantics(liveRegion: true, child: Text(
                  problem,
                  key: const ValueKey('recording-language-notice'),
                  style: TextStyle(color: pal.red, fontSize: 13),
                )),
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
              if (widget.dailyBudgetCents case final int daily) ...[
                const SizedBox(height: 8),
                TextField(
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: _setBudget,
                  decoration: InputDecoration(
                    labelText: ClientWords.of(context, '本任务预算上限（元）'),
                    hintText: ClientWords.of(context, '0 表示不限，最多两位小数'),
                    helperText: [
                      ClientWords.of(context, '每日预算上限'),
                      daily > 0 ? '¥${(daily / 100).toStringAsFixed(2)}' : ClientWords.of(context, '不限'),
                      ClientWords.of(context, '重试沿用本任务已用额度。费用为估算值，以服务商账单为准。'),
                    ].join(' · '),
                    helperMaxLines: 12,
                    errorMaxLines: 6,
                    errorText: _budget == null
                        ? ClientWords.of(context, '请输入非负金额，最多 6 位整数和 2 位小数')
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
              if (widget.supportsFastLogMode)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _fastMode,
                  onChanged: (v) => setState(() => _fastMode = v),
                  title: const Text('快速模式：复用录制字幕日志'),
                  subtitle: const Text('缺少所选译文或时间轴不匹配时会转写原声。使用云端引擎可能产生费用。'),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        if (widget.canTranscribe) FilledButton(
          onPressed: canSubmit
              ? () => Navigator.pop(
                  context,
                  RecordingSubtitleExportOptions(
                    jobBudgetCents: _budget!,
                    sourceLanguage: _sourceLang,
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
