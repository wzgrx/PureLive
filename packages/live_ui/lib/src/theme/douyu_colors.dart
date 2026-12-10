import 'package:live_ui/src/theme/fan_badge_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Douyu's fan-medal colour by [level], delegating to [PlatformBadgeColors].
Color douyuFanBadgeColor(int level, {required bool dark}) => PlatformBadgeColors.douyuFan(level, dark: dark);

/// Douyu's user-level colour by [level], delegating to [PlatformBadgeColors].
Color douyuUserLevelColor(int level, {required bool dark}) => PlatformBadgeColors.douyuUserLevel(level, dark: dark);
