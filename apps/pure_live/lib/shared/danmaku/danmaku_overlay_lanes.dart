part of 'danmaku_overlay.dart';

extension _DanmakuLanes on DanmakuOverlayState {
  /// Lets waiting messages in: the stale ones go, then at most [DanmakuOverlayState.perFrame]
  /// enter, in their order. The lanes and the counting are taken once for the
  /// frame, not once per waiting message. Tells whether what entered scrolls
  /// or stands: a standing one changes the picture once and needs its own
  /// frame, a scrolling one rides the frame cadence.
  ({bool moving, bool standing}) _enter() {
    // Nothing waits, or nothing that waits has its pictures yet: a busy room
    // would otherwise walk the queue every frame for nothing.
    if (_pending.isEmpty || _unready >= _pending.length) return (moving: false, standing: false);
    assert(_remotes == _items.where((item) => !item.local).length, 'the platform count drifted');
    // The look's geometry is the frame's, not each waiting message's: worked
    // out once, then handed to every place.
    final look = widget.look;
    final lane = look.lane;
    final top = math.max(look.topMargin, widget.topClearance).clamp(0, _size.height).toDouble();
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
    var enteredMoving = false;
    var enteredStanding = false;
    var lanesFull = false;
    for (final waiting in _pending) {
      if (entered >= DanmakuOverlayState.perFrame) break;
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
      // The one that just entered is the last one on screen.
      if (_items.last.moves) {
        enteredMoving = true;
      } else {
        enteredStanding = true;
      }
    }
    if (placed.isNotEmpty) _pending.removeWhere(placed.contains);
    return (moving: enteredMoving, standing: enteredStanding);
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
    _syncLanes(lanes, top: top, lane: lane);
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
    final baseSpeed = look.speed;
    final minSafeTail = width - DanmakuOverlayState.laneGap;
    // PR #346 + #355 + 3.x empty-lane preference: prefer the topmost empty lane
    // before reusing an occupied lane, while keeping full per-frame vertical
    // overlap, tail-gap, pinned-item, and anti-rear-end speed protection.
    int? chosen;
    var speed = baseSpeed;
    int? reusableLane;
    var reusableSpeed = baseSpeed;
    final isStackedBilingual =
        gift == null && waiting.segments.any((s) => s is ChatTextSegment && s.text.contains('\n'));
    final lanesNeeded = isStackedBilingual ? math.min(2, math.max(1, lastLane - firstLane + 1)) : 1;
    final lastStartLane = lastLane - (lanesNeeded - 1);
    for (var i = firstLane; i <= lastStartLane; i++) {
      // Newly enabled fixed styles keep a readable lane clear of scrolling.
      // The legacy gift-only allocation remains unchanged by default.
      if (blockedFixedLanes != null) {
        var anyBlocked = false;
        for (var k = 0; k < lanesNeeded; k++) {
          if (blockedFixedLanes[i + k]) {
            anyBlocked = true;
            break;
          }
        }
        if (anyBlocked) continue;
      }
      final laneTop = top + i * lane;
      final laneBottom = top + (i + lanesNeeded) * lane;
      var blocked = false;
      var occupied = false;
      var laneSpeed = baseSpeed;
      for (final item in _items) {
        if (item.local || item.fixed != null) continue;
        if (!item.overlapsVertically(laneTop, laneBottom)) continue;
        occupied = true;
        // D03.4 & #355: a pinned danmaku (or its paused trailing follower)
        // blocks any overlapping lane until released.
        if (item.isPinned || item.speed <= 0) {
          blocked = true;
          break;
        }
        final tail = item.laneTail(now, width);
        if (tail > minSafeTail) {
          blocked = true;
          break;
        }
        // Keep >= laneGap clearance all the way until the item ahead exits.
        if (laneSpeed > item.speed && tail > 0 && minSafeTail > 0) {
          laneSpeed = math.min(laneSpeed, item.speed * minSafeTail / tail);
        }
      }
      if (!occupied) {
        chosen = i;
        speed = baseSpeed;
        break;
      }
      if (!blocked && reusableLane == null) {
        reusableLane = i;
        reusableSpeed = laneSpeed;
      }
    }
    if (chosen == null && reusableLane != null) {
      chosen = reusableLane;
      speed = reusableSpeed;
    }
    if (chosen == null) return false;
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
    final bandHeight = lane * lanesNeeded;
    final y = top + chosen * lane + (bandHeight - picture.height) / 2;
    final item = _Flying(waiting.message, picture, chosen, y, speed, now, reverse: look.reverse);
    _items.add(item);
    _remotes++;
    for (var k = 0; k < lanesNeeded && chosen + k < _laneLast.length; k++) {
      _laneLast[chosen + k] = item;
      _laneFreeAt[chosen + k] = _freeAt(item);
    }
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
  /// next one: it needs its own width plus [DanmakuOverlayState.laneGap] of travel, whatever the
  /// screen's width.
  Duration _freeAt(_Flying item) {
    final speed = item.speed;
    if (speed <= 0) return item.start;
    final px = item.picture.width + DanmakuOverlayState.laneGap;
    return item.start + Duration(microseconds: (px / speed * Duration.microsecondsPerSecond).round());
  }

  /// Builds the lane index for [lanes], when it is missing or stale.
  void _syncLanes(int lanes, {required double top, required double lane}) {
    if (!_lanesStale && _laneLast.length == lanes) return;
    _lanesStale = false;
    _laneBuilds++;
    _laneLast = List<_Flying?>.filled(lanes, null);
    _laneFreeAt = List<Duration>.filled(lanes, Duration.zero);
    final now = _media;
    final width = _size.width;
    for (final item in _items) {
      if (item.local || item.fixed != null) continue;
      final first = math.max(0, ((item.y - top) / lane).floor() - 1);
      final last = math.min(lanes - 1, ((item.y + item.picture.height - top) / lane).ceil());
      final tail = item.laneTail(now, width);
      for (var i = first; i <= last; i++) {
        if (!item.overlapsVertically(top + i * lane, top + (i + 1) * lane)) continue;
        final current = _laneLast[i];
        if (current == null || tail > current.laneTail(now, width)) {
          _laneLast[i] = item;
          _laneFreeAt[i] = _freeAt(item);
        }
      }
    }
  }

  /// A precious gift (A08.12): it stands centred in the first free place
  /// from the top, below the top bar ([DanmakuOverlay.giftClearance]) while
  /// that leaves a place, for [DanmakuOverlayState.giftHold]; it waits while every place is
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
    final top = math.max(look.topMargin, widget.topClearance).clamp(0, _size.height).toDouble();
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

  /// Whether this item is currently pinned/paused in place.
  bool get isPinned => _pinnedAt != null;

  /// Whether this item's vertical span overlaps `[top, bottom)`.
  bool overlapsVertically(double top, double bottom) => y < bottom && y + picture.height > top;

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
