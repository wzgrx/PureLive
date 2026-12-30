import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/shared/translate/translated_danmaku_relay.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Compact, high-contrast live caption pill shown inside mini windows
/// (in-app floating, Android overlay, Android System PiP, and desktop mini).
///
/// Strictly non-interactive (`IgnorePointer`), isolated in its own
/// `RepaintBoundary`, and bound to [controller] via identity check so cross-room
/// captions can never bleed into an unattached mini window.
class MiniCaptionOverlay extends ConsumerWidget {
  /// Creates a mini-window caption overlay bound to [controller].
  const new({required this.controller, this.bottomInset = 6, this.suppressed = false, super.key});

  /// The room displayed inside the mini window.
  final LiveRoomController controller;

  /// Dynamic clearance above bottom controls or desktop volume bar.
  final double bottomInset;

  /// Suppresses captions during loading, reconnecting, failure, or tight center overlap.
  final bool suppressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabledSetting = watchSetting(ref, Settings.enablePipCaptions);
    if (!enabledSetting || suppressed) return const SizedBox.shrink();
    final host = ref.watch(translationHostProvider);
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final prefs = host.preferences;
        if (!prefs.enabled || !identical(host.attachedRoom, controller)) {
          return const SizedBox.shrink();
        }
        final caption = host.activeCaption;
        if (caption == null) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            if (width <= 0 || height <= 0) return const SizedBox.shrink();
            final lines = formatMiniCaptionLines(caption, prefs, windowWidth: width);
            if (lines == null) return const SizedBox.shrink();

            final narrow = width < 240;
            final wide = width >= 360;
            final primarySize = narrow ? 10.5 : (wide ? 13.0 : 11.5);
            final secondarySize = wide ? 11.0 : 10.0;
            final horizontalPad = narrow ? 6.0 : (wide ? 10.0 : 8.0);
            final verticalPad = height < 110 ? 2.0 : (narrow ? 3.0 : (wide ? 5.0 : 4.0));
            final maxBottom = (height - 28).clamp(4.0, double.infinity);
            final effectiveBottom = bottomInset.clamp(4.0, maxBottom);
            final fontFamily = CaptionAppearanceConfig.fromPreferences(
              prefs,
              hasCustomFont: host.customFontPath.isNotEmpty,
            ).fontFamily;
            final baseStyle = TextStyle(
              fontFamily: fontFamily,
              color: OnVideoColors.foreground,
              height: 1.22,
              shadows: OnVideoColors.shadows,
            );

            return IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedPadding(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  padding: EdgeInsets.fromLTRB(8, 0, 8, effectiveBottom),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: (width - 16).clamp(0.0, double.infinity)),
                      child: DecoratedBox(
                        key: const ValueKey('mini-caption-overlay'),
                        decoration: BoxDecoration(
                          color: OnVideoColors.ground.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: OnVideoColors.borderSubtle, width: 0.5),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: verticalPad),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                lines.primary,
                                key: const ValueKey('mini-caption-primary'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: baseStyle.copyWith(fontSize: primarySize, fontWeight: FontWeight.w600),
                              ),
                              if (lines.secondary case final secondary?)
                                Padding(
                                  padding: const EdgeInsets.only(top: 1),
                                  child: Text(
                                    secondary,
                                    key: const ValueKey('mini-caption-secondary'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: baseStyle.copyWith(
                                      fontSize: secondarySize,
                                      fontWeight: FontWeight.w400,
                                      color: OnVideoColors.foreground.withValues(alpha: 0.82),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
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
