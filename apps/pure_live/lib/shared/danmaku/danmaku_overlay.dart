import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/scheduler.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/gift_words.dart';
import 'package:pure_live/shared/images.dart';

/// How the flying danmaku look (3.x's danmaku settings).
@immutable
final class DanmakuLook {
  /// Creates a look.
  const new({
    this.fontSize = 16,
    this.fontWeight = 500,
    this.speed = 120,
    this.opacity = 1,
    this.area = 1,
    this.topMargin = 0,
    this.bottomMargin = 0,
    this.stroke = true,
    this.strokeWidth = 1.5,
    this.laneHeight,
    this.fontFamily,
    this.textOnly = false,
  });

  /// Font size.
  final double fontSize;

  /// Font weight, 100–900.
  final int fontWeight;

  /// Speed in logical pixels per second.
  final double speed;

  /// Opacity 0–1.
  final double opacity;

  /// Share of the height the lanes may use, 0–1.
  final double area;

  /// Pixels kept free at the top.
  final double topMargin;

  /// Pixels kept free at the bottom.
  final double bottomMargin;

  /// Whether text has an outline.
  final bool stroke;

  /// Outline width.
  final double strokeWidth;

  /// The height of a lane the mini windows give (U.2j); null is 3.x's
  /// ([lane]).
  final double? laneHeight;

  /// The font (a downloaded font's id, M12.4); null for the system's.
  final String? fontFamily;

  /// 3.x's "纯文字模式": emoticons are left out.
  final bool textOnly;

  /// The height of a lane: [laneHeight], else 3.x's 1.55 × the font size
  /// (24–64) and at least the font size + 10 (`track_manager.dart:14`).
  double get lane => laneHeight ?? math.max(math.max(24, fontSize * 1.55), fontSize + 10);

  /// The height of an emoticon (3.x: 1.3 × the font size, 16–48).
  double get emoteSize => (fontSize * 1.3).clamp(16, 48).toDouble();

  /// A copy with [fontSize] and [area] replaced (a portrait stream's modes).
  DanmakuLook copyWith({double? fontSize, double? area}) => DanmakuLook(
    fontSize: fontSize ?? this.fontSize,
    fontWeight: fontWeight,
    speed: speed,
    opacity: opacity,
    area: area ?? this.area,
    topMargin: topMargin,
    bottomMargin: bottomMargin,
    stroke: stroke,
    strokeWidth: strokeWidth,
    laneHeight: laneHeight,
    fontFamily: fontFamily,
    textOnly: textOnly,
  );

  @override
  bool operator ==(Object other) =>
      other is DanmakuLook &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.speed == speed &&
      other.opacity == opacity &&
      other.area == area &&
      other.topMargin == topMargin &&
      other.bottomMargin == bottomMargin &&
      other.stroke == stroke &&
      other.strokeWidth == strokeWidth &&
      other.laneHeight == laneHeight &&
      other.fontFamily == fontFamily &&
      other.textOnly == textOnly;

  @override
  int get hashCode => Object.hash(
    fontSize,
    fontWeight,
    speed,
    opacity,
    area,
    topMargin,
    bottomMargin,
    stroke,
    strokeWidth,
    laneHeight,
    fontFamily,
    textOnly,
  );
}

/// How many display refreshes pass between two paintings of the danmaku
/// (U.2h c3): the frame-rate [cap] as a whole fraction of the [refreshRate],
/// the largest one not above the cap (144 Hz with a cap of 60 paints every
/// third refresh, 48 times a second; 120 Hz every second one). Steps stay
/// even, where 3.x's cap of 60 on 90 or 144 Hz alternated one and two
/// refreshes. No cap paints every refresh.
int danmakuFrameDivisor({required double refreshRate, int? cap}) {
  if (cap == null || cap <= 0 || refreshRate <= 0) return 1;
  // A display that reports 120.3 Hz is still 120.
  return math.max(1, (refreshRate / cap - 0.02).ceil());
}

/// Danmaku flying over the video, right to left in lanes
/// (docs/D-弹幕/D03-飞行弹幕引擎/D03.1-飞行弹幕渲染; 3.x used flame_barrage, this is a plain painter: no game engine).
///
/// Each danmaku keeps the time it entered and its own speed, and its place
/// is speed × (this frame's vsync time − that time) in microseconds, so it
/// covers the same distance per second at 60, 90, 120 or 144 Hz (a frame
/// that comes with the last one's time moves nothing, and the next one
/// moves a single step, not two: R5); a new look
/// applies to the danmaku that come next, the ones on screen fly on (c2). A
/// message is laid out once and recorded as a picture, cached by content and
/// look (c6); a frame only moves the pictures. The opacity goes into the
/// colours (c5). A message that finds no lane waits (at most 120, 5 s), four
/// enter a frame at most, [maxVisible] are on screen at most (c7; 3.x's 48,
/// the room's "同屏最大弹幕条数", D05.2). Messages arrive
/// only while [running]; a danmaku composed on this device (U.2k) always
/// enters and flies on while the video is paused (c10). One danmaku can be
/// pinned under a finger ([DanmakuOverlayState.pinAt], V01.3): it stands,
/// drawn over the others, while they fly on.
///
/// A platform's gift (A08.12, "飞行弹幕显示礼物": the room's `GiftFlights` send
/// only the valuable ones) flies in a look of its own, recorded once like
/// any message: the gift's picture (when it has loaded; the gift icon
/// until then, not recorded again) and "名字 送出 礼物 ×N" in
/// [LivePalettes.danmakuGift] with the danmaku's outline and opacity, in a
/// frame of the same gold (thicker for a precious one). It waits, counts
/// and takes lanes as the chat does, but only the lanes clear of
/// [giftClearance] (the controls' bars) while there are any; a precious
/// one stands at the top, centred, for [DanmakuOverlayState.giftHold].
class DanmakuOverlay extends StatefulWidget {
  /// Creates the overlay.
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
    super.key,
  });

  /// Messages to fly.
  final Stream<LiveMessage> messages;

  /// Messages taken back.
  final Stream<LiveRetraction> retractions;

  /// The look of the messages that enter from now on.
  final DanmakuLook look;

  /// Hidden: nothing flies and nothing waits.
  final bool visible;

  /// At most this many of the platform's messages on screen at once (3.x
  /// 48; the room's "同屏最大弹幕条数", D05.2; the mini windows' "最大同时显示数量",
  /// U.2j); null for no limit. A lower one lets the ones on screen fly out
  /// and the next ones wait; a higher one lets the waiting ones in.
  final int? maxVisible;

  /// The frame-rate cap ([danmakuFrameDivisor]); null paints every refresh.
  final int? fps;

  /// The display's refresh rate now; null reads the window's display.
  final double? refreshRate;

  /// One colour for every message instead of the platform's; null keeps
  /// theirs.
  final Color? color;

  /// The video plays: false stops the danmaku on screen and lets no new
  /// ones in, except the ones composed on this device (3.x
  /// `sendDanmaku`'s `isPlaying`).
  final bool running;

  /// A message's actions are open (c9): everything stops until they close.
  final bool held;

  /// The platform's bundled emoticons: their codes fly as pictures.
  final EmoteTable emotes;

  /// What a flying gift keeps clear of at the top and bottom (the bars of
  /// the controls over this picture, A08.12): it takes only the lanes in
  /// between, and stands below the top one; all lanes when none is left.
  final EdgeInsets giftClearance;

  @override
  State<DanmakuOverlay> createState() => DanmakuOverlayState();
}

