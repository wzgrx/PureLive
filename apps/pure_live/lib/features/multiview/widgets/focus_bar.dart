import 'dart:async';

import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/widgets/stream_picker.dart';
import 'package:pure_live/i18n/i18n.dart';

/// The large cell's controls in the immersive and fullscreen modes (3.x
/// `_buildLargeControlBar`, docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 c14): pause, refresh, the
/// danmaku and its settings, the unified Sheet 13 Form E quality/line pill,
/// volume (opens cell controls), and enter-fullscreen (only in immersive mode;
/// exit-fullscreen and record live exclusively in the bare capsule to avoid
/// duplicate controls, RM-140).
class FocusControlBar extends StatelessWidget {
  /// Creates the bar of cell [index].
  const new({
    required this.controller,
    required this.index,
    required this.fullscreen,
    required this.onDanmakuSettings,
    required this.onVolume,
    required this.onFullscreen,
    this.onMenu,
    super.key,
  });

  /// The page's controller.
  final MultiviewController controller;

  /// The large cell.
  final int index;

  /// The page is in fullscreen (exit lives exclusively in the bare capsule).
  final bool fullscreen;

  /// Opens the danmaku settings panel.
  final VoidCallback onDanmakuSettings;

  /// Opens the cell's panel (its volume).
  final VoidCallback onVolume;

  /// Enters fullscreen when in immersive mode.
  final VoidCallback onFullscreen;

  /// Told when a quality or line menu opens and closes.
  final ValueChanged<bool>? onMenu;

  @override
  Widget build(BuildContext context) {
    final cells = controller.cells;
    if (index < 0 || index >= cells.length) return const SizedBox.shrink();
    final cell = cells[index];
    final session = cell.session;
    final accent = LiveColorTokens.of(context).brand;
    Widget button(String key, String tooltip, Widget icon, VoidCallback onPressed) => IconButton(
      key: ValueKey('multiview-bar-$key'),
      tooltip: tooltip,
      color: OnVideoColors.foreground,
      iconSize: 20,
      onPressed: onPressed,
      icon: icon,
    );
    return Container(
      key: const ValueKey('multiview-control-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: OnVideoColors.scrim,
        borderRadius: AppRadii.md,
        border: Border.all(color: OnVideoColors.borderSubtle),
      ),
      child: IconTheme(
        data: OnVideoColors.icons.copyWith(size: 20),
        child: session == null
            ? const SizedBox.shrink()
            : StreamBuilder<PlaybackState>(
                stream: session.states,
                initialData: session.state,
                builder: (context, snapshot) {
                  final playback = snapshot.data ?? session.state;
                  final paused = playback.status == PlaybackStatus.paused;
                  final danmaku = controller.danmakuEnabled;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              button(
                                'play',
                                i18n(paused ? 'multiview_play' : 'multiview_pause'),
                                Icon(paused ? AppIcons.cellPlay : AppIcons.cellPause),
                                () => unawaited(controller.togglePlay(index)),
                              ),
                              button(
                                'refresh',
                                i18n('multiview_refresh'),
                                const Icon(AppIcons.cellRefresh),
                                () => unawaited(controller.retry(index, reload: true)),
                              ),
                              button(
                                'danmaku',
                                i18n('danmaku'),
                                DanmakuIcon(
                                  danmaku ? DanmakuIconKind.on : DanmakuIconKind.off,
                                  color: danmaku ? accent : null,
                                ),
                                () => controller.setDanmakuEnabled(enabled: !danmaku),
                              ),
                              button(
                                'danmaku-settings',
                                i18n('danmaku_settings'),
                                const DanmakuIcon(DanmakuIconKind.settings),
                                onDanmakuSettings,
                              ),
                              MultiviewStreamPicker(
                                controller: controller,
                                index: index,
                                cell: cell,
                                keyPrefix: 'multiview-bar',
                                onVideo: true,
                                preferAbove: true,
                                onMenu: onMenu,
                              ),
                              button('volume', i18n('multiview_volume'), const Icon(AppIcons.cellVolume), onVolume),
                            ],
                          ),
                        ),
                      ),
                      // RM-140: In fullscreen, ExitFS lives exclusively in the bare
                      // capsule (no duplicate exit button). In immersive mode, pin
                      // Enter Fullscreen at the end outside horizontal scroll.
                      if (!fullscreen)
                        button(
                          'fullscreen',
                          i18n('multiview_fullscreen'),
                          const Icon(AppIcons.gridFullscreen),
                          onFullscreen,
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
