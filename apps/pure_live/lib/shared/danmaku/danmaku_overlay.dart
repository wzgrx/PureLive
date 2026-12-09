import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/image_downloads.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/gift_words.dart';
import 'package:pure_live/shared/images.dart';

part 'emote_images.dart';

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
    this.scrollEnabled = true,
    this.reverse = false,
    this.topEnabled = false,
    this.bottomEnabled = false,
    this.listEnabled = false,
    this.fixedSeconds = 6,
    this.listRows = 6,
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

  /// Remote scrolling messages; local composition keeps its own style.
  final bool scrollEnabled;

  /// Remote scrolling enters from the left without mirroring its glyphs.
  final bool reverse;

  /// Also display remote chat in a bounded, centered top lane.
  final bool topEnabled;

  /// Also display remote chat in a bounded, centered bottom lane.
  final bool bottomEnabled;

  /// Also display the shared read-only recent-message list.
  final bool listEnabled;

  /// Lifetime of fixed messages and recent list rows, clamped to 3–15 seconds.
  final int fixedSeconds;

  /// Readable recent-message row limit, clamped to 1–6.
  final int listRows;

  /// The height of a lane: [laneHeight], else 3.x's 1.55 × the font size
  /// (24–64) and at least the font size + 10 (`track_manager.dart:14`).
  double get lane => laneHeight ?? math.max(math.max(24, fontSize * 1.55), fontSize + 10);

  /// The height of an emoticon (3.x: 1.3 × the font size, 16–48).
  double get emoteSize => (fontSize * 1.3).clamp(16, 48).toDouble();

  /// A copy with [fontSize] and [area] replaced (a portrait stream's modes).
  DanmakuLook copyWith({
    double? fontSize,
    double? area,
    bool? scrollEnabled,
    bool? reverse,
    bool? topEnabled,
    bool? bottomEnabled,
    bool? listEnabled,
    int? fixedSeconds,
    int? listRows,
  }) => DanmakuLook(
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
    scrollEnabled: scrollEnabled ?? this.scrollEnabled,
    reverse: reverse ?? this.reverse,
    topEnabled: topEnabled ?? this.topEnabled,
    bottomEnabled: bottomEnabled ?? this.bottomEnabled,
    listEnabled: listEnabled ?? this.listEnabled,
    fixedSeconds: fixedSeconds ?? this.fixedSeconds,
    listRows: listRows ?? this.listRows,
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
      other.textOnly == textOnly &&
      other.scrollEnabled == scrollEnabled &&
      other.reverse == reverse &&
      other.topEnabled == topEnabled &&
      other.bottomEnabled == bottomEnabled &&
      other.listEnabled == listEnabled &&
      other.fixedSeconds == fixedSeconds &&
      other.listRows == listRows;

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
    Object.hash(scrollEnabled, reverse, topEnabled, bottomEnabled, listEnabled, fixedSeconds, listRows),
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
    this.markedUserColor,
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

  /// Optional cached sender lookup for new incoming messages. It decorates
  /// presentation without changing message identity, moderation or copying.
  final Color? Function(LiveMessage message)? markedUserColor;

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
    with SingleTickerProviderStateMixin, WidgetsBindingObserver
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

  /// How often the layer looks again while only standing danmaku are left:
  /// they do not move and their pictures do not change until one expires.
  static const Duration idlePeriod = Duration(milliseconds: 250);

  late final Ticker _ticker = createTicker(_tick);
  final List<_Flying> _items = [];
  final Queue<_Waiting> _pending = Queue();
  final ValueNotifier<int> _frame = ValueNotifier(0);

  /// The fewest recorded pictures kept: two for 3.x's default 48 on screen.
  static const int minPictures = 96;

  /// The most kept whatever the setting says (a recorded picture is some
  /// tens of KB, at 2K near 200 KB): the setting's top of 120 twice over.
  static const int maxPictures = 240;

  /// Two recorded pictures for each message the screen may show.
  int get _pictureCapacity => ((widget.maxVisible ?? maxPictures) * 2).clamp(minPictures, maxPictures);

  late final _Pictures _pictures = _Pictures(_pictureCapacity);
  late final _EmoteImages _images = _EmoteImages(() => scheduleMicrotask(_imagesSettled));

  /// One display refresh and the painted interval, in microseconds: a frame
  /// does not work them out again from the refresh rate and the cap.
  double _period = Duration.microsecondsPerSecond / 60;
  double _interval = Duration.microsecondsPerSecond / 60;

  /// An emoticon load finished since the waiting messages were last asked
  /// whether their pictures are there.
  bool _pendingSettled = false;

  /// Aggregate resources across every live overlay, including evicted pins.
  @visibleForTesting
  Map<String, int> get emoteResources => _EmoteImages.pool.snapshot;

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
  Size? _paintedSize;

  /// Lets the ticker run again while only standing danmaku are left.
  Timer? _idle;

  /// The lane index: each lane's last scrolling danmaku and when that lane
  /// may take the next one. Built once and updated as messages enter, rather
  /// than walked out of `_items` every frame; stale when a lane's last leaves,
  /// or the look or the layout changes.
  List<_Flying?> _laneLast = const [];
  List<Duration> _laneFreeAt = const [];
  bool _lanesStale = true;
  int _laneBuilds = 0;

  /// Waiting messages whose emoticons are not here yet: with all of them like
  /// that nothing can enter, so a frame need not walk the queue at all.
  /// Kept by every path that adds or drops a waiting message: one left over
  /// makes the layer think it can never enter again.
  int _unready = 0;

  /// How many of the platform's messages are on screen: [DanmakuOverlay.maxVisible]
  /// counts them, and counting them out of `_items` every frame is work the
  /// entering loop would repeat. Kept where they join and leave.
  int _remotes = 0;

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

  /// How many times the lane index was built (a new look or layout takes it
  /// again).
  @visibleForTesting
  int get laneBuilds => _laneBuilds;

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
    _lanesStale = true;
    if (_items.remove(item)) _items.add(item);
    _frame.value++;
    _wake();
  }

  Duration _clockOf(_Flying item) => item.local ? _free : _media;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listen();
  }

  /// A window that comes back has to be drawn again whatever the gate says:
  /// the layer's last raster may still be on screen (the trail a focus loss
  /// leaves over a picture that kept playing).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _paintedAt = null;
    _paintedSize = null;
    if (!widget.visible || (_items.isEmpty && _pending.isEmpty)) return;
    _frame.value++;
    _wake();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRate();
  }

  /// Reads the display's refresh rate and the interval the cap paints every.
  void _syncRate() {
    _refresh = widget.refreshRate ?? View.maybeOf(context)?.display.refreshRate ?? 60;
    final rate = _refresh > 0 ? _refresh : 60.0;
    _period = Duration.microsecondsPerSecond / rate;
    _interval = danmakuFrameDivisor(refreshRate: rate, cap: widget.fps) * _period;
  }

  @override
  void didUpdateWidget(DanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messages != widget.messages || oldWidget.retractions != widget.retractions) {
      unawaited(_messages?.cancel());
      unawaited(_retractions?.cancel());
      _clear();
      _listen();
    }
    _syncRate();
    if (_pictureCapacity != _pictures.capacity) _pictures.resize(_pictureCapacity);
    // A new look lays the lanes out differently: the index says where each
    // lane's last message is, so it is taken again for the messages that
    // come next. The ones on screen keep their place and speed (c2).
    if (oldWidget.look != widget.look) _lanesStale = true;
    if (oldWidget.look != widget.look) {
      bool enabled(LiveMessagePlacement placement) => switch (placement) {
        LiveMessagePlacement.scroll => widget.look.scrollEnabled,
        LiveMessagePlacement.top => widget.look.topEnabled,
        LiveMessagePlacement.bottom => widget.look.bottomEnabled,
      };
      _dropPending((waiting) => !waiting.local && waiting.gift == null && !enabled(waiting.placement));
      final before = _items.length;
      _items.removeWhere((item) {
        if (item.local || _giftTierOf(item.message) != null) return false;
        final remove =
            !enabled(item.fixed ?? LiveMessagePlacement.scroll) ||
            item.fixed == null && item.reverse != widget.look.reverse;
        if (remove) {
          _forget(item);
          if (identical(item, _pinned)) _pinned = null;
        }
        return remove;
      });
      if (before != _items.length) _frame.value++;
      _wake();
    }
    if (!widget.visible) {
      _clear();
      return;
    }
    // c10: the platform's waiting messages go with the paused video.
    if (!widget.running && oldWidget.running) _dropPending((waiting) => !waiting.local);
    if (widget.running != oldWidget.running || widget.held != oldWidget.held) {
      _paintedAt = null;
      _wake();
    }
  }

  void _listen() {
    _messages = widget.messages.listen(_add);
    _retractions = widget.retractions.listen((retraction) {
      _dropPending((waiting) => retracts(retraction, waiting.message));
      final before = _items.length;
      _items.removeWhere((item) {
        final gone = retracts(retraction, item.message);
        if (gone) {
          _forget(item);
          if (identical(item, _pinned)) _pinned = null;
        }
        return gone;
      });
      if (_items.length != before) {
        _lanesStale = true;
        _frame.value++;
      }
    });
  }

  void _clear() {
    for (final item in _items) {
      item.picture.release();
    }
    _pinned = null;
    _items.clear();
    _remotes = 0;
    _pending.clear();
    _unready = 0;
    _lanesStale = true;
    _frame.value++;
  }

  void _add(LiveMessage message) {
    if (!mounted || !widget.visible || message.message.trim().isEmpty) return;
    final local = message.isLocal && message.style != null;
    if (!local && (!widget.running || widget.held)) return;
    final gift = _giftTierOf(message);
    // The marked user's colour decides both the star and the ink: looked up
    // once here, not again when the message enters.
    final marked = gift == null && !message.isLocal && message.type == LiveMessageType.chat && !local
        ? widget.markedUserColor?.call(message)
        : null;
    final segments = gift == null ? _segments(message, marked: marked) : [ChatTextSegment(message.message.trim())];
    if (segments == null) return;
    // Asks once, here: its emoticons load now and the frames after only read
    // the answer.
    final ready = _images.ready(segments);
    final placements = local || gift != null
        ? const [LiveMessagePlacement.scroll]
        : [
            if (widget.look.scrollEnabled) LiveMessagePlacement.scroll,
            if (widget.look.topEnabled) LiveMessagePlacement.top,
            if (widget.look.bottomEnabled) LiveMessagePlacement.bottom,
          ];
    for (final placement in placements) {
      final waiting = _Waiting(message, segments, _free, local: local, gift: gift, marked: marked, placement: placement)
        ..ready = ready;
      if (!ready) _unready++;
      _pending.addLast(waiting);
    }
    while (_pending.length > maxPending) {
      final dropped = _pending.removeFirst();
      if (!dropped.ready) _unready--;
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
  List<ChatSegment>? _segments(LiveMessage message, {required Color? marked}) {
    var segments = chatSegments(message, widget.emotes);
    if (widget.look.textOnly) segments = segments.whereType<ChatTextSegment>().toList();
    final text = segments.whereType<ChatTextSegment>().map((segment) => segment.text).join();
    if (text.trim().isEmpty && !segments.any((segment) => segment is ChatEmoteSegment)) return null;
    if (marked != null) return [const ChatTextSegment('★ '), ...segments];
    return segments;
  }

  /// Whether anything on screen changes without a message entering or
  /// leaving: a scrolling one, a pin, or a playing emoticon.
  bool get _moving => _items.any((item) => item.moves);

  /// Whether the ticker has work, including expiry of pictures still loading.
  /// Unready messages need no placement work, but their waiting clock must
  /// still advance. A paused video only keeps messages composed here.
  bool get _busy {
    if (widget.held || !widget.visible) return false;
    if (widget.running) {
      return _items.isNotEmpty || _pending.isNotEmpty;
    }
    if (_items.any((item) => item.local)) return true;
    for (final waiting in _pending) {
      if (waiting.local) return true;
    }
    return false;
  }

  /// Takes waiting messages out of the queue, keeping [_unready] right: a
  /// dropped one still counted there would block every entry after it, for
  /// good.
  void _dropPending(bool Function(_Waiting waiting) test) {
    if (_pending.isEmpty) return;
    final kept = <_Waiting>[];
    for (final waiting in _pending) {
      if (!test(waiting)) {
        kept.add(waiting);
        continue;
      }
      if (!waiting.ready) _unready--;
    }
    if (kept.length == _pending.length) return;
    _pending
      ..clear()
      ..addAll(kept);
    assert(_unready >= 0 && _unready <= _pending.length, 'the unready count drifted');
  }

  /// Takes [item] off the screen: its picture is given back (the cache may
  /// still hold it) and the platform's count follows.
  void _forget(_Flying item) {
    item.picture.release();
    if (!item.local) _remotes--;
  }

  /// An emoticon load finished: the messages that held it may enter now.
  void _imagesSettled() {
    _pendingSettled = true;
    _wake();
  }

  /// Asks the waiting messages whose pictures were not there yet once: a load
  /// finished. Without it a frame would ask the image cache for every waiting
  /// message, and building an address for each is not free.
  void _refreshPending() {
    if (!_pendingSettled) return;
    _pendingSettled = false;
    for (final waiting in _pending) {
      if (waiting.ready) continue;
      waiting.ready = _images.ready(waiting.segments);
      if (waiting.ready) _unready--;
    }
  }

  void _wake() {
    if (!mounted) return;
    _idle?.cancel();
    _idle = null;
    _refreshPending();
    if (_ticker.isActive) {
      // Muted only while nothing moved; something came in.
      if (_busy && TickerMode.getValuesNotifier(context).value.enabled) _ticker.muted = false;
      return;
    }
    if (!_busy) return;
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
      // A visible window may receive coarse frames while unfocused. Time
      // still advances; held/running/visible explicitly own its pause policy.
      if (delta > Duration.zero) _step = delta;
    }
    if (!widget.held) {
      _free += delta;
      if (widget.running) _media += delta;
    }
    // In place: a frame that removes nothing allocates nothing.
    var changed = false;
    var kept = 0;
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (item.gone(_clockOf(item), _size.width)) {
        _forget(item);
        if (!item.local && item.fixed == null) {
          final lane = item.lane;
          if (lane >= 0 && lane < _laneLast.length && identical(_laneLast[lane], item)) {
            _laneLast[lane] = null;
            _laneFreeAt[lane] = Duration.zero;
          }
        }
        changed = true;
        continue;
      }
      _items[kept++] = item;
    }
    if (kept != _items.length) _items.length = kept;
    // A layout transition may leave no lanes for several seconds. Expiry is
    // independent of lane placement, so invisible stale work cannot keep the
    // ticker running forever. The held clock remains frozen as before.
    if (!widget.held && _pending.isNotEmpty) {
      // Counted first: a queue with nothing expired (the usual frame) costs
      // one pass and no closure.
      var expired = 0;
      for (final waiting in _pending) {
        if (_free - waiting.at > maxPendingAge) expired++;
      }
      if (expired > 0) _dropPending((waiting) => _free - waiting.at > maxPendingAge);
    }
    _refreshPending();
    if (!widget.held && !_size.isEmpty) changed = _enter() || changed;
    final moving = _moving;
    // A visible view can receive fewer ticks than the display reports. Once
    // delivered ticks already meet the user's cap, do not halve them again.
    final cap = widget.fps;
    final deliveredAtCap =
        cap != null &&
        cap > 0 &&
        delta > Duration.zero &&
        delta.inMicroseconds >= (Duration.microsecondsPerSecond / cap).floor();
    final painted = _paintedAt;
    final due = painted == null || deliveredAtCap || (elapsed - painted).inMicroseconds >= _interval - _period / 2;
    // Standing danmaku paint the same picture: only a message entering,
    // expiring or leaving, or a new layout, needs a frame.
    if (changed || _paintedSize != _size || (moving && due)) {
      _paintedAt = elapsed;
      _paintedSize = _size;
      _frame.value++;
    }
    if (!_busy) {
      _ticker.stop();
      _idle?.cancel();
      _idle = null;
      return;
    }
    if (!moving) {
      // Only standing danmaku: the ticker keeps its clock and stops calling
      // back; one frame every [idlePeriod] looks for their expiry.
      _ticker.muted = true;
      _idle ??= Timer(idlePeriod, () {
        _idle = null;
        if (mounted && TickerMode.getValuesNotifier(context).value.enabled) _ticker.muted = false;
      });
    }
  }

  /// Lets waiting messages in: the stale ones go, then at most [perFrame]
  /// enter, in their order. The lanes and the counting are taken once for the
  /// frame, not once per waiting message.
  bool _enter() {
    // Nothing waits, or nothing that waits has its pictures yet: a busy room
    // would otherwise walk the queue every frame for nothing.
    if (_pending.isEmpty || _unready >= _pending.length) return false;
    assert(_remotes == _items.where((item) => !item.local).length, 'the platform count drifted');
    // The look's geometry is the frame's, not each waiting message's: worked
    // out once, then handed to every place.
    final look = widget.look;
    final lane = look.lane;
    final top = look.topMargin.clamp(0, _size.height).toDouble();
    final usable = (_size.height * look.area.clamp(0, 1)).clamp(0, _size.height - top - look.bottomMargin).toDouble();
    final lanes = (usable / lane).floor();
    // The top lanes held by standing gifts or top-fixed remote messages.
    Set<int>? held;
    // Scrolling lanes overlapped by remote fixed items, computed once per frame
    // when top/bottom fixed styles are active.
    List<bool>? blockedFixedLanes;
    void markBlockedLanes(_Flying item) {
      final blocked = blockedFixedLanes;
      if (blocked == null || lanes <= 0) return;
      final first = math.max(0, ((item.y - top) / lane).floor() - 1);
      final last = math.min(lanes - 1, ((item.y + item.picture.height - top) / lane).ceil());
      for (var i = first; i <= last; i++) {
        if (item.y < top + (i + 1) * lane && item.y + item.picture.height > top + i * lane) {
          blocked[i] = true;
        }
      }
    }

    if ((look.topEnabled || look.bottomEnabled) && lanes > 0) {
      blockedFixedLanes = List<bool>.filled(lanes, false);
      for (final item in _items) {
        if (!item.local && item.fixed != null) markBlockedLanes(item);
      }
    }
    final placed = <_Waiting>{};
    var entered = 0;
    var lanesFull = false;
    for (final waiting in _pending) {
      if (entered >= perFrame) break;
      if (!waiting.local && (!widget.running || lanesFull && waiting.placement == LiveMessagePlacement.scroll)) {
        continue;
      }
      if (!waiting.ready) continue;
      if (waiting.local) {
        if (!_placeLocal(waiting)) {
          continue;
        }
      } else {
        held ??= {
          for (final item in _items)
            if (!item.local && item.fixed == LiveMessagePlacement.top) item.lane,
        };
        final shown = _place(
          waiting,
          lanes: lanes,
          lane: lane,
          top: top,
          held: held,
          blockedFixedLanes: blockedFixedLanes,
          onRemoteFixedPlaced: markBlockedLanes,
        );
        if (!shown) {
          if (waiting.placement == LiveMessagePlacement.scroll) lanesFull = true;
          continue;
        }
      }
      placed.add(waiting);
      entered++;
    }
    if (placed.isNotEmpty) _pending.removeWhere(placed.contains);
    return entered > 0;
  }

  /// [lanes], [lane] and [top] are the frame's spine (worked out once in
  /// [_enter]); [held] the top lanes held by standing gifts or top-fixed
  /// messages.
  bool _place(
    _Waiting waiting, {
    required int lanes,
    required double lane,
    required double top,
    required Set<int> held,
    required List<bool>? blockedFixedLanes,
    required void Function(_Flying item) onRemoteFixedPlaced,
  }) {
    final look = widget.look;
    if (widget.maxVisible case final limit? when _remotes >= limit) return false;
    if (lanes <= 0) return false;
    _syncLanes(lanes);
    final gift = waiting.gift;
    if (gift == LiveGiftTier.precious) {
      return _placeHeld(waiting, top: top, lanes: lanes, held: held, onPlaced: onRemoteFixedPlaced);
    }
    if (gift == null && waiting.placement != LiveMessagePlacement.scroll) {
      return _placeRemoteFixed(waiting, top: top, lanes: lanes, held: held, onPlaced: onRemoteFixedPlaced);
    }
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
    // An empty lane first, else the lane whose last message is furthest in
    // (at least [laneGap]). The cached index keeps this allocation policy.
    int? chosen;
    _Flying? ahead;
    var room = double.infinity;
    final pinned = _pinned;
    final pinnedLane = pinned != null && !pinned.local && pinned.fixed == null ? pinned.lane : null;
    for (var i = firstLane; i <= lastLane; i++) {
      // D03.4: a pinned danmaku's lane waits until it flies on.
      if (i == pinnedLane) continue;
      // Newly enabled fixed styles keep a readable lane clear of scrolling.
      // The legacy gift-only allocation remains unchanged by default.
      if (blockedFixedLanes != null && blockedFixedLanes[i]) continue;
      final last = _laneLast[i];
      if (last == null) {
        chosen = i;
        ahead = null;
        break;
      }
      if (_laneFreeAt[i] <= now) {
        final right = last.laneTail(now, width);
        if (right < room) {
          room = right;
          chosen = i;
          ahead = last;
        }
      }
    }
    if (chosen == null) return false;
    // 3.x `SpeedStrategy`: a faster one (the speed changed meanwhile) slows
    // down so it does not catch up with the one ahead before that leaves.
    if (ahead != null) {
      final room = ahead.laneTail(now, width);
      if (speed > ahead.speed && room > 0) speed = math.min(speed, ahead.speed * width / room);
    }
    final _Rendered picture;
    if (gift != null) {
      picture = _renderGift(waiting);
    } else {
      final color =
          widget.color ??
          waiting.marked ??
          Color.fromARGB(255, waiting.message.color.r, waiting.message.color.g, waiting.message.color.b);
      picture = _render(waiting.segments, _Ink.of(look, color), look.emoteSize);
    }
    final y = top + chosen * lane + (lane - picture.height) / 2;
    final item = _Flying(waiting.message, picture, chosen, y, speed, now, reverse: look.reverse);
    _items.add(item);
    _remotes++;
    _laneLast[chosen] = item;
    _laneFreeAt[chosen] = _freeAt(item);
    return true;
  }

  /// Fixed remote styles share capacity, pause, retraction and hit testing
  /// with flying chat, without changing the original message or local style.
  bool _placeRemoteFixed(
    _Waiting waiting, {
    required double top,
    required int lanes,
    required Set<int> held,
    required void Function(_Flying item) onPlaced,
  }) {
    final look = widget.look;
    final laneHeight = look.lane;
    final lower = math.max(top, widget.giftClearance.top);
    final upper = math.min(top + lanes * laneHeight, _size.height - widget.giftClearance.bottom);
    final count = ((upper - lower) / laneHeight).floor();
    if (count <= 0) return false;
    final bottom = waiting.placement == LiveMessagePlacement.bottom;
    int? chosen;
    double? rowTop;
    // No more than three rows per edge even on a very tall screen.
    for (var i = 0; i < math.min(3, count); i++) {
      final y = bottom ? upper - (i + 1) * laneHeight : lower + i * laneHeight;
      final occupied = _items.any((item) => !item.local && item.y < y + laneHeight && item.y + item.picture.height > y);
      if (!occupied) {
        chosen = i;
        rowTop = y;
        break;
      }
    }
    if (chosen == null) return false;
    final color =
        widget.color ??
        waiting.marked ??
        Color.fromARGB(255, waiting.message.color.r, waiting.message.color.g, waiting.message.color.b);
    final picture = _render(waiting.segments, _Ink.of(look, color), look.emoteSize);
    final y = rowTop! + (laneHeight - picture.height) / 2;
    final item = _Flying(
      waiting.message,
      picture,
      chosen,
      y,
      0,
      _media,
      fixed: waiting.placement,
      stay: Duration(seconds: look.fixedSeconds.clamp(3, 15)),
    );
    _items.add(item);
    _remotes++;
    if (waiting.placement == LiveMessagePlacement.top) held.add(chosen);
    onPlaced(item);
    return true;
  }

  /// When a lane's last message is far enough in that the lane may take the
  /// next one: it needs its own width plus [laneGap] of travel, whatever the
  /// screen's width.
  Duration _freeAt(_Flying item) {
    final speed = item.speed;
    if (speed <= 0) return item.start;
    final px = item.picture.width + laneGap;
    return item.start + Duration(microseconds: (px / speed * Duration.microsecondsPerSecond).round());
  }

  /// Builds the lane index for [lanes], when it is missing or stale.
  void _syncLanes(int lanes) {
    if (!_lanesStale && _laneLast.length == lanes) return;
    _lanesStale = false;
    _laneBuilds++;
    _laneLast = List<_Flying?>.filled(lanes, null);
    _laneFreeAt = List<Duration>.filled(lanes, Duration.zero);
    for (final item in _items) {
      if (item.local || item.fixed != null) continue;
      final lane = item.lane;
      if (lane < 0 || lane >= lanes) continue;
      _laneLast[lane] = item;
      _laneFreeAt[lane] = _freeAt(item);
    }
  }

  /// A precious gift (A08.12): it stands centred in the first free place
  /// from the top, below the top bar ([DanmakuOverlay.giftClearance]) while
  /// that leaves a place, for [giftHold]; it waits while every place is
  /// taken. The places are the lanes' height, inside the display range.
  bool _placeHeld(
    _Waiting waiting, {
    required double top,
    required int lanes,
    required Set<int> held,
    required void Function(_Flying item) onPlaced,
  }) {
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
      if (!held.contains(i)) {
        chosen = i;
        break;
      }
    }
    if (chosen == null) return false;
    final picture = _renderGift(waiting);
    final y = start + chosen * lane + (lane - picture.height) / 2;
    final item = _Flying(
      waiting.message,
      picture,
      chosen,
      y,
      widget.look.speed,
      _media,
      fixed: LiveMessagePlacement.top,
    );
    _items.add(item);
    _remotes++;
    held.add(chosen);
    onPlaced(item);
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
    final retained = <_EmoteFrames>{};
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
      if (frames != null) retained.add(frames);
      // An animated emoticon is not drawn into the picture (its frames are
      // played in the painter, each on its own period); a still one is.
      final image = frames == null ? null : (frames.animated ? null : frames.first);
      if (frames != null && frames.animated) {
        hasEmote = true;
        slots.add(_AnimatedSlot(width, emoteSize, frames, ink.emoteAlpha));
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
        // A still emoticon (or its first frame), drawn into the picture.
        final w = emoteSize * image.width / math.max(1, image.height);
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Rect.fromLTWH(x, (height - emoteSize) / 2, w, emoteSize),
          imagePaint,
        );
        x += w;
      } else {
        // An animated one: its place is reserved, its frames play in the
        // painter; the width it took here is the first frame's.
        final slot = slots[slotIndex++];
        final w = _animatedWidth(slot.frames, emoteSize);
        x += w;
      }
    }
    return _Rendered(recorder.endRecording(), width, height, animatedSlots: slots, retained: retained.toList());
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
    _EmoteFrames? frames;
    ui.Image? image;
    if (url.isNotEmpty) {
      final icon = ChatEmoteSegment(url: url);
      if (_images.ready([icon])) {
        frames = _images.framesOf(icon);
        image = frames?.first;
      }
    }
    final ink = _Ink.gift(look);
    final tier = waiting.gift ?? LiveGiftTier.valuable;
    final key = (#gift, text, image == null ? '' : url, tier, ink, look.emoteSize);
    return _pictures.take(key, () => _recordGift(text, image, ink, look.emoteSize, tier, frames));
  }

  _Rendered _recordGift(
    String text,
    ui.Image? image,
    _Ink ink,
    double iconSize,
    LiveGiftTier tier,
    _EmoteFrames? frames,
  ) {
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
    return _Rendered(recorder.endRecording(), width, height, retained: [?frames]);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle?.cancel();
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
        // A wake-up after the layout: only when nothing is ticking, else the
        // running ticker picks the messages up itself.
        if (_pending.isNotEmpty && !_ticker.isActive) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
        }
        // The layer paints at its own rate: a boundary keeps those frames out
        // of the picture, the chat list and the controls around it.
        return RepaintBoundary(
          child: CustomPaint(size: Size.infinite, painter: _DanmakuPainter(this)),
        );
      },
    ),
  );
}

