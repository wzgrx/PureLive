import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design64/async_action64.dart';
import '../design64/interaction_64.dart';
import '../design64/liquid_glass_surface64.dart';
import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

const List<ui.FontFeature> _bsTabular = <ui.FontFeature>[
  ui.FontFeature.tabularFigures(),
];

/// Extension surface builder for PureLive 6.4 Blindspots & Resilience Pack
/// (`system.resilience_matrix`, `system.perf_frame_budget`,
/// `system.a11y_privacy_i18n`, `system.hardware_schedule`).
Widget? buildExtBlindspots64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'system.resilience_matrix' => _ResilienceMatrixSurface(
      key: ValueKey(spec.id),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'system.perf_frame_budget' => _PerfFrameBudgetSurface(
      key: ValueKey(spec.id),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'system.a11y_privacy_i18n' => _A11yPrivacyI18nSurface(
      key: ValueKey(spec.id),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'system.hardware_schedule' => _HardwareScheduleSurface(
      key: ValueKey(spec.id),
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    _ => null,
  };
}

// ---------------------------------------------------------------------------
// 1. Pure Deterministic Models (independently unit-tested)
// ---------------------------------------------------------------------------

enum ResilienceFocusMode { network, agegate, audioonly }

/// Weak-network adaptive downgrade, CDN failover, WebSocket exponential
/// backoff (#326), platform age-gate guard (#343/#228), and audio-only fallback.
class ResilienceRecoveryModel extends ChangeNotifier {
  ResilienceRecoveryModel({String stage = 'main'}) {
    applyStage(stage);
  }

  static const List<String> bitrates = <String>[
    '原画 1080P60 (8.4 Mbps)',
    '超清 720P (3.2 Mbps)',
    '高清 480P (1.4 Mbps)',
    '流畅 360P (0.6 Mbps)',
  ];

  static const List<String> cdnLines = <String>[
    '线路 1 (BGP 主节点)',
    '线路 2 (QUIC 边缘)',
    '线路 3 (海外专线)',
  ];

  static const List<(String id, String title, String issue, String detail)>
  ageGateGuards = <(String, String, String, String)>[
    ('soop', 'SOOP 年龄验证受限', '#343', '主播开启成年人内容限制，需完成账号年龄校验或切换公开源'),
    ('youtube', 'YouTube 登录态受限', '#249', '当前频道要求登录态或免风控 Cookie 令牌方可拉取高清流'),
    ('bilibili', 'B站免登原画限流', '#228', '未登录状态下原画码率已降级至 720P，保留弹幕与字幕'),
  ];

  ResilienceFocusMode _mode = ResilienceFocusMode.network;
  int _bitrateIndex = 1;
  int _cdnIndex = 1;
  int _wsAttempt = 2;
  bool _wsConnected = false;
  int _failoverCountdownSec = 4;
  int _selectedGuardIndex = 0;
  String _lastFallbackAction = '待选择非破坏性兜底策略';
  bool _audioOnly = false;
  bool _keepCaptionsInAudio = true;
  bool _keepDanmakuInAudio = true;

  ResilienceFocusMode get mode => _mode;
  int get bitrateIndex => _bitrateIndex;
  int get cdnIndex => _cdnIndex;
  int get wsAttempt => _wsAttempt;
  bool get wsConnected => _wsConnected;
  int get backoffSeconds => _wsConnected ? 0 : (1 << _wsAttempt).clamp(2, 30);
  int get failoverCountdownSec => _failoverCountdownSec;
  int get selectedGuardIndex => _selectedGuardIndex;
  String get lastFallbackAction => _lastFallbackAction;
  bool get audioOnly => _audioOnly;
  bool get keepCaptionsInAudio => _keepCaptionsInAudio;
  bool get keepDanmakuInAudio => _keepDanmakuInAudio;
  int get audioBitrateKbps => 128;
  int get bandwidthSavedPct => _audioOnly ? 94 : 62;

  void applyStage(String stage) {
    switch (stage) {
      case 'agegate':
        _mode = ResilienceFocusMode.agegate;
        _selectedGuardIndex = 0;
        _audioOnly = false;
        _bitrateIndex = 1;
        _cdnIndex = 1;
        _wsConnected = true;
        _wsAttempt = 0;
        _failoverCountdownSec = 0;
        _lastFallbackAction = '检测到 SOOP 年龄验证 (#343)，请选择安全回退方式';
      case 'audioonly':
        _mode = ResilienceFocusMode.audioonly;
        _audioOnly = true;
        _keepCaptionsInAudio = true;
        _keepDanmakuInAudio = true;
        _wsConnected = true;
        _wsAttempt = 0;
        _failoverCountdownSec = 0;
        _bitrateIndex = 3;
      default:
        _mode = ResilienceFocusMode.network;
        _audioOnly = false;
        _bitrateIndex = 1;
        _cdnIndex = 1;
        _wsAttempt = 2;
        _wsConnected = false;
        _failoverCountdownSec = 4;
        _selectedGuardIndex = 0;
        _lastFallbackAction = '待选择非破坏性兜底策略';
    }
    notifyListeners();
  }

  void selectBitrate(int index) {
    _bitrateIndex = index.clamp(0, bitrates.length - 1);
    notifyListeners();
  }

  void selectCdnLine(int index) {
    _cdnIndex = index.clamp(0, cdnLines.length - 1);
    _failoverCountdownSec = 0;
    notifyListeners();
  }

  void advanceBackoffFailure() {
    _wsConnected = false;
    _wsAttempt = (_wsAttempt + 1).clamp(1, 5);
    _failoverCountdownSec = backoffSeconds;
    notifyListeners();
  }

  void triggerReconnectNow() {
    _wsConnected = true;
    _wsAttempt = 0;
    _failoverCountdownSec = 0;
    notifyListeners();
  }

  void selectGuard(int index) {
    _selectedGuardIndex = index.clamp(0, ageGateGuards.length - 1);
    notifyListeners();
  }

  void applyGuardFallback(String actionLabel) {
    _lastFallbackAction = '已执行：$actionLabel';
    if (actionLabel == '降级标清播放') {
      _bitrateIndex = 2;
    } else if (actionLabel == '切换备用节点') {
      _cdnIndex = (_cdnIndex + 1) % cdnLines.length;
    }
    notifyListeners();
  }

  void setAudioOnly(bool value) {
    _audioOnly = value;
    notifyListeners();
  }

  void setKeepCaptionsInAudio(bool value) {
    _keepCaptionsInAudio = value;
    notifyListeners();
  }

  void setKeepDanmakuInAudio(bool value) {
    _keepDanmakuInAudio = value;
    notifyListeners();
  }
}

enum PerfBudgetStage { baseline, storm, unfocused }

/// 120Hz frame-budget guard, 500 msg/s danmaku storm auto-downgrade (#355),
/// and unfocused desktop + custom wallpaper layer caching (#315/#345/#356).
class FrameBudgetGuardModel extends ChangeNotifier {
  FrameBudgetGuardModel({String stage = 'main'}) {
    applyStage(stage);
  }

  PerfBudgetStage _stage = PerfBudgetStage.baseline;
  bool _autoGlassDowngrade = true;
  bool _trackDedupeEnabled = true;
  bool _offscreenEmotePause = true;
  bool _wallpaperLayerCache = true;
  bool _unfocusedCadenceGuard = true;

  PerfBudgetStage get stage => _stage;
  bool get autoGlassDowngrade => _autoGlassDowngrade;
  bool get trackDedupeEnabled => _trackDedupeEnabled;
  bool get offscreenEmotePause => _offscreenEmotePause;
  bool get wallpaperLayerCache => _wallpaperLayerCache;
  bool get unfocusedCadenceGuard => _unfocusedCadenceGuard;

  int get danmakuPerSec => switch (_stage) {
    PerfBudgetStage.storm => 500,
    PerfBudgetStage.unfocused => 36,
    PerfBudgetStage.baseline => 48,
  };

  MaterialityTier64 get activeGlassTier => switch (_stage) {
    PerfBudgetStage.storm =>
      _autoGlassDowngrade
          ? MaterialityTier64.frostedStatic
          : MaterialityTier64.liquidGlass,
    PerfBudgetStage.unfocused => MaterialityTier64.frostedStatic,
    PerfBudgetStage.baseline => MaterialityTier64.liquidGlass,
  };

  int get mergeRatePct => switch (_stage) {
    PerfBudgetStage.storm => _trackDedupeEnabled ? 34 : 0,
    PerfBudgetStage.unfocused => _trackDedupeEnabled ? 12 : 0,
    PerfBudgetStage.baseline => _trackDedupeEnabled ? 8 : 0,
  };

  int get fps => switch (_stage) {
    PerfBudgetStage.baseline => 120,
    PerfBudgetStage.storm =>
      (_autoGlassDowngrade ? 64 : 44) +
          (_trackDedupeEnabled ? 6 : 0) +
          (_offscreenEmotePause ? 4 : 0),
    PerfBudgetStage.unfocused => _unfocusedCadenceGuard ? 60 : 28,
  };

  double get frameMs => switch (_stage) {
    PerfBudgetStage.baseline => 6.4,
    PerfBudgetStage.storm => _autoGlassDowngrade ? 11.4 : 21.8,
    PerfBudgetStage.unfocused => _wallpaperLayerCache ? 8.6 : 18.2,
  };

  bool get glassDowngraded =>
      _stage == PerfBudgetStage.storm && _autoGlassDowngrade;

  void applyStage(String stage) {
    switch (stage) {
      case 'storm':
        _stage = PerfBudgetStage.storm;
        _autoGlassDowngrade = true;
        _trackDedupeEnabled = true;
        _offscreenEmotePause = true;
        _wallpaperLayerCache = true;
        _unfocusedCadenceGuard = true;
      case 'unfocused':
        _stage = PerfBudgetStage.unfocused;
        _autoGlassDowngrade = true;
        _trackDedupeEnabled = true;
        _offscreenEmotePause = true;
        _wallpaperLayerCache = true;
        _unfocusedCadenceGuard = true;
      default:
        _stage = PerfBudgetStage.baseline;
        _autoGlassDowngrade = true;
        _trackDedupeEnabled = true;
        _offscreenEmotePause = true;
        _wallpaperLayerCache = true;
        _unfocusedCadenceGuard = true;
    }
    notifyListeners();
  }

  void setStage(PerfBudgetStage next) {
    _stage = next;
    notifyListeners();
  }

  void toggleAutoGlassDowngrade(bool v) {
    _autoGlassDowngrade = v;
    notifyListeners();
  }

  void toggleTrackDedupe(bool v) {
    _trackDedupeEnabled = v;
    notifyListeners();
  }

  void toggleOffscreenEmotePause(bool v) {
    _offscreenEmotePause = v;
    notifyListeners();
  }

  void toggleWallpaperLayerCache(bool v) {
    _wallpaperLayerCache = v;
    notifyListeners();
  }

  void toggleUnfocusedCadenceGuard(bool v) {
    _unfocusedCadenceGuard = v;
    notifyListeners();
  }
}

enum A11yAuditFocus { accessibility, privacy, i18n }

/// Accessibility dual-encoding, boss-key privacy redaction (WebDAV 7-category
/// secret exclusion), and 14-language 2.5x long-string expansion audit model.
class A11yPrivacyI18nModel extends ChangeNotifier {
  A11yPrivacyI18nModel({String stage = 'main'}) {
    applyStage(stage);
  }

  static const List<double> fontScaleSteps = <double>[1.0, 1.5, 2.0];
  static const List<String> localeCodes = <String>['zh', 'de', 'ru'];

  A11yAuditFocus _focus = A11yAuditFocus.accessibility;
  int _scaleIndex = 1;
  bool _privacyMasked = false;
  int _localeIndex = 0;

  A11yAuditFocus get focus => _focus;
  int get scaleIndex => _scaleIndex;
  double get previewScale => fontScaleSteps[_scaleIndex];
  bool get privacyMasked => _privacyMasked;
  int get localeIndex => _localeIndex;
  String get localeCode => localeCodes[_localeIndex];

  static const List<(String label, String rawValue, String category)>
  sensitiveItems = <(String, String, String)>[
    ('代理订阅地址', 'https://sub.tokyo-edge.example/v2/purelive?token=a8f9', 'WebDAV 排除'),
    ('B站 / 斗鱼 Cookie', 'SESSDATA=9e31c4...; acf_auth=72a9...', 'WebDAV 排除'),
    ('AI 翻译 API Key', 'sk-opencode-live-91f2a7c8d03e', 'WebDAV 排除'),
    ('最近观看历史', '山野阿澈 · 深夜窑炉 · 阿岚在路上 (12 条)', '老板键遮罩'),
    ('关注分组清单', '常看 18 间 · 海外 9 间 · 深夜电台 6 间', '老板键遮罩'),
  ];

  String redact(String raw) => _privacyMasked ? '••••••' : raw;

  Map<String, String> get localizedStrings => switch (localeCode) {
    'de' => const <String, String>{
      'badge': 'DE 德语 · 2.5x 膨胀压测',
      'caption': 'Echtzeit-Untertitel & Übersetzung',
      'proxy': 'Abonnement-Proxy automatisch wechseln',
      'chat': 'Chat-Anzeigeeinstellungen konfigurieren',
      'action': 'Wiedergabequalität automatisch anpassen',
    },
    'ru' => const <String, String>{
      'badge': 'RU 俄语 · 长词膨胀压测',
      'caption': 'Субтитры и перевод в реальном времени',
      'proxy': 'Автоматическое переключение прокси-узла',
      'chat': 'Настройки отображения чата',
      'action': 'Применить резервный маршрут потока',
    },
    _ => const <String, String>{
      'badge': 'ZH 简体中文 · 基准参照',
      'caption': '实时字幕与翻译设置',
      'proxy': '订阅代理自动优选切换',
      'chat': '弹幕与聊天显示配置',
      'action': '自动应用备用播放线路',
    },
  };

  void applyStage(String stage) {
    switch (stage) {
      case 'privacy':
        _focus = A11yAuditFocus.privacy;
        _privacyMasked = true;
        _localeIndex = 0;
        _scaleIndex = 0;
      case 'i18n_de':
        _focus = A11yAuditFocus.i18n;
        _privacyMasked = false;
        _localeIndex = 1;
        _scaleIndex = 0;
      default:
        _focus = A11yAuditFocus.accessibility;
        _privacyMasked = false;
        _localeIndex = 0;
        _scaleIndex = 1;
    }
    notifyListeners();
  }

  void setScaleIndex(int idx) {
    _scaleIndex = idx.clamp(0, fontScaleSteps.length - 1);
    notifyListeners();
  }

  void togglePrivacyMask([bool? value]) {
    _privacyMasked = value ?? !_privacyMasked;
    notifyListeners();
  }

  void setLocaleIndex(int idx) {
    _localeIndex = idx.clamp(0, localeCodes.length - 1);
    notifyListeners();
  }
}

enum HardwareScheduleStage { hardware, storage, schedule }

class RemuxJobEntry {
  RemuxJobEntry({
    required this.filename,
    required this.sizeLabel,
    required this.stateLabel,
    this.completed = false,
  });

  final String filename;
  final String sizeLabel;
  String stateLabel;
  bool completed;
}

/// Multi-monitor (#102/#214), Bluetooth audio focus (#110), per-room volume
/// gain (#108/#349), low-disk/thermal recording guard (#239), and live-alert
/// arbitration + sleep countdown (#225/#293/#324/#351).
class HardwareScheduleModel extends ChangeNotifier {
  HardwareScheduleModel({String stage = 'main'}) {
    applyStage(stage);
  }

  HardwareScheduleStage _stage = HardwareScheduleStage.hardware;
  bool _multiMonitorLink = true;
  bool _bluetoothAutoPause = true;
  bool _bluetoothConnected = true;
  int _roomGainPct = 115;
  bool _smtcPlaying = true;

  double _freeDiskGb = 4.2;
  final double lowDiskThresholdGb = 5.0;
  bool _thermalThrottleActive = true;
  int _deviceTempC = 43;
  final List<RemuxJobEntry> remuxQueue = <RemuxJobEntry>[
    RemuxJobEntry(
      filename: '阿岚在路上_0321_raw.ts',
      sizeLabel: '1.82 GB',
      stateLabel: '断电恢复 · 待封装 MP4',
    ),
    RemuxJobEntry(
      filename: '夜航阿尔卑斯_0320.flv',
      sizeLabel: '940 MB',
      stateLabel: '待封装 MP4',
    ),
  ];

  final List<(String anchor, String platform, String rule)> conflictQueue =
      <(String, String, String)>[
        ('阿岚在路上', '哔哩哔哩', '高优先级 · 立即切入主屏'),
        ('山野阿澈', '虎牙', '排队提醒 · 保留当前播放'),
      ];
  int _sleepModeIndex = 0; // 0 = 30分钟后停止播放, 1 = 播完本场自动关闭
  int _sleepMinutesRemaining = 30;

  HardwareScheduleStage get stage => _stage;
  bool get multiMonitorLink => _multiMonitorLink;
  bool get bluetoothAutoPause => _bluetoothAutoPause;
  bool get bluetoothConnected => _bluetoothConnected;
  int get roomGainPct => _roomGainPct;
  bool get smtcPlaying => _smtcPlaying;
  double get freeDiskGb => _freeDiskGb;
  bool get isLowDisk => _freeDiskGb < lowDiskThresholdGb;
  bool get thermalThrottleActive => _thermalThrottleActive;
  int get deviceTempC => _deviceTempC;
  int get sleepModeIndex => _sleepModeIndex;
  int get sleepMinutesRemaining => _sleepMinutesRemaining;

  void applyStage(String stage) {
    switch (stage) {
      case 'storage':
        _stage = HardwareScheduleStage.storage;
        _freeDiskGb = 4.2;
        _thermalThrottleActive = true;
        _deviceTempC = 43;
      case 'schedule':
        _stage = HardwareScheduleStage.schedule;
        _sleepModeIndex = 0;
        _sleepMinutesRemaining = 30;
      default:
        _stage = HardwareScheduleStage.hardware;
        _multiMonitorLink = true;
        _bluetoothAutoPause = true;
        _bluetoothConnected = true;
        _roomGainPct = 115;
        _smtcPlaying = true;
    }
    notifyListeners();
  }

  void toggleMultiMonitor(bool v) {
    _multiMonitorLink = v;
    notifyListeners();
  }

  void toggleBluetoothAutoPause(bool v) {
    _bluetoothAutoPause = v;
    notifyListeners();
  }

  void simulateBluetoothDisconnect() {
    _bluetoothConnected = !_bluetoothConnected;
    if (!_bluetoothConnected && _bluetoothAutoPause) {
      _smtcPlaying = false;
    }
    notifyListeners();
  }

  void setRoomGainPct(int pct) {
    _roomGainPct = pct.clamp(50, 150);
    notifyListeners();
  }

  void toggleSmtcPlay() {
    _smtcPlaying = !_smtcPlaying;
    notifyListeners();
  }

  void runRemuxRecovery() {
    for (final job in remuxQueue) {
      job.completed = true;
      job.stateLabel = '已无损封装 MP4';
    }
    _freeDiskGb = 6.8;
    _thermalThrottleActive = false;
    _deviceTempC = 38;
    notifyListeners();
  }

  void swapConflictPriority() {
    final first = conflictQueue.removeAt(0);
    final second = conflictQueue.removeAt(0);
    conflictQueue.addAll(<(String, String, String)>[
      (second.$1, second.$2, '高优先级 · 立即切入主屏'),
      (first.$1, first.$2, '排队提醒 · 保留当前播放'),
    ]);
    notifyListeners();
  }

  void setSleepMode(int idx) {
    _sleepModeIndex = idx.clamp(0, 1);
    notifyListeners();
  }

  void adjustSleepMinutes(int delta) {
    _sleepMinutesRemaining = (_sleepMinutesRemaining + delta).clamp(5, 180);
    notifyListeners();
  }
}

// ---------------------------------------------------------------------------
// 2. Shared 6.4 Optical Craft Primitives (scoped to ext_blindspots_64.dart)
// ---------------------------------------------------------------------------

Color _bsToneFg(PureLiveTokens64 t64, Color tone, {Color? bg}) =>
    ensureContrast64(
      tone,
      bg ?? t64.surface,
      minRatio: t64.highContrast ? 7.0 : 4.6,
    );

Widget _bsCard(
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

Widget _bsPill(
  PureLiveTokens64 t64,
  String text, {
  Color? tone,
  Color? fill,
  IconData? icon,
  double fontSize = 11.5,
  bool bold = true,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 3.5,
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
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: fg,
                height: 1.25,
                fontFeatures: _bsTabular,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _bsShell({
  required BuildContext context,
  required SurfaceSpec64 spec,
  required String title,
  required String issueTag,
  required String stageBadge,
  required Color stageTone,
  required String subtitle,
  required VoidCallback onBack,
  required Widget body,
}) {
  final t64 = PureLiveTokens64.of(context);
  final width = MediaQuery.sizeOf(context).width;
  final isTv = spec.tv || width >= 960;
  final compact = width < 480;
  final hPad = isTv ? 28.0 : (compact ? 12.0 : 20.0);
  final vPad = isTv ? 18.0 : (compact ? 10.0 : 14.0);

  return Material(
    color: t64.canvas,
    child: SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TactilePressable64(
                  onTap: onBack,
                  tooltip: '返回',
                  semanticLabel: '返回',
                  borderRadius: BorderRadius.circular(SurfaceScale64.control),
                  child: _bsCard(
                    t64,
                    radius: SurfaceScale64.control,
                    child: SizedBox(
                      width: isTv ? 44 : 40,
                      height: isTv ? 44 : 40,
                      child: Icon(
                        Icons.arrow_back_rounded,
                        size: isTv ? 22 : 20,
                        color: t64.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isTv ? 21 : (compact ? 16 : 18.5),
                              fontWeight: FontWeight.w700,
                              color: t64.ink,
                              letterSpacing: -0.2,
                              height: 1.2,
                            ),
                          ),
                          _bsPill(t64, issueTag, fontSize: 11),
                          _bsPill(
                            t64,
                            stageBadge,
                            tone: stageTone,
                            fontSize: 11,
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
                            fontSize: isTv ? 13.5 : 12,
                            color: t64.inkMuted,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: isTv ? 14 : 10),
            Expanded(child: body),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// 3. system.resilience_matrix (stages: main, agegate, audioonly)
// ---------------------------------------------------------------------------

class _ResilienceMatrixSurface extends StatefulWidget {
  const _ResilienceMatrixSurface({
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
  State<_ResilienceMatrixSurface> createState() =>
      _ResilienceMatrixSurfaceState();
}

class _ResilienceMatrixSurfaceState extends State<_ResilienceMatrixSurface> {
  late final ResilienceRecoveryModel _model;

  @override
  void initState() {
    super.initState();
    _model = ResilienceRecoveryModel(stage: widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _ResilienceMatrixSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _model.applyStage(widget.spec.stage);
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = width >= 880 && textScale <= 1.35;

    return AnimatedBuilder(
      animation: _model,
      builder: (context, _) {
        final stage = _model.mode;
        final stageBadge = switch (stage) {
          ResilienceFocusMode.agegate => '风控与年龄校验护栏',
          ResilienceFocusMode.audioonly => '仅听省流 94% 兜底',
          ResilienceFocusMode.network => '弱网退避与切线恢复',
        };
        final stageTone = switch (stage) {
          ResilienceFocusMode.agegate => t64.warning,
          ResilienceFocusMode.audioonly => t64.success,
          ResilienceFocusMode.network => t64.accent,
        };

        final networkCard = _bsCard(
          t64,
          borderColor: stage == ResilienceFocusMode.network
              ? t64.accent.withValues(alpha: 0.78)
              : t64.cardHairline,
          borderWidth:
              stage == ResilienceFocusMode.network ? 1.8 : t64.borderWidth,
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
                          Icons.network_check_rounded,
                          size: 19,
                          color: t64.accent,
                        ),
                        Text(
                          '弱网降级与指数退避重连',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        _bsPill(t64, '#326', fontSize: 11),
                      ],
                    ),
                    AsyncActionButton64(
                      key: const ValueKey('resilience-reconnect-btn'),
                      icon: Icons.sync_rounded,
                      label: '立即重连',
                      doneLabel: '连接已恢复',
                      backgroundColor: t64.accentSoft,
                      color: t64.onAccentSoft,
                      borderColor: t64.accent.withValues(alpha: 0.35),
                      onAction: () async {
                        _model.triggerReconnectNow();
                        widget.onToast('弹幕 WebSocket 与 CDN 主线路已恢复');
                        return true;
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _bsCard(
                  t64,
                  radius: 12,
                  color: Color.alphaBlend(
                    (_model.wsConnected ? t64.success : t64.warning)
                        .withValues(alpha: t64.isDark ? 0.16 : 0.08),
                    t64.surfaceSecondary,
                  ),
                  borderColor: (_model.wsConnected ? t64.success : t64.warning)
                      .withValues(alpha: 0.38),
                  topRim: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _model.wsConnected
                                  ? Icons.check_circle_rounded
                                  : Icons.schedule_rounded,
                              size: 18,
                              color: _model.wsConnected
                                  ? t64.success
                                  : t64.warning,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _model.wsConnected
                                    ? '弹幕 WebSocket 已连接 · 0 丢包'
                                    : '第 ${_model.wsAttempt} 次重连 · ${_model.backoffSeconds}s 后重试',
                                key: const ValueKey('resilience-ws-status'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: t64.ink,
                                  fontFeatures: _bsTabular,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '切线倒计时 ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: t64.inkMuted,
                                ),
                              ),
                            ),
                            NumberFlow64(
                              text: '${_model.failoverCountdownSec}s',
                              numericValue:
                                  _model.failoverCountdownSec.toDouble(),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _bsToneFg(
                                  t64,
                                  _model.wsConnected
                                      ? t64.success
                                      : t64.warning,
                                  bg: t64.surfaceSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '自适应清晰度阶梯',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: t64.inkMuted,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (i, label)
                        in ResilienceRecoveryModel.bitrates.indexed)
                      ChoiceChip(
                        key: ValueKey('resilience-bitrate-$i'),
                        label: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontFeatures: _bsTabular,
                          ),
                        ),
                        showCheckmark: false,
                        selected: _model.bitrateIndex == i,
                        onSelected: (_) => _model.selectBitrate(i),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'CDN 线路自动故障转移',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: t64.inkMuted,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (i, line)
                        in ResilienceRecoveryModel.cdnLines.indexed)
                      ChoiceChip(
                        key: ValueKey('resilience-cdn-$i'),
                        label: Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        showCheckmark: false,
                        selected: _model.cdnIndex == i,
                        onSelected: (_) => _model.selectCdnLine(i),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );

        final ageGateCard = _bsCard(
          t64,
          borderColor: stage == ResilienceFocusMode.agegate
              ? t64.warning.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth:
              stage == ResilienceFocusMode.agegate ? 2.0 : t64.borderWidth,
          shadows: stage == ResilienceFocusMode.agegate
              ? [
                  BoxShadow(
                    color: t64.warning.withValues(alpha: 0.24),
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
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 19,
                      color: t64.warning,
                    ),
                    Text(
                      '风控 / 年龄限制 / 免登限流护栏',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                    _bsPill(
                      t64,
                      '#343 · #228',
                      tone: t64.warning,
                      fontSize: 11,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final (i, g)
                    in ResilienceRecoveryModel.ageGateGuards.indexed) ...[
                  if (i > 0) const SizedBox(height: 6),
                  InkWell(
                    key: ValueKey('resilience-guard-${g.$1}'),
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => _model.selectGuard(i),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: _model.selectedGuardIndex == i
                            ? t64.accentSoft
                            : t64.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          11,
                          side: BorderSide(
                            color: _model.selectedGuardIndex == i
                                ? t64.warning
                                : t64.cardHairline,
                            width: _model.selectedGuardIndex == i ? 1.5 : 0.75,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  g.$2,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: t64.ink,
                                  ),
                                ),
                                _bsPill(
                                  t64,
                                  g.$3,
                                  tone: t64.warning,
                                  fontSize: 10.5,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              g.$4,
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
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final action in const [
                      ('open', '打开官网验证', Icons.open_in_browser_rounded),
                      ('sd', '降级标清播放', Icons.sd_outlined),
                      ('node', '切换备用节点', Icons.alt_route_rounded),
                    ])
                      FilledButton.tonalIcon(
                        key: ValueKey('resilience-fallback-${action.$1}'),
                        style: FilledButton.styleFrom(
                          shape: SurfaceScale64.squircle(10),
                        ),
                        onPressed: () {
                          _model.applyGuardFallback(action.$2);
                          widget.onToast('已执行非破坏性回退：${action.$2}');
                        },
                        icon: Icon(action.$3, size: 16),
                        label: Text(action.$2),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _model.lastFallbackAction,
                  key: const ValueKey('resilience-guard-result'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _bsToneFg(t64, t64.accent),
                  ),
                ),
              ],
            ),
          ),
        );

        final audioOnlyCard = _bsCard(
          t64,
          borderColor: stage == ResilienceFocusMode.audioonly || _model.audioOnly
              ? t64.success.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth: stage == ResilienceFocusMode.audioonly || _model.audioOnly
              ? 2.0
              : t64.borderWidth,
          shadows: stage == ResilienceFocusMode.audioonly
              ? [
                  BoxShadow(
                    color: t64.success.withValues(alpha: 0.24),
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
                          Icons.headphones_rounded,
                          size: 19,
                          color: t64.success,
                        ),
                        Text(
                          '仅听省流模式',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        _bsPill(
                          t64,
                          '${_model.audioBitrateKbps} kbps AAC',
                          tone: t64.success,
                          fontSize: 11,
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '省流 ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: t64.inkMuted,
                            ),
                          ),
                        ),
                        NumberFlow64(
                          text: '${_model.bandwidthSavedPct}%',
                          numericValue: _model.bandwidthSavedPct.toDouble(),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: _bsToneFg(t64, t64.success),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  key: const ValueKey('resilience-audioonly-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '视频解码卡顿时自动切入仅听模式',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: t64.ink,
                    ),
                  ),
                  subtitle: Text(
                    '128 kbps AAC · 省流 94% · 实时字幕与弹幕持续在线',
                    style: TextStyle(
                      fontSize: 12,
                      color: t64.inkMuted,
                      fontFeatures: _bsTabular,
                    ),
                  ),
                  value: _model.audioOnly,
                  onChanged: _model.setAudioOnly,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      label: const Text('保留实时字幕'),
                      selected: _model.keepCaptionsInAudio,
                      onSelected: _model.setKeepCaptionsInAudio,
                    ),
                    FilterChip(
                      label: const Text('保留弹幕流'),
                      selected: _model.keepDanmakuInAudio,
                      onSelected: _model.setKeepDanmakuInAudio,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

        final orderedNarrow = switch (stage) {
          ResilienceFocusMode.agegate => <Widget>[
            ageGateCard,
            const SizedBox(height: 12),
            networkCard,
            const SizedBox(height: 12),
            audioOnlyCard,
          ],
          ResilienceFocusMode.audioonly => <Widget>[
            audioOnlyCard,
            const SizedBox(height: 12),
            networkCard,
            const SizedBox(height: 12),
            ageGateCard,
          ],
          ResilienceFocusMode.network => <Widget>[
            networkCard,
            const SizedBox(height: 12),
            ageGateCard,
            const SizedBox(height: 12),
            audioOnlyCard,
          ],
        };

        return _bsShell(
          context: context,
          spec: widget.spec,
          title: '弱网故障恢复与仅听兜底',
          issueTag: '#15 · #228 · #326 · #343',
          stageBadge: stageBadge,
          stageTone: stageTone,
          subtitle: '自适应降码率、WebSocket 指数退避重连、平台风控护栏与 94% 省流仅听',
          onBack: widget.onBack,
          body: ListView(
            primary: false,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 11,
                      child: stage == ResilienceFocusMode.agegate
                          ? ageGateCard
                          : stage == ResilienceFocusMode.audioonly
                          ? Column(
                              children: [
                                audioOnlyCard,
                                const SizedBox(height: 12),
                                networkCard,
                              ],
                            )
                          : networkCard,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 10,
                      child: Column(
                        children: [
                          if (stage == ResilienceFocusMode.agegate) ...[
                            networkCard,
                            const SizedBox(height: 12),
                            audioOnlyCard,
                          ] else if (stage ==
                              ResilienceFocusMode.audioonly) ...[
                            ageGateCard,
                          ] else ...[
                            ageGateCard,
                            const SizedBox(height: 12),
                            audioOnlyCard,
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              else
                ...orderedNarrow,
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 4. system.perf_frame_budget (stages: main, storm, unfocused)
// ---------------------------------------------------------------------------

class _PerfFrameBudgetSurface extends StatefulWidget {
  const _PerfFrameBudgetSurface({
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
  State<_PerfFrameBudgetSurface> createState() =>
      _PerfFrameBudgetSurfaceState();
}

class _PerfFrameBudgetSurfaceState extends State<_PerfFrameBudgetSurface> {
  late final FrameBudgetGuardModel _model;

  @override
  void initState() {
    super.initState();
    _model = FrameBudgetGuardModel(stage: widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _PerfFrameBudgetSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _model.applyStage(widget.spec.stage);
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = width >= 880 && textScale <= 1.35;

    return AnimatedBuilder(
      animation: _model,
      builder: (context, _) {
        final stage = _model.stage;
        final stageBadge = switch (stage) {
          PerfBudgetStage.storm => '500 条/秒 弹幕风暴护栏',
          PerfBudgetStage.unfocused => '失焦与壁纸缓存审计',
          PerfBudgetStage.baseline => '120Hz 流畅基线',
        };
        final stageTone = switch (stage) {
          PerfBudgetStage.storm => t64.warning,
          PerfBudgetStage.unfocused => t64.accent,
          PerfBudgetStage.baseline => t64.success,
        };

        Widget metricTile(
          String label,
          String valueText,
          double numeric,
          Color tone,
        ) => _bsCard(
          t64,
          radius: 12,
          color: t64.surfaceSecondary,
          topRim: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: t64.inkMuted),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: NumberFlow64(
                    text: valueText,
                    numericValue: numeric,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: _bsToneFg(t64, tone, bg: t64.surfaceSecondary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        final telemetryCard = _bsCard(
          t64,
          borderColor: stageTone.withValues(alpha: 0.72),
          borderWidth: 1.8,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleCursorTabBar64(
                  style: CursorBarStyle64.capsule,
                  compact: width < 480 || textScale > 1.15,
                  expandSlots: true,
                  selectedIndex: stage.index,
                  onSelect: (i) =>
                      _model.setStage(PerfBudgetStage.values[i]),
                  items: const [
                    CursorTabItem64(
                      key: ValueKey('perf-tab-base'),
                      id: 'base',
                      label: '120Hz 基线',
                    ),
                    CursorTabItem64(
                      key: ValueKey('perf-tab-storm'),
                      id: 'storm',
                      label: '500条/秒 风暴',
                    ),
                    CursorTabItem64(
                      key: ValueKey('perf-tab-unfocused'),
                      id: 'unfocused',
                      label: '失焦壁纸',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, box) {
                    final cols = box.maxWidth >= 560
                        ? 4
                        : (box.maxWidth >= 220 ? 2 : 1);
                    final tileW =
                        ((box.maxWidth - (cols - 1) * 8) / cols).floorToDouble();
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: tileW,
                          child: metricTile(
                            '实时帧率',
                            '${_model.fps} fps',
                            _model.fps.toDouble(),
                            _model.fps >= 60 ? t64.success : t64.danger,
                          ),
                        ),
                        SizedBox(
                          width: tileW,
                          child: metricTile(
                            '单帧耗时',
                            '${_model.frameMs.toStringAsFixed(1)} ms',
                            _model.frameMs,
                            _model.frameMs <= 16.6 ? t64.accent : t64.danger,
                          ),
                        ),
                        SizedBox(
                          width: tileW,
                          child: metricTile(
                            '弹幕洪峰',
                            '${_model.danmakuPerSec} 条/秒',
                            _model.danmakuPerSec.toDouble(),
                            stage == PerfBudgetStage.storm
                                ? t64.warning
                                : t64.ink,
                          ),
                        ),
                        SizedBox(
                          width: tileW,
                          child: metricTile(
                            '去重合并率 (#355)',
                            '${_model.mergeRatePct}%',
                            _model.mergeRatePct.toDouble(),
                            t64.accent,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                LiquidGlassSurface64(
                  overVideo:
                      _model.activeGlassTier != MaterialityTier64.liquidGlass,
                  borderRadius: 14,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                _model.glassDowngraded
                                    ? Icons.shield_rounded
                                    : Icons.blur_on_rounded,
                                size: 18,
                                color: _model.glassDowngraded
                                    ? t64.warning
                                    : t64.accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _model.glassDowngraded
                                    ? 'overVideo 静态玻璃降级已触发 (Refractive -> FrostedStatic)'
                                    : stage == PerfBudgetStage.unfocused
                                    ? '壁纸离屏纹理已缓存 · 页面切换零镂空 (#315/#345)'
                                    : '当前材质层：${_model.activeGlassTier.label} (120Hz 预算充裕)',
                                key: const ValueKey('perf-glass-banner'),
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
                        const SizedBox(height: 6),
                        _bsPill(
                          t64,
                          _model.activeGlassTier.key,
                          tone: stageTone,
                          fontSize: 11,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        final stormGuardsCard = _bsCard(
          t64,
          borderColor: stage == PerfBudgetStage.storm
              ? t64.warning.withValues(alpha: 0.80)
              : t64.cardHairline,
          borderWidth:
              stage == PerfBudgetStage.storm ? 1.8 : t64.borderWidth,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.bolt_rounded, size: 19, color: t64.warning),
                    Text(
                      '弹幕风暴防掉帧护栏',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                    _bsPill(
                      t64,
                      _model.fps >= 60
                          ? 'FPS ${_model.fps} 锁定'
                          : 'FPS ${_model.fps} 掉帧告警',
                      tone: _model.fps >= 60 ? t64.success : t64.danger,
                      fontSize: 11,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  key: const ValueKey('perf-glass-downgrade-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'overVideo 静态玻璃自动降级',
                    style: TextStyle(fontSize: 13.5, color: t64.ink),
                  ),
                  subtitle: Text(
                    '高密洪峰时自动关闭实时模糊与折射，消除 GPU 帧预算峰值',
                    style: TextStyle(fontSize: 12, color: t64.inkMuted),
                  ),
                  value: _model.autoGlassDowngrade,
                  onChanged: _model.toggleAutoGlassDowngrade,
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('perf-dedupe-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '弹幕轨道防重合去重 (#355)',
                    style: TextStyle(fontSize: 13.5, color: t64.ink),
                  ),
                  subtitle: Text(
                    '刷屏重复消息实时折叠合并，当前合并率 ${_model.mergeRatePct}%',
                    style: TextStyle(
                      fontSize: 12,
                      color: t64.inkMuted,
                      fontFeatures: _bsTabular,
                    ),
                  ),
                  value: _model.trackDedupeEnabled,
                  onChanged: _model.toggleTrackDedupe,
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('perf-emote-pause-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '离屏动态表情自动暂停解码',
                    style: TextStyle(fontSize: 13.5, color: t64.ink),
                  ),
                  subtitle: Text(
                    '视口外 WebP/APNG 动图挂起光栅化，防止主线程抖动',
                    style: TextStyle(fontSize: 12, color: t64.inkMuted),
                  ),
                  value: _model.offscreenEmotePause,
                  onChanged: _model.toggleOffscreenEmotePause,
                ),
              ],
            ),
          ),
        );

        final unfocusedCard = _bsCard(
          t64,
          borderColor: stage == PerfBudgetStage.unfocused
              ? t64.accent.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth:
              stage == PerfBudgetStage.unfocused ? 1.8 : t64.borderWidth,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.desktop_windows_rounded,
                      size: 19,
                      color: t64.accent,
                    ),
                    Text(
                      '桌面失焦窗口与自定义壁纸审计',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                    _bsPill(t64, '#315 · #345 · #356', fontSize: 11),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  key: const ValueKey('perf-wallpaper-cache-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '背景壁纸离屏纹理缓存 (#315/#345)',
                    style: TextStyle(fontSize: 13.5, color: t64.ink),
                  ),
                  subtitle: Text(
                    '路由切换保持底层背景帧常驻，彻底根治翻页镂空闪白',
                    style: TextStyle(fontSize: 12, color: t64.inkMuted),
                  ),
                  value: _model.wallpaperLayerCache,
                  onChanged: _model.toggleWallpaperLayerCache,
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('perf-unfocused-cadence-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '失焦窗口弹幕稳频调度器 (#356)',
                    style: TextStyle(fontSize: 13.5, color: t64.ink),
                  ),
                  subtitle: Text(
                    '桌面窗口失去 OS 焦点时保持平滑 60Hz 弹幕步进，不积压不突跳',
                    style: TextStyle(fontSize: 12, color: t64.inkMuted),
                  ),
                  value: _model.unfocusedCadenceGuard,
                  onChanged: _model.toggleUnfocusedCadenceGuard,
                ),
              ],
            ),
          ),
        );

        return _bsShell(
          context: context,
          spec: widget.spec,
          title: '120Hz 帧预算与防卡顿护栏',
          issueTag: '#306 · #315 · #345 · #355 · #356',
          stageBadge: stageBadge,
          stageTone: stageTone,
          subtitle: '海量弹幕风暴自动降级、轨道去重、壁纸缓存与桌面失焦稳频',
          onBack: widget.onBack,
          body: ListView(
            primary: false,
            children: [
              telemetryCard,
              const SizedBox(height: 12),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: stage == PerfBudgetStage.unfocused
                          ? unfocusedCard
                          : stormGuardsCard,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: stage == PerfBudgetStage.unfocused
                          ? stormGuardsCard
                          : unfocusedCard,
                    ),
                  ],
                )
              else if (stage == PerfBudgetStage.unfocused) ...[
                unfocusedCard,
                const SizedBox(height: 12),
                stormGuardsCard,
              ] else ...[
                stormGuardsCard,
                const SizedBox(height: 12),
                unfocusedCard,
              ],
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 5. system.a11y_privacy_i18n (stages: main, privacy, i18n_de)
// ---------------------------------------------------------------------------

class _A11yPrivacyI18nSurface extends StatefulWidget {
  const _A11yPrivacyI18nSurface({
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
  State<_A11yPrivacyI18nSurface> createState() =>
      _A11yPrivacyI18nSurfaceState();
}

class _A11yPrivacyI18nSurfaceState extends State<_A11yPrivacyI18nSurface> {
  late final A11yPrivacyI18nModel _model;

  @override
  void initState() {
    super.initState();
    _model = A11yPrivacyI18nModel(stage: widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _A11yPrivacyI18nSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _model.applyStage(widget.spec.stage);
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = width >= 900 && textScale <= 1.35;

    return AnimatedBuilder(
      animation: _model,
      builder: (context, _) {
        final focus = _model.focus;
        final stageBadge = switch (focus) {
          A11yAuditFocus.privacy => '老板键隐私遮罩已开启',
          A11yAuditFocus.i18n => 'DE/RU 2.5x 长文本膨胀',
          A11yAuditFocus.accessibility => '色盲双编码 · 大字号 · 读屏',
        };
        final stageTone = switch (focus) {
          A11yAuditFocus.privacy => t64.danger,
          A11yAuditFocus.i18n => t64.warning,
          A11yAuditFocus.accessibility => t64.accent,
        };

        final a11yCard = _bsCard(
          t64,
          borderColor: focus == A11yAuditFocus.accessibility
              ? t64.accent.withValues(alpha: 0.78)
              : t64.cardHairline,
          borderWidth:
              focus == A11yAuditFocus.accessibility ? 1.8 : t64.borderWidth,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.accessibility_new_rounded,
                      size: 19,
                      color: t64.accent,
                    ),
                    Text(
                      '色盲双编码与大字号读屏审计',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '形状 + 图标 + 文案三重编码（绝不依赖单一颜色）',
                  style: TextStyle(fontSize: 12, color: t64.inkMuted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _bsPill(
                      t64,
                      '直播中 · 实心圆',
                      tone: t64.liveDot,
                      icon: Icons.play_circle_filled_rounded,
                    ),
                    _bsPill(
                      t64,
                      '未开播 · 方形停驻',
                      tone: t64.inkMuted,
                      icon: Icons.stop_rounded,
                    ),
                    _bsPill(
                      t64,
                      'VPN 健康 38ms',
                      tone: t64.success,
                      icon: Icons.verified_user_rounded,
                    ),
                    _bsPill(
                      t64,
                      'VPN 降级预警',
                      tone: t64.warning,
                      icon: Icons.warning_amber_rounded,
                    ),
                    _bsPill(
                      t64,
                      'SC 最高档 ¥2000',
                      tone: t64.danger,
                      icon: Icons.diamond_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SingleCursorTabBar64(
                  style: CursorBarStyle64.capsule,
                  compact: true,
                  expandSlots: true,
                  selectedIndex: _model.scaleIndex,
                  onSelect: _model.setScaleIndex,
                  items: const [
                    CursorTabItem64(
                      key: ValueKey('a11y-scale-10'),
                      id: 's10',
                      label: '1.0x',
                    ),
                    CursorTabItem64(
                      key: ValueKey('a11y-scale-15'),
                      id: 's15',
                      label: '1.5x',
                    ),
                    CursorTabItem64(
                      key: ValueKey('a11y-scale-20'),
                      id: 's20',
                      label: '2.0x',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Semantics(
                  container: true,
                  button: true,
                  label: '直播间阿岚在路上，状态直播中，VPN 健康 38 毫秒，双击进入房间',
                  child: InkWell(
                    key: const ValueKey('a11y-enter-room-card'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => widget.onToast('已响应读屏激活：进入直播间「阿岚在路上」'),
                    child: _bsCard(
                      t64,
                      radius: 12,
                      color: t64.surfaceSecondary,
                      topRim: false,
                      child: Padding(
                        padding: const EdgeInsets.all(11),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '阿岚在路上 · 4K60 慢直播',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5 * _model.previewScale,
                                fontWeight: FontWeight.w700,
                                color: t64.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'TalkBack / VoiceOver 朗读：直播间「阿岚在路上」，状态直播中，VPN 健康 38 毫秒，双击进入房间。',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: t64.inkMuted,
                                height: 1.4,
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
        );

        final privacyCard = _bsCard(
          t64,
          borderColor: _model.privacyMasked
              ? t64.danger.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth: _model.privacyMasked ? 2.0 : t64.borderWidth,
          shadows: _model.privacyMasked
              ? [
                  BoxShadow(
                    color: t64.danger.withValues(alpha: 0.22),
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
                          _model.privacyMasked
                              ? Icons.visibility_off_rounded
                              : Icons.privacy_tip_outlined,
                          size: 19,
                          color: _model.privacyMasked
                              ? t64.danger
                              : t64.accent,
                        ),
                        Text(
                          '防社死 / 老板键隐私遮罩',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        _bsPill(
                          t64,
                          'WebDAV 7类密钥隔离',
                          tone: t64.success,
                          fontSize: 10.5,
                        ),
                      ],
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('privacy-mask-toggle'),
                      style: FilledButton.styleFrom(
                        shape: SurfaceScale64.squircle(10),
                      ),
                      onPressed: () {
                        _model.togglePrivacyMask();
                        widget.onToast(
                          _model.privacyMasked
                              ? '老板键已开启：5 类敏感字段已脱敏遮罩'
                              : '已解除隐私遮罩',
                        );
                      },
                      icon: Icon(
                        _model.privacyMasked
                            ? Icons.lock_open_rounded
                            : Icons.shield_rounded,
                        size: 16,
                      ),
                      label: Text(_model.privacyMasked ? '解除遮罩' : '开启遮罩'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final (i, item)
                    in A11yPrivacyI18nModel.sensitiveItems.indexed) ...[
                  if (i > 0)
                    Divider(height: 0.75, thickness: 0.75, color: t64.hairline),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: t64.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _model.redact(item.$2),
                                key: ValueKey('privacy-value-$i'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _model.privacyMasked
                                      ? _bsToneFg(t64, t64.danger)
                                      : t64.inkMuted,
                                  fontFeatures: _bsTabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _bsPill(
                          t64,
                          _model.privacyMasked ? '已脱敏' : item.$3,
                          tone: _model.privacyMasked
                              ? t64.danger
                              : t64.inkMuted,
                          fontSize: 10.5,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );

        final loc = _model.localizedStrings;
        final i18nCard = _bsCard(
          t64,
          borderColor: focus == A11yAuditFocus.i18n
              ? t64.warning.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth: focus == A11yAuditFocus.i18n ? 2.0 : t64.borderWidth,
          shadows: focus == A11yAuditFocus.i18n
              ? [
                  BoxShadow(
                    color: t64.warning.withValues(alpha: 0.22),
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
                          Icons.translate_rounded,
                          size: 19,
                          color: t64.warning,
                        ),
                        Text(
                          '14 语言 2.5x 长文本膨胀压测',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                      ],
                    ),
                    _bsPill(
                      t64,
                      loc['badge']!,
                      tone: t64.warning,
                      fontSize: 11,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SingleCursorTabBar64(
                  style: CursorBarStyle64.capsule,
                  compact: true,
                  expandSlots: true,
                  selectedIndex: _model.localeIndex,
                  onSelect: _model.setLocaleIndex,
                  items: const [
                    CursorTabItem64(
                      key: ValueKey('i18n-tab-zh'),
                      id: 'zh',
                      label: 'ZH 中文',
                    ),
                    CursorTabItem64(
                      key: ValueKey('i18n-tab-de'),
                      id: 'de',
                      label: 'DE 德语',
                    ),
                    CursorTabItem64(
                      key: ValueKey('i18n-tab-ru'),
                      id: 'ru',
                      label: 'RU 俄语',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _bsCard(
                  t64,
                  radius: 12,
                  color: t64.surfaceSecondary,
                  topRim: false,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          loc['caption']!,
                          key: const ValueKey('i18n-sample-caption'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          loc['proxy']!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: t64.inkMuted),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _bsPill(
                              t64,
                              loc['chat']!,
                              tone: t64.accent,
                              fontSize: 11.5,
                            ),
                            _bsPill(
                              t64,
                              loc['action']!,
                              tone: t64.success,
                              fontSize: 11.5,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        final ordered = switch (focus) {
          A11yAuditFocus.privacy => <Widget>[
            privacyCard,
            const SizedBox(height: 12),
            a11yCard,
            const SizedBox(height: 12),
            i18nCard,
          ],
          A11yAuditFocus.i18n => <Widget>[
            i18nCard,
            const SizedBox(height: 12),
            a11yCard,
            const SizedBox(height: 12),
            privacyCard,
          ],
          A11yAuditFocus.accessibility => <Widget>[
            a11yCard,
            const SizedBox(height: 12),
            privacyCard,
            const SizedBox(height: 12),
            i18nCard,
          ],
        };

        return _bsShell(
          context: context,
          spec: widget.spec,
          title: '无障碍 · 老板键隐私 · 多语言膨胀',
          issueTag: 'A11y · Privacy · i18n',
          stageBadge: stageBadge,
          stageTone: stageTone,
          subtitle: '色盲双编码、屏幕共享一键脱敏与 DE/RU 2.5x 文本零截断验证',
          onBack: widget.onBack,
          body: ListView(
            primary: false,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          focus == A11yAuditFocus.privacy
                              ? privacyCard
                              : focus == A11yAuditFocus.i18n
                              ? i18nCard
                              : a11yCard,
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        children: [
                          if (focus == A11yAuditFocus.privacy) ...[
                            a11yCard,
                            const SizedBox(height: 12),
                            i18nCard,
                          ] else if (focus == A11yAuditFocus.i18n) ...[
                            a11yCard,
                            const SizedBox(height: 12),
                            privacyCard,
                          ] else ...[
                            privacyCard,
                            const SizedBox(height: 12),
                            i18nCard,
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              else
                ...ordered,
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 6. system.hardware_schedule (stages: main, storage, schedule)
// ---------------------------------------------------------------------------

class _HardwareScheduleSurface extends StatefulWidget {
  const _HardwareScheduleSurface({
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
  State<_HardwareScheduleSurface> createState() =>
      _HardwareScheduleSurfaceState();
}

class _HardwareScheduleSurfaceState extends State<_HardwareScheduleSurface> {
  late final HardwareScheduleModel _model;

  @override
  void initState() {
    super.initState();
    _model = HardwareScheduleModel(stage: widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _HardwareScheduleSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _model.applyStage(widget.spec.stage);
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = width >= 900 && textScale <= 1.35;

    return AnimatedBuilder(
      animation: _model,
      builder: (context, _) {
        final stage = _model.stage;
        final stageBadge = switch (stage) {
          HardwareScheduleStage.storage => '存储与温控护栏 #239',
          HardwareScheduleStage.schedule => '开播仲裁与睡眠倒计时',
          HardwareScheduleStage.hardware => '多屏连动与音频路由',
        };
        final stageTone = switch (stage) {
          HardwareScheduleStage.storage =>
            _model.isLowDisk ? t64.danger : t64.success,
          HardwareScheduleStage.schedule => t64.accent,
          HardwareScheduleStage.hardware => t64.success,
        };

        final hardwareCard = _bsCard(
          t64,
          borderColor: stage == HardwareScheduleStage.hardware
              ? t64.accent.withValues(alpha: 0.78)
              : t64.cardHairline,
          borderWidth:
              stage == HardwareScheduleStage.hardware ? 1.8 : t64.borderWidth,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.monitor_rounded, size: 19, color: t64.accent),
                    Text(
                      '多屏连动 · 蓝牙断连 · SMTC/MPRIS',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: t64.ink,
                      ),
                    ),
                    _bsPill(t64, '#102 · #110 · #349', fontSize: 11),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  key: const ValueKey('hw-multimonitor-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '副屏多画面一键推送主屏全屏 (#102/#214)',
                    style: TextStyle(fontSize: 13.5, color: t64.ink),
                  ),
                  subtitle: Text(
                    '记忆双屏窗口几何与默认全屏显示器配置',
                    style: TextStyle(fontSize: 12, color: t64.inkMuted),
                  ),
                  value: _model.multiMonitorLink,
                  onChanged: _model.toggleMultiMonitor,
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('hw-bt-autopause-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '蓝牙耳机断开自动静音暂停 (#110)',
                    style: TextStyle(fontSize: 13.5, color: t64.ink),
                  ),
                  subtitle: Text(
                    _model.bluetoothConnected
                        ? '当前输出：AirPods Pro (已连接)'
                        : '蓝牙已断开 · 已自动暂停防止外放社死',
                    style: TextStyle(
                      fontSize: 12,
                      color: _model.bluetoothConnected
                          ? t64.inkMuted
                          : _bsToneFg(t64, t64.warning),
                    ),
                  ),
                  value: _model.bluetoothAutoPause,
                  onChanged: _model.toggleBluetoothAutoPause,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '分房间音量增益记忆 (#108/#349)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: t64.ink,
                        ),
                      ),
                    ),
                    NumberFlow64(
                      text: '${_model.roomGainPct}%',
                      numericValue: _model.roomGainPct.toDouble(),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _bsToneFg(
                          t64,
                          _model.roomGainPct > 100 ? t64.warning : t64.accent,
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  key: const ValueKey('hw-gain-slider'),
                  value: _model.roomGainPct.toDouble(),
                  min: 50,
                  max: 150,
                  divisions: 20,
                  onChanged: (v) => _model.setRoomGainPct(v.round()),
                ),
                _bsCard(
                  t64,
                  radius: 12,
                  color: t64.surfaceSecondary,
                  topRim: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.music_note_rounded,
                              size: 17,
                              color: t64.accent,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'SMTC / MPRIS · 阿岚在路上',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: t64.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            IconButton(
                              key: const ValueKey('hw-smtc-toggle'),
                              tooltip: _model.smtcPlaying ? '暂停' : '播放',
                              visualDensity: VisualDensity.compact,
                              onPressed: _model.toggleSmtcPlay,
                              icon: Icon(
                                _model.smtcPlaying
                                    ? Icons.pause_circle_filled_rounded
                                    : Icons.play_circle_filled_rounded,
                                color: t64.accent,
                              ),
                            ),
                            TextButton(
                              key: const ValueKey('hw-bt-sim'),
                              onPressed: _model.simulateBluetoothDisconnect,
                              child: Text(
                                _model.bluetoothConnected ? '模拟蓝牙断开' : '恢复蓝牙连接',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        final storageCard = _bsCard(
          t64,
          borderColor: stage == HardwareScheduleStage.storage
              ? (_model.isLowDisk ? t64.danger : t64.success)
                  .withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth:
              stage == HardwareScheduleStage.storage ? 2.0 : t64.borderWidth,
          shadows: stage == HardwareScheduleStage.storage
              ? [
                  BoxShadow(
                    color: (_model.isLowDisk ? t64.danger : t64.success)
                        .withValues(alpha: 0.22),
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
                          Icons.storage_rounded,
                          size: 19,
                          color: _model.isLowDisk ? t64.danger : t64.success,
                        ),
                        Text(
                          '录制存储与温控护栏',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        _bsPill(
                          t64,
                          '#239',
                          tone: _model.isLowDisk ? t64.danger : t64.success,
                          fontSize: 11,
                        ),
                      ],
                    ),
                    AsyncActionButton64(
                      key: const ValueKey('hw-remux-btn'),
                      icon: Icons.movie_creation_outlined,
                      label: '一键封装 MP4',
                      doneLabel: '已完成封装',
                      backgroundColor: t64.accentSoft,
                      color: t64.onAccentSoft,
                      borderColor: t64.accent.withValues(alpha: 0.35),
                      onAction: () async {
                        _model.runRemuxRecovery();
                        widget.onToast('断电 .ts/.flv 片段已无损封装为 MP4');
                        return true;
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _bsCard(
                  t64,
                  radius: 11,
                  color: Color.alphaBlend(
                    (_model.isLowDisk ? t64.danger : t64.success)
                        .withValues(alpha: t64.isDark ? 0.16 : 0.08),
                    t64.surfaceSecondary,
                  ),
                  borderColor: (_model.isLowDisk ? t64.danger : t64.success)
                      .withValues(alpha: 0.40),
                  topRim: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 9,
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          _model.isLowDisk
                              ? Icons.disc_full_rounded
                              : Icons.check_circle_rounded,
                          size: 17,
                          color: _model.isLowDisk ? t64.danger : t64.success,
                        ),
                        Text(
                          _model.isLowDisk
                              ? '剩余 ${_model.freeDiskGb.toStringAsFixed(1)} GB · 自动暂停新录制'
                              : '剩余 ${_model.freeDiskGb.toStringAsFixed(1)} GB · 空间充足',
                          key: const ValueKey('hw-disk-status'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                            fontFeatures: _bsTabular,
                          ),
                        ),
                        _bsPill(
                          t64,
                          'AI 模型 2.4 GB · ${_model.deviceTempC}°C ${_model.thermalThrottleActive ? '温控降频' : '温度正常'}',
                          tone: _model.thermalThrottleActive
                              ? t64.warning
                              : t64.success,
                          fontSize: 10.5,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final (i, job) in _model.remuxQueue.indexed) ...[
                  if (i > 0)
                    Divider(height: 0.75, thickness: 0.75, color: t64.hairline),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          job.completed
                              ? Icons.check_circle_rounded
                              : Icons.healing_rounded,
                          size: 17,
                          color: job.completed ? t64.success : t64.warning,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                job.filename,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: t64.ink,
                                ),
                              ),
                              Text(
                                '${job.sizeLabel} · ${job.stateLabel}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: t64.inkMuted,
                                  fontFeatures: _bsTabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );

        final scheduleCard = _bsCard(
          t64,
          borderColor: stage == HardwareScheduleStage.schedule
              ? t64.accent.withValues(alpha: 0.85)
              : t64.cardHairline,
          borderWidth:
              stage == HardwareScheduleStage.schedule ? 2.0 : t64.borderWidth,
          shadows: stage == HardwareScheduleStage.schedule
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
                          Icons.bedtime_outlined,
                          size: 19,
                          color: t64.accent,
                        ),
                        Text(
                          '开播插播仲裁与睡眠倒计时',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: t64.ink,
                          ),
                        ),
                        _bsPill(t64, '#225 · #293 · #351', fontSize: 11),
                      ],
                    ),
                    TextButton.icon(
                      key: const ValueKey('schedule-swap-priority'),
                      onPressed: _model.swapConflictPriority,
                      icon: const Icon(Icons.swap_vert_rounded, size: 17),
                      label: const Text('对调优先级'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final (i, entry) in _model.conflictQueue.indexed) ...[
                  if (i > 0) const SizedBox(height: 6),
                  _bsCard(
                    t64,
                    radius: 11,
                    color: i == 0 ? t64.accentSoft : t64.surfaceSecondary,
                    topRim: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          _bsPill(
                            t64,
                            'P${i + 1}',
                            tone: i == 0 ? t64.accent : t64.inkMuted,
                            fontSize: 11,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${entry.$1} (${entry.$2}) · ${entry.$3}',
                              key: ValueKey('schedule-conflict-$i'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: i == 0
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i == 0 ? t64.onAccentSoft : t64.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SingleCursorTabBar64(
                  style: CursorBarStyle64.capsule,
                  compact: true,
                  expandSlots: true,
                  selectedIndex: _model.sleepModeIndex,
                  onSelect: _model.setSleepMode,
                  items: const [
                    CursorTabItem64(
                      key: ValueKey('schedule-sleep-timed'),
                      id: 'timed',
                      label: '倒计时停止',
                    ),
                    CursorTabItem64(
                      key: ValueKey('schedule-sleep-end'),
                      id: 'end',
                      label: '播完本场关闭',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _bsCard(
                  t64,
                  radius: 12,
                  color: t64.surfaceSecondary,
                  topRim: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            NumberFlow64(
                              key: const ValueKey('schedule-sleep-minutes'),
                              text: '${_model.sleepMinutesRemaining} 分钟',
                              numericValue:
                                  _model.sleepMinutesRemaining.toDouble(),
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: _bsToneFg(
                                  t64,
                                  t64.accent,
                                  bg: t64.surfaceSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _model.sleepModeIndex == 0
                                    ? '后停止播放'
                                    : '兜底 · 播完即关',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: t64.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            FilledButton.tonal(
                              key: const ValueKey('schedule-sleep-minus'),
                              style: FilledButton.styleFrom(
                                shape: SurfaceScale64.squircle(9),
                              ),
                              onPressed: () => _model.adjustSleepMinutes(-5),
                              child: const Text('-5 分'),
                            ),
                            FilledButton(
                              key: const ValueKey('schedule-sleep-plus'),
                              style: FilledButton.styleFrom(
                                shape: SurfaceScale64.squircle(9),
                              ),
                              onPressed: () => _model.adjustSleepMinutes(5),
                              child: const Text('+5 分'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        final ordered = switch (stage) {
          HardwareScheduleStage.storage => <Widget>[
            storageCard,
            const SizedBox(height: 12),
            hardwareCard,
            const SizedBox(height: 12),
            scheduleCard,
          ],
          HardwareScheduleStage.schedule => <Widget>[
            scheduleCard,
            const SizedBox(height: 12),
            hardwareCard,
            const SizedBox(height: 12),
            storageCard,
          ],
          HardwareScheduleStage.hardware => <Widget>[
            hardwareCard,
            const SizedBox(height: 12),
            storageCard,
            const SizedBox(height: 12),
            scheduleCard,
          ],
        };

        return _bsShell(
          context: context,
          spec: widget.spec,
          title: '多屏音频 · 存储温控 · 定时仲裁',
          issueTag: '#102 · #110 · #239 · #351',
          stageBadge: stageBadge,
          stageTone: stageTone,
          subtitle: '多屏全屏连动、蓝牙防社死、磁盘阈值保护与开播插播定时关闭',
          onBack: widget.onBack,
          body: ListView(
            primary: false,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: stage == HardwareScheduleStage.storage
                          ? storageCard
                          : stage == HardwareScheduleStage.schedule
                          ? scheduleCard
                          : hardwareCard,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        children: [
                          if (stage == HardwareScheduleStage.storage) ...[
                            hardwareCard,
                            const SizedBox(height: 12),
                            scheduleCard,
                          ] else if (stage ==
                              HardwareScheduleStage.schedule) ...[
                            hardwareCard,
                            const SizedBox(height: 12),
                            storageCard,
                          ] else ...[
                            storageCard,
                            const SizedBox(height: 12),
                            scheduleCard,
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              else
                ...ordered,
            ],
          ),
        );
      },
    );
  }
}
