import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/styled_danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';
import 'package:pure_live/shared/rooms/video_fit.dart' show videoFits;
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';

/// The TV room's video plane and flying danmaku overlay.
class TvRoomPicture extends ConsumerWidget {
  /// Creates the picture layer for [controller].
  const new({required this.controller, required this.clearance, required this.onSwitchEmbedded, super.key});

  /// Active room controller owning playback and flying danmaku streams.
  final LiveRoomController controller;

  /// Edge clearance reserved for banners and control bars.
  final EdgeInsets clearance;

  /// Switches back from standalone mpv playback to embedded rendering.
  final VoidCallback onSwitchEmbedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fit = videoFits[watchSetting(ref, Settings.videoFitIndex).clamp(0, videoFits.length - 1)];
    final showDanmaku = watchSetting(ref, Settings.enableDanmakuDisplay) && !watchSetting(ref, Settings.hideDanmaku);
    return Stack(
      fit: StackFit.expand,
      children: [
        LiveVideoView(
          session: controller.session,
          fit: fit,
          mirrored: watchSetting(ref, Settings.videoMirror),
          standalonePlaceholder: (context) => _StandaloneMpvPlaceholder(onSwitchEmbedded: onSwitchEmbedded),
        ),
        EmoteTableBuilder(
          platform: controller.room.platform,
          builder: (context, emotes) => StreamBuilder<PlaybackState>(
            stream: controller.session.states,
            initialData: controller.session.state,
            builder: (context, state) => StyledDanmakuOverlay(
              messages: controller.flying,
              emotes: emotes.withUnicodeFallback,
              markedUserColor: watchMarkedVideoUsers(ref, controller.room.platform, Theme.of(context).colorScheme),
              retractions: controller.retractions,
              look: danmakuLookOf(ref),
              visible: showDanmaku,
              giftClearance: clearance,
              running: danmakuRunning(
                (state.data ?? controller.session.state).status,
                watchSetting(ref, Settings.danmakuPausedBehavior),
              ),
              maxVisible: watchSetting(ref, Settings.danmakuMaxVisibleCount),
            ),
          ),
        ),
      ],
    );
  }
}

/// In-room placeholder with a one-tap switch back to embedded rendering.
class _StandaloneMpvPlaceholder extends StatelessWidget {
  const new({required this.onSwitchEmbedded});

  final VoidCallback onSwitchEmbedded;

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(scale.px(24)),
        child: DecoratedBox(
          key: const ValueKey('standalone-mpv-placeholder'),
          decoration: BoxDecoration(color: OnVideoColors.panel, borderRadius: BorderRadius.circular(scale.px(14))),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: scale.px(24), vertical: scale.px(20)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  i18nOr(
                    'standalone_mpv_active_title',
                    i18nChinese ? '已在独立 mpv 窗口中播放' : 'Playing in standalone mpv window',
                  ),
                  textAlign: TextAlign.center,
                  style: scale.font(TvTextSize.heading, color: OnVideoColors.foreground),
                ),
                SizedBox(height: scale.px(8)),
                Text(
                  i18nOr(
                    'standalone_mpv_active_hint',
                    i18nChinese
                        ? '视频画面由独立 mpv 窗口渲染；应用内控制与弹幕列表仍可正常使用。'
                        : 'Video is rendered in the standalone mpv window. In-app controls and chat remain available.',
                  ),
                  textAlign: TextAlign.center,
                  style: scale.font(TvTextSize.small, color: OnVideoColors.secondary),
                ),
                SizedBox(height: scale.px(16)),
                TvButton(
                  key: const ValueKey('standalone-mpv-switch-embedded'),
                  small: true,
                  label: i18nOr('standalone_mpv_switch_embedded', i18nChinese ? '切回内嵌播放' : 'Switch back to embedded'),
                  onTap: onSwitchEmbedded,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