/// A message waiting for a lane.
final class _Waiting {
  new(
    this.message,
    this.segments,
    this.at, {
    required this.local,
    this.gift,
    this.marked,
    this.placement = LiveMessagePlacement.scroll,
  });

  final LiveMessage message;
  final List<ChatSegment> segments;

  /// When it arrived (on the free clock).
  final Duration at;

  /// Composed on this device.
  final bool local;

  /// A platform's gift of this tier (A08.12); null for anything else.
  final LiveGiftTier? gift;

  /// The colour the marked-user lookup gave when it arrived (asked once):
  /// it adds the `★` to the words and is the ink's colour.
  final Color? marked;

  /// Independently selected remote presentation; local messages use their style.
  final LiveMessagePlacement placement;

  /// Whether the pictures it draws (emoticons) are there; asked once when it
  /// arrives and again when a load finishes, never per frame.
  bool ready = false;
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
/// ([xOffset] from the left, centred on the line) and the frames it plays.
/// The frames are owned by [_EmoteImages] (shared per address, LRU); a
/// message only references them.
final class _AnimatedSlot {
  new(this.xOffset, this.emoteSize, this.frames, double emoteAlpha)
    : width = emoteSize * frames.first.width / math.max(1, frames.first.height),
      color = Color.fromRGBO(0, 0, 0, emoteAlpha),
      // Every frame of one picture is the same size, so the source rect is
      // the picture's, worked out once and not per painted frame.
      source = Rect.fromLTWH(0, 0, frames.first.width.toDouble(), frames.first.height.toDouble());

