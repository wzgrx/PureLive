import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

import 'atlas.dart';
import 'studio_theme.dart';

/// Live interactive single-device stage rendering any of the 10,650 real
/// PureLive 6.4 boards via [SurfaceFrame64] with full navigation, ZONES drag
/// customization, and 6-zone live room editing.
class StudioLiveStage extends StatelessWidget {
  const StudioLiveStage({
    super.key,
    required this.state,
    required this.onOpenOverlays,
    required this.onOpenInspect,
  });

  final StudioDeskState state;
  final VoidCallback onOpenOverlays;
  final VoidCallback onOpenInspect;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final b = state.board;
    final obs = state.atlas.review.observations[b.key];

    return DecoratedBox(
      decoration: BoxDecoration(color: chrome.canvasBg),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _DotGridPainter(chrome.canvasDot)),
          Column(
            children: [
              _LiveRibbon(
                state: state,
                onOpenOverlays: onOpenOverlays,
                onOpenInspect: onOpenInspect,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final frame = LiveSurfaceFrame(
                        state: state,
                        spec: b,
                        usePrimaryKeys: true,
                      );
                      if (state.zoom == 0) {
                        return Center(
                          child: FittedBox(fit: BoxFit.contain, child: frame),
                        );
                      }
                      final w = (b.width + 16) * state.zoom;
                      final h = (b.height + 16) * state.zoom;
                      return SingleChildScrollView(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: w < constraints.maxWidth
                                ? constraints.maxWidth
                                : w,
                            height: h < constraints.maxHeight
                                ? constraints.maxHeight
                                : h,
                            child: Center(
                              child: SizedBox(
                                width: w,
                                height: h,
                                child: FittedBox(child: frame),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: chrome.panel.withValues(alpha: 0.9),
                  border: Border(top: BorderSide(color: chrome.border)),
                ),
                child: Row(
                  children: [
                    Text(
                      '#${state.boardIndex + 1} / ${state.atlas.boards.length}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: chrome.accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        obs != null && obs.isNotEmpty
                            ? '${state.statusNote}  ·  审阅记录：$obs'
                            : state.statusNote,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: chrome.inkMuted),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Text(
                          b.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 0.2,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: chrome.inkSubtle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveRibbon extends StatelessWidget {
  const _LiveRibbon({
    required this.state,
    required this.onOpenOverlays,
    required this.onOpenInspect,
  });

  final StudioDeskState state;
  final VoidCallback onOpenOverlays;
  final VoidCallback onOpenInspect;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final b = state.board;
    final canZones = supportsIndividual64(b);
    final canRoom = state.supportsRoomEditor;

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: chrome.panel.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: chrome.border)),
      ),
      child: Row(
        children: [
          if (state.trail.isNotEmpty) ...[
            _ActionPill(
              key: const ValueKey('ribbon-back'),
              chrome: chrome,
              icon: Icons.arrow_back_rounded,
              label: '返回 (${state.trail.length})',
              accent: true,
              onTap: state.goBack,
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${b.title} · ${b.label}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: chrome.ink,
                    ),
                  ),
                  TextSpan(
                    text:
                        '  ${clients64[b.profile] ?? b.profile} ${b.width.toInt()}×${b.height.toInt()}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: chrome.inkMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
                  if (canZones) ...[
                    _ActionPill(
                      key: const ValueKey('ribbon-zones'),
                      chrome: chrome,
                      icon: Icons.dashboard_customize_outlined,
                      label: '区域布局',
                      accent: true,
                      onTap: state.triggerZoneEditor,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (canRoom) ...[
                    _ActionPill(
                      key: const ValueKey('ribbon-room-edit'),
                      chrome: chrome,
                      icon: Icons.tune_rounded,
                      label: '直播间 6 区',
                      accent: true,
                      onTap: state.triggerRoomEditor,
                    ),
                    const SizedBox(width: 6),
                  ],
                  _ActionPill(
                    key: const ValueKey('live-native-inspect'),
                    chrome: chrome,
                    icon: Icons.zoom_in_map_rounded,
                    label: '1:1 原尺寸精看',
                    onTap: onOpenInspect,
                  ),
                  const SizedBox(width: 6),
                  _ActionPill(
                    key: const ValueKey('ribbon-overlays'),
                    chrome: chrome,
                    icon: Icons.layers_outlined,
                    label: '${tools64.length} 浮层',
                    onTap: onOpenOverlays,
                  ),
                  const SizedBox(width: 6),
                  _MiniIconBtn(
                    chrome: chrome,
                    tooltip: '上一张画布',
                    icon: Icons.chevron_left_rounded,
                    onTap: () => state.move(-1),
                  ),
                  _MiniIconBtn(
                    chrome: chrome,
                    tooltip: '下一张画布',
                    icon: Icons.chevron_right_rounded,
                    onTap: () => state.move(1),
                  ),
                  const SizedBox(width: 4),
                  _MiniIconBtn(
                    chrome: chrome,
                    tooltip: '缩小',
                    icon: Icons.remove_rounded,
                    onTap: () => state.setZoom(
                      state.zoom == 0 ? 0.85 : state.zoom - 0.1,
                    ),
                  ),
                  InkWell(
                    onTap: () => state.setZoom(0),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 4,
                      ),
                      child: Text(
                        state.zoom == 0
                            ? '适应'
                            : '${(state.zoom * 100).round()}%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: chrome.accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  _MiniIconBtn(
                    chrome: chrome,
                    tooltip: '放大',
                    icon: Icons.add_rounded,
                    onTap: () => state.setZoom(
                      state.zoom == 0 ? 1.0 : state.zoom + 0.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 4-Screen Synchronized Live Matrix rendering 4 real interactive [SurfaceFrame64]
/// variants for the active UI identity simultaneously.
class StudioMatrixView extends StatelessWidget {
  const StudioMatrixView({super.key, required this.state});
  final StudioDeskState state;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final id = state.board.id;
    final atlas = state.atlas;

    final cells = <({
      String key,
      String caption,
      SurfaceSpec64 spec,
      StudioTone tone,
      double scale,
    })>[
      (
        key: 'matrix-phone-light',
        caption: 'Phone 393 · 浅色 1.0x',
        spec: atlas.variantForProfile(
          id,
          'android',
          fallbackSize: const Size(393, 852),
          fallbackDark: false,
        ),
        tone: StudioTone.light,
        scale: 1.0,
      ),
      (
        key: 'matrix-phone-oled',
        caption: 'Phone 393 · OLED 纯黑 1.0x',
        spec: atlas.variantForProfile(
          id,
          'androidDark',
          fallbackSize: const Size(393, 852),
          fallbackDark: true,
        ),
        tone: StudioTone.oled,
        scale: 1.0,
      ),
      (
        key: 'matrix-narrow-320',
        caption: 'Narrow 320 · 1.35x 压力态',
        spec: atlas.variantForProfile(
          id,
          'narrow',
          fallbackSize: const Size(320, 680),
          fallbackDark: false,
        ),
        tone: state.tone,
        scale: 1.35,
      ),
      (
        key: 'matrix-wide-tablet',
        caption: 'Tablet / Wide · 分栏自适应',
        spec: atlas.variantForProfile(
          id,
          'ipad',
          fallbackSize: const Size(1024, 768),
          fallbackDark: false,
        ),
        tone: state.tone,
        scale: 1.0,
      ),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(color: chrome.canvasBg),
      child: Column(
        children: [
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: chrome.panel,
              border: Border(bottom: BorderSide(color: chrome.border)),
            ),
            child: Row(
              children: [
                Text(
                  '4 屏同步矩阵 · ${state.board.title}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: chrome.ink,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '每个画框均为真实可交互 SurfaceFrame64，点右上“进单屏”可全尺寸精细编辑',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: chrome.inkMuted),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: LayoutBuilder(
                builder: (context, box) {
                  final cols = box.maxWidth >= 760 ? 2 : 1;
                  final rows = (cells.length / cols).ceil();
                  return Column(
                    children: [
                      for (int r = 0; r < rows; r++) ...[
                        if (r > 0) const SizedBox(height: 12),
                        Expanded(
                          child: Row(
                            children: [
                              for (int c = 0; c < cols; c++) ...[
                                if (c > 0) const SizedBox(width: 12),
                                Expanded(
                                  child: _MatrixCellCard(
                                    key: ValueKey(cells[r * cols + c].key),
                                    chrome: chrome,
                                    caption: cells[r * cols + c].caption,
                                    meta:
                                        '${cells[r * cols + c].spec.width.toInt()}×${cells[r * cols + c].spec.height.toInt()}',
                                    onExpand: () => state.select(
                                      cells[r * cols + c].spec,
                                      switchToLive: true,
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.contain,
                                      child: LiveSurfaceFrame(
                                        state: state,
                                        spec: cells[r * cols + c].spec,
                                        toneOverride: cells[r * cols + c].tone,
                                        fontScaleOverride:
                                            cells[r * cols + c].scale,
                                        usePrimaryKeys: false,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MatrixCellCard extends StatelessWidget {
  const _MatrixCellCard({
    super.key,
    required this.chrome,
    required this.caption,
    required this.meta,
    required this.onExpand,
    required this.child,
  });

  final StudioChromeColors chrome;
  final String caption;
  final String meta;
  final VoidCallback onExpand;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: chrome.panel.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$caption · $meta',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: chrome.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: onExpand,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.open_in_full_rounded, size: 12, color: chrome.accent),
                      const SizedBox(width: 4),
                      Text(
                        '进单屏',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: chrome.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(child: Center(child: child)),
        ],
      ),
    );
  }
}

/// Shared authentic device bezel wrapping [SurfaceFrame64] directly (no nested
/// conflicting [MaterialApp]) with full interaction, ZONES customization, and
/// optional simulated IME sheet.
class LiveSurfaceFrame extends StatelessWidget {
  const LiveSurfaceFrame({
    super.key,
    required this.state,
    required this.spec,
    this.toneOverride,
    this.fontScaleOverride,
    this.showBezel = true,
    this.usePrimaryKeys = false,
  });

  final StudioDeskState state;
  final SurfaceSpec64 spec;
  final StudioTone? toneOverride;
  final double? fontScaleOverride;
  final bool showBezel;
  final bool usePrimaryKeys;

  @override
  Widget build(BuildContext context) {
    final effectiveTone = toneOverride ?? state.tone;
    final effectiveScale = fontScaleOverride ?? state.fontScale;
    final imeHeight =
        usePrimaryKeys && state.simulateIme && !spec.tv && spec.height >= 480
            ? (spec.height * 0.32).clamp(160.0, 260.0)
            : 0.0;
    final dark = effectiveTone == StudioTone.original
        ? spec.dark
        : effectiveTone.frameTheme >= 2;
    final radius = spec.width < spec.height ? 26.0 : 12.0;

    final surface = SizedBox(
      width: spec.width,
      height: spec.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          SurfaceFrame64(
            key: ValueKey((
              spec.key,
              state.revision,
              effectiveTone.name,
              usePrimaryKeys,
            )),
            spec: spec,
            roomKey: usePrimaryKeys ? state.roomKey : null,
            theme: effectiveTone.frameTheme,
            highContrast: effectiveTone.isHighContrast,
            accent: state.customAccent,
            materiality: state.materiality,
            motionProfile: state.motionProfile,
            viewInsets: EdgeInsets.only(bottom: imeHeight),
            fontScale: effectiveScale,
            density: state.frameDensity,
            hand: state.leftHandArc,
            reduce: state.motionProfile == MotionProfile64.ink,
            fontFamily: 'StudioSans',
            image: (id) => AssetImage('samples/$id'),
            areaName: state.areaName,
            visit: state.visit,
            recordingSelection: state.visit.recording,
            onRecordingSelected: (i) => state.pendingRecording = i,
            channelPosition: state.channelPosition,
            onChannelPosition: (cursor) => state.channelPosition = cursor,
            followedAreas: state.followedAreas,
            onFollowedAreas: (next) => state.followedAreas = next,
            previewTool: usePrimaryKeys ? state.previewTool : null,
            entrySection: state.visit.recordTab ?? state.openingSection,
            onAction: state.command,
            editRequest: usePrimaryKeys ? state.editRequest : null,
            initial: (state.plans[state.scopeFor(spec)] as Map?) ?? const {},
            chrome: (state.plans['chrome:${spec.profile}'] as Map?) ?? const {},
            captionLayout:
                (state.plans['captions:${spec.profile}'] as Map?) ?? const {},
            onCaptionLayout: (v) => state.saveCaptionLayoutFor(spec, v),
            onChrome: (v) => state.saveChromeFor(spec, v),
            onSave: (v) => state.savePlanFor(spec, v),
            roomPlan: state.supportsRoomEditorFor(spec)
                ? RoomPlan.decode(state.plans[state.roomSlotFor(spec)])
                : null,
            onRoomSave: (p) => state.saveRoomPlanFor(spec, p),
          ),
          if (imeHeight > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: imeHeight,
              child: _SimulatedImeBar(dark: dark),
            ),
        ],
      ),
    );

    if (!showBezel) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: surface,
      );
    }

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF141821),
        borderRadius: BorderRadius.circular(radius + 6),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: surface,
      ),
    );
  }
}

class _SimulatedImeBar extends StatelessWidget {
  const _SimulatedImeBar({required this.dark});
  final bool dark;

  static const _rows = [
    ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'],
    ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'],
    ['Z', 'X', 'C', 'V', 'B', 'N', 'M'],
  ];

  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0xFF161922) : const Color(0xFFDDE2EC);
    final keyBg = dark ? const Color(0xFF282E3D) : const Color(0xFFFFFFFF);
    final fg = dark ? const Color(0xFFEFF3FA) : const Color(0xFF141821);
    return IgnorePointer(
      child: Container(
        color: bg,
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 18),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final row in _rows)
              Row(
                children: [
                  for (final ch in row)
                    Expanded(
                      child: Container(
                        height: 32,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: keyBg,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          ch,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: fg,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            Text(
              '模拟系统输入法键盘安全区',
              style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.72)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    super.key,
    required this.chrome,
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final StudioChromeColors chrome;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accent ? chrome.accentSoft : chrome.panelElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: accent
              ? chrome.accent.withValues(alpha: 0.55)
              : chrome.borderStrong,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: accent ? chrome.accent : chrome.inkMuted,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: accent ? chrome.accent : chrome.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  const _MiniIconBtn({
    required this.chrome,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final StudioChromeColors chrome;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(icon, size: 17, color: chrome.inkMuted),
        ),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const step = 22.0;
    for (double y = 12; y < size.height; y += step) {
      for (double x = 12; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.0, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGridPainter old) => old.color != color;
}
