import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

import 'studio_theme.dart';

enum _MotionKeyframe {
  start('起始 0%', 0.0),
  mid('中段 45%', 0.45),
  settled('落位 100%', 1.0),
  cancel('打断取消', 0.34);

  const _MotionKeyframe(this.label, this.progress);
  final String label;
  final double progress;
}

/// Interactive ACCEPTANCE.md §03.6 4-Keyframe Motion Timeline Scrubber +
/// One-Click `apps/client` Production Configuration JSON Exporter.
class MotionWorkbenchView extends StatefulWidget {
  const MotionWorkbenchView({super.key, required this.state});
  final StudioDeskState state;

  @override
  State<MotionWorkbenchView> createState() => _MotionWorkbenchViewState();
}

class _MotionWorkbenchViewState extends State<MotionWorkbenchView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _playCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..addListener(_onTick);

  _MotionKeyframe _keyframe = _MotionKeyframe.mid;
  double _progress = 0.45;
  bool _overVideo = false;
  bool _failNextAsync = false;

  @override
  void dispose() {
    _playCtrl.removeListener(_onTick);
    _playCtrl.dispose();
    super.dispose();
  }

  void _onTick() {
    if (!mounted) return;
    setState(() {
      _progress = _playCtrl.value;
      if (_keyframe == _MotionKeyframe.cancel) return;
      if (_progress < 0.08) {
        _keyframe = _MotionKeyframe.start;
      } else if (_progress > 0.94) {
        _keyframe = _MotionKeyframe.settled;
      } else {
        _keyframe = _MotionKeyframe.mid;
      }
    });
  }

  void _selectKeyframe(_MotionKeyframe kf) {
    _playCtrl.stop();
    setState(() {
      _keyframe = kf;
      _progress = kf.progress;
    });
  }

  void _togglePlay() {
    if (_playCtrl.isAnimating) {
      _playCtrl.stop();
      setState(() {});
      return;
    }
    final startFrom =
        _progress >= 0.99 ||
            (_keyframe == _MotionKeyframe.cancel &&
                (_progress - _MotionKeyframe.cancel.progress).abs() < 0.01)
        ? 0.0
        : _progress;
    _playCtrl.forward(from: startFrom);
    setState(() {});
  }

  static double _evaluateCurve(
    double t,
    MotionProfile64 profile, {
    required bool cancelled,
  }) {
    final x = t.clamp(0.0, 1.0);
    if (profile == MotionProfile64.ink) {
      if (cancelled) return x < 0.35 ? x * 0.5 : 0.0;
      return x >= 0.5 ? 1.0 : 0.0;
    }
    if (cancelled) {
      // Mid-flight cancel reverses smoothly back to origin without bounce.
      if (x <= 0.35) {
        final u = x / 0.35;
        return 0.52 * (1.0 - math.pow(1.0 - u, 2.2));
      }
      final u = (x - 0.35) / 0.65;
      return 0.52 * math.exp(-5.4 * u);
    }
    if (profile == MotionProfile64.crisp) {
      return 1.0 - math.exp(-7.2 * x) * (1.0 + 4.0 * x);
    }
    // Underdamped second-order spring response (PureLive 6.4 tactile feel).
    return 1.0 - math.exp(-6.1 * x) * math.cos(8.6 * x);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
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
          final cancelled = _keyframe == _MotionKeyframe.cancel;
          final response = _evaluateCurve(
            _progress,
            state.motionProfile,
            cancelled: cancelled,
          );
          final pct = (_progress * 100).round();
          final latencyMs = (28 + (response.clamp(0.0, 1.2) * 140)).round();
          final configJson = state.buildClientConfigJson();

          return ColoredBox(
            key: const ValueKey('motion-workbench-view'),
            color: tokens.canvas,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _card(
                          tokens,
                          title:
                              'ACCEPTANCE.md §03.6 · 四关键帧物理时间轴与弹簧响应曲线',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  for (final kf in _MotionKeyframe.values)
                                    ChoiceChip(
                                      key: ValueKey('motion-kf-${kf.name}'),
                                      label: Text(kf.label),
                                      selected: _keyframe == kf,
                                      onSelected: (_) => _selectKeyframe(kf),
                                    ),
                                  const SizedBox(width: 6),
                                  FilledButton.tonalIcon(
                                    key: const ValueKey('motion-play-toggle'),
                                    onPressed: _togglePlay,
                                    icon: Icon(
                                      _playCtrl.isAnimating
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      _playCtrl.isAnimating ? '暂停' : '播放全段',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Text(
                                    '时间轴',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                  Expanded(
                                    child: Slider(
                                      key: const ValueKey('motion-scrubber'),
                                      value: _progress,
                                      onChanged: (v) {
                                        _playCtrl.stop();
                                        setState(() {
                                          _progress = v;
                                          if (_keyframe ==
                                              _MotionKeyframe.cancel) {
                                            return;
                                          }
                                          _keyframe = v <= 0.05
                                              ? _MotionKeyframe.start
                                              : v >= 0.95
                                              ? _MotionKeyframe.settled
                                              : _MotionKeyframe.mid;
                                        });
                                      },
                                    ),
                                  ),
                                  SizedBox(
                                    width: 84,
                                    child: NumberFlow64(
                                      text: '$pct%',
                                      numericValue: pct.toDouble(),
                                      throttle: Duration.zero,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(
                                height: 148,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: tokens.surfaceSecondary,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: tokens.hairline,
                                    width: tokens.borderWidth,
                                  ),
                                ),
                                child: CustomPaint(
                                  painter: _SpringCurvePainter(
                                    progress: _progress,
                                    response: response,
                                    profile: state.motionProfile,
                                    cancelled: cancelled,
                                    accent: tokens.accent,
                                    gridColor: tokens.hairline,
                                    inkMuted: tokens.inkMuted,
                                  ),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                              const SizedBox(height: 10),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final trackW =
                                      math.max(120.0, constraints.maxWidth - 46);
                                  final dx = (response.clamp(0.0, 1.08) * trackW)
                                      .clamp(0.0, trackW);
                                  return Container(
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.surfaceSecondary,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: tokens.hairline,
                                        width: tokens.borderWidth,
                                      ),
                                    ),
                                    child: Stack(
                                      alignment: Alignment.centerLeft,
                                      children: [
                                        Positioned(
                                          left: dx,
                                          child: Container(
                                            width: 34,
                                            height: 22,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: tokens.accent,
                                              borderRadius:
                                                  BorderRadius.circular(7),
                                            ),
                                            child: cancelled
                                                ? Icon(
                                                    Icons.undo_rounded,
                                                    size: 13,
                                                    color: tokens.onAccent,
                                                  )
                                                : Text(
                                                    '6.4',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w800,
                                                      color: tokens.onAccent,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _card(
                          tokens,
                          title: '同步实时 6.4 光学材质与控件验证台',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: SizedBox(
                                  height: 120,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      const DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              Color(0xFF102A54),
                                              Color(0xFF1E56C5),
                                              Color(0xFF0D9488),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Center(
                                        child: LiquidGlassSurface64(
                                          borderRadius: 20,
                                          overVideo: _overVideo,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 10,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                NumberFlow64(
                                                  text: '${latencyMs}ms',
                                                  numericValue:
                                                      latencyMs.toDouble(),
                                                  throttle: Duration.zero,
                                                  style: TextStyle(
                                                    fontSize: 17,
                                                    fontWeight: FontWeight.w700,
                                                    color: tokens.ink,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Text(
                                                  '${state.materiality.label} · ${_keyframe.label}${_overVideo ? " · 视频静态保护" : ""}',
                                                  style: TextStyle(
                                                    fontSize: 12.5,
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
                              const SizedBox(height: 10),
                              SingleCursorTabBar64(
                                style: CursorBarStyle64.underline,
                                selectedIndex: _keyframe.index,
                                onSelect: (i) =>
                                    _selectKeyframe(_MotionKeyframe.values[i]),
                                items: [
                                  for (final kf in _MotionKeyframe.values)
                                    CursorTabItem64(
                                      id: kf.name,
                                      label: kf.label,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              SingleCursorTabBar64(
                                style: CursorBarStyle64.capsule,
                                expandSlots: true,
                                selectedIndex: MaterialityTier64.values
                                    .indexOf(state.materiality),
                                onSelect: (i) => state.setMateriality(
                                  MaterialityTier64.values[i],
                                ),
                                items: [
                                  for (final m in MaterialityTier64.values)
                                    CursorTabItem64(id: m.name, label: m.label),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Switch.adaptive(
                                        value: _overVideo,
                                        onChanged: (v) =>
                                            setState(() => _overVideo = v),
                                      ),
                                      Text(
                                        'overVideo 视频静态保护',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                  AsyncActionButton64(
                                    icon: Icons.bolt_rounded,
                                    label: '验证异步回弹',
                                    busyLabel: '执行中',
                                    doneLabel: '已落位',
                                    errorLabel: '模拟回滚',
                                    doneFeedback: '6.4 物理回弹验收通过',
                                    errorFeedback: '已触发可回滚异常态',
                                    onAction: () async {
                                      await Future<void>.delayed(
                                        const Duration(milliseconds: 360),
                                      );
                                      if (!mounted) return false;
                                      final fail = _failNextAsync;
                                      setState(
                                        () => _failNextAsync = !_failNextAsync,
                                      );
                                      return !fail;
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _card(
                          tokens,
                          title: '一键导出 apps/client 生产配置 JSON',
                          trailing: FilledButton.icon(
                            key: const ValueKey('motion-copy-client-config'),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: configJson),
                              );
                              FeedbackIslandHost64.show(
                                ctx,
                                '已复制 apps/client 6.4 生产配置 JSON',
                                tone: FeedbackTone64.success,
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 15),
                            label: const Text('复制客户端配置 JSON'),
                          ),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: tokens.surfaceSecondary,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: tokens.hairline,
                                width: tokens.borderWidth,
                              ),
                            ),
                            child: SelectableText(
                              configJson,
                              key: const ValueKey('motion-client-config-json'),
                              style: TextStyle(
                                fontSize: 11.5,
                                letterSpacing: 0.2,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                height: 1.4,
                                color: tokens.ink,
                              ),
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
        },
      ),
    );
  }

  Widget _card(
    PureLiveTokens64 tokens, {
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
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
            Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tokens.accent,
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _SpringCurvePainter extends CustomPainter {
  const _SpringCurvePainter({
    required this.progress,
    required this.response,
    required this.profile,
    required this.cancelled,
    required this.accent,
    required this.gridColor,
    required this.inkMuted,
  });

  final double progress;
  final double response;
  final MotionProfile64 profile;
  final bool cancelled;
  final Color accent;
  final Color gridColor;
  final Color inkMuted;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final baseY = size.height * 0.84;
    final targetY = size.height * 0.22;
    final spanY = baseY - targetY;

    canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY), gridPaint);
    canvas.drawLine(Offset(0, targetY), Offset(size.width, targetY), gridPaint);

    final curvePath = Path();
    const steps = 72;
    for (int i = 0; i <= steps; i++) {
      final t = i / steps;
      final yVal = _MotionWorkbenchViewState._evaluateCurve(
        t,
        profile,
        cancelled: cancelled,
      );
      final x = t * size.width;
      final y = (baseY - yVal * spanY).clamp(4.0, size.height - 4.0);
      if (i == 0) {
        curvePath.moveTo(x, y);
      } else {
        curvePath.lineTo(x, y);
      }
    }
    canvas.drawPath(
      curvePath,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    final px = progress.clamp(0.0, 1.0) * size.width;
    final py = (baseY - response * spanY).clamp(4.0, size.height - 4.0);
    canvas.drawLine(
      Offset(px, 0),
      Offset(px, size.height),
      Paint()
        ..color = inkMuted.withValues(alpha: 0.45)
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(Offset(px, py), 5.5, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant _SpringCurvePainter old) =>
      old.progress != progress ||
      old.response != response ||
      old.profile != profile ||
      old.cancelled != cancelled ||
      old.accent != accent;
}
