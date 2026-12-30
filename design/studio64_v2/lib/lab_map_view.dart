import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

import 'motion_workbench_view.dart';
import 'parity_matrix_view.dart';
import 'studio_theme.dart';

/// Combined 6.4 Component Lab & Source/WCAG Map View.
class StudioLabMapView extends StatefulWidget {
  const StudioLabMapView({super.key, required this.state});
  final StudioDeskState state;

  @override
  State<StudioLabMapView> createState() => _StudioLabMapViewState();
}

class _StudioLabMapViewState extends State<StudioLabMapView> {
  int _subTab = 0; // 0 = 6.4 Lab, 1 = Code Map & Inventory
  int _underlineTab = 0;
  int _capsuleTab = 0;
  int _downloadPct = 84;
  int _viewerRaw = 9988;
  bool _overVideoGuard = false;
  bool _failNextAsync = false;

  String get _viewerFormatted => _viewerRaw >= 10000
      ? '${(_viewerRaw / 10000).toStringAsFixed(1)}万'
      : _formatComma(_viewerRaw);

  static String _formatComma(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final chrome = state.chrome;

    return ColoredBox(
      color: chrome.canvasBg,
      child: Column(
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: chrome.panel,
              border: Border(bottom: BorderSide(color: chrome.border)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _SubTabButton(
                    key: const ValueKey('lab-tab-components'),
                    chrome: chrome,
                    label: '6.4 组件实验室',
                    selected: _subTab == 0,
                    onTap: () => setState(() => _subTab = 0),
                  ),
                  const SizedBox(width: 6),
                  _SubTabButton(
                    key: const ValueKey('lab-tab-motion'),
                    chrome: chrome,
                    label: '动效时间轴与配置导出',
                    selected: _subTab == 1,
                    onTap: () => setState(() => _subTab = 1),
                  ),
                  const SizedBox(width: 6),
                  _SubTabButton(
                    key: const ValueKey('lab-tab-parity'),
                    chrome: chrome,
                    label:
                        '多端与 ${((state.atlas.parity['github_census'] as Map?)?['range'] ?? '#1-#365')} 台账',
                    selected: _subTab == 2,
                    onTap: () => setState(() => _subTab = 2),
                  ),
                  const SizedBox(width: 6),
                  _SubTabButton(
                    key: const ValueKey('lab-tab-codemap'),
                    chrome: chrome,
                    label: '源码地图与 WCAG AA',
                    selected: _subTab == 3,
                    onTap: () => setState(() => _subTab = 3),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: switch (_subTab) {
              0 => _buildLab(context, state),
              1 => MotionWorkbenchView(state: state),
              2 => ParityMatrixView(state: state),
              _ => _buildCodeMap(context, state),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildLab(BuildContext context, StudioDeskState state) {
    final interaction = InteractionConfigData64(
      leftHandArc: state.leftHandArc,
      densityMode: state.density,
      motionProfile: state.motionProfile,
      materiality: state.materiality,
      reducedMotion: state.motionProfile == MotionProfile64.ink,
      hapticsEnabled: false,
    );
    return PureLiveAppShell64(
      brightness: state.effectiveBrightness,
      accent: state.effectiveAccent,
      oled: state.tone == StudioTone.oled,
      highContrast: state.tone.isHighContrast,
      fontFamily: 'StudioSans',
      interaction: interaction,
      child: Builder(
        builder: (ctx) {
          final tokens = PureLiveTokens64.of(ctx);
          final cfg = InteractionConfig64.of(ctx);
          final bitrate =
              '${(8.2 + (_downloadPct % 17) * 0.24).toStringAsFixed(2)} Mbps';
          return ColoredBox(
            color: tokens.canvas,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _labCard(
                          tokens,
                          'NumberFlow64 · RTL 位权滚轮与单位稳态切换',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 24,
                                runSpacing: 12,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '模型下载进度',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                      NumberFlow64(
                                        key: const ValueKey(
                                          'lab-numberflow-pct',
                                        ),
                                        text: '$_downloadPct%',
                                        numericValue: _downloadPct.toDouble(),
                                        throttle: Duration.zero,
                                        style: TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '实时在线观众',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                      NumberFlow64(
                                        key: const ValueKey(
                                          'lab-numberflow-viewers',
                                        ),
                                        text: _viewerFormatted,
                                        numericValue: _viewerRaw.toDouble(),
                                        throttle: Duration.zero,
                                        style: TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.accent,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '码率 HUD',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                      NumberFlow64(
                                        text: bitrate,
                                        throttle: Duration.zero,
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w600,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton(
                                    key: const ValueKey('lab-nf-step'),
                                    onPressed: () => setState(() {
                                      _downloadPct = _downloadPct >= 100
                                          ? 68
                                          : _downloadPct + 1;
                                    }),
                                    child: const Text('进度 +1%'),
                                  ),
                                  OutlinedButton(
                                    key: const ValueKey('lab-nf-carry'),
                                    onPressed: () => setState(() {
                                      _downloadPct =
                                          _downloadPct == 100 ? 99 : 100;
                                    }),
                                    child: const Text('99 <-> 100 进位'),
                                  ),
                                  OutlinedButton(
                                    key: const ValueKey('lab-nf-unit'),
                                    onPressed: () => setState(() {
                                      _viewerRaw =
                                          _viewerRaw >= 10000 ? 9988 : 10420;
                                    }),
                                    child: const Text('9,988 <-> 1.0万'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _labCard(
                          tokens,
                          'LiquidGlassSurface64 · 光学液态玻璃与视频层静态保护',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: SizedBox(
                                  height: 136,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      const DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [
                                              Color(0xFF132D58),
                                              Color(0xFF2860B8),
                                              Color(0xFF0E7490),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Center(
                                        child: LiquidGlassSurface64(
                                          borderRadius: 24,
                                          overVideo: _overVideoGuard,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 20,
                                              vertical: 12,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.auto_awesome_rounded,
                                                  size: 18,
                                                  color: tokens.accent,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  '${cfg.materiality.label}${_overVideoGuard ? " · 视频层静态保护" : " · 双高光超椭圆"}',
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: tokens.ink,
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
                              ),
                              const SizedBox(height: 8),
                              SwitchListTile.adaptive(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: const Text('模拟视频叠层保护 (overVideo)'),
                                subtitle: const Text(
                                  '强制静态光学填充，禁止视频层实时模糊拖垮帧率',
                                ),
                                value: _overVideoGuard,
                                onChanged: (v) =>
                                    setState(() => _overVideoGuard = v),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _labCard(
                          tokens,
                          'SingleCursorTabBar64 · 单游标物理弹簧',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SingleCursorTabBar64(
                                style: CursorBarStyle64.underline,
                                selectedIndex: _underlineTab,
                                onSelect: (i) =>
                                    setState(() => _underlineTab = i),
                                items: const [
                                  CursorTabItem64(
                                    id: 'live',
                                    label: '已开播',
                                    badgeCount: 12,
                                  ),
                                  CursorTabItem64(
                                    id: 'rec',
                                    label: '录播',
                                    badgeCount: 3,
                                  ),
                                  CursorTabItem64(
                                    id: 'off',
                                    label: '未开播',
                                    badgeCount: 8,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              SingleCursorTabBar64(
                                style: CursorBarStyle64.capsule,
                                expandSlots: true,
                                selectedIndex: _capsuleTab,
                                onSelect: (i) =>
                                    setState(() => _capsuleTab = i),
                                items: const [
                                  CursorTabItem64(
                                    id: 'glass',
                                    label: '液体玻璃',
                                    icon: Icons.blur_on_rounded,
                                  ),
                                  CursorTabItem64(
                                    id: 'frosted',
                                    label: '静态磨砂',
                                    icon: Icons.layers_outlined,
                                  ),
                                  CursorTabItem64(
                                    id: 'solid',
                                    label: '纯色高对比',
                                    icon: Icons.contrast_rounded,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _labCard(
                          tokens,
                          'AsyncActionButton64 · CopyActionButton64 · FeedbackIslandHost64',
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              AsyncActionButton64(
                                icon: Icons.sync_rounded,
                                label: '检查更新',
                                busyLabel: '检测中',
                                doneLabel: '已是最新',
                                errorLabel: '网络超时',
                                doneFeedback: 'PureLive 6.4.0 已是最新版本',
                                errorFeedback: '连接检查失败，请重试',
                                onAction: () async {
                                  await Future<void>.delayed(
                                    const Duration(milliseconds: 480),
                                  );
                                  if (!mounted) return false;
                                  final fail = _failNextAsync;
                                  setState(
                                    () => _failNextAsync = !_failNextAsync,
                                  );
                                  return !fail;
                                },
                              ),
                              const CopyActionButton64(
                                text: 'https://live.bilibili.com/21452505',
                                label: '复制拉流链接',
                                copiedLabel: '已复制链接',
                                feedbackMessage: '已复制直播间链接到剪贴板',
                              ),
                              TactilePressable64(
                                onTap: () => FeedbackIslandHost64.show(
                                  ctx,
                                  '零涟漪 0.95 物理按压回弹',
                                  tone: FeedbackTone64.success,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.surfaceSecondary,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: tokens.hairline,
                                      width: tokens.borderWidth,
                                    ),
                                  ),
                                  child: Text(
                                    'TactilePressable64',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.ink,
                                    ),
                                  ),
                                ),
                              ),
                              const InkSkeleton64(
                                width: 88,
                                height: 34,
                                radius: 10,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _labCard(PureLiveTokens64 tokens, String title, Widget child) {
    return Material(
      color: tokens.surface,
      shape: SurfaceScale64.squircle(16).copyWith(
        side: BorderSide(color: tokens.hairline, width: tokens.borderWidth),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tokens.accent,
              ),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _buildCodeMap(BuildContext context, StudioDeskState state) {
    final chrome = state.chrome;
    final b = state.board;
    final tokens = PureLiveTokens64.resolve(
      brightness: state.effectiveBrightness,
      accent: state.effectiveAccent,
      oled: state.tone == StudioTone.oled,
      materiality: state.materiality,
      highContrast: state.tone.isHighContrast,
      television: b.tv,
    );
    final swatches = <(String, Color)>[
      ('canvas', tokens.canvas),
      ('surface', tokens.surface),
      ('surfaceSecondary', tokens.surfaceSecondary),
      ('ink', tokens.ink),
      ('inkMuted', tokens.inkMuted),
      ('accent', tokens.accent),
      ('hairline', tokens.hairline),
    ];
    final inkRatio = contrastRatio64(tokens.ink, tokens.canvas);
    final mutedRatio = contrastRatio64(tokens.inkMuted, tokens.surface);
    final accentRatio = contrastRatio64(tokens.onAccent, tokens.accent);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _panelCard(
                  chrome,
                  '当前画布源码与身份',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${b.title} · ${b.label}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: chrome.ink,
                            ),
                          ),
                          SelectableText(
                            b.key,
                            style: TextStyle(
                              fontSize: 12,
                              letterSpacing: 0.2,
                              fontFeatures: const [FontFeature.tabularFigures()],
                              color: chrome.accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              'native/astra_ui/lib/src/${b.studioSource}',
                              style: TextStyle(
                                fontSize: 12.5,
                                letterSpacing: 0.2,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                color: chrome.inkMuted,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => Clipboard.setData(
                              ClipboardData(
                                text:
                                    'native/astra_ui/lib/src/${b.studioSource}',
                              ),
                            ),
                            icon: const Icon(Icons.copy_rounded, size: 14),
                            label: const Text('复制路径'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _panelCard(
                  chrome,
                  '当前 6.4 语义令牌与 WCAG AA 实时对比度审计',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '正文 ${inkRatio.toStringAsFixed(2)}:1 · 次级 ${mutedRatio.toStringAsFixed(2)}:1 · 强调 ${accentRatio.toStringAsFixed(2)}:1',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: chrome.statusWired,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final s in swatches)
                            Container(
                              width: 158,
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: chrome.panelElevated,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: chrome.border),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: s.$2,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: chrome.borderStrong,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.$1,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: chrome.ink,
                                          ),
                                        ),
                                        Text(
                                          state.hexOf(s.$2),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            letterSpacing: 0.2,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                            color: chrome.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _panelCard(
                  chrome,
                  '全量 ${state.atlas.groups.length} 业务模块逐一设计巡检（${state.atlas.byEntry.length} 界面 · 已审 ${state.reviewedCount} / ${state.atlas.boards.length}）',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                height: 6,
                                color: chrome.panelElevated,
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: (state.reviewedCount /
                                          state.atlas.boards.length)
                                      .clamp(0.0, 1.0),
                                  child: Container(color: chrome.statusWired),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${((state.reviewedCount / state.atlas.boards.length) * 100).toStringAsFixed(1)}%',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: chrome.statusWired,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.tonalIcon(
                            key: const ValueKey('map-next-unreviewed'),
                            onPressed: () =>
                                state.jumpNextUnreviewed(respectGroupFilter: false),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                            icon: const Icon(
                              Icons.playlist_play_rounded,
                              size: 16,
                            ),
                            label: const Text(
                              '下一张待审',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final g in state.atlas.groups.entries)
                            () {
                              final total =
                                  state.atlas.boardCountByGroup[g.key] ?? 0;
                              final done = state.reviewedCountForGroup(g.key);
                              final ratio =
                                  total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
                              final complete = total > 0 && done >= total;
                              return InkWell(
                                key: ValueKey('group-progress-${g.key}'),
                                onTap: () {
                                  state.setGroupFilter(g.key);
                                  state.setStageMode(StudioStageMode.gallery);
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  width: 214,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: chrome.panelElevated,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: complete
                                          ? chrome.statusWired.withValues(
                                              alpha: 0.55,
                                            )
                                          : chrome.border,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              g.value,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: chrome.ink,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '$done/$total',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: complete
                                                  ? chrome.statusWired
                                                  : chrome.accent,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${state.atlas.entryCountByGroup[g.key] ?? 0} 界面 · ${(ratio * 100).round()}% 已审',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: chrome.inkMuted,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(999),
                                        child: Container(
                                          height: 4,
                                          color: chrome.panel,
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: ratio,
                                            child: Container(
                                              color: complete
                                                  ? chrome.statusWired
                                                  : chrome.accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }(),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _panelCard(StudioChromeColors chrome, String title, Widget child) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: chrome.panel,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: chrome.inkMuted,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _SubTabButton extends StatelessWidget {
  const _SubTabButton({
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
      color: selected ? chrome.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? chrome.accent : chrome.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}
