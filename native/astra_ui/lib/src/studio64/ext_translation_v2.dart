import 'package:material_ui/material_ui.dart';

import '../design64/async_action64.dart';
import '../design64/liquid_glass_surface64.dart';
import '../design64/number_flow64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

/// Layer-2 Studio 6.4 extension entrypoint for mainline `live_translate` 6.1+
/// 4-zone independent display controls, offline/cloud engine hub, dual-latency
/// live HUD, and multi-view live captions (`translation.zones4`,
/// `translation.engines_v2`, `translation.hud_dual`, `translation.multiview_cc`).
Widget? buildExtTranslationV264(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'translation.zones4' => _TranslationZones4View64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'translation.engines_v2' => _TranslationEnginesV2View64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'translation.hud_dual' => _TranslationHudDualView64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'translation.multiview_cc' => _TranslationMultiViewCc64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    _ => null,
  };
}

/// Independent display mode for each of the 4 PureLive 6.1+ translation zones.
enum TranslationZoneMode64 { sourceOnly, targetOnly, bilingual }

@immutable
final class TranslationZoneConfig64 {
  const TranslationZoneConfig64({
    this.mode = TranslationZoneMode64.bilingual,
    this.targetOnTop = true,
  });

  final TranslationZoneMode64 mode;
  final bool targetOnTop;

  String get summary => switch (mode) {
    TranslationZoneMode64.sourceOnly => '仅原文',
    TranslationZoneMode64.targetOnly => '仅译文',
    TranslationZoneMode64.bilingual =>
      targetOnTop ? '双语 · 译在上·原在下' : '双语 · 原在上·译在下',
  };

  TranslationZoneConfig64 copyWith({
    TranslationZoneMode64? mode,
    bool? targetOnTop,
  }) => TranslationZoneConfig64(
    mode: mode ?? this.mode,
    targetOnTop: targetOnTop ?? this.targetOnTop,
  );
}

Widget _trCard(
  BuildContext context, {
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  Color? color,
  Color? borderColor,
  double radius = SurfaceScale64.card,
}) {
  final tokens = PureLiveTokens64.of(context);
  final showTopRim =
      tokens.isDark &&
      !tokens.highContrast &&
      tokens.materiality != MaterialityTier64.solidContrast;
  return Material(
    color: color ?? tokens.surface,
    shape: SurfaceScale64.squircle(
      radius,
      side: BorderSide(
        color: borderColor ?? tokens.cardHairline,
        width: tokens.borderWidth,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: showTopRim
        ? Stack(
            children: [
              Padding(padding: padding, child: child),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 1,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: tokens.topSpecularRim),
                  ),
                ),
              ),
            ],
          )
        : Padding(padding: padding, child: child),
  );
}

