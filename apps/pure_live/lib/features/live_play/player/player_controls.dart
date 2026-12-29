import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/buttons/follow_button.dart';
import 'package:pure_live/features/live_play/buttons/record_button.dart';
import 'package:pure_live/features/live_play/buttons/room_menu_button.dart';
import 'package:pure_live/features/live_play/buttons/stream_menu.dart';
import 'package:pure_live/features/live_play/danmaku/danmaku_settings_panel.dart';
import 'package:pure_live/features/live_play/dialogs/iptv_guide.dart';
import 'package:pure_live/features/live_play/dialogs/player_dialogs.dart';
import 'package:pure_live/features/live_play/dialogs/room_proxy_sheet.dart';
import 'package:pure_live/features/live_play/dialogs/stream_dialogs.dart';
import 'package:pure_live/features/live_play/layout/room_info_bar.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/local_interaction/local_composer.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_scope.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/logic/room_layout.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/features/live_play/mini/room_mini_window.dart';
import 'package:pure_live/features/live_play/player/bar_parts.dart';
import 'package:pure_live/features/live_play/player/recording_badge.dart';
import 'package:pure_live/features/live_play/player/replay_control_focus.dart';
import 'package:pure_live/features/live_play/switch_room/room_switch_panel.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/rooms/playback_hud.dart';
import 'package:pure_live/shared/rooms/playback_hud_config.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// How far the shade under a control bar reaches past the bar into the
/// picture (U.2a change 3).
const double controlShadeReach = 28;

/// How far the inline bottom bar's shade reaches up where the picture goes
/// on under the portrait room's panel (A07.17 c5): the bar sits on the
/// picture's lit middle there, not its edge, and the short shade did not
/// read on the phone.
const double panelShadeReach = 56;

/// The height of a control bar.
const double controlBarHeight = 52;

/// The height of a row of the portrait fullscreen's bars (U.2b).
const double portraitRowHeight = 48;

/// How far the fullscreen's bottom bar reaches up from the safe area (both
/// landscape and portrait fullscreen now use one clean row, v6.0 Sheet 06/14).
double fullscreenBottomBarHeight({required bool portrait}) => controlBarHeight;

/// Below this width even the folded landscape bar scrolls sideways.
const double composerFoldMinWidth = 640;

/// The meta key that remembers the hint about hiding danmaku was shown (E4).
const String danmakuOffHintKey = 'live_play.danmakuOffHinted';

/// The platform facts the room's bars follow.
final class RoomPlatform {
  /// Facts of [platform].
  const new(this.platform);

  /// This device's platform.
  new current() : platform = defaultTargetPlatform;

  /// The platform.
  final TargetPlatform platform;

  /// Android: cast, the orientation and the system picture-in-picture.
  bool get android => platform == TargetPlatform.android;

  /// Phones and tablets: the orientation, gestures and the portrait
  /// fullscreen.
  bool get mobile => android || platform == TargetPlatform.iOS;

  /// Windows, Linux and macOS: the volume slider and the in-window
  /// fullscreen.
  bool get desktop => !mobile;
}

/// The trailing buttons of the top bar (3.x `resolveTopActionTrailingSlots`):
/// audio only always, cast on Android, the mini window everywhere (U.2j
/// change 5: Linux, macOS and iOS too; it shows where the room's
/// `RoomMiniScope` says the platform has one, U.17a).
enum TopBarSlot {
  /// Audio only.
  audioOnly,

  /// Cast.
  cast,

  /// Picture-in-picture.
  pip,
}

/// The top bar's trailing buttons in 3.x's order on [platform].
List<TopBarSlot> topBarSlots({required TargetPlatform platform}) => [
  TopBarSlot.audioOnly,
  if (castSupported(platform)) TopBarSlot.cast,
  if (platform != TargetPlatform.fuchsia) TopBarSlot.pip,
];

/// Extras of the wide room's bottom bar (docs/A-界面设计/A07-直播间界面/A07.5-宽屏左右分栏 change 6).
final class WideBarActions {
  /// Creates the extras.
  const new({required this.chatCollapsed, required this.onToggleChat});

  /// Whether the chat column is folded away.
  final bool chatCollapsed;

  /// Folds the chat column away or brings it back.
  final VoidCallback onToggleChat;
}

/// What the bars over the picture need from the room's player: one set for
/// every arrangement, so the same buttons do the same things wherever they
/// sit.
final class PlayerBarActions {
  /// Creates the set.
  const new({
    required this.controller,
    required this.arrangement,
    required this.display,
    required this.platform,
    required this.orientation,
    required this.showDanmaku,
    required this.portraitStream,
    required this.pipSupported,
    required this.onBack,
    required this.onToggleFullscreen,
    required this.onPip,
    required this.onInteract,
    required this.onMenu,
    this.onReopen,
    this.onWindowFullscreen,
    this.wide,
    this.onTitle,
    this.pickersInBar = false,
    this.overPanel = false,
    this.reduced = false,
  });

  /// The room.
  final LiveRoomController controller;

  /// Which arrangement draws the bars.
  final ControlsArrangement arrangement;

  /// How the room is shown.
  final RoomDisplay display;

  /// The platform.
  final RoomPlatform platform;

  /// The room's orientation choice.
  final RoomOrientationChoice orientation;

  /// Danmaku fly over the picture now.
  final bool showDanmaku;

  /// The stream is laid out as portrait.
  final bool portraitStream;

  /// Whether picture-in-picture can start now.
  final Future<bool> pipSupported;

  /// The landscape and portrait fullscreen's back: leaves the fullscreen
  /// (the room, on a short window's page).
  final VoidCallback onBack;

  /// The fullscreen button and double tap.
  final VoidCallback onToggleFullscreen;

  /// Picture-in-picture.
  final VoidCallback onPip;

  /// Keeps the controls up a while longer.
  final VoidCallback onInteract;

  /// Told when a menu opens (true) and closes, or the composer takes the
  /// focus and lets it go, or the volume slider is held: the controls stay up
  /// meanwhile.
  final ValueChanged<bool> onMenu;

  /// Called before the user asks for another quality or line.
  final VoidCallback? onReopen;

  /// Desktops: enters or leaves the in-window fullscreen.
  final VoidCallback? onWindowFullscreen;

  /// The wide room's extras.
  final WideBarActions? wide;

  /// A phone held sideways (A07.17 c2): the inline title is the room strip,
  /// the title with the figures under it, and a tap on it opens or closes
  /// the room details; null elsewhere.
  final VoidCallback? onTitle;

