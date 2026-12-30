import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens/surface_scale.dart';

/// Positions in the active navigator, including scaled Flutter Studio canvases.
enum PanelMode64 { navigation, tools, conversation, choice, input, confirm }

class PanelGeometry64 {
  static bool side(Size s) => s.width >= 600 || s.width > s.height;

  static double chatWidth(Size s) => s.height < 500
      ? math.min(280, s.width * .40)
      : (s.width * .30).clamp(296.0, 402.0);

  static Rect bounds(
    Size s,
    PanelMode64 mode, {
    Offset? origin,
    bool left = false,
    bool tv = false,
    double? preferredWidth,
    double? preferredHeight,
    double? videoEnd,
  }) {
    final w = s.width, h = s.height;
    final wide = side(s);
    final edge = math.min(12.0, math.min(w, h) * .028);
    if (mode == PanelMode64.confirm) {
      final width = math.min(
        w - edge * 2,
        preferredWidth ?? (tv ? 510.0 : 390.0),
      );
      final height = math.min(
        h - edge * 2,
        preferredHeight ?? (tv ? 332.0 : 264.0),
      );
      return Rect.fromLTWH((w - width) / 2, (h - height) / 2, width, height);
    }
    if (mode == PanelMode64.choice && !tv && h > 185) {
      final anchor = Offset(
        (origin?.dx ?? w * .62).clamp(0.0, w),
        (origin?.dy ?? 56).clamp(0.0, h),
      );
      final width = math.min(w - edge * 2, preferredWidth ?? 244);
      final height = math.min(h - 2 * edge, preferredHeight ?? 340.0);
      const gap =
          30.0; // Keep the triggering control reachable if space permits.
      final maxX = math.max(edge, w - edge - width);
      final maxY = math.max(edge, h - edge - height);
      final x = (anchor.dx - width / 2).clamp(edge, maxX);
      final top = anchor.dy - gap - height;
      final bottom = anchor.dy + gap;
      if (bottom <= maxY) return Rect.fromLTWH(x, bottom, width, height);
      if (top >= edge) return Rect.fromLTWH(x, top, width, height);

      // A short landscape viewport may have room for all rows beside the
      // button, but only half above or below it. Never cut a row in half
      // simply because the trigger is near the middle of the window.
      final before = anchor.dx - gap - width, after = anchor.dx + gap;
      final y = (anchor.dy - height / 2).clamp(edge, maxY);
      if (before >= edge && (after > maxX || anchor.dx >= w / 2)) {
        return Rect.fromLTWH(before, y, width, height);
      }
      if (after <= maxX) return Rect.fromLTWH(after, y, width, height);
      // On a narrow display only the viewport limits the menu. The caller's
      // scrollable content stays inside the pinned title and safe area.
      return Rect.fromLTWH(x, anchor.dy < h / 2 ? maxY : edge, width, height);
    }
    if (mode == PanelMode64.input && !tv && !wide) {
      final size = math.min(h, preferredHeight ?? 220);
      return Rect.fromLTWH(0, h - size, w, size);
    }
    if (!wide &&
        !tv &&
        (mode == PanelMode64.conversation || mode == PanelMode64.choice)) {
      final gap = mode == PanelMode64.conversation
          ? videoEnd ?? (w * 9 / 16 + 60)
          : h - (preferredHeight ?? h * .55);
      final minTop = mode == PanelMode64.conversation ? 60.0 : 0.0;
      final minHeight =
          mode == PanelMode64.conversation && videoEnd != null ? 144.0 : 228.0;
      final top = gap
          .clamp(minTop, math.max(minTop, h - minHeight))
          .toDouble();
      return Rect.fromLTWH(0, top, w, h - top);
    }
    final isNav = mode == PanelMode64.navigation;
    if (isNav && !tv) {
      final width = math.min(preferredWidth ?? 266.0, w - 2 * edge);
      final height = math.min(h - edge * 2, preferredHeight ?? h);
      return Rect.fromLTWH(left ? edge : w - width - edge, edge, width, height);
    }
    final cap = tv
        ? math.min(w * .56, math.max(450.0, w * .32))
        : wide
        ? math.min(w * .55, preferredWidth ?? (isNav ? 310.0 : 360.0))
        : math.min(w - 34, preferredWidth ?? 330.0);
    final margin = math.min(edge * (tv ? 1.75 : 1), math.min(w, h) * .045);
    final width = math.min(
      w - 2 * margin,
      cap.clamp(math.min(244.0, w), w).toDouble(),
    );
    // Short remote choices sit at the content edge. A long list still scrolls
    // within the same safe height used by the TV drawer.
    final size =
        tv &&
            (mode == PanelMode64.choice || mode == PanelMode64.input) &&
            preferredHeight != null
        ? math.min(h - 2 * margin, math.max(212.0, preferredHeight))
        : h - 2 * margin;
    return Rect.fromLTWH(
      left ? margin : w - width - margin,
      (h - size) * .5,
      width,
      size,
    );
  }
}

