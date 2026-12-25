part of '../astra_application.dart';

/// Repeated decoder waits can consume much of a live broadcast without any
/// single wait reaching the decoder's hard timeout. A recovery is considered
/// only *during* a wait. Playback that has already resumed is left alone.
final class _LiveWaits {
  _LiveWaits(this.session, this.owner);
  final WatchSession session;
  final BufferingEvents owner;
  final _history = <({DateTime start, Duration waited})>[];
  DateTime? _start;
  StreamSubscription<bool>? _events;
  Timer? _alarm;

  static const _window = Duration(seconds: 30);
  static const _budget = Duration(seconds: 8);
  static const _minimum = Duration(seconds: 2);

  void listen() {
    _events = owner.bufferingChanges.listen(_change);
    if (owner.waitingForMedia) _change(true);
  }

  void close() {
    _alarm?.cancel();
    _events?.cancel().ignore();
  }

  void _change(bool waiting) {
    final now = session.clock();
    final start = _start;
    if (!identical(session._waits, this)) return;
    if (waiting == (start != null)) return;
    _alarm?.cancel();
    _start = waiting ? now : null;
    _history.removeWhere((item) => now.isBefore(item.start) || now.difference(item.start) > _window);
    if (session.store.preference('autoRecover') == false) {
      _history.clear();
      _start = null;
      return;
    }
    if (start != null) {
      final elapsed = now.difference(start);
      if (elapsed >= const Duration(seconds: 1) && elapsed < _window) {
        _history.add((start: start, waited: elapsed));
      }
      return;
    }
    if (_history.length < 2) return;
    final previous = _history.fold(Duration.zero, (sum, item) => sum + item.waited);
    final remaining = _budget - previous;
    final delay = remaining > _minimum ? remaining : _minimum;
    // Timer truncates fractional milliseconds. Round up so the alarm
    // cannot miss the budget by a fraction and lose this recovery.
    _alarm = Timer(Duration(milliseconds: (delay.inMicroseconds + 999) ~/ 1000), () {
      if (!identical(session._waits, this) ||
          !identical(owner, session.active) ||
          !owner.waitingForMedia ||
          _start != now)
        return;
      final elapsed = session.clock().difference(now);
      if (elapsed < _minimum || elapsed > _window) return;
      final recent = _history.where((item) => now.difference(item.start) + elapsed <= _window);
      if (recent.length < 2 || recent.fold(elapsed, (sum, item) => sum + item.waited) < _budget) return;
      session._recoverLiveWait();
    });
  }
}

extension _LiveRecovery on WatchSession {
  // Only a provider-labelled, same-tier HLS alternative is safe for a
  // transient wait. Keep the active codec, audio and user preferences.
  int? _liveBackup() {
    final media = info;
    if (_disposed ||
        !singleRoom ||
        stage != Stage.playing ||
        media == null ||
        _active == null ||
        _attempted.length != 1 ||
        _original ||
        _trial != null ||
        _windowSilent ||
        systemPausing ||
        pausedByWindow ||
        canBuffer ||
        sourceAudioOnly ||
        musicStart != null ||
        media.carousel != null ||
        media.room.status != Broadcast.live ||
        media.room.finitePlayback ||
        media.room.roomRecording ||
        media.routes.isNotEmpty ||
        media.lines.length < 2 ||
        selected < 0 ||
        selected >= media.lines.length)
      return null;
    final current = media.lines[selected];
    bool plain(Line line) =>
        line.isLivePlaylist &&
        !line.audioOnly &&
        line.lease == null &&
        line.carousel == null &&
        line.hlsPair == null &&
        line.audioFile == null &&
        line.vodSequence == null &&
        line.routeId?.isNotEmpty == true &&
        line.qualityId?.isNotEmpty == true;
    if (!plain(current)) return null;
    return _alternative(
      media.lines,
      keepTier: true,
      eligible: (line) =>
          plain(line) &&
          line.routeId != current.routeId &&
          normalizedCodec(line.codec) == normalizedCodec(current.codec) &&
          !FreshLine.due(line, clock()),
    );
  }

  void _observeLiveWaits() {
    _waits?.close();
    _waits = null;
    final device = _active;
    if (device is! BufferingEvents || _liveBackup() == null) return;
    final monitor = _waits = _LiveWaits(this, device);
    monitor.listen();
  }

  bool _recoverLiveWait({bool timedOut = false}) {
    if (_variantRequest == _request || _lineRequest == _request || store.preference('autoRecover') == false)
      return false;
    final next = _liveBackup();
    if (next == null) return false;
    final decoder = _active;
    final soft =
        decoder is ConfiguredDecoder &&
        !(decoder as ConfiguredDecoder).requestedHardware &&
        software != null;
    // Short stalls can clear on their own. If the candidate never renders,
    // try the original once. A hard decoder timeout has already failed it.
    final media = info!;
    if (!timedOut) {
      _trial = _LineTrial(
        media,
        selected,
        _visit,
        catalog.profileRevision?.call(media.room.id.source),
        null,
        automatic: true,
        soft: soft,
      )..opening = next;
    }
    recovery = '正在尝试线路 ' + QualityOrder.lineNumber(media, next).toString();
    unawaited(_play(next, soft: soft));
    return true;
  }
}
