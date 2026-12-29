import 'dart:async';

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/i18n/i18n.dart';

/// The layouts (3.x's segmented button, docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 c10): the
/// words alone on phones, with 3.x's icons on wide screens ([icons]).
class LayoutSegments extends StatefulWidget {
  /// Creates the segments.
  const new({required this.controller, required this.onChanged, this.icons = false, this.dense = false, super.key});

  /// The page's controller.
  final MultiviewController controller;

  /// Called with the chosen layout.
  final ValueChanged<MultiviewLayout> onChanged;

  /// Show 3.x's icons before the words.
  final bool icons;

  /// Narrower segments (48 instead of 56 each): on a phone whose row is
  /// shorter than [width] the words keep about their size instead of
  /// shrinking below 12.
  final bool dense;

  /// The width of the original four segments without [icons] and not [dense]: each
  /// is a text button's 64 less the density's 8. The added vertical option
  /// scrolls into view on narrow screens without shrinking the original four.
  static const double width = 4 * (64.0 - 8);

  static const List<(MultiviewLayout, IconData, String)> _layouts = [
    (MultiviewLayout.single, AppIcons.layoutSingle, '1×1'),
    (MultiviewLayout.dual, AppIcons.layoutDual, '1×2'),
    (MultiviewLayout.stacked, AppIcons.layoutVertical, '2×1'),
    (MultiviewLayout.quad, AppIcons.layoutQuad, '2×2'),
    (MultiviewLayout.focus, AppIcons.layoutFocus, '1+3'),
    (MultiviewLayout.vertical, AppIcons.switchRoomList, '1×4'),
  ];

  @override
  State<LayoutSegments> createState() => _LayoutSegmentsState();
}

class _LayoutSegmentsState extends State<LayoutSegments> {
  MultiviewLayout? _revealed;
  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final text = textTheme.bodyMedium?.copyWith(fontSize: textTheme.bodyLarge?.fontSize).emphasis.tabular;
    return ListenableSelector<(MultiviewLayout, bool)>(
      listenable: widget.controller,
      selector: () => (widget.controller.layout, widget.controller.overlayConfig.enabled),
      builder: (context, value, _) {
        final (layout, overlay) = value;
        return SegmentedButton<MultiviewLayout>(
          key: const ValueKey('multiview-layouts'),
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            // Dense: each segment 48 wide instead of 56 (the segments' buttons
            // keep the text buttons' 64 less the density).
            visualDensity: VisualDensity(horizontal: widget.dense ? VisualDensity.minimumDensity : -2, vertical: -1),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: const RoundedRectangleBorder(borderRadius: AppRadii.chip),
            textStyle: text,
            selectedForegroundColor: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
          selected: overlay ? const <MultiviewLayout>{} : {layout},
          emptySelectionAllowed: overlay,
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) widget.onChanged(selection.first);
          },
          segments: [
            for (final (value, icon, label) in LayoutSegments._layouts)
              if (value.capacity <= widget.controller.maxCells)
                ButtonSegment(
                  value: value,
                  icon: widget.icons ? Icon(icon, size: 18) : null,
                  label: Builder(
                    builder: (labelContext) {
                      if (value == layout && _revealed != layout) {
                        _revealed = layout;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (labelContext.mounted) Scrollable.ensureVisible(labelContext, alignment: 0.5);
                        });
                      }
                      return Text(label, key: ValueKey('multiview-layout-${value.name}'));
                    },
                  ),
                ),
          ],
        );
      },
    );
  }
}

/// Horizontally scrollable container with soft edge fade cues when overflow
/// exists on either side (RM-134: portrait phones never hard-clip layout
/// segments without a visual cue).
class FadedHorizontalScroll extends StatefulWidget {
  /// Creates a faded horizontal scroll wrapper around [child].
  const new({required this.child, this.fadeWidth = 18, super.key});

  /// The horizontally scrollable content.
  final Widget child;

  /// Width in logical pixels of each active fade gradient.
  final double fadeWidth;

  @override
  State<FadedHorizontalScroll> createState() => _FadedHorizontalScrollState();
}

class _FadedHorizontalScrollState extends State<FadedHorizontalScroll> {
  final ScrollController _controller = ScrollController();
  bool _fadeStart = false;
  bool _fadeEnd = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncFade);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_syncFade)
      ..dispose();
    super.dispose();
  }

  void _syncFade() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    if (!position.hasContentDimensions) return;
    final start = position.pixels > 0.5;
    final end = position.maxScrollExtent - position.pixels > 0.5;
    if (start != _fadeStart || end != _fadeEnd) {
      setState(() {
        _fadeStart = start;
        _fadeEnd = end;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scroll = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
        return false;
      },
      child: SingleChildScrollView(controller: _controller, scrollDirection: Axis.horizontal, child: widget.child),
    );
    if (!_fadeStart && !_fadeEnd) return scroll;
    return ShaderMask(
      key: const ValueKey('multiview-segments-fade'),
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        final stop = bounds.width <= 0 ? 0.0 : (widget.fadeWidth / bounds.width).clamp(0.0, 0.25);
        return LinearGradient(
          colors: [
            if (_fadeStart) OnVideoColors.clear else OnVideoColors.foreground,
            OnVideoColors.foreground,
            OnVideoColors.foreground,
            if (_fadeEnd) OnVideoColors.clear else OnVideoColors.foreground,
          ],
          stops: [0, stop, 1 - stop, 1],
        ).createShader(bounds);
      },
      child: scroll,
    );
  }
}

