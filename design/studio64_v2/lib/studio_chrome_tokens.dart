import 'package:material_ui/material_ui.dart';

enum StudioStageMode {
  live('Live', '实时交互'),
  matrix('Matrix', '4 屏同步'),
  gallery('Gallery', '全量图墙'),
  compare('Compare', '实机与四版对照'),
  labMap('Lab & Map', '6.4 实验室');

  const StudioStageMode(this.shortLabel, this.label);
  final String shortLabel;
  final String label;
}

enum StudioTone {
  original('原设', 0, false),
  light('浅色', 1, false),
  dark('深色', 2, false),
  oled('OLED', 3, false),
  highContrast('高对比', 1, true);

  const StudioTone(this.label, this.frameTheme, this.isHighContrast);
  final String label;
  final int frameTheme;
  final bool isHighContrast;
}

@immutable
class StudioAccentPreset {
  const StudioAccentPreset(this.name, this.hex, this.color);
  final String name;
  final String hex;
  final Color color;

  static const all = <StudioAccentPreset>[
    StudioAccentPreset('光学钴蓝', '#1E56C5', Color(0xFF1E56C5)),
    StudioAccentPreset('经典品牌蓝', '#235BC6', Color(0xFF235BC6)),
    StudioAccentPreset('青翠碧玉', '#0D9488', Color(0xFF0D9488)),
    StudioAccentPreset('静谧鸢尾', '#6D28D9', Color(0xFF6D28D9)),
    StudioAccentPreset('绯红直播', '#DC2626', Color(0xFFDC2626)),
    StudioAccentPreset('琥珀暖金', '#D97706', Color(0xFFD97706)),
  ];
}

@immutable
class StudioChromeColors {
  const StudioChromeColors({
    required this.isDark,
    required this.bg,
    required this.panel,
    required this.panelElevated,
    required this.canvasBg,
    required this.canvasDot,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.inkMuted,
    required this.inkSubtle,
    required this.accent,
    required this.accentBg,
    required this.accentSoft,
    required this.statusWired,
    required this.statusReady,
    required this.statusRefactor,
  });

  final bool isDark;
  final Color bg;
  final Color panel;
  final Color panelElevated;
  final Color canvasBg;
  final Color canvasDot;
  final Color border;
  final Color borderStrong;
  final Color ink;
  final Color inkMuted;
  final Color inkSubtle;
  final Color accent;
  final Color accentBg;
  final Color accentSoft;
  final Color statusWired;
  final Color statusReady;
  final Color statusRefactor;

  static const dark = StudioChromeColors(
    isDark: true,
    bg: Color(0xFF0A0C10),
    panel: Color(0xFF10131A),
    panelElevated: Color(0xFF171C26),
    canvasBg: Color(0xFF0C0F15),
    canvasDot: Color(0xFF222938),
    border: Color(0xFF1E2432),
    borderStrong: Color(0xFF2E3649),
    ink: Color(0xFFF0F3F8),
    inkMuted: Color(0xFFA8B3C7),
    inkSubtle: Color(0xFF8B96AE),
    accent: Color(0xFF5B93F5),
    accentBg: Color(0xFF2563EB),
    accentSoft: Color(0x284F86F7),
    statusWired: Color(0xFF34D399),
    statusReady: Color(0xFF60A5FA),
    statusRefactor: Color(0xFFFBBF24),
  );

  static const light = StudioChromeColors(
    isDark: false,
    bg: Color(0xFFF3F5F9),
    panel: Color(0xFFFFFFFF),
    panelElevated: Color(0xFFF0F3F8),
    canvasBg: Color(0xFFEAEEF5),
    canvasDot: Color(0xFFCBD3E2),
    border: Color(0xFFE0E5EE),
    borderStrong: Color(0xFFC8D0DF),
    ink: Color(0xFF0F141E),
    inkMuted: Color(0xFF4B5568),
    inkSubtle: Color(0xFF525E75),
    accent: Color(0xFF1E56C5),
    accentBg: Color(0xFF1E56C5),
    accentSoft: Color(0x1A1E56C5),
    statusWired: Color(0xFF059669),
    statusReady: Color(0xFF1D4ED8),
    statusRefactor: Color(0xFFB45309),
  );

  static StudioChromeColors resolve(bool darkChrome) => darkChrome ? dark : light;
}