class PanelHost64 {
  static Future<T?> open<T>(
    BuildContext context, {
    required PanelMode64 mode,
    required WidgetBuilder builder,
    required String label,
    bool left = false,
    bool tv = false,
    Offset? origin,
    double? width,
    double? height,
    double? videoEnd,
    bool? reduce,
    VoidCallback? onDismiss,
  }) async {
    final previous = FocusManager.instance.primaryFocus;
    final quiet = reduce ?? MediaQuery.disableAnimationsOf(context);
    final time = Duration(
      milliseconds: quiet
          ? 0
          : mode == PanelMode64.choice
          ? 145
          : 215,
    );
    final localTheme = Theme.of(context);
    final result = await showGeneralDialog<T>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: label,
      barrierColor: mode == PanelMode64.choice
          ? const Color(0x14050810)
          : mode == PanelMode64.conversation
          ? const Color(0x14050810)
          : const Color(0x59050810),
      transitionDuration: time,
      transitionBuilder: (_, a, b, page) => page,
      pageBuilder: (ctx, motion, _) => Theme(
        data: localTheme,
        child: SafeArea(
          child: Padding(
            padding: MediaQuery.viewInsetsOf(ctx),
            child: LayoutBuilder(
              builder: (c, box) {
                final size = box.biggest;
                if (size.isEmpty) return const SizedBox.shrink();
                final r = PanelGeometry64.bounds(
                  size,
                  mode,
                  left: left,
                  tv: tv,
                  origin: origin,
                  preferredWidth: width,
                  preferredHeight: height,
                  videoEnd: videoEnd,
                );
                final pop =
                    mode == PanelMode64.confirm ||
                    mode == PanelMode64.choice &&
                        !tv &&
                        r.width < size.width &&
                        r.height < size.height;
                final side = r.width < size.width && !pop;
                return Stack(
                  children: [
                    Positioned.fromRect(
                      rect: r,
                      child: AnimatedBuilder(
                        animation: motion,
                        child: SurfacePanel64(
                          bounds: r,
                          available: size,
                          tv: tv,
                          compact:
                              pop && mode == PanelMode64.choice ||
                              mode == PanelMode64.navigation,
                          grouped:
                              mode == PanelMode64.tools ||
                              mode == PanelMode64.conversation,
                          child: Builder(builder: builder),
                        ),
                        builder: (_, child) {
                          final t = Curves.easeOutCubic.transform(motion.value);
                          return pop
                              ? Opacity(
                                  opacity: t,
                                  child: Transform.scale(
                                    scale: .946 + .054 * t,
                                    alignment: mode == PanelMode64.confirm
                                        ? Alignment.center
                                        : r.top > (origin?.dy ?? 0)
                                        ? Alignment.topCenter
                                        : Alignment.bottomCenter,
                                    child: child,
                                  ),
                                )
                              : FractionalTranslation(
                                  translation: side
                                      ? Offset((left ? -1 : 1) * (1 - t), 0)
                                      : Offset(0, 1 - t),
                                  child: child,
                                );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    onDismiss?.call();
    if (context.mounted &&
        previous?.context?.mounted == true &&
        previous!.canRequestFocus)
      previous.requestFocus();
    return result;
  }
}

/// TV and keyboard users can always close one level and return to the trigger.
class PanelTitle64 extends StatelessWidget {
  const PanelTitle64(
    this.title, {
    super.key,
    this.close,
    this.back,
    this.action,
    this.closable = true,
  });
  final String title;
  final VoidCallback? close, back;
  final Widget? action;
  final bool closable;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(back == null ? 18 : 4, 8, 6, 6),
    child: Row(
      children: [
        if (back != null)
          IconButton(
            onPressed: back,
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium
                  ?.merge(SurfaceScale64.title),
            ),
          ),
        ),
        if (action != null) action!,
        if (closable)
          IconButton(
            onPressed: close ?? () => Navigator.maybePop(context),
            tooltip: '关闭',
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
      ],
    ),
  );
}
