import 'package:material_ui/material_ui.dart';

import 'atlas.dart';
import 'live_stage.dart';
import 'studio_theme.dart';

/// Compare Mode:
/// - Left: Live interactive [SurfaceFrame64] of the selected board;
/// - Right: Switchable real-device / verified baseline / rendered board PNG;
/// - Bottom: Full 10,139-record review observation, native note & 4-version
///   (5.8.0 / 6.0 / 6.3 / 6.4) baseline panel.
class StudioCompareView extends StatelessWidget {
  const StudioCompareView({
    super.key,
    required this.state,
    required this.onOpenInspect,
  });
  final StudioDeskState state;
  final VoidCallback onOpenInspect;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final capture = CompareCapture.byId(state.compareCaptureId);

    return ColoredBox(
      color: chrome.canvasBg,
      child: Column(
        children: [
          _CompareToolbar(
            state: state,
            capture: capture,
            onOpenInspect: onOpenInspect,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: state.compareOverlay
                      ? _SplitOverlayCompare(
                          state: state,
                          capture: capture,
                          zoom: state.compareZoom,
                        )
                      : _SideBySideCompare(
                          state: state,
                          capture: capture,
                          zoom: state.compareZoom,
                          compact: constraints.maxWidth < 720,
                        ),
                );
              },
            ),
          ),
          _ReviewBaselineStrip(state: state),
        ],
      ),
    );
  }
}

