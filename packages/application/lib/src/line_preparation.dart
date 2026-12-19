part of '../astra_application.dart';

/// Keep the healthy decoder in place. Only a subsequent connection consumes
/// the prepared response. One timer, one pending lookup and one snapshot per
/// playing session, invalidated on pause, exit or a decoder replacement.
final class _LinePreparation {
  Timer? _timer;
  int _revision = 0;
  int? _account;
  StreamInfo? _origin, _next;
  String? _codec;
  int _misses = 0;

  void clear() {
    _revision++;
    _timer?.cancel();
    _timer = null;
    _origin = _next = null;
    _account = null;
    _codec = null;
    _misses = 0;
  }

  void arm(WatchSession player) {
    clear();
    final media = player.info, index = player.selected;
    if (media == null || index < 0 || index >= media.lines.length ||
        player.stage != Stage.playing || player.active == null || media.room.finitePlayback ||
        player.store.preference('autoRecover') == false) return;
    final line = media.lines[index], validity = line.validity;
    if (validity == null || line.lease != null || line.carousel != null) return;
    _origin = media;
    _account = player.catalog.profileRevision?.call(media.room.id.source);
    _codec = player.preferredCodec;
    _plan(player, media, line, validity.refreshAt);
  }

  bool _current(WatchSession player, StreamInfo media) =>
      !player._disposed && identical(media, _origin) && identical(player.info, media) &&
      _account == player.catalog.profileRevision?.call(media.room.id.source) &&
      _codec == player.preferredCodec;

  void _plan(WatchSession player, StreamInfo media, Line line, DateTime at) {
    final turn = _revision;
    final delay = at.difference(player.clock());
    // Bound retries for servers that keep returning the same short URL.
    final floor = _misses == 0 ? const Duration(seconds: 3) : const Duration(seconds: 30);
    final wait = delay > const Duration(days: 1) ? const Duration(days: 1) :
        delay < floor ? floor : delay;
    _timer = Timer(wait, () async {
      bool active() => turn == _revision && _current(player, media) &&
          player.stage == Stage.playing && player.store.preference('autoRecover') != false;
      if (!active()) return;
      if (at.isAfter(player.clock())) {
        _plan(player, media, line, at);
        return;
      }
      try {
        final source = player.catalog.lookup(media.room.id.source, Capability.playback);
        final data = await FreshLine.fetch(source, media.room, line, player.preferredCodec,
            before: media, recovering: true);
        if (!active()) return;
        final now = player.clock();
        final hit = FreshLine.match(media.room, line, data, now, before: media, exact: false);
        if (hit != null && !FreshLine.due(hit.line, now)) {
          _next = data;
          final relay = player._playlist;
          if (relay is RefreshablePlaylist &&
              (line.isLivePlaylist || line.validity?.mayDisconnect == true)) {
            final strict = FreshLine.match(media.room, line, data, now, before: media);
            if (strict != null && !FreshLine.due(strict.line,now)) {
              relay.offer(strict.line, () => active() && identical(player._playlist,relay));
            }
          }
          final next = hit.line.validity;
          if (next == null) return;
          if (next.refreshAt.difference(now) >= const Duration(seconds: 10)) {
            _misses = 0;
            _plan(player, media, line, next.refreshAt);
            return;
          }
        }
      } catch (_) {
        // A failed optional lookup never tears down a playing stream.
      }
      if (active() && ++_misses <= 2) {
        _plan(player, media, line, player.clock().add(Duration(seconds: 30 * _misses)));
      }
    });
  }

  FreshLine? ready(WatchSession player, StreamInfo media, Line target,
      {bool exact = true, Set<Object> failed = const {}}) {
    final data = _next;
    if (data == null || !_current(player, media)) return null;
    final now = player.clock();
    final choice = FreshLine.match(media.room, target, data, now,
        before: media, exact: exact, failed: failed);
    return choice == null || FreshLine.due(choice.line,now) ? null : choice;
  }
}
