import 'dart:async';

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/i18n/i18n.dart';

export 'package:pure_live/shared/rooms/video_fit.dart'
    show advanceVideoFit, showVideoFitMenu, videoFitIndexOf, videoFitKeys, videoFitName, videoFits;

// The small menus the video's buttons open (docs/A-界面设计/A07-直播间界面/A07.12-直播间子弹窗统一 c5, c6):
// "画面比例" from the room menu and the fullscreen bar, "本直播间画面方向" (U.2b
// change 10) from the orientation button; next to the button, the picture
// not dimmed.

/// The name of [orientation] (3.x's keys).
String roomOrientationName(RoomOrientation orientation) => i18n(switch (orientation) {
  RoomOrientation.automatic => 'portrait_override_auto',
  RoomOrientation.portrait => 'portrait_override_portrait',
  RoomOrientation.landscape => 'portrait_override_landscape',
});

/// The line under each orientation (U.2b change 10: what each one does to
/// the room, so "强制竖屏" does not read as turning the phone).
String roomOrientationDescription(RoomOrientation orientation) => i18n(switch (orientation) {
  RoomOrientation.automatic => 'live_play_orientation_auto_desc',
  RoomOrientation.portrait => 'live_play_orientation_portrait_desc',
  RoomOrientation.landscape => 'live_play_orientation_landscape_desc',
});

/// "本直播间画面方向" (3.x `PortraitOrientationPickerDialog`, U.2b change 10;
/// docs/A-界面设计/A07-直播间界面/A07.12-直播间子弹窗统一 c6): a small menu next to [anchor] (the
/// orientation button, on a bar along the bottom: above it), using the
/// same compact rows and intrinsic width as quality/line selection. The
/// current option has a primary-colour tick; a tap applies and closes it.
/// A one-line "记住本直播间" switch under a
/// line applies the moment it is switched and leaves the menu open (3.x
/// kept it as a draft until an option was tapped).
Future<void> showRoomOrientationMenu(
  BuildContext anchor,
  RoomOrientationChoice choice, {
  bool preferAbove = true,
  bool onVideo = false,
}) async {
  const options = RoomOrientation.values;
  final chosen = await showSmallMenu(
    anchor,
    semanticLabel: i18n('portrait_room_override'),
    entries: [for (final orientation in options) roomOrientationName(orientation)],
    tooltips: [for (final orientation in options) roomOrientationDescription(orientation)],
    current: options.indexOf(choice.value),
    entryKey: 'room-orientation',
    preferAbove: preferAbove,
    onVideo: onVideo,
    footer: Tooltip(
      message: i18n('portrait_remember_room_override_desc'),
      child: _RememberOrientation(choice: choice),
    ),
  );
  if (chosen == null) return;
  final orientation = options[chosen];
  if (orientation != choice.value) await choice.choose(orientation, remember: choice.remember);
}

/// "记住单个直播间方向" in the orientation menu: switches at once.
class _RememberOrientation extends StatelessWidget {
  const new({required this.choice});

  final RoomOrientationChoice choice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: choice,
      builder: (context, _) => MergeSemantics(
        child: InkWell(
          key: const ValueKey('room-orientation-remember'),
          onTap: () => unawaited(choice.setRemember(remember: !choice.remember)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    i18n('portrait_remember_room_menu'),
                    style: theme.textTheme.bodyMedium?.regular.copyWith(fontSize: 14, color: scheme.onSurface),
                  ),
                ),
                const SizedBox(width: 12),
                Switch(
                  key: const ValueKey('room-orientation-remember-switch'),
                  value: choice.remember,
                  onChanged: (value) => unawaited(choice.setRemember(remember: value)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