  /// The quality and line buttons in the inline bottom bar (a phone held
  /// sideways always; every inline layout with Settings.livePlayPickersInVideo,
  /// A07.46).
  final bool pickersInBar;

  /// The picture goes on under the portrait room's panel: the inline bottom
  /// bar's shade reaches further up ([panelShadeReach], A07.17 c5).
  final bool overPanel;

  /// Nothing plays (loading, offline, failed, restricted): the top bar keeps
  /// the way out and the room's buttons, without audio only, cast and the
  /// mini window that need a picture (docs/A-界面设计/A07-直播间界面/A07.7-直播间的状态 c6).
  final bool reduced;

  /// These actions for the [reduced] top bar.
  PlayerBarActions reducedCopy() => PlayerBarActions(
    controller: controller,
    arrangement: arrangement,
    display: display,
    platform: platform,
    orientation: orientation,
    showDanmaku: showDanmaku,
    portraitStream: portraitStream,
    pipSupported: pipSupported,
    onBack: onBack,
    onToggleFullscreen: onToggleFullscreen,
    onPip: onPip,
    onInteract: onInteract,
    onMenu: onMenu,
    onReopen: onReopen,
    onWindowFullscreen: onWindowFullscreen,
    wide: wide,
    onTitle: onTitle,
    pickersInBar: pickersInBar,
    overPanel: overPanel,
    reduced: true,
  );
}

/// A button on the picture: white with a soft shadow (the bar's icon theme),
/// 48 × 48.
class VideoIconButton extends StatelessWidget {
  /// Creates the button.
  const new({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    this.onLongPress,
    this.color,
    this.iconSize,
    super.key,
  });

  /// What it does.
  final String tooltip;

  /// The action; null greys it out.
  final VoidCallback? onPressed;

  /// Optional secondary long-press action (e.g. long-press Danmaku toggle to
  /// open 3-Tab Danmaku Settings in Portrait-FS).
  final VoidCallback? onLongPress;

  /// The icon.
  final Widget icon;

  /// The icon's colour ([OnVideoColors.foreground] by default).
  final Color? color;

  /// The icon's size.
  final double? iconSize;

  @override
  Widget build(BuildContext context) => replayControlFocusFrame(
    context,
    IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      onLongPress: onLongPress,
      iconSize: iconSize,
      color: color ?? OnVideoColors.foreground,
      disabledColor: OnVideoColors.disabled,
      constraints: const BoxConstraints(minWidth: kMinInteractiveDimension, minHeight: kMinInteractiveDimension),
      icon: icon,
    ),
  );
}

/// The bars along the top of the picture (3.x `TopActionBar`):
///
/// - inline (U.2a change 2): the recording mark, the room's title (and the
///   IPTV programme), the guide, then audio only, cast and
///   picture-in-picture;
/// - landscape (U.2c): back, the clock and battery (every platform, change
///   4), the title, the guide, switch room (no dark disc, change 5), audio,
///   cast, picture-in-picture, then record and the menu (change 2);
/// - portrait fullscreen (U.2b change 6): back, the title, follow, record and
///   the menu; under them the clock and battery, switch room, audio, cast and
///   picture-in-picture.
class PlayerTopBar extends ConsumerWidget {
  /// Creates the bar.
  const new({required this.actions, this.showStatus = true, this.statusWidth, super.key});

  /// The player's actions.
  final PlayerBarActions actions;

  /// Hidden controls leave the passive status row to the independent overlay.
  final bool showStatus;

