import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_cards.dart';
import 'package:pure_live/tv/tv_navigation.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_grid.dart';
import 'package:pure_live/tv/widgets/tv_room_card.dart';
import 'package:pure_live/tv/widgets/tv_room_dialog.dart';

/// Rooms in a [TvGrid] (pure_live_TV's room grids):
///
/// - OK opens the room with the grid's rooms as its channel list; back from
///   the room, the focus lands on the room shown last (after switching
///   channels) or on the card that was opened;
/// - a held OK or the menu key opens the card dialog ([showTvRoomDialog],
///   docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件 c9, c10) with [actions];
/// - the platform chip shows in lists that mix platforms ([showPlatform]);
/// - columns follow the text size like pure_live_TV's (four, fewer as the
///   text grows), the gaps are the grid-spacing settings.
class TvRoomGrid extends ConsumerStatefulWidget {
  /// Creates the grid.
  const new({
    required this.rooms,
    this.onEndReached,
    this.onLeaveUp,
    this.onLeaveLeft,
    this.onOpen,
    this.actions,
    this.detail,
    this.captionBuilder,
    this.captionExtentFor,
    this.minCaptionWidth = 0,
    this.minCardWidth,
    this.numbered = false,
    this.showPlatform = false,
    this.showFollowed = true,
    this.syncFollows = false,
    super.key,
  }) : assert(captionBuilder == null || captionExtentFor != null, 'A caption requires its measured extent'),
       assert(minCaptionWidth >= 0, 'Caption width cannot be negative');

  /// The rooms, in order.
  final List<LiveRoom> rooms;

  /// The focus reached the last two rows: load more.
  final VoidCallback? onEndReached;

  /// Up on the first row; when null the focus moves by geometry.
  final VoidCallback? onLeaveUp;

  /// Left on the first column, before the home rail's geometric fallback.
  final VoidCallback? onLeaveLeft;

  /// Opens a room; null opens the TV room ([openTvRoom]) with [rooms] as its
  /// list. Completes with the room shown last.
  final Future<LiveRoom?> Function(LiveRoom room, int index)? onOpen;

  /// The page's own actions in the card dialog (history: delete the entry).
  final List<TvRoomAction> Function(LiveRoom room)? actions;

  /// The detail of a card (history: when it was watched).
  final String? Function(LiveRoom room)? detail;

  /// Optional per-room caption below the original card metadata.
  final Widget Function(LiveRoom room)? captionBuilder;

  /// Measures [captionBuilder] at its actual padded content width.
  final double Function(double contentWidth)? captionExtentFor;

  /// Preferred unwrapped caption width; only caption grids may reduce columns.
  final double minCaptionWidth;

  /// Minimum card width in 960×540 TV canvas dp (e.g. [TvGridMetrics.minCardWidth]
  /// for IPTV so channel names stay readable beside the playlist sidebar).
  final double? minCardWidth;

  /// Numbers the cards (IPTV channel lists).
  final bool numbered;

  /// Shows each card's platform (lists that mix platforms, U.15a c7).
  final bool showPlatform;

  /// Marks followed rooms with a heart (not on the follows page itself).
  final bool showFollowed;

  /// Syncs newly-live followed rooms into the TV player's side list (#285).
  final bool syncFollows;

  @override
  ConsumerState<TvRoomGrid> createState() => TvRoomGridState();
}

/// The room grid's state: [enter] and [focusIndex] put the focus on a card.
class TvRoomGridState extends ConsumerState<TvRoomGrid> {
  final GlobalKey<TvGridState> _grid = GlobalKey();

  /// Focuses the card focused last, else the first; false when empty.
  bool enter() => _grid.currentState?.enter() ?? false;

  /// Focuses card [index].
  bool focusIndex(int index) => _grid.currentState?.focusIndex(index) ?? false;

  Future<void> _open(LiveRoom room, int index) async {
    final open = widget.onOpen;
    final shown = open != null
        ? await open(room, index)
        : await openTvRoom(room, playlist: widget.rooms, syncFollows: widget.syncFollows);
    if (!mounted) return;
    final back = shown == null ? index : widget.rooms.indexWhere(shown.hasSameIdentity);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focusIndex(back < 0 ? index : back);
    });
  }

  void _menu(LiveRoom room) {
    unawaited(
      showTvRoomDialog(
        context,
        store: ref.read(storeProvider),
        room: room,
        sourceRooms: widget.rooms,
        actions: widget.actions?.call(room) ?? const [],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final policy = watchAudiencePolicy(ref);
    final followed = ref.watch(followKeysProvider).value ?? const <String>{};
    final maxColumns = tvRoomColumns(watchSetting(ref, Settings.textScaleFactor));
    final extraCross = watchSetting(ref, Settings.crossAxisSpacing);
    final extraMain = watchSetting(ref, Settings.mainAxisSpacing);
    final crossSpacing = scale.px(TvGridMetrics.gap) + scale(extraCross);
    final mainSpacing = scale.px(TvGridMetrics.gap) + scale(extraMain);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Keep the original card when no caption is requested. Local history
        // reserves independently measured room timestamps instead of title space.
        var columns = maxColumns;
        final minCanvas = widget.minCardWidth;
        if (minCanvas != null && minCanvas > 0) {
          final floorWidth = scale.px(minCanvas);
          columns = ((constraints.maxWidth - scale.px(24) + crossSpacing) / (floorWidth + crossSpacing)).floor().clamp(
            1,
            columns,
          );
        }
        if (widget.captionBuilder != null && widget.minCaptionWidth > 0) {
          final minimumWidth = widget.minCaptionWidth + scale.px(24);
          columns = ((constraints.maxWidth - scale.px(24) + crossSpacing) / (minimumWidth + crossSpacing))
              .floor()
              .clamp(1, columns);
        }
        final width = (constraints.maxWidth - scale.px(24) - crossSpacing * (columns - 1)) / columns;
        final captionExtent = widget.captionBuilder == null
            ? 0.0
            : widget.captionExtentFor!(math.max(1, width - scale.px(24)));
        return TvGrid(
          key: _grid,
          itemCount: widget.rooms.length,
          columns: columns,
          aspectRatio: width > 0 ? width / TvRoomCard.heightFor(width, scale, captionExtent: captionExtent) : 1.2,
          crossSpacing: crossSpacing,
          mainSpacing: mainSpacing,
          onEndReached: widget.onEndReached,
          onLeaveUp: widget.onLeaveUp,
          onLeaveLeft: widget.onLeaveLeft,
          itemBuilder: (context, index, node, onKey) {
            final room = widget.rooms[index];
            return TvRoomCard(
              key: ValueKey('tv-room-${room.identityKey}'),
              data: policy.cardOf(room),
              focusNode: node,
              onKey: onKey,
              followed: widget.showFollowed && followed.contains(room.identityKey),
              showPlatform: widget.showPlatform,
              channelNumber: widget.numbered ? index + 1 : null,
              detail: widget.detail?.call(room),
              caption: widget.captionBuilder?.call(room),
              captionExtent: captionExtent,
              onTap: () => unawaited(_open(room, index)),
              onLongPress: () => _menu(room),
            );
          },
        );
      },
    );
  }
}
