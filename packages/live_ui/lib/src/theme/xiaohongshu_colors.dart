import 'package:live_ui/src/theme/fan_badge_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Xiaohongshu's fan-medal palette, used in the Bilibili-shaped medallion when
/// `fans_group` gives a level but no native RGB. It is the shared nine-band
/// scale; kept as a named wrapper because the protocol and docs speak of
/// Xiaohongshu's dedicated palette.
Color xiaohongshuFanBadgeColor(int level, {bool dark = false}) =>
    fanBadgeLevelColor(level, dark: dark);