  /// Shared live width tracker synchronized with `PlaybackHud` so the fading
  /// title never collides with asynchronous battery/clock sizing (RM-017).
  final PlayerStatusWidth? statusWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arrangement = actions.arrangement;
    final hud = PlaybackHudConfig.fromJson(watchSetting(ref, Settings.playbackHud));
    final portrait = arrangement == ControlsArrangement.portraitFullscreen;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    // Sheet 22 / RM-019: cap landscape fullscreen top-right to ≤4 primary
    // icons on phones (<1024 px); reveal Cast/PiP gently on wide viewports.
    final revealSecondaryTopActions = viewportWidth >= 1024;
    final Widget content = switch (arrangement) {
      ControlsArrangement.inline => SizedBox(
        height: controlBarHeight,
        child: Row(
          children: [
            const SizedBox(width: 12),
            _RecordingMark(controller: actions.controller),
            // RM-007: AppBar owns the canonical room title in Portrait & Wide;
            // only landscape phone split passes onTitle to show the strip.
            if (actions.onTitle == null)
              const Spacer()
            else
              Expanded(
                child: _StripTitle(controller: actions.controller, onTap: actions.onTitle!),
              ),
            ..._trailing(context, switchRoom: false, includeSecondary: true),
            const SizedBox(width: 4),
          ],
        ),
      ),
      ControlsArrangement.landscape => SizedBox(
        height: controlBarHeight,
        child: Row(
          children: [
            _back(context),
            _StatusSlot(
              visible: showStatus,
              tracker: statusWidth,
              maxWidth: viewportWidth * .3,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: viewportWidth * .3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PlayerStatusMeasure(
                        onWidth: (width) => statusWidth?.reportBattery(width),
                        child: const PlayerBattery(),
                      ),
                      if (hud.compactHeader)
                        PlayerStatusMeasure(
                          onWidth: (width) => statusWidth?.reportHud(width),
                          child: PlaybackHudView(
                            config: hud,
                            telemetry: actions.controller.telemetry,
                            controls: true,
                            fullscreen: actions.display != RoomDisplay.inline,
                            inline: true,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(child: _VideoTitle(controller: actions.controller)),
            ..._trailing(context, switchRoom: true, includeSecondary: revealSecondaryTopActions),
            ..._roomActions(landscape: true, time: true, wideTopBar: revealSecondaryTopActions),
            const SizedBox(width: 4),
          ],
        ),
      ),
      // Single clean Portrait-FS top row: OS status bar already shows time, so
      // omit duplicate PlayerClock and restore top-right [_PipSlot] beside
      // [RoomMenuButton]. Narrow phones (<360 dp) keep [_follow] ultra-compact.
      ControlsArrangement.portraitFullscreen => SizedBox(
        height: controlBarHeight,
        child: Row(
          children: [
            _back(context),
            Expanded(child: _VideoTitle(controller: actions.controller, programme: false)),
            _follow(context, viewportWidth: viewportWidth),
            if (actions.controller.site.id == SiteIds.iptv)
              VideoIconButton(
                key: const ValueKey('live-play-guide'),
                tooltip: i18n('view_schedule'),
                onPressed: () => unawaited(showIptvGuide(context, actions.controller)),
                icon: const Icon(AppIcons.iptvGuide),
              ),
            if (!actions.reduced && actions.platform.platform != TargetPlatform.fuchsia) _PipSlot(actions: actions),
            ..._roomActions(
              landscape: false,
              compact: actions.platform.mobile && MediaQuery.navigationModeOf(context) != NavigationMode.directional,
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    };
    return _ShadedBar(
      key: const ValueKey('live-play-top-bar'),
      shadeKey: const ValueKey('live-play-top-shade'),
      edge: VerticalDirection.up,
      child: Padding(
        padding: EdgeInsets.only(bottom: portrait ? 12 : controlShadeReach),
        child: SafeArea(bottom: false, child: content),
      ),
    );
  }

  Widget _back(BuildContext context) => VideoIconButton(
    key: const ValueKey('live-play-back'),
    tooltip: actions.display == RoomDisplay.inline
        ? MaterialLocalizations.of(context).backButtonTooltip
        : i18n('exit_fullscreen'),
    onPressed: actions.onBack,
    icon: const Icon(AppIcons.back),
  );

  Widget _follow(BuildContext context, {double? viewportWidth}) =>
      actions.controller.isArchive && actions.controller.archiveSelection?.room == null
      ? const SizedBox.shrink()
      : ListenableSelector<String>(
          listenable: actions.controller,
          selector: () => actions.controller.room.identityKey,
          builder: (context, _, _) => FollowButton(
            room: actions.controller.archiveSelection?.room ?? actions.controller.room,
            latest: () => actions.controller.archiveSelection?.room ?? actions.controller.room,
            place: FollowButtonPlace.video,
            compact:
                actions.arrangement == ControlsArrangement.portraitFullscreen &&
                ((viewportWidth != null && viewportWidth < 360) ||
                    (actions.platform.mobile && MediaQuery.navigationModeOf(context) != NavigationMode.directional)),
          ),
        );

  /// Record and the room menu, as in the room's app bar (U.2c change 2);
  /// the landscape bar has room for the recording's [time] (U.2a2 c8). The
  /// menu leaves out what the [landscape] or portrait fullscreen bars show
  /// (U.2m c12).
  List<Widget> _roomActions({
    required bool landscape,
    bool time = false,
    bool compact = false,
    bool wideTopBar = false,
  }) {
    final controller = actions.controller;
    final iptv = controller.site.id == SiteIds.iptv;
    final onBars = menuEntriesOnBars(
      landscape: landscape,
      cast: wideTopBar && castSupported(actions.platform.platform),
    );
    return [
      if (!iptv && !compact)
        ListenableSelector<String>(
          listenable: controller,
          selector: () => controller.room.identityKey,
          builder: (context, _, _) => RecordButton(
            room: controller.room,
            latest: () => controller.room,
            onVideo: true,
            showTime: time,
            enabled: !controller.isArchive,
          ),
        ),
      RoomMenuButton(
        controller: controller,
        onVideo: true,
        onBars: onBars,
        onMenu: actions.onMenu,
        recordInMenu: compact,
        orientation: actions.platform.mobile ? actions.orientation : null,
      ),
    ];
  }

  List<Widget> _trailing(BuildContext context, {required bool switchRoom, required bool includeSecondary}) {
    final controller = actions.controller;
    final iptv = controller.site.id == SiteIds.iptv;
    final slots = actions.reduced ? const <TopBarSlot>[] : topBarSlots(platform: actions.platform.platform);
    return [
      if (switchRoom)
        VideoIconButton(
          key: const ValueKey('live-play-switch-room'),
          tooltip: i18n('switch_live_room'),
          onPressed: () => showRoomSwitchPanel(context, controller),
          icon: const Icon(AppIcons.switchRoom),
        ),
      if (iptv)
        VideoIconButton(
          key: const ValueKey('live-play-guide'),
          tooltip: i18n('view_schedule'),
          onPressed: () => unawaited(showIptvGuide(context, controller)),
          icon: const Icon(AppIcons.iptvGuide),
        ),
      for (final slot in slots)
        switch (slot) {
          // On narrow phones (<1024 px) with IPTV, Guide takes the second slot
          // so top-right stays capped at ≤4 high-frequency icons (Sheet 22).
          TopBarSlot.audioOnly when !iptv || includeSecondary => _AudioOnlyButton(
            controller: controller,
            onInteract: actions.onInteract,
          ),
          TopBarSlot.audioOnly => const SizedBox.shrink(),
          TopBarSlot.cast when includeSecondary => ListenableSelector<bool>(
            listenable: controller,
            selector: () => controller.stage == RoomStage.playing,
            builder: (context, playing, _) => VideoIconButton(
              key: const ValueKey('live-play-cast'),
              tooltip: i18n('cast_screen'),
              iconSize: 22,
              onPressed: playing ? () => showStreamPanel(context, controller, StreamUse.cast) : null,
              icon: const Icon(AppIcons.cast),
            ),
          ),
          TopBarSlot.cast => const SizedBox.shrink(),
          TopBarSlot.pip when includeSecondary => _PipSlot(actions: actions),
          TopBarSlot.pip => const SizedBox.shrink(),
        },
    ];
  }
}

/// The mini window's button, with the space it will take kept from the first
/// frame (U.2j).
///
/// Asking the platform is asynchronous, and the bars used to draw nothing in
/// its place until the answer came back: the button then popped in and
/// pushed every icon beside it (and the title) sideways, which read as the
/// top-right corner jumping as a room opened. The answer is now got at once
/// wherever the platform can give it, and the slot holds its footprint while
/// the system is still deciding.
class _PipSlot extends StatelessWidget {
  const new({required this.actions});

  final PlayerBarActions actions;

  @override
  Widget build(BuildContext context) {
    final now = RoomMiniScope.maybeOf(context)?.supportedNow;
    if (now == false) return const SizedBox.shrink();
    if (now != null) return _button(context);
    return FutureBuilder<bool>(
      future: actions.pipSupported,
      builder: (context, snapshot) {
        // Only where the platform has a mini window (U.2j).
        if (!(snapshot.data ?? false)) {
          return snapshot.hasData
              ? const SizedBox.shrink()
              : const SizedBox(width: kMinInteractiveDimension, height: kMinInteractiveDimension);
        }
        return _button(context);
      },
    );
  }

  Widget _button(BuildContext context) {
    Widget iconButton(bool busy) => VideoIconButton(
      key: const ValueKey('live-play-pip'),
      tooltip: i18n('float_window_play'),
      iconSize: 22,
      onPressed: busy ? null : actions.onPip,
      icon: busy
          ? const SizedBox.square(
              key: ValueKey('live-play-pip-busy'),
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: OnVideoColors.foreground),
            )
          : const Icon(AppIcons.floatWindow),
    );
    // A spinner while it opens or closes.
    final preparing = RoomMiniScope.maybeOf(context)?.preparing;
    if (preparing == null) return iconButton(false);
    return ValueListenableBuilder<bool>(valueListenable: preparing, builder: (context, busy, _) => iconButton(busy));
  }
}

/// The "● 录制中" mark before the inline title; it opens the record panel
/// (U.2f).
class _RecordingMark extends StatelessWidget {
  const new({required this.controller});

  final LiveRoomController controller;

  @override
  Widget build(BuildContext context) => RoomRecordingBadge(
    room: controller.room,
    gap: 8,
    tapKey: const ValueKey('live-play-recording-mark'),
    onTap: () => RoomPanelScope.maybeOf(context)?.open(RoomPanelKind.record),
  );
}

/// The room's title on the picture (16, semi-bold, white) and, unless
/// [programme] is false, the IPTV programme under it.
class _VideoTitle extends StatelessWidget {
  const new({required this.controller, this.programme = true});

  final LiveRoomController controller;
  final bool programme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableSelector<(String, String)>(
      listenable: controller,
      selector: () {
        final room = controller.room;
        return (roomLabel(room), controller.catchup?.title ?? room.currentProgramme?.trim() ?? '');
      },
      builder: (context, value, _) {
        final (title, now) = value;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                key: const ValueKey('live-play-video-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.emphasis.copyWith(
                  color: OnVideoColors.foreground,
                  shadows: OnVideoColors.shadows,
                ),
              ),
              if (programme && now.isNotEmpty)
                Text(
                  // U.2g c18: "正在回看: 节目名" while a programme is replayed.
                  '${i18n(controller.catchup == null ? 'now_playing' : 'live_play_guide_replaying_now')}: $now',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: OnVideoColors.secondary,
                    shadows: OnVideoColors.shadows,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A07.17 c2: the room strip folded into the picture's title on a phone held
/// sideways: the title with "⌄", the figures under it ([AudienceStrip]); a
/// tap opens or closes the room details over the chat list.
class _StripTitle extends StatelessWidget {
  const new({required this.controller, required this.onTap});

  final LiveRoomController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: i18n('live_play_details'),
      child: InkWell(
        key: const ValueKey('live-play-video-title-details'),
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: ListenableSelector<String>(
                      listenable: controller,
                      selector: () => roomLabel(controller.room),
                      builder: (context, title, _) => Text(
                        title,
                        key: const ValueKey('live-play-video-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.emphasis.copyWith(
                          color: OnVideoColors.foreground,
                          shadows: OnVideoColors.shadows,
                        ),
                      ),
                    ),
                  ),
                  const Icon(AppIcons.dropDown, size: 18),
                ],
              ),
              AudienceStrip(controller: controller, onVideo: true),
            ],
          ),
        ),
      ),
    );
  }
}

