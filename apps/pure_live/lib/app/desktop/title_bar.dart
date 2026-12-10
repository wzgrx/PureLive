import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/desktop/mini_window.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/background/custom_background.dart';

/// The streamer of the room [page] shows, for the window's title; null on any
/// other page or when the room has no name yet.
String? roomNameOf(RouteSettings? page) {
  if (page?.name != RoutePath.kLivePlay) return null;
  final room = LiveRoomArgs.roomOf(page?.arguments);
  if (room == null) return null;
  final nick = room.nick.trim();
  return nick.isEmpty ? null : nick;
}

/// Whether [page] hosts dark video / theater content (Live Room or MultiView)
/// where the integrated desktop chrome automatically switches to Dark Theater
/// `#0F1116` even while the rest of the app is in Light Paper mode (`DS-093`).
bool isDarkChromeRoute(RouteSettings? page) {
  final name = page?.name;
  return name == RoutePath.kLivePlay || name == RoutePath.kMultiview;
}

/// The window's name in the taskbar and Alt+Tab: "晚风 - 纯粹直播" in a room,
/// else the app's name.
String nativeWindowTitle(String app, String? room) => room == null ? app : '$room - $app';

/// Compact integrated desktop title bar (`40 px`, `DS-093`, Sheet 20):
/// - Automatically switches to Dark Theater `#0F1116` over Live Room & MultiView.
/// - Automatically switches to translucent [FrostedSurface] when
///   [CustomBackgroundFrame] is active on browse/settings pages.
/// - Scopes Windows `#E81123` close hover strictly to Windows and renders
///   neutral circular hover buttons on Linux.
/// - Exposes keyboard-focusable app menu, always-on-top pin, and window
///   caption buttons with canonical [FocusRing].
class DesktopTitleBar extends StatelessWidget {
  /// Creates the bar.
  const new({this.onClose, super.key});

  /// The close button; null asks the desktop shell.
  final Future<void> Function()? onClose;

  /// Compact integrated desktop top chrome height (`40 px`).
  static const double height = 40;

  /// A Windows caption button's width.
  static const double buttonWidth = 46;

  /// A Linux neutral circular caption button's slot width.
  static const double linuxButtonWidth = 36;

