import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/archive/archive_rate_dialog.dart';
import 'package:pure_live/shared/rooms/archive/archive_time.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/room/tv_archive_coordinator.dart';
import 'package:pure_live/tv/room/tv_archive_seek_overlay.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';

/// Translucent 10-foot TV archive transport controls over the video bottom.
class TvArchiveControls extends StatefulWidget {
  /// Creates the TV archive transport bar for [controller].
  const new({
    required this.controller,
    required this.coordinator,
    required this.danmakuOn,
    required this.onCancelAutoHide,
    required this.onQuality,
    required this.onEpisodes,
    required this.onDanmaku,
    this.onSettings,
    this.onInteract,
    super.key,
  });

  /// Active room controller in archive mode.
  final LiveRoomController controller;

  /// Coordinator owning scrub preview state and primary focus node.
  final TvArchiveCoordinator coordinator;

  /// Whether flying danmaku are visible.
  final bool danmakuOn;

  /// Keeps the transport visible while a dialog owns focus.
  final VoidCallback onCancelAutoHide;

  /// Opens the TV quality choice dialog.
  final VoidCallback onQuality;

  /// Opens the TV episodes/parts side drawer.
  final VoidCallback onEpisodes;

  /// Toggles danmaku visibility.
  final VoidCallback onDanmaku;

  /// Opens the TV room settings drawer.
  final VoidCallback? onSettings;

  /// Resets the controls idle timeout on user interaction.
  final VoidCallback? onInteract;

  @override
  State<TvArchiveControls> createState() => _TvArchiveControlsState();
}

class _TvArchiveControlsState extends State<TvArchiveControls> {
  final FocusNode _progressFocus = FocusNode(debugLabel: 'tv replay progress');
  final FocusNode _buttonsFocus = FocusNode(debugLabel: 'tv replay buttons');

  @override
  void dispose() {
    _progressFocus.dispose();
    _buttonsFocus.dispose();
    super.dispose();
  }

  Future<void> _pickRate() async {
    final controller = widget.controller;
    final archive = controller.archive;
    if (controller.archiveChanging || archive == null || archive.busy) return;
    widget.coordinator.cancelScrub();
    widget.onCancelAutoHide();
    final id = archive.video?.id;
    bool current() =>
        mounted &&
        identical(controller, widget.controller) &&
        !controller.isDisposed &&
        !controller.archiveChanging &&
        identical(archive, controller.archive) &&
        id == archive.video?.id;
    final rate = archive.rate;
    final rates = archiveRates.contains(rate) ? archiveRates : ([...archiveRates, rate]..sort());
    final picked = await showTvChoice<double>(
      context,
      title: i18n('archive_rate_title'),
      subtitle: i18n('archive_rate_current', args: {'rate': archiveRateLabel(rate)}),
      current: rate,
      options: [for (final item in rates) TvChoice(value: item, label: archiveRateLabel(item))],
    );
    if (!current()) return;
    if (picked != null && picked != archive.rate) {
      final ok = await archive.setRate(picked);
      if (!ok && current()) AppNavigator.toast(i18n('archive_rate_unavailable'));
    }
    if (current()) widget.onInteract?.call();
  }