class _CompareToolbar extends StatelessWidget {
  const _CompareToolbar({
    required this.state,
    required this.capture,
    required this.onOpenInspect,
  });
  final StudioDeskState state;
  final CompareCapture capture;
  final VoidCallback onOpenInspect;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: chrome.panel,
        border: Border(bottom: BorderSide(color: chrome.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '对照基准',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: chrome.inkMuted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ShaderMask(
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: [0.0, 0.92, 1.0],
                    colors: [Colors.white, Colors.white, Colors.transparent],
                  ).createShader(rect),
                  blendMode: BlendMode.dstIn,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 28),
                    child: Row(
                      children: [
                        for (final item in CompareCapture.all)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _CaptureChip(
                              chrome: chrome,
                              label: item.title,
                              selected: item.id == capture.id,
                              onTap: () => state.setCompareCaptureId(item.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _ModePill(
                chrome: chrome,
                label: '并排对照',
                selected: !state.compareOverlay,
                onTap: () => state.setCompareOverlay(false),
              ),
              _ModePill(
                chrome: chrome,
                label: '卷帘滑块',
                selected: state.compareOverlay,
                onTap: () => state.setCompareOverlay(true),
              ),
              _ModePill(
                key: const ValueKey('compare-native-inspect'),
                chrome: chrome,
                label: '1:1 原尺寸精看',
                selected: false,
                onTap: onOpenInspect,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '缩放 ${(state.compareZoom * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12,
                      color: chrome.inkMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  SizedBox(
                    width: 112,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                      ),
                      child: Slider(
                        value: state.compareZoom,
                        min: 0.5,
                        max: 1.5,
                        onChanged: state.setCompareZoom,
                      ),
                    ),
                  ),
                  _ModePill(
                    chrome: chrome,
                    label: '1:1',
                    selected: (state.compareZoom - 1.0).abs() < 0.01,
                    onTap: () => state.setCompareZoom(1.0),
                  ),
                ],
              ),
              Text(
                capture.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: chrome.inkSubtle),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SideBySideCompare extends StatelessWidget {
  const _SideBySideCompare({
    required this.state,
    required this.capture,
    required this.zoom,
    required this.compact,
  });

  final StudioDeskState state;
  final CompareCapture capture;
  final double zoom;
  final bool compact;

  Widget _pane({
    required StudioChromeColors chrome,
    required String title,
    required String meta,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: chrome.panel.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 2,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: chrome.ink,
                ),
              ),
              Text(
                meta,
                style: TextStyle(
                  fontSize: 11.5,
                  color: chrome.inkSubtle,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Center(
              child: Transform.scale(scale: zoom, child: child),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final b = state.board;
    final livePane = _pane(
      chrome: chrome,
      title: 'Live · 6.4 实时生产画布',
      meta: '${b.width.toInt()}×${b.height.toInt()} · ${b.label}',
      child: FittedBox(
        fit: BoxFit.contain,
        child: LiveSurfaceFrame(
          state: state,
          spec: b,
          showBezel: false,
          usePrimaryKeys: false,
        ),
      ),
    );
    final refPane = _pane(
      chrome: chrome,
      title: 'Reference · ${capture.title}',
      meta: capture.subtitle,
      child: _ReferenceImageCard(state: state, capture: capture),
    );

    if (compact) {
      return Column(
        children: [
          Expanded(child: livePane),
          const SizedBox(height: 12),
          Expanded(child: refPane),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: livePane),
        const SizedBox(width: 14),
        Expanded(child: refPane),
      ],
    );
  }
}

class _SplitOverlayCompare extends StatelessWidget {
  const _SplitOverlayCompare({
    required this.state,
    required this.capture,
    required this.zoom,
  });

  final StudioDeskState state;
  final CompareCapture capture;
  final double zoom;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final size = Size(state.board.width, state.board.height);
    return Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: Transform.scale(
          scale: zoom,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: GestureDetector(
              onHorizontalDragUpdate: (details) {
                final next =
                    (details.localPosition.dx / size.width).clamp(0.05, 0.95);
                state.setCompareSplit(next);
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LiveSurfaceFrame(
                      state: state,
                      spec: state.board,
                      showBezel: false,
                      usePrimaryKeys: false,
                    ),
                    ClipRect(
                      clipper: _RightHalfClipper(state.compareSplit),
                      child: _ReferenceImageCard(state: state, capture: capture),
                    ),
                    Positioned(
                      left: size.width * state.compareSplit - 1,
                      top: 0,
                      bottom: 0,
                      child: Container(width: 2, color: chrome.accent),
                    ),
                    Positioned(
                      left: size.width * state.compareSplit - 16,
                      top: size.height * 0.5 - 16,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: chrome.accent,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.compare_arrows_rounded,
                          size: 18,
                          color: Colors.white,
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

class _ReviewBaselineStrip extends StatelessWidget {
  const _ReviewBaselineStrip({required this.state});
  final StudioDeskState state;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final b = state.board;
    final review = state.atlas.review;
    final obs = review.observations[b.key];
    final nat = review.nativeNotes[b.key];
    final paired = review.paired[b.key];
    final cmp64 = review.compared64[b.key];
    final extRev = review.extensionReviews[b.key];
    final ver = review.versions[b.id];
    final userNote = state.notes[b.key];

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: chrome.panel,
        border: Border(top: BorderSide(color: chrome.border)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 168),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '逐图审阅档案 (${review.observations.length} 张记录 · ${review.nativeNotes.length} 张 1:1 复核 · ${review.paired.length} 张配对 · ${review.compared64.length} 张四版对照 · ${review.extensionReviews.length} 张 6.4+ 审计)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: chrome.accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (ver != null && (ver['neon']?.isNotEmpty ?? false))
                    Text(
                      '6.0 基线：${ver['neon']}',
                      style: TextStyle(fontSize: 11.5, color: chrome.inkMuted),
                    ),
                  if (cmp64 != null)
                    Text(
                      '四版实录已匹配 (5.8 / 6.0 / 6.3 / 6.4)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: chrome.statusWired,
                      ),
                    )
                  else if (paired != null)
                    Text(
                      '历史配对已命中 (ref/cur/base)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: chrome.statusReady,
                      ),
                    )
                  else if (extRev != null)
                    Text(
                      extRev['status'] == 'machine_audited'
                          ? '6.4+ 扩展画板 · 机器审计通过（零溢出/零红屏/零缺字）'
                          : '6.4+ 扩展画板 · 待完成机器与视觉审计',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: extRev['status'] == 'machine_audited'
                            ? chrome.statusWired
                            : chrome.statusRefactor,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (extRev != null)
                Text(
                  '6.4+ 扩展审计：${extRev['note'] ?? ''}',
                  style: TextStyle(fontSize: 12.5, height: 1.45, color: chrome.ink),
                )
              else
                Text(
                  obs ?? '此画布暂无历史目视观察记录。',
                  style: TextStyle(fontSize: 12.5, height: 1.45, color: chrome.ink),
                ),
              if (nat != null && nat.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '原尺寸 1:1 复核：$nat',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: chrome.inkMuted,
                  ),
                ),
              ],
              if (userNote != null && userNote.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '我的个人复核备注：$userNote',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: chrome.statusWired,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReferenceImageCard extends StatelessWidget {
  const _ReferenceImageCard({
    required this.state,
    required this.capture,
  });

  final StudioDeskState state;
  final CompareCapture capture;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final b = state.board;
    final size = Size(b.width, b.height);
    final frameUrl = Uri.base
        .resolve('/frames/${b.key}.png?v=${state.framesCacheBust}')
        .toString();

    return FittedBox(
      fit: BoxFit.contain,
      child: Container(
        width: size.width,
        height: size.height,
        decoration: BoxDecoration(
          color: chrome.panelElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: chrome.borderStrong),
        ),
        clipBehavior: Clip.antiAlias,
        child: capture.isCurrentBoardFrame
            ? Image.network(
                frameUrl,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => _missingPlaceholder(
                  chrome,
                  capture.title,
                  '当前画布 ${b.key}.png 正在后台批处理渲染或尚未生成',
                ),
              )
            : Image.asset(
                capture.assetPath!,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => _missingPlaceholder(
                  chrome,
                  capture.title,
                  '未打包 ${capture.assetPath}',
                ),
              ),
      ),
    );
  }

  Widget _missingPlaceholder(
    StudioChromeColors chrome,
    String title,
    String detail,
  ) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.image_not_supported_outlined,
            size: 36,
            color: chrome.inkSubtle,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: chrome.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: chrome.inkMuted),
          ),
        ],
      ),
    ),
  );
}

class _CaptureChip extends StatelessWidget {
  const _CaptureChip({
    required this.chrome,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final StudioChromeColors chrome;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? chrome.accentSoft : chrome.panelElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(
          color: selected ? chrome.accent.withValues(alpha: 0.6) : chrome.border,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? chrome.accent : chrome.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    super.key,
    required this.chrome,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final StudioChromeColors chrome;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? chrome.accentBg : chrome.panelElevated,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : chrome.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _RightHalfClipper extends CustomClipper<Rect> {
  const _RightHalfClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    size.width * fraction,
    0,
    size.width * (1 - fraction),
    size.height,
  );

  @override
  bool shouldReclip(_RightHalfClipper old) => old.fraction != fraction;
}
