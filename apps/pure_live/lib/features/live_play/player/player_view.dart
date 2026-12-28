import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/buttons/fullscreen_super_chat_button.dart';
import 'package:pure_live/features/live_play/danmaku/chat_panel.dart';
import 'package:pure_live/features/live_play/danmaku/message_panel.dart';
import 'package:pure_live/features/live_play/dialogs/player_dialogs.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/layout/room_view_memory.dart';
import 'package:pure_live/features/live_play/local_interaction/local_gift_effect.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_scope.dart';
import 'package:pure_live/features/live_play/logic/mini_window.dart';
import 'package:pure_live/features/live_play/logic/reconnect_watch.dart';
import 'package:pure_live/features/live_play/logic/room_backdrop.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/logic/room_layout.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/features/live_play/logic/room_status.dart';
import 'package:pure_live/features/live_play/mini/mini_player.dart';
import 'package:pure_live/features/live_play/mini/room_mini_window.dart';
import 'package:pure_live/features/live_play/player/bar_parts.dart';
import 'package:pure_live/features/live_play/player/live_rewind_bar.dart';
import 'package:pure_live/features/live_play/player/player_controls.dart';
import 'package:pure_live/features/live_play/player/player_gestures.dart';
import 'package:pure_live/features/live_play/player/player_status.dart';
import 'package:pure_live/features/live_play/player/portrait_diagnostics.dart';
import 'package:pure_live/features/live_play/player/recording_badge.dart';
import 'package:pure_live/features/live_play/player/replay_control_focus.dart';
import 'package:pure_live/features/live_play/player/room_swipe.dart';
import 'package:pure_live/features/live_play/player/room_switch_edge_gesture.dart';
import 'package:pure_live/features/live_play/player/video_zoom.dart';
import 'package:pure_live/features/live_play/replay/replay_remote.dart';
import 'package:pure_live/features/live_play/replay/replay_scrub.dart';
import 'package:pure_live/features/live_play/replay/replay_seek_gestures.dart';
import 'package:pure_live/features/live_play/replay/room_replay_controls.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/display_mode.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/danmaku_templates.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/styled_danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';
import 'package:pure_live/shared/rooms/playback_hud.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

export 'package:pure_live/features/live_play/dialogs/player_dialogs.dart' show videoFits;

/// How the picture itself is drawn (docs/A-界面设计/A07-直播间界面/A07.2-竖屏流和竖屏全屏).
enum PicturePresentation {
  /// The stream as the "画面比例" setting fits it, on black.
  plain,

  /// A portrait stream in the middle, the ambient background on both sides
  /// (landscape fullscreen, the wide room; change 13).
  ambient,

  /// A portrait stream in the portrait fullscreen, as the "竖屏全屏画面模式"
  /// setting says.
  portraitModes,
}

/// The video with its danmaku, status and controls (3.x `VideoPlayer` +
/// `VideoControllerPanel`, the playback part): one control layer with three
/// arrangements ([ControlsArrangement]; U.2b-U.2d).
///
/// The picture fills the player; the danmaku, the status, the gestures and
/// the controls only take the part above [overlayBottom] (the portrait
/// room's panel covers the rest, U.2b change 2). The picture, the flying
/// danmaku and the controls each draw on their own layer (UI_PLAN §9.2):
/// showing or hiding the controls, a ticking clock or a new audience number
/// never repaints the picture or the danmaku. The status layer is the
/// picture's one place for loading, offline, reconnecting and the rest
/// (U.2g fills it).
class RoomPlayer extends ConsumerStatefulWidget {
  /// Creates the player area.
  const new({
    required this.controller,
    required this.display,
    required this.arrangement,
    required this.onToggleFullscreen,
    required this.onBack,
    required this.orientation,
    required this.reconnect,
    this.platform = const RoomPlatform(TargetPlatform.android),
    this.pip = false,
    this.portraitStream = false,
    this.presentation = PicturePresentation.plain,
    this.overlayBottom = 0,
    this.wide,
    this.onWindowFullscreen,
    this.onSystemFullscreen,
    this.onSwipeUp,
    this.entryHint = false,
    this.onOpenGuide,
    this.swipe,
    this.edge,
    this.onTitle,
    this.pickersInBar = false,
    this.replayActionsInBar = false,
    this.replayRemote,
    this.alignment = Alignment.center,
    super.key,
  });

  /// A phone held sideways (A07.17 c2): the title shows the figures and
  /// opens or closes the room details ([PlayerBarActions.onTitle]).
  final VoidCallback? onTitle;

  /// The quality and line buttons in the inline bottom bar (A07.17 c2; every
  /// inline room layout when Settings.livePlayPickersInVideo is on, A07.46).
  final bool pickersInBar;

  /// The chat column's replay strip is out of reach (a phone held sideways,
  /// a folded wide chat): the replay transport carries its rate, catalog and
  /// return-live actions (A07.44, A07.46).
  final bool replayActionsInBar;

  /// Page-owned relay into this player's replay controls and preview.
  final ReplayRemoteBinding? replayRemote;

  /// Where the picture sits in the player: at the top under the portrait
  /// room's panel (A07.17 c3: centred, a portrait picture left a black
  /// strip above it and hid as much under the panel), else in the middle.
  final Alignment alignment;

  /// On the middle of the right edge, shown and hidden with the controls:
  /// the wide room's handle that folds the chat or guide column (B09 c5,
  /// audit B-19: always there, it took the volume drag and the danmaku
  /// taps on that edge).
  final Widget? edge;

  /// The portrait fullscreen's swipe between rooms (U.2b2): the middle third
  /// of the picture drags it; null without one.
  final RoomSwipeController? swipe;

  /// Opens or reveals the IPTV guide (the replay mark, U.2g c18).
  final VoidCallback? onOpenGuide;

  /// The room.
  final LiveRoomController controller;

  /// How the room is shown.
  final RoomDisplay display;

  /// The controls' arrangement.
  final ControlsArrangement arrangement;

  /// The platform.
  final RoomPlatform platform;

  /// In a mini window (U.2j): Android's picture-in-picture (only the
  /// picture, the "小窗弹幕" and the recording mark) or the desktop mini
  /// window (with its buttons), as the page's `RoomMiniScope` says.
  final bool pip;

  /// The stream is laid out as portrait.
  final bool portraitStream;

  /// How the picture is drawn.
  final PicturePresentation presentation;

  /// The part of the player covered from below (the portrait panel).
  final double overlayBottom;

  /// The wide room's extras of the bottom bar.
  final WideBarActions? wide;

  /// Desktops: the in-window fullscreen.
  final VoidCallback? onWindowFullscreen;

  /// Windows: middle click enters or leaves the system fullscreen, including
  /// from the in-window fullscreen. Other fullscreen inputs stay separate.
  final VoidCallback? onSystemFullscreen;

  /// Enters or leaves fullscreen (the button and double tap).
  final VoidCallback onToggleFullscreen;

  /// The fullscreen bars' back.
  final VoidCallback onBack;

  /// The portrait fullscreen: an upward swipe at the bottom brings the
  /// panel back.
  final VoidCallback? onSwipeUp;

  /// Shows "已进入竖屏全屏 · 上滑恢复弹幕栏" for three seconds when the
  /// portrait fullscreen opens.
  final bool entryHint;

  /// The room's orientation choice.
  final RoomOrientationChoice orientation;

  /// The stream's drops (E3).
  final ReconnectWatch reconnect;

  @override
  ConsumerState<RoomPlayer> createState() => _RoomPlayerState();
}

class _RoomPlayerState extends ConsumerState<RoomPlayer> {
  bool _controls = true;
  bool _locked = false;
  int _hintEpoch = 0;
  Timer? _hide;
  late final ReplayScrubController _replayScrub;
  final FocusScopeNode _replayControls = FocusScopeNode(debugLabel: 'replay bottom controls');
  final VideoZoomController _zoom = VideoZoomController();
  final PlayerStatusWidth _statusWidth = PlayerStatusWidth();
  String _zoomRoomKey = '';
  bool _disposing = false;
  final Set<int> _touchPointers = {};
  bool _suppressMultiTouchTap = false;

