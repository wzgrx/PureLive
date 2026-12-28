import 'dart:async';
import 'dart:math' as math;

import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/portrait_chat_overlay.dart';

/// Shared on-picture styles, fed by one already filtered room stream.
class StyledDanmakuOverlay extends StatefulWidget {
  /// Keeps every renderer option and the original exclusive portrait mode.
  const new({
    required this.messages,
    required this.retractions,
    required this.look,
    this.visible = true,
    this.maxVisible = 48,
    this.fps,
    this.refreshRate,
    this.color,
    this.running = true,
    this.held = false,
    this.emotes = EmoteTable.empty,
    this.giftClearance = EdgeInsets.zero,
    this.topClearance = 0,
    this.markedUserColor,
    this.legacyStacked = false,
    super.key,
  });

  /// Existing room's filtered messages, without another connection.
  final Stream<LiveMessage> messages;

  /// Moderation of that same room.
  final Stream<LiveRetraction> retractions;

  /// Shared font, appearance and independent style switches.
  final DanmakuLook look;

  /// The existing master visibility gate.
  final bool visible;

  /// Existing renderer density limit; recent rows remain capped at six.
  final int maxVisible;

  /// Existing frame-rate cap.
  final int? fps;

  /// Display rate used by the renderer.
  final double? refreshRate;

  /// Optional mini-window colour override.
  final Color? color;

  /// Existing playback pause policy.
  final bool running;

  /// A message action sheet holds all styles together.
  final bool held;

  /// Existing platform emote table.
  final EmoteTable emotes;

  /// Safe area occupied by controls and gifts.
  final EdgeInsets giftClearance;

  /// Additional top clearance keeping flying danmaku below visible top controls (RM-088).
  final double topClearance;

  /// Shared cached marked-user presentation.
  final Color? Function(LiveMessage message)? markedUserColor;

  /// Original portrait list remains exclusive, at eight seconds and six rows.
  final bool legacyStacked;

  @override
  State<StyledDanmakuOverlay> createState() => StyledDanmakuOverlayState();
}

/// Merges hit testing into the player's existing gesture arena.
class StyledDanmakuOverlayState extends State<StyledDanmakuOverlay> implements DanmakuHitTarget {
  final _renderer = GlobalKey<DanmakuOverlayState>();
  final _list = GlobalKey<PortraitChatOverlayState>();
  late StreamController<LiveMessage> _messages;
  late Stream<LiveMessage> _messagesStream;
  late StreamController<LiveRetraction> _retractions;
  late Stream<LiveRetraction> _retractionsStream;
  StreamSubscription<LiveMessage>? _messageSubscription;
  StreamSubscription<LiveRetraction>? _retractionSubscription;
  int _messageGeneration = 0;
  int _retractionGeneration = 0;
  DanmakuHitTarget? _pinned;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  void _connect() {
    _connectMessages();
    _connectRetractions();
  }

  void _connectMessages() {
    final generation = ++_messageGeneration;
    _messages = StreamController<LiveMessage>.broadcast(sync: true);
    _messagesStream = _messages.stream;
    _messageSubscription = widget.messages.listen((message) {
      if (mounted && generation == _messageGeneration) _messages.add(message);
    });
  }

  void _connectRetractions() {
    final generation = ++_retractionGeneration;
    _retractions = StreamController<LiveRetraction>.broadcast(sync: true);
    _retractionsStream = _retractions.stream;
    _retractionSubscription = widget.retractions.listen((event) {
      if (mounted && generation == _retractionGeneration) _retractions.add(event);
    });
  }

  void _disconnectMessages() {
    ++_messageGeneration;
    unawaited(_messageSubscription?.cancel());
    unawaited(_messages.close());
    _pinned = null;
  }

  void _disconnectRetractions() {
    ++_retractionGeneration;
    unawaited(_retractionSubscription?.cancel());
    unawaited(_retractions.close());
    _pinned = null;
  }