  @override
  Widget build(BuildContext context) {
    final controls = DesktopWindow.controls;
    final linuxStyle = Theme.of(context).platform == TargetPlatform.linux;
    return _RouteChromeObserver(
      builder: (context, route) {
        final darkTheater = isDarkChromeRoute(route);
        final customBg = !darkTheater && CustomBackgroundFrame.activeOf(context);
        final tokens = darkTheater ? LiveColorTokens.darkTheater : LiveColorTokens.of(context);
        final colors = Theme.of(context).colorScheme;
        final background = darkTheater ? tokens.canvas : colors.surface;
        final foreground = darkTheater ? tokens.ink : colors.onSurface;
        final hover = foreground.withValues(alpha: 0.08);
        final name = TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: foreground);

        final bar = SizedBox(
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Row(
              children: [
                const SizedBox(width: AppSpacing.xs),
                _IconButton(
                  key: const ValueKey('title-bar-icon'),
                  hover: hover,
                  focusColor: tokens.focus,
                  onPressed: () => controls?.showSystemMenu(),
                ),
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('title-bar-drag'),
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => unawaited(controls?.startDragging()),
                    onDoubleTap: () => unawaited(_toggleMaximize(controls)),
                    onSecondaryTapUp: (_) => unawaited(controls?.showSystemMenu()),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 6),
                      child: Row(
                        children: [
                          Text(i18n('app_name'), style: name, maxLines: 1),
                          _RoomName(
                            room: roomNameOf(route),
                            style: name.copyWith(
                              fontWeight: FontWeight.w400,
                              color: foreground.withValues(alpha: 0.75),
                            ),
                          ),
                          ValueListenableBuilder<Size?>(
                            valueListenable: DesktopWindow.resizing,
                            builder: (context, size, _) => size == null
                                ? const SizedBox.shrink()
                                : Padding(
                                    padding: const EdgeInsetsDirectional.only(start: 6),
                                    child: Text(
                                      '[${size.width.round()} × ${size.height.round()}]',
                                      key: const ValueKey('title-bar-size'),
                                      maxLines: 1,
                                      style: TextStyle(fontSize: 12, color: foreground.withValues(alpha: 0.6)).tabular,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (DesktopWindow.canPin)
                  _PinButton(
                    key: const ValueKey('title-bar-pin'),
                    foreground: foreground,
                    activeColor: tokens.brand,
                    hover: hover,
                    focusColor: tokens.focus,
                  ),
                _WindowButton(
                  key: const ValueKey('title-bar-minimize'),
                  label: i18n('window_button_minimize'),
                  icon: AppIcons.windowMinimize,
                  color: foreground,
                  hover: hover,
                  focusColor: tokens.focus,
                  linuxStyle: linuxStyle,
                  onPressed: () async => await controls?.minimize(),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: DesktopWindow.maximized,
                  builder: (context, maximized, _) => _WindowButton(
                    key: const ValueKey('title-bar-maximize'),
                    label: i18n(maximized ? 'window_button_restore' : 'window_button_maximize'),
                    icon: maximized ? AppIcons.windowRestore : AppIcons.windowMaximize,
                    color: foreground,
                    hover: hover,
                    focusColor: tokens.focus,
                    linuxStyle: linuxStyle,
                    onPressed: () => _toggleMaximize(controls),
                  ),
                ),
                _WindowButton(
                  key: const ValueKey('title-bar-close'),
                  label: i18n('window_button_close'),
                  icon: AppIcons.windowClose,
                  color: foreground,
                  hover: linuxStyle ? hover : WindowButtonColors.closeHover,
                  hoverForeground: linuxStyle ? foreground : WindowButtonColors.onCloseHover,
                  focusColor: tokens.focus,
                  linuxStyle: linuxStyle,
                  onPressed:
                      onClose ??
                      () async {
                        await DesktopShell.current?.requestClose();
                      },
                ),
                if (linuxStyle) const SizedBox(width: AppSpacing.xxs),
              ],
            ),
          ),
        );

        final surface = customBg
            ? FrostedSurface(
                key: const ValueKey('title-bar-frosted'),
                radius: 0,
                borderRadius: BorderRadius.zero,
                border: false,
                elevated: false,
                surfaceColor: tokens.surface,
                child: Material(key: const ValueKey('title-bar'), type: MaterialType.transparency, child: bar),
              )
            : Material(key: const ValueKey('title-bar'), color: background, child: bar);

        // Window chrome: system font scale does not stretch the fixed title strip.
        return MediaQuery.withNoTextScaling(child: surface);
      },
    );
  }

  static Future<void> _toggleMaximize(WindowControls? controls) async {
    if (controls == null) return;
    await (DesktopWindow.maximized.value ? controls.restore() : controls.maximize());
  }
}

/// Compact macOS integrated title bar (`38 px` traffic-light safe inset,
/// `DS-093`, Sheet 20): switches to Dark Theater `#0F1116` over Live Room &
/// MultiView, translucent [FrostedSurface] under [CustomBackgroundFrame], and
/// hosts a keyboard-focusable always-on-top pin toggle on the trailing edge.
class MacTitleBar extends StatelessWidget {
  /// Creates the row.
  const new({super.key});

  /// Compact macOS title bar height clearing the traffic-light inset (`38 px`).
  static const double height = 38;

  @override
  Widget build(BuildContext context) {
    final controls = DesktopWindow.controls;
    return _RouteChromeObserver(
      builder: (context, route) {
        final darkTheater = isDarkChromeRoute(route);
        final customBg = !darkTheater && CustomBackgroundFrame.activeOf(context);
        final tokens = darkTheater ? LiveColorTokens.darkTheater : LiveColorTokens.of(context);
        final colors = Theme.of(context).colorScheme;
        final background = darkTheater ? tokens.canvas : colors.surface;
        final foreground = darkTheater ? tokens.ink : colors.onSurface;
        final hover = foreground.withValues(alpha: 0.08);
        final name = TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: foreground);

        final bar = SizedBox(
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('mac-title-bar-drag'),
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => unawaited(controls?.startDragging()),
                    onDoubleTap: () => unawaited(DesktopTitleBar._toggleMaximize(controls)),
                    child: Padding(
                      // Clear of traffic lights on the leading edge and pin action on trailing.
                      padding: const EdgeInsets.symmetric(horizontal: 80),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(i18n('app_name'), style: name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          _RoomName(
                            room: roomNameOf(route),
                            style: name.copyWith(
                              fontWeight: FontWeight.w400,
                              color: foreground.withValues(alpha: 0.75),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (DesktopWindow.canPin)
                  PositionedDirectional(
                    end: AppSpacing.xs,
                    child: _PinButton(
                      key: const ValueKey('title-bar-pin'),
                      foreground: foreground,
                      activeColor: tokens.brand,
                      hover: hover,
                      focusColor: tokens.focus,
                    ),
                  ),
              ],
            ),
          ),
        );

        final surface = customBg
            ? FrostedSurface(
                key: const ValueKey('mac-title-bar-frosted'),
                radius: 0,
                borderRadius: BorderRadius.zero,
                border: false,
                elevated: false,
                surfaceColor: tokens.surface,
                child: Material(key: const ValueKey('mac-title-bar'), type: MaterialType.transparency, child: bar),
              )
            : Material(key: const ValueKey('mac-title-bar'), color: background, child: bar);

        return MediaQuery.withNoTextScaling(child: surface);
      },
    );
  }
}

/// Rebuilds the desktop title bar cleanly on route pushes/pops without
/// mutating during persistent build callbacks.
class _RouteChromeObserver extends StatefulWidget {
  const new({required this.builder});

  final Widget Function(BuildContext context, RouteSettings? route) builder;

  @override
  State<_RouteChromeObserver> createState() => _RouteChromeObserverState();
}

class _RouteChromeObserverState extends State<_RouteChromeObserver> {
  RouteSettings? _route = liveRouteObserver.topPage.value;

  @override
  void initState() {
    super.initState();
    liveRouteObserver.topPage.addListener(_changed);
  }

  @override
  void dispose() {
    liveRouteObserver.topPage.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final next = liveRouteObserver.topPage.value;
    if (next == _route) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _route = liveRouteObserver.topPage.value);
      });
    } else {
      setState(() => _route = next);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _route);
}

