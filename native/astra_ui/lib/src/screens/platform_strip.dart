import 'dart:math' as math;

import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:material_ui/material_ui.dart';

import '../design64/interaction_64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';

/// A page contains only whole platform buttons. The picker remains outside the
/// scrollable so it is reachable even if only a single label fits.
class AstraPlatformStrip extends StatefulWidget {
  const AstraPlatformStrip({
    super.key,
    required this.items,
    required this.current,
    required this.select,
    required this.picker,
    this.badge,
    this.autofocus = false,
  });

  final List<({String id, String title})> items;
  final String current;
  final ValueChanged<String> select;
  final Widget Function(ValueChanged<String> choose) picker;
  final Widget Function(int index)? badge;
  final bool autofocus;

  @override
  State<AstraPlatformStrip> createState() => _AstraPlatformStripState();
}

class _AstraPlatformStripState extends State<AstraPlatformStrip> {
  final _scroll = ScrollController(keepScrollOffset: false);
  final _pages = <String, int>{};
  (String, int, double, int)? _layout;
  int _request = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jump(int page) {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final position = _scroll.position;
    final target = (page * position.viewportDimension).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() > .01) _scroll.jumpTo(target);
  }

  void _reveal(String id) {
    final request = ++_request;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && request == _request) _jump(_pages[id] ?? 0);
    });
  }

  void _select(String id) {
    // Picking the already active platform may not rebuild the host.
    if (mounted) _jump(_pages[id] ?? 0);
    widget.select(id);
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            if (width < 1 || widget.items.isEmpty)
              return const SizedBox.shrink();
            final theme = Theme.of(context);
            final tokens = PureLiveTokens64.of(context);
            final style = theme.textTheme.labelLarge!.copyWith(fontSize: 13);
            final scaler = MediaQuery.textScalerOf(context);
            final direction = Directionality.of(context);
            final showBadge = widget.badge != null && width >= 64;
            final pages = <List<({int index, double width})>>[[]];
            final totals = <double>[0];
            _pages.clear();
            for (final (i, item) in widget.items.indexed) {
              // Reserve bold width for every item so switching does not change page breaks.
              final measure = TextPainter(
                text: TextSpan(
                  text: item.title,
                  style: style.copyWith(fontWeight: FontWeight.w700),
                ),
                textDirection: direction,
                textScaler: scaler,
                locale: Localizations.maybeLocaleOf(context),
                maxLines: 1,
              )..layout();
              final required =
                  measure.width.ceilToDouble() + (showBadge ? 25 : 0) + 8;
              measure.dispose();
              final extent = math.min(width, math.max(46.0, required));
              if (totals.last + extent > width && pages.last.isNotEmpty) {
                pages.add([]);
                totals.add(0);
              }
              pages.last.add((index: i, width: extent));
              totals.last += extent;
              _pages[item.id] = pages.length - 1;
            }
            final layout = (
              widget.current,
              _pages[widget.current] ?? 0,
              width,
              pages.length,
            );
            if (_layout != layout) {
              _layout = layout;
              _reveal(widget.current);
            }

            Widget button(int index, double extent) {
              final item = widget.items[index];
              final selected = item.id == widget.current;
              return SizedBox(
                width: extent,
                key: ValueKey(item.id),
                child: Semantics(
                  selected: selected,
                  button: true,
                  child: Tooltip(
                    message: item.title,
                    excludeFromSemantics: true,
                    child: InkWell(
                      autofocus: widget.autofocus && selected,
                      onFocusChange: (focused) {
                        if (focused) _reveal(item.id);
                      },
                      onTap: () {
                        Haptics64.tick(context);
                        _select(item.id);
                      },
                      customBorder: SurfaceScale64.squircle(12),
                      child: SizedBox(
                        height: 46,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (selected)
                              Positioned(
                                left: 2,
                                right: 2,
                                top: 6,
                                bottom: 8,
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: tokens.accentSoft.withValues(
                                      alpha: tokens.isDark ? 0.55 : 0.72,
                                    ),
                                    shape: SurfaceScale64.squircle(10),
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (showBadge) ...[
                                    SizedBox.square(
                                      dimension: 20,
                                      child: widget.badge!(index),
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Flexible(
                                    child: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: style.copyWith(
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? tokens.onAccentSoft
                                            : tokens.inkMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (selected)
                              Positioned(
                                left: 10,
                                right: 10,
                                bottom: 2,
                                child: Container(
                                  height: 2.8,
                                  decoration: BoxDecoration(
                                    color: tokens.accent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            return SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              physics: const PageScrollPhysics(),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent || pages.length < 2) return;
                  final dx = direction == TextDirection.rtl
                      ? -event.scrollDelta.dx
                      : event.scrollDelta.dx;
                  final delta = dx == 0 ? event.scrollDelta.dy : dx;
                  if (delta == 0) return;
                  GestureBinding.instance.pointerSignalResolver.register(
                    event,
                    (_) {
                      if (!mounted || !_scroll.hasClients) return;
                      _jump(
                        (_scroll.offset / width).round() + delta.sign.toInt(),
                      );
                    },
                  );
                },
                child: Row(
                  children: [
                    for (final (page, entries) in pages.indexed)
                      SizedBox(
                        width: width,
                        child: Row(
                          children: [
                            for (final entry in entries)
                              button(
                                entry.index,
                                entry.width +
                                    math.min(
                                      16.0,
                                      (width - totals[page]) / entries.length,
                                    ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      widget.picker(_select),
    ],
  );
}