/// The overlay's state: what is on screen, and the danmaku at a point
/// ([messageAt], c9).
abstract interface class DanmakuHitTarget {
  /// Message at the layer-local point, or null.
  LiveMessage? messageAt(Offset position);

  /// Holds the message at a point until the player releases the pointer.
  LiveMessage? pinAt(Offset position);

  /// Releases the held message.
  void unpin();
}

/// Canvas presentation and hit testing of the horizontal flying layer.
class DanmakuOverlayState extends State<DanmakuOverlay>
    with SingleTickerProviderStateMixin
    implements DanmakuHitTarget {
  /// 3.x's waiting line: at most 120 messages, none older than 5 s.
  static const int maxPending = 120;

  /// How long a message may wait for a lane.
  static const Duration maxPendingAge = Duration(seconds: 5);

  /// At most this many messages enter in one frame (a burst spreads over a
  /// few frames).
  static const int perFrame = 4;

  /// A lane takes the next message once the last one is this far in.
  static const double laneGap = 40;

  /// How long a precious gift stands at the top (A08.12, V03.5 §6.6).
  static const Duration giftHold = Duration(seconds: 4);

  late final Ticker _ticker = createTicker(_tick);
  final List<_Flying> _items = [];
  final Queue<_Waiting> _pending = Queue();
  final ValueNotifier<int> _frame = ValueNotifier(0);
  final _Pictures _pictures = _Pictures(96);
  late final _EmoteImages _images = _EmoteImages(() => scheduleMicrotask(_wake));
  StreamSubscription<LiveMessage>? _messages;
  StreamSubscription<LiveRetraction>? _retractions;
  Size _size = Size.zero;
  double _refresh = 60;

  /// The time of the platform's danmaku: it stands while the video is
  /// paused or a message is open.
  Duration _media = Duration.zero;

  /// The time of the danmaku composed here: it stands only while a message
  /// is open.
  Duration _free = Duration.zero;

  /// The ticker's time at the last frame and at the last painting.
  Duration _last = Duration.zero;
  Duration? _paintedAt;

  /// A frame came since the ticker started; the last step the clocks moved;
  /// the last frame came with the same time as the one before it (R5).
  bool _ticked = false;
  Duration _step = Duration.zero;
  bool _repeated = false;
  int _paints = 0;
  int _records = 0;
  TextStyle? _lastStyle;

  /// The danmaku pinned under a finger (D03.4), if any.
  _Flying? _pinned;

  /// Messages on screen now.
  int get flyingCount => _items.length;

  /// The danmaku pinned under a finger ([pinAt]); null for none.
  LiveMessage? get pinnedMessage => _pinned?.message;

  /// Messages waiting for a lane.
  int get pendingCount => _pending.length;

  /// How many times the layer was painted.
  @visibleForTesting
  int get paintCount => _paints;

  /// How many messages were laid out and recorded (the cache saves the rest).
  @visibleForTesting
  int get recordCount => _records;

  /// The text style of the last recorded message.
  @visibleForTesting
  TextStyle? get lastTextStyle => _lastStyle;

  /// The messages on screen and where they are now.
  @visibleForTesting
  List<(LiveMessage, Rect)> get debugFlying => [
    for (final item in _items) (item.message, item.rect(_clockOf(item), _size.width)),
  ];

  /// Where [message] is now, or null when it is not on screen.
  @visibleForTesting
  Rect? rectOf(LiveMessage message) {
    for (final item in _items) {
      if (identical(item.message, message)) return item.rect(_clockOf(item), _size.width);
    }
    return null;
  }

  /// The danmaku drawn at [position] (the overlay's own coordinates), the
  /// one on top first; null for none (3.x `triggerItemAt`).
  @override
  LiveMessage? messageAt(Offset position) {
    for (final item in _items.reversed) {
      if (item.rect(_clockOf(item), _size.width).inflate(4).contains(position)) return item.message;
    }
    return null;
  }

  /// Pins the danmaku drawn at [position] (as [messageAt] finds it) where it
  /// is (docs/D-弹幕/D03-飞行弹幕引擎/D03.4-按住飞行弹幕让它停住; V01.3, upstream flame_barrage
  /// `pauseItemAt`): it neither moves nor goes until [unpin], and is drawn
  /// over the others, which fly on and may pass under it; no new danmaku
  /// enters its lane meanwhile. A danmaku pinned before is let go first.
  /// Returns the pinned message; null when none is there.
  @override
  LiveMessage? pinAt(Offset position) {
    unpin();
    for (final item in _items.reversed) {
      final now = _clockOf(item);
      if (item.rect(now, _size.width).inflate(4).contains(position)) {
        item.pin(now);
        _pinned = item;
        _frame.value++;
        return item.message;
      }
    }
    return null;
  }

  /// Lets the pinned danmaku go: it flies on from where it stood, at its
  /// speed, and its lane takes new ones again. It moves to the end of the
  /// list: the ones that passed under it are ahead of it now, and a lane's
  /// last one is the one a new danmaku must keep clear of ([_place]).
  @override
  void unpin() {
    final item = _pinned;
    if (item == null) return;
    _pinned = null;
    item.unpin(_clockOf(item));
    if (_items.remove(item)) _items.add(item);
    _frame.value++;
    _wake();
  }

  Duration _clockOf(_Flying item) => item.local ? _free : _media;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refresh = widget.refreshRate ?? View.maybeOf(context)?.display.refreshRate ?? 60;
  }

  @override
  void didUpdateWidget(DanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messages != widget.messages || oldWidget.retractions != widget.retractions) {
      unawaited(_messages?.cancel());
      unawaited(_retractions?.cancel());
      _listen();
    }
    _refresh = widget.refreshRate ?? View.maybeOf(context)?.display.refreshRate ?? 60;
    if (!widget.visible) {
      _clear();
      return;
    }
    // c10: the platform's waiting messages go with the paused video.
    if (!widget.running && oldWidget.running) _pending.removeWhere((waiting) => !waiting.local);
    if (widget.running != oldWidget.running || widget.held != oldWidget.held) {
      _paintedAt = null;
      _wake();
    }
  }

  void _listen() {
    _messages = widget.messages.listen(_add);
    _retractions = widget.retractions.listen((retraction) {
      _pending.removeWhere((waiting) => retracts(retraction, waiting.message));
      final before = _items.length;
      _items.removeWhere((item) {
        final gone = retracts(retraction, item.message);
        if (gone) {
          item.picture.release();
          if (identical(item, _pinned)) _pinned = null;
        }
        return gone;
      });
      if (_items.length != before) _frame.value++;
    });
  }

  void _clear() {
    for (final item in _items) {
      item.picture.release();
    }
    _pinned = null;
    _items.clear();
    _pending.clear();
    _frame.value++;
  }

  void _add(LiveMessage message) {
    if (!mounted || !widget.visible || message.message.trim().isEmpty) return;
    final local = message.isLocal && message.style != null;
    if (!local && (!widget.running || widget.held)) return;
    final gift = _giftTierOf(message);
    final segments = gift == null ? _segments(message) : [ChatTextSegment(message.message.trim())];
    if (segments == null) return;
    _pending.addLast(_Waiting(message, segments, _free, local: local, gift: gift));
    while (_pending.length > maxPending) {
      _pending.removeFirst();
    }
    _wake();
  }

  /// The tier of [message] when it is a platform's gift (A08.12), drawn in
  /// the gift look; null for anything else.
  static LiveGiftTier? _giftTierOf(LiveMessage message) {
    if (message.type != LiveMessageType.gift || message.isLocal) return null;
    final gift = message.gift;
    return gift == null ? null : giftShownTier(gift);
  }

  /// The pieces of [message] to draw: text and emoticons, without the
  /// emoticons in text-only mode (3.x skipped them); null when nothing is
  /// left.
  List<ChatSegment>? _segments(LiveMessage message) {
    var segments = chatSegments(message, widget.emotes);
    if (widget.look.textOnly) segments = segments.whereType<ChatTextSegment>().toList();
    final text = segments.whereType<ChatTextSegment>().map((segment) => segment.text).join();
    if (text.trim().isEmpty && !segments.any((segment) => segment is ChatEmoteSegment)) return null;
    return segments;
  }

  /// Whether the ticker has work: something moves or a message can enter.
  bool get _busy {
    if (widget.held || !widget.visible) return false;
    if (_items.any((item) => item.local || widget.running)) return true;
    return _pending.any((waiting) => (waiting.local || widget.running) && _images.ready(waiting.segments));
  }

  void _wake() {
    if (!mounted || _ticker.isActive || !_busy) return;
    _last = Duration.zero;
    _ticked = false;
    _step = Duration.zero;
    _repeated = false;
    _paintedAt = null;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    var delta = elapsed - _last;
    final repeated = _ticked && delta <= Duration.zero;
    _ticked = true;
    if (repeated) {
      // R5: with a variable refresh rate the engine clamps a time that went
      // back, so two frames can come with the same time (Flutter #190372).
      // Nothing moves in that frame (a message may still enter) ...
      delta = Duration.zero;
      _repeated = true;
    } else {
      _last = elapsed;
      if (_repeated) {
        // ... and the next one does not make up for it with a double step:
        // it moves as far as a frame did before.
        _repeated = false;
        if (_step > Duration.zero && delta > _step) delta = _step;
      }
      if (delta > Duration.zero) _step = delta;
    }
    if (!widget.held) {
      _free += delta;
      if (widget.running) _media += delta;
    }
    var changed = false;
    _items.removeWhere((item) {
      final gone = item.gone(_clockOf(item), _size.width);
      if (gone) {
        item.picture.release();
        changed = true;
      }
      return gone;
    });
    if (!widget.held && !_size.isEmpty) changed = _enter() || changed;
    final period = Duration.microsecondsPerSecond / (_refresh > 0 ? _refresh : 60);
    final interval = danmakuFrameDivisor(refreshRate: _refresh, cap: widget.fps) * period;
    final painted = _paintedAt;
    if (painted == null || (elapsed - painted).inMicroseconds >= interval - period / 2 || (changed && _items.isEmpty)) {
      _paintedAt = elapsed;
      _frame.value++;
    }
    if (!_busy) _ticker.stop();
  }

  /// Lets waiting messages in: the stale ones go, then at most [perFrame]
  /// enter, in their order.
  bool _enter() {
    _pending.removeWhere((waiting) => _free - waiting.at > maxPendingAge);
    var entered = 0;
    var lanesFull = false;
    for (final waiting in [..._pending]) {
      if (entered >= perFrame) break;
      if (!waiting.local && (lanesFull || !widget.running)) continue;
      if (!_images.ready(waiting.segments)) continue;
      final placed = waiting.local ? _placeLocal(waiting) : _place(waiting);
      if (placed) {
        _pending.remove(waiting);
        entered++;
      } else {
        lanesFull = true;
      }
    }
    return entered > 0;
  }

  bool _place(_Waiting waiting) {
    final look = widget.look;
    final remote = _items.where((item) => !item.local).length;
    if (widget.maxVisible case final limit? when remote >= limit) return false;
    final lane = look.lane;
    final top = look.topMargin.clamp(0, _size.height).toDouble();
    final usable = (_size.height * look.area.clamp(0, 1)).clamp(0, _size.height - top - look.bottomMargin).toDouble();
    final lanes = (usable / lane).floor();
    if (lanes <= 0) return false;
    final gift = waiting.gift;
    if (gift == LiveGiftTier.precious) return _placeHeld(waiting, top: top, lanes: lanes);
    // A08.12: a gift takes the lanes clear of the bars while there are any.
    var firstLane = 0;
    var lastLane = lanes - 1;
    if (gift != null) {
      final clear = widget.giftClearance;
      final from = math.max(0, ((clear.top - top) / lane).ceil());
      final until = math.min(lanes - 1, ((_size.height - clear.bottom - top) / lane).floor() - 1);
      if (from <= until) (firstLane, lastLane) = (from, until);
    }
    final now = _media;
    final width = _size.width;
    var speed = look.speed;
    // 3.x `TrackAllocator`: an empty lane first, else the one whose last
    // message is furthest in (at least [laneGap]).
    int? chosen;
    _Flying? ahead;
    var room = double.infinity;
    final pinned = _pinned;
    for (var i = firstLane; i <= lastLane; i++) {
      // D03.4: a pinned danmaku's lane waits until it flies on.
      if (pinned != null && !pinned.local && pinned.fixed == null && pinned.lane == i) continue;
      final last = _items.lastWhereOrNull((item) => item.lane == i && !item.local && item.fixed == null);
      if (last == null) {
        chosen = i;
        ahead = null;
        break;
      }
      final right = last.right(now, width);
      if (right <= width - laneGap && right < room) {
        room = right;
        chosen = i;
        ahead = last;
      }
    }
    if (chosen == null) return false;
    // 3.x `SpeedStrategy`: a faster one (the speed changed meanwhile) slows
    // down so it does not catch up with the one ahead before that leaves.
    if (ahead != null && speed > ahead.speed && room > 0) {
      speed = math.min(speed, ahead.speed * width / room);
    }
    final _Rendered picture;
    if (gift != null) {
      picture = _renderGift(waiting);
    } else {
      final color =
          widget.color ??
          Color.fromARGB(255, waiting.message.color.r, waiting.message.color.g, waiting.message.color.b);
      picture = _render(waiting.segments, _Ink.of(look, color), look.emoteSize);
    }
    final y = top + chosen * lane + (lane - picture.height) / 2;
    _items.add(_Flying(waiting.message, picture, chosen, y, speed, now));
    return true;
  }

  /// A precious gift (A08.12): it stands centred in the first free place
  /// from the top, below the top bar ([DanmakuOverlay.giftClearance]) while
  /// that leaves a place, for [giftHold]; it waits while every place is
  /// taken. The places are the lanes' height, inside the display range.
  bool _placeHeld(_Waiting waiting, {required double top, required int lanes}) {
    final lane = widget.look.lane;
    final end = top + lanes * lane;
    var start = math.max(top, widget.giftClearance.top);
    var places = ((end - start) / lane).floor();
    if (places <= 0) {
      start = top;
      places = lanes;
    }
    int? chosen;
    for (var i = 0; i < places; i++) {
      if (!_items.any((item) => !item.local && item.fixed != null && item.lane == i)) {
        chosen = i;
        break;
      }
    }
    if (chosen == null) return false;
    final picture = _renderGift(waiting);
    final y = start + chosen * lane + (lane - picture.height) / 2;
    _items.add(
      _Flying(waiting.message, picture, chosen, y, widget.look.speed, _media, fixed: LiveMessagePlacement.top),
    );
    return true;
  }

  /// A danmaku composed on this device (U.2k) flies in its own style (3.x
  /// `sendDanmaku`): size, weight, font, italic, spacing, opacity, outline
  /// colour and width, glow; scrolling at its own speed, or held at the top
  /// or bottom for its time. It always gets a place: it is what the user just
  /// sent.
  bool _placeLocal(_Waiting waiting) {
    final message = waiting.message;
    final style = message.style!;
    final look = widget.look;
    final color = Color.fromARGB(255, message.color.r, message.color.g, message.color.b);
    final picture = _render(
      waiting.segments,
      _Ink.local(style, color),
      (style.fontSize * 1.3).clamp(16, 48).toDouble(),
      opacity: style.opacity,
    );
    final height = style.fontSize * 1.4;
    final now = _free;
    final width = _size.width;
    final top = look.topMargin.clamp(0, _size.height).toDouble();
    final lanes = ((_size.height - top - look.bottomMargin) / height).floor().clamp(1, 1 << 20);
    final fixed = style.placement == LiveMessagePlacement.scroll ? null : style.placement;
    // The first free lane from its edge; the first one when all are taken.
    var lane = 0;
    for (var i = 0; i < lanes; i++) {
      final taken = _items.any(
        (item) =>
            item.local &&
            item.fixed == fixed &&
            item.lane == i &&
            (fixed != null || item.right(now, width) >= width - 16),
      );
      if (!taken) {
        lane = i;
        break;
      }
    }
    final inset = (height - picture.height) / 2;
    final y = fixed == LiveMessagePlacement.bottom
        ? _size.height - look.bottomMargin - (lane + 1) * height + inset
        : top + lane * height + inset;
    _items.add(
      _Flying(
        message,
        picture,
        lane,
        y,
        style.baseSpeed,
        now,
        local: true,
        fixed: fixed,
        stay: Duration(milliseconds: style.fixedDurationMs),
      ),
    );
    return true;
  }

  /// [segments] in [ink], laid out once and recorded (c6): from the cache
  /// when the same content was recorded in the same look.
  _Rendered _render(List<ChatSegment> segments, _Ink ink, double emoteSize, {double opacity = 1}) {
    final key = (_keyOf(segments), ink, emoteSize, opacity);
    return _pictures.take(key, () => _record(segments, ink, emoteSize, opacity));
  }

  String _keyOf(List<ChatSegment> segments) {
    if (segments case [ChatTextSegment(:final text)]) return text;
    return segments
        .map(
          (segment) => switch (segment) {
            ChatTextSegment(:final text) => text,
            ChatEmoteSegment(:final asset, :final url, :final alt) =>
              '\u0000${_images.imageOf(segment) == null ? alt : '$asset|$url'}\u0000',
          },
        )
        .join();
  }

  _Rendered _record(List<ChatSegment> segments, _Ink ink, double emoteSize, double opacity) {
    _records++;
    final style = ink.style();
    _lastStyle = style;
    final outline = ink.strokeWidth > 0 && ink.strokeColor != null
        ? ink.style(
            outline: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = ink.strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = Color(ink.strokeColor!),
          )
        : null;
    final pieces = <(TextPainter, TextPainter?)?>[];
    final images = <ui.Image?>[];
    final slots = <_AnimatedSlot>[];
    var width = 0.0;
    var textHeight = 0.0;
    var hasEmote = false;
    TextPainter layout(String text, TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    for (final segment in segments) {
      final frames = segment is ChatEmoteSegment ? _images.framesOf(segment) : null;
      // An animated emoticon is not drawn into the picture: the painter plays
      // its frames, or its first-frame clone once the cache drops them. A
      // still one is baked in as before.
      final image = frames != null && !frames.animated ? frames.first : null;
      if (frames != null && frames.animated) {
        hasEmote = true;
        slots.add(_AnimatedSlot(width, emoteSize, frames, ink.emoteAlpha, frames.first.clone()));
        pieces.add(null);
        images.add(null);
        width += _animatedWidth(frames, emoteSize);
        continue;
      }
      if (image != null) {
        hasEmote = true;
        pieces.add(null);
        images.add(image);
        width += emoteSize * image.width / math.max(1, image.height);
        continue;
      }
      // A picture that failed (or a word) shows its code, as the chat list does.
      final text = switch (segment) {
        ChatTextSegment(:final text) => text,
        ChatEmoteSegment(:final alt) => alt,
      };
      final fill = layout(text, style);
      pieces.add((fill, outline == null ? null : layout(text, outline)));
      images.add(null);
      width += fill.width;
      textHeight = math.max(textHeight, fill.height);
    }
    final height = math.max(textHeight, hasEmote ? emoteSize : 0.0);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final imagePaint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(0, 0, 0, ink.emoteAlpha);
    var x = 0.0;
    var slotIndex = 0;
    for (var i = 0; i < pieces.length; i++) {
      if (pieces[i] case (final fill, final stroke)) {
        final offset = Offset(x, (height - fill.height) / 2);
        stroke?.paint(canvas, offset);
        fill.paint(canvas, offset);
        x += fill.width;
        fill.dispose();
        stroke?.dispose();
      } else if (images[i] case final image?) {
        // A still emoticon, drawn into the picture.
        final w = emoteSize * image.width / math.max(1, image.height);
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Rect.fromLTWH(x, (height - emoteSize) / 2, w, emoteSize),
          imagePaint,
        );
        x += w;
      } else {
        // An animated one: its place is reserved; the painter draws its
        // frames, or its fallback first frame once the cache drops them.
        x += slots[slotIndex++].width;
      }
    }
    return _Rendered(recorder.endRecording(), width, height, animatedSlots: slots);
  }

  /// The width an animated [frames] takes at [emoteSize] high (its first
  /// frame; every frame of one picture is the same size).
  double _animatedWidth(_EmoteFrames frames, double emoteSize) =>
      emoteSize * frames.first.width / math.max(1, frames.first.height);

  /// A gift in the gift look (A08.12), from the cache when the same words
  /// and picture were recorded in the same look. Its picture is drawn when
  /// it has loaded (the load starts here); until then the gift icon is,
  /// and the recording is not made again when it comes (D03.1 c6).
  _Rendered _renderGift(_Waiting waiting) {
    final look = widget.look;
    final message = waiting.message;
    final text = message.message.trim();
    final url = message.gift?.iconUrl?.toString() ?? '';
    ui.Image? image;
    if (url.isNotEmpty) {
      final icon = ChatEmoteSegment(url: url);
      if (_images.ready([icon])) image = _images.imageOf(icon);
    }
    final ink = _Ink.gift(look);
    final tier = waiting.gift ?? LiveGiftTier.valuable;
    final key = (#gift, text, image == null ? '' : url, tier, ink, look.emoteSize);
    return _pictures.take(key, () => _recordGift(text, image, ink, look.emoteSize, tier));
  }

  _Rendered _recordGift(String text, ui.Image? image, _Ink ink, double iconSize, LiveGiftTier tier) {
    _records++;
    final style = ink.style();
    _lastStyle = style;
    final strokeColor = ink.strokeWidth > 0 && ink.strokeColor != null ? Color(ink.strokeColor!) : null;
    Paint outlinePaint(double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..color = strokeColor!;
    TextPainter layout(InlineSpan span) =>
        TextPainter(text: span, textDirection: TextDirection.ltr, maxLines: 1)..layout();
    final fill = layout(TextSpan(text: text, style: style));
    final outline = strokeColor == null
        ? null
        : layout(
            TextSpan(
              text: text,
              style: ink.style(outline: outlinePaint(ink.strokeWidth)),
            ),
          );
    // The gift icon (as the chat list's gift line) while the picture is not
    // there.
    const glyph = AppIcons.chatGift;
    final code = String.fromCharCode(glyph.codePoint);
    TextStyle glyphStyle({Paint? outline}) => TextStyle(
      fontFamily: glyph.fontFamily,
      package: glyph.fontPackage,
      fontSize: iconSize,
      height: 1,
      color: outline == null ? Color(ink.color) : null,
      foreground: outline,
    );
    final glyphFill = image == null ? layout(TextSpan(text: code, style: glyphStyle())) : null;
    final glyphOutline = image == null && strokeColor != null
        ? layout(
            TextSpan(
              text: code,
              style: glyphStyle(outline: outlinePaint(ink.strokeWidth)),
            ),
          )
        : null;
    final iconWidth = image == null
        ? glyphFill!.width
        : math.min(iconSize * 2, iconSize * image.width / math.max(1, image.height));
    final fontSize = ink.fontSize;
    final padX = fontSize * 0.5;
    final padY = fontSize * 0.1;
    final gap = fontSize * 0.3;
    final frame = giftFrameWidth(tier);
    final content = math.max(fill.height, iconSize);
    final width = padX * 2 + iconWidth + gap + fill.width;
    final height = content + padY * 2;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(frame / 2, frame / 2, width - frame, height - frame),
      Radius.circular(height / 2),
    );
    // The frame in the gift's gold, on the danmaku's outline so it reads on
    // a bright picture too.
    if (strokeColor != null) canvas.drawRRect(box, outlinePaint(frame + ink.strokeWidth * 2));
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = frame
        ..color = Color(ink.color),
    );
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(padX, (height - iconSize) / 2, iconWidth, iconSize),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, ink.emoteAlpha),
      );
    } else {
      final at = Offset(padX, (height - glyphFill!.height) / 2);
      glyphOutline?.paint(canvas, at);
      glyphFill.paint(canvas, at);
    }
    final at = Offset(padX + iconWidth + gap, (height - fill.height) / 2);
    outline?.paint(canvas, at);
    fill.paint(canvas, at);
    for (final painter in [fill, ?outline, ?glyphFill, ?glyphOutline]) {
      painter.dispose();
    }
    return _Rendered(recorder.endRecording(), width, height);
  }

  @override
  void dispose() {
    _ticker.dispose();
    unawaited(_messages?.cancel());
    unawaited(_retractions?.cancel());
    for (final item in _items) {
      item.picture.release();
    }
    _pictures.dispose();
    _images.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        if (_pending.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
        return CustomPaint(size: Size.infinite, painter: _DanmakuPainter(this));
      },
    ),
  );
}