/// "· 晚风" while a room is the page on top.
class _RoomName extends StatelessWidget {
  const new({required this.room, required this.style});

  final String? room;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final name = room;
    if (name == null) return const SizedBox.shrink();
    return Flexible(
      child: Text(
        ' · $name',
        key: const ValueKey('title-bar-room'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

class _IconButton extends StatefulWidget {
  const new({required this.hover, required this.focusColor, required this.onPressed, super.key});

  final Color hover;
  final Color focusColor;
  final VoidCallback onPressed;

  @override
  State<_IconButton> createState() => _IconButtonState();
}

class _IconButtonState extends State<_IconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: i18n('window_menu'),
    excludeSemantics: true,
    child: FocusRing(
      borderRadius: AppRadii.xs,
      color: widget.focusColor,
      gap: 1,
      child: InkWell(
        borderRadius: AppRadii.xs,
        onTap: widget.onPressed,
        onSecondaryTap: widget.onPressed,
        onHover: (value) => setState(() => _hovered = value),
        hoverColor: OnVideoColors.clear,
        highlightColor: widget.hover,
        splashFactory: NoSplash.splashFactory,
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _hovered ? widget.hover : null, borderRadius: AppRadii.xs),
          child: Image.asset('assets/icons/icon.png', width: AppIconSizes.sm, height: AppIconSizes.sm),
        ),
      ),
    ),
  );
}

class _PinButton extends StatefulWidget {
  const new({
    required this.foreground,
    required this.activeColor,
    required this.hover,
    required this.focusColor,
    super.key,
  });

  final Color foreground;
  final Color activeColor;
  final Color hover;
  final Color focusColor;

  @override
  State<_PinButton> createState() => _PinButtonState();
}

