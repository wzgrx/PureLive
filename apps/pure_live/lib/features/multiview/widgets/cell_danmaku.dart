import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/widgets/overlay_cell_frame.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/styled_danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';

/// The same clipped, filtered, marked-user and emoticon renderer on all clients.
/// Each instance subscribes only to its own cell and native playback state.
class MultiviewCellDanmaku extends ConsumerWidget {
  /// Creates the independent layer; its parent owns clipping to the cell.
  const new({required this.controller, required this.index, super.key});

  /// The playback owner.
  final MultiviewController controller;

  /// Current display position of the stable cell.
  final int index;
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ListenableSelector<(bool, String?, PlaybackSession?, int, String?)>(
        listenable: controller,
        selector: () {
          if (index >= controller.cells.length) return (false, null, null, -1, null);
          final cell = controller.cells[index];
          return (
            controller.danmakuVisibleIn(index),
            cell.room?.platform,
            cell.session,
            cell.id,
            cell.room?.identityKey,
          );
        },
        builder: (context, value, _) {
          final (enabled, platform, session, id, room) = value;
          if (!enabled || session == null) return const SizedBox.shrink();
          final look = danmakuLookOf(ref);
          final paused = watchSetting(ref, Settings.danmakuPausedBehavior);
          return LayoutBuilder(
            builder: (context, constraints) {
              final frame = MultiviewOverlayFrameScope.maybeOf(context);
              final effective = frame?.style.compactDanmaku == true
                  ? multiviewOverlayDanmakuLook(look, constraints.biggest)
                  : look;
              return DanmakuFrameRateBuilder(
                builder: (context, fps, refreshRate) => EmoteTableBuilder(
                  platform: platform,
                  builder: (context, emotes) => StreamBuilder<PlaybackState>(
                    stream: session.states,
                    initialData: session.state,
                    builder: (context, snapshot) => StyledDanmakuOverlay(
                      key: ValueKey('cell-danmaku-$id-$room'),
                      messages: controller.flyingFor(index),
                      retractions: controller.retractionsFor(index),
                      markedUserColor: watchMarkedVideoUsers(ref, platform ?? '', Theme.of(context).colorScheme),
                      look: effective,
                      maxVisible: watchSetting(ref, Settings.danmakuMaxVisibleCount),
                      fps: fps,
                      refreshRate: refreshRate,
                      emotes: emotes,
                      running: danmakuRunning((snapshot.data ?? session.state).status, paused),
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
}

/// An instance-local auxiliary look; never writes global typography, area or FPS.
DanmakuLook multiviewOverlayDanmakuLook(DanmakuLook base, Size size) {
  if (size.isEmpty || !size.height.isFinite) return base;
  final font = math.min(base.fontSize, (size.height * .25).clamp(10.0, 18.0));
  final lane = math.min(size.height, math.max(18, math.max(font + 4, font * 1.4)));
  return DanmakuLook(
    fontSize: font,
    fontWeight: base.fontWeight,
    speed: base.speed,
    opacity: base.opacity,
    area: 1,
    topMargin: 0,
    bottomMargin: 0,
    stroke: base.stroke,
    strokeWidth: math.min(base.strokeWidth, font * .12),
    laneHeight: lane.toDouble(),
    fontFamily: base.fontFamily,
    textOnly: base.textOnly,
    scrollEnabled: base.scrollEnabled,
    reverse: base.reverse,
    topEnabled: base.topEnabled,
    bottomEnabled: base.bottomEnabled,
    listEnabled: base.listEnabled,
    fixedSeconds: base.fixedSeconds,
    listRows: base.listRows,
  );
}