  @override
  void didUpdateWidget(StyledDanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.messages != oldWidget.messages) {
      _disconnectMessages();
      _connectMessages();
    }
    if (widget.retractions != oldWidget.retractions) {
      _disconnectRetractions();
      _connectRetractions();
    }
  }

  Iterable<(DanmakuHitTarget, BuildContext)> get _targets sync* {
    if (_list.currentState case final state?) {
      if (_list.currentContext case final child?) yield (state, child);
    }
    if (_renderer.currentState case final state?) {
      if (_renderer.currentContext case final child?) yield (state, child);
    }
  }

  (DanmakuHitTarget, Offset)? _hit(Offset position) {
    if (!widget.visible || widget.look.opacity <= 0) return null;
    final root = context.findRenderObject();
    if (root is! RenderBox || !root.attached) return null;
    final global = root.localToGlobal(position);
    for (final (target, child) in _targets) {
      final box = child.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final local = box.globalToLocal(global);
      if (target.messageAt(local) != null) return (target, local);
    }
    return null;
  }

  @override
  LiveMessage? messageAt(Offset position) {
    final hit = _hit(position);
    return hit?.$1.messageAt(hit.$2);
  }

  @override
  LiveMessage? pinAt(Offset position) {
    unpin();
    final hit = _hit(position);
    if (hit == null) return null;
    _pinned = hit.$1;
    return hit.$1.pinAt(hit.$2);
  }

  @override
  void unpin() {
    final pinned = _pinned;
    _pinned = null;
    if (pinned != null && _targets.any((entry) => identical(entry.$1, pinned))) pinned.unpin();
  }

  @override
  void dispose() {
    _disconnectMessages();
    _disconnectRetractions();
    super.dispose();
  }

  Widget _recent({required bool legacy}) => PortraitChatOverlay(
    key: _list,
    messages: _messagesStream,
    retractions: _retractionsStream,
    look: widget.look,
    visible: widget.visible,
    running: widget.running,
    held: widget.held,
    maxVisible: math.min(widget.maxVisible, legacy ? 6 : widget.look.listRows.clamp(1, 6)),
    lifetime: Duration(seconds: legacy ? 8 : widget.look.fixedSeconds.clamp(3, 15)),
    clearance: widget.topClearance > widget.giftClearance.top
        ? widget.giftClearance.copyWith(top: widget.topClearance)
        : widget.giftClearance,
    color: widget.color,
    emotes: widget.emotes,
    markedUserColor: widget.markedUserColor,
  );

  @override
  Widget build(BuildContext context) {
    if (widget.legacyStacked) return _recent(legacy: true);
    return LayoutBuilder(
      builder: (context, bounds) {
        var clearance = widget.giftClearance;
        if (widget.look.listEnabled && widget.maxVisible > 0) {
          final padding = MediaQuery.paddingOf(context);
          final bottom = math.max(padding.bottom, clearance.bottom) + widget.look.bottomMargin + 12;
          final available = math.max(0, bounds.maxHeight - bottom - math.max(padding.top, clearance.top));
          final height = math.min(
            available,
            math.min(320, bounds.maxHeight * math.min(.36, widget.look.area.clamp(0.0, 1.0))),
          );
          // Fixed messages and gifts stay above the list rather than covering
          // its most recent row. The default (list off) is byte-for-byte policy.
          clearance = clearance.copyWith(bottom: math.max(padding.bottom, clearance.bottom) + height + 12);
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            DanmakuOverlay(
              key: _renderer,
              messages: _messagesStream,
              retractions: _retractionsStream,
              look: widget.look,
              visible: widget.visible,
              maxVisible: widget.maxVisible,
              fps: widget.fps,
              refreshRate: widget.refreshRate,
              color: widget.color,
              running: widget.running,
              held: widget.held,
              emotes: widget.emotes,
              giftClearance: clearance,
              topClearance: widget.topClearance,
              markedUserColor: widget.markedUserColor,
            ),
            if (widget.look.listEnabled) _recent(legacy: false),
          ],
        );
      },
    );
  }
}