/// A message waiting for a lane.
final class _Waiting {
  new(this.message, this.segments, this.at, {required this.local, this.gift});

  final LiveMessage message;
  final List<ChatSegment> segments;

  /// When it arrived (on the free clock).
  final Duration at;

  /// Composed on this device.
  final bool local;

  /// A platform's gift of this tier (A08.12); null for anything else.
  final LiveGiftTier? gift;
}

/// The colours and font of a recorded message; equal inks share pictures.
@immutable
final class _Ink {
  const new({
    required this.fontSize,
    required this.fontWeight,
    required this.color,
    this.fontFamily,
    this.italic = false,
    this.letterSpacing,
    this.strokeColor,
    this.strokeWidth = 0,
    this.shadowColor,
    this.shadowBlur = 0,
    this.shadowOffset = 0,
    this.emoteAlpha = 1,
  });

  /// A platform message in [look]: the opacity goes into the colours, the
  /// outline's as its square root so a faint danmaku stays readable (3.x
  /// `resolveBarrageStrokeOpacity`).
  factory of(DanmakuLook look, Color color) {
    final opacity = look.opacity.clamp(0.0, 1.0);
    return _Ink(
      fontSize: look.fontSize,
      fontWeight: look.fontWeight,
      fontFamily: look.fontFamily,
      color: color.withValues(alpha: color.a * opacity).toARGB32(),
      strokeColor: look.stroke && look.strokeWidth > 0
          ? LivePalettes.danmakuStroke.withValues(alpha: math.sqrt(opacity)).toARGB32()
          : null,
      strokeWidth: look.stroke ? look.strokeWidth : 0,
      emoteAlpha: opacity,
    );
  }