class _AudioOnlyButton extends StatelessWidget {
  const new({required this.controller, required this.onInteract});

  final LiveRoomController controller;
  final VoidCallback onInteract;

  @override
  Widget build(BuildContext context) => ListenableSelector<(bool, bool)>(
    listenable: controller,
    selector: () => (controller.audioOnly, controller.stage == RoomStage.playing),
    builder: (context, value, _) {
      final (audioOnly, playing) = value;
      return VideoIconButton(
        key: const ValueKey('live-play-audio-only'),
        tooltip: i18n(audioOnly ? 'restore_video_mode' : 'switch_audio_only_mode'),
        iconSize: 22,
        color: audioOnly ? OnVideoColors.active : null,
        onPressed: playing
            ? () {
                onInteract();
                unawaited(controller.setAudioOnly(enabled: !audioOnly));
              }
            : null,
        icon: Icon(audioOnly ? AppIcons.audioOnlyActive : AppIcons.audioOnly),
      );
    },
  );
}

/// The bars along the bottom of the picture (3.x `BottomActionBar`):
///
/// - inline (U.2a change 4, U.2d change 6): play or pause, refresh, the
///   danmaku switch and settings on the left; the orientation (phones), the
///   volume (desktops), fold the chat (wide), the in-window fullscreen
///   (desktops) and the fullscreen on the right;
/// - landscape (U.2c): play, refresh, follow, the danmaku switch and
///   settings; the local danmaku composer (U.2k's `LocalDanmakuComposer`) in
///   the middle, a star where the middle is narrow (change 3); quality, line (U.2f), the orientation, the fit (change
///   6), the volume (desktops) and leaving the fullscreen;
/// - portrait fullscreen (U.2b change 7): the composer, quality and line;
///   under them play, refresh, the danmaku switch and settings, then the
///   picture mode, the orientation and leaving the fullscreen.
class PlayerBottomBar extends ConsumerWidget {
  /// Creates the bar.
  const new({required this.actions, super.key});

  /// The player's actions.
  final PlayerBarActions actions;

