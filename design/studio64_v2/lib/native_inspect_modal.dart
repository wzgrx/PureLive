import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

import 'atlas.dart';
import 'live_stage.dart';
import 'studio_theme.dart';

/// Opens a full-viewport 1:1 native zoom & four-version inspection modal.
/// Supports InteractiveViewer (0.5x–5x), keyboard `←`/`→`, `1` (1:1), `F` (fit),
/// `Esc` (close), inline review status buttons, and 5.8.0/6.0/6.3/6.4 notes.
Future<void> openNativeInspectModal(
  BuildContext context,
  StudioDeskState state, {
  SurfaceSpec64? initialBoard,
}) async {
  if (initialBoard != null && initialBoard.key != state.board.key) {
    state.select(initialBoard);
  }
  await showDialog<void>(
    context: context,
    useSafeArea: false,
    barrierColor: const Color(0xEE06080C),
    builder: (ctx) => _NativeInspectModal(state: state),
  );
}

bool _isEditingText() {
  final focusCtx = FocusManager.instance.primaryFocus?.context;
  if (focusCtx == null) return false;
  if (focusCtx.widget is EditableText) return true;
  return focusCtx.findAncestorWidgetOfExactType<EditableText>() != null;
}

class _NativeInspectModal extends StatefulWidget {
  const _NativeInspectModal({required this.state});
  final StudioDeskState state;

  @override
  State<_NativeInspectModal> createState() => _NativeInspectModalState();
}