  /// The stream is paused: the controls stay on (B02 c1).
  bool _paused = false;
  StreamSubscription<PlaybackState>? _playback;

  /// The player's volume, to see it change.
  double _volume = 1;

  /// Menus of the bars that are open, a focused composer and the room's
  /// panels: the controls do not hide by themselves meanwhile (U.2f,
  /// 统一规则).
  int _menus = 0;
  RoomPanelController? _panels;

  /// Whether the picture's mini window button shows (U.2j: Android's
  /// picture-in-picture or the desktop mini window).
  late final Future<bool> _pipSupported = RoomMiniScope.maybeOf(context)?.supported() ?? Future.syncValue(false);

  /// The picture keeps its element (and its texture) when picture-in-picture
  /// or a presentation swaps the layout around it (M13.16).
  final GlobalKey _video = GlobalKey(debugLabel: 'room-video');

  /// The flying danmaku, asked what a tap hits (F.2b).
  final GlobalKey<StyledDanmakuOverlayState> _flying = GlobalKey(debugLabel: 'room-danmaku');

  /// A flying danmaku's actions are open: the danmaku stand (U.2h c9).
  bool _danmakuHeld = false;

  /// The flying danmaku under the last tap when it went down (the danmaku
  /// moves on before the tap ends).
  LiveMessage? _tapHit;
  LiveMessage? _secondaryHit;
  bool _secondaryAllowed = false;
  bool _middleAllowed = false;

  /// Where the last tap went down.
  Offset? _tapAt;

  /// A press held for [kLongPressTimeout] is not a tap on a danmaku: with
  /// the long-press gesture off no recognizer competes for the hold, so the
  /// tap recognizer still calls [_onTap] when the finger lifts; a 2 s hold
  /// used to open the message's actions through the tap switch.
  bool _heldPastLongPress = false;
  int? _holdPointer;
  Timer? _holdTimer;

  /// V01.3 (D03.4, "按住飞行弹幕让它停住"): the pointer pressing a pinned
  /// danmaku and where it went down; the danmaku flies on when it lifts,
  /// is cancelled or moves into a drag.
  int? _pinPointer;
  Offset? _pinFrom;

  /// B09 c1 (audit B-8): a tap acts at once instead of waiting out the
  /// double tap's timeout; a second tap within [kDoubleTapTimeout] and
  /// [kDoubleTapSlop] of it takes the first one back ([_undoTap]) and
  /// toggles the fullscreen. Open while this runs.
  Timer? _doubleTapWindow;
  Offset? _firstTapAt;
  VoidCallback? _undoTap;

  /// A07.14: the flying danmaku a tap went down on, opened once the double
  /// tap's window runs out without a second tap (a double tap only toggles
  /// the fullscreen: the sheet used to slide out and back, the danmaku
  /// stood a moment).
  LiveMessage? _pendingMessage;

  /// The controls a tap just showed take no taps while a second one may
  /// come: a double tap near the bars would press the button that appeared
  /// under it (they used to show only after the timeout).
  bool _controlsSettling = false;

  /// The platform's bundled emoticons, flown as pictures (U.2h c1).
  EmoteTable _emotes = EmoteTable.empty;
  TranslationHost? _translationHost;
  StreamController<LiveMessage>? _translatedFlyingCtrl;
  Stream<LiveMessage>? _translatedFlyingStream;
  StreamSubscription<LiveMessage>? _translatedFlyingSub;
  Stream<LiveMessage>? _translatedFlyingSource;

  LiveRoomController get _room => widget.controller;

  /// What the status layer follows: the room's stage and the stream's drops.
  late final Listenable _statusSources = Listenable.merge([widget.controller, widget.reconnect]);

  bool get _inline => widget.display == RoomDisplay.inline;

  @override
  void initState() {
    super.initState();
    _zoomRoomKey = _room.room.identityKey;
    if (widget.entryHint) unawaited(_maybeShowEntryHint());
    _paused = _room.session.state.status == PlaybackStatus.paused;
    _volume = _room.session.state.volume;
    _playback = _room.session.states.listen(_onPlayback);
    _replayScrub = ReplayScrubController(
      archive: () => _room.archive,
      onInteract: _touch,
      onHolding: _holdControls,
      positionOf: () => _room.archivePosition,
      seekTo: _room.seekArchive,
    );
    _room.addListener(_syncReplayScrub);
    _translationHost = ref.read(translationHostProvider);
    unawaited(_translationHost!.attachRoom(_room));
    widget.replayRemote?.attach(this, onKey: _replayRemoteKey, onCancel: _cancelRemoteInteraction);
    _scheduleHide();
    // The bundled emoticons, read once per platform (as the chat list).
    final library = ref.read(emoteLibraryProvider);
    final platform = _room.site.id;
    _emotes = library.tableOf(platform);
    if (_emotes.codes.isEmpty) {
      unawaited(
        library.load(platform).then((table) {
          if (mounted && table.codes.isNotEmpty) setState(() => _emotes = table);
        }),
      );
    }
  }