  /// A platform's gift (A08.12): [LivePalettes.danmakuGift] at least
  /// semibold, with [look]'s outline, size, font and opacity.
  factory gift(DanmakuLook look) {
    final ink = _Ink.of(look, LivePalettes.danmakuGift);
    return _Ink(
      fontSize: ink.fontSize,
      fontWeight: math.max(600, ink.fontWeight),
      fontFamily: ink.fontFamily,
      color: ink.color,
      strokeColor: ink.strokeColor,
      strokeWidth: ink.strokeWidth,
      emoteAlpha: ink.emoteAlpha,
    );
  }

  /// A message composed here, in its own style (U.2k).
  factory local(LiveMessageStyle style, Color color) => _Ink(
    fontSize: style.fontSize,
    fontWeight: style.fontWeight,
    fontFamily: style.fontFamily,
    italic: style.italic,
    letterSpacing: style.letterSpacing,
    color: color.withValues(alpha: style.opacity).toARGB32(),
    strokeColor: style.showStroke && style.strokeWidth > 0 ? style.strokeColor : null,
    strokeWidth: style.showStroke ? style.strokeWidth : 0,
    shadowColor: style.showShadow ? Color(style.shadowColor).withValues(alpha: style.opacity).toARGB32() : null,
    shadowBlur: style.shadowBlur,
    shadowOffset: style.shadowOffset,
    emoteAlpha: style.opacity,
  );