  Future<void> _toggleDanmaku(LiveStore store) async {
    final hide = actions.showDanmaku;
    await store.settings.set(Settings.hideDanmaku, hide);
    if (!hide) return;
    // E4: the first time, say the chat list keeps showing them.
    if (await store.meta.get(danmakuOffHintKey) == '1') return;
    await store.meta.set(danmakuOffHintKey, '1');
    AppNavigator.toast(i18n('live_play_danmaku_off_hint'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.read(storeProvider);
    final display = watchSetting(ref, Settings.enableDanmakuDisplay);
    final controller = actions.controller;
    final arrangement = actions.arrangement;
    final playPause = StreamBuilder<PlaybackState>(
      stream: controller.session.states,
      initialData: controller.session.state,
      builder: (context, snapshot) {
        final paused =
            snapshot.data?.status == PlaybackStatus.paused ||
            snapshot.data?.status == PlaybackStatus.stopped ||
            controller.isArchive && snapshot.data?.status == PlaybackStatus.completed;
        return VideoIconButton(
          key: const ValueKey('live-play-pause'),
          tooltip: i18n(paused ? 'live_play_play' : 'live_play_pause'),
          iconSize: 28,
          onPressed: () {
            actions.onInteract();
            unawaited(controller.togglePlayback());
          },
          icon: Icon(paused ? AppIcons.play : AppIcons.pause),
        );
      },
    );
    final refresh = VideoIconButton(
      key: const ValueKey('live-play-refresh'),
      tooltip: i18n('live_play_refresh_room'),
      onPressed: () {
        actions.onInteract();
        unawaited(controller.load());
      },
      icon: const Icon(AppIcons.refresh),
    );
    final danmakuToggle = VideoIconButton(
      key: const ValueKey('live-play-danmaku-toggle'),
      tooltip: i18n(actions.showDanmaku ? 'live_play_hide_danmaku' : 'show_danmaku'),
      onPressed: () {
        actions.onInteract();
        unawaited(_toggleDanmaku(store));
      },
      onLongPress: () {
        actions.onInteract();
        showRoomDanmakuSettings(context, controller);
      },
      icon: DanmakuIcon(actions.showDanmaku ? DanmakuIconKind.on : DanmakuIconKind.off),
    );
    final danmaku = [
      if (display) ...[
        danmakuToggle,
        VideoIconButton(
          key: const ValueKey('live-play-danmaku-settings'),
          tooltip: i18n('danmaku_settings'),
          onPressed: () => showRoomDanmakuSettings(context, controller),
          icon: const DanmakuIcon(DanmakuIconKind.settings),
        ),
      ],
    ];
    final liveQuickToolsAvailable = !controller.isArchive && controller.site.id != SiteIds.iptv;
    List<Widget> liveQuickIcons(double width, {bool compact = false}) {
      // Reserve ultra-narrow portrait rows (<370dp inner width = <=378dp viewport) for
      // pinned playback/quality/mode controls without horizontal scroll; translation &
      // VPN stay 1-tap reachable in RoomMenuButton there. Normal phones (>=380dp, e.g.
      // 393dp iPhone & 400dp Redmi), landscape bars, tablets & desktops render the
      // compact CC & VPN micro-icons right beside StreamPickers.
      if (!liveQuickToolsAvailable || width < 370) return const [];
      final showMs = !compact && width >= 400;
      return [
        _PlayerTranslateMicroButton(
          onInteract: actions.onInteract,
          onMenu: actions.onMenu,
          showLatencyText: showMs,
          compact: compact,
        ),
        _PlayerProxyMicroButton(
          controller: controller,
          onInteract: actions.onInteract,
          onMenu: actions.onMenu,
          showLatencyText: showMs,
          compact: compact,
        ),
      ];
    }

    final hasLocalComposer = LocalRoomScope.maybeOf(context) != null && localInteractionAvailable(ref);
    final follow = ListenableSelector<String>(
      listenable: controller,
      selector: () => controller.room.identityKey,
      builder: (context, _, _) =>
          FollowButton(room: controller.room, latest: () => controller.room, place: FollowButtonPlace.video),
    );
    final isFullscreen = actions.display != RoomDisplay.inline;
    Widget streamsFor(double width, {bool compactLabel = false}) => StreamPickers(
      controller: controller,
      onVideo: true,
      preferAbove: true,
      fullscreen: isFullscreen,
      compactLabel: compactLabel,
      availableWidth: width,
      onReopen: actions.onReopen,
      onMenu: actions.onMenu,
    );
    final compactPortrait =
        actions.platform.mobile &&
        (arrangement == ControlsArrangement.portraitFullscreen ||
            arrangement == ControlsArrangement.inline && MediaQuery.orientationOf(context) == Orientation.portrait);
    final orientation = actions.platform.mobile && !compactPortrait
        ? _OrientationButton(choice: actions.orientation, onMenu: actions.onMenu)
        : null;
    final volume = actions.platform.desktop
        ? VolumeSlider(controller: controller, onInteract: actions.onInteract, onHolding: actions.onMenu)
        : null;
    final fullscreen = _fullscreenButton();
    return switch (arrangement) {
      ControlsArrangement.inline => _bar(
        LayoutBuilder(
          builder: (context, constraints) {
            final pinThree = constraints.maxWidth >= 360;
            final pinTwo = constraints.maxWidth >= 200;
            final compactMobileInline = volume == null && constraints.maxWidth < 380;
            final pinStreams =
                actions.pickersInBar && volume == null && constraints.maxWidth < 360 && constraints.maxWidth >= 240;
            final streams = actions.pickersInBar
                ? streamsFor(constraints.maxWidth, compactLabel: compactMobileInline)
                : null;
            final pinnedLeft = [playPause, if (pinTwo) refresh, if (pinThree && danmaku.isNotEmpty) danmaku.first];
            final scrollLeft = [if (!pinTwo) refresh, if (pinThree) ...danmaku.skip(1) else ...danmaku];
            return _InlineRow(
              pinnedLeft: pinnedLeft,
              left: scrollLeft,
              right: [
                // Narrow portrait inline bars (<480dp) already have 1-tap VPN + Translate buttons
                // directly beneath the video in the chat tab bar; keep the video bar unclipped so
                // StreamPickers never scroll off-screen on 393-412dp phones.
                if (constraints.maxWidth >= 480) ...liveQuickIcons(constraints.maxWidth),
                if (streams != null && !pinStreams) streams,
                ?orientation,
                ?volume,
                if (actions.wide case final wide?)
                  VideoIconButton(
                    key: const ValueKey('live-play-chat-column'),
                    tooltip: i18n(wide.chatCollapsed ? 'live_play_show_chat' : 'live_play_hide_chat'),
                    onPressed: wide.onToggleChat,
                    icon: const Icon(AppIcons.chatColumn),
                  ),
                if (actions.onWindowFullscreen case final onWindow?) _WindowFullscreenButton(onPressed: onWindow),
              ],
              pinnedRight: [if (streams != null && pinStreams) streams, fullscreen],
            );
          },
        ),
      ),
      // Sheet 22 / RM-022: Orientation & VideoFit moved into RoomMenuPanel
      // inline segmented rows; [Pause][Refresh] pinned left and
      // [StreamPickers][ExitFS] pinned right outside any scroll!
      ControlsArrangement.landscape => _bar(
        LayoutBuilder(
          builder: (context, constraints) {
            final exitButton = actions.display == RoomDisplay.windowFullscreen && actions.onWindowFullscreen != null
                ? _WindowFullscreenButton(onPressed: actions.onWindowFullscreen!, active: true)
                : fullscreen;
            final streams = streamsFor(constraints.maxWidth, compactLabel: constraints.maxWidth < 420);
            final composer = LocalDanmakuComposer.onVideo(onHold: actions.onMenu);
            if (constraints.maxWidth < composerFoldMinWidth) {
              final compactFollow = ListenableSelector<String>(
                listenable: controller,
                selector: () => controller.room.identityKey,
                builder: (context, _, _) => FollowButton(
                  room: controller.room,
                  latest: () => controller.room,
                  place: FollowButtonPlace.video,
                  compact: true,
                ),
              );
              final pinStreams = constraints.maxWidth >= 400;
              return _InlineRow(
                pinnedLeft: [playPause, refresh],
                left: [
                  compactFollow,
                  ...danmaku,
                  if (hasLocalComposer) SizedBox(width: 48, child: composer),
                ],
                right: [
                  ...liveQuickIcons(constraints.maxWidth, compact: constraints.maxWidth < 460),
                  if (!pinStreams) streams,
                  ?volume,
                ],
                pinnedRight: [if (pinStreams) streams, exitButton],
              );
            }
            return Row(
              children: [
                playPause,
                refresh,
                follow,
                ...danmaku,
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Center(
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: composer),
                    ),
                  ),
                ),
                ...liveQuickIcons(constraints.maxWidth),
                streams,
                ?volume,
                exitButton,
              ],
            );
          },
        ),
      ),
      // Plan A Zero-Scroll Portrait-FS Single Row: [Pause] pinned left,
      // [PortraitModeButton?][ExitFS] locked outside scroll on the right so
      // PortraitModeButton is 100% always visible; DanmakuSettings lives in
      // RoomMenuPanel and on long-press of DanmakuToggle.
      ControlsArrangement.portraitFullscreen => _bar(
        LayoutBuilder(
          builder: (context, constraints) => KeyedSubtree(
            key: const ValueKey('live-play-bottom-first-row'),
            child: _InlineRow(
              pinnedLeft: [playPause],
              left: [
                if (display) danmakuToggle,
                if (hasLocalComposer) SizedBox(width: 48, child: LocalDanmakuComposer.onVideo(onHold: actions.onMenu)),
              ],
              right: [
                ...liveQuickIcons(constraints.maxWidth, compact: constraints.maxWidth < 400),
                streamsFor(constraints.maxWidth, compactLabel: true),
              ],
              pinnedRight: [
                if (actions.portraitStream) PortraitModeButton(onMenu: actions.onMenu),
                fullscreen,
              ],
            ),
          ),
        ),
      ),
    };
  }

  /// The fullscreen button: enters (inline, a short window's page) or leaves
  /// (fullscreen) it.
  Widget _fullscreenButton() {
    final inside = actions.display != RoomDisplay.inline;
    return VideoIconButton(
      key: const ValueKey('live-play-fullscreen'),
      tooltip: i18n(inside ? 'exit_fullscreen' : 'live_play_fullscreen'),
      iconSize: 26,
      onPressed: actions.onToggleFullscreen,
      icon: Icon(inside ? AppIcons.exitFullscreen : AppIcons.fullscreen),
    );
  }

  Widget _bar(Widget row) => _ShadedBar(
    shadeKey: const ValueKey('live-play-bottom-shade'),
    edge: VerticalDirection.down,
    child: Padding(
      padding: EdgeInsets.only(top: actions.overPanel ? panelShadeReach : controlShadeReach),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: controlBarHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: actions.arrangement == ControlsArrangement.landscape ? 8 : 4),
            child: KeyedSubtree(key: const ValueKey('live-play-bottom-bar'), child: row),
          ),
        ),
      ),
    ),
  );
}