Widget _trPill(
  BuildContext context,
  String text, {
  required Color foreground,
  required Color background,
  Color? borderColor,
  IconData? icon,
  Key? key,
}) {
  return DecoratedBox(
    key: key,
    decoration: ShapeDecoration(
      color: background,
      shape: SurfaceScale64.squircle(
        9,
        side: borderColor == null
            ? BorderSide.none
            : BorderSide(color: borderColor, width: 0.75),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13.5, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: foreground,
                height: 1.2,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _trHeader(
  BuildContext context, {
  required String title,
  required String subtitle,
  required VoidCallback onBack,
  List<Widget> actions = const [],
}) {
  final tokens = PureLiveTokens64.of(context);
  return DecoratedBox(
    decoration: BoxDecoration(
      color: tokens.surface,
      border: Border(
        bottom: BorderSide(color: tokens.hairline, width: tokens.borderWidth),
      ),
    ),
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 10, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: onBack,
              icon: Icon(Icons.arrow_back_rounded, color: tokens.ink),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                  ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    ),
  );
}

Widget _bilingualLines({
  required TranslationZoneConfig64 cfg,
  required String source,
  required String target,
  required Color primaryColor,
  required Color secondaryColor,
  double primarySize = 12.5,
  double secondarySize = 11.0,
  TextAlign align = TextAlign.center,
}) {
  if (cfg.mode == TranslationZoneMode64.sourceOnly) {
    return Text(
      source,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(
        color: primaryColor,
        fontSize: primarySize,
        fontWeight: FontWeight.w600,
      ),
    );
  }
  if (cfg.mode == TranslationZoneMode64.targetOnly) {
    return Text(
      target,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(
        color: primaryColor,
        fontSize: primarySize,
        fontWeight: FontWeight.w700,
      ),
    );
  }
  final first = cfg.targetOnTop ? target : source;
  final second = cfg.targetOnTop ? source : target;
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: align == TextAlign.start
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.center,
    children: [
      Text(
        first,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: TextStyle(
          color: primaryColor,
          fontSize: primarySize,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(
        second,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: TextStyle(
          color: secondaryColor,
          fontSize: secondarySize,
          fontWeight: FontWeight.w500,
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// 1. translation.zones4 — 四区独立显示与双语翻转控制台
// ---------------------------------------------------------------------------

class _TranslationZones4View64 extends StatefulWidget {
  const _TranslationZones4View64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_TranslationZones4View64> createState() =>
      _TranslationZones4View64State();
}

class _TranslationZones4View64State extends State<_TranslationZones4View64> {
  late final Map<String, TranslationZoneConfig64> _zones = {};

  void _syncFromStage(String stage) {
    final flipped = stage == 'flip';
    _zones
      ..['p_speech'] = TranslationZoneConfig64(
        mode: TranslationZoneMode64.bilingual,
        targetOnTop: !flipped,
      )
      ..['p_chat'] = const TranslationZoneConfig64(
        mode: TranslationZoneMode64.bilingual,
        targetOnTop: true,
      )
      ..['l_danmaku'] = const TranslationZoneConfig64(
        mode: TranslationZoneMode64.bilingual,
        targetOnTop: true,
      )
      ..['l_speech'] = TranslationZoneConfig64(
        mode: TranslationZoneMode64.bilingual,
        targetOnTop: !flipped,
      );
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _TranslationZones4View64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  static const _zoneSpecs = [
    ('p_speech', '1. 竖屏·主播语音字幕', '竖屏视频画面底部主播语音翻译'),
    ('p_chat', '2. 竖屏·底部聊天与SC', '竖屏下方弹幕列表与醒目留言卡片'),
    ('l_danmaku', '3. 横屏·顶部飞行弹幕', '横屏全屏画面顶部滚动双语弹幕'),
    ('l_speech', '4. 横屏·底部语音字幕', '横屏全屏底部主播语音转录字幕'),
  ];

  void _updateZone(String id, TranslationZoneConfig64 next) {
    setState(() => _zones[id] = next);
    final label = _zoneSpecs.firstWhere((e) => e.$1 == id).$2;
    widget.onToast('$label · ${next.summary}');
  }

  Widget _dualPreviewCard(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final pSpeech = _zones['p_speech']!;
    final pChat = _zones['p_chat']!;
    final lDanmaku = _zones['l_danmaku']!;
    final lSpeech = _zones['l_speech']!;

    final portraitMini = DecoratedBox(
      key: const ValueKey('z4-preview-portrait'),
      decoration: ShapeDecoration(
        color: tokens.surfaceSecondary,
        shape: SurfaceScale64.squircle(
          14,
          side: BorderSide(
            color: tokens.cardHairline,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 82),
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF10192D), Color(0xFF1C2944)],
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(13)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '竖屏预览 · 1区字幕',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white60, fontSize: 10.5),
                ),
                const SizedBox(height: 10),
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: const Color(0xCC0A0E16),
                    shape: SurfaceScale64.squircle(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: _bilingualLines(
                      cfg: pSpeech,
                      source: 'Look at the sunrise!',
                      target: '快看山顶的日出！',
                      primaryColor: Colors.white,
                      secondaryColor: Colors.white70,
                      primarySize: 11.5,
                      secondarySize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '2区聊天 · Kenji (SC ¥50)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.accent,
                  ),
                ),
                const SizedBox(height: 3),
                _bilingualLines(
                  cfg: pChat,
                  source: 'Amazing mountain view!',
                  target: '雪山风景太震撼了！',
                  primaryColor: tokens.ink,
                  secondaryColor: tokens.inkMuted,
                  primarySize: 11.5,
                  secondarySize: 10.5,
                  align: TextAlign.start,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final landscapeMini = DecoratedBox(
      key: const ValueKey('z4-preview-landscape'),
      decoration: ShapeDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0E1628), Color(0xFF1A2540), Color(0xFF0B101B)],
        ),
        shape: SurfaceScale64.squircle(
          14,
          side: BorderSide(
            color: tokens.cardHairline,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              '横屏全屏预览 · 3区飞行弹幕 + 4区语音字幕',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white60, fontSize: 10.5),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: const Color(0x9E0A0E16),
                  shape: SurfaceScale64.squircle(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: _bilingualLines(
                    cfg: lDanmaku,
                    source: 'GG! So crisp!',
                    target: '太精彩了，画质真清晰！',
                    primaryColor: const Color(0xFFAED5FF),
                    secondaryColor: Colors.white70,
                    primarySize: 11.5,
                    secondarySize: 10,
                    align: TextAlign.start,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: const Color(0xCC0A0E16),
                shape: SurfaceScale64.squircle(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: _bilingualLines(
                  cfg: lSpeech,
                  source: 'We reached the ridge!',
                  target: '我们已经登顶山脊！',
                  primaryColor: Colors.white,
                  secondaryColor: Colors.white70,
                  primarySize: 11.5,
                  secondarySize: 10,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return _trCard(
      context,
      child: LayoutBuilder(
        builder: (context, bounds) {
          if (bounds.maxWidth >= 520) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: portraitMini),
                const SizedBox(width: 10),
                Expanded(child: landscapeMini),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              portraitMini,
              const SizedBox(height: 10),
              landscapeMini,
            ],
          );
        },
      ),
    );
  }

  Widget _zoneControlCard(
    BuildContext context,
    String id,
    String title,
    String hint,
  ) {
    final tokens = PureLiveTokens64.of(context);
    final cfg = _zones[id]!;
    final modeItems = const [
      (TranslationZoneMode64.sourceOnly, 'source', '仅原文'),
      (TranslationZoneMode64.targetOnly, 'target', '仅译文'),
      (TranslationZoneMode64.bilingual, 'bilingual', '双语'),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _trCard(
        context,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
                _trPill(
                  context,
                  cfg.summary,
                  key: ValueKey('z4-$id-summary'),
                  foreground: tokens.onAccentSoft,
                  background: tokens.accentSoft,
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(hint, style: TextStyle(fontSize: 12, color: tokens.inkMuted)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final m in modeItems)
                  ChoiceChip(
                    key: ValueKey('z4-$id-${m.$2}'),
                    showCheckmark: false,
                    selected: cfg.mode == m.$1,
                    label: Text(
                      m.$3,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: cfg.mode == m.$1
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: cfg.mode == m.$1
                            ? tokens.onAccentSoft
                            : tokens.ink,
                      ),
                    ),
                    selectedColor: tokens.accentSoft,
                    backgroundColor: tokens.surfaceSecondary,
                    side: BorderSide(
                      color: cfg.mode == m.$1
                          ? tokens.accent
                          : tokens.cardHairline,
                      width: tokens.borderWidth,
                    ),
                    onSelected: (_) => _updateZone(id, cfg.copyWith(mode: m.$1)),
                  ),
                OutlinedButton.icon(
                  key: ValueKey('z4-$id-flip'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: cfg.mode == TranslationZoneMode64.bilingual
                        ? tokens.accent
                        : tokens.inkSubtle,
                    side: BorderSide(
                      color: cfg.mode == TranslationZoneMode64.bilingual
                          ? tokens.accent.withValues(alpha: 0.45)
                          : tokens.cardHairline,
                    ),
                    shape: SurfaceScale64.squircle(10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: cfg.mode == TranslationZoneMode64.bilingual
                      ? () => _updateZone(
                          id,
                          cfg.copyWith(targetOnTop: !cfg.targetOnTop),
                        )
                      : null,
                  icon: const Icon(Icons.swap_vert_rounded, size: 16),
                  label: Text(
                    cfg.targetOnTop ? '译在上·原在下' : '原在上·译在下',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Column(
        children: [
          _trHeader(
            context,
            title: '四区独立显示与双语翻转',
            subtitle: '竖屏语音/聊天 · 横屏弹幕/字幕独立配置',
            onBack: widget.onBack,
            actions: [
              TextButton(
                onPressed: () => widget.onNavigate('translation.engines_v2'),
                child: const Text('引擎中心'),
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                final wide = bounds.maxWidth >= 820;
                final preview = _dualPreviewCard(context);
                final controls = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final z in _zoneSpecs)
                      _zoneControlCard(context, z.$1, z.$2, z.$3),
                  ],
                );
                return ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 5, child: preview),
                          const SizedBox(width: 14),
                          Expanded(flex: 6, child: controls),
                        ],
                      )
                    else ...[
                      preview,
                      const SizedBox(height: 12),
                      controls,
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. translation.engines_v2 — 端侧离线与云端翻译引擎中心
// ---------------------------------------------------------------------------

final class _EngineOption64 {
  const _EngineOption64({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.latencyMs,
    required this.progressPct,
    required this.badge,
  });

  final String id;
  final String title;
  final String subtitle;
  final int latencyMs;
  final int progressPct;
  final String badge;
}

class _TranslationEnginesV2View64 extends StatefulWidget {
  const _TranslationEnginesV2View64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_TranslationEnginesV2View64> createState() =>
      _TranslationEnginesV2View64State();
}

class _TranslationEnginesV2View64State
    extends State<_TranslationEnginesV2View64> {
  late String _selectedId;
  late bool _offlineOnly;
  int _hymtProgress = 92;
  final Set<int> _enabledGates = {0, 1, 2, 3};

  void _syncFromStage(String stage) {
    _offlineOnly = stage == 'offline';
    _hymtProgress = _offlineOnly ? 92 : 100;
    _selectedId = _offlineOnly ? 'ml_kit' : 'hy_mt';
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _TranslationEnginesV2View64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  List<_EngineOption64> get _engines => [
    _EngineOption64(
      id: 'hy_mt',
      title: 'Hy-MT3 端侧神经翻译 (1.8B Q4 · Apache-2.0)',
      subtitle: '102 语种 · 魔搭高速直连 · 7B/30B-A3B 可经桌面 Companion 卸载',
      latencyMs: 112,
      progressPct: _hymtProgress,
      badge: _hymtProgress >= 100 ? 'Apache-2.0' : '下载中',
    ),
    const _EngineOption64(
      id: 'ml_kit',
      title: 'ML Kit / Apple 原生轻量离线翻译',
      subtitle: '~30 MB/语种轻量包 · 实测内存 911–968 MB · P50 46 ms',
      latencyMs: 46,
      progressPct: 100,
      badge: '已就绪',
    ),
    const _EngineOption64(
      id: 'sherpa',
      title: 'X-ASR 480ms / Peel Listen 1 / TinyASR v10',
      subtitle: 'Silero VAD v6.3 + TinyLID 78 语自动路由 + 11 语言包 (Rust FFI)',
      latencyMs: 18,
      progressPct: 100,
      badge: 'Cat 1 已就绪',
    ),
    const _EngineOption64(
      id: 'opencode_deepseek',
      title: 'BYOK 云端 (OpenCode Go DeepSeek 1214) / Companion',
      subtitle: '9 路独立语音预设 (百炼/Deepgram/Groq) + 局域网 18765 TLS 主机',
      latencyMs: 210,
      progressPct: 100,
      badge: 'Cat 3/4',
    ),
  ];

  static const _silenceGates = [
    'L1 RMS 能量门限',
    'L2 频谱平坦度',
    'L3 Silero VAD 置信度',
    'L4 N-Gram 复读拦截',
  ];

  _EngineOption64 get _current =>
      _engines.firstWhere((e) => e.id == _selectedId);

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final visibleEngines = _offlineOnly
        ? _engines.where((e) => e.id != 'opencode_deepseek').toList()
        : _engines;
    final active = _current;

    final heroMetrics = _trCard(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_offlineOnly) ...[
            DecoratedBox(
              key: const ValueKey('engine-offline-banner'),
              decoration: ShapeDecoration(
                color: tokens.success.withValues(
                  alpha: tokens.isDark ? 0.16 : 0.10,
                ),
                shape: SurfaceScale64.squircle(
                  10,
                  side: BorderSide(
                    color: tokens.success.withValues(alpha: 0.36),
                    width: tokens.borderWidth,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.offline_bolt_rounded,
                      size: 17,
                      color: tokens.success,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          final ready = visibleEngines
                              .where((e) => e.progressPct >= 100)
                              .length;
                          final total = visibleEngines.length;
                          final readyNames = visibleEngines
                              .where((e) => e.progressPct >= 100)
                              .map((e) => switch (e.id) {
                                'hy_mt' => 'Hy-MT3',
                                'ml_kit' => 'ML Kit',
                                _ => 'Sherpa/TinyASR',
                              })
                              .join(' / ');
                          return Text(
                            '端侧离线翻译模式 · 零云端调用 · $ready/$total 模型已就绪 ($readyNames)',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.ink,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '当前激活引擎',
                    style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    active.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '推理延迟',
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.inkMuted,
                        ),
                      ),
                      NumberFlow64(
                        text: '${active.latencyMs} ms',
                        throttle: Duration.zero,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: tokens.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '模型进度',
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.inkMuted,
                        ),
                      ),
                      NumberFlow64(
                        text: '${active.progressPct}%',
                        throttle: Duration.zero,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: tokens.accent,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: active.progressPct / 100.0,
            minHeight: 6,
            color: tokens.accent,
            backgroundColor: tokens.surfaceSecondary,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );

    final engineList = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                key: const ValueKey('engine-offline-filter'),
                selected: _offlineOnly,
                showCheckmark: false,
                avatar: Icon(
                  _offlineOnly
                      ? Icons.offline_bolt_rounded
                      : Icons.cloud_queue_rounded,
                  size: 15,
                  color: _offlineOnly ? tokens.success : tokens.inkMuted,
                ),
                label: Text(
                  _offlineOnly ? '仅端侧离线 (3)' : '全部引擎 (含云端 BYOK)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _offlineOnly ? tokens.onAccentSoft : tokens.ink,
                  ),
                ),
                selectedColor: tokens.accentSoft,
                backgroundColor: tokens.surfaceSecondary,
                onSelected: (v) {
                  setState(() {
                    _offlineOnly = v;
                    if (v && _selectedId == 'opencode_deepseek') {
                      _selectedId = 'ml_kit';
                    }
                  });
                  widget.onToast(v ? '已切换：仅显示端侧离线引擎' : '已切换：显示全部离线与云端引擎');
                },
              ),
            ],
          ),
        ),
        for (final eng in visibleEngines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: eng.id == _selectedId ? tokens.accentSoft : tokens.surface,
              shape: SurfaceScale64.squircle(
                14,
                side: BorderSide(
                  color: eng.id == _selectedId
                      ? tokens.accent
                      : tokens.cardHairline,
                  width: eng.id == _selectedId ? 1.4 : tokens.borderWidth,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('engine-card-${eng.id}'),
                onTap: () {
                  setState(() => _selectedId = eng.id);
                  widget.onToast('已切换翻译引擎 · ${eng.title}');
                },
                child: Padding(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            eng.id == _selectedId
                                ? Icons.check_circle_rounded
                                : Icons.memory_rounded,
                            size: 19,
                            color: eng.id == _selectedId
                                ? tokens.accent
                                : tokens.inkMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              eng.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: eng.id == _selectedId
                                    ? tokens.onAccentSoft
                                    : tokens.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _trPill(
                            context,
                            eng.badge,
                            foreground: eng.progressPct >= 100
                                ? tokens.success
                                : tokens.onAccentSoft,
                            background: eng.progressPct >= 100
                                ? tokens.success.withValues(
                                    alpha: tokens.isDark ? 0.14 : 0.09,
                                  )
                                : tokens.surfaceSecondary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${eng.subtitle} · 约 ${eng.latencyMs} ms',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    final guardCard = _trCard(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '4 层静音幻觉门控（防无声乱译）',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (i, label) in _silenceGates.indexed)
                FilterChip(
                  key: ValueKey('engine-gate-$i'),
                  selected: _enabledGates.contains(i),
                  label: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _enabledGates.contains(i)
                          ? tokens.onAccentSoft
                          : tokens.inkMuted,
                    ),
                  ),
                  selectedColor: tokens.accentSoft,
                  backgroundColor: tokens.surfaceSecondary,
                  onSelected: (v) {
                    setState(() {
                      if (v) {
                        _enabledGates.add(i);
                      } else {
                        _enabledGates.remove(i);
                      }
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            key: const ValueKey('engine-webdav-secret-badge'),
            decoration: ShapeDecoration(
              color: tokens.success.withValues(
                alpha: tokens.isDark ? 0.14 : 0.08,
              ),
              shape: SurfaceScale64.squircle(
                12,
                side: BorderSide(
                  color: tokens.success.withValues(alpha: 0.34),
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 18,
                    color: tokens.success,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'WebDAV 7 类敏感凭据自动剔除：同步备份永不上传 API 密钥、代理订阅 URL、Cookie、账号令牌、观看日志、配对码与私有术语密钥。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: tokens.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Column(
        children: [
          _trHeader(
            context,
            title: '端侧离线与云端翻译引擎中心',
            subtitle: 'HY-MT · ML Kit · Sherpa · DeepSeek BYOK',
            onBack: widget.onBack,
            actions: [
              AsyncActionButton64(
                key: const ValueKey('engine-check-btn'),
                icon: Icons.verified_outlined,
                label: '模型自检',
                doneLabel: '通过',
                reboundOnDone: true,
                doneResetDuration: const Duration(milliseconds: 800),
                backgroundColor: tokens.accentSoft,
                color: tokens.onAccentSoft,
                onAction: () async {
                  setState(() => _hymtProgress = 100);
                  widget.onToast('端侧模型自检通过 · 100% 就绪');
                  return true;
                },
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                final wide = bounds.maxWidth >= 820;
                return ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    heroMetrics,
                    const SizedBox(height: 12),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: engineList),
                          const SizedBox(width: 14),
                          Expanded(flex: 5, child: guardCard),
                        ],
                      )
                    else ...[
                      engineList,
                      const SizedBox(height: 4),
                      guardCard,
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. translation.hud_dual — 直播间双延迟 HUD 与 120Hz 聊天区
// ---------------------------------------------------------------------------

class _TranslationHudDualView64 extends StatefulWidget {
  const _TranslationHudDualView64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_TranslationHudDualView64> createState() =>
      _TranslationHudDualView64State();
}

class _TranslationHudDualView64State extends State<_TranslationHudDualView64> {
  late bool _targetOnTop;
  late bool _overVideoEmphasis;
  bool _captionSafeBottom = true;
  int _vpnMs = 38;
  int _translateMs = 165;

  void _syncFromStage(String stage) {
    _targetOnTop = stage != 'flip';
    _overVideoEmphasis = stage == 'overvideo';
    _vpnMs = _overVideoEmphasis ? 34 : 38;
    _translateMs = _overVideoEmphasis ? 148 : 165;
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _TranslationHudDualView64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  static const _messages = [
    ('Kenji', 'Good morning from Mt. Fuji!', '富士山早安！风景太棒了！'),
    ('Hana', 'Audio is super clear today.', '今天的收音非常清晰。'),
    ('Alex', 'Switching to 1080P60 smoothly.', '切到原画 60 帧丝滑无卡顿。'),
    ('Yuki', 'Subtitles synced with zero lag!', '实时字幕同步几乎零延迟！'),
  ];

  void _flipOrder() {
    setState(() => _targetOnTop = !_targetOnTop);
    widget.onToast(_targetOnTop ? '双语顺序 · 译在上·原在下' : '双语顺序 · 原在上·译在下');
  }

  void _pulseTelemetry() {
    setState(() {
      _vpnMs = _vpnMs == 38 ? 34 : 38;
      _translateMs = _translateMs == 165 ? 148 : 165;
    });
  }

  Widget _videoPane(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final cfg = TranslationZoneConfig64(
      mode: TranslationZoneMode64.bilingual,
      targetOnTop: _targetOnTop,
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0E1629), Color(0xFF1D2A48), Color(0xFF090D16)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: 8,
            left: 8,
            right: 10,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: '返回',
                  onPressed: widget.onBack,
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xA30B0F18),
                  ),
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                GestureDetector(
                  onTap: _pulseTelemetry,
                  child: LiquidGlassSurface64(
                    key: const ValueKey('dual-latency-hud'),
                    overVideo: true,
                    borderRadius: 12,
                    tintColor: const Color(0xCC0D111A),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: tokens.success,
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Text(
                              'VPN ',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 11.5,
                              ),
                            ),
                            NumberFlow64(
                              text: '${_vpnMs}ms',
                              throttle: Duration.zero,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 7),
                              child: Text(
                                '|',
                                style: TextStyle(color: Colors.white30),
                              ),
                            ),
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: tokens.accent,
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Text(
                              '翻译 ',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 11.5,
                              ),
                            ),
                            NumberFlow64(
                              text: '${_translateMs}ms',
                              throttle: Duration.zero,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_overVideoEmphasis)
            Positioned(
              top: 56,
              left: 12,
              right: 12,
              child: Center(
                child: LiquidGlassSurface64(
                  key: const ValueKey('hud-dual-overvideo-bar'),
                  overVideo: true,
                  borderRadius: 10,
                  tintColor: const Color(0xCC0A0E16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          '画面叠加校准 · 避开播控栏 · 82% 暗底',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        GestureDetector(
                          key: const ValueKey('hud-dual-pos-toggle'),
                          onTap: () => setState(
                            () => _captionSafeBottom = !_captionSafeBottom,
                          ),
                          child: _trPill(
                            context,
                            _captionSafeBottom ? '底部避让' : '中部悬浮',
                            foreground: Colors.white,
                            background: tokens.accent.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            bottom: _captionSafeBottom ? 12 : 42,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: LiquidGlassSurface64(
                  key: const ValueKey('hud-dual-caption-box'),
                  overVideo: true,
                  borderRadius: 12,
                  tintColor: const Color(0xD40A0E16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: _bilingualLines(
                      cfg: cfg,
                      source: 'Look at the golden sunrise across the snow ridge!',
                      target: '看，金色朝阳正越过雪山的山脊！',
                      primaryColor: Colors.white,
                      secondaryColor: Colors.white70,
                      primarySize: 13.5,
                      secondarySize: 11.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chatPane(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final cfg = TranslationZoneConfig64(
      mode: TranslationZoneMode64.bilingual,
      targetOnTop: _targetOnTop,
    );
    return Material(
      color: tokens.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '120Hz 双语聊天区',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _trPill(
                      context,
                      '120Hz',
                      foreground: tokens.success,
                      background: tokens.success.withValues(
                        alpha: tokens.isDark ? 0.14 : 0.09,
                      ),
                    ),
                  ],
                ),
                InkWell(
                  key: const ValueKey('hud-dual-flip-btn'),
                  onTap: _flipOrder,
                  child: _trPill(
                    context,
                    _targetOnTop ? '双语翻转 · 译在上' : '双语翻转 · 原在上',
                    icon: Icons.swap_vert_rounded,
                    foreground: tokens.onAccentSoft,
                    background: tokens.accentSoft,
                    borderColor: tokens.accent.withValues(alpha: 0.34),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: tokens.borderWidth, color: tokens.hairline),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _trCard(
                  context,
                  color: tokens.accentSoft,
                  borderColor: tokens.accent.withValues(alpha: 0.35),
                  padding: const EdgeInsets.all(11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '置顶 SC · ¥50 · Kenji',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: tokens.onAccentSoft,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      _bilingualLines(
                        cfg: cfg,
                        source: 'Thank you for streaming the Alps hike!',
                        target: '谢谢主播带我们云游阿尔卑斯徒步！',
                        primaryColor: tokens.ink,
                        secondaryColor: tokens.inkMuted,
                        primarySize: 13,
                        secondarySize: 11.5,
                        align: TextAlign.start,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final msg in _messages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          msg.$1,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.accent,
                          ),
                        ),
                        const SizedBox(height: 2),
                        _bilingualLines(
                          cfg: cfg,
                          source: msg.$2,
                          target: msg.$3,
                          primaryColor: tokens.ink,
                          secondaryColor: tokens.inkMuted,
                          primarySize: 13,
                          secondarySize: 11.5,
                          align: TextAlign.start,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Scaffold(
      backgroundColor: tokens.canvas,
      body: LayoutBuilder(
        builder: (context, bounds) {
          if (bounds.maxWidth >= 720) {
            return Row(
              children: [
                Expanded(child: _videoPane(context)),
                VerticalDivider(
                  width: 1,
                  thickness: tokens.borderWidth,
                  color: tokens.hairline,
                ),
                SizedBox(
                  width: (bounds.maxWidth * 0.36).clamp(300.0, 390.0),
                  child: _chatPane(context),
                ),
              ],
            );
          }
          final videoH = (bounds.maxHeight * (_overVideoEmphasis ? 0.45 : 0.38))
              .clamp(176.0, 290.0);
          return Column(
            children: [
              SizedBox(height: videoH, child: _videoPane(context)),
              Expanded(child: _chatPane(context)),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. translation.multiview_cc (Issue #363) — 多画面实时翻译字幕
// ---------------------------------------------------------------------------

class _TranslationMultiViewCc64 extends StatefulWidget {
  const _TranslationMultiViewCc64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_TranslationMultiViewCc64> createState() =>
      _TranslationMultiViewCc64State();
}

class _TranslationMultiViewCc64State extends State<_TranslationMultiViewCc64> {
  int _activeTile = 0;
  late bool _followSoloOnly;
  bool _allMuted = false;
  bool _mainPlusThree = false;

  void _syncFromStage(String stage) {
    // Enforce #363 single-audio-lease rule by default (activeSpeechLeaseCount <= 1).
    // `main` shows 2x2 grid with tile 1 active; `solo` shows 1+3 solo-focus layout
    // with tile 1 enlarged so both stages stay visually distinct & compliant.
    _followSoloOnly = true;
    _allMuted = false;
    _mainPlusThree = stage == 'solo';
    _activeTile = 0;
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _TranslationMultiViewCc64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  static const _tiles = [
    ('JP · Twitch Tokyo', 'Look at the neon rain.', '看霓虹雨夜的街头。'),
    ('EN · YouTube Alps', 'Clear sky on summit!', '山顶晴空万里！'),
    ('KR · CHZZK Seoul', 'Next song starts now.', '下一首歌马上开始。'),
    ('JP · SOOP Music', 'Thanks for listening!', '感谢大家的收听！'),
  ];

  Widget _tileBox(BuildContext context, int index) {
    final tokens = PureLiveTokens64.of(context);
    final active = !_allMuted && _activeTile == index;
    final showCaption = !_allMuted && (!_followSoloOnly || active);
    final info = _tiles[index];

    return Material(
      color: const Color(0xFF101624),
      shape: SurfaceScale64.squircle(
        12,
        side: BorderSide(
          color: active ? tokens.accent : const Color(0xFF283246),
          width: active ? 2.2 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('mvcc-tile-$index'),
        onTap: () {
          setState(() {
            _allMuted = false;
            _activeTile = index;
          });
          widget.onToast('已转移唯一语音租约至画面 ${index + 1} · ${info.$1}');
        },
        child: LayoutBuilder(
          builder: (context, box) {
            final tight = box.maxHeight < 130 || box.maxWidth < 190;
            final ultraCompact = box.maxHeight < 70;
            return Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF121A2E + index * 0x00040608),
                        const Color(0xFF0A0E17),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  left: 6,
                  right: 6,
                  child: Row(
                    children: [
                      _pxLikeBadge(
                        '${index + 1}${active ? ' · 独听' : ''}',
                        active ? tokens.accent : const Color(0xB80B0F18),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          info.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (active)
                        const Icon(
                          Icons.volume_up_rounded,
                          size: 16,
                          color: Color(0xFFAED5FF),
                        ),
                    ],
                  ),
                ),
                if (showCaption)
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: 6,
                    child: DecoratedBox(
                      key: ValueKey('mvcc-caption-$index'),
                      decoration: ShapeDecoration(
                        color: const Color(0xD0090D16),
                        shape: SurfaceScale64.squircle(
                          9,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.16),
                            width: 0.6,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: tight ? 6 : 9,
                          vertical: ultraCompact ? 2 : (tight ? 3 : 5),
                        ),
                        child: (tight || ultraCompact)
                            ? Text(
                                info.$3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: ultraCompact ? 10 : 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    info.$3,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    info.$2,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _pxLikeBadge(String label, Color bg) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: bg,
        shape: SurfaceScale64.squircle(7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Column(
        children: [
          _trHeader(
            context,
            title: '多画面实时翻译字幕 (#363)',
            subtitle: _allMuted
                ? '全部静音 · 语音租约已释放 (0 活跃字幕)'
                : _followSoloOnly
                ? '唯一声源租约 (<=1) · 仅当前独听画面出字幕'
                : '模拟对照模式 · 4 路同步字幕展示',
            onBack: widget.onBack,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  key: const ValueKey('mvcc-mode-toggle'),
                  selected: _followSoloOnly,
                  showCheckmark: false,
                  label: Text(
                    _followSoloOnly ? '唯一声源租约 (<=1)' : '模拟 4 路对照',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _followSoloOnly ? tokens.onAccentSoft : tokens.ink,
                    ),
                  ),
                  selectedColor: tokens.accentSoft,
                  backgroundColor: tokens.surfaceSecondary,
                  onSelected: (_) {
                    setState(() => _followSoloOnly = !_followSoloOnly);
                    widget.onToast(
                      _followSoloOnly
                          ? '已恢复：#363 唯一声源租约 (<=1)'
                          : '已切换：4 路模拟对照模式',
                    );
                  },
                ),
                FilterChip(
                  key: const ValueKey('mvcc-mute-all'),
                  selected: _allMuted,
                  showCheckmark: false,
                  label: Text(
                    _allMuted ? '已全静音 (0 租约)' : '全部静音撤字幕',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _allMuted ? tokens.danger : tokens.ink,
                    ),
                  ),
                  onSelected: (v) {
                    setState(() => _allMuted = v);
                    widget.onToast(v ? '已全部静音并自动撤销语音字幕租约' : '已恢复独听画面语音字幕');
                  },
                ),
                ChoiceChip(
                  key: const ValueKey('mvcc-layout-toggle'),
                  selected: _mainPlusThree,
                  showCheckmark: false,
                  label: Text(
                    _mainPlusThree ? '1+3 一主三辅' : '2×2 四宫格',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _mainPlusThree ? tokens.onAccentSoft : tokens.ink,
                    ),
                  ),
                  selectedColor: tokens.accentSoft,
                  backgroundColor: tokens.surfaceSecondary,
                  onSelected: (_) =>
                      setState(() => _mainPlusThree = !_mainPlusThree),
                ),
                if (_followSoloOnly)
                  _trPill(
                    context,
                    '独听已锁画面 ${_activeTile + 1} · 其余静音无字幕',
                    key: const ValueKey('mvcc-solo-banner'),
                    icon: Icons.hearing_rounded,
                    foreground: tokens.onAccentSoft,
                    background: tokens.accentSoft,
                    borderColor: tokens.accent.withValues(alpha: 0.36),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
              child: LayoutBuilder(
                builder: (context, bounds) {
                  if (_mainPlusThree) {
                    final horizontal = bounds.maxWidth >= bounds.maxHeight;
                    final others = [
                      for (var i = 0; i < 4; i++)
                        if (i != _activeTile) i,
                    ];
                    final strip = Flex(
                      direction: horizontal ? Axis.vertical : Axis.horizontal,
                      children: [
                        for (final (k, idx) in others.indexed) ...[
                          if (k > 0) const SizedBox(width: 6, height: 6),
                          Expanded(child: _tileBox(context, idx)),
                        ],
                      ],
                    );
                    return Flex(
                      direction: horizontal ? Axis.horizontal : Axis.vertical,
                      children: [
                        Expanded(
                          flex: 3,
                          child: _tileBox(context, _activeTile),
                        ),
                        const SizedBox(width: 6, height: 6),
                        Expanded(child: strip),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(child: _tileBox(context, 0)),
                            const SizedBox(width: 6),
                            Expanded(child: _tileBox(context, 1)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(child: _tileBox(context, 2)),
                            const SizedBox(width: 6),
                            Expanded(child: _tileBox(context, 3)),
                          ],
                        ),
                      ),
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