  final double fontSize;
  final int fontWeight;
  final String? fontFamily;
  final bool italic;
  final double? letterSpacing;
  final int color;
  final int? strokeColor;
  final double strokeWidth;
  final int? shadowColor;
  final double shadowBlur;
  final double shadowOffset;
  final double emoteAlpha;

  /// The fill's text style (3.x: a text box 1.15 × the font size), or the
  /// [outline]'s.
  TextStyle style({Paint? outline}) => TextStyle(
    fontSize: fontSize,
    fontWeight: FontWeight.values[((fontWeight ~/ 100) - 1).clamp(0, 8)],
    fontFamily: fontFamily,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    letterSpacing: letterSpacing,
    height: 1.15,
    color: outline == null ? Color(color) : null,
    foreground: outline,
    shadows: shadowColor == null || outline != null
        ? null
        : [Shadow(color: Color(shadowColor!), blurRadius: shadowBlur, offset: Offset(shadowOffset, shadowOffset))],
  );

  @override
  bool operator ==(Object other) =>
      other is _Ink &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.fontFamily == fontFamily &&
      other.italic == italic &&
      other.letterSpacing == letterSpacing &&
      other.color == color &&
      other.strokeColor == strokeColor &&
      other.strokeWidth == strokeWidth &&
      other.shadowColor == shadowColor &&
      other.shadowBlur == shadowBlur &&
      other.shadowOffset == shadowOffset &&
      other.emoteAlpha == emoteAlpha;

