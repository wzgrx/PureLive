import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:live_player/src/mpv_engine.dart';
import 'package:live_player/src/screen_wake.dart';
import 'package:live_player/src/session.dart';
import 'package:live_player/src/state.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// A stable video-only reflection layer. Keeping it mounted in both states
/// preserves an owned native surface while controls and text stay outside.
class VideoReflection extends StatelessWidget {
  /// Creates a horizontal video reflection.
  const new({required this.child, this.mirrored = false, super.key});

  /// The native video subtree, without UI controls.
  final Widget child;

  /// Whether left and right are reflected around the video's center.
  final bool mirrored;

  @override
  Widget build(BuildContext context) => Transform.flip(flipX: mirrored, child: child);
}

/// The video of a [PlaybackSession] (3.x's `getVideoWidget`): black until
/// the session has an mpv engine, then media_kit's `Video` with [fit] and
/// no controls. Background pause and resume stay with the app's lifecycle
/// policy, not with the widget (3.x).
///
/// [outputSize] (3.x: Windows) makes the native output follow the displayed
/// size, debounced 180 ms, so a small window does not render 4K frames.
///
/// [keepScreenOn] keeps the screen on while the session plays or buffers
/// (F.1a: media_kit's own keep-on is off; [ScreenWake] counts the views, so
/// a change of the setting applies at once).
class LiveVideoView extends StatefulWidget {
  /// Creates the view.
  const new({
    required this.session,
    this.fit = BoxFit.contain,
    this.mirrored = false,
    this.outputSize = false,
    this.fill = const Color(0xFF000000),
    this.keepScreenOn = true,
    this.alignment = Alignment.center,
    this.standalonePlaceholder,
    super.key,
  });

  /// The session to show.
  final PlaybackSession session;

  /// How the video fills the box (3.x's `videoFitIndex`).
  final BoxFit fit;

  /// Reflects only video content, preserving the native source and its owner.
  final bool mirrored;

  /// Size the native output to the displayed size.
  final bool outputSize;

  /// What fills the box around the video: black, or transparent over a
  /// backdrop (a portrait stream's ambient background).
  final Color fill;

  /// Keep the screen on while it plays (the live room's "屏幕常亮").
  final bool keepScreenOn;

  /// Where the video sits in a box of another shape: the middle, or the top
  /// where a panel covers the lower part (the portrait room, A07.17 c3).
  final Alignment alignment;

  /// Optional custom placeholder rendered inside the room frame when mpv is
  /// displaying video in its own standalone OS window (`usesStandaloneWindow`).
  final WidgetBuilder? standalonePlaceholder;

  @override
  State<LiveVideoView> createState() => _LiveVideoViewState();
}

class _LiveVideoViewState extends State<LiveVideoView> {
  StreamSubscription<PlaybackState>? _subscription;
  Timer? _resize;
  Size? _lastSize;
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    _listen();
    _syncWake();
  }

  @override
  void didUpdateWidget(LiveVideoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      unawaited(_subscription?.cancel());
      _listen();
    }
    _syncWake();
  }

  /// Holds the screen on while [LiveVideoView.keepScreenOn] and the session
  /// plays or buffers.
  void _syncWake() {
    final status = widget.session.state.status;
    final want = widget.keepScreenOn && (status == PlaybackStatus.playing || status == PlaybackStatus.buffering);
    if (want == _awake) return;
    _awake = want;
    want ? ScreenWake.hold() : ScreenWake.release();
  }

  void _listen() {
    // Rebuild only when the engine appears or goes away.
    var engine = widget.session.engine;
    _subscription = widget.session.states.listen((_) {
      _syncWake();
      final next = widget.session.engine;
      if (!identical(next, engine) && mounted) {
        engine = next;
        _lastSize = null;
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _resize?.cancel();
    unawaited(_subscription?.cancel());
    if (_awake) ScreenWake.release();
    super.dispose();
  }

  void _scheduleResize(VideoController controller, Size size, double ratio) {
    if (size == _lastSize || size.isEmpty) return;
    final force = _lastSize == null;
    _lastSize = size;
    _resize?.cancel();
    _resize = Timer(const Duration(milliseconds: 180), () {
      unawaited(
        controller.setSize(width: (size.width * ratio).round(), height: (size.height * ratio).round(), force: force),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.session.engine;
    if (engine is! MpvEngine) return ColoredBox(color: widget.fill, child: const SizedBox.expand());
    if (engine.config.usesStandaloneWindow) {
      return ColoredBox(
        color: widget.fill,
        child: widget.standalonePlaceholder?.call(context) ?? const _StandaloneWindowPlaceholder(),
      );
    }
    final video = VideoReflection(
      mirrored: widget.mirrored,
      child: Video(
        // VideoState binds player streams in initState. A replacement engine
        // must not inherit the old player's width/height visibility listeners.
        key: ObjectKey(engine.controller),
        controller: engine.controller,
        controls: null,
        fit: widget.fit,
        fill: widget.fill,
        alignment: widget.alignment,
        pauseUponEnteringBackgroundMode: false,
        // F.1a: [ScreenWake] keeps the screen on, as the setting says.
        wakelock: false,
      ),
    );
    if (!widget.outputSize) return video;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _scheduleResize(engine.controller, constraints.biggest, ratio);
        return video;
      },
    );
  }
}

/// Default in-room placeholder while mpv renders into an independent desktop window.
class _StandaloneWindowPlaceholder extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final chinese = (Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh').toLowerCase().startsWith('zh');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: DecoratedBox(
          key: const ValueKey('standalone-mpv-placeholder'),
          decoration: BoxDecoration(
            color: const Color(0xCC181A1F),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x33FFFFFF)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  chinese ? '已在独立 mpv 窗口中播放' : 'Playing in standalone mpv window',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFF5F7FA),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  chinese
                      ? '视频画面由独立 mpv 窗口渲染；可在播放器内核设置中切回内嵌播放。'
                      : 'Video renders in the standalone mpv window; switch back in player kernel settings.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xB8E6EBF2),
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