  final double xOffset;
  final double emoteSize;
  final _EmoteFrames frames;

  /// The alpha it draws at, and its width ([emoteSize] high): worked out
  /// once instead of on every painted frame.
  final Color color;
  final double width;

  /// The whole first frame, the rect every frame is drawn from.
  final Rect source;

  /// The size it draws at, scaled to [emoteSize] high.
  (double, double) size() => (width, emoteSize);
}

/// A recorded message, shared by the danmaku showing it. Still pictures and
/// the words are drawn into [picture]; the animated ones play their frames in
/// the painter ([animatedSlots]), each on its own period.
final class _Rendered {
  new(this.picture, this.width, this.height, {this.animatedSlots = const [], this.retained = const []}) {
    // The frames stay while this message may still be drawn (its pictures
    // are dropped from the emoticon cache far sooner, 64 pictures to 96
    // messages): a released frame would crash `drawImageRect`.
    for (final frames in retained) {
      frames.retain();
    }
  }

  final ui.Picture picture;
  final double width;
  final double height;

  /// The animated emoticons, left to right; empty when the message holds none.
  final List<_AnimatedSlot> animatedSlots;
  final List<_EmoteFrames> retained;

  int _users = 0;
  bool _cached = true;
  bool _freed = false;

  /// Frees the picture and gives the frames back, once. A later `release`
  /// or `evict` must not dispose the picture again.
  void _free() {
    if (_freed) return;
    _freed = true;
    picture.dispose();
    for (final frames in retained) {
      frames.release();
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

/// The recorded messages, in two generations: [_recent] holds the ones used
/// most recently and [_older] the ones demoted from it. A message back again
/// is taken from either and put at the front of [_recent], so a burst of
/// never-seen messages has to push [_recent] down and [_older] out before the
/// messages drawn again and again lose their recording.
///
/// How many are held follows "同屏最大弹幕条数": two for each message the
/// setting allows on the screen (3.x kept 96 for the default 48), so raising
/// it keeps more of them and lowering it gives the memory back.
final class _Pictures {
  new(int capacity) {
    resize(capacity);
  }

  /// Three quarters of the pictures, the ones drawn most recently.
  int _recent = 0;

  /// The rest: demoted ones, still given a look-in.
  int _older = 0;

  /// The most pictures held at once.
  int get capacity => _recent + _older;

  final LinkedHashMap<Object, _Rendered> _recentMap = LinkedHashMap();
  final LinkedHashMap<Object, _Rendered> _olderMap = LinkedHashMap();

  /// Takes a new capacity, keeping the three-quarters warm split. Shrinking
  /// demotes the oldest of [_recentMap] and drops the coldest of
  /// [_olderMap], never `dispose`ing a picture the screen still draws.
  void resize(int capacity) {
    _recent = capacity * 3 ~/ 4;
    _older = capacity - _recent;
    while (_recentMap.length > _recent) {
      final oldest = _recentMap.keys.first;
      _olderMap[oldest] = _recentMap.remove(oldest)!;
    }
    _trimOlder();
  }

  _Rendered take(Object key, _Rendered Function() record) {
    var rendered = _recentMap.remove(key);
    if (rendered == null) {
      rendered = _olderMap.remove(key) ?? record();
      _recentMap[key] = rendered;
      while (_recentMap.length > _recent) {
        final oldest = _recentMap.keys.first;
        _olderMap[oldest] = _recentMap.remove(oldest)!;
        _trimOlder();
      }
    } else {
      _recentMap[key] = rendered;
    }
    rendered._users++;
    return rendered;
  }

  void _trimOlder() {
    while (_olderMap.length > _older) {
      // The ones still on the screen are being drawn this second: recording
      // one of them again is a picture more, not one less.
      Object? victim;
      for (final key in _olderMap.keys) {
        if (_olderMap[key]!._users == 0) {
          victim = key;
          break;
        }
      }
      victim ??= _olderMap.keys.first;
      _olderMap.remove(victim)!.evict();
    }
  }

  void dispose() {
    for (final rendered in [..._recentMap.values, ..._olderMap.values]) {
      rendered.evict();
    }
    _recentMap.clear();
    _olderMap.clear();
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
    this.reverse = false,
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

  /// Enter from the left, keeping the recorded glyphs unmirrored.
  final bool reverse;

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

  /// Whether it changes on screen by itself: it scrolls, or a playing
  /// emoticon in it does.
  bool get moves => fixed == null || picture.animatedSlots.isNotEmpty;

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
    final travel = ((_pinnedAt ?? now) - start).inMicroseconds * speed / Duration.microsecondsPerSecond;
    return reverse ? travel - picture.width : width - travel;
  }

  double right(Duration now, double width) => left(now, width) + picture.width;

  /// Progress in the original lane coordinate system, identical in both
  /// directions, so spacing and speed changes cannot cause overtaking.
  double laneTail(Duration now, double width) =>
      width - ((_pinnedAt ?? now) - start).inMicroseconds * speed / Duration.microsecondsPerSecond + picture.width;

  Rect rect(Duration now, double width) => Rect.fromLTWH(left(now, width), y, picture.width, picture.height);

  bool gone(Duration now, double width) {
    if (fixed != null) return (_pinnedAt ?? now) - start > stay;
    return reverse ? left(now, width) > width : right(now, width) < 0;
  }
}

class _DanmakuPainter extends CustomPainter {
  new(this.state) : super(repaint: state._frame);

  final DanmakuOverlayState state;

  /// Reused across frames: a `Paint` standing up per animated emoticon
  /// per painted frame is garbage at 60 fps.
  final Paint _emotePaint = Paint()..filterQuality = FilterQuality.low;

  /// The standing gifts of this frame, drawn after the ones flying: one
  /// reused list, so ordering them costs no second walk of `_items`.
  final List<_Flying> _standing = [];

  @override
  void paint(Canvas canvas, Size size) {
    state._paints++;
    final pinned = state._pinned;
    _standing.clear();
    // One walk: the flying ones now, the standing gifts (A08.12) kept for
    // over them.
    for (final item in state._items) {
      if (identical(item, pinned)) continue;
      if (item.local || item.fixed == null) {
        _draw(canvas, size, item);
      } else {
        _standing.add(item);
      }
    }
    for (final item in _standing) {
      _draw(canvas, size, item);
    }
    // D03.4: the pinned one over the ones passing under it.
    if (pinned != null) _draw(canvas, size, pinned);
  }

  void _draw(Canvas canvas, Size size, _Flying item) {
    final clock = state._clockOf(item);
    final left = item.left(clock, size.width);
    final picture = item.picture;
    if (left >= size.width || left + picture.width <= 0) return;
    canvas
      ..save()
      ..translate(left, item.y)
      ..drawPicture(picture.picture);
    // The animated emoticons, each playing on its own period (a still
    // message has none; the painter repaints every display frame).
    final slots = picture.animatedSlots;
    if (slots.isNotEmpty) {
      final elapsedMs = clock.inMilliseconds;
      for (final slot in slots) {
        final frames = slot.frames;
        // Freed while this message stayed cached (its pictures go first): skip
        // rather than hand a disposed image to `drawImageRect`.
        if (!frames.alive) continue;
        final frame = frames.frameAtElapsed(elapsedMs);
        final (w, h) = slot.size();
        _emotePaint.color = slot.color;
        canvas.drawImageRect(
          frame,
          slot.source,
          Rect.fromLTWH(slot.xOffset, (picture.height - h) / 2, w, h),
          _emotePaint,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DanmakuPainter oldDelegate) => !identical(oldDelegate.state, state);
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