class _NativeInspectModalState extends State<_NativeInspectModal> {
  final TransformationController _transform = TransformationController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'native-inspect-modal');
  Size _viewportSize = Size.zero;
  double _currentScale = 1.0;
  bool _showRenderedFrame = false;
  bool _detailsExpanded = true;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransformChanged);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _transform.removeListener(_onTransformChanged);
    _transform.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent || _isEditingText()) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed) {
      return false;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      widget.state.move(-1);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      widget.state.move(1);
      return true;
    }
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
      _setExactOneToOne();
      return true;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _fitToViewport();
      return true;
    }
    return false;
  }

  void _onTransformChanged() {
    final next = _transform.value.getMaxScaleOnAxis();
    if ((next - _currentScale).abs() > 0.005 && mounted) {
      setState(() => _currentScale = next);
    }
  }

  void _setExactOneToOne() {
    if (_viewportSize.isEmpty) {
      _transform.value = Matrix4.identity();
      return;
    }
    final b = widget.state.board;
    final dx = math.max(0.0, (_viewportSize.width - b.width) * 0.5);
    final dy = math.max(0.0, (_viewportSize.height - b.height) * 0.5);
    _transform.value = Matrix4.identity()..translateByDouble(dx, dy, 0, 1);
  }

  void _fitToViewport() {
    if (_viewportSize.isEmpty) return;
    final b = widget.state.board;
    final padW = math.max(120.0, _viewportSize.width - 48);
    final padH = math.max(120.0, _viewportSize.height - 48);
    final scale = math
        .min(padW / b.width, padH / b.height)
        .clamp(0.25, 5.0)
        .toDouble();
    final dx = (_viewportSize.width - b.width * scale) * 0.5;
    final dy = (_viewportSize.height - b.height * scale) * 0.5;
    _transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        final state = widget.state;
        final b = state.board;
        final review = state.atlas.review;
        final obs = review.observations[b.key];
        final nat = review.nativeNotes[b.key];
        final userNote = state.notes[b.key];
        final paired = review.paired[b.key];
        final cmp64 = review.compared64[b.key];
        final extRev = review.extensionReviews[b.key];
        final ver = review.versions[b.id];
        final frameUrl = Uri.base
            .resolve('/frames/${b.key}.png?v=${state.framesCacheBust}')
            .toString();

        return Focus(
          focusNode: _focusNode,
          autofocus: true,
          child: Material(
            key: const ValueKey('native-inspect-modal'),
            color: const Color(0xFF07090D),
            child: Column(
              children: [
                _buildTopBar(state, b),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final firstMeasure = _viewportSize.isEmpty;
                      _viewportSize = constraints.biggest;
                      if (firstMeasure) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _setExactOneToOne();
                        });
                      }
                      return InteractiveViewer(
                        key: const ValueKey('native-inspect-viewer'),
                        transformationController: _transform,
                        constrained: false,
                        minScale: 0.25,
                        maxScale: 5.0,
                        boundaryMargin: const EdgeInsets.all(640),
                        child: Container(
                          width: b.width,
                          height: b.height,
                          decoration: BoxDecoration(
                            color: const Color(0xFF10131A),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.6),
                                blurRadius: 40,
                                offset: const Offset(0, 18),
                              ),
                            ],
                          ),
                          child: _showRenderedFrame
                              ? Image.network(
                                  frameUrl,
                                  width: b.width,
                                  height: b.height,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Center(
                                    child: Text(
                                      '当前画布暂无预渲染帧，请切换回“实时 6.4 画布”',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.white.withValues(
                                          alpha: 0.72,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : LiveSurfaceFrame(
                                  state: state,
                                  spec: b,
                                  showBezel: false,
                                  usePrimaryKeys: false,
                                ),
                        ),
                      );
                    },
                  ),
                ),
                _buildBottomDetails(
                  state: state,
                  obs: obs,
                  nat: nat,
                  userNote: userNote,
                  paired: paired,
                  compared64: cmp64,
                  extRev: extRev,
                  ver: ver,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(StudioDeskState state, SurfaceSpec64 b) {
    const fg = Color(0xFFF0F3F8);
    const muted = Color(0xFF9BA5B8);
    const border = Color(0xFF1F2636);
    const accent = Color(0xFF4F86F7);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF0E121A),
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              '1:1 原尺寸精看',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${b.title} · ${clients64[b.profile] ?? b.profile} (${b.width.toInt()}×${b.height.toInt()})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '#${state.boardIndex + 1} / ${state.atlas.boards.length}  ·  ${b.key}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.2,
                    fontFeatures: [FontFeature.tabularFigures()],
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ModalPill(
                    key: const ValueKey('inspect-prev'),
                    label: '← 上一张',
                    onTap: () => state.move(-1),
                  ),
                  const SizedBox(width: 6),
                  _ModalPill(
                    key: const ValueKey('inspect-next'),
                    label: '下一张 →',
                    onTap: () => state.move(1),
                  ),
                  const SizedBox(width: 10),
                  _ModalPill(
                    key: const ValueKey('inspect-reset-1to1'),
                    label: '1:1 (1)',
                    active: (_currentScale - 1.0).abs() < 0.02,
                    onTap: _setExactOneToOne,
                  ),
                  const SizedBox(width: 6),
                  _ModalPill(
                    key: const ValueKey('inspect-fit'),
                    label: '适应 (F)',
                    onTap: _fitToViewport,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${(_currentScale * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: muted,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _ModalPill(
                    label: _showRenderedFrame ? '看实时画布' : '看渲染图',
                    active: _showRenderedFrame,
                    onTap: () => setState(
                      () => _showRenderedFrame = !_showRenderedFrame,
                    ),
                  ),
                  if (!state.embeddedChild) ...[
                    const SizedBox(width: 12),
                    for (final status in const ['待审', '需调整', '已审']) ...[
                      _ModalPill(
                        key: ValueKey('inspect-review-$status'),
                        label: status,
                        active: state.reviewStatus == status,
                        activeColor: status == '已审'
                            ? const Color(0xFF34D399)
                            : status == '需调整'
                            ? const Color(0xFFFBBF24)
                            : accent,
                        onTap: () => state.setReviewStatus(status),
                      ),
                      const SizedBox(width: 5),
                    ],
                  ],
                  const SizedBox(width: 6),
                  IconButton(
                    key: const ValueKey('inspect-close'),
                    tooltip: '关闭 (Esc)',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded, color: fg, size: 20),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editPersonalNote() async {
    final state = widget.state;
    if (state.embeddedChild) return;
    var draft = state.notes[state.board.key] ?? '';
    final answer = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF10131A),
        title: const Text(
          '编辑本画布 1:1 复核备注',
          style: TextStyle(fontSize: 15, color: Color(0xFFF0F3F8)),
        ),
        content: SizedBox(
          width: 440,
          child: TextFormField(
            initialValue: draft,
            maxLines: 5,
            autofocus: true,
            style: const TextStyle(fontSize: 13, color: Color(0xFFF0F3F8)),
            decoration: const InputDecoration(
              hintText: '输入原尺寸复核发现、间距或文字微调意见...',
              hintStyle: TextStyle(color: Color(0xFF8B96AE)),
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => draft = v,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, draft),
            child: const Text('保存备注'),
          ),
        ],
      ),
    );
    if (!mounted || answer == null) return;
    state.setPersonalNote(answer);
  }

  Widget _buildBottomDetails({
    required StudioDeskState state,
    required String? obs,
    required String? nat,
    required String? userNote,
    required Map<String, String>? paired,
    required Map<String, String>? compared64,
    required Map<String, String>? extRev,
    required Map<String, String>? ver,
  }) {
    const fg = Color(0xFFE8ECF5);
    const muted = Color(0xFFA8B3C7);
    const border = Color(0xFF1F2636);
    const accent = Color(0xFF5B93F5);

    final isExt = extRev != null;
    final versionTags = <(String, String)>[
      if (compared64 != null)
        ('四版实录', '5.8 / 6.0 / 6.3 / 6.4 摘要已归档')
      else if (paired != null)
        ('历史配对', 'ref / current / baseline 已命中'),
      if (isExt)
        (
          '6.4+ 扩展',
          '${extRev['pack'] ?? ''} · ${extRev['status'] == 'machine_audited' ? '机器审计通过' : '待审计'}',
        ),
      if (ver != null && (ver['old']?.isNotEmpty ?? false))
        ('历史旧版', ver['old']!),
      if (ver != null && (ver['neon']?.isNotEmpty ?? false))
        ('6.0 基线', ver['neon']!),
      ('6.4 当前', '${state.board.title} · ${state.board.label}'),
    ];

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFF0E121A),
        border: Border(top: BorderSide(color: border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => setState(() => _detailsExpanded = !_detailsExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isExt
                              ? '6.4+ 扩展画板审计与 1:1 复核（无 5.8 历史旧图）'
                              : '多版本基线 (5.8 / 6.0 / 6.3 / 6.4) 与 1:1 审阅意见',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                        const Text(
                          '快捷键：←/→ 切画布 · 1 还原 1:1 · F 适应 · Esc 关闭',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (!state.embeddedChild) ...[
                    const SizedBox(width: 8),
                    _ModalPill(
                      key: const ValueKey('inspect-edit-note'),
                      label: userNote != null && userNote.isNotEmpty
                          ? '编辑备注'
                          : '+ 写备注',
                      active: userNote != null && userNote.isNotEmpty,
                      activeColor: const Color(0xFF34D399),
                      onTap: _editPersonalNote,
                    ),
                  ],
                  const SizedBox(width: 6),
                  Icon(
                    _detailsExpanded
                        ? Icons.expand_more_rounded
                        : Icons.expand_less_rounded,
                    size: 18,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          if (_detailsExpanded)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 164),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final tag in versionTags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF171C26),
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: border),
                            ),
                            child: Text(
                              tag.$2.isEmpty ? tag.$1 : '${tag.$1}：${tag.$2}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: fg,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isExt
                          ? '6.4+ 扩展审计：${extRev['note'] ?? ''}'
                          : obs != null && obs.isNotEmpty
                          ? '目视观察：$obs'
                          : '目视观察：暂无历史记录。',
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: fg,
                      ),
                    ),
                    if (nat != null && nat.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '原尺寸 1:1 复核：$nat',
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: muted,
                        ),
                      ),
                    ],
                    if (userNote != null && userNote.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '我的备注：$userNote',
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: Color(0xFF34D399),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ModalPill extends StatelessWidget {
  const _ModalPill({
    super.key,
    required this.label,
    required this.onTap,
    this.active = false,
    this.activeColor = const Color(0xFF4F86F7),
  });

  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active
          ? activeColor.withValues(alpha: 0.2)
          : const Color(0xFF171C26),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(
          color: active
              ? activeColor.withValues(alpha: 0.7)
              : const Color(0xFF283044),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? activeColor : const Color(0xFFE0E6F2),
            ),
          ),
        ),
      ),
    );
  }
}