/// A row of the bars: [pinnedLeft] stays locked at the start, [pinnedRight]
/// (fullscreen, and PortraitModeButton / compact StreamPickers when locked)
/// stays locked at the end, and [left]/[right] fill the middle, scrolling
/// sideways only when a narrow viewport cannot hold them without clipping the
/// locked primary controls (RM-021, B09 c3).
class _InlineRow extends StatelessWidget {
  const new({required this.left, required this.right, this.pinnedLeft = const [], this.pinnedRight = const []});

  final List<Widget> pinnedLeft;
  final List<Widget> left;
  final List<Widget> right;
  final List<Widget> pinnedRight;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ...pinnedLeft,
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(mainAxisSize: MainAxisSize.min, children: left),
                  Row(mainAxisSize: MainAxisSize.min, children: right),
                ],
              ),
            ),
          ),
        ),
      ),
      ...pinnedRight,
    ],
  );
}

/// The in-window fullscreen (3.x `ExpandWindowButton`, U.2d 15): the picture
/// fills the window, the app bar and the chat hide; Esc leaves it.
class _WindowFullscreenButton extends StatelessWidget {
  const new({required this.onPressed, this.active = false});

  final VoidCallback onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) => VideoIconButton(
    key: const ValueKey('live-play-window-fullscreen'),
    tooltip: i18n(active ? 'live_play_window_fullscreen_exit' : 'live_play_window_fullscreen'),
    iconSize: 26,
    onPressed: onPressed,
    icon: RotatedBox(quarterTurns: 1, child: Icon(active ? AppIcons.windowFullscreenExit : AppIcons.windowFullscreen)),
  );
}

/// The room's orientation (3.x `PortraitOrientationButton`): yellow when it
/// is not "自动识别"; a long press shows the current choice (E6); a tap opens
/// the orientation menu above it (docs/A-界面设计/A07-直播间界面/A07.12-直播间子弹窗统一 c6).
class _OrientationButton extends StatelessWidget {
  const new({required this.choice, this.onMenu});

  final RoomOrientationChoice choice;

  /// Told when the menu opens and closes.
  final ValueChanged<bool>? onMenu;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: choice,
    builder: (context, _) {
      final value = choice.value;
      return VideoIconButton(
        key: const ValueKey('live-play-orientation'),
        tooltip: i18n('live_play_orientation_now', args: {'value': roomOrientationName(value)}),
        iconSize: 22,
        color: value == RoomOrientation.automatic ? null : OnVideoColors.active,
        onPressed: () async {
          onMenu?.call(true);
          await showRoomOrientationMenu(context, choice, onVideo: true);
          onMenu?.call(false);
        },
        icon: Icon(switch (value) {
          RoomOrientation.automatic => AppIcons.orientationAuto,
          RoomOrientation.portrait => AppIcons.orientationPortrait,
          RoomOrientation.landscape => AppIcons.orientationLandscape,
        }),
      );
    },
  );
}

