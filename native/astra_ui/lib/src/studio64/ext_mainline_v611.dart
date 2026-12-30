import 'package:material_ui/material_ui.dart';

import '../design64/liquid_glass_surface64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'ext_blueprint64_compliance.dart';
import 'ext_mainline_v611_specs.dart';
import 'framework.dart' show SurfaceSpec64;

/// Pack 11 (`mainline_v611` — 5 identities / 20 stages / 60 boards) syncing
/// PureLive Studio 6.4 with `origin/master` v6.1.1+6102 (`413f5467c`).
Widget? buildExtMainlineV61164(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  final cfg = switch (spec.id) {
    'translation.pinned_settings' ||
    'translation.companion_host' ||
    'mini.translated_window' ||
    'translation.lease_isolation' ||
    'system.v611_qa_matrix' => pack11Specs64[spec.id],
    _ => null,
  };
  if (cfg == null) return null;
  return _MainlineV611Host64(
    key: ValueKey('${spec.id}::${spec.stage}'),
    spec: spec,
    config: cfg,
    onBack: onBack,
    onNavigate: onNavigate,
    onToast: onToast,
  );
}

class _MainlineV611Host64 extends StatefulWidget {
  const _MainlineV611Host64({
    super.key,
    required this.spec,
    required this.config,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final BpBoardSpec64 config;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_MainlineV611Host64> createState() => _MainlineV611Host64State();
}

class _MainlineV611Host64State extends State<_MainlineV611Host64> {
  static const _port = 18765;
  static const _pairingCodes = <String>[
    '482 917',
    '739 405',
    '618 294',
    '905 163',
  ];

  int _pairingCodeIdx = 0;
  bool _miniDanmakuOn = true;
  bool _miniTranslateOn = true;
  bool _miniVolumeOpen = false;
  bool _miniControlsVisible = true;
  int _pinnedModeIdx = 0;

  @override
  void initState() {
    super.initState();
    _syncInteractiveDefaults(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _MainlineV611Host64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage ||
        oldWidget.spec.id != widget.spec.id) {
      _syncInteractiveDefaults(widget.spec.stage);
    }
  }

  void _syncInteractiveDefaults(String stage) {
    _pairingCodeIdx = 0;
    _miniDanmakuOn = true;
    _miniTranslateOn = true;
    _miniVolumeOpen = stage == 'controls_avoid';
    _miniControlsVisible = stage != 'system_pip';
    _pinnedModeIdx = stage == 'cloud_byok' ? 1 : 0;
  }

  String? _onHeroAction(BpStageSpec64 st, int seq) {
    if (widget.spec.id == 'translation.companion_host') {
      setState(() => _pairingCodeIdx = seq % _pairingCodes.length);
      final code = _pairingCodes[_pairingCodeIdx];
      return '新 6 位一次性配对码：$code（5 分钟有效，旧码已立即作废）';
    }
    if (widget.spec.id == 'mini.translated_window') {
      setState(() => _miniTranslateOn = !_miniTranslateOn);
      return _miniTranslateOn ? '小窗翻译弹幕与迷你字幕已开启' : '小窗翻译弹幕与迷你字幕已关闭';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return BpSurfaceView64(
      spec: widget.spec,
      config: widget.config,
      onBack: widget.onBack,
      onNavigate: widget.onNavigate,
      onToast: widget.onToast,
      onActionTriggered: _onHeroAction,
      previewBuilder: (t, st) => _buildPreview(t, st),
    );
  }

  Widget? _buildPreview(PureLiveTokens64 t, BpStageSpec64 st) {
    return switch (widget.spec.id) {
      'translation.pinned_settings' => _buildPinnedPreview(t, st),
      'translation.companion_host' => _buildCompanionPreview(t, st),
      'mini.translated_window' => _buildMiniWindowPreview(t, st),
      'translation.lease_isolation' => _buildLeasePreview(t, st),
      'system.v611_qa_matrix' => _buildQaPreview(t, st),
      _ => null,
    };
  }

  Widget _buildPinnedPreview(PureLiveTokens64 t, BpStageSpec64 st) {
    final isWideViewport = widget.spec.width >= 760;
    final wantsWideSplit = st.id == 'wide_split' || isWideViewport;
    final previewBox = DecoratedBox(
      decoration: ShapeDecoration(
        color: const Color(0xFF0E1420),
        shape: SurfaceScale64.squircle(
          12,
          side: BorderSide(color: t.accent.withValues(alpha: 0.42)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                bpPill64(
                  t,
                  wantsWideSplit
                      ? (isWideViewport ? '348px 左固预览' : '宽屏 348px 左固示意')
                      : '顶部固定实时预览',
                  t.accent,
                ),
                const Text(
                  '18 ms · 实时同步',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xFF64D69A),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: bpTabular64,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: const Color(0xB8090D16),
                shape: SurfaceScale64.squircle(8),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Column(
                  children: [
                    Text(
                      '今晚决赛加时赛马上开始，全员准备！',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Finals overtime starting now, everyone get ready!',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Color(0xD1FFFFFF), fontSize: 10.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    const modes = ['本机离线 · Hy-MT3', '云端 API · BYOK', '局域网主机 · $_port'];
    final modeBar = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (idx, label) in modes.indexed)
          ChoiceChip(
            key: ValueKey('v611-mode-$idx'),
            selected: _pinnedModeIdx == idx,
            showCheckmark: false,
            label: Text(label, style: const TextStyle(fontSize: 11.5)),
            onSelected: (_) => setState(() => _pinnedModeIdx = idx),
          ),
      ],
    );

    if (isWideViewport && wantsWideSplit) {
      return bpCard64(
        t,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 348, child: previewBox),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '独立滚动配置区 · 拖动滑块左侧 348px 预览常驻不动',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  modeBar,
                ],
              ),
            ),
          ],
        ),
      );
    }

    return bpCard64(
      t,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (st.id == 'wide_split') ...[
            Text(
              '窄屏自动保持顶固布局（平板/桌面 >=760px 切为 348px 左固双栏）',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: t.accent,
              ),
            ),
            const SizedBox(height: 6),
          ],
          previewBox,
          const SizedBox(height: 8),
          modeBar,
        ],
      ),
    );
  }

  Widget _buildCompanionPreview(PureLiveTokens64 t, BpStageSpec64 st) {
    final isTls = st.id == 'tls_pinned_pair';
    final isErr = st.id == 'pairing_error_401';
    final isLan = st.id == 'lan_http_warn';
    final badgeColor = isErr
        ? t.danger
        : isLan
        ? t.warning
        : isTls
        ? t.success
        : t.accent;
    final endpoint = isTls
        ? 'https://192.168.1.10:$_port'
        : isLan
        ? 'http://0.0.0.0:$_port (LAN 明文)'
        : 'http://127.0.0.1:$_port';
    final code = _pairingCodes[_pairingCodeIdx];
    return bpCard64(
      t,
      borderColor: badgeColor.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  endpoint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                    fontFeatures: bpTabular64,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              bpPill64(
                t,
                isErr
                    ? 'HTTP 401 / 429'
                    : isTls
                    ? 'SHA-256 已锁'
                    : '6 位一次性码',
                badgeColor,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                key: const ValueKey('companion-pair-code-chip'),
                borderRadius: BorderRadius.circular(9),
                onTap: () {
                  setState(() {
                    _pairingCodeIdx = (_pairingCodeIdx + 1) % _pairingCodes.length;
                  });
                  widget.onToast('已轮换 6 位配对码：${_pairingCodes[_pairingCodeIdx]}');
                },
                child: bpPill64(t, '配对码 $code · 点击轮换', t.accent),
              ),
              bpPill64(t, 'GET /v1/speech 16kHz WS · 1 路', t.success),
              bpPill64(
                t,
                isTls ? 'TLS 握手 31 ms' : 'POST /v1/translate <=16 句',
                badgeColor,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniWindowPreview(PureLiveTokens64 t, BpStageSpec64 st) {
    final compact = st.id == 'compact_240';
    final sysPip = st.id == 'system_pip';
    final showControls = !sysPip && _miniControlsVisible;
    final bottomInset = !showControls
        ? 6.0
        : (_miniVolumeOpen ? 44.0 : 32.0);
    return bpCard64(
      t,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: compact ? 228 : 340),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: const Color(0xFF0A101B),
                shape: SurfaceScale64.squircle(
                  12,
                  side: BorderSide(
                    color: const Color(0xFF5B93F5).withValues(alpha: 0.55),
                    width: 1.2,
                  ),
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_miniDanmakuOn)
                    Positioned(
                      left: 8,
                      top: 7,
                      right: 8,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.fiber_manual_record_rounded,
                            size: 9,
                            color: Color(0xFFEF4444),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _miniTranslateOn
                                  ? '译 · 原：太强了这波操作 · Insane clutch play!'
                                  : '原文：Insane clutch play!',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_miniTranslateOn)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOutCubic,
                      left: 8,
                      right: 8,
                      bottom: bottomInset,
                      child: Center(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: const Color(0xB8080C14),
                            shape: SurfaceScale64.squircle(
                              8,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.16),
                                width: 0.5,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 6 : 8,
                              vertical: compact ? 3 : 4,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '正在推进高地，注意左侧视野',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: compact ? 10.5 : 11.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.22,
                                  ),
                                ),
                                if (!compact) ...[
                                  const SizedBox(height: 1),
                                  const Text(
                                    'Pushing high ground, watch left flank',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Color(0xD1FFFFFF),
                                      fontSize: 10,
                                      height: 1.22,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (showControls)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      right: 6,
                      child: Row(
                        children: [
                          _miniToggleChip(
                            key: const ValueKey('mini-danmaku-chip'),
                            label: _miniDanmakuOn ? '弹幕开' : '弹幕关',
                            active: _miniDanmakuOn,
                            onTap: () => setState(
                              () => _miniDanmakuOn = !_miniDanmakuOn,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _miniToggleChip(
                            key: const ValueKey('mini-translate-chip'),
                            label: _miniTranslateOn ? '翻译开' : '翻译关',
                            active: _miniTranslateOn,
                            onTap: () => setState(
                              () => _miniTranslateOn = !_miniTranslateOn,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _miniToggleChip(
                                key: const ValueKey('mini-volume-chip'),
                                label: _miniVolumeOpen ? '音量 72% · 44dp' : '音量',
                                active: _miniVolumeOpen,
                                onTap: () => setState(
                                  () => _miniVolumeOpen = !_miniVolumeOpen,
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
        ),
      ),
    );
  }

  Widget _buildLeasePreview(PureLiveTokens64 t, BpStageSpec64 st) {
    final pills = switch (st.id) {
      'pip_handoff' => [
        ('RoomRuntime 移交', t.accent),
        ('Overlay/PiP 活跃保活', t.success),
        ('FloatingRoom.claim 0 重建', t.accent),
      ],
      'cross_room_guard' => [
        ('roomAttachEpoch +1', t.success),
        ('roomKey + sourceText 双验', t.accent),
        ('YT 重复 11,206 -> 0', t.success),
      ],
      'srt_pts_zero' => [
        ('首包 PTS 归零', t.accent),
        ('.bilingual.srt 00:00:00', t.success),
        ('冷启「生成字幕」立显', t.accent),
      ],
      _ => [
        ('RoomRuntime (Owner A)', t.accent),
        ('PlayerView (Owner B)', t.success),
        ('FIFO 串行按 Owner 计数', t.accent),
      ],
    };
    return bpCard64(
      t,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [for (final p in pills) bpPill64(t, p.$1, p.$2)],
      ),
    );
  }

  Widget _buildQaPreview(PureLiveTokens64 t, BpStageSpec64 st) {
    final summary = switch (st.id) {
      'qa_space_313b' =>
        '主线 313,128,816,000 空间 (1,015 任务 / 7,262 对) <-> 6.4 32,000 票据 (8,548 对 / 62 锚点)',
      'soak_telemetry' =>
        '30m 混合长稳：单 PID 30/30 采样 0 崩 · PSS -146.0 MB · 峰值温度 39.7°C · 2,424 弹幕',
      'fixes_16' =>
        '16/16 真机缺陷闭环：P0 4 项（跨房串味/YT去重/TLS/竞态）+ P1/P2 12 项全清零',
      _ =>
        'Redmi ARM64 / Win / Linux 实跑通过 · ARMv7 / TV / Apple 诚实标注 [未实测]',
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: LiquidGlassSurface64(
        borderRadius: 12,
        useSquircle: true,
        tintColor: t.accentSoft,
        borderColor: t.accent.withValues(alpha: 0.4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Text(
            summary,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: t.onAccentSoft,
              fontFeatures: bpTabular64,
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniToggleChip({
    required Key key,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Material(
      color: active ? const Color(0xFF5B93F5) : const Color(0x99121826),
      shape: SurfaceScale64.squircle(
        8,
        side: BorderSide(
          color: Colors.white.withValues(alpha: active ? 0.45 : 0.18),
          width: 0.6,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              fontFeatures: bpTabular64,
            ),
          ),
        ),
      ),
    );
  }
}