  @override
  int get hashCode => Object.hash(
    fontSize,
    fontWeight,
    fontFamily,
    italic,
    letterSpacing,
    color,
    strokeColor,
    strokeWidth,
    shadowColor,
    shadowBlur,
    shadowOffset,
    emoteAlpha,
  );
}

/// One animated emoticon's place inside a recorded message: where it is drawn
/// ([xOffset] from the left, centred on the line), the frames it plays, and
/// a clone of its first frame. The frames are owned by [_EmoteImages] (shared
/// per address, LRU); this message only references them. [fallback] keeps the
/// emoticon visible when the cache drops those frames.
final class _AnimatedSlot {
  new(this.xOffset, this.emoteSize, this.frames, this.emoteAlpha, this.fallback)
    : width = emoteSize * fallback.width / math.max(1, fallback.height);

  final double xOffset;
  final double emoteSize;
  final _EmoteFrames frames;
  final double emoteAlpha;

  /// Drawn when [frames] have left the cache; owned by this message.
  final ui.Image fallback;

  /// The width it draws at ([emoteSize] high; every frame is one size),
  /// worked out once instead of on every painted frame.
  final double width;

  /// The size it draws at, scaled to [emoteSize] high.
  (double, double) size() => (width, emoteSize);
}

/// A recorded message, shared by the danmaku showing it. Still pictures and
/// the words are drawn into [picture]; the animated ones play their frames in
/// the painter ([animatedSlots]), each on its own period.
final class _Rendered {
  new(this.picture, this.width, this.height, {this.animatedSlots = const []});

  final ui.Picture picture;
  final double width;
  final double height;

  /// The animated emoticons, left to right; empty when the message holds none.
  final List<_AnimatedSlot> animatedSlots;

  int _users = 0;
  bool _cached = true;
  bool _freed = false;

  /// Frees the picture once and the fallback frames it owns. A later
  /// `release` or `evict` must not dispose them again.
  void _free() {
    if (_freed) return;
    _freed = true;
    picture.dispose();
    for (final slot in animatedSlots) {
      slot.fallback.dispose();
    }
  }

  void release() {
    if (_users > 0) _users--;
    if (_users <= 0 && !_cached) _free();
  }

  void evict() {
    _cached = false;
    if (_users <= 0) _free();
  }
}

/// The recorded messages, the most recently used kept (3.x
/// `pictureCacheMaxSize` 96).
final class _Pictures {
  new(this.capacity);

  final int capacity;
  final LinkedHashMap<Object, _Rendered> _map = LinkedHashMap();

  _Rendered take(Object key, _Rendered Function() record) {
    final rendered = _map.remove(key) ?? record();
    _map[key] = rendered;
    rendered._users++;
    while (_map.length > capacity) {
      _map.remove(_map.keys.first)!.evict();
    }
    return rendered;
  }

  void dispose() {
    for (final rendered in _map.values) {
      rendered.evict();
    }
    _map.clear();
  }
}

/// The frames of one emoticon picture (an animated one holds every frame, a
/// still one its single picture) plus how long each frame stays. The flying
/// layer draws each frame in turn, on the danmaku's own clock.
final class _EmoteFrames {
  new(this.frames, List<int> durationsMs, {this.onDispose})
    : assert(frames.isNotEmpty, 'a picture has at least one frame'),
      frameDurationsMs = List<int>.unmodifiable(
        List<int>.generate(
          frames.length,
          (index) => index < durationsMs.length && durationsMs[index] > 0 ? durationsMs[index] : 100,
        ),
      ) {
    totalDurationMs = frameDurationsMs.fold(0, (total, duration) => total + duration);
  }

  final List<ui.Image> frames;

  /// How long each frame stays; a picture can mix fast and slow frames (GIF).
  final List<int> frameDurationsMs;

  /// One loop of the picture: the sum of [frameDurationsMs].
  late final int totalDurationMs;

  /// Called once when the frames are freed, with their count and decoded
  /// bytes, so the image cache can keep its live-memory budget exact.
  final void Function(int frameCount, int byteCount)? onDispose;

  bool _disposed = false;

  int get count => frames.length;

  /// Whether it plays (more than one frame).
  bool get animated => frames.length > 1;

  /// The first frame (the width of a still one, a stand-in for an animated).
  ui.Image get first => frames.first;

  /// Still drawable: the cache keeps it. A message whose picture was already
  /// recorded keeps showing its first frame after the cache drops it.
  bool get alive => frames.isNotEmpty;

  /// The frame showing [elapsedMs] into one loop, each frame for its own
  /// duration, wrapped at [totalDurationMs].
  ui.Image frameAtElapsed(int elapsedMs) {
    if (count == 1) return frames.first;
    var remaining = elapsedMs % totalDurationMs;
    for (var index = 0; index < count; index++) {
      final duration = frameDurationsMs[index];
      if (remaining < duration) return frames[index];
      remaining -= duration;
    }
    return frames.last;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final frameCount = frames.length;
    final bytes = _byteCount(frames);
    for (final frame in frames) {
      frame.dispose();
    }
    frames.clear();
    onDispose?.call(frameCount, bytes);
  }

  static int _byteCount(List<ui.Image> frames) {
    var bytes = 0;
    for (final frame in frames) {
      bytes += frame.width * frame.height * 4;
    }
    return bytes;
  }
}

/// The emoticon pictures of the flying layer, decoded once (at most 64 kept,
/// at most [frameBudget] frames and [frameBytesBudget] bytes, including
/// in-flight decodes). Animated pictures (GIF, APNG, animated WebP) are split
/// into frames, so the flying layer can play them; a message whose picture
/// leaves the cache keeps showing its first frame.
final class _EmoteImages {
  new(this._onReady);

  static const int capacity = 64;

  /// The frames kept across every picture: 64 pictures of 30 frames each is
  /// ~1900 images (hundreds of MB at 96 px high), so the cache is bounded by
  /// frames too, not only by pictures.
  static const int frameBudget = 320;

  /// The decoded bytes kept, cache and in-flight decodes together. A 96 px
  /// frame is at most 256 px wide, so one frame is ~98 KiB; 24 MiB bounds
  /// the cache well below the old worst case.
  static const int frameBytesBudget = 24 << 20;

  /// The frames kept of one picture; one loop is enough play.
  static const int maxFrames = 32;

  static const int height = 96;

  /// The widest frame decoded: a very wide GIF is scaled down instead of
  /// keeping its width times a 96 px height in memory.
  static const int maxWidth = 256;

  /// The largest picture read from disk; a bigger one falls back to the
  /// provider's first frame.
  static const int maxBytes = 8 << 20;

  /// At most this many pictures (assets or network) decode at once.
  static const int maxConcurrentLoads = 2;

