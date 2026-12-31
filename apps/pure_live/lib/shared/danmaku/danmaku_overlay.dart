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

part 'danmaku_overlay_bitmaps.dart';
part 'danmaku_overlay_lanes.dart';
part 'danmaku_overlay_look.dart';
part 'danmaku_overlay_painter.dart';
part 'danmaku_overlay_picture_cache.dart';
part 'emote_images.dart';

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
    this.topClearance = 0,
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

  /// Safe area kept clear of top-bar controls when controls are shown (RM-088).
  final double topClearance;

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

  /// The estimated GPU memory budget of the baked danmaku bitmaps.
  final _BitmapBudget _bitmapBudget = _BitmapBudget(_maxBakeBytes);

  /// Recorded messages waiting for their bitmap, oldest first.
  final Queue<_Rendered> _bakeQueue = Queue();

  /// Device pixels per logical pixel the bitmaps are baked at (1.0–2.0).
  double _bakeRatio = 1;

  /// How many bitmaps were baked in all, and how many bakes failed.
  int _bakes = 0;
  int _bakeFailures = 0;

  /// How many draws went through the baked bitmap and the vector recording.
  int _imageDraws = 0;
  int _vectorDraws = 0;

  /// A test hook replacing `Picture.toImage`; a bake that throws leaves the
  /// message on its vector recording, as a failing rasterization does.
  @visibleForTesting
  Future<ui.Image> Function(ui.Picture picture, int width, int height)? debugBake;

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

  /// The last few intervals between delivered frames (microseconds), newest
  /// last. Their median is the vsync cadence actually delivered: the partial
  /// wait before the ticker's first callback and a dropped frame do not move
  /// it, so the paint gate's tolerance follows the display, not the report.
  final List<int> _frameIntervals = <int>[];

  /// The vsync interval actually delivered, or null until frames came.
  int? get _vsyncMicros {
    if (_frameIntervals.isEmpty) return null;
    final sorted = [..._frameIntervals]..sort();
    return sorted[sorted.length ~/ 2];
  }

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

  /// Trailing same-lane items synchronously paused behind [_pinned] to prevent
  /// rear-end collisions while the user holds a flying danmaku (#355).
  final List<_Flying> _pinFollowers = [];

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

  /// How many messages draw a baked bitmap now.
  @visibleForTesting
  int get bakedCount => _bitmapBudget.images;

  /// How many bitmaps were baked in all.
  @visibleForTesting
  int get bakeCount => _bakes;

  /// How many bakes failed (the message kept its vector recording).
  @visibleForTesting
  int get bakeFailureCount => _bakeFailures;

  /// Estimated bytes of live baked bitmaps, evicted ones still drawn included.
  @visibleForTesting
  int get bakedBytes => _bitmapBudget.allocatedBytes;

  /// Estimated bytes claimed by bakes in flight.
  @visibleForTesting
  int get reservedBakeBytes => _bitmapBudget.reservedBytes;

  /// Messages waiting for their bitmap.
  @visibleForTesting
  int get bakeQueueLength => _bakeQueue.length;

  /// How many times a frame drew a bitmap (the baked path).
  @visibleForTesting
  int get imageDrawCount => _imageDraws;

  /// How many times a frame replayed a vector recording (the fallback path).
  @visibleForTesting
  int get vectorFallbackCount => _vectorDraws;

  /// The bitmap [message] draws now, or null while it draws its vector
  /// recording (or is not on screen).
  @visibleForTesting
  ui.Image? imageOf(LiveMessage message) {
    for (final item in _items) {
      if (identical(item.message, message)) return item.picture.image;
    }
    return null;
  }

  /// Changes the estimated bitmap budget (tests); a negative value reads as 0.
  @visibleForTesting
  void debugSetMaxBakeBytes(int bytes) {
    _bitmapBudget.maxBytes = bytes < 0 ? 0 : bytes;
  }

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
        if (item.fixed == null) {
          final width = _size.width;
          final pinnedLeft = item.left(now, width);
          final pinnedRight = item.right(now, width);
          final pinnedTop = item.y;
          final pinnedBottom = item.y + item.picture.height;
          for (final other in _items) {
            if (identical(other, item) || other.fixed != null || other.reverse != item.reverse) continue;
            if (!other.overlapsVertically(pinnedTop, pinnedBottom)) continue;
            final otherClock = _clockOf(other);
            final behind = item.reverse
                ? other.right(otherClock, width) <= pinnedRight
                : other.left(otherClock, width) >= pinnedLeft;
            if (behind) {
              other.pin(otherClock);
              _pinFollowers.add(other);
            }
          }
        }
        _frame.value++;
        return item.message;
      }
    }
    return null;
  }

  /// Lets the pinned danmaku (and any synchronously paused trailing followers)
  /// go: they fly on from where they stood, at their speeds, and the lane takes
  /// new ones again.
  @override
  void unpin() {
    final item = _pinned;
    if (item == null && _pinFollowers.isEmpty) return;
    _pinned = null;
    item?.unpin(_clockOf(item));
    for (final follower in _pinFollowers) {
      follower.unpin(_clockOf(follower));
    }
    _pinFollowers.clear();
    _lanesStale = true;
    if (item != null && _items.remove(item)) _items.add(item);
    _frame.value++;
    _wake();
  }

  void _releasePinFollowers() {
    if (_pinFollowers.isEmpty) return;
    for (final follower in _pinFollowers) {
      follower.unpin(_clockOf(follower));
    }
    _pinFollowers.clear();
    _lanesStale = true;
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
    _syncBakeRatio();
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
    if (oldWidget.fps != widget.fps || oldWidget.refreshRate != widget.refreshRate) _frameIntervals.clear();
    if (_pictureCapacity != _pictures.capacity) _pictures.resize(_pictureCapacity);
    // A new look lays the lanes out differently: the index says where each
    // lane's last message is, so it is taken again for the messages that
    // come next. The ones on screen keep their place and speed (c2).
    if (oldWidget.look != widget.look || oldWidget.topClearance != widget.topClearance) _lanesStale = true;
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
          _pinFollowers.remove(item);
          if (identical(item, _pinned)) {
            _pinned = null;
            _releasePinFollowers();
          }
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
      _lanesStale = true;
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
          _pinFollowers.remove(item);
          if (identical(item, _pinned)) {
            _pinned = null;
            _releasePinFollowers();
          }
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
    _pinFollowers.clear();
    _items.clear();
    _remotes = 0;
    _pending.clear();
    for (final rendered in _bakeQueue) {
      rendered._queuedForBake = false;
    }
    _bakeQueue.clear();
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
    _frameIntervals.clear();
    _ticker.start();
  }

  /// Remembers the interval between two delivered frames: the median of the
  /// last few is the real cadence, unmoved by a dropped frame or by the
  /// partial wait before the ticker's first callback (which is not a frame
  /// interval at all and is never sampled).
  void _sampleVsync(Duration delta) {
    _frameIntervals.add(delta.inMicroseconds);
    if (_frameIntervals.length > 7) _frameIntervals.removeAt(0);
  }

  void _tick(Duration elapsed) {
    final first = !_ticked;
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
    if (!first && delta > Duration.zero) _sampleVsync(delta);
    if (!widget.held) {
      _free += delta;
      if (widget.running) _media += delta;
    }
    // In place: a frame that removes nothing allocates nothing. A standing
    // message leaving changes the picture at once; a scrolling one leaving
    // rides the next due frame, like its motion.
    var staticChanged = false;
    var kept = 0;
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (item.gone(_clockOf(item), _size.width)) {
        if (!item.moves) staticChanged = true;
        _forget(item);
        if (!item.local && item.fixed == null) {
          for (var j = 0; j < _laneLast.length; j++) {
            if (identical(_laneLast[j], item)) {
              _laneLast[j] = null;
              _laneFreeAt[j] = Duration.zero;
            }
          }
        }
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
    var enteredStanding = false;
    if (!widget.held && !_size.isEmpty) enteredStanding = _enter().standing;
    _bakePending();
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
    // The half-period slack follows the frames actually delivered, not the
    // rate the display reports: a reported 60 Hz on a 120 Hz cadence must
    // paint every other refresh, not alternate one and two.
    final slack = _vsyncMicros?.toDouble() ?? _period;
    final due = painted == null || deliveredAtCap || (elapsed - painted).inMicroseconds >= _interval - slack / 2;
    // Standing danmaku paint the same picture: only a standing message
    // entering or leaving, or a new layout, needs a frame at once. Scrolling
    // changes ride the cap's cadence, so a busy stream cannot push the layer
    // past it.
    final immediate = staticChanged || enteredStanding;
    if (immediate || _paintedSize != _size || (moving && due)) {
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
    _bakeQueue.clear();
    _pictures.dispose();
    _images.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncBakeRatio();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (_size != constraints.biggest) {
            _size = constraints.biggest;
            _lanesStale = true;
          }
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
}
