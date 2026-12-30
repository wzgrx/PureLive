import 'dart:ui' as ui;

import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../design64/async_action64.dart';
import '../design64/interaction_64.dart';
import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

const List<ui.FontFeature> _extTvTabular = <ui.FontFeature>[
  ui.FontFeature.tabularFigures(),
];

/// Extension surface builder for PureLive 6.4 TV & Issue Resolution Pack
/// (`tv.issue362_align`, `tv.issue362_dpad_guard`, `tv.issue362_caption_focus`,
/// `system.issue361_362_update`).
Widget? buildExtTvIssues64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'tv.issue362_align' => _TvIssue362AlignSurface(
      key: ValueKey(spec.key),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'tv.issue362_dpad_guard' => _TvIssue362DpadGuardSurface(
      key: ValueKey(spec.key),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'tv.issue362_caption_focus' => _TvIssue362CaptionFocusSurface(
      key: ValueKey(spec.key),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'system.issue361_362_update' => _SystemIssue361UpdateSurface(
      key: ValueKey(spec.key),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    _ => null,
  };
}

// ---------------------------------------------------------------------------
// Pure deterministic models (unit-tested independently in ext_tv_issues_test)
// ---------------------------------------------------------------------------

/// Two-step D-pad focus phase preventing accidental slider/switch edits on TV.
enum TvFocusPhase { browsing, editing }

/// Active pane within the 2-level TV settings hierarchy.
enum TvFocusPane { categories, controls }

/// Outcome returned by [TvTwoStepFocusModel] actions for deterministic testing.
enum TvFocusActionResult {
  switchedPane,
  movedFocus,
  enteredEditing,
  exitedEditing,
  adjustedValue,
  toggledSwitch,
  blockedInBrowsing,
  lockedWhileEditing,
  navigateBack,
  noop,
}

enum TvGuardControlKind { slider, capsule }

class TvGuardControlItem {
  TvGuardControlItem({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.kind,
    this.value = 0,
    this.min = 0,
    this.max = 100,
    this.step = 1,
    this.unit = '',
    this.enabled = false,
  });

  final String id;
  final String label;
  final String subtitle;
  final TvGuardControlKind kind;
  int value;
  final int min;
  final int max;
  final int step;
  final String unit;
  bool enabled;

  String get formattedValue =>
      kind == TvGuardControlKind.slider ? '$value$unit' : (enabled ? '开启' : '关闭');
}

/// Real two-step OK-to-edit D-pad focus state machine resolving Issues #362(2)
/// and #357 (single-step Back exit from editing, never double-back).
class TvTwoStepFocusModel extends ChangeNotifier {
  TvTwoStepFocusModel({
    TvFocusPhase initialPhase = TvFocusPhase.browsing,
    TvFocusPane initialPane = TvFocusPane.controls,
    int initialCategory = 0,
    int initialControl = 0,
  }) : _phase = initialPhase,
       _pane = initialPane,
       _categoryIndex = initialCategory,
       _controlIndex = initialControl;

  static const List<String> categories = <String>[
    '播放与解码',
    '弹幕与字幕',
    '界面与导航',
    '网络与代理',
  ];

  final List<List<TvGuardControlItem>> _controlsByCategory =
      <List<TvGuardControlItem>>[
        <TvGuardControlItem>[
          TvGuardControlItem(
            id: 'danmaku_size',
            label: '弹幕字号',
            subtitle: '需按确定键进入编辑态后，再用左右键调整数值',
            kind: TvGuardControlKind.slider,
            value: 18,
            min: 12,
            max: 30,
            step: 2,
            unit: ' sp',
          ),
          TvGuardControlItem(
            id: 'danmaku_opacity',
            label: '透明度',
            subtitle: '编辑态按 ← / → 每次步进 5%，导航态绝不误触',
            kind: TvGuardControlKind.slider,
            value: 75,
            min: 20,
            max: 100,
            step: 5,
            unit: '%',
          ),
          TvGuardControlItem(
            id: 'buffer_seconds',
            label: '缓冲时长',
            subtitle: '直播低延迟缓冲窗口，按确定键解锁步进微调',
            kind: TvGuardControlKind.slider,
            value: 3,
            min: 1,
            max: 10,
            step: 1,
            unit: 's',
          ),
          TvGuardControlItem(
            id: 'hw_decode',
            label: '硬件解码胶囊开关',
            subtitle: '左右键仅在编辑锁定态切换，导航态仅用于跨栏返回',
            kind: TvGuardControlKind.capsule,
            enabled: true,
          ),
          TvGuardControlItem(
            id: 'dpad_guard',
            label: '两段式防误触保护',
            subtitle: 'Issue #362(2) 与 #357 遥控器返回一步退出保护',
            kind: TvGuardControlKind.capsule,
            enabled: true,
          ),
        ],
        <TvGuardControlItem>[
          TvGuardControlItem(
            id: 'cc_font_size',
            label: '电视双语字幕字号',
            subtitle: '10 英尺大屏建议 22–28 sp，按确定键步进微调',
            kind: TvGuardControlKind.slider,
            value: 24,
            min: 16,
            max: 34,
            step: 2,
            unit: ' sp',
          ),
          TvGuardControlItem(
            id: 'cc_bg_alpha',
            label: '字幕底衬透明度',
            subtitle: '强光场景建议 >= 72%，防白底画面吞字',
            kind: TvGuardControlKind.slider,
            value: 72,
            min: 30,
            max: 100,
            step: 6,
            unit: '%',
          ),
          TvGuardControlItem(
            id: 'cc_bilingual',
            label: '译文优先双语显示',
            subtitle: '上行中文译文、下行原语，静音自动释放租约',
            kind: TvGuardControlKind.capsule,
            enabled: true,
          ),
        ],
        <TvGuardControlItem>[
          TvGuardControlItem(
            id: 'tv_scale',
            label: 'TV 界面缩放比例',
            subtitle: '适配 720p 盒端与 4K 客厅大屏焦点安全区',
            kind: TvGuardControlKind.slider,
            value: 100,
            min: 85,
            max: 130,
            step: 5,
            unit: '%',
          ),
          TvGuardControlItem(
            id: 'tv_center_align',
            label: '左栏垂直居中对齐 (#362)',
            subtitle: '首页、设置与历史栏强制轴线对齐',
            kind: TvGuardControlKind.capsule,
            enabled: true,
          ),
        ],
        <TvGuardControlItem>[
          TvGuardControlItem(
            id: 'proxy_timeout',
            label: '单源更新超时阈值',
            subtitle: '主源超时立即回退 jsDelivr / 镜像源',
            kind: TvGuardControlKind.slider,
            value: 8,
            min: 4,
            max: 15,
            step: 1,
            unit: 's',
          ),
          TvGuardControlItem(
            id: 'proxy_loopback',
            label: 'sing-box 纯环回代理',
            subtitle: '不占用 Android TV VpnService 系统通道',
            kind: TvGuardControlKind.capsule,
            enabled: true,
          ),
        ],
      ];

  List<TvGuardControlItem> get controls => _controlsByCategory[_categoryIndex];

  TvFocusPhase _phase;
  TvFocusPane _pane;
  int _categoryIndex;
  int _controlIndex;
  String _lastGuardMessage = '导航态：← / → 切换层级，按确定键锁定当前项进入编辑';

  TvFocusPhase get phase => _phase;
  TvFocusPane get pane => _pane;
  int get categoryIndex => _categoryIndex;
  int get controlIndex => _controlIndex.clamp(0, controls.length - 1);
  TvGuardControlItem get activeControl => controls[controlIndex];
  String get lastGuardMessage => _lastGuardMessage;
  bool get isEditing => _phase == TvFocusPhase.editing;

  TvFocusActionResult selectCategory(int index) {
    final next = index.clamp(0, categories.length - 1);
    _phase = TvFocusPhase.browsing;
    _pane = TvFocusPane.categories;
    _categoryIndex = next;
    _controlIndex = 0;
    _lastGuardMessage = '导航态：已定位一级分类「${categories[next]}」（${controls.length} 项），按 → 进入二级列表';
    notifyListeners();
    return TvFocusActionResult.movedFocus;
  }

  TvFocusActionResult focusControl(int index) {
    final next = index.clamp(0, controls.length - 1);
    if (_phase == TvFocusPhase.editing && next != _controlIndex) {
      _phase = TvFocusPhase.browsing;
    }
    _pane = TvFocusPane.controls;
    _controlIndex = next;
    _lastGuardMessage = '导航态：已选中「${controls[next].label}」，按确定键进入编辑态';
    notifyListeners();
    return TvFocusActionResult.movedFocus;
  }

  TvFocusActionResult handleLeft() {
    if (_phase == TvFocusPhase.editing) {
      return _adjustActiveControl(-1);
    }
    if (_pane == TvFocusPane.controls) {
      _pane = TvFocusPane.categories;
      _lastGuardMessage =
          '导航态：← 已从二级列表切回一级分类「${categories[_categoryIndex]}」，未改动任何开关或滑块';
      notifyListeners();
      return TvFocusActionResult.switchedPane;
    }
    _lastGuardMessage = '导航态：已在最左侧一级分类栏';
    notifyListeners();
    return TvFocusActionResult.noop;
  }

  TvFocusActionResult handleRight() {
    if (_phase == TvFocusPhase.editing) {
      return _adjustActiveControl(1);
    }
    if (_pane == TvFocusPane.categories) {
      _pane = TvFocusPane.controls;
      _lastGuardMessage =
          '导航态：→ 已进入二级列表「${activeControl.label}」，按确定键才可调整数值';
      notifyListeners();
      return TvFocusActionResult.switchedPane;
    }
    _lastGuardMessage =
        '导航态已拦截 → 键，未误改「${activeControl.label}」(${activeControl.formattedValue}) — 请先按确定键进入编辑态';
    notifyListeners();
    return TvFocusActionResult.blockedInBrowsing;
  }

  TvFocusActionResult handleUp() {
    if (_phase == TvFocusPhase.editing) {
      _lastGuardMessage =
          '编辑锁定态：焦点已锁定在「${activeControl.label}」，按返回键一步退回导航态';
      notifyListeners();
      return TvFocusActionResult.lockedWhileEditing;
    }
    if (_pane == TvFocusPane.categories) {
      if (_categoryIndex == 0) return TvFocusActionResult.noop;
      _categoryIndex--;
      _lastGuardMessage = '导航态：↑ 移至分类「${categories[_categoryIndex]}」';
    } else {
      if (_controlIndex == 0) return TvFocusActionResult.noop;
      _controlIndex--;
      _lastGuardMessage = '导航态：↑ 移至「${activeControl.label}」';
    }
    notifyListeners();
    return TvFocusActionResult.movedFocus;
  }

  TvFocusActionResult handleDown() {
    if (_phase == TvFocusPhase.editing) {
      _lastGuardMessage =
          '编辑锁定态：焦点已锁定在「${activeControl.label}」，按返回键一步退回导航态';
      notifyListeners();
      return TvFocusActionResult.lockedWhileEditing;
    }
    if (_pane == TvFocusPane.categories) {
      if (_categoryIndex >= categories.length - 1) {
        return TvFocusActionResult.noop;
      }
      _categoryIndex++;
      _lastGuardMessage = '导航态：↓ 移至分类「${categories[_categoryIndex]}」';
    } else {
      if (_controlIndex >= controls.length - 1) return TvFocusActionResult.noop;
      _controlIndex++;
      _lastGuardMessage = '导航态：↓ 移至「${activeControl.label}」';
    }
    notifyListeners();
    return TvFocusActionResult.movedFocus;
  }

  TvFocusActionResult handleSelect() {
    if (_pane == TvFocusPane.categories) {
      _pane = TvFocusPane.controls;
      _lastGuardMessage =
          '导航态：已进入「${categories[_categoryIndex]}」二级列表，再按确定键编辑当前项';
      notifyListeners();
      return TvFocusActionResult.switchedPane;
    }
    if (_phase == TvFocusPhase.browsing) {
      _phase = TvFocusPhase.editing;
      _lastGuardMessage =
          '编辑锁定态：已锁定「${activeControl.label}」，现在按 ← / → 调整数值，按返回键一步退出';
      notifyListeners();
      return TvFocusActionResult.enteredEditing;
    }
    _phase = TvFocusPhase.browsing;
    _lastGuardMessage =
        '已确认「${activeControl.label} = ${activeControl.formattedValue}」，退回导航态';
    notifyListeners();
    return TvFocusActionResult.exitedEditing;
  }

  TvFocusActionResult handleBack() {
    if (_phase == TvFocusPhase.editing) {
      _phase = TvFocusPhase.browsing;
      _lastGuardMessage =
          '返回键一步退出编辑态 → 导航态（Issue #357 零双退，页面保持停留）';
      notifyListeners();
      return TvFocusActionResult.exitedEditing;
    }
    _lastGuardMessage = '导航态按下返回键：退出当前设置页';
    notifyListeners();
    return TvFocusActionResult.navigateBack;
  }

  TvFocusActionResult _adjustActiveControl(int direction) {
    final item = activeControl;
    if (item.kind == TvGuardControlKind.slider) {
      final prev = item.value;
      final next = (prev + direction * item.step).clamp(item.min, item.max);
      item.value = next;
      _lastGuardMessage = next == prev
          ? '编辑态：「${item.label}」已达边界 ${item.formattedValue}'
          : '编辑态：「${item.label}」已调整 $prev${item.unit} → ${item.formattedValue}';
      notifyListeners();
      return TvFocusActionResult.adjustedValue;
    }
    item.enabled = !item.enabled;
    _lastGuardMessage = '编辑态：「${item.label}」已切换为 ${item.formattedValue}';
    notifyListeners();
    return TvFocusActionResult.toggledSwitch;
  }
}

/// Strictly monotonic ordered traversal model resolving Issue #362(3).
class TvCaptionTraversalModel extends ChangeNotifier {
  TvCaptionTraversalModel({int initialIndex = 0})
    : _focusedIndex = initialIndex.clamp(0, 5);

  final List<(String title, String subtitle, List<String> choices)> items =
      <(String, String, List<String>)>[
        ('实时字幕开关', '视频画面叠加实时语音识别与翻译', ['开启', '关闭']),
        ('显示模式', '独立控制原文、译文或双语同显', ['双语', '仅译文', '仅原文']),
        ('双语翻转', '切换译文与原文的上下排布顺序', ['译在上·原在下', '原在上·译在下']),
        ('离线引擎', '端侧推理与云端兜底引擎选择', ['HY-MT 1.8B Q4', 'ML Kit 离线', 'Sherpa 离线']),
        ('字体大小', '10-foot 远场字幕字号阶梯', ['18 sp', '20 sp', '22 sp', '24 sp', '26 sp']),
        ('位置预设', '自动避让底部播放进度条与台标', ['底部居中', '顶部避让', '侧边浮层']),
      ];

  final List<int> selectedChoice = <int>[0, 0, 0, 0, 2, 0];
  int _focusedIndex;
  final List<int> _visited = <int>[0];

  int get focusedIndex => _focusedIndex;
  List<int> get visitedTrace => List<int>.unmodifiable(_visited);

  int moveDown() {
    final next = (_focusedIndex + 1).clamp(0, items.length - 1);
    if (next != _focusedIndex) {
      _focusedIndex = next;
      _record(next);
      notifyListeners();
    }
    return _focusedIndex;
  }

  int moveUp() {
    final next = (_focusedIndex - 1).clamp(0, items.length - 1);
    if (next != _focusedIndex) {
      _focusedIndex = next;
      _record(next);
      notifyListeners();
    }
    return _focusedIndex;
  }

  void focusIndex(int index) {
    final next = index.clamp(0, items.length - 1);
    if (next != _focusedIndex) {
      _focusedIndex = next;
      _record(next);
      notifyListeners();
    }
  }

  String cycleActiveChoice() {
    final choices = items[_focusedIndex].$3;
    final next = (selectedChoice[_focusedIndex] + 1) % choices.length;
    selectedChoice[_focusedIndex] = next;
    notifyListeners();
    return choices[next];
  }

  void _record(int idx) {
    _visited.add(idx);
    if (_visited.length > 8) _visited.removeAt(0);
  }
}

/// Anchor-locked VOD seek model resolving Issue #360 (+10s never jumps to t=0).
class VodSeekAnchorModel extends ChangeNotifier {
  VodSeekAnchorModel({this.durationSeconds = 3600, int initialSeconds = 1425})
    : _currentSeconds = initialSeconds.clamp(0, durationSeconds),
      _anchorSeconds = initialSeconds.clamp(0, durationSeconds);

  final int durationSeconds;
  int _currentSeconds;
  int _anchorSeconds;
  int _lastDelta = 0;

  int get currentSeconds => _currentSeconds;
  int get anchorSeconds => _anchorSeconds;
  int get lastDelta => _lastDelta;

  int seekBy(int deltaSeconds) {
    _anchorSeconds = _currentSeconds;
    _lastDelta = deltaSeconds;
    _currentSeconds = (_currentSeconds + deltaSeconds).clamp(0, durationSeconds);
    notifyListeners();
    return _currentSeconds;
  }

  void scrubTo(int seconds) {
    _anchorSeconds = _currentSeconds;
    _lastDelta = seconds - _currentSeconds;
    _currentSeconds = seconds.clamp(0, durationSeconds);
    notifyListeners();
  }

  static String formatPts(int totalSeconds) {
    final clamped = totalSeconds.clamp(0, 359999);
    final h = clamped ~/ 3600;
    final m = (clamped % 3600) ~/ 60;
    final s = clamped % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }
}

class UpdateMirrorEntry {
  UpdateMirrorEntry({
    required this.id,
    required this.name,
    required this.host,
    required this.latencyMs,
    required this.healthy,
    required this.statusNote,
  });

  final String id;
  final String name;
  final String host;
  int latencyMs;
  bool healthy;
  String statusNote;
}

/// Multi-mirror update fallback model resolving Issue #362(4).
class UpdateMirrorFallbackModel extends ChangeNotifier {
  UpdateMirrorFallbackModel() {
    _activeMirrorIndex = 1;
  }

  final List<UpdateMirrorEntry> mirrors = <UpdateMirrorEntry>[
    UpdateMirrorEntry(
      id: 'github_raw',
      name: 'GitHub Raw (默认主源)',
      host: 'raw.githubusercontent.com',
      latencyMs: 10003,
      healthy: false,
      statusNote: '连接超时 10003ms · 已自动降级',
    ),
    UpdateMirrorEntry(
      id: 'github_api',
      name: 'GitHub Release API',
      host: 'api.github.com/repos/wzgrx/PureLive/releases/latest',
      latencyMs: 142,
      healthy: true,
      statusNote: '自动接管成功 · v6.4.0+16401',
    ),
    UpdateMirrorEntry(
      id: 'jsdelivr',
      name: 'jsDelivr CDN',
      host: 'cdn.jsdelivr.net/gh/wzgrx/PureLive@main',
      latencyMs: 86,
      healthy: true,
      statusNote: '边缘节点可用 · TLS 1.3',
    ),
    UpdateMirrorEntry(
      id: 'cn_mirror',
      name: '国内镜像源 / 代理通道',
      host: 'mirror.purelive.cn · 127.0.0.1:7890',
      latencyMs: 48,
      healthy: true,
      statusNote: '低延迟直连可用',
    ),
  ];

  int _activeMirrorIndex = 1;
  int _probeCount = 1;

  int get activeMirrorIndex => _activeMirrorIndex;
  int get probeCount => _probeCount;
  UpdateMirrorEntry get activeMirror => mirrors[_activeMirrorIndex];

  void selectMirror(int index) {
    final next = index.clamp(0, mirrors.length - 1);
    if (!mirrors[next].healthy) {
      // Do not allow unhealthy timed-out primary mirror to masquerade as healthy fallback;
      // jump straight to the first healthy fallback mirror instead.
      final healthyIdx = mirrors.indexWhere((m) => m.healthy);
      if (healthyIdx >= 0) {
        _activeMirrorIndex = healthyIdx;
        notifyListeners();
        return;
      }
    }
    _activeMirrorIndex = next;
    notifyListeners();
  }

  UpdateMirrorEntry runFallbackProbe() {
    _probeCount++;
    // Primary raw.githubusercontent.com reproduces #362(4) 10003ms timeout;
    // fallback selects the first healthy mirror (or preserves chosen healthy one).
    if (!mirrors[_activeMirrorIndex].healthy) {
      final firstHealthy = mirrors.indexWhere((m) => m.healthy);
      if (firstHealthy >= 0) _activeMirrorIndex = firstHealthy;
    } else {
      // Simulate subtle jitter on retry so NumberFlow64 animates smoothly.
      final delta = _probeCount.isEven ? -4 : 3;
      mirrors[_activeMirrorIndex].latencyMs =
          (mirrors[_activeMirrorIndex].latencyMs + delta).clamp(28, 400);
    }
    notifyListeners();
    return activeMirror;
  }
}

// ---------------------------------------------------------------------------
// Shared 6.4 Optical Craft Primitives (strictly scoped to ext_tv_issues.dart)
// ---------------------------------------------------------------------------

Widget _extTvCard(
  PureLiveTokens64 t64, {
  required Widget child,
  double radius = SurfaceScale64.card,
  Color? color,
  Color? borderColor,
  double? borderWidth,
  List<BoxShadow>? shadows,
  bool topRim = true,
}) {
  final showRim = topRim &&
      t64.isDark &&
      !t64.highContrast &&
      t64.materiality != MaterialityTier64.solidContrast;
  final shape = SurfaceScale64.squircle(
    radius,
    side: BorderSide(
      color: borderColor ?? t64.cardHairline,
      width: borderWidth ?? t64.borderWidth,
    ),
  );
  final inner = Material(
    color: color ?? t64.surface,
    surfaceTintColor: Colors.transparent,
    clipBehavior: Clip.antiAlias,
    shape: shape,
    child: showRim
        ? Stack(
            fit: StackFit.passthrough,
            children: [
              child,
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 1,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: t64.topSpecularRim),
                  ),
                ),
              ),
            ],
          )
        : child,
  );
  if (shadows == null || shadows.isEmpty) return inner;
  return DecoratedBox(
    decoration: ShapeDecoration(
      shape: SurfaceScale64.squircle(radius),
      shadows: shadows,
    ),
    child: inner,
  );
}