/// A bar over the shade along one [edge] of the picture: the shade (60 %
/// black fading into the picture, U.2a change 3) lets taps through to the
/// picture; only the bar's buttons take them.
class _ShadedBar extends StatelessWidget {
  const new({required this.shadeKey, required this.edge, required this.child, super.key});

  final Key shadeKey;
  final VerticalDirection edge;
  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    // Its own layer: a bar that fades in or out, a volume slider dragged or
    // a title that changes its words repaints the bar, not the picture and
    // the flying danmaku under it.
    child: Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              key: shadeKey,
              decoration: BoxDecoration(gradient: OnVideoColors.shade(edge: edge)),
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

/// Tracks the live width of the landscape fullscreen battery + compact HUD row
/// across [PlayerTopBar] and `PlaybackHud` so the fading top-bar title never
/// collides with asynchronous battery/clock sizing (RM-017).
final class PlayerStatusWidth extends ChangeNotifier {
  double _battery = 0;
  double _hud = 0;
  double _total = 0;
  bool _pendingNotify = false;
  bool _disposed = false;

  /// Width reserved when [PlayerTopBar] hands status ownership to `PlaybackHud`.
  double get reserved => math.max(_total, _battery + _hud);

  /// Records the laid-out width of the active `PlayerBattery` chip.
  void reportBattery(double width) {
    if (width == _battery) return;
    _battery = width;
    _scheduleNotify();
  }

  /// Records the laid-out width of the inline `PlaybackHudView` chip row.
  void reportHud(double width) {
    if (width == _hud) return;
    _hud = width;
  }

  /// Records the laid-out combined width of the visible status slot.
  void reportTotal(double width) {
    if (width == _total) return;
    _total = width;
  }

  void _scheduleNotify() {
    if (_pendingNotify || _disposed) return;
    _pendingNotify = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingNotify = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Synchronously measures its child's width during layout without extra build
/// passes (RM-017).
class PlayerStatusMeasure extends SingleChildRenderObjectWidget {
  /// Creates a measurement wrapper invoking [onWidth] during `performLayout`.
  const new({required this.onWidth, required super.child, super.key});

  /// Invoked synchronously with the child's laid-out width.
  final ValueChanged<double> onWidth;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStatusMeasure(onWidth);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) {
    (renderObject as _RenderStatusMeasure).onWidth = onWidth;
  }
}

class _RenderStatusMeasure extends RenderProxyBox {
  new(this.onWidth);

  ValueChanged<double> onWidth;

  @override
  void performLayout() {
    super.performLayout();
    onWidth(size.width);
  }
}

// Keep the title in place while the surrounding controls fade out (RM-017).
// Hidden status owns no battery polling, clock timer or statistics subscription,
// while synchronous layout measurement across both [PlayerTopBar] and
// `PlaybackHud` guarantees the reserved footprint never lags behind
// asynchronous battery/clock sizing and never collides with the room title.
class _StatusSlot extends StatefulWidget {
  const new({required this.visible, required this.maxWidth, required this.child, this.tracker});
  final bool visible;
  final double maxWidth;
  final PlayerStatusWidth? tracker;
  final Widget child;
  @override
  State<_StatusSlot> createState() => _StatusSlotState();
}

class _StatusSlotState extends State<_StatusSlot> {
  Size _last = Size.zero;

  void _onLayout(Size size) {
    if (!widget.visible) return;
    _last = size;
    widget.tracker?.reportTotal(size.width);
  }

  double _reservedWidth() => math.max(_last.width, widget.tracker?.reserved ?? 0);

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) {
      Widget buildSpace() =>
          _ReservedStatusSpace(widthOf: _reservedWidth, height: _last.height, maxWidth: widget.maxWidth);
      final tracker = widget.tracker;
      if (tracker == null) return buildSpace();
      return ListenableBuilder(listenable: tracker, builder: (_, _) => buildSpace());
    }
    return _StatusMeasureBox(onLayout: _onLayout, child: widget.child);
  }
}

class _ReservedStatusSpace extends LeafRenderObjectWidget {
  const new({required this.widthOf, required this.height, required this.maxWidth});

  final double Function() widthOf;
  final double height;
  final double maxWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReservedStatusSpace(widthOf: widthOf, height: height, maxWidth: maxWidth);

  @override
  void updateRenderObject(BuildContext context, _RenderReservedStatusSpace renderObject) {
    renderObject.update(widthOf: widthOf, height: height, maxWidth: maxWidth);
  }
}

class _RenderReservedStatusSpace extends RenderBox {
  new({required this.widthOf, required this.height, required this.maxWidth});

  double Function() widthOf;
  double _lastDesired = 0;
  double height;
  double maxWidth;

  void update({required double Function() widthOf, required double height, required double maxWidth}) {
    this.widthOf = widthOf;
    final desired = widthOf().clamp(0.0, maxWidth);
    if (this.height == height && this.maxWidth == maxWidth && desired == _lastDesired) return;
    this.height = height;
    this.maxWidth = maxWidth;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    _lastDesired = widthOf().clamp(0.0, maxWidth);
    size = constraints.constrain(Size(_lastDesired, height));
  }
}

class _StatusMeasureBox extends SingleChildRenderObjectWidget {
  const new({required this.onLayout, required super.child});

  final ValueChanged<Size> onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStatusMeasureBox(onLayout);

  @override
  void updateRenderObject(BuildContext context, _RenderStatusMeasureBox renderObject) {
    renderObject.onLayout = onLayout;
  }
}

class _RenderStatusMeasureBox extends RenderProxyBox {
  new(this.onLayout);

  ValueChanged<Size> onLayout;

  @override
  void performLayout() {
    super.performLayout();
    onLayout(size);
  }
}

/// Compact on-video CC small-icon control positioned directly beside [StreamPickers]
/// (画质/线路) with crisp tabular latency feedback (`0ms` / `18ms`) and one-tap sheet access.
class _PlayerTranslateMicroButton extends ConsumerWidget {
  const new({required this.onInteract, required this.onMenu, this.showLatencyText = true, this.compact = false});

