import 'dart:async';

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/player/replay_control_focus.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/playback_lines.dart';

/// The quality and line buttons, "原画 ⌄" "线路1 ⌄" (3.x `ResolutionSelector`
/// and `LineSelector`), above the chat or in the player's control bar (the
/// fullscreen always; every inline layout while Settings.livePlayPickersInVideo
/// is on, A07.46). U.2f: every client has the same two buttons and the same
/// small menu. [onVideo] draws them white on the picture; there the menus
/// open above the buttons when they fit ([preferAbove]).
class StreamPickers extends StatelessWidget {
  /// Creates the pickers.
  const new({
    required this.controller,
    this.onVideo = false,
    this.preferAbove = false,
    this.onReopen,
    this.onMenu,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// White on the picture.
  final bool onVideo;

  /// Open the menus above the buttons when there is room (the fullscreen
  /// bar along the bottom).
  final bool preferAbove;

  /// Called before the user asks for another quality or line.
  final VoidCallback? onReopen;

  /// Told when a menu opens (true) and closes (false): the player keeps its
  /// controls up meanwhile.
  final ValueChanged<bool>? onMenu;

  @override
  Widget build(BuildContext context) => ListenableSelector<(RoomStage, int, int, bool, bool, String)>(
    listenable: controller,
    selector: () => (
      controller.stage,
      controller.qualities.length,
      controller.qualityIndex,
      controller.switching,
      controller.switchingLine,
      controller.qualities.map((quality) => '${quality.quality}${quality.isPlaybackUnconfirmed ? '?' : ''}').join('|'),
    ),
    builder: (context, value, _) {
      final (stage, count, _, switchingQuality, switchingLine, _) = value;
      if (stage != RoomStage.playing || count == 0) return const SizedBox.shrink();
      final qualities = controller.qualities;
      final index = controller.qualityIndex.clamp(0, qualities.length - 1);
      final current = qualities[index];
      final roomKey = controller.room.identityKey;
      final switching = switchingQuality || switchingLine;
      return PlaybackLineBuilder(
        session: controller.session,
        telemetry: controller.telemetry,
        builder: (context, playback, lines) {
          final plan = controller.session.plan;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: replayControlFocusFrame(
                  context,
                  StreamMenuButton(
                    key: const ValueKey('live-play-quality'),
                    entryKey: 'live-play-quality-item',
                    tooltip: i18n('select_quality'),
                    label: platformQualityLabel(current),
                    entries: [
                      for (final quality in qualities) platformQualityLabel(quality),
                      if (!controller.isArchive) i18n('playback_reset_room_quality'),
                    ],
                    current: index,
                    busy: switchingQuality,
                    enabled: !switching,
                    onVideo: onVideo,
                    preferAbove: preferAbove,
                    onMenu: onMenu,
                    onSelected: (selected) {
                      if (controller.room.identityKey != roomKey) return;
                      if (selected == qualities.length) {
                        unawaited(controller.resetQualityPreference());
                        return;
                      }
                      if (selected != index) onReopen?.call();
                      final at = controller.qualities.indexWhere(
                        (quality) => quality.selectionId == qualities[selected].selectionId,
                      );
                      if (at >= 0) unawaited(controller.selectQuality(at));
                    },
                  ),
                ),
              ),
              // 3.x showed the line button whenever there was a source.
              if (playback.lineCount > 0)
                Flexible(
                  child: replayControlFocusFrame(
                    context,
                    StreamMenuButton(
                      key: const ValueKey('live-play-line'),
                      entryKey: 'live-play-line-item',
                      tooltip: i18n('select_play_line'),
                      label: lines.name(playback.lineIndex),
                      entries: [...lines.labels, if (!controller.isArchive) i18n('playback_reset_room_line')],
                      descriptions: lines.origins.any((host) => host.isNotEmpty)
                          ? [...lines.origins, if (!controller.isArchive) '']
                          : null,
                      current: playback.lineIndex,
                      busy: switchingLine,
                      enabled: !switching,
                      onVideo: onVideo,
                      preferAbove: preferAbove,
                      onMenu: onMenu,
                      onSelected: (selected) {
                        if (controller.room.identityKey != roomKey) return;
                        if (selected == playback.lineCount) {
                          unawaited(controller.resetLinePreference());
                          return;
                        }
                        if (selected != playback.lineIndex) onReopen?.call();
                        if (!identical(controller.session.plan, plan)) return;
                        unawaited(controller.selectLine(selected));
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}