/// The page's switches (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 c10): danmaku on the audible
/// cell and the danmaku settings (the live room's two pictures), mute all,
/// and in the 1+3 layout the small-cell saver. One that is on has a light
/// background.
class ToolbarToggles extends StatelessWidget {
  /// Creates the switches.
  const new({
    required this.controller,
    required this.onDanmakuSettings,
    this.danmakuSettingsOpen = false,
    this.onOverlaySettings,
    this.translateEnabled = false,
    this.onTranslate,
    super.key,
  });

  /// The page's controller.
  final MultiviewController controller;

  /// Opens (or closes) the danmaku settings panel.
  final VoidCallback onDanmakuSettings;

  /// Highlights the danmaku settings toggle while the panel is open (RM-135).
  final bool danmakuSettingsOpen;

  /// Opens the layout-only main/auxiliary presentation settings.
  final VoidCallback? onOverlaySettings;

  /// Highlights the live translation toggle while real-time captions are active (issue #363).
  final bool translateEnabled;

  /// Opens the real-time subtitle & translation control sheet.
  final VoidCallback? onTranslate;

  @override
  Widget build(BuildContext context) => ListenableSelector<(bool, bool, bool, bool, bool)>(
    listenable: controller,
    selector: () => (
      controller.danmakuEnabled,
      controller.allMuted,
      controller.layout == MultiviewLayout.focus && !controller.overlayConfig.enabled,
      controller.smallCellsLowQuality,
      controller.overlayConfig.enabled,
    ),
    builder: (context, value, _) {
      final (danmaku, muted, focus, saver, overlay) = value;
      // Side by side: the 48-point targets leave 10 between the circles.
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ToolbarToggle(
            key: const ValueKey('multiview-danmaku'),
            tooltip: i18n('danmaku'),
            on: danmaku,
            onPressed: () => controller.setDanmakuEnabled(enabled: !danmaku),
            child: DanmakuIcon(danmaku ? DanmakuIconKind.on : DanmakuIconKind.off, size: 22),
          ),
          ToolbarToggle(
            key: const ValueKey('multiview-danmaku-settings'),
            tooltip: i18n('danmaku_settings'),
            on: danmakuSettingsOpen,
            onPressed: onDanmakuSettings,
            child: const DanmakuIcon(DanmakuIconKind.settings, size: 22),
          ),
          if (onTranslate case final handleTranslate?)
            ToolbarToggle(
              key: const ValueKey('multiview-translate'),
              tooltip: '实时字幕与翻译',
              on: translateEnabled,
              onPressed: handleTranslate,
              child: const Icon(AppIcons.settingsLanguage, size: 22),
            ),
          ToolbarToggle(
            key: const ValueKey('multiview-mute-all'),
            tooltip: i18n(muted ? 'multiview_unmute_all' : 'multiview_mute_all'),
            on: muted,
            onPressed: controller.toggleMuteAll,
            child: Icon(muted ? AppIcons.mutedAll : AppIcons.muteAll, size: 22),
          ),
          if (onOverlaySettings != null)
            ToolbarToggle(
              key: const ValueKey('multiview-overlay-options'),
              tooltip: i18n('multiview_overlay'),
              on: overlay,
              onPressed: onOverlaySettings,
              child: const Icon(AppIcons.settingsOverlayPermission, size: 22),
            ),
          if (focus)
            ToolbarToggle(
              key: const ValueKey('multiview-saver'),
              tooltip: i18n('multiview_small_low_quality'),
              on: saver,
              onPressed: () => unawaited(controller.setSmallCellsLowQuality(enabled: !saver)),
              child: const Icon(AppIcons.smallCellSaver, size: 22),
            ),
        ],
      );
    },
  );
}

/// The visible size of a toolbar switch (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面, `.tg`).
const double toolbarToggleSize = 38;

/// How far a switch's 48-point tap target reaches past its circle on each
/// side; the toolbar's padding next to the switches is shorter by this much
/// so the circles keep their places.
const double toolbarToggleInset = (kMinInteractiveDimension - toolbarToggleSize) / 2;

/// A round 38-point switch of the toolbar in a 48-point tap target
/// (UI_PLAN 5.4; it looks the same); [on] fills it with the primary
/// container colour.
class ToolbarToggle extends StatelessWidget {
  /// Creates the switch.
  const new({required this.tooltip, required this.on, required this.onPressed, required this.child, super.key});

  /// Its name (shown on hover and long press).
  final String tooltip;

  /// Switched on.
  final bool on;

  /// Called on a tap.
  final VoidCallback? onPressed;

  /// The icon.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      isSelected: on,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(toolbarToggleSize),
        minimumSize: const Size.square(toolbarToggleSize),
        padding: EdgeInsets.zero,
        // The target is padded to 48 on every platform (the theme shrinks
        // it on desktops and its density would make it 40).
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
        backgroundColor: on ? scheme.primaryContainer : null,
        foregroundColor: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
      ),
      icon: child,
    );
  }
}
