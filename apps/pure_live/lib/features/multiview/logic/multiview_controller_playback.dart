part of 'multiview_controller.dart';

extension _MultiviewControllerPlayback on MultiviewController {
  /// Fetches and plays [picked] in cell [index], preserving audio focus for automatic changes.
  Future<void> _assign(int index, LiveRoom picked, {bool automatic = false, LivePlayQuality? preferredQuality}) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final hadPending = !_restoring && _savedRooms.isNotEmpty;
    if (_interrupted) {
      if (!automatic) {
        if (!_restoring) _savedRooms = const [];
        if (cell._journalRoomKey != picked.identityKey) _closeWatchJournal(cell);
        cell
          .._epoch += 1
          .._scope?.cancel()
          .._scope = null
          .._room = picked
          .._site = siteOf(picked.platform)
          .._stage = CellStage.resolving
          .._failure = null
          .._qualities = const []
          .._volume = _roomVolume(picked)
          .._interruptionNeedsReload = true;
        _deferredAssignments.add(cell);
        if (hadPending) unawaited(_save());
        _notify();
      }
      return;
    }
    if (_overlay.isHidden(cell)) {
      if (!_restoring) _savedRooms = const [];
      _overlay.deferAssignment(cell, picked, automatic: automatic, quality: preferredQuality);
      return;
    }
    if (cell._journalRoomKey != picked.identityKey) _closeWatchJournal(cell);
    final wanted = preferredQuality ?? (cell.room?.identityKey == picked.identityKey ? cell._requestedQuality : null);
    cell
      .._requestedQuality = wanted
      .._interruptionNeedsReload = false
      .._autoSwitch.setRoom(picked, automatic: automatic);
    final volume = automatic ? cell._volume : _roomVolume(picked);
    final epoch = ++cell._epoch;
    cell._scope?.cancel();
    cell._scope = null;
    if (!_restoring) _savedRooms = const [];
    final site = siteOf(picked.platform);
    cell
      .._room = picked
      .._site = site
      .._failure = null
      .._qualities = const []
      .._qualityIndex = 0
      .._switching = false
      .._volume = volume
      .._stage = site == null ? CellStage.failed : CellStage.resolving;
    if (site == null) cell._failure = UnsupportedPlatform(picked.platform);
    if (hadPending) unawaited(_save());
    if (site case final LiveSiteCookieRefusals refusals when !_refusals.containsKey(picked.platform)) {
      // B-7: a refused cookie is said once, not once per cell.
      _refusals[picked.platform] = refusals.cookieRefusals.listen((_) {
        if (!_disposed) toast?.call(cookieRecoveryMessage(picked.platform));
      });
    }
    _notify();
    final previous = cell._session;
    if (previous != null && previous.state.status != PlaybackStatus.idle) await previous.stop();
    if (site == null) {
      cell._watchJournal?.end(WatchStopReason.failed);
      return;
    }
    if (!_current(cell, epoch)) return;