  final VoidCallback _onReady;
  final LinkedHashMap<String, _EmoteFrames?> _done = LinkedHashMap();
  final Set<String> _loading = {};
  final Queue<(String, ChatEmoteSegment)> _queue = Queue();
  int _activeLoads = 0;
  int _liveFrames = 0;
  int _liveBytes = 0;
  int _inflightFrames = 0;
  int _inflightBytes = 0;
  bool _disposed = false;

  static String _keyOf(ChatEmoteSegment emote) => emote.asset.isNotEmpty ? emote.asset : emote.url;

  /// A network emoticon through the app's image cache, so it follows the
  /// app proxy as the chat list's pictures do (Q02.1); Flutter's own client
  /// outside the app.
  static ImageProvider _networkImage(String url) => switch (AppImageCache.manager) {
    final manager? => CachedNetworkImageProvider(url, cacheManager: manager, headers: networkImageHeaders(url)),
    null => NetworkImage(url),
  };

  /// The single (first) frame of [emote]; null while it loads or when it
  /// failed. A still picture's frame; an animated one's first frame.
  ui.Image? imageOf(ChatSegment emote) => emote is ChatEmoteSegment ? _framesOf(emote)?.first : null;

  /// The frames of [emote] (a still one holds its single picture); null
  /// while it loads or when it failed.
  _EmoteFrames? framesOf(ChatSegment emote) => emote is ChatEmoteSegment ? _framesOf(emote) : null;

  _EmoteFrames? _framesOf(ChatEmoteSegment emote) {
    final key = _keyOf(emote);
    if (key.isEmpty) return null;
    // Touched on every look-up, so the map is a real LRU: the ones playing
    // stay, the ones no message uses any more go first.
    final frames = _done.remove(key);
    if (frames == null) return null;
    _done[key] = frames;
    return frames;
  }

  /// Whether every emoticon of [segments] has loaded or failed; starts the
  /// loads that are missing.
  bool ready(List<ChatSegment> segments) {
    var ready = true;
    for (final segment in segments) {
      if (segment is! ChatEmoteSegment) continue;
      final key = _keyOf(segment);
      if (key.isEmpty || _done.containsKey(key)) continue;
      ready = false;
      if (_loading.add(key)) _enqueue(key, segment);
    }
    return ready;
  }

  /// Queues a picture and lets [maxConcurrentLoads] of them decode at once.
  void _enqueue(String key, ChatEmoteSegment emote) {
    _queue.add((key, emote));
    _pump();
  }

  void _pump() {
    if (_disposed) return;
    while (_activeLoads < maxConcurrentLoads && _queue.isNotEmpty && _withinBudget()) {
      final (key, emote) = _queue.removeFirst();
      _activeLoads++;
      unawaited(
        _run(key, emote).whenComplete(() {
          _activeLoads--;
          _pump();
        }),
      );
    }
  }

  /// Whether one more picture can decode without taking the cache past its
  /// frame or byte budget. Two loads in flight can overshoot by at most two
  /// pictures' frames.
  bool _withinBudget() => _liveFrames + _inflightFrames < frameBudget && _liveBytes + _inflightBytes < frameBytesBudget;

  /// Loads one picture: a bundled asset first, then its network URL when the
  /// asset fails (the 3.x fallback), or the network URL alone.
  Future<void> _run(String key, ChatEmoteSegment emote) async {
    _EmoteFrames? frames;
    try {
      if (emote.asset.isNotEmpty) {
        frames = await _loadAsset(emote);
        if (frames == null && emote.url.isNotEmpty) frames = await _decodeFrames(emote);
      } else {
        frames = await _decodeFrames(emote);
      }
    } on Object {
      frames?.dispose();
      frames = null;
    }
    _finish(key)(frames);
  }

  /// The bundled path: a single frame at the line's height. Null when the
  /// asset is missing or cannot be decoded, so [_run] can try its URL.
  Future<_EmoteFrames?> _loadAsset(ChatEmoteSegment emote) async {
    final provider = ResizeImage(
      AssetImage(emote.asset),
      width: maxWidth,
      height: height,
    ).resolve(ImageConfiguration.empty);
    final done = Completer<_EmoteFrames?>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        final first = info.image.clone();
        info.dispose();
        if (!done.isCompleted) done.complete(_ownFrames([first], const []));
      },
      onError: (e, _) {
        if (!done.isCompleted) done.complete(null);
      },
    );
    provider.addListener(listener);
    try {
      return await done.future;
    } finally {
      provider.removeListener(listener);
    }
  }

  /// Finishes a load under [key] (LRU, then repaints the waiting message).
  void Function(_EmoteFrames?) _finish(String key) => (frames) {
    _loading.remove(key);
    if (_disposed) {
      frames?.dispose();
      return;
    }
    _done[key] = frames;
    // Bounded by pictures, frames and bytes. Frames dropped here are freed;
    // messages already recorded keep drawing their first-frame clone.
    while (_done.length > capacity || _framesKept() > frameBudget || _framesBytesKept() > frameBytesBudget) {
      if (_done.length == 1) break;
      final oldest = _done.keys.first;
      if (oldest == key) break;
      _done.remove(oldest)?.dispose();
    }
    _onReady();
  };

  /// The frames kept across every picture.
  int _framesKept() {
    var kept = 0;
    for (final frames in _done.values) {
      kept += frames?.count ?? 0;
    }
    return kept;
  }

  /// The decoded bytes kept across every picture.
  int _framesBytesKept() {
    var bytes = 0;
    for (final frames in _done.values) {
      bytes += frames == null ? 0 : _framesBytes(frames.frames);
    }
    return bytes;
  }

  /// The picture's frames (its bytes through the app's cache manager, the
  /// download service keeps them on disk). A still picture decodes once, at
  /// the line's height; an animated one splits into its frames ([maxFrames]
  /// at most); the provider's first frame is the answer only when the bytes
  /// cannot be read, or are not a picture.
  Future<_EmoteFrames?> _decodeFrames(ChatEmoteSegment emote) async {
    final bytes = await _bytesOf(emote.url);
    if (bytes != null) {
      final frames = <ui.Image>[];
      final durationsMs = <int>[];
      ui.Codec? codec;
      try {
        codec = await _codecFor(bytes);
        final total = math.min(codec.frameCount, maxFrames);
        for (var index = 0; index < total; index++) {
          final info = await codec.getNextFrame();
          final image = info.image.clone();
          info.image.dispose();
          frames.add(image);
          _inflightFrames++;
          _inflightBytes += image.width * image.height * 4;
          final duration = info.duration.inMilliseconds;
          durationsMs.add(duration > 0 ? duration : 100);
        }
        if (frames.isNotEmpty) {
          _inflightFrames -= frames.length;
          _inflightBytes -= _framesBytes(frames);
          return _ownFrames(frames, durationsMs);
        }
      } on Object {
        // Not decodable from the cached bytes: the provider's frame below.
        // Frames decoded before the failure must not leak.
        _releaseInflight(frames);
      } finally {
        codec?.dispose();
      }
    }
    final first = await _firstFrame(_networkImage(emote.url));
    return first == null ? null : _ownFrames([first], const []);
  }

  /// A codec at the line's height, and at most [maxWidth] wide: both target
  /// dimensions are given so a very wide GIF keeps its aspect ratio but not
  /// its unbounded width in memory.
  Future<ui.Codec> _codecFor(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        if (width <= 0 || height <= 0) return const ui.TargetImageSize();
        final scale = math.min(1, math.min(_EmoteImages.height / height, maxWidth / width));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
  }

  /// Takes ownership of [frames] and counts their decoded bytes until they
  /// are disposed.
  _EmoteFrames? _ownFrames(List<ui.Image> frames, List<int> durationsMs) {
    if (_disposed) {
      for (final frame in frames) {
        frame.dispose();
      }
      return null;
    }
    final frameCount = frames.length;
    final bytes = _framesBytes(frames);
    _liveFrames += frameCount;
    _liveBytes += bytes;
    return _EmoteFrames(
      frames,
      durationsMs,
      onDispose: (count, freedBytes) {
        _liveFrames -= count;
        _liveBytes -= freedBytes;
        if (!_disposed) {
          _pump();
          _onReady();
        }
      },
    );
  }

  /// Gives back the frames of a decode that failed or was abandoned.
  void _releaseInflight(List<ui.Image> frames) {
    for (final frame in frames) {
      _inflightFrames--;
      _inflightBytes -= frame.width * frame.height * 4;
      frame.dispose();
    }
    frames.clear();
  }

  static int _framesBytes(List<ui.Image> frames) {
    var bytes = 0;
    for (final frame in frames) {
      bytes += frame.width * frame.height * 4;
    }
    return bytes;
  }

  /// The provider's single frame at the line's height (a stand-in while the
  /// frames decode, and the whole answer when there is one frame); null when
  /// it cannot be read.
  Future<ui.Image?> _firstFrame(ImageProvider provider) async {
    final stream = ResizeImage(provider, width: maxWidth, height: height).resolve(ImageConfiguration.empty);
    final done = Completer<ui.Image?>();
    final listener = ImageStreamListener(
      (info, _) {
        done.complete(info.image.clone());
        info.dispose();
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete(null);
      },
    );
    stream.addListener(listener);
    final frame = await done.future;
    stream.removeListener(listener);
    return frame;
  }

  /// The picture's bytes through the app's cache manager (its download service
  /// keeps them on disk); null when there is none or it is over [maxBytes].
  Future<Uint8List?> _bytesOf(String url) async {
    final manager = AppImageCache.manager;
    if (manager == null) return null;
    try {
      var info = await manager.getFileFromCache(url);
      info ??= await manager.downloadFile(url, authHeaders: networkImageHeaders(url));
      if (await info.file.length() > maxBytes) return null;
      return await info.file.readAsBytes();
    } on Object {
      return null;
    }
  }

  void dispose() {
    _disposed = true;
    _queue.clear();
    for (final frames in _done.values) {
      frames?.dispose();
    }
    _done.clear();
  }
}