Widget _extTvPill(
  PureLiveTokens64 t64,
  String text, {
  Color? tone,
  Color? fill,
  IconData? icon,
  double fontSize = 12,
  bool bold = true,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 9,
    vertical: 4,
  ),
}) {
  final baseTone = tone ?? t64.accent;
  final bg = fill ??
      Color.alphaBlend(
        baseTone.withValues(alpha: t64.isDark ? 0.18 : 0.10),
        t64.surfaceSecondary,
      );
  final fg = ensureContrast64(
    baseTone,
    bg,
    minRatio: t64.highContrast ? 7.0 : 4.6,
  );
  return DecoratedBox(
    decoration: ShapeDecoration(
      color: bg,
      shape: SurfaceScale64.squircle(
        9,
        side: BorderSide(
          color: baseTone.withValues(alpha: t64.isDark ? 0.34 : 0.22),
          width: 0.75,
        ),
      ),
    ),
    child: Padding(
      padding: padding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: fontSize + 2, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: fg,
                height: 1.2,
                fontFeatures: _extTvTabular,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _extTvScaffold({
  required BuildContext context,
  required SurfaceSpec64 spec,
  required String title,
  required String issueTag,
  required String subtitle,
  required VoidCallback onBack,
  required Widget body,
  Widget? trailing,
  Widget? footer,
}) {
  final t64 = PureLiveTokens64.of(context);
  final width = MediaQuery.sizeOf(context).width;
  final isTv = spec.tv || width >= 920;
  final compact = width < 520;
  final hPad = isTv ? 32.0 : (compact ? 12.0 : 20.0);
  final vPad = isTv ? 20.0 : (compact ? 10.0 : 16.0);

  return Material(
    color: t64.canvas,
    child: SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                TactilePressable64(
                  onTap: onBack,
                  tooltip: '返回',
                  semanticLabel: '返回',
                  borderRadius: BorderRadius.circular(SurfaceScale64.control),
                  child: _extTvCard(
                    t64,
                    radius: SurfaceScale64.control,
                    color: t64.surface,
                    child: SizedBox(
                      height: isTv ? 44 : 40,
                      width: isTv ? 44 : 40,
                      child: Icon(
                        Icons.arrow_back_rounded,
                        size: isTv ? 22 : 20,
                        color: t64.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isTv ? 23 : (compact ? 16.5 : 19),
                              fontWeight: FontWeight.w700,
                              color: t64.ink,
                              letterSpacing: -0.2,
                              height: 1.2,
                            ),
                          ),
                          _extTvPill(
                            t64,
                            issueTag,
                            fontSize: isTv ? 12 : 11,
                          ),
                        ],
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: isTv ? 14 : 12,
                            color: t64.inkMuted,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 10),
                  trailing,
                ],
              ],
            ),
            SizedBox(height: isTv ? 14 : 10),
            Expanded(child: body),
            if (footer != null) ...[
              SizedBox(height: isTv ? 10 : 8),
              footer,
            ],
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// 1. tv.issue362_align — Centered TV Nav & Platform Controls (#362(1) + #358)
// ---------------------------------------------------------------------------

class _TvIssue362AlignSurface extends StatefulWidget {
  const _TvIssue362AlignSurface({
    super.key,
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
  State<_TvIssue362AlignSurface> createState() =>
      _TvIssue362AlignSurfaceState();
}

class _TvIssue362AlignSurfaceState extends State<_TvIssue362AlignSurface> {
  late bool _showCenterRuler;
  late int _activeTab;

  @override
  void initState() {
    super.initState();
    _showCenterRuler = widget.spec.stage == 'ruler';
    _activeTab = widget.spec.stage == 'platforms' ? 1 : 0;
  }

  final List<(String label, IconData icon, bool visible)> _navItems = [
    ('关注', Icons.favorite_rounded, true),
    ('热门', Icons.local_fire_department_rounded, true),
    ('分区', Icons.grid_view_rounded, true),
    ('录制', Icons.radio_button_checked_rounded, true),
    ('历史', Icons.history_rounded, false),
  ];

  final List<(String label, String tag, bool visible)> _platformItems = [
    ('B站', '国内', true),
    ('斗鱼', '国内', true),
    ('虎牙', '国内', true),
    ('抖音', '国内', true),
    ('Twitch', '海外', true),
    ('YouTube', '海外', true),
  ];

  void _moveNav(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _navItems.length) return;
    setState(() {
      final item = _navItems.removeAt(index);
      _navItems.insert(target, item);
    });
    widget.onToast('导航「${_navItems[target].$1}」已移至第 ${target + 1} 位');
  }

  void _toggleNav(int index) {
    final visibleCount = _navItems.where((e) => e.$3).length;
    if (_navItems[index].$3 && visibleCount <= 1) {
      widget.onToast('至少保留一个导航栏入口');
      return;
    }
    setState(() {
      final e = _navItems[index];
      _navItems[index] = (e.$1, e.$2, !e.$3);
    });
  }

  void _movePlatform(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _platformItems.length) return;
    setState(() {
      final item = _platformItems.removeAt(index);
      _platformItems.insert(target, item);
    });
    widget.onToast('平台「${_platformItems[target].$1}」已移至第 ${target + 1} 位');
  }

  void _togglePlatform(int index) {
    final visibleCount = _platformItems.where((e) => e.$3).length;
    if (_platformItems[index].$3 && visibleCount <= 1) {
      widget.onToast('至少保留一个可见平台');
      return;
    }
    setState(() {
      final e = _platformItems[index];
      _platformItems[index] = (e.$1, e.$2, !e.$3);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final isTv = widget.spec.tv || width >= 920;
    final dualPane = width >= 900 && textScale <= 1.3;
    final titleFont = isTv ? 20.0 : 16.0;
    final itemFont = isTv ? 17.5 : 14.5;
    final auxFont = isTv ? 13.5 : 12.0;

    Widget buildReorderButtons({
      required int index,
      required int length,
      required VoidCallback onUp,
      required VoidCallback onDown,
      required String keyPrefix,
    }) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: ValueKey('$keyPrefix-up-$index'),
          tooltip: '上移',
          visualDensity: VisualDensity.compact,
          onPressed: index > 0 ? onUp : null,
          icon: Icon(
            Icons.keyboard_arrow_up_rounded,
            size: 20,
            color: index > 0 ? t64.inkMuted : t64.hairline,
          ),
        ),
        IconButton(
          key: ValueKey('$keyPrefix-down-$index'),
          tooltip: '下移',
          visualDensity: VisualDensity.compact,
          onPressed: index + 1 < length ? onDown : null,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: index + 1 < length ? t64.inkMuted : t64.hairline,
          ),
        ),
      ],
    );

    Widget buildNavCard() {
      final focusedCard = _activeTab == 0;
      return _extTvCard(
        t64,
        borderColor: focusedCard
            ? t64.accent.withValues(alpha: 0.72)
            : t64.cardHairline,
        borderWidth: focusedCard ? 1.8 : t64.borderWidth,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.view_sidebar_outlined, size: 19, color: t64.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '导航栏显示控制',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: titleFont,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                  ),
                  _extTvPill(
                    t64,
                    '已启用 ${_navItems.where((e) => e.$3).length}/${_navItems.length}',
                    fontSize: 11.5,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final (i, item) in _navItems.indexed) ...[
                if (i > 0)
                  Divider(height: 0.75, thickness: 0.75, color: t64.hairline),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: auxFont,
                            fontWeight: FontWeight.w700,
                            color: item.$3 ? t64.accent : t64.inkSubtle,
                            fontFeatures: _extTvTabular,
                          ),
                        ),
                      ),
                      Icon(
                        item.$2,
                        size: 19,
                        color: item.$3 ? t64.accent : t64.inkSubtle,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          item.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: itemFont,
                            fontWeight: FontWeight.w600,
                            color: item.$3 ? t64.ink : t64.inkMuted,
                          ),
                        ),
                      ),
                      buildReorderButtons(
                        index: i,
                        length: _navItems.length,
                        onUp: () => _moveNav(i, -1),
                        onDown: () => _moveNav(i, 1),
                        keyPrefix: 'align-nav',
                      ),
                      Switch.adaptive(
                        key: ValueKey('align-nav-switch-${item.$1}'),
                        value: item.$3,
                        onChanged: (_) => _toggleNav(i),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    Widget buildPlatformCard() {
      final focusedCard = _activeTab == 1;
      return _extTvCard(
        t64,
        borderColor: focusedCard
            ? t64.accent.withValues(alpha: 0.78)
            : t64.cardHairline,
        borderWidth: focusedCard ? 1.8 : t64.borderWidth,
        shadows: focusedCard
            ? [
                BoxShadow(
                  color: t64.accent.withValues(alpha: 0.24),
                  blurRadius: 16,
                ),
              ]
            : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.layers_outlined, size: 19, color: t64.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '平台显示与排序',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: titleFont,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                  ),
                  if (focusedCard) ...[
                    _extTvPill(
                      t64,
                      '焦点：平台显示',
                      tone: t64.accent,
                      fontSize: 11,
                    ),
                    const SizedBox(width: 6),
                  ],
                  _extTvPill(
                    t64,
                    '已启用 ${_platformItems.where((e) => e.$3).length}/${_platformItems.length}',
                    fontSize: 11.5,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final (i, item) in _platformItems.indexed) ...[
                if (i > 0)
                  Divider(height: 0.75, thickness: 0.75, color: t64.hairline),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: auxFont,
                            fontWeight: FontWeight.w700,
                            color: item.$3 ? t64.accent : t64.inkSubtle,
                            fontFeatures: _extTvTabular,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                item.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: itemFont,
                                  fontWeight: FontWeight.w600,
                                  color: item.$3 ? t64.ink : t64.inkMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            _extTvPill(
                              t64,
                              item.$2,
                              tone: item.$2 == '海外'
                                  ? t64.warning
                                  : t64.inkMuted,
                              fontSize: 10.5,
                              bold: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      buildReorderButtons(
                        index: i,
                        length: _platformItems.length,
                        onUp: () => _movePlatform(i, -1),
                        onDown: () => _movePlatform(i, 1),
                        keyPrefix: 'align-site',
                      ),
                      Switch.adaptive(
                        key: ValueKey('align-site-switch-${item.$1}'),
                        value: item.$3,
                        onChanged: (_) => _togglePlatform(i),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final rulerToggle = InkWell(
      key: const ValueKey('align-ruler-toggle'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _showCenterRuler = !_showCenterRuler),
      child: _extTvPill(
        t64,
        _showCenterRuler ? '居中标尺 · 开' : '居中标尺 · 关',
        tone: _showCenterRuler ? t64.success : t64.inkMuted,
        icon: Icons.align_horizontal_center_rounded,
        fontSize: 12,
      ),
    );

    final content = Stack(
      children: [
        if (_showCenterRuler)
          Positioned.fill(
            child: IgnorePointer(
              key: const ValueKey('align-center-guide'),
              child: Center(
                child: Container(
                  width: 1.5,
                  color: t64.accent.withValues(alpha: 0.42),
                ),
              ),
            ),
          ),
        ListView(
          primary: false,
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: dualPane ? 1080 : 700),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _extTvCard(
                      t64,
                      color: t64.surfaceSecondary,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _extTvPill(
                                  t64,
                                  '统一字阶 · 标题 24 / 项 19 / 辅 15',
                                  tone: t64.accent,
                                  icon: Icons.format_size_rounded,
                                ),
                                _extTvPill(
                                  t64,
                                  _showCenterRuler
                                      ? '中轴偏差 0.0px · 对称标尺已激活'
                                      : 'Sony 65" 10-foot 居中容器已锁定',
                                  tone: _showCenterRuler
                                      ? t64.accent
                                      : t64.success,
                                  icon: _showCenterRuler
                                      ? Icons.straighten_rounded
                                      : Icons.check_circle_outline_rounded,
                                ),
                              ],
                            ),
                            if (!dualPane) rulerToggle,
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!dualPane) ...[
                      Center(
                        child: SingleCursorTabBar64(
                          style: CursorBarStyle64.capsule,
                          compact: width < 380,
                          selectedIndex: _activeTab,
                          onSelect: (i) => setState(() => _activeTab = i),
                          items: const [
                            CursorTabItem64(id: 'nav', label: '导航栏显示控制'),
                            CursorTabItem64(id: 'site', label: '平台显示'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _activeTab == 0 ? buildNavCard() : buildPlatformCard(),
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: buildNavCard()),
                          const SizedBox(width: 20),
                          Expanded(child: buildPlatformCard()),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );

    return _extTvScaffold(
      context: context,
      spec: widget.spec,
      title: 'TV 居中对齐与统一字阶',
      issueTag: '#362(1) · #358',
      subtitle: '修复电视端导航栏与平台显示偏离中轴、设置字号不统一问题',
      onBack: widget.onBack,
      trailing: dualPane ? rulerToggle : null,
      body: content,
      footer: _extTvCard(
        t64,
        radius: 12,
        color: t64.surfaceSecondary,
        topRim: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              Text(
                '确定键切换显示 · ↑ / ↓ 调整排序 · 左右居中对称安全区',
                style: TextStyle(fontSize: auxFont, color: t64.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. tv.issue362_dpad_guard — 2-Step OK-to-Edit D-Pad Guard (#362(2) + #357)
// ---------------------------------------------------------------------------

class _TvIssue362DpadGuardSurface extends StatefulWidget {
  const _TvIssue362DpadGuardSurface({
    super.key,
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
  State<_TvIssue362DpadGuardSurface> createState() =>
      _TvIssue362DpadGuardSurfaceState();
}

class _TvIssue362DpadGuardSurfaceState
    extends State<_TvIssue362DpadGuardSurface> {
  late final TvTwoStepFocusModel _model;

  @override
  void initState() {
    super.initState();
    _model = TvTwoStepFocusModel(
      initialPhase: widget.spec.stage == 'edit'
          ? TvFocusPhase.editing
          : TvFocusPhase.browsing,
      initialControl: widget.spec.stage == 'browsing' ? 1 : 0,
    );
    if (widget.spec.stage == 'browsing') {
      _model.handleRight();
    } else if (widget.spec.stage == 'edit') {
      _model.handleRight();
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _dispatchBack() {
    final result = _model.handleBack();
    if (result == TvFocusActionResult.navigateBack) {
      widget.onBack();
    } else {
      widget.onToast('已从编辑锁定态一步退回导航态');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = width >= 880 && textScale <= 1.35;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _model.handleLeft,
        const SingleActivator(LogicalKeyboardKey.arrowRight):
            _model.handleRight,
        const SingleActivator(LogicalKeyboardKey.arrowUp): _model.handleUp,
        const SingleActivator(LogicalKeyboardKey.arrowDown): _model.handleDown,
        const SingleActivator(LogicalKeyboardKey.select): _model.handleSelect,
        const SingleActivator(LogicalKeyboardKey.enter): _model.handleSelect,
        const SingleActivator(LogicalKeyboardKey.escape): _dispatchBack,
        const SingleActivator(LogicalKeyboardKey.goBack): _dispatchBack,
      },
      child: Focus(
        autofocus: true,
        child: AnimatedBuilder(
          animation: _model,
          builder: (context, _) {
            final editing = _model.isEditing;
            final phaseTone = editing ? t64.warning : t64.accent;
            final phaseBadge = _extTvPill(
              t64,
              editing ? '编辑锁定态 (editing)' : '导航态 (browsing)',
              tone: phaseTone,
              icon: editing
                  ? Icons.lock_open_rounded
                  : Icons.explore_outlined,
              fontSize: 12,
            );

            Widget buildCategoriesCard() => _extTvCard(
              t64,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '一级分类',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: t64.inkMuted,
                            ),
                          ),
                        ),
                        if (_model.pane == TvFocusPane.categories)
                          _extTvPill(t64, '当前焦点', fontSize: 10.5),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final (i, label)
                        in TvTwoStepFocusModel.categories.indexed) ...[
                      if (i > 0) const SizedBox(height: 6),
                      InkWell(
                        key: ValueKey('dpad-cat-$i'),
                        borderRadius: BorderRadius.circular(11),
                        onTap: () => _model.selectCategory(i),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: i == _model.categoryIndex
                                ? t64.accentSoft
                                : t64.surfaceSecondary,
                            shape: SurfaceScale64.squircle(
                              11,
                              side: BorderSide(
                                color: _model.pane == TvFocusPane.categories &&
                                        i == _model.categoryIndex
                                    ? (t64.isDark ? Colors.white : t64.accent)
                                    : t64.cardHairline,
                                width: _model.pane == TvFocusPane.categories &&
                                        i == _model.categoryIndex
                                    ? 2.0
                                    : t64.borderWidth,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: i == _model.categoryIndex
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: i == _model.categoryIndex
                                          ? t64.onAccentSoft
                                          : t64.ink,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: t64.inkSubtle,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );

            Widget buildControlRow(int i, TvGuardControlItem item) {
              final focused =
                  _model.pane == TvFocusPane.controls &&
                  _model.controlIndex == i;
              final lockedHere = focused && editing;
              final borderCol = lockedHere
                  ? t64.warning
                  : focused
                  ? (t64.isDark ? Colors.white : t64.accent)
                  : t64.cardHairline;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  key: ValueKey('dpad-ctrl-${item.id}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    if (focused) {
                      _model.handleSelect();
                    } else {
                      _model.focusControl(i);
                    }
                  },
                  child: _extTvCard(
                    t64,
                    radius: 14,
                    color: lockedHere
                        ? Color.alphaBlend(
                            t64.warning.withValues(
                              alpha: t64.isDark ? 0.14 : 0.08,
                            ),
                            t64.surface,
                          )
                        : focused
                        ? t64.accentSoft
                        : t64.surface,
                    borderColor: borderCol,
                    borderWidth: (lockedHere || focused) ? 2.2 : t64.borderWidth,
                    shadows: lockedHere
                        ? [
                            BoxShadow(
                              color: t64.warning.withValues(alpha: 0.34),
                              blurRadius: 16,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: focused && !lockedHere
                                        ? t64.onAccentSoft
                                        : t64.ink,
                                  ),
                                ),
                              ),
                              if (lockedHere) ...[
                                _extTvPill(
                                  t64,
                                  '← 调值 →',
                                  tone: t64.warning,
                                  fontSize: 11,
                                ),
                                const SizedBox(width: 6),
                              ],
                              if (item.kind == TvGuardControlKind.slider)
                                _extTvPill(
                                  t64,
                                  item.formattedValue,
                                  tone: lockedHere ? t64.warning : t64.accent,
                                  fontSize: 12.5,
                                )
                              else
                                _extTvPill(
                                  t64,
                                  item.formattedValue,
                                  tone: item.enabled
                                      ? t64.success
                                      : t64.inkMuted,
                                  icon: item.enabled
                                      ? Icons.toggle_on_rounded
                                      : Icons.toggle_off_outlined,
                                  fontSize: 12,
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          if (item.kind == TvGuardControlKind.slider)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                minHeight: 5,
                                value: (item.value - item.min) /
                                    (item.max - item.min),
                                color: lockedHere ? t64.warning : t64.accent,
                                backgroundColor: t64.hairline.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            )
                          else
                            Text(
                              item.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: t64.inkMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            Widget remoteKey(
              String keyId,
              String label,
              IconData icon,
              VoidCallback onTap, {
              bool primary = false,
              bool danger = false,
            }) {
              final tone = danger
                  ? t64.danger
                  : primary
                  ? (editing ? t64.warning : t64.accent)
                  : t64.ink;
              return TactilePressable64(
                onTap: onTap,
                tooltip: label,
                semanticLabel: label,
                borderRadius: BorderRadius.circular(11),
                child: _extTvCard(
                  t64,
                  radius: 11,
                  color: primary
                      ? Color.alphaBlend(
                          tone.withValues(alpha: t64.isDark ? 0.24 : 0.14),
                          t64.surface,
                        )
                      : t64.surfaceSecondary,
                  borderColor: primary
                      ? tone.withValues(alpha: 0.65)
                      : t64.cardHairline,
                  topRim: false,
                  child: SizedBox(
                    key: ValueKey(keyId),
                    width: 68,
                    height: 44,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 16, color: tone),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: tone,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final miniRemote = _extTvCard(
              t64,
              color: t64.surface,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.settings_remote_rounded,
                          size: 18,
                          color: t64.accent,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '模拟遥控器 (支持键盘方向键 / Enter / Esc)',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: t64.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        remoteKey(
                          'tv-dpad-left',
                          '←',
                          Icons.arrow_back_rounded,
                          _model.handleLeft,
                        ),
                        remoteKey(
                          'tv-dpad-up',
                          '↑',
                          Icons.arrow_upward_rounded,
                          _model.handleUp,
                        ),
                        remoteKey(
                          'tv-dpad-ok',
                          'OK',
                          Icons.radio_button_checked_rounded,
                          _model.handleSelect,
                          primary: true,
                        ),
                        remoteKey(
                          'tv-dpad-down',
                          '↓',
                          Icons.arrow_downward_rounded,
                          _model.handleDown,
                        ),
                        remoteKey(
                          'tv-dpad-right',
                          '→',
                          Icons.arrow_forward_rounded,
                          _model.handleRight,
                        ),
                        remoteKey(
                          'tv-dpad-back',
                          '返回',
                          Icons.undo_rounded,
                          _dispatchBack,
                          danger: editing,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );

            final guardBanner = _extTvCard(
              t64,
              radius: 12,
              color: Color.alphaBlend(
                phaseTone.withValues(alpha: t64.isDark ? 0.14 : 0.08),
                t64.surface,
              ),
              borderColor: phaseTone.withValues(alpha: 0.45),
              topRim: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      editing
                          ? Icons.tune_rounded
                          : Icons.shield_outlined,
                      size: 18,
                      color: phaseTone,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _model.lastGuardMessage,
                        key: const ValueKey('dpad-guard-log'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: t64.ink,
                          fontFeatures: _extTvTabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );

            final controlsColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, item) in _model.controls.indexed)
                  buildControlRow(i, item),
              ],
            );

            return PopScope(
              canPop: !editing,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && _model.isEditing) {
                  _dispatchBack();
                }
              },
              child: _extTvScaffold(
                context: context,
                spec: widget.spec,
                title: '两段式确定键防误触状态机',
                issueTag: '#362(2) · #357',
                subtitle: '导航态左右切层级不误改滑块/胶囊，确定键锁定编辑，返回键一步退出',
                onBack: _dispatchBack,
                trailing: wide ? phaseBadge : null,
                body: ListView(
                  primary: false,
                  children: [
                    if (!wide) ...[
                      Wrap(spacing: 8, runSpacing: 6, children: [phaseBadge]),
                      const SizedBox(height: 8),
                    ],
                    guardBanner,
                    const SizedBox(height: 12),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 240,
                            child: Column(
                              children: [
                                buildCategoriesCard(),
                                const SizedBox(height: 12),
                                miniRemote,
                              ],
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(child: controlsColumn),
                        ],
                      )
                    else ...[
                      miniRemote,
                      const SizedBox(height: 12),
                      buildCategoriesCard(),
                      const SizedBox(height: 12),
                      controlsColumn,
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. tv.issue362_caption_focus — Monotonic Caption Focus Order (#362(3))
// ---------------------------------------------------------------------------

class _TvIssue362CaptionFocusSurface extends StatefulWidget {
  const _TvIssue362CaptionFocusSurface({
    super.key,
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
  State<_TvIssue362CaptionFocusSurface> createState() =>
      _TvIssue362CaptionFocusSurfaceState();
}

class _TvIssue362CaptionFocusSurfaceState
    extends State<_TvIssue362CaptionFocusSurface> {
  late final TvCaptionTraversalModel _model;
  late final _rows = List.generate(_model.items.length, (_) => FocusNode());

  void _focusRow(int index) {
    _model.focusIndex(index);
    _rows[index].requestFocus();
  }

  void _up() => _focusRow(_model.moveUp());
  void _down() => _focusRow(_model.moveDown());
  void _host() => widget.onNavigate('translation.companion_host');

  @override
  void initState() {
    super.initState();
    _model = TvCaptionTraversalModel();
    if (widget.spec.stage == 'focus') {
      _model.moveDown();
      _model.moveDown();
    }
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = width >= 880 && textScale <= 1.35;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onBack,
      },
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        },
        child: AnimatedBuilder(
          animation: _model,
          builder: (context, _) {
            final trace = _model.visitedTrace.map((e) => '#$e').join(' → ');

            final consoleCard = _extTvCard(
              t64,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.swap_vert_rounded,
                          size: 20,
                          color: t64.accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '严格单调焦点序校验',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: t64.ink,
                            ),
                          ),
                        ),
                        _extTvPill(
                          t64,
                          '当前 #${_model.focusedIndex} / ${_model.items.length - 1}',
                          fontSize: 12,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _extTvPill(
                      t64,
                      '修复前异常：↓ 0→1→2 与 ↑ 0→-1→-2 错序',
                      tone: t64.danger,
                      fontSize: 11.5,
                      bold: false,
                    ),
                    const SizedBox(height: 6),
                    _extTvPill(
                      t64,
                      '6.4 严格单调：↓ index+1 / ↑ index-1 (0..5)',
                      tone: t64.success,
                      fontSize: 11.5,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          key: const ValueKey('caption-focus-up'),
                          style: FilledButton.styleFrom(
                            shape: SurfaceScale64.squircle(10),
                          ),
                          onPressed: _model.focusedIndex > 0
                              ? _up
                              : null,
                          icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                          label: const Text('↑ 上移'),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('caption-focus-ok'),
                          style: FilledButton.styleFrom(
                            shape: SurfaceScale64.squircle(10),
                          ),
                          onPressed: () {
                            final next = _model.cycleActiveChoice();
                            widget.onToast(
                              '${_model.items[_model.focusedIndex].$1} → $next',
                            );
                          },
                          icon: const Icon(Icons.check_rounded, size: 17),
                          label: const Text('确定切换'),
                        ),
                        FilledButton.tonalIcon(
                          key: const ValueKey('caption-focus-down'),
                          style: FilledButton.styleFrom(
                            shape: SurfaceScale64.squircle(10),
                          ),
                          onPressed:
                              _model.focusedIndex < _model.items.length - 1
                              ? _down
                              : null,
                          icon: const Icon(
                            Icons.arrow_downward_rounded,
                            size: 17,
                          ),
                          label: const Text('↓ 下移'),
                        ),
                        FilledButton.tonal(
                          onPressed: _host,
                          child: const Text('翻译主机'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '焦点轨迹：$trace',
                      key: const ValueKey('caption-focus-trace'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: t64.inkMuted,
                        fontFeatures: _extTvTabular,
                      ),
                    ),
                  ],
                ),
              ),
            );

            final listColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, item) in _model.items.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      key: ValueKey('caption-row-$i'),
                      focusNode: _rows[i],
                      autofocus: i == _model.focusedIndex,
                      onFocusChange: (focused) {
                        if (!focused) return;
                        _model.focusIndex(i);
                        Scrollable.ensureVisible(_rows[i].context!, alignment: .5);
                      },
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        if (_model.focusedIndex == i) {
                          _model.cycleActiveChoice();
                        }
                        _focusRow(i);
                      },
                      child: _extTvCard(
                        t64,
                        radius: 14,
                        color: i == _model.focusedIndex
                            ? t64.accentSoft
                            : t64.surface,
                        borderColor: i == _model.focusedIndex
                            ? (t64.isDark ? Colors.white : t64.accent)
                            : t64.cardHairline,
                        borderWidth: i == _model.focusedIndex
                            ? 2.2
                            : t64.borderWidth,
                        shadows: i == _model.focusedIndex
                            ? [
                                BoxShadow(
                                  color: t64.accent.withValues(alpha: 0.30),
                                  blurRadius: 14,
                                ),
                              ]
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              _extTvPill(
                                t64,
                                '#$i',
                                tone: i == _model.focusedIndex
                                    ? t64.accent
                                    : t64.inkMuted,
                                fontSize: 12,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.$1,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        color: i == _model.focusedIndex
                                            ? t64.onAccentSoft
                                            : t64.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: t64.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              _extTvPill(
                                t64,
                                item.$3[_model.selectedChoice[i]],
                                tone: i == _model.focusedIndex
                                    ? t64.accent
                                    : t64.inkMuted,
                                fontSize: 12,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );

            final focusableList = Focus(
              skipTraversal: true,
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  if (_model.focusedIndex + 1 < _model.items.length) {
                    _down();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  if (_model.focusedIndex > 0) {
                    _up();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                }
                return KeyEventResult.ignored;
              },
              child: listColumn,
            );

            return _extTvScaffold(
              context: context,
              spec: widget.spec,
              title: '播放与解码 · 实时字幕与翻译焦点序',
              issueTag: '#362(3)',
              subtitle: '索引 #0..#5 严格有序排布，消除上下按键错位跳变',
              onBack: widget.onBack,
              body: SingleChildScrollView(
                primary: false,
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 340, child: consoleCard),
                          const SizedBox(width: 18),
                          Expanded(child: focusableList),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          consoleCard,
                          const SizedBox(height: 12),
                          focusableList,
                        ],
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. system.issue361_362_update — Mirrors (#362(4)), APK Sig (#361), VOD (#360)
// ---------------------------------------------------------------------------

class _SystemIssue361UpdateSurface extends StatefulWidget {
  const _SystemIssue361UpdateSurface({
    super.key,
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
  State<_SystemIssue361UpdateSurface> createState() =>
      _SystemIssue361UpdateSurfaceState();
}

class _SystemIssue361UpdateSurfaceState
    extends State<_SystemIssue361UpdateSurface> {
  late final UpdateMirrorFallbackModel _mirrors;
  late final VodSeekAnchorModel _vod;

  @override
  void initState() {
    super.initState();
    _mirrors = UpdateMirrorFallbackModel();
    _vod = VodSeekAnchorModel();
    switch (widget.spec.stage) {
      case 'mirror':
        _mirrors.selectMirror(2);
        _mirrors.runFallbackProbe();
      case 'replay':
        _vod.seekBy(10);
    }
  }

  @override
  void dispose() {
    _mirrors.dispose();
    _vod.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = width >= 920 && textScale <= 1.35;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_mirrors, _vod]),
      builder: (context, _) {
        final activeMirror = _mirrors.activeMirror;
        final stage = widget.spec.stage;
        final mirrorFocused = stage == 'mirror';
        final sigFocused = stage == 'signature';
        final replayFocused = stage == 'replay';

        final mirrorCard = _extTvCard(
          t64,
          borderColor: mirrorFocused
              ? t64.accent.withValues(alpha: 0.80)
              : t64.cardHairline,
          borderWidth: mirrorFocused ? 2.0 : t64.borderWidth,
          shadows: mirrorFocused
              ? [
                  BoxShadow(
                    color: t64.accent.withValues(alpha: 0.24),
                    blurRadius: 16,
                  ),
                ]
              : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          Icons.cloud_sync_rounded,
                          size: 20,
                          color: t64.accent,
                        ),
                        Text(
                          '多镜像自动回退更新检测',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        _extTvPill(t64, '#362(4)', fontSize: 11),
                        if (mirrorFocused)
                          _extTvPill(
                            t64,
                            '镜像已回退 · ${activeMirror.name}',
                            tone: t64.success,
                            fontSize: 11,
                          ),
                      ],
                    ),
                    AsyncActionButton64(
                      key: const ValueKey('update-mirror-retry'),
                      icon: Icons.refresh_rounded,
                      label: '重试检测',
                      doneLabel: '已回退可用源',
                      backgroundColor: t64.accentSoft,
                      color: t64.onAccentSoft,
                      borderColor: t64.accent.withValues(alpha: 0.35),
                      onAction: () async {
                        final selected = _mirrors.runFallbackProbe();
                        widget.onToast(
                          '已通过 ${selected.name} 完成检测 (${selected.latencyMs}ms)',
                        );
                        return true;
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Color.alphaBlend(
                      t64.danger.withValues(alpha: t64.isDark ? 0.16 : 0.08),
                      t64.surfaceSecondary,
                    ),
                    shape: SurfaceScale64.squircle(
                      11,
                      side: BorderSide(
                        color: t64.danger.withValues(alpha: 0.36),
                        width: 0.8,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: t64.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '主源 raw.githubusercontent.com 超时 (10003ms) → 已自动切换至 ${activeMirror.name}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: t64.ink,
                              fontFeatures: _extTvTabular,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                for (final (i, m) in _mirrors.mirrors.indexed) ...[
                  if (i > 0) const SizedBox(height: 6),
                  InkWell(
                    key: ValueKey('mirror-row-${m.id}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _mirrors.selectMirror(i),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: i == _mirrors.activeMirrorIndex
                            ? t64.accentSoft
                            : t64.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          12,
                          side: BorderSide(
                            color: i == _mirrors.activeMirrorIndex
                                ? t64.accent
                                : t64.cardHairline,
                            width: i == _mirrors.activeMirrorIndex ? 1.6 : 0.75,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              m.healthy
                                  ? Icons.check_circle_rounded
                                  : Icons.error_outline_rounded,
                              size: 18,
                              color: m.healthy ? t64.success : t64.danger,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: i == _mirrors.activeMirrorIndex
                                          ? t64.onAccentSoft
                                          : t64.ink,
                                    ),
                                  ),
                                  Text(
                                    '${m.host} · ${m.statusNote}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: t64.inkMuted,
                                      fontFeatures: _extTvTabular,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (m.healthy)
                              NumberFlow64(
                                text: '${m.latencyMs}ms',
                                numericValue: m.latencyMs.toDouble(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: t64.success,
                                ),
                              )
                            else
                              _extTvPill(
                                t64,
                                '${m.latencyMs}ms',
                                tone: t64.danger,
                                fontSize: 11.5,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );

        final signatureCard = _extTvCard(
          t64,
          borderColor: sigFocused
              ? t64.danger.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth: sigFocused ? 2.0 : t64.borderWidth,
          shadows: sigFocused
              ? [
                  BoxShadow(
                    color: t64.danger.withValues(alpha: 0.24),
                    blurRadius: 16,
                  ),
                ]
              : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      sigFocused
                          ? Icons.gpp_bad_rounded
                          : Icons.verified_user_outlined,
                      size: 20,
                      color: sigFocused ? t64.danger : t64.success,
                    ),
                    Text(
                      'Android 安装包签名兼容预检',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                    _extTvPill(
                      t64,
                      '#361',
                      tone: sigFocused ? t64.danger : t64.success,
                      fontSize: 11,
                    ),
                    if (sigFocused)
                      _extTvPill(
                        t64,
                        '签名不一致 · 已阻止覆盖安装',
                        tone: t64.danger,
                        icon: Icons.block_rounded,
                        fontSize: 11,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _extTvCard(
                  t64,
                  radius: 12,
                  color: t64.surfaceSecondary,
                  topRim: false,
                  child: Padding(
                    padding: const EdgeInsets.all(11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '已装正式版 · com.mystyle.purelive',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: t64.ink,
                                ),
                              ),
                            ),
                            _extTvPill(
                              t64,
                              'Release 签名',
                              tone: t64.inkMuted,
                              fontSize: 10.5,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'SHA-256: 4A:91:C8:30:...:7B:E2',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: t64.inkMuted,
                            fontFeatures: _extTvTabular,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Divider(
                            height: 0.75,
                            thickness: 0.75,
                            color: t64.hairline,
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                sigFocused
                                    ? '候选更新包 · com.mystyle.purelive (不匹配)'
                                    : '6.4 测试隔离包 · com.mystyle.purelive.astra',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: sigFocused ? t64.danger : t64.accent,
                                ),
                              ),
                            ),
                            _extTvPill(
                              t64,
                              sigFocused ? '签名冲突阻断' : '并存零冲突',
                              tone: sigFocused ? t64.danger : t64.success,
                              fontSize: 10.5,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'SHA-256: B8:3C:11:F4:...:4D:9F · v6.4.0+16401',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: sigFocused ? t64.danger : t64.inkMuted,
                            fontFeatures: _extTvTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  sigFocused
                      ? '阻断原因：同包名证书指纹不一致（4A:91 ≠ B8:3C），已停止调起系统安装器。请改用正式签名包或安装独立隔离包 com.mystyle.purelive.astra。'
                      : '独立 applicationId 并存隔离：升级前自动比对签名字节指纹，杜绝「签名不一致导致安装失败」。',
                  style: TextStyle(
                    fontSize: 12,
                    color: sigFocused ? t64.danger : t64.inkMuted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        );

        final vodCard = _extTvCard(
          t64,
          borderColor: replayFocused
              ? t64.accent.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth: replayFocused ? 2.0 : t64.borderWidth,
          shadows: replayFocused
              ? [
                  BoxShadow(
                    color: t64.accent.withValues(alpha: 0.24),
                    blurRadius: 16,
                  ),
                ]
              : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          Icons.fast_forward_rounded,
                          size: 20,
                          color: t64.accent,
                        ),
                        Text(
                          '录播进退锚点保护',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        _extTvPill(t64, '#360', fontSize: 11),
                      ],
                    ),
                    _extTvPill(
                      t64,
                      'Anchor-Locked',
                      tone: t64.success,
                      icon: Icons.anchor_rounded,
                      fontSize: 11,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          VodSeekAnchorModel.formatPts(_vod.currentSeconds),
                          key: const ValueKey('vod-pts-current'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                            fontFeatures: _extTvTabular,
                          ),
                        ),
                        Text(
                          ' / ${VodSeekAnchorModel.formatPts(_vod.durationSeconds)}',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: t64.inkMuted,
                            fontFeatures: _extTvTabular,
                          ),
                        ),
                      ],
                    ),
                    if (_vod.lastDelta != 0)
                      _extTvPill(
                        t64,
                        '${VodSeekAnchorModel.formatPts(_vod.anchorSeconds)} ${_vod.lastDelta > 0 ? '+${_vod.lastDelta}s' : '${_vod.lastDelta}s'} → ${VodSeekAnchorModel.formatPts(_vod.currentSeconds)}',
                        tone: t64.accent,
                        fontSize: 11.5,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Slider(
                  key: const ValueKey('vod-pts-slider'),
                  value: _vod.currentSeconds.toDouble(),
                  min: 0,
                  max: _vod.durationSeconds.toDouble(),
                  onChanged: (v) => _vod.scrubTo(v.round()),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          key: const ValueKey('vod-seek-back'),
                          style: FilledButton.styleFrom(
                            shape: SurfaceScale64.squircle(10),
                          ),
                          onPressed: () => _vod.seekBy(-10),
                          icon: const Icon(Icons.replay_10_rounded, size: 18),
                          label: const Text('-10s'),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('vod-seek-fwd'),
                          style: FilledButton.styleFrom(
                            shape: SurfaceScale64.squircle(10),
                          ),
                          onPressed: () => _vod.seekBy(10),
                          icon: const Icon(Icons.forward_10_rounded, size: 18),
                          label: const Text('+10s'),
                        ),
                      ],
                    ),
                    Text(
                      '基于当前媒体 PTS 相对偏移，绝不回跳 00:00',
                      style: TextStyle(fontSize: 11.5, color: t64.inkMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

        return _extTvScaffold(
          context: context,
          spec: widget.spec,
          title: '多镜像更新 · 签名预检 · 录播锚点',
          issueTag: '#362(4) · #361 · #360',
          subtitle: 'GitHub 超时自动切源、Android 签名兼容诊断与 VOD 相对进度保护',
          onBack: widget.onBack,
          body: ListView(
            primary: false,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 11, child: mirrorCard),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 10,
                      child: Column(
                        children: [
                          signatureCard,
                          const SizedBox(height: 14),
                          vodCard,
                        ],
                      ),
                    ),
                  ],
                )
              else if (sigFocused) ...[
                signatureCard,
                const SizedBox(height: 12),
                mirrorCard,
                const SizedBox(height: 12),
                vodCard,
              ] else if (replayFocused) ...[
                vodCard,
                const SizedBox(height: 12),
                mirrorCard,
                const SizedBox(height: 12),
                signatureCard,
              ] else ...[
                mirrorCard,
                const SizedBox(height: 12),
                signatureCard,
                const SizedBox(height: 12),
                vodCard,
              ],
            ],
          ),
        );
      },
    );
  }
}
