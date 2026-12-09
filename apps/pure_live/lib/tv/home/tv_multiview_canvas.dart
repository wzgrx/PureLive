import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/widgets/cell_danmaku.dart';
import 'package:pure_live/features/multiview/widgets/cell_view.dart';
import 'package:pure_live/features/multiview/widgets/overlay_cell_frame.dart';
import 'package:pure_live/features/multiview/widgets/wall.dart';
import 'package:pure_live/shared/rooms/video_fit.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

/// Native focus over the same keyed wall and clipped per-cell renderers as the
/// phone/desktop. A fullscreen transfer reuses sessions instead of opening them.
class TvMultiviewCanvas extends ConsumerWidget {
  /// Hosts one controller without taking its lifetime.
  const new({
    required this.controller,
    required this.cellKeys,
    required this.focusNodes,
    required this.onOpen,
    this.zoomedId,
    this.full = false,
    super.key,
  });

  /// The pane's sole playback owner.
  final MultiviewController controller;

  /// Surface subtrees keep stable identities through layout changes.
  final Map<int, GlobalKey> cellKeys;

  /// Native remote targets, keyed by stable cell ID.
  final Map<int, FocusNode> focusNodes;

  /// Opens the selected cell's native controls or source picker.
  final void Function(BuildContext, int) onOpen;

  /// A temporary zoom changes presentation without dropping other cells.
  final int? zoomedId;

  /// Removes outer wall padding in fullscreen.
  final bool full;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mirrored = watchSetting(ref, Settings.videoMirror);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final cells = controller.cells;
        final zoom = cells.indexWhere((cell) => cell.id == zoomedId);
        final zoomed = zoom >= 0;
        return MultiviewWall(
          fillAvailable: controller.fillAvailable,
          visibilityToken: (controller.presentationRevision, zoomedId, Object.hashAll(cells.map((cell) => cell.id))),
          overlayProjection: zoomed ? null : controller.overlayProjection,
          layout: zoomed ? MultiviewLayout.single : controller.layout,
          count: zoomed ? 1 : cells.length,
          focused: zoomed ? 0 : controller.focusedIndex,
          gap: 4,
          padding: full ? 0 : 4,
          onOffscreen: (hidden) => controller.setOffscreen({
            for (final (index, cell) in cells.indexed)
              if (zoomed ? index != zoom : hidden.contains(index)) cell.id,
          }),
          cellBuilder: (position, {required large, required nameInset}) {
            final index = zoomed ? zoom : position;
            final cell = cells[index];
            return KeyedSubtree(
              key: cellKeys.putIfAbsent(cell.id, () => GlobalKey(debugLabel: 'tv cell ${cell.id}')),
              child: Builder(
                builder: (context) => TvFocusable(
                  key: ValueKey('tv-multiview-cell-$index'),
                  focusNode: focusNodes.putIfAbsent(cell.id, () => FocusNode(debugLabel: 'tv multiview cell $index')),
                  zoom: false,
                  ring: MultiviewOverlayFrameScope.maybeOf(context) == null,
                  onTap: () => onOpen(context, index),
                  onLongPress: () => onOpen(context, index),
                  onFocusChange: (focused) {
                    if (focused) unawaited(controller.setAudioFocus(index));
                  },
                  builder: (context, focused) => MultiviewCellView(
                    cell: cell,
                    presentationFocused: focused,
                    mirrored: mirrored,
                    position: index + 1,
                    audible: controller.isCellAudible(index),
                    pickTarget: false,
                    onTap: () => onOpen(context, index),
                    onLongPress: () => onOpen(context, index),
                    onRetry: () => unawaited(controller.retry(index, reload: true)),
                    onPlayCarousel: () => unawaited(controller.playCarousel(index)),
                    fit: videoFits[controller.fitIndexFor(index)],
                    danmaku: MultiviewCellDanmaku(controller: controller, index: index),
                    nameInset: nameInset,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