    final LiveRoom detail;
    try {
      detail = switch (site) {
        final LiveSiteSelectedRoomResolver selected => await selected.getSelectedRoomDetail(picked),
        final LiveSiteRecordRoomResolver strict => await strict.getRoomDetailForRecording(roomId: picked.roomId),
        _ => await site.getRoomDetail(roomId: picked.roomId),
      };
    } on Object catch (error, stackTrace) {
      if (!_current(cell, epoch)) return;
      developer.log('Room detail failed', name: 'Multiview', error: error, stackTrace: stackTrace);
      cell._room = picked.pendingAfterError();
      _fail(cell, error);
      return;
    }
    if (!_current(cell, epoch)) return;
    final room = cell._room = detail.withAudienceFallbackFrom(picked).fillFromDetail(picked);
    unawaited(_guard(() => store.follows.update([room]), 'follow snapshot'));
    if (!room.isPlayableNow) {
      cell._stage = CellStage.offline;
      cell._watchJournal?.end(WatchStopReason.offline);
      _notify();
      unawaited(_syncDanmaku());
      unawaited(_save());
      return;
    }
    await _play(
      cell,
      epoch,
      site,
      room,
      preserveAudioFocus: automatic,
      preservePause: automatic,
      preferredQuality: wanted,
    );
  }

  /// A carousel cell's "播放轮播" (E06.2 c1, as the live room's): the video
  /// in rotation from the platform's `play_time`; the room stays offline in
  /// the model, so follows and recording are untouched.
  Future<void> _playCarousel(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final site = cell._site;
    final room = cell._room;
    if (cell._stage != CellStage.offline || site == null || room == null || !carouselPlayable(room)) return;
    final epoch = ++cell._epoch;
    cell
      .._stage = CellStage.resolving
      .._failure = null;
    _notify();
    await _play(cell, epoch, site, room);
  }

  /// The qualities of [room] and its stream in [cell], then the sound and
  /// the danmaku.
  Future<void> _play(
    MultiviewCell cell,
    int epoch,
    LiveSite site,
    LiveRoom room, {
    bool preserveAudioFocus = false,
    bool preservePause = false,
    LivePlayQuality? preferredQuality,
  }) async {
    final scope = cell._scope = LiveQualityDiscoveryScope();
    final List<LivePlayQuality> found;
    try {
      found = _normalizeQualities(await scope.discover(site, room));
    } on Object catch (error) {
      if (!_current(cell, epoch)) return;
      _fail(cell, error);
      return;
    } finally {
      if (identical(cell._scope, scope)) cell._scope = null;
      unawaited(scope.close());
    }
    if (!_current(cell, epoch)) return;
    if (found.isEmpty) {
      _fail(cell, StreamUnavailable(site.id, 'no qualities'));
      return;
    }
    if (preferredQuality?.manualOnly == true && !found.any((q) => q.selectionId == preferredQuality!.selectionId)) {
      found.add(preferredQuality!);
    }
    cell._qualities = found;
    final small = !_overlay.config.enabled && _layout == MultiviewLayout.focus && _cells.indexOf(cell) != _focused;
    final kept = preferredQuality == null ? -1 : found.indexWhere((q) => q.selectionId == preferredQuality.selectionId);
    final quality =
        store.playbackPreferences.of(room).qualityIndex(found) ??
        (kept >= 0 && store.settings.get(Settings.rememberRoomPlaybackSelection)
            ? kept
            : (_smallCellsLowQuality && small ? defaultQualityIndex(found, '流畅') : _normalQuality(cell)));
    final opened = await _openQuality(cell, quality, epoch, manual: false, preservePause: preservePause);
    if (!opened || !_current(cell, epoch)) return;
    final position = _cells.indexOf(cell);
    // A small cell of the focus layout starts silent (3.x); elsewhere the
    // new cell becomes the sound.
    if (!preserveAudioFocus &&
        (_layout != MultiviewLayout.focus || position == _focused) &&
        (!_overlay.config.enabled || position == _overlay.projection?.mainIndex)) {
      await setAudioFocus(position);
    } else {
      _applyVolumes();
    }
    unawaited(_syncDanmaku());
    unawaited(_save());
  }

  int _normalQuality(MultiviewCell cell) =>
      (cell.room == null ? null : store.playbackPreferences.of(cell.room!).qualityIndex(cell.qualities)) ??
      defaultQualityIndex(
        cell.qualities,
        preferLowQuality && _layout != MultiviewLayout.single ? '流畅' : store.settings.get(Settings.preferResolution),
        codec: store.settings.get(Settings.preferredVideoCodec),
      );

  void _fail(MultiviewCell cell, Object error) {
    cell
      .._stage = CellStage.failed
      .._failure = error
      .._qualities = const []
      .._switching = false;
    cell._watchJournal?.end(WatchStopReason.failed);
    final session = cell._session;
    if (session != null && session.state.status != PlaybackStatus.idle) unawaited(session.stop());
    _notify();
    unawaited(_syncDanmaku());
  }

  /// Resolves quality [index] of [cell] and opens it in the cell's session.
  Future<bool> _openQuality(
    MultiviewCell cell,
    int index,
    int epoch, {
    required bool manual,
    bool preservePause = false,
    RoomPlaybackPreferenceToken? preferenceToken,
  }) async {
    final site = cell._site;
    final room = cell._room;
    if (site == null || room == null) return false;
    final requested = cell._qualities[index];
    final LivePlayUrlResolution resolution;
    try {
      resolution = manual
          ? await site.resolvePlayUrlsForRecovery(detail: room, quality: requested)
          : await site.resolvePlayUrls(detail: room, quality: requested);
    } on Object catch (error) {
      if (!_current(cell, epoch)) return false;
      if (cell.playing) {
        // A failed switch keeps the stream that plays.
        if (manual) toast?.call(failureText(error));
        return false;
      }
      _fail(cell, error);
      return false;
    }
    if (!_current(cell, epoch)) return false;
    if (!resolution.hasSources) {
      if (cell.playing) {
        if (manual) toast?.call(i18n('cannot_read_play_url'));
        return false;
      }
      _fail(cell, StreamUnavailable(site.id, 'no urls'));
      return false;
    }
    // A LAN source (a home IPTV server) needs Android 17's local-network
    // permission first; refused, the user is told and the open fails as usual.
    await ensureLocalNetworkFor(resolution.lines.map((line) => line.url), toast: toast);
    if (!_current(cell, epoch)) return false;
    if (preservePause && cell._session?.state.status == PlaybackStatus.paused) {
      cell._stage = CellStage.playing;
      _notify();
      return false;
    }
    // C01.4: the live room's rule (a confirmed tier outside the list is
    // named by the platform); only a quality picked by hand is answered with
    // a toast, so cells entering together stay quiet.
    if (_overlay.deferResolved(cell, requested)) {
      return false;
    }
    final applied = resolveServedPlayQuality(
      platform: site.id,
      qualities: cell._qualities,
      requested: requested,
      resolution: resolution,
    );
    final appliedIndex = cell._qualities.indexWhere((q) => q.selectionId == applied.selectionId);
    final playing = appliedIndex >= 0 ? appliedIndex : index;
    if (manual && applied.selectionId != requested.selectionId) {
      toast?.call(i18n('quality_limited_to', args: {'quality': platformQualityName(applied.quality)}));
    }
    cell
      .._qualities = List.unmodifiable(List.of(cell._qualities)..[playing] = applied)
      .._qualityIndex = playing
      .._requestedQuality = applied
      .._stage = CellStage.playing
      .._failure = null;
    final opened = ++cell._opens;
    final session = cell._session ??= newSession();
    _bindWatchJournal(cell, session, room);
    cell._autoPlayback ??= session.states.listen((_) => _syncAutoSwitch(cell));
    _notify();
    final quality = cell._qualities[playing];
    session.setPresentationVisible(visible: !cell._offscreen && !_overlay.isHidden(cell));
    final plan = _plan(room, resolution);
    final capture = cell._preferenceCapture!;
    if (manual) {
      final token = preferenceToken ?? store.playbackPreferences.capture(room, quality: true);
      capture.arm(
        plan: plan,
        save: () => store.playbackPreferences.rememberQuality(room, requested, token: token),
      );
    } else {
      capture.cancel();
    }
    await session.open(
      PlaybackRequest(
        site: site.id,
        plan: plan,
        refresh: () => _refreshPlan(cell, epoch, opened, site, room, quality),
        audioOnly: cell._offscreen || _overlay.isHidden(cell),
        volume: _audibleVolume(cell),
        volumeGainDb: RoomGain.effective(store.settings, room),
      ),
    );
    capture.observeCurrent();
    return _current(cell, epoch);
  }

  /// The plan of a recovery of [cell]'s open [opened], which played
  /// [quality]; the tier the platform answers with is what the cell names
  /// (UPGRADES 11-1, E06.2 c5, as the live room: C01.4's rule, no toast).
  Future<PlaybackPlan> _refreshPlan(
    MultiviewCell cell,
    int epoch,
    int opened,
    LiveSite site,
    LiveRoom room,
    LivePlayQuality quality,
  ) async {
    bool current() => _current(cell, epoch) && cell._opens == opened && cell.playing;
    final requested = current() ? cell._qualities[cell._qualityIndex] : quality;
    final resolution = await site.resolvePlayUrlsForRecovery(detail: room, quality: requested);
    if (current()) {
      final served = resolveServedPlayQuality(
        platform: site.id,
        qualities: cell._qualities,
        requested: requested,
        resolution: resolution,
      );
      final found = cell._qualities.indexWhere((q) => q.selectionId == served.selectionId);
      final at = found >= 0 ? found : cell._qualityIndex;
      final shown = cell._qualities[at];
      if (at != cell._qualityIndex ||
          shown.quality != served.quality ||
          '${shown.selectionId}' != '${served.selectionId}' ||
          shown.isPlaybackUnconfirmed != served.isPlaybackUnconfirmed ||
          shown.gateway != served.gateway) {
        cell
          .._qualities = List.unmodifiable(List.of(cell._qualities)..[at] = served)
          .._qualityIndex = at;
        _notify();
      }
    }
    return _plan(room, resolution);
  }

  /// The plan of [resolution]; a carousel video starts where the loop is
  /// (1-1: `play_time`), also after a recovery took the next one.
  PlaybackPlan _plan(LiveRoom room, LivePlayUrlResolution resolution) => preferredRoomPlaybackPlan(
    store,
    room,
    PlaybackPlan.of(
      resolution,
      codec: store.settings.get(Settings.preferredVideoCodec),
      onDemand: room.isRecord,
      start: resolution.start,
    ),
  );

  /// Plays quality [qualityIndex] in cell [index]; the old stream plays
  /// until the new one resolves.
  Future<void> _selectQuality(int index, int qualityIndex) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    await _switchQuality(_cells[index], qualityIndex, manual: true);
  }

  Future<void> _switchQuality(MultiviewCell cell, int qualityIndex, {required bool manual}) async {
    if (_disposed || !cell.playing || cell._switching) return;
    if (qualityIndex < 0 || qualityIndex >= cell._qualities.length) return;
    if (qualityIndex == cell._qualityIndex) {
      if (manual && cell.playback.status == PlaybackStatus.playing && cell.room != null) {
        await _writePlaybackPreference(
          () => store.playbackPreferences.rememberQuality(cell.room!, cell._qualities[qualityIndex]),
        );
      }
      return;
    }
    cell._switching = true;
    _notify();
    try {
      final token = manual && cell.room != null ? store.playbackPreferences.capture(cell.room!, quality: true) : null;
      await _openQuality(cell, qualityIndex, cell._epoch, manual: manual, preferenceToken: token);
    } finally {
      cell._switching = false;
      _notify();
    }
  }

  Future<bool> _writePlaybackPreference(Future<void> Function() write) async {
    try {
      await write();
      return true;
    } on Object catch (error) {
      developer.log('Playback preference write failed: ${error.runtimeType}', name: 'PlaybackPreferences');
      if (!_disposed) toast?.call(i18n('playback_room_preferences_failed'));
      return false;
    }
  }

  /// Restores this room's quality to the current global default.
  Future<void> _resetQualityPreference(int index) async {
    if (_disposed || index < 0 || index >= _cells.length || _interrupted) return;
    final cell = _cells[index];
    final room = cell.room;
    if (room == null) return;
    final epoch = cell._epoch;
    final opened = cell._opens;
    cell._preferenceCapture?.cancel();
    if (!await _writePlaybackPreference(() => store.playbackPreferences.resetQuality(room))) return;
    if (!_current(cell, epoch) || cell._opens != opened || cell.room?.identityKey != room.identityKey) return;
    cell._requestedQuality = null;
    await assign(_cells.indexOf(cell), room);
  }

  /// Restores only this room's line to the platform/global ordering.
  Future<void> _resetLinePreference(int index) async {
    if (_disposed || index < 0 || index >= _cells.length || _interrupted) return;
    final cell = _cells[index];
    final room = cell.room;
    if (room == null) return;
    final epoch = cell._epoch;
    final opened = cell._opens;
    cell._preferenceCapture?.cancel();
    if (!await _writePlaybackPreference(() => store.playbackPreferences.resetLine(room))) return;
    if (!_current(cell, epoch) || cell._opens != opened || cell.room?.identityKey != room.identityKey) return;
    await retry(_cells.indexOf(cell), reload: true);
  }

  /// Plays line [line] of cell [index].
  Future<void> _selectLine(int index, int line) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final session = _cells[index]._session;
    if (session == null || !_cells[index].playing) return;
    final cell = _cells[index];
    final plan = session.plan;
    if (plan == null || line < 0 || line >= plan.sources.length) return;
    final source = plan.sources[line];
    final room = cell.room;
    if (line == session.state.lineIndex && cell.playback.status == PlaybackStatus.playing) {
      if (source is LineSource && room != null) {
        await _writePlaybackPreference(() => store.playbackPreferences.rememberLine(room, source.line));
      }
      return;
    }
    if (source is LineSource && room != null) {
      final token = store.playbackPreferences.capture(room, quality: false);
      cell._preferenceCapture?.arm(
        plan: plan,
        source: source,
        save: () => store.playbackPreferences.rememberLine(room, source.line, token: token),
      );
    }
    await session.selectLine(line);
    cell._preferenceCapture?.observeCurrent();
  }

  /// Pauses or resumes cell [index].
  Future<void> _togglePlay(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final session = cell._session;
    if (_overlay.isHidden(cell)) {
      _overlay.manualPause(cell);
      await session?.pause();
      return;
    }
    if (_interrupted) {
      await session?.pause();
      return;
    }
    if (cell._interruptionNeedsReload && cell.room != null) {
      await assign(
        index,
        cell.room!,
        automatic: true,
        preferredQuality: cell.qualities.elementAtOrNull(cell.qualityIndex),
      );
      return;
    }
    if (session == null || !_cells[index].playing) return;
    await session.togglePlayPause();
  }

  /// Plays cell [index] again: the stream when only playback failed, else
  /// the whole room (the retry and refresh buttons).
  Future<void> _retry(int index, {bool reload = false}) async {
    if (_disposed || _interrupted || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final room = cell.room;
    if (room == null) return;
    final session = cell._session;
    if (!reload &&
        cell.playing &&
        session != null &&
        session.state.status == PlaybackStatus.error &&
        session.state.failure != SourceFailureKind.terminal) {
      await session.retry();
      return;
    }
    await assign(index, room, preferredQuality: cell.qualities.elementAtOrNull(cell.qualityIndex));
  }

  void _closeWatchJournal(MultiviewCell cell) {
    cell._watchJournal?.close();
    cell._preferenceCapture?.dispose();
    cell
      .._watchJournal = null
      .._preferenceCapture = null
      .._journalRoomKey = null;
  }

  void _bindWatchJournal(MultiviewCell cell, PlaybackSession session, LiveRoom room) {
    if (identical(cell._watchJournal?.session, session) && cell._journalRoomKey == room.identityKey) return;
    _closeWatchJournal(cell);
    final key = cell._journalRoomKey = room.identityKey;
    cell._preferenceCapture = PlaybackPreferenceCapture(
      session: session,
      current: () =>
          !_disposed &&
          !_interrupted &&
          !_overlay.isHidden(cell) &&
          _cells.contains(cell) &&
          identical(cell._session, session) &&
          cell.room?.identityKey == key &&
          cell.playing,
    );
    cell._watchJournal = WatchJournalRecorder(
      store: store,
      session: session,
      room: () => cell.room,
      now: _now,
      mayStart: () =>
          !_disposed &&
          !_interrupted &&
          !_overlay.isHidden(cell) &&
          _cells.contains(cell) &&
          identical(cell._session, session) &&
          cell.room?.identityKey == key &&
          cell.playing,
    );
  }
}

/// [qualities] without blank labels and repeated options (3.x
/// `normalizePlayQualities`).
List<LivePlayQuality> _normalizeQualities(List<LivePlayQuality> qualities) {
  final seen = <String>{};
  return [
    for (final quality in qualities)
      if (quality.quality.trim().isNotEmpty && seen.add('${quality.selectionId}')) quality,
  ];
}
