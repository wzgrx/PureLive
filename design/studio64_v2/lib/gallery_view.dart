import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

import 'atlas.dart';
import 'studio_theme.dart';

/// Reusable horizontal Feature Pack filter bar shared by Sidebar & Gallery.
class StudioPackFilterStrip extends StatelessWidget {
  const StudioPackFilterStrip({
    super.key,
    required this.state,
    this.compact = false,
  });

  final StudioDeskState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final atlas = state.atlas;
    if (atlas.packs.isEmpty) return const SizedBox.shrink();
    final chrome = state.chrome;
    final items = <(String value, String label, String keySuffix)>[
      ('', '全部', 'all'),
      ('__ext__', '6.4+ 新增 (${atlas.extensionBoardCount})', 'ext'),
      for (final p in atlas.packs) (p.id, p.shortLabel, p.id),
    ];
    final chips = [
      for (final item in items)
        _FilterChipPill(
          key: ValueKey('pack-filter-${item.$3}${compact ? "-side" : ""}'),
          chrome: chrome,
          label: item.$2,
          selected: state.packFilter == item.$1 &&
              (item.$1.isNotEmpty || state.groupFilter.isEmpty),
          onTap: () => state.setPackFilter(item.$1),
        ),
    ];
    if (compact) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Wrap(spacing: 4, runSpacing: 4, children: chips),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < chips.length; i++) ...[
            chips[i],
            if (i + 1 < chips.length) const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

/// Virtualized 10,650-board Gallery view (10,139 canonical + 511 6.4+ extensions)
/// with live client/pack/review filtering, rendered `/frames/<key>.png` thumbnails
/// with decode shimmer, and 1-click live editing or 1:1 native zoom inspection.
class StudioGalleryView extends StatefulWidget {
  const StudioGalleryView({
    super.key,
    required this.state,
    required this.onOpenInspect,
  });
  final StudioDeskState state;
  final ValueChanged<SurfaceSpec64?> onOpenInspect;

  @override
  State<StudioGalleryView> createState() => _StudioGalleryViewState();
}

class _StudioGalleryViewState extends State<StudioGalleryView> {
  static final List<String> _allProfiles = <String>['', ...clients64.keys];

  @override
  void initState() {
    super.initState();
    widget.state.refreshFramesStatus();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final chrome = state.chrome;
    final boards = state.filteredGalleryBoards;

    return ColoredBox(
      color: chrome.canvasBg,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: chrome.panel,
              border: Border(bottom: BorderSide(color: chrome.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '全量画布图墙 · ${boards.length} / ${state.atlas.boards.length} 张 (${state.atlas.baseBoardCount} + ${state.atlas.extensionBoardCount})',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: chrome.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: chrome.accentSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        state.framesRenderedCount > 0
                            ? '已生成缩略图 ${state.framesRenderedCount} / ${state.framesTotalCount}'
                            : '点击任意卡片即刻实时渲染交互',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: chrome.accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    for (final rf in const ['', '待审', '需调整', '已审'])
                      _FilterChipPill(
                        chrome: chrome,
                        label: rf.isEmpty ? '全部状态' : rf,
                        selected: state.galleryReviewFilter == rf,
                        onTap: () => state.setGalleryReviewFilter(rf),
                      ),
                    _FilterChipPill(
                      key: const ValueKey('gallery-native-inspect'),
                      chrome: chrome,
                      label: '1:1 原尺寸精看',
                      selected: false,
                      icon: Icons.zoom_in_map_rounded,
                      onTap: () => widget.onOpenInspect(null),
                    ),
                    _FilterChipPill(
                      chrome: chrome,
                      label: '刷新缩略图',
                      selected: false,
                      icon: Icons.refresh_rounded,
                      onTap: state.refreshFramesStatus,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                StudioPackFilterStrip(state: state),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final p in _allProfiles) ...[
                        _FilterChipPill(
                          key: ValueKey('gallery-profile-${p.isEmpty ? "all" : p}'),
                          chrome: chrome,
                          label: p.isEmpty
                              ? '全部 ${clients64.length} 端型'
                              : (clients64[p] ?? p),
                          selected: state.galleryProfile == p,
                          onTap: () => state.setGalleryProfile(p),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: boards.isEmpty
                ? Center(
                    child: Text(
                      '当前筛选条件下无匹配画布',
                      style: TextStyle(fontSize: 13, color: chrome.inkMuted),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(14),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 260,
                          mainAxisExtent: 286,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: boards.length,
                    itemBuilder: (context, index) => _GalleryTile(
                      state: state,
                      board: boards[index],
                      onOpenInspect: () => widget.onOpenInspect(boards[index]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    required this.state,
    required this.board,
    required this.onOpenInspect,
  });

  final StudioDeskState state;
  final SurfaceSpec64 board;
  final VoidCallback onOpenInspect;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final selected = board.key == state.board.key;
    final status = state.reviews[board.key] ?? '待审';
    final statusColor = switch (status) {
      '已审' => chrome.statusWired,
      '需调整' => chrome.statusRefactor,
      _ => chrome.inkSubtle,
    };
    final obs = state.atlas.review.observations[board.key];
    final frameUrl = Uri.base
        .resolve('/frames/${board.key}.png?v=${state.framesCacheBust}')
        .toString();
    final animateShimmer = state.motionProfile != MotionProfile64.ink;

    return Material(
      color: chrome.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(
          color: selected ? chrome.accent : chrome.border,
          width: selected ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => state.select(board, switchToLive: true),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: chrome.panelElevated,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: chrome.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        frameUrl,
                        fit: BoxFit.contain,
                        frameBuilder: (ctx, child, frame, wasSync) {
                          if (wasSync || frame != null) {
                            return AnimatedOpacity(
                              opacity: 1.0,
                              duration: animateShimmer
                                  ? const Duration(milliseconds: 140)
                                  : Duration.zero,
                              child: child,
                            );
                          }
                          return _GalleryShimmer(
                            chrome: chrome,
                            animate: animateShimmer,
                          );
                        },
                        errorBuilder: (_, _, _) => Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                board.width > board.height
                                    ? Icons.tablet_mac_rounded
                                    : Icons.phone_android_rounded,
                                size: 24,
                                color: chrome.accent,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${board.width.toInt()} × ${board.height.toInt()}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: chrome.ink,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                obs ?? '点击进入 Flutter 实时交互',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  height: 1.35,
                                  color: chrome.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (state.atlas.isExtensionKey(board.key))
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: chrome.accent.withValues(alpha: 0.90),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              '6.4+',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Tooltip(
                          message: '1:1 原尺寸精看',
                          child: Material(
                            color: Colors.black.withValues(alpha: 0.56),
                            borderRadius: BorderRadius.circular(6),
                            child: InkWell(
                              onTap: onOpenInspect,
                              borderRadius: BorderRadius.circular(6),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(
                                  Icons.zoom_in_map_rounded,
                                  size: 13,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      board.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: chrome.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${clients64[board.profile] ?? board.profile} · ${board.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: chrome.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryShimmer extends StatefulWidget {
  const _GalleryShimmer({required this.chrome, required this.animate});
  final StudioChromeColors chrome;
  final bool animate;

  @override
  State<_GalleryShimmer> createState() => _GalleryShimmerState();
}

class _GalleryShimmerState extends State<_GalleryShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant _GalleryShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.animate && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.chrome.panelElevated;
    final glint = widget.chrome.isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.65);
    if (!widget.animate) {
      return ColoredBox(color: base);
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final sweep = -1.2 + _ctrl.value * 2.4;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(sweep - 0.5, -0.3),
              end: Alignment(sweep + 0.5, 0.3),
              colors: [base, glint, base],
            ),
          ),
        );
      },
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    super.key,
    required this.chrome,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final StudioChromeColors chrome;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? chrome.accentSoft : chrome.panelElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(
          color: selected ? chrome.accent.withValues(alpha: 0.6) : chrome.border,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 13,
                  color: selected ? chrome.accent : chrome.inkMuted,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? chrome.accent : chrome.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
