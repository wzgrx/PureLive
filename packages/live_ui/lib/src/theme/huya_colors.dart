import 'package:live_ui/src/theme/fan_badge_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Huya fallback fan-medal colour by [level], delegating to [PlatformBadgeColors].
Color huyaFanBadgeColor(int level, {required bool dark}) => PlatformBadgeColors.huyaFan(level, dark: dark);