class _PinButtonState extends State<_PinButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: DesktopWindow.alwaysOnTop,
    builder: (context, pinned, _) {
      final label = i18n(pinned ? 'mini_window_unpin' : 'mini_window_pin');
      final button = Semantics(
        button: true,
        toggled: pinned,
        label: label,
        excludeSemantics: true,
        child: FocusRing(
          borderRadius: AppRadii.sm,
          color: widget.focusColor,
          gap: 1,
          child: InkWell(
            borderRadius: AppRadii.sm,
            onTap: () => unawaited(DesktopWindow.toggleAlwaysOnTop()),
            onHover: (value) => setState(() => _hovered = value),
            hoverColor: OnVideoColors.clear,
            highlightColor: widget.hover,
            splashFactory: NoSplash.splashFactory,
            child: Container(
              width: 32,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: pinned ? widget.activeColor.withValues(alpha: 0.16) : (_hovered ? widget.hover : null),
                borderRadius: AppRadii.sm,
              ),
              child: Icon(
                pinned ? AppIcons.pinned : AppIcons.unpinned,
                size: AppIconSizes.sm,
                color: pinned ? widget.activeColor : widget.foreground,
              ),
            ),
          ),
        ),
      );
      if (Overlay.maybeOf(context) == null) return button;
      return Tooltip(message: label, waitDuration: const Duration(milliseconds: 500), child: button);
    },
  );
}

class _WindowButton extends StatefulWidget {
  const new({
    required this.label,
    required this.icon,
    required this.color,
    required this.hover,
    required this.focusColor,
    required this.linuxStyle,
    required this.onPressed,
    this.hoverForeground,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color hover;
  final Color? hoverForeground;
  final Color focusColor;
  final bool linuxStyle;
  final Future<void> Function() onPressed;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_modeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    super.dispose();
  }

  void _modeChanged(FocusHighlightMode mode) {
    if (_focused && mounted) setState(() {});
  }

  Future<void> _run() async {
    try {
      await widget.onPressed();
    } on Object {
      AppNavigator.toast(i18n('window_close_action_failed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = _focused && focusFramesShown;
    final active = _hovered || keyboard;
    final slotWidth = widget.linuxStyle ? DesktopTitleBar.linuxButtonWidth : DesktopTitleBar.buttonWidth;
    final glyph = Icon(
      widget.icon,
      size: AppIconSizes.sm,
      color: active ? (widget.hoverForeground ?? widget.color) : widget.color,
    );

    final visual = widget.linuxStyle
        ? SizedBox(
            width: slotWidth,
            height: DesktopTitleBar.height,
            child: Center(
              child: FocusRing(
                borderRadius: AppRadii.pill,
                color: widget.focusColor,
                gap: 1,
                child: Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: active ? widget.hover : null, borderRadius: AppRadii.pill),
                  child: glyph,
                ),
              ),
            ),
          )
        : FocusRing(
            borderRadius: AppRadii.xs,
            color: widget.focusColor,
            gap: -3,
            child: Container(
              width: slotWidth,
              height: DesktopTitleBar.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: active ? widget.hover : null),
              child: glyph,
            ),
          );

    final button = Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => unawaited(_run()),
        onHover: (value) => setState(() => _hovered = value),
        onFocusChange: (value) => setState(() => _focused = value),
        hoverColor: OnVideoColors.clear,
        highlightColor: widget.hover,
        splashFactory: NoSplash.splashFactory,
        child: visual,
      ),
    );
    if (Overlay.maybeOf(context) == null) return button;
    return Tooltip(message: widget.label, waitDuration: const Duration(milliseconds: 500), child: button);
  }
}

/// The app with the integrated desktop title bar above it and the frameless
/// 1 px outer rim around desktop [MiniWindowFrame] (`DS-093`, `DS-098`).
class DesktopFrame extends StatelessWidget {
  /// Creates the frame around [child].
  const new({required this.child, required this.enabled, super.key});

  /// The app.
  final Widget child;

  /// Whether to draw desktop chrome (when the desktop shell runs).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Overlay.wrap(
      child: ListenableBuilder(
        listenable: Listenable.merge([DesktopWindow.fullScreen, DesktopWindow.mini, DesktopWindow.maximized]),
        builder: (context, _) {
          final isMini = DesktopWindow.mini.value;
          final isFullScreen = DesktopWindow.fullScreen.value;
          final column = Column(
            children: [
              if (!isFullScreen && !isMini)
                if (DesktopWindow.macStyle) const MacTitleBar() else const DesktopTitleBar(),
              Expanded(child: child),
            ],
          );
          if (isMini) return MiniWindowFrame(child: column);
          if (isFullScreen || DesktopWindow.maximized.value) return column;
          return DesktopWindow.mainResizeArea(column);
        },
      ),
    );
  }
}
