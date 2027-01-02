import 'dart:math' as math;

import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/playback_lines.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';
import 'package:pure_live/tv/widgets/tv_room_card.dart';

/// The room's state over the picture: entering, buffering, offline, failed
/// or restricted, with what OK does (pure_live_TV's placeholders).
class TvRoomStatus extends StatelessWidget {
  /// Creates the layer.
  const new({required this.controller, required this.playback, super.key});

  /// The room.
  final LiveRoomController controller;

  /// The session's state.
  final PlaybackState playback;

  @override
  Widget build(BuildContext context) {
    final room = controller.room;
    final restricted = room.isRestricted && room.isLiveNow;
    final (busy, icon, title, subtitle, action) = switch (controller.stage) {
      RoomStage.loading => (true, null, i18n('live_play_entering'), null, null),
      RoomStage.failed => (false, AppIcons.playbackError, failureText(controller.failure), null, i18n('tv_ok_retry')),
      RoomStage.offline => (false, TvIcons.offAir, offlineText(room), null, i18n('tv_ok_refresh')),
      RoomStage.unplayable => (
        false,
        restricted ? AppIcons.restricted : AppIcons.noStream,
        restricted ? restrictionReason(room.effectiveRestriction) : failureText(controller.failure),
        restricted ? failureText(controller.failure) : null,
        i18n('tv_ok_retry'),
      ),
      RoomStage.playing => switch (playback.status) {
        PlaybackStatus.idle || PlaybackStatus.opening || PlaybackStatus.buffering => (true, null, '', null, null),
        PlaybackStatus.error => (
          false,
          AppIcons.playbackError,
          i18n('playback_failure_title'),
          failureText(playback.error),
          i18n('tv_ok_retry'),
        ),
        PlaybackStatus.completed when controller.isArchive => (
          false,
          AppIcons.play,
          i18n('live_play_replay_ended'),
          null,
          i18n('tv_video_play'),
        ),
        _ => (false, null, null, null, null),
      },
    };
    if (!busy && title == null) return const SizedBox.shrink();
    final scale = TvScale.of(context);
    return IgnorePointer(
      child: ColoredBox(
        color: busy ? OnVideoColors.clear : OnVideoColors.dim,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox.square(
                  dimension: scale(56),
                  child: CircularProgressIndicator(color: OnVideoColors.secondary, strokeWidth: scale(5)),
                )
              else if (icon != null)
                Icon(icon, color: OnVideoColors.secondary, size: scale(72)),
              if (title != null && title.isNotEmpty) ...[
                SizedBox(height: scale.px(10)),
                Text(
                  title,
                  key: const ValueKey('tv-room-status'),
                  textAlign: TextAlign.center,
                  style: scale.font(TvTextSize.heading, weight: FontWeight.w600, color: OnVideoColors.foreground),
                ),
              ],
              if (subtitle != null && subtitle.isNotEmpty && subtitle != title) ...[
                SizedBox(height: scale.px(6)),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: scale.font(TvTextSize.small, color: OnVideoColors.secondary),
                ),
              ],
              if (action != null) ...[
                SizedBox(height: scale.px(12)),
                Text(
                  action,
                  style: scale.font(TvTextSize.body, weight: FontWeight.w600, color: OnVideoColors.secondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The new room's place and name, shown for a moment after a switch
/// (pure_live_TV's channel banner).
class TvChannelBanner extends StatelessWidget {
  /// Creates the banner.
  const new({required this.room, required this.index, required this.count, super.key});

  /// The room.
  final LiveRoom room;

  /// Its place in the list.
  final int index;

  /// The length of the list.
  final int count;

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final title = room.title.trim();
    return Container(
      key: const ValueKey('tv-room-banner'),
      margin: EdgeInsets.fromLTRB(
        scale.px(TvOverscan.horizontal),
        scale.px(TvOverscan.vertical),
        scale.px(TvOverscan.horizontal),
        0,
      ),
      padding: EdgeInsets.symmetric(horizontal: scale.px(18), vertical: scale.px(12)),
      decoration: BoxDecoration(color: OnVideoColors.coverDim, borderRadius: BorderRadius.circular(scale.px(14))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${index + 1}',
            style: scale.font(TvTextSize.title, weight: FontWeight.w600, color: OnVideoColors.foreground).tabular,
          ),
          SizedBox(width: scale.px(14)),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: scale.px(420)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  room.displayNick(platformName(room.platform)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scale.font(TvTextSize.row, weight: FontWeight.w600, color: OnVideoColors.foreground),
                ),
                Text(
                  '${platformName(room.platform)} · ${title.isEmpty ? i18n('untitled_room') : title} · ${index + 1}/$count',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scale.font(TvTextSize.small, color: OnVideoColors.secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The streamlined 10-foot control overlay (`TV-041`, `TV-042`, Sheet 12):
/// room title + metadata, 6 primary remote pills (`画质 · 线路 · 弹幕 · 关注 ·
/// 房间列表 · 更多设置`) that fit comfortably inside 5% overscan on 720p/1080p,
/// and a truthful `≥14dp` remote key legend.
class TvRoomControls extends StatelessWidget {
  /// Creates the layer.
  const new({
    required this.controller,
    required this.followed,
    required this.danmakuOn,
    required this.onQuality,
    required this.onLine,
    required this.onDanmaku,
    required this.onFollow,
    required this.onList,
    this.onRefresh,
    this.onSettings,
    this.firstButton,
    this.controlsFocus,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// The node of the first button (the page focuses it when the layer
  /// opens: the room's key node holds the focus, so `autofocus` would not).
  final FocusNode? firstButton;

  /// Focus container wrapping the action row for fallback reading-order entry.
  final FocusNode? controlsFocus;

  /// Whether the room is followed.
  final bool followed;

  /// Whether danmaku are shown.
  final bool danmakuOn;

  /// Picks the quality.
  final VoidCallback onQuality;

  /// Picks the line.
  final VoidCallback onLine;

  /// Shows or hides danmaku.
  final VoidCallback onDanmaku;

  /// Follows or unfollows; null while follow state is loading or busy.
  final VoidCallback? onFollow;

  /// Retries or refreshes the blocked room.
  final VoidCallback? onRefresh;

  /// Opens the room list.
  final VoidCallback onList;

  /// Opens the unified Forced-Dark 380dp settings & tools drawer.
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) =>
      PlaybackLineBuilder(session: controller.session, telemetry: controller.telemetry, builder: _contents);

  Widget _contents(BuildContext context, PlaybackState playback, PlaybackLineChoices lines) {
    final scale = TvScale.of(context);
    final room = controller.room;
    final playing = controller.stage == RoomStage.playing;
    final blocked = switch (controller.stage) {
      RoomStage.loading => false,
      RoomStage.playing => playback.status == PlaybackStatus.error,
      _ => true,
    };
    final region = controlsFocus;
    if (region != null && region.hasFocus) {
      // A refresh or playback transition may remove the focused action.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || region.hasFocus || !(ModalRoute.isCurrentOf(context) ?? true)) return;
        tvFocusFirst(region);
      });
    }
    final qualities = controller.qualities;
    final quality = !playing || qualities.isEmpty
        ? null
        : qualities[controller.qualityIndex.clamp(0, qualities.length - 1)];
    final title = room.title.trim();
    final figures = [
      for (final figure in audienceFigures(room, vipCount: controller.vipCount))
        '${figure.label ?? audienceLabel(figure.type)} ${readableAudience(figure.value)}',
    ];
    return Container(
      key: const ValueKey('tv-room-controls'),
      padding: EdgeInsets.fromLTRB(
        scale.px(TvOverscan.horizontal),
        scale.px(44),
        scale.px(TvOverscan.horizontal),
        scale.px(TvOverscan.vertical),
      ),
      decoration: BoxDecoration(gradient: OnVideoColors.shade(edge: VerticalDirection.down)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
                    Text(
                      title.isEmpty ? i18n('untitled_room') : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scale.font(TvTextSize.heading, weight: FontWeight.w600, color: OnVideoColors.foreground),
                    ),
                    Text(
                      [
                        room.displayNick(platformName(room.platform)),
                        platformName(room.platform),
                        if ((room.area ?? '').trim() case final area when area.isNotEmpty) area,
                        ...figures,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: OnVideoColors.secondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: scale.px(14)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(vertical: scale.px(TvOverscan.focusOutset)),
            clipBehavior: Clip.none,
            child: Focus(
              focusNode: controlsFocus,
              canRequestFocus: false,
              skipTraversal: true,
              child: Row(
                children: [
                  if (blocked && onRefresh != null)
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-room-refresh'),
                        icon: AppIcons.refresh,
                        label: i18n(controller.stage == RoomStage.offline ? 'refresh' : 'retry'),
                        onTap: onRefresh,
                      ),
                    ),
                  _gap(
                    scale,
                    TvButton(
                      key: const ValueKey('tv-room-quality'),
                      focusNode: firstButton,
                      icon: TvIcons.quality,
                      label: quality == null ? i18n('tv_quality') : '${i18n('tv_quality')} ${quality.quality}',
                      onTap: quality == null ? null : onQuality,
                    ),
                  ),
                  if (playing && playback.lineCount > 0)
                    _gap(
                      scale,
                      TvButton(
                        key: const ValueKey('tv-room-line'),
                        icon: AppIcons.switchLine,
                        label: lines.name(playback.lineIndex),
                        onTap: playback.lineCount > 1 ? onLine : null,
                      ),
                    ),
                  _gap(
                    scale,
                    TvButton(
                      key: const ValueKey('tv-room-danmaku'),
                      icon: danmakuOn ? TvIcons.danmakuOn : TvIcons.danmakuOff,
                      label: i18n(danmakuOn ? 'tv_danmaku_on' : 'tv_danmaku_off'),
                      selected: danmakuOn,
                      onTap: onDanmaku,
                    ),
                  ),
                  _gap(
                    scale,
                    TvButton(
                      key: const ValueKey('tv-room-follow'),
                      icon: followed ? AppIcons.followedHeart : AppIcons.followHeart,
                      label: i18n(followed ? 'followed' : 'follow'),
                      selected: followed,
                      onTap: onFollow,
                    ),
                  ),
                  _gap(
                    scale,
                    TvButton(
                      key: const ValueKey('tv-room-list'),
                      icon: TvIcons.roomList,
                      label: i18n('tv_room_list'),
                      onTap: onList,
                    ),
                  ),
                  if (onSettings != null)
                    TvButton(
                      key: const ValueKey('tv-room-more'),
                      icon: TvIcons.menuSettings,
                      label: i18n('tv_room_more_settings'),
                      onTap: onSettings,
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: scale.px(8)),
          Text(i18n('tv_room_keys_hint'), style: scale.font(TvTextSize.small, color: OnVideoColors.secondary)),
        ],
      ),
    );
  }

  Widget _gap(TvScale scale, TvButton child) => Padding(
    key: ObjectKey(child.key),
    padding: EdgeInsets.only(right: scale.px(10)),
    child: child,
  );
}

/// The room list on the right (pure_live_TV's playlist panel): the rooms of
/// the list the room came from, the current one marked and focused; OK
/// switches to a room.
class TvRoomList extends StatefulWidget {
  /// Creates the list.
  const new({required this.rooms, required this.current, required this.onPick, super.key});

  /// Maximum rows mounted per page slice so 10,000+ follow lists stay bounded
  /// in memory and scroll layout cost on low-RAM TV boxes (#332).
  static const int pageSize = 60;

  /// The rooms.
  final List<LiveRoom> rooms;

  /// The room shown.
  final int current;

  /// Switches to a room.
  final ValueChanged<int> onPick;

  @override
  State<TvRoomList> createState() => _TvRoomListState();
}

class _TvRoomListState extends State<TvRoomList> {
  ScrollController? _scroll;
  final FocusNode _current = FocusNode(debugLabel: 'tv room list current');
  late int _page = _pageOf(widget.current, widget.rooms.length);

  static int _totalPages(int count) => count <= 0 ? 1 : (count + TvRoomList.pageSize - 1) ~/ TvRoomList.pageSize;

  static int _pageOf(int index, int count) {
    if (count <= 0) return 0;
    return index.clamp(0, count - 1) ~/ TvRoomList.pageSize;
  }

  @override
  void initState() {
    super.initState();
    // The room's key node holds the focus, so `autofocus` would not move it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _current.context != null) _current.requestFocus();
    });
  }

  @override
  void didUpdateWidget(TvRoomList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pages = _totalPages(widget.rooms.length);
    if (widget.current != oldWidget.current) {
      _page = _pageOf(widget.current, widget.rooms.length);
    } else if (_page >= pages) {
      _page = pages - 1;
    }
  }

  void _setPage(int nextPage) {
    final pages = _totalPages(widget.rooms.length);
    final clamped = nextPage.clamp(0, pages - 1);
    if (clamped == _page) return;
    setState(() => _page = clamped);
    if (_scroll?.hasClients == true) _scroll!.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll?.dispose();
    _current.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final rooms = widget.rooms;
    final current = widget.current;
    final totalPages = _totalPages(rooms.length);
    final page = _page.clamp(0, totalPages - 1);
    final start = page * TvRoomList.pageSize;
    final end = math.min(rooms.length, start + TvRoomList.pageSize);
    final sliceCount = math.max(0, end - start);
    final localCurrent = current >= start && current < end ? current - start : 0;
    final extent = scale.pxText(72);
    // The current room is built (and focused) at once within the active slice.
    final scroll = _scroll ??= ScrollController(initialScrollOffset: (localCurrent - 2).clamp(0, sliceCount) * extent);
    final width = math.min(scale.px(380), MediaQuery.sizeOf(context).width * 0.44);
    return TvOverlayFocusScope(
      debugLabel: 'tv room list scope',
      child: Container(
        key: const ValueKey('tv-room-panel'),
        width: width,
        color: palette.drawerSurface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(scale.px(20), scale.px(TvOverscan.vertical), scale.px(20), scale.px(12)),
              child: Text(
                '${i18n('tv_room_list')} (${rooms.length})',
                style: scale.font(TvTextSize.title, weight: FontWeight.w600, color: palette.text),
              ),
            ),
            if (totalPages > 1)
              Padding(
                padding: EdgeInsets.fromLTRB(scale.px(14), 0, scale.px(14), scale.px(8)),
                child: Row(
                  children: [
                    TvButton(
                      key: const ValueKey('tv-room-list-prev-page'),
                      small: true,
                      label: i18n('prev_page'),
                      onTap: page > 0 ? () => _setPage(page - 1) : null,
                    ),
                    Expanded(
                      child: Text(
                        '${page + 1} / $totalPages',
                        key: const ValueKey('tv-room-list-page-indicator'),
                        textAlign: TextAlign.center,
                        style: scale
                            .font(TvTextSize.small, weight: FontWeight.w600, color: palette.textSecondary)
                            .tabular,
                      ),
                    ),
                    TvButton(
                      key: const ValueKey('tv-room-list-next-page'),
                      small: true,
                      label: i18n('next_page'),
                      onTap: page + 1 < totalPages ? () => _setPage(page + 1) : null,
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                padding: EdgeInsets.fromLTRB(
                  scale.px(14),
                  scale.px(TvOverscan.focusOutset),
                  scale.px(14),
                  scale.px(TvOverscan.vertical),
                ),
                itemExtent: extent,
                scrollCacheExtent: ScrollCacheExtent.pixels(extent * 2),
                addAutomaticKeepAlives: false,
                itemCount: sliceCount,
                itemBuilder: (context, localIndex) {
                  final index = start + localIndex;
                  final room = rooms[index];
                  final title = room.title.trim();
                  return Padding(
                    padding: EdgeInsets.only(bottom: scale.px(6)),
                    child: TvFocusable(
                      key: ValueKey('tv-room-list-$index'),
                      focusNode: index == current ? _current : null,
                      zoom: false,
                      onTap: () => widget.onPick(index),
                      builder: (context, focused) {
                        final color = index == current ? palette.onSelected : palette.text;
                        return Container(
                          padding: EdgeInsets.symmetric(horizontal: scale.px(12), vertical: scale.px(6)),
                          decoration: BoxDecoration(
                            color: index == current ? palette.selected : (focused ? palette.highest : null),
                            borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: scale.px(30),
                                child: Text(
                                  '${index + 1}',
                                  style: scale
                                      .font(
                                        TvTextSize.body,
                                        weight: FontWeight.w600,
                                        color: color.withValues(alpha: 0.72),
                                      )
                                      .tabular,
                                ),
                              ),
                              PlatformLogo(room.platform, size: scale.px(20)),
                              SizedBox(width: scale.px(10)),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TvMarquee(
                                      text: title.isEmpty ? room.displayNick(platformName(room.platform)) : title,
                                      running: focused,
                                      style: scale.font(
                                        TvTextSize.body,
                                        weight: FontWeight.w600,
                                        color: color,
                                        height: 1.25,
                                      ),
                                    ),
                                    Text(
                                      room.displayNick(platformName(room.platform)),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: scale.font(
                                        TvTextSize.small,
                                        weight: FontWeight.w700,
                                        color: color.withValues(alpha: 0.8),
                                        height: 1.25,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (index == current) Icon(AppIcons.play, color: palette.onSelected, size: scale.px(20)),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