final class _Flying {
  new(
    this.message,
    this.picture,
    this.lane,
    this.y,
    this.speed,
    this.start, {
    this.local = false,
    this.fixed,
    this.stay = DanmakuOverlayState.giftHold,
  });

  final LiveMessage message;
  final _Rendered picture;
  final int lane;
  final double y;

  /// Pixels a second: the look's when it entered, or its own (U.2k).
  final double speed;

  /// Composed on this device: it runs on the free clock.
  final bool local;

  /// Held at the top or bottom (a local danmaku), else scrolling.
  final LiveMessagePlacement? fixed;

  /// How long a held one stays.
  final Duration stay;

  /// When it entered (this frame's time on its clock): it starts at the
  /// right edge. Moved on by the time it stood pinned ([unpin]).
  Duration start;

  /// The time on its clock when a finger pinned it (D03.4); null while it
  /// flies.
  Duration? _pinnedAt;

  /// Stands where it is from [now] on its clock.
  void pin(Duration now) => _pinnedAt ??= now;

  /// Flies on at [now] from where it stood: the time it stood does not count.
  void unpin(Duration now) {
    final at = _pinnedAt;
    if (at == null) return;
    _pinnedAt = null;
    if (now > at) start += now - at;
  }

  double left(Duration now, double width) {
    if (fixed != null) return (width - picture.width) / 2;
    return width - ((_pinnedAt ?? now) - start).inMicroseconds * speed / Duration.microsecondsPerSecond;
  }

  double right(Duration now, double width) => left(now, width) + picture.width;

  Rect rect(Duration now, double width) => Rect.fromLTWH(left(now, width), y, picture.width, picture.height);

  bool gone(Duration now, double width) {
    return fixed != null ? (_pinnedAt ?? now) - start > stay : right(now, width) < 0;
  }
}

class _DanmakuPainter extends CustomPainter {
  new(this.state) : super(repaint: state._frame);

  final DanmakuOverlayState state;

  /// Reused across frames: a `Paint` standing up per animated emoticon
  /// per painted frame is garbage at 60 fps.
  final Paint _emotePaint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    state._paints++;
    final pinned = state._pinned;
    // A08.12: a gift standing at the top over the ones flying past.
    for (final item in state._items) {
      if (!identical(item, pinned) && (item.local || item.fixed == null)) _draw(canvas, size, item);
    }
    for (final item in state._items) {
      if (!identical(item, pinned) && !item.local && item.fixed != null) _draw(canvas, size, item);
    }
    // D03.4: the pinned one over the ones passing under it.
    if (pinned != null) _draw(canvas, size, pinned);
  }

  void _draw(Canvas canvas, Size size, _Flying item) {
    final clock = state._clockOf(item);
    final left = item.left(clock, size.width);
    if (left >= size.width || left + item.picture.width <= 0) return;
    canvas
      ..save()
      ..translate(left, item.y)
      ..drawPicture(item.picture.picture);
    // The animated emoticons, each playing on its own period (a still
    // message has none; the painter repaints every display frame).
    final elapsedMs = clock.inMilliseconds;
    for (final slot in item.picture.animatedSlots) {
      final frames = slot.frames;
      // Once the cache drops the frames, draw the message's own clone of the
      // first frame instead of a disposed image.
      final frame = frames.alive ? frames.frameAtElapsed(elapsedMs) : slot.fallback;
      final (w, h) = slot.size();
      _emotePaint.color = Color.fromRGBO(0, 0, 0, slot.emoteAlpha);
      canvas.drawImageRect(
        frame,
        Rect.fromLTWH(0, 0, frame.width.toDouble(), frame.height.toDouble()),
        Rect.fromLTWH(slot.xOffset, (item.picture.height - h) / 2, w, h),
        _emotePaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DanmakuPainter oldDelegate) => !identical(oldDelegate.state, state);
}

extension<T> on List<T> {
  T? lastWhereOrNull(bool Function(T item) test) {
    for (var i = length - 1; i >= 0; i--) {
      if (test(this[i])) return this[i];
    }
    return null;
  }
}

/// The width of a flying gift's frame (A08.12): a precious one's is
/// thicker, so the tiers differ without their colour (as the gift line's
/// marks, A08.11 c3).
double giftFrameWidth(LiveGiftTier tier) => tier == LiveGiftTier.precious ? 2 : 1.2;

/// Whether [message] is taken back by [retraction] (the flying layer).
bool retracts(LiveRetraction retraction, LiveMessage message) {
  if (retraction.isAll) return true;
  final messageId = retraction.messageId;
  if (messageId != null) return message.messageId == messageId;
  return retraction.userId != null && message.userId == retraction.userId;
}