  void _focusButtons() {
    final play = widget.coordinator.playFocus;
    final target = play.context;
    if (target != null && target.mounted && play.canRequestFocus) {
      play.requestFocus();
      Scrollable.ensureVisible(target);
      return;
    }
    tvFocusFirst(_buttonsFocus);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.controller, widget.coordinator]),
    builder: (context, _) => StreamBuilder<PlaybackState>(
      stream: widget.controller.session.states,
      initialData: widget.controller.session.state,
      builder: (context, snapshot) => _contents(context, snapshot.data ?? widget.controller.session.state),
    ),
  );

  Widget _contents(BuildContext context, PlaybackState playback) {
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    final controller = widget.controller;
    final archive = controller.archive;
    final selection = controller.archiveSelection;
    final room = controller.room;
    final preview = widget.coordinator.preview;
    final duration = archive?.duration ?? playback.duration;
    final position = preview?.target ?? controller.archivePosition;
    final busy = controller.archiveChanging || archive == null || archive.busy;
    final seekable = archive?.error == null && !busy && duration > Duration.zero;
    void toggle() => unawaited(widget.coordinator.togglePlayback());
    void step(int seconds) => unawaited(widget.coordinator.stepBy(Duration(seconds: seconds)));
    final playing = playback.status == PlaybackStatus.playing;
    final qualities = controller.qualities;
    final quality = qualities.isEmpty ? null : qualities[controller.qualityIndex.clamp(0, qualities.length - 1)];
    final rate = archive?.rate ?? 1.0;
    final date = selection?.recording.date;
    final subtitleParts = [
      room.displayNick(platformName(room.platform)),
      platformName(room.platform),
      if (date != null) '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      if (duration > Duration.zero) vodTime(duration),
    ];
    final title = controller.archiveTitle.trim();
    return Container(
      key: const ValueKey('tv-replay-controls'),
      padding: EdgeInsets.fromLTRB(
        scale.px(TvOverscan.horizontal),
        scale.px(36),
        scale.px(TvOverscan.horizontal),
        scale.px(TvOverscan.vertical),
      ),
      decoration: BoxDecoration(gradient: OnVideoColors.shade(edge: VerticalDirection.down)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              CommonAvatar(avatarUrl: room.avatar, fallbackName: room.nick, radius: scale.px(20)),
              SizedBox(width: scale.px(12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: scale.px(8), vertical: scale.px(2)),
                          decoration: BoxDecoration(
                            color: palette.selected,
                            borderRadius: BorderRadius.circular(scale.px(6)),
                          ),
                          child: Text(
                            i18n('archive_tab_label'),
                            style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: palette.onSelected),
                          ),
                        ),
                        SizedBox(width: scale.px(8)),
                        Expanded(
                          child: Text(
                            title.isEmpty ? i18n('replay_title') : title,
                            key: const ValueKey('tv-replay-title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: scale.font(
                              TvTextSize.heading,
                              weight: FontWeight.w600,
                              color: OnVideoColors.foreground,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      subtitleParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: OnVideoColors.secondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: scale.px(12)),
          TvArchiveProgressBar(
            focusNode: _progressFocus,
            position: position,
            duration: duration,
            enabled: seekable,
            onSeekStep: (direction, {required repeat}) {
              if (!repeat || widget.coordinator.holding) widget.coordinator.stepScrub(direction);
            },
            onSeekCommit: () => unawaited(widget.coordinator.commitScrub()),
            onConfirm: toggle,
            onDown: () {
              widget.coordinator.cancelScrub();
              widget.onInteract?.call();
              _focusButtons();
            },
          ),
          SizedBox(height: scale.px(12)),
          Focus(
            focusNode: _buttonsFocus,
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (event is KeyUpEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                  seekable &&
                  _progressFocus.context != null &&
                  _progressFocus.canRequestFocus) {
                widget.onInteract?.call();
                _progressFocus.requestFocus();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: FocusTraversalGroup(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(vertical: scale.px(TvOverscan.focusOutset)),
                clipBehavior: Clip.none,
                child: Row(
                  children: [
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-replay-play'),
                        focusNode: widget.coordinator.playFocus,
                        icon: playing ? AppIcons.pause : AppIcons.play,
                        label: i18n(playing ? 'tv_video_pause' : 'tv_video_play'),
                        onTap: toggle,
                      ),
                    ),
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-replay-rewind'),
                        small: true,
                        icon: AppIcons.vodRewind,
                        label: i18n('archive_rewind'),
                        onTap: seekable ? () => step(-10) : null,
                      ),
                    ),
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-replay-forward'),
                        small: true,
                        icon: AppIcons.vodForward,
                        label: i18n('archive_forward'),
                        onTap: seekable ? () => step(10) : null,
                      ),
                    ),
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-replay-rate'),
                        small: true,
                        label: '${i18n('archive_rate_short')} ${archiveRateLabel(rate)}',
                        onTap: busy ? null : () => unawaited(_pickRate()),
                      ),
                    ),
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-replay-quality'),
                        small: true,
                        icon: TvIcons.quality,
                        label: quality == null ? i18n('tv_quality') : '${i18n('tv_quality')} ${quality.quality}',
                        onTap: qualities.isNotEmpty ? widget.onQuality : null,
                      ),
                    ),
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-replay-episodes'),
                        small: true,
                        icon: TvIcons.roomList,
                        label: i18n('archive_scenes'),
                        onTap: widget.onEpisodes,
                      ),
                    ),
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-replay-danmaku'),
                        small: true,
                        icon: widget.danmakuOn ? TvIcons.danmakuOn : TvIcons.danmakuOff,
                        label: i18n(widget.danmakuOn ? 'tv_danmaku_on' : 'tv_danmaku_off'),
                        selected: widget.danmakuOn,
                        onTap: widget.onDanmaku,
                      ),
                    ),
                    if (controller.canReturnToLive)
                      _gap(
                        scale,
                        TvButton(
                          key: const ValueKey('tv-replay-return-live'),
                          small: true,
                          icon: TvIcons.modeLive,
                          kind: TvButtonKind.primary,
                          label: i18n('archive_return_live'),
                          onTap: busy ? null : () => unawaited(widget.coordinator.leaveArchive()),
                        ),
                      ),
                    if (widget.onSettings != null)
                      TvButton(
                        key: const ValueKey('tv-replay-more'),
                        small: true,
                        icon: TvIcons.menuSettings,
                        label: i18n('tv_room_more_settings'),
                        onTap: widget.onSettings,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gap(TvScale scale, Widget child) => Padding(
    padding: EdgeInsets.only(right: scale.px(8)),
    child: child,
  );
}