  final VoidCallback onInteract;
  final ValueChanged<bool> onMenu;
  final bool showLatencyText;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    const palette = LiveColorTokens.darkTheater;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final prefs = host.preferences;
        final enabled = prefs.enabled;
        final failed = enabled && host.snapshot.state == TranslationRuntimeState.failed;
        final ms = host.lastTranslateLatencyMs;
        final showText = enabled && prefs.showLatencyHud && showLatencyText;
        final accent = !enabled
            ? OnVideoColors.foreground
            : failed
            ? palette.error
            : ms == null
            ? palette.brand
            : (ms <= 120 ? palette.success : (ms <= 450 ? palette.warning : palette.error));
        final label = failed ? '异常' : (ms != null ? '${ms}ms' : '译');
        final tooltip = enabled ? '实时翻译 (${host.activeLatencyBadgeText}) · 点击调节 · 长按关闭' : '实时字幕与翻译 · 点击设置 · 长按开启';
        return Padding(
          padding: EdgeInsets.only(right: compact ? 2 : 4),
          child: Tooltip(
            message: tooltip,
            child: InkWell(
              key: const ValueKey('live-play-cc-toggle'),
              borderRadius: AppRadii.chip,
              onTap: () async {
                onInteract();
                onMenu(true);
                await showTranslationControlSheet(context);
                onMenu(false);
              },
              onLongPress: () {
                onInteract();
                unawaited(host.setEnabled(enabled: !enabled));
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: kMinInteractiveDimension, minWidth: compact ? 30 : 34),
                child: Center(
                  child: Container(
                    height: compact ? 28 : 30,
                    padding: EdgeInsets.symmetric(horizontal: showText ? 7 : (compact ? 5 : 6)),
                    decoration: BoxDecoration(
                      color: enabled ? accent.withValues(alpha: 0.22) : OnVideoColors.surfaceChip,
                      borderRadius: AppRadii.chip,
                      border: Border.all(color: enabled ? accent.withValues(alpha: 0.65) : OnVideoColors.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.localOverlay, size: compact ? 15 : 16, color: accent),
                        if (showText) ...[
                          const SizedBox(width: 4),
                          Text(
                            label,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: OnVideoColors.foreground,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                              shadows: OnVideoColors.shadows,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact on-video VPN/Proxy small-icon control positioned directly beside [StreamPickers]
/// (画质/线路) showing live platform latency (`48ms` / `直连`) with one-tap node switching.
class _PlayerProxyMicroButton extends ConsumerStatefulWidget {
  const new({
    required this.controller,
    required this.onInteract,
    required this.onMenu,
    this.showLatencyText = true,
    this.compact = false,
  });

  final LiveRoomController controller;
  final VoidCallback onInteract;
  final ValueChanged<bool> onMenu;
  final bool showLatencyText;
  final bool compact;

  @override
  ConsumerState<_PlayerProxyMicroButton> createState() => _PlayerProxyMicroButtonState();
}

class _PlayerProxyMicroButtonState extends ConsumerState<_PlayerProxyMicroButton> {
  Timer? _probeTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleProbe());
  }

  @override
  void didUpdateWidget(_PlayerProxyMicroButton old) {
    super.didUpdateWidget(old);
    if (old.controller.site.id != widget.controller.site.id) _scheduleProbe();
  }

  bool _shouldShow(ProxySubscriptionHost host, String site) =>
      host.showRoomVpnBadge &&
      (host.siteUsesProxy(site) ||
          SiteRoutingDefaults.requiresProxyByDefault(site) ||
          host.routingMode != ProxyRoutingMode.manual);

  void _scheduleProbe() {
    _probeTimer?.cancel();
    _probeTimer = null;
    if (!mounted) return;
    final host = ref.read(proxySubscriptionHostProvider);
    final site = widget.controller.site.id;
    if (!_shouldShow(host, site)) return;
    if (Platform.environment.containsKey('FLUTTER_TEST') && host.liveProbeOverride == null) return;
    unawaited(host.probeLiveSiteLatency(site));
    _probeTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (!mounted) return;
      final h = ref.read(proxySubscriptionHostProvider);
      if (_shouldShow(h, widget.controller.site.id)) {
        unawaited(h.probeLiveSiteLatency(widget.controller.site.id));
      }
    });
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(proxySubscriptionHostProvider);
    final site = widget.controller.site.id;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        if (!_shouldShow(host, site)) return const SizedBox.shrink();
        final usesProxy = host.siteUsesProxy(site);
        final ms = host.liveLatencyMsFor(site);
        final failed = host.liveProbeFailed(site);
        const palette = LiveColorTokens.darkTheater;
        final accent = failed
            ? palette.error
            : ms != null
            ? (ms <= 160 ? palette.success : (ms <= 360 ? palette.warning : palette.error))
            : (usesProxy && host.localRelayAlive ? palette.success : OnVideoColors.foreground);
        final label = ms != null ? '${ms}ms' : (failed ? '超时' : (usesProxy ? 'VPN' : '直连'));
        final tooltip = ms != null
            ? '${usesProxy ? '代理 / VPN' : '直连'} 延迟 $ms ms · 点击调节与换节点'
            : '${usesProxy ? '代理 / VPN' : '直连模式'} · 点击调节与测速';
        return Padding(
          padding: EdgeInsets.only(right: widget.compact ? 2 : 4),
          child: Tooltip(
            message: tooltip,
            child: InkWell(
              key: const ValueKey('live-play-vpn-badge'),
              borderRadius: AppRadii.chip,
              onTap: () async {
                widget.onInteract();
                widget.onMenu(true);
                await showLiveRoomProxySheet(
                  context,
                  site: site,
                  onReconnect: () => unawaited(widget.controller.retry()),
                );
                widget.onMenu(false);
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: kMinInteractiveDimension, minWidth: widget.compact ? 30 : 34),
                child: Center(
                  child: Container(
                    height: widget.compact ? 28 : 30,
                    padding: EdgeInsets.symmetric(horizontal: widget.showLatencyText ? 7 : (widget.compact ? 5 : 6)),
                    decoration: BoxDecoration(
                      color: OnVideoColors.surfaceChip,
                      borderRadius: AppRadii.chip,
                      border: Border.all(
                        color: failed || ms != null ? accent.withValues(alpha: 0.55) : OnVideoColors.borderSubtle,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.settingsAppProxy, size: widget.compact ? 14 : 15, color: accent),
                        if (widget.showLatencyText) ...[
                          const SizedBox(width: 4),
                          Text(
                            label,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: OnVideoColors.foreground,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                              shadows: OnVideoColors.shadows,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