  @override
  void didUpdateWidget(RoomPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.replayRemote, widget.replayRemote)) {
      oldWidget.replayRemote?.detach(this);
      widget.replayRemote?.attach(this, onKey: _replayRemoteKey, onCancel: _cancelRemoteInteraction);
    }
    // The lock is a fullscreen control: leaving fullscreen (Back works while
    // locked) releases it, or its unlock button stayed on the normal picture
    // with the gestures off (M13.16).
    if (oldWidget.display != widget.display ||
        oldWidget.arrangement != widget.arrangement ||
        oldWidget.pip != widget.pip) {
      _replayScrub.cancel();
      _zoom.reset();
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_syncReplayScrub);
      unawaited(_playback?.cancel());
      unawaited(_translationHost?.detachRoom(oldWidget.controller));
      _paused = _room.session.state.status == PlaybackStatus.paused;
      _volume = _room.session.state.volume;
      _playback = _room.session.states.listen(_onPlayback);
      _room.addListener(_syncReplayScrub);
      unawaited(_translationHost?.attachRoom(_room));
      _replayScrub.syncOwner();
      _zoomRoomKey = _room.room.identityKey;
      _zoom.reset();
    }
    if (widget.arrangement == ControlsArrangement.inline) _locked = false;
    if (widget.entryHint && !oldWidget.entryHint) unawaited(_maybeShowEntryHint());
    // Entering or leaving fullscreen shows the controls for a while, as a
    // new player did before the player kept its state.
    if (oldWidget.display != widget.display && !widget.pip) {
      _controls = true;
      _scheduleHide();
    }
    if (oldWidget.pip == widget.pip) return;
    if (widget.pip) {
      // Picture-in-picture has no controls: nothing to hide meanwhile.
      _hide?.cancel();
      return;
    }
    // Back from picture-in-picture (M13.16: the controls stayed on screen and
    // ignored taps until the room was left): the controls start afresh, a
    // lock from before is released, and a frame is drawn at once even if
    // the window's lifecycle report is still on its way.
    _controls = true;
    _locked = false;
    _scheduleHide();
    SchedulerBinding.instance.scheduleForcedFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final panels = RoomPanelScope.maybeOf(context);
    if (panels?.value != null) _replayScrub.cancel();
    if (identical(panels, _panels)) return;
    _panels?.removeListener(_scheduleHide);
    _panels = panels?..addListener(_scheduleHide);
  }

  bool _cancelRemoteInteraction() {
    if (_replayScrub.preview?.input == ReplayScrubInput.remote) {
      _replayScrub.cancel();
      return true;
    }
    if (!_replayControls.hasFocus) return false;
    _replayControls.unfocus();
    _hide?.cancel();
    setState(() => _controls = false);
    return true;
  }

  bool _stepReplayControl(int direction) {
    final nodes = _replayControls.traversalDescendants.toList();
    bool editing(FocusNode node) =>
        node.context?.widget is EditableText || node.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    // Finish the player's actions before entering text editing, whose arrow
    // keys intentionally move its caret. The composer remains reachable last.
    final ordered = [
      for (final node in nodes)
        if (!editing(node)) node,
      for (final node in nodes)
        if (editing(node)) node,
    ];
    final current = ordered.indexOf(FocusManager.instance.primaryFocus!);
    if (current < 0) return false;
    final next = current + direction;
    if (next >= 0 && next < ordered.length) ordered[next].requestFocus();
    return true;
  }

  KeyEventResult _replayRemoteKey(KeyEvent event, bool surfaceFocused) {
    if (!_room.isArchive || widget.pip || _locked || _panels?.value != null) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final horizontal = key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight;
    if (horizontal && event is KeyUpEvent && _replayScrub.preview?.input == ReplayScrubInput.remote) {
      unawaited(_replayScrub.commit());
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (!surfaceFocused) {
      if (_replayControls.hasFocus) {
        _touch();
        if (horizontal && _stepReplayControl(key == LogicalKeyboardKey.arrowRight ? 1 : -1)) {
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }
    if (horizontal) {
      _replayScrub.remoteStep(key == LogicalKeyboardKey.arrowRight ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent && {LogicalKeyboardKey.select, LogicalKeyboardKey.enter}.contains(key)) {
      _replayScrub.cancel();
      _touch();
      unawaited(_room.togglePlayback());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _panels?.value != null || !_room.isArchive) return;
        final first = _replayControls.traversalDescendants.firstOrNull;
        first?.requestFocus();
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _syncReplayScrub() {
    _replayScrub.syncOwner();
    final identity = _room.room.identityKey;
    if (_zoomRoomKey != identity) {
      _zoomRoomKey = identity;
      _zoom.reset();
      _unpin();
      _closeDoubleTap();
    }
  }

  void _zoomHolding(bool holding) {
    if (_disposing || !mounted) return;
    _unpin();
    _closeDoubleTap();
    _holdTimer?.cancel();
    _heldPastLongPress = true;
    if (holding) _replayScrub.cancel();
    _holdControls(holding);
  }

  Widget _zoomGestures(Widget child) {
    final (top, bottom) = _bars();
    return VideoZoomGestureLayer(
      key: ValueKey('video-zoom-input-$_zoomRoomKey'),
      controller: _zoom,
      enabled:
          widget.platform.mobile &&
          MediaQuery.navigationModeOf(context) != NavigationMode.directional &&
          !_locked &&
          !widget.pip &&
          _panels?.value == null,
      canStart: () =>
          !_room.audioOnly &&
          _room.stage == RoomStage.playing &&
          (_room.session.state.videoWidth ?? 0) > 32 &&
          (_room.session.state.videoHeight ?? 0) > 32,
      protectedInsets: _controls
          ? EdgeInsets.only(top: top, bottom: bottom + (_room.isArchive ? 48 : 0))
          : EdgeInsets.zero,
      onHolding: _zoomHolding,
      child: child,
    );
  }

  @override
  void dispose() {
    _disposing = true;
    widget.replayRemote?.detach(this);
    _replayControls.dispose();
    _zoom.dispose();
    _statusWidth.dispose();
    _room.removeListener(_syncReplayScrub);
    unawaited(_translatedFlyingSub?.cancel());
    unawaited(_translatedFlyingCtrl?.close());
    _translatedFlyingSub = null;
    _translatedFlyingCtrl = null;
    _translatedFlyingStream = null;
    _translatedFlyingSource = null;
    unawaited(_translationHost?.detachRoom(_room));
    _replayScrub.dispose();
    _hide?.cancel();
    _doubleTapWindow?.cancel();
    _holdTimer?.cancel();
    unawaited(_playback?.cancel());
    _panels?.removeListener(_scheduleHide);
    super.dispose();
  }

  /// B02 c1: pausing shows the controls and keeps them (however the stream
  /// was paused: the play key, the notification, a headset); playing again
  /// lets them hide as usual.
  void _onPlayback(PlaybackState state) {
    // Issue #12: on a computer the wheel and the arrow keys change the
    // volume without the controls; they come up, and the bar's slider shows
    // the level (the picture stays clear).
    if (state.volume != _volume) {
      _volume = state.volume;
      if (mounted && !widget.platform.mobile && !widget.pip) _touch();
    }
    final paused = state.status == PlaybackStatus.paused;
    if (paused == _paused || !mounted) return;
    _paused = paused;
    unawaited(_translationHost?.setPlaybackPaused(paused: paused));
    if (widget.pip) return;
    if (paused) {
      _hide?.cancel();
      if (!_controls) setState(() => _controls = true);
    } else {
      _scheduleHide();
    }
  }

  bool get _holding => _menus > 0 || _panels?.value != null || _replayControls.hasFocus;

  void _onMenu(bool open) {
    if (!mounted) return;
    if (open) _replayScrub.cancel();
    _holdControls(open);
  }

  void _holdControls(bool open) {
    if (!mounted) return;
    _menus = (_menus + (open ? 1 : -1)).clamp(0, 8);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hide?.cancel();
    // B02 c1: paused, the controls stay until a tap hides them.
    if (_holding || _paused) return;
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  /// A tap on the picture (appendix A 1): on phones it hides visible
  /// controls while playing or paused and shows them otherwise; on desktops
  /// it only shows them. It never resumes a paused stream: the play key and
  /// the picture's play mark do (a stray tap used to start it again).
  /// Paused, the controls stay until a tap hides them (B02 c1), so the
  /// still picture can be seen without them.
  ///
  /// A tap on a flying danmaku (its switch on) opens its actions instead,
  /// but only while the controls show and the stream is not paused (D-038),
  /// and only once a double tap is ruled out (A07.14; 3.x waited too).
  /// A press held past [kLongPressTimeout] is no tap on a danmaku, even
  /// with the long-press gesture off (no recognizer takes the hold then):
  /// it only acts on the picture, so a 2 s hold opens nothing.
  ///
  /// B09 c1 (audit B-8): the tap acts at once (3.x, and 4.0.0, held every
  /// tap back by the double tap's timeout, about 300 ms). A second tap
  /// within that time and near the first is the double tap (appendix A 3,
  /// not while locked): it takes the first tap back and toggles the
  /// fullscreen.
  void _onTap() {
    if (_suppressMultiTouchTap) return;
    final held = _heldPastLongPress;
    _heldPastLongPress = false;
    final hit = held ? null : _tapHit;
    final at = _tapAt;
    _tapHit = null;
    _tapAt = null;
    final first = _firstTapAt;
    if ((_doubleTapWindow?.isActive ?? false) &&
        !_locked &&
        at != null &&
        first != null &&
        (at - first).distance <= kDoubleTapSlop) {
      final undo = _undoTap;
      _closeDoubleTap();
      undo?.call();
      widget.onToggleFullscreen();
      return;
    }
    // Too far from a pending danmaku tap to be its double tap: that one was
    // a tap after all.
    final pending = _pendingMessage;
    _closeDoubleTap();
    if (pending != null) unawaited(_openMessage(pending));
    final shownBefore = _controls;
    // D-038 (A08.9): with many danmaku nearly every tap lands on one, so a
    // tap brings hidden controls whatever it lands on; a flying danmaku
    // opens its actions only while they show (gone the moment they start
    // to fade), and never while paused (A07.10: the tap only shows or hides
    // them).
    final message = shownBefore && !_paused ? hit : null;
    if (message != null) {
      // Never while locked (no danmaku is hit then).
      if (at == null) {
        unawaited(_openMessage(message));
        return;
      }
      _firstTapAt = at;
      _pendingMessage = message;
      _doubleTapWindow = Timer(kDoubleTapTimeout, _openPendingMessage);
      return;
    }
    final undo = _tapControls();
    if (_locked || at == null) return;
    _firstTapAt = at;
    _undoTap = undo;
    if (!shownBefore && _controls) setState(() => _controlsSettling = true);
    _doubleTapWindow = Timer(kDoubleTapTimeout, _closeDoubleTap);
  }

  void _closeDoubleTap() {
    _doubleTapWindow?.cancel();
    _doubleTapWindow = null;
    _firstTapAt = null;
    _undoTap = null;
    _pendingMessage = null;
    if (_controlsSettling && mounted) setState(() => _controlsSettling = false);
  }

  /// A tap's effect on the controls (see [_onTap]); returns what puts them
  /// back as they were.
  VoidCallback _tapControls() {
    final before = _controls;
    final status = _room.session.state.status;
    final shown = status == PlaybackStatus.playing || status == PlaybackStatus.paused;
    if (widget.platform.mobile && _controls && (shown || _locked)) {
      setState(() => _controls = false);
    } else {
      if (!_controls) setState(() => _controls = true);
      _scheduleHide();
    }
    return () {
      if (!mounted || _controls == before) return;
      setState(() => _controls = before);
      if (before) _scheduleHide();
    };
  }

  /// No second tap came: the danmaku the tap went down on opens its
  /// actions (A07.14), the one it hit then, not where it has flown since.
  void _openPendingMessage() {
    final message = _pendingMessage;
    _closeDoubleTap();
    if (message != null && mounted) unawaited(_openMessage(message));
  }

  void _touch() {
    if (!_controls) setState(() => _controls = true);
    _scheduleHide();
  }

  void _toggleLock() {
    _replayScrub.cancel();
    setState(() => _locked = !_locked);
    _scheduleHide();
  }

  Future<void> _enterPip() async {
    _zoom.reset();
    _replayScrub.cancel();
    await RoomMiniScope.maybeOf(context)?.enter(context);
  }

  /// The flying danmaku a tap or long press at [global] hits (F.2b, 3.x
  /// `handleDanmakuPointer`): only with the gesture's switch on, not on the
  /// bars while the controls show, not while locked.
  LiveMessage? _danmakuAt(Offset global, {required bool longPress}) {
    final settings = ref.read(storeProvider).settings;
    if (!settings.get(longPress ? Settings.enableDanmakuLongPressInteraction : Settings.enableDanmakuTapInteraction)) {
      return null;
    }
    if (_flyingPoint(global) case (final flying, final local)) return flying.messageAt(local);
    return null;
  }

  /// V01.3 (D03.4): a finger going down on a flying danmaku pins it there
  /// (with "按住飞行弹幕让它停住" on; where a tap could hit one); the others fly
  /// on. The tap, the long press and the double tap act as before: a long
  /// press opens the pinned one's actions, which stand everything (the
  /// finger is still on it, so it is the one hit).
  void _onPointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.touch) {
      if (_touchPointers.isEmpty) _suppressMultiTouchTap = false;
      _touchPointers.add(event.pointer);
      if (_touchPointers.length > 1) {
        _suppressMultiTouchTap = true;
        _unpin();
        _closeDoubleTap();
        _holdTimer?.cancel();
        _heldPastLongPress = true;
        _tapHit = null;
        _tapAt = null;
        return;
      }
    }
    if (event.buttons == kPrimaryButton) {
      _holdPointer = event.pointer;
      _heldPastLongPress = false;
      _holdTimer?.cancel();
      _holdTimer = Timer(kLongPressTimeout, () => _heldPastLongPress = true);
    }
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons == kMiddleMouseButton &&
        widget.platform.platform == TargetPlatform.windows) {
      _middleAllowed = _canMiddleAt(event.position) && _danmakuAt(event.position, longPress: true) == null;
    }
    if (event.buttons == kSecondaryMouseButton) {
      _secondaryAllowed = _canSecondaryAt(event.position);
      _secondaryHit = _secondaryAllowed ? _danmakuAt(event.position, longPress: true) : null;
    }
    if (_pinPointer != null || !ref.read(storeProvider).settings.get(Settings.holdDanmakuOnPress)) return;
    if (_flyingPoint(event.position) case (final flying, final local) when flying.pinAt(local) != null) {
      _pinPointer = event.pointer;
      _pinFrom = event.position;
    }
  }

  /// A finger that moves past the touch slop is a drag (volume, brightness,
  /// a swipe), not a press: the danmaku flies on.
  void _onPointerMove(PointerMoveEvent event) {
    if (event.buttons != kMiddleMouseButton) _middleAllowed = false;
    final from = _pinFrom;
    if (event.pointer == _pinPointer && from != null && (event.position - from).distance > kTouchSlop) _unpin();
  }

  void _onPointerEnd(PointerEvent event) {
    _touchPointers.remove(event.pointer);
    if (event.pointer == _holdPointer) {
      _holdTimer?.cancel();
      _holdTimer = null;
      _holdPointer = null;
      // The flag stays for [_onTap]; a press that ends without a tap is
      // cleared by the next press.
    }
    if (event.pointer == _pinPointer) _unpin();
  }

  void _unpin() {
    _pinPointer = null;
    _pinFrom = null;
    _flying.currentState?.unpin();
  }

  bool _canSecondaryAt(Offset global) {
    if (widget.onWindowFullscreen == null) return false;
    if (widget.display != RoomDisplay.inline && widget.display != RoomDisplay.windowFullscreen) return false;
    return _canFullscreenAt(global);
  }

  bool _canMiddleAt(Offset global) {
    if (widget.platform.platform != TargetPlatform.windows || widget.onSystemFullscreen == null) return false;
    if (widget.display == RoomDisplay.portraitFullscreen) return false;
    return _canFullscreenAt(global);
  }

  bool _canFullscreenAt(Offset global) {
    if (!widget.platform.desktop || widget.pip || _locked) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final local = box.globalToLocal(global);
    final (top, bottom) = _bars();
    return danmakuTapAllowed(local: local, size: box.size, controlsVisible: _controls, top: top, bottom: bottom);
  }

  void _cancelSecondary() {
    _secondaryAllowed = false;
    _secondaryHit = null;
  }

  void _cancelMiddle() => _middleAllowed = false;

  void _onMiddleTap(TapUpDetails _) {
    final allowed = _middleAllowed;
    _cancelMiddle();
    if (!allowed || widget.platform.platform != TargetPlatform.windows || widget.pip || _locked) return;
    if (widget.display == RoomDisplay.portraitFullscreen) return;
    widget.onSystemFullscreen?.call();
  }

  void _onSecondaryTap(TapUpDetails details) {
    final allowed = _secondaryAllowed;
    final hit = _secondaryHit;
    _cancelSecondary();
    if (!allowed || !widget.platform.desktop || widget.pip || _locked) return;
    if (widget.display != RoomDisplay.inline && widget.display != RoomDisplay.windowFullscreen) return;
    if (hit != null) {
      unawaited(_openMessage(hit));
      return;
    }
    widget.onWindowFullscreen?.call();
  }

  /// The active layer for a global point where a tap may hit a
  /// danmaku: not on the bars while the controls show, not while locked.
  DanmakuHitTarget? get _danmakuHitTarget => _flying.currentState;

  (DanmakuHitTarget, Offset)? _flyingPoint(Offset global) {
    if (_locked) return null;
    final flying = _danmakuHitTarget;
    final targetContext = _flying.currentContext;
    final box = targetContext?.findRenderObject();
    if (flying == null || box is! RenderBox || !box.hasSize) return null;
    final local = box.globalToLocal(global);
    final (top, bottom) = _bars();
    if (!danmakuTapAllowed(local: local, size: box.size, controlsVisible: _controls, top: top, bottom: bottom)) {
      return null;
    }
    return (flying, local);
  }

  static const String _portraitEntryHintedKey = 'live_play.portraitEntryHinted';

  Future<void> _maybeShowEntryHint() async {
    final meta = _room.store.meta;
    final seen = await meta.get(_portraitEntryHintedKey);
    if (!mounted || seen == '1') return;
    setState(() => _hintEpoch++);
    await meta.set(_portraitEntryHintedKey, '1');
  }

  /// How far the controls' bars reach into the picture at the top and the
  /// bottom in this arrangement (the danmaku under them cannot be tapped;
  /// the flying gifts keep clear of them, A08.12).
  (double, double) _bars() {
    final padding = MediaQuery.paddingOf(context);
    return switch (widget.arrangement) {
      ControlsArrangement.inline => (controlBarHeight, controlBarHeight),
      ControlsArrangement.landscape ||
      ControlsArrangement.portraitFullscreen => (padding.top + controlBarHeight, padding.bottom + controlBarHeight),
    };
  }

  EdgeInsets _giftClearance() {
    final (top, bottom) = _bars();
    return EdgeInsets.only(top: top, bottom: bottom);
  }

  /// What the local gift banner keeps clear of (D08.4): the bars, as the
  /// flying gifts, and in fullscreen a cut-out at the sides.
  EdgeInsets _bannerClearance() {
    final sides = _inline ? EdgeInsets.zero : MediaQuery.paddingOf(context);
    return _giftClearance() + EdgeInsets.only(left: sides.left, right: sides.right);
  }

  /// The message's actions (U.2f 长按弹幕); the danmaku stand meanwhile
  /// (3.x paused the barrage until the sheet closed).
  Future<void> _openMessage(LiveMessage message) async {
    setState(() => _danmakuHeld = true);
    try {
      await showRoomMessageActions(context, _room, message);
    } finally {
      if (mounted) setState(() => _danmakuHeld = false);
    }
  }

  Future<void> _showChatList() async {
    final panels = RoomPanelScope.maybeOf(context);
    if (panels != null) {
      if (panels.value == RoomPanelKind.chatList) {
        panels.close();
      } else {
        panels.open(RoomPanelKind.chatList);
      }
      return;
    }
    _holdControls(true);
    final room = _room;
    final memory = RoomViewMemory()..chatTab = room.isArchive ? 1 : 0;
    try {
      await showRoomPanelSheet(
        context,
        heightFactor: .75,
        builder: (context, close) => RoomSidePanel(
          key: const ValueKey('fullscreen-chat-panel'),
          title: i18n('danmaku_list'),
          onClose: close,
          onVideoOverlay: !_inline,
          child: ChatPanel(controller: room, memory: memory, composerCollapsed: true),
        ),
      );
    } finally {
      _holdControls(false);
    }
  }

  Stream<LiveMessage> _flyingStreamFor(TranslationHost host) {
    final prefs = host.preferences;
    if (!prefs.enabled || prefs.danmakuDisplayMode == TranslationDisplayMode.sourceOnly) {
      return _room.flying;
    }
    if (_translatedFlyingCtrl == null ||
        _translatedFlyingStream == null ||
        !identical(_translatedFlyingSource, _room.flying)) {
      unawaited(_translatedFlyingSub?.cancel());
      unawaited(_translatedFlyingCtrl?.close());
      final ctrl = StreamController<LiveMessage>.broadcast();
      _translatedFlyingCtrl = ctrl;
      // Cache `.stream` once: calling `StreamController.stream` allocates a fresh `_ControllerStream`
      // wrapper each build, which would make `StyledDanmakuOverlay.didUpdateWidget` wipe live danmaku.
      _translatedFlyingStream = ctrl.stream;
      _translatedFlyingSource = _room.flying;
      _translatedFlyingSub = _room.flying.listen((msg) {
        if (ctrl.isClosed) return;
        final currentHost = _translationHost;
        final p = currentHost?.preferences;
        if (currentHost == null ||
            p == null ||
            !p.enabled ||
            p.danmakuDisplayMode == TranslationDisplayMode.sourceOnly ||
            msg.type != LiveMessageType.chat ||
            msg.isLocal ||
            msg.gift != null ||
            msg.message.trim().isEmpty) {
          ctrl.add(msg);
          return;
        }
        unawaited(() async {
          final translated = await currentHost.resolveDanmakuTranslation(msg, roomKey: _room.room.identityKey);
          if (ctrl.isClosed) return;
          final latestPrefs = currentHost.preferences;
          if (translated != null &&
              translated.isNotEmpty &&
              latestPrefs.enabled &&
              latestPrefs.danmakuDisplayMode != TranslationDisplayMode.sourceOnly) {
            ctrl.add(_formatTranslatedFlying(msg, translated, latestPrefs));
          } else {
            ctrl.add(msg);
          }
        }());
      });
    }
    return _translatedFlyingStream!;
  }

  LiveMessage _formatTranslatedFlying(LiveMessage msg, String translated, TranslationPreferences prefs) {
    final text = switch (prefs.danmakuDisplayMode) {
      TranslationDisplayMode.sourceOnly => msg.message,
      TranslationDisplayMode.targetOnly => translated,
      TranslationDisplayMode.bilingual =>
        prefs.effectiveDanmakuTargetOnTop ? '$translated\n${msg.message}' : '${msg.message}\n$translated',
    };
    if (text == msg.message) return msg;
    return LiveMessage(
      type: msg.type,
      userName: msg.userName,
      userId: msg.userId,
      message: text,
      color: msg.color,
      data: msg.data,
      userLevel: msg.userLevel,
      fansLevel: msg.fansLevel,
      userLevelValue: msg.userLevelValue,
      fansLevelValue: msg.fansLevelValue,
      suspectedAutomated: msg.suspectedAutomated,
      fansName: msg.fansName,
      fansColors: msg.fansColors,
      isLocal: msg.isLocal,
      messageId: msg.messageId,
      sentAt: msg.sentAt,
      style: msg.style,
      replayed: msg.replayed,
      lateLiveDelivery: msg.lateLiveDelivery,
      emotes: msg.emotes,
      sourceRoomId: msg.sourceRoomId,
      nameColor: msg.nameColor,
      badges: msg.badges,
    );
  }

  /// The flying danmaku, kept inside the picture: they enter from beyond its
  /// right edge, which in the wide room is the chat column. They stand while
  /// the video does not play (U.2h c10; paused, as "暂停时的弹幕" says, B02 c3)
  /// and move at the danmaku frame rate as a whole fraction of the
  /// display's (c3).
  Widget _danmaku({
    required DanmakuLook look,
    required bool visible,
    required _FpsSettings fps,
    required String pausedBehavior,
    required int maxVisible,
    double topClearance = 0,
    bool stacked = false,
  }) => ClipRect(
    child: RepaintBoundary(
      child: ValueListenableBuilder<DisplayModeInfo?>(
        valueListenable: DisplayMode.info,
        builder: (context, display, _) {
          // The multi-view cells ask the same rule (N01.2 c2).
          final rate = danmakuFrameRate(
            automatic: fps.automatic,
            configured: fps.configured,
            mode: fps.mode,
            display: display,
          );
          return StreamBuilder<PlaybackState>(
            stream: _room.session.states,
            initialData: _room.session.state,
            builder: (context, snapshot) {
              final running = danmakuRunning((snapshot.data ?? _room.session.state).status, pausedBehavior);
              final translationHost = ref.watch(translationHostProvider);
              return ListenableSelector<(bool, TranslationDisplayMode, bool)>(
                listenable: translationHost,
                selector: () => (
                  translationHost.preferences.enabled,
                  translationHost.preferences.danmakuDisplayMode,
                  translationHost.preferences.effectiveDanmakuTargetOnTop,
                ),
                builder: (context, _, _) => StyledDanmakuOverlay(
                  key: _flying,
                  legacyStacked: stacked,
                  messages: _flyingStreamFor(translationHost),
                  markedUserColor: watchMarkedVideoUsers(ref, _room.room.platform, Theme.of(context).colorScheme),
                  retractions: _room.retractions,
                  look: look,
                  visible: visible,
                  // D05.2: "同屏最大弹幕条数" (3.x's 48 by default).
                  maxVisible: maxVisible,
                  fps: rate.fps,
                  refreshRate: rate.refreshRate,
                  // B02 c3: paused, as "暂停时的弹幕" says.
                  running: running,
                  held: _danmakuHeld,
                  emotes: _emotes,
                  // A08.12: gifts fly clear of the bars (fullscreen, landscape).
                  giftClearance: _giftClearance(),
                  // RM-088: keep flying danmaku clear of fullscreen top bar icons.
                  topClearance: topClearance,
                ),
              );
            },
          );
        },
      ),
    ),
  );

  /// The picture behind a portrait stream (3.x: the cover, else the
  /// avatar; JD Live's blurred frame first, A07.16).
  String get _cover => roomBackdropOf(_room.room);

  /// The picture as [PicturePresentation] says.
  Widget _picture(BoxFit fit, {required bool zoom}) {
    Widget transformed(Widget child) => zoom ? VideoZoomView(controller: _zoom, child: child) : child;
    final presentation = widget.presentation;
    // F.1a: the screen stays on while it plays only with "屏幕常亮" on.
    final keepOn = watchSetting(ref, Settings.enableScreenKeepOn);
    if (presentation == PicturePresentation.plain) {
      return transformed(
        LiveVideoView(
          key: _video,
          session: _room.session,
          mirrored: watchSetting(ref, Settings.videoMirror),
          fit: fit,
          keepScreenOn: keepOn,
          alignment: widget.alignment,
        ),
      );
    }
    final mode = presentation == PicturePresentation.ambient
        ? PortraitDisplayMode.ambient
        : PortraitDisplayMode.of(watchSetting(ref, Settings.portraitFullscreenDisplayMode));
    final video = transformed(
      LiveVideoView(
        key: _video,
        session: _room.session,
        mirrored: watchSetting(ref, Settings.videoMirror),
        fit: mode == PortraitDisplayMode.cover ? BoxFit.cover : BoxFit.contain,
        // The ambient background shows around the picture.
        fill: OnVideoColors.clear,
        keepScreenOn: keepOn,
        alignment: widget.alignment,
      ),
    );
    return Stack(
      key: ValueKey('live-play-picture-${mode.name}'),
      fit: StackFit.expand,
      children: [
        if (mode == PortraitDisplayMode.ambient || mode == PortraitDisplayMode.balanced) AmbientBackdrop(cover: _cover),
        if (mode == PortraitDisplayMode.balanced)
          LayoutBuilder(
            builder: (context, constraints) => ClipRect(
              child: Transform.scale(
                scale: balancedScale(
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  aspectRatio: _room.session.state.expectedAspectRatio ?? 9 / 16,
                ),
                child: video,
              ),
            ),
          )
        else
          video,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fit = videoFits[watchSetting(ref, Settings.videoFitIndex).clamp(0, videoFits.length - 1)];
    final pip = widget.pip;
    final hidden = watchSetting(ref, Settings.hideDanmaku);
    final display = watchSetting(ref, Settings.enableDanmakuDisplay);
    final showDanmaku = display && !hidden && (!pip || watchSetting(ref, Settings.enablePipDanmaku));
    final portraitDanmaku = watchSetting(ref, Settings.portraitDanmakuMode);
    final portraitChatLayout = watchSetting(ref, Settings.portraitFullscreenDanmakuLayout);
    final look = danmakuLookOf(ref);
    final fps = (
      automatic: watchSetting(ref, Settings.danmakuAutoFps),
      configured: watchSetting(ref, Settings.danmakuFps),
      mode: watchSetting(ref, Settings.refreshRateMode),
    );
    final longPress = showDanmaku && watchSetting(ref, Settings.enableDanmakuLongPressInteraction);
    final longPressSwitch =
        watchSetting(ref, Settings.livePlayLongPressSwitchRoom) && !pip && !_locked && !_room.isArchive;
    final edgeSwitch =
        watchSetting(ref, Settings.livePlayRightEdgeSwitchRoom) &&
        widget.platform.mobile &&
        !pip &&
        !_locked &&
        !_room.isArchive;
    final rewind = watchSetting(ref, Settings.livePlayRewind);
    final diagnostics = watchSetting(ref, Settings.showPortraitDiagnostics);
    final pausedBehavior = watchSetting(ref, Settings.danmakuPausedBehavior);
    final maxVisible = watchSetting(ref, Settings.danmakuMaxVisibleCount);
    final video = RepaintBoundary(child: _picture(fit, zoom: !pip));
    if (pip) {
      // U.2j: the same surface as the in-app floating window; the picture
      // keeps its element.
      final mini = RoomMiniScope.maybeOf(context);
      final desktop = mini?.desktop ?? false;
      return MiniPlayerSurface(
        controller: _room,
        reconnect: widget.reconnect,
        video: video,
        kind: desktop ? MiniKind.desktop : MiniKind.systemPip,
        onBackToRoom: mini == null ? null : () => unawaited(mini.backToRoom()),
        onClose: mini == null ? null : () => unawaited(mini.close()),
        pinned: watchSetting(ref, Settings.windowsPipAlwaysOnTop),
        canPin: mini?.canPin ?? false,
        onPin: mini == null ? null : () => unawaited(mini.togglePin()),
        onDragStart: desktop ? (_) => unawaited(DesktopWindow.startDragging()) : null,
      );
    }
    // A07.24: picture-in-picture grows out of where the picture is.
    RoomMiniScope.maybeOf(context)?.attachPicture(context);
    final arrangement = widget.arrangement;
    final portraitRows = arrangement == ControlsArrangement.portraitFullscreen;
    final lockable = arrangement != ControlsArrangement.inline;
    final actions = PlayerBarActions(
      controller: _room,
      arrangement: arrangement,
      display: widget.display,
      platform: widget.platform,
      orientation: widget.orientation,
      showDanmaku: showDanmaku,
      portraitStream: widget.portraitStream,
      pipSupported: _pipSupported,
      onBack: widget.onBack,
      onToggleFullscreen: widget.onToggleFullscreen,
      onPip: () => unawaited(_enterPip()),
      onInteract: _scheduleHide,
      onMenu: _onMenu,
      onWindowFullscreen: widget.onWindowFullscreen,
      wide: widget.wide,
      onTitle: widget.onTitle,
      pickersInBar: widget.pickersInBar,
      overPanel: widget.overlayBottom > 0,
    );
    final padding = MediaQuery.paddingOf(context);
    final badgeTop = switch (arrangement) {
      ControlsArrangement.inline => 10.0,
      ControlsArrangement.landscape || ControlsArrangement.portraitFullscreen => padding.top + controlBarHeight + 8,
    };
    var bottomBar = PlayerBottomBar(actions: actions) as Widget;
    if (_room.isArchive && MediaQuery.navigationModeOf(context) == NavigationMode.directional) {
      bottomBar = FocusScope(
        node: _replayControls,
        onFocusChange: (_) => _scheduleHide(),
        child: ReplayControlFocusScope(child: bottomBar),
      );
    }
    if (portraitRows && widget.onSwipeUp != null) {
      bottomBar = _SwipeUpRegion(onSwipeUp: widget.onSwipeUp!, child: bottomBar);
    }
    // The status of the picture (loading, offline, reconnecting, ...): one
    // layer over the visible part of the picture (U.2g).
    final status = ListenableSelector<(RoomStage, Object?, LiveStatus, LiveRestriction, String, bool, int, bool)>(
      listenable: _statusSources,
      selector: () {
        final room = _room.room;
        return (
          _room.stage,
          _room.failure,
          room.effectiveLiveStatus,
          room.effectiveRestriction,
          room.cover,
          widget.reconnect.reconnecting,
          widget.reconnect.attempts,
          _room.audioOnly,
        );
      },
      builder: (context, _, _) => StreamBuilder<PlaybackState>(
        stream: _room.session.states,
        initialData: _room.session.state,
        builder: (context, snapshot) => RoomStatusLayer(
          controller: _room,
          playback: snapshot.data ?? _room.session.state,
          reconnect: widget.reconnect,
        ),
      ),
    );
    final overlay = LayoutBuilder(
      builder: (context, picture) {
        final previewBudget =
            (picture.maxHeight -
                    padding.vertical -
                    controlBarHeight * 2 -
                    48 -
                    (arrangement != ControlsArrangement.inline || widget.replayActionsInBar ? 48 : 0))
                .clamp(28.0, 128.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            // The status layer sits inside the gestures: its views take taps
            // (their buttons), and a drag over them still reaches the gestures,
            // so a room still loading or off the air can be swiped past (U.2b2).
            PlayerGestureLayer(
              controller: _room,
              enabled: !_locked,
              onSwipeUp: portraitRows ? widget.onSwipeUp : null,
              swipe: portraitRows ? widget.swipe : null,
              child: ReplaySeekGestureLayer(
                scrub: _replayScrub,
                enabled: !_locked && _panels?.value == null,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Only the picture takes the double tap; a tap acts at once
                    // and a second one takes it back (B09 c1, [_onTap]). A screen
                    // reader names it and says what a tap does (A05.1).
                    Semantics(
                      container: true,
                      label: i18n('live_play_picture'),
                      onTapHint: i18n('live_play_picture_tap_hint'),
                      // V01.3 (D03.4): raw pointers, outside the gesture arena, so
                      // pinning a danmaku never takes a tap, a long press or a drag.
                      child: Listener(
                        onPointerDown: _onPointerDown,
                        onPointerMove: _onPointerMove,
                        onPointerUp: _onPointerEnd,
                        onPointerCancel: _onPointerEnd,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (details) {
                            _tapAt = details.globalPosition;
                            _tapHit = _danmakuAt(details.globalPosition, longPress: false);
                          },
                          onTap: _onTap,
                          onSecondaryTapUp: widget.platform.desktop ? _onSecondaryTap : null,
                          onSecondaryTapCancel: widget.platform.desktop ? _cancelSecondary : null,
                          onTertiaryTapUp: widget.platform.platform == TargetPlatform.windows ? _onMiddleTap : null,
                          onTertiaryTapCancel: widget.platform.platform == TargetPlatform.windows
                              ? _cancelMiddle
                              : null,
                          // An explicit danmaku hit owns the long press. Only a
                          // blank part of an unlocked live picture can switch rooms.
                          onLongPressStart: longPress || longPressSwitch
                              ? (details) {
                                  final hit = longPress ? _danmakuAt(details.globalPosition, longPress: true) : null;
                                  if (hit != null) {
                                    unawaited(_openMessage(hit));
                                  } else if (longPressSwitch) {
                                    RoomPanelScope.maybeOf(context)?.open(RoomPanelKind.switchRoom);
                                  }
                                }
                              : null,
                          child: RoomSwitchEdgeGesture(
                            enabled: edgeSwitch,
                            onOpen: () => RoomPanelScope.maybeOf(context)?.open(RoomPanelKind.switchRoom),
                            child: _zoomGestures(
                              Stack(
                                fit: StackFit.expand,
                                children: [
                                  // E5 audio only, and A07.20 a stream without a real
                                  // picture (a placeholder track, a voice platform): the
                                  // room's cover over the picture, which keeps decoding.
                                  StreamBuilder<PlaybackState>(
                                    stream: _room.session.states,
                                    initialData: _room.session.state,
                                    builder: (context, snapshot) {
                                      final playback = snapshot.data ?? _room.session.state;
                                      return ListenableSelector<bool>(
                                        listenable: _room,
                                        selector: () => _room.audioOnly,
                                        builder: (context, audioOnly, _) {
                                          final voice =
                                              !audioOnly &&
                                              pictureIsPlaceholder(playback, voiceLive: _room.site.isVoiceLive);
                                          if (!audioOnly && !voice) return const SizedBox.shrink();
                                          return IgnorePointer(
                                            // B-9: "纯音频已暂停" under the play mark.
                                            child: AudioOnlyCover(
                                              room: _room.room,
                                              paused: playback.status == PlaybackStatus.paused,
                                              voiceLive: voice,
                                            ),
                                          );
                                        },
                                      );
                                    },
                                  ),
                                  _danmaku(
                                    look: widget.portraitStream ? _portraitLook(look, portraitDanmaku) : look,
                                    visible: showDanmaku && !(widget.portraitStream && portraitDanmaku == 'hidden'),
                                    fps: fps,
                                    pausedBehavior: pausedBehavior,
                                    maxVisible: maxVisible,
                                    // Keep flying danmaku clear of visible top-bar icons in BOTH
                                    // fullscreen and inline modes (fixes inline overlap with [🎧][📺][⧉]).
                                    topClearance: _controls && !_locked && pictureHasControls(_room.stage)
                                        ? (_inline ? controlBarHeight : padding.top + controlBarHeight + 4)
                                        : 0,
                                    stacked: portraitRows && portraitChatLayout == 'stacked',
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    status,
                  ],
                ),
              ),
            ),
            if (!pip && !_locked)
              PlaybackHud(
                telemetry: _room.telemetry,
                controls: _controls,
                clearance: _giftClearance(),
                fullscreen: !_inline,
                phone: widget.platform.mobile,
                compactHeader: arrangement == ControlsArrangement.landscape && !_inline,
                compactLeading: PlayerStatusMeasure(onWidth: _statusWidth.reportBattery, child: const PlayerBattery()),
              ),
            // U.2k c9: the local gift banner, on its own layer in the middle of
            // the picture, clear of the bars (D08.4).
            if (LocalRoomScope.maybeOf(context) case final local?)
              LocalGiftLayer(session: local, fullscreen: !_inline, clearance: _bannerClearance()),
            // RM-026 & RM-035 / Sheet 15 & 22: unified Top-Left vertical badge
            // stack (Column spacing: 6) holding RecordingBadge, CatchupBadge,
            // and PortraitDiagnosticsBadge — 0 coordinate collision!
            Positioned(
              left: 16 + (_inline ? 0 : padding.left),
              top: (!_controls || _locked)
                  ? 10 + (_inline ? 0 : padding.top)
                  : (arrangement == ControlsArrangement.inline ? 52 : badgeTop),
              child: Column(
                key: const ValueKey('live-play-top-left-badges'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  if (!_controls || _locked)
                    IgnorePointer(
                      child: KeyedSubtree(
                        key: const ValueKey('live-play-recording-corner'),
                        child: RoomRecordingBadge(room: _room.room, compact: true),
                      ),
                    )
                  else if (arrangement != ControlsArrangement.inline)
                    RoomRecordingBadge(
                      room: _room.room,
                      showsRecording: arrangement != ControlsArrangement.landscape || _room.site.id == SiteIds.iptv,
                      tapKey: const ValueKey('live-play-recording-mark'),
                      onTap: () => RoomPanelScope.maybeOf(context)?.open(RoomPanelKind.record),
                    ),
                  CatchupBadge(controller: _room, onOpenGuide: widget.onOpenGuide),
                  if (diagnostics) PortraitDiagnosticsBadge(session: _room.session, orientation: widget.orientation),
                ],
              ),
            ),
            // RM-025, RM-030 & RM-051 / Sheet 15 & 22: unified Top-Right
            // dark-scrim stack holding ZoomReset (inline + fullscreen),
            // ChatList, and SuperChat (fullscreen) — 0 coordinate collision!
            if (!pip && !_locked && _controls)
              Positioned(
                right: 16 + (_inline ? 0 : padding.right),
                top: _inline ? controlBarHeight : badgeTop,
                child: Row(
                  key: const ValueKey('live-play-top-right-badges'),
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    VideoZoomResetButton(controller: _zoom),
                    if (!_inline && look.listEnabled)
                      Material(
                        color: OnVideoColors.scrim,
                        shape: const CircleBorder(side: BorderSide(color: OnVideoColors.borderSubtle)),
                        child: VideoIconButton(
                          key: const ValueKey('fullscreen-chat-list'),
                          tooltip: i18n('danmaku_style_open_list'),
                          icon: const Icon(AppIcons.chatColumn, color: OnVideoColors.foreground),
                          onPressed: () => unawaited(_showChatList()),
                        ),
                      ),
                    if (!_inline) FullscreenSuperChatButton(controller: _room),
                  ],
                ),
              ),
            RepaintBoundary(
              child: AnimatedOpacity(
                opacity: _controls ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !_controls || _controlsSettling,
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: IconTheme(
                      data: OnVideoColors.icons,
                      // U.2g c5, c6: no bars while nothing plays (the state's
                      // buttons are the way on); fullscreen keeps a reduced top
                      // bar to leave it.
                      child: ListenableSelector<bool>(
                        listenable: _room,
                        selector: () => pictureHasControls(_room.stage),
                        builder: (context, controls, _) => Stack(
                          fit: StackFit.expand,
                          children: [
                            // RM-018 / Sheet 15: while locked, tapping reveals
                            // a clean left:16 aligned status pill alongside
                            // LockButton that auto-fades after 3 s.
                            if (_locked && !_inline)
                              Positioned(
                                left: 16 + padding.left,
                                top: 12 + padding.top,
                                child: Row(
                                  key: const ValueKey('live-play-locked-status'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const PlayerBattery(),
                                    const SizedBox(width: 6),
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: OnVideoColors.scrim,
                                        border: Border.all(color: OnVideoColors.borderSubtle),
                                        borderRadius: AppRadii.xs,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        child: PlayerClock(
                                          style: Theme.of(context).textTheme.labelSmall?.emphasis.tabular.copyWith(
                                            fontSize: batteryFontSize,
                                            color: OnVideoColors.foreground,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            // The bars on the edges: on a picture lower than the
                            // two (a 16:9 picture under 285 wide) their shades
                            // overlap instead of overflowing (B09 c3).
                            if (!_locked && (controls || arrangement != ControlsArrangement.inline))
                              Positioned(
                                left: 0,
                                top: 0,
                                right: 0,
                                child: PlayerTopBar(
                                  actions: controls ? actions : actions.reducedCopy(),
                                  showStatus: _controls && !_locked,
                                  statusWidth: _statusWidth,
                                ),
                              ),
                            if (!_locked && controls) Positioned(left: 0, right: 0, bottom: 0, child: bottomBar),
                            if (!_locked && controls && _room.isArchive)
                              Positioned(
                                left: padding.left,
                                right: padding.right,
                                bottom: padding.bottom + controlBarHeight,
                                child: RoomReplayTransport(
                                  controller: _room,
                                  immersive: arrangement != ControlsArrangement.inline || widget.replayActionsInBar,
                                  onInteract: _touch,
                                  scrub: _replayScrub,
                                  maxPreviewHeight: previewBudget,
                                ),
                              ),
                            if (!_locked && controls && !_room.isArchive && rewind)
                              Positioned(
                                left: padding.left,
                                right: padding.right,
                                bottom: padding.bottom + controlBarHeight,
                                child: RoomLiveRewindBar(
                                  key: ValueKey('live-rewind-${_room.room.identityKey}'),
                                  session: _room.session,
                                  onInteract: _touch,
                                ),
                              ),
                            if (!_locked && widget.edge != null)
                              Positioned(right: 0, top: 0, bottom: 0, child: Center(child: widget.edge)),
                            // B-4: while locked the unlock button stays whatever
                            // the room does (off the air, failed), or nothing
                            // on screen could unlock it.
                            if (lockable && (controls || _locked))
                              Positioned(
                                right: 20 + padding.right,
                                top: 0,
                                bottom: 0,
                                child: Center(
                                  child: LockButton(locked: _locked, onPressed: _toggleLock),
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
            if (portraitRows && widget.entryHint && _hintEpoch > 0)
              PortraitEntryHint(key: ValueKey('hint-$_hintEpoch'), bottom: padding.bottom + controlBarHeight + 16),
          ],
        );
      },
    );
    final (topBarH, bottomBarH) = _bars();
    final isDouyinVertical = widget.display == RoomDisplay.portraitFullscreen && _room.site.id == SiteIds.douyin;
    final captionLayoutKey = switch (widget.display) {
      RoomDisplay.inline => 'inline',
      RoomDisplay.portraitFullscreen => isDouyinVertical ? 'douyinVertical' : 'portraitFullscreen',
      RoomDisplay.fullscreen || RoomDisplay.windowFullscreen => 'landscape',
    };
    return ColoredBox(
      color: OnVideoColors.ground,
      child: MouseRegion(
        onHover: (_) => _touch(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            video,
            Positioned(left: 0, top: 0, right: 0, bottom: widget.overlayBottom, child: overlay),
            if (!widget.pip)
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                bottom: widget.overlayBottom,
                child: ListenableSelector<bool>(
                  listenable: _statusSources,
                  selector: () => widget.reconnect.reconnecting || !pictureHasControls(_room.stage),
                  builder: (context, suppressed, _) => RoomCaptionLayer(
                    layoutKey: captionLayoutKey,
                    isDouyinVertical: isDouyinVertical,
                    controlsVisible: _controls,
                    locked: _locked,
                    suppressed: suppressed,
                    topObstruction: _controls && !_locked ? topBarH : 0,
                    bottomObstruction: _controls && !_locked ? bottomBarH : 0,
                    onOpenTranscript: () => unawaited(showTranscriptDrawerSheet(context)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// [look] for a portrait stream (3.x `PortraitDanmakuMode`): the upper
/// quarter, or a smaller font over half the picture.
DanmakuLook _portraitLook(DanmakuLook look, String mode) => switch (mode) {
  'upperQuarter' => look.copyWith(area: look.area.clamp(0, 0.25).toDouble()),
  'reduced' => look.copyWith(
    fontSize: (look.fontSize * 0.85).roundToDouble(),
    area: look.area.clamp(0, 0.5).toDouble(),
  ),
  _ => look,
};

/// The danmaku frame-rate settings (F.2a).
typedef _FpsSettings = ({bool automatic, int configured, String mode});

/// Whether a tap at [local] on the picture may hit a flying danmaku (3.x
/// `shouldHandleVideoSurfaceTap`): while the controls show, not within
/// [top] of the top or [bottom] of the bottom, where the bars are.
@visibleForTesting
bool danmakuTapAllowed({
  required Offset local,
  required Size size,
  required bool controlsVisible,
  required double top,
  required double bottom,
}) {
  if (!controlsVisible || size.height <= 0) return true;
  final half = size.height / 2;
  return local.dy > top.clamp(0, half) && local.dy < size.height - bottom.clamp(0, half);
}

/// The portrait fullscreen's bottom bars also take the upward swipe back to
/// the panel (3.x `PortraitFullscreenRestoreGestureRegion`); their buttons
/// still take taps.
class _SwipeUpRegion extends StatefulWidget {
  const new({required this.onSwipeUp, required this.child});

  final VoidCallback onSwipeUp;
  final Widget child;

  @override
  State<_SwipeUpRegion> createState() => _SwipeUpRegionState();
}

class _SwipeUpRegionState extends State<_SwipeUpRegion> {
  double _upward = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onVerticalDragStart: (_) => _upward = 0,
    onVerticalDragUpdate: (details) => _upward = (_upward - details.delta.dy).clamp(0.0, double.infinity),
    onVerticalDragEnd: (details) {
      final restore = swipeRestoresPanel(upward: _upward, velocity: details.primaryVelocity ?? 0);
      _upward = 0;
      if (restore) widget.onSwipeUp();
    },
    child: widget.child,
  );
}
