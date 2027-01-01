part of 'room_controller.dart';

/// The lengths offered (3.x `RoomTimerDialog`).
const List<int> sleepTimerPresets = [15, 30, 45, 60, 90, 120, 240, 480];

/// The longest sleep timer in minutes (365 days, 3.x).
const int sleepTimerMaxMinutes = 525600;

extension _RoomPlaybackOps on LiveRoomController {
  /// How far apart two starts of the same broadcast may be: some platforms
  /// count back from the time on air (SOOP's `BTIME`, Kugou's list).
  static const Duration _startJitter = Duration(minutes: 2);

  Future<void> _load({bool preservePause = false}) async {
    if (_disposed || _interrupted) return;
    if (_pendingInterruptionRestore case final pending?) {
      _pendingInterruptionRestore = null;
      await _restoreInterruptedMedia(pending);
      return;
    }
    if (isArchive) {
      if (_archiveOpening || _leavingArchive) return;
      final selection = archiveResumeSelection;
      if (selection == null) return;
      if (_interruptionNeedsReload) {
        _interruptionNeedsReload = false;
        await playArchive(selection);
        return;
      }
      final archive = _archive;
      if (archive == null || archive.busy) return;
      final paused = session.state.status == PlaybackStatus.paused;
      await openArchivePart(selection.partId ?? selection.recording.id, start: selection.resumeAt);
      if (paused && !_disposed && identical(archive, _archive) && !archiveChanging) await session.pause();
      return;
    }
    _interruptionNeedsReload = false;
    _armRefresh();
    final epoch = ++_epoch;
    // G03.1: only the first load is the room's entry.
    if (_startupEpoch == null) {
      _startupEpoch = epoch;
    } else {
      _startup = null;
    }
    _startWhenBack = false;
    _sawOffline = false;
    _carousel = false;
    _stage = RoomStage.loading;
    _vipCount = null;
    _failure = null;
    _catchup = null;
    _notify();
    final requested = _room.catchUp.isActive ? _room.withoutCatchUp() : _room;
    final LiveRoom fetched;
    try {
      fetched = site is LiveSiteSelectedRoomResolver
          ? await (site as LiveSiteSelectedRoomResolver).getSelectedRoomDetail(requested)
          : await site.getRoomDetail(roomId: requested.roomId);
    } on Object catch (error, stackTrace) {
      if (!_current(epoch)) return;
      _logSiteFailure('detail', error);
      developer.log('Room detail failed', name: 'LivePlay', error: error, stackTrace: stackTrace);
      // The stored identity and names stay; the state becomes pending
      // (M4 notes: a failed request is no evidence the broadcast ended).
      _room = requested.pendingAfterError();
      _stage = RoomStage.failed;
      _failure = error;
      _startup = null;
      _watchJournal.end(WatchStopReason.failed);
      await _stopStream();
      _notify();
      return;
    }
    if (!_current(epoch)) return;
    _startup?.markDetail();
    _room = fetched.withAudienceFallbackFrom(requested).fillFromDetail(requested);
    _notify();
    unawaited(_saveFollowSnapshot());
    if (!_room.isPlayableNow) {
      _stage = RoomStage.offline;
      _startup = null;
      _watchJournal.end(WatchStopReason.offline);
      await _stopStream();
      _notify();
      return;
    }
    await _startStream(epoch, preservePause: preservePause);
  }

  Future<void> _playCarousel() async {
    if (_disposed || _stage != RoomStage.offline || !carouselPlayable(_room)) return;
    final epoch = ++_epoch;
    _startup = null;
    _carousel = true;
    // As a room entry: "正在进入直播间…" while the qualities and the video
    // are fetched.
    _stage = RoomStage.loading;
    _vipCount = null;
    _failure = null;
    _notify();
    await _startStream(epoch);
  }

  Future<void> _stopStream() async {
    _qualityScope.cancel();
    _chatConnection = ChatConnection.idle;
    unawaited(danmaku.close());
    _clearSuperChats();
    if (session.state.status != PlaybackStatus.idle) await session.stop();
  }

  /// The preferred quality name for the network now.
  Future<String> _preferredQuality() async {
    final kind = await network?.call() ?? NetworkKind.other;
    final setting = kind == NetworkKind.mobile ? Settings.preferResolutionCellular : Settings.preferResolution;
    return store.settings.get<String>(setting);
  }

  Future<void> _startStream(int epoch, {bool preservePause = false}) async {
    unawaited(_qualityScope.close());
    final scope = _qualityScope = LiveQualityDiscoveryScope();
    final previous = _qualities.elementAtOrNull(_qualityIndex);
    final List<LivePlayQuality> found;
    try {
      found = _normalizeQualities(await scope.discover(site, _room));
    } on Object catch (error) {
      if (!_current(epoch)) return;
      _logSiteFailure('qualities', error);
      _unplayable(error);
      return;
    }
    if (!_current(epoch)) return;
    _startup?.markQualities();
    if (found.isEmpty) {
      final error = StreamUnavailable(site.id, 'no qualities');
      _logSiteFailure('qualities', error);
      _unplayable(error);
      return;
    }
    if (previous != null && previous.manualOnly && !found.any((q) => q.selectionId == previous.selectionId)) {
      // Preserve explicit source identity when it disappears. Resolving it may
      // fail, but retry must not silently open another tier under its label.
      found.add(previous);
    }
    final kept = previous == null ? -1 : found.indexWhere((q) => q.selectionId == previous.selectionId);
    final remembered = store.playbackPreferences.of(_room).qualityIndex(found);
    final keepCurrent = store.settings.get(Settings.rememberRoomPlaybackSelection) && kept >= 0;
    final preferred = remembered != null || keepCurrent ? null : await _preferredQuality();
    if (!_current(epoch)) return;
    _qualities = found;
    _qualityIndex =
        remembered ??
        (keepCurrent
            ? kept
            : defaultQualityIndex(found, preferred!, codec: store.settings.get(Settings.preferredVideoCodec)));
    _notify();
    final opened = await _openQuality(_qualityIndex, epoch, userChoice: false, preservePause: preservePause);
    if (!opened || !_current(epoch)) return;
    if (!_historyRecorded && site.id != SiteIds.iptv) {
      _historyRecorded = true;
      unawaited(_guard(() => store.history.record(_room, now: _now()), 'history'));
    }
    unawaited(_syncDanmaku());
    unawaited(_loadSuperChats(epoch));
  }

  void _unplayable(Object error) {
    developer.log('Room cannot play', name: 'LivePlay', error: error);
    _stage = RoomStage.unplayable;
    _failure = error;
    _startup = null;
    _watchJournal.end(WatchStopReason.failed);
    unawaited(session.stop());
    _notify();
    // U.2g c11: the room is on air, so its danmaku and super chats show
    // while the picture says why it cannot play (3.x connected them too and
    // hid them).
    if (_room.isLiveNow) {
      unawaited(_syncDanmaku(force: true));
      unawaited(_loadSuperChats(_epoch));
    }
  }

  /// Resolves quality [index] and opens it. Returns whether a stream opened.
  Future<bool> _openQuality(
    int index,
    int epoch, {
    required bool userChoice,
    bool preservePause = false,
    RoomPlaybackPreferenceToken? preferenceToken,
  }) async {
    final requested = _qualities[index];
    final LivePlayUrlResolution resolution;
    try {
      resolution = site is LivePlayRecoveryResolver && userChoice
          ? await site.resolvePlayUrlsForRecovery(detail: _room, quality: requested)
          : await site.resolvePlayUrls(detail: _room, quality: requested);
    } on Object catch (error) {
      if (!_current(epoch)) return false;
      _logSiteFailure('urls', error);
      if (userChoice && _stage == RoomStage.playing) {
        toast?.call(failureText(error));
        return false;
      }
      _unplayable(error);
      return false;
    }
    if (!_current(epoch)) return false;
    if (!userChoice) _startup?.markUrls();
    if (!resolution.hasSources) {
      final error = StreamUnavailable(site.id, 'no urls');
      _logSiteFailure('urls', error);
      if (userChoice && _stage == RoomStage.playing) {
        toast?.call(i18n('cannot_read_play_url'));
        return false;
      }
      _unplayable(error);
      return false;
    }
    // A LAN source (a home IPTV server) needs Android 17's local-network
    // permission first; refused, the user is told and the open fails as usual.
    await ensureLocalNetworkFor(resolution.lines.map((line) => line.url), toast: toast);
    if (!_current(epoch)) return false;
    if (preservePause && session.state.status == PlaybackStatus.paused) {
      _stage = RoomStage.playing;
      _notify();
      return false;
    }
    // C01.4: a confirmed tier the list does not have (a Bilibili guest in a
    // room listed as 原画 only, served 250) is named by the platform, as the
    // recorder names it, and takes the requested entry's place.
    final applied = resolveServedPlayQuality(
      platform: site.id,
      qualities: _qualities,
      requested: requested,
      resolution: resolution,
    );
    final appliedIndex = _qualities.indexWhere((q) => q.selectionId == applied.selectionId);
    final playing = appliedIndex >= 0 ? appliedIndex : index;
    if (applied.selectionId != requested.selectionId && (userChoice || !_servedToastShown)) {
      if (!userChoice) _servedToastShown = true;
      toast?.call(i18n('quality_limited_to', args: {'quality': applied.quality}));
    }
    _qualities = List.unmodifiable(List.of(_qualities)..[playing] = applied);
    _qualityIndex = playing;
    final opened = ++_opens;
    _stage = RoomStage.playing;
    _failure = null;
    _notify();
    final quality = _qualities[playing];
    final startup = userChoice ? null : _takeStartup(epoch);
    // Visitor chat may need its own browser/handshake. Start it alongside
    // the first decoder open, rather than adding that cost after playback.
    if (!userChoice) unawaited(_syncDanmaku(force: true));
    if (!_current(epoch)) return false;
    final plan = _plan(resolution);
    if (userChoice) {
      final room = _room;
      final token = preferenceToken ?? store.playbackPreferences.capture(room, quality: true);
      _preferenceCapture.arm(
        plan: plan,
        save: () => store.playbackPreferences.rememberQuality(room, requested, token: token),
      );
    } else {
      _preferenceCapture.cancel();
    }
    await session.open(
      PlaybackRequest(
        site: site.id,
        plan: plan,
        refresh: () => _refreshPlan(opened, quality),
        audioOnly: _audioOnly,
        volume: _volume(),
        volumeGainDb: RoomGain.effective(store.settings, _room),
        startup: startup,
        onTiming: startup == null ? null : _logTiming,
      ),
    );
    _preferenceCapture.observeCurrent();
    return _current(epoch);
  }

  /// The plan of [resolution]; a carousel video starts where the platform's
  /// loop is (1-1: `play_time`), also after a recovery took the next one.
  PlaybackPlan _plan(LivePlayUrlResolution resolution) => preferredRoomPlaybackPlan(
    store,
    _room,
    PlaybackPlan.of(
      site.id == SiteIds.iptv ? _withIptvHeaders(resolution) : resolution,
      codec: store.settings.get(Settings.preferredVideoCodec),
      onDemand: _room.isRecord,
      start: resolution.start,
    ),
  );

  /// IPTV lines with the user's agent (`customIptvUserAgent`) under the
  /// playlist's own headers (3.x `PlaybackHeaderResolver`: the channel's
  /// `http-user-agent` wins over the setting).
  LivePlayUrlResolution _withIptvHeaders(LivePlayUrlResolution resolution) {
    if (resolution.inputRecipe != null) return resolution;
    return LivePlayUrlResolution.lines(
      [for (final line in resolution.lines) _iptvLine(line.url, line: line)],
      appliedQualityData: resolution.appliedQualityData,
      qualityUnconfirmed: resolution.qualityUnconfirmed,
    );
  }

  LivePlayLine _iptvLine(String url, {LivePlayLine? line}) => LivePlayLine(
    url,
    headers: iptvPlayHeaders(
      userAgent: store.settings.get(Settings.customIptvUserAgent),
      room: _room.httpHeaders,
      line: line?.headers ?? const {},
    ),
    format: line?.format,
    codec: line?.codec,
    lineId: line?.lineId,
    lease: line?.lease,
  );

  /// The plan of a recovery (or a lease renewal) of open [opened], which
  /// played [quality]: the quality shown now is asked for again, and the
  /// tier the platform answers with is what the quality button names
  /// ([_showServed]).
  Future<PlaybackPlan> _refreshPlan(int opened, LivePlayQuality quality) async {
    bool current() => !_disposed && opened == _opens && _stage == RoomStage.playing;
    final requested = current() ? _qualities[_qualityIndex] : quality;
    final resolution = await site.resolvePlayUrlsForRecovery(detail: _room, quality: requested);
    if (current()) _showServed(requested, resolution);
    return _plan(resolution);
  }

  /// UPGRADES 11-1 (E06.2 c5): a recovery the platform answered with
  /// another tier (Picarto's streamer changed the profile, 720p60 →
  /// 1080p60) names the tier now played, by C01.4's rule
  /// ([resolveServedPlayQuality]: a tier outside the list takes the
  /// requested entry's place). No toast: C01.4 says it on entering and on
  /// the user's own choice only. 3.x kept the old name.
  void _showServed(LivePlayQuality requested, LivePlayUrlResolution resolution) {
    final served = resolveServedPlayQuality(
      platform: site.id,
      qualities: _qualities,
      requested: requested,
      resolution: resolution,
    );
    final found = _qualities.indexWhere((q) => q.selectionId == served.selectionId);
    final at = found >= 0 ? found : _qualityIndex;
    final shown = _qualities[at];
    if (at == _qualityIndex &&
        shown.quality == served.quality &&
        '${shown.selectionId}' == '${served.selectionId}' &&
        shown.isPlaybackUnconfirmed == served.isPlaybackUnconfirmed &&
        shown.gateway == served.gateway) {
      return;
    }
    _qualities = List.unmodifiable(List.of(_qualities)..[at] = served);
    _qualityIndex = at;
    _notify();
  }

  double _volume() {
    final settings = store.settings;
    if (settings.get(Settings.globalVolumeMute)) return 0;
    if (_interruptionVolumeOverride case final volume?) return volume;
    // 3.x's adapter forced 1.0 on phones: the system volume governs there.
    if (mobile) return 1;
    final saved = <String, double>{
      for (final MapEntry(:key, :value) in settings.get(Settings.roomVolumes).entries)
        if (value is num) key: value.toDouble(),
    };
    return roomVolume(
      platform: _room.platform,
      roomId: _room.roomId,
      saved: saved,
      globalMute: false,
      mobile: false,
      defaultDesktop: settings.get(Settings.defaultDesktopVolume),
    );
  }

  Future<void> _togglePlayback() async {
    if (_interruptionRestoring != null) {
      _cancelInterruptionRestore();
      await session.pause();
      _notify();
      return;
    }
    if (_interrupted) {
      await session.pause();
      return;
    }
    if (_interruptionNeedsReload) {
      await load();
      return;
    }
    final archive = _archive;
    if (isArchive && (archiveChanging || archive?.busy == true)) return;
    if (archive != null && session.state.status == PlaybackStatus.completed) {
      await openArchivePart(archive.video?.id ?? _archiveSelection!.recording.id, start: Duration.zero);
    } else if (_room.isRecord && session.state.status == PlaybackStatus.completed) {
      await session.seek(Duration.zero);
      await session.resume();
    } else {
      await session.togglePlayPause();
    }
  }

  Future<void> _toggleMute({bool save = true, double fallback = 0.5}) {
    final current = volume;
    if (current > 0) _volumeBeforeMute = current;
    return setVolume(current > 0 ? 0 : _volumeBeforeMute ?? fallback, save: save);
  }

  Future<void> _setVolume(double value, {bool save = false}) async {
    final volume = value.isFinite ? value.clamp(0.0, 1.0) : 1.0;
    _volumeIntentRevision++;
    _heldVolumeIntent = volume;
    if (_interruptionRestoring != null) _interruptionVolumeOverride = volume;
    if (volume > 0) _volumeBeforeMute = volume;
    await session.setVolume(volume);
    _notify();
    if (save) await saveVolume();
  }

  Future<void> _saveVolume() => _guard(() async {
    final settings = store.settings;
    final saved = Map<String, Object?>.of(settings.get(Settings.roomVolumes));
    saved[roomVolumeKey(_room.platform, _room.roomId)] = double.parse(volume.toStringAsFixed(2));
    await settings.set(Settings.roomVolumes, saved);
  }, 'room volume');

  Future<void> _setAudioOnly({required bool enabled}) async {
    if (_audioOnly == enabled) return;
    _audioOnly = enabled;
    if (!enabled && _sleepSession) {
      // Back to video ends the automatic sleep session (3.x).
      _sleepSession = false;
      setSleepTimer(enabled: false, minutes: _sleepMinutes);
    }
    _notify();
    await session.setAudioOnly(enabled: enabled);
  }

  void _setSleepTimer({required bool enabled, required int minutes}) {
    _sleepTimerFinished = false;
    _sleepMinutes = minutes.clamp(1, 525600);
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepDeadline = null;
    if (enabled && !_disposed) {
      final length = minuteLength * _sleepMinutes;
      _sleepDeadline = _now().add(length);
      _sleepTimer = Timer(length, _sleepEnded);
    } else {
      _sleepSession = false;
    }
    _notify();
  }

  void _sleepEnded() {
    _cancelInterruptionRestore();
    _sleepTimerFinished = true;
    _sleepTimer = null;
    _sleepDeadline = null;
    _sleepSession = false;
    unawaited(session.pause());
    toast?.call(i18n('room_playback_timer_finished'));
    _notify();
  }

  // ---- IPTV catch-up ----

  Future<String?> _playCatchup(EpgProgramme programme) async {
    if (site.id != SiteIds.iptv || _stage != RoomStage.playing) return 'catchup_unavailable';
    final now = _now();
    final phase = classifyIptvProgramme(start: programme.start, stop: programme.stop, now: now);
    if (phase == IptvProgrammePhase.scheduled) return 'program_scheduled_hint';
    if (phase == IptvProgrammePhase.live) {
      await backToLive();
      return null;
    }
    final catchUp = _room.catchUp;
    final availability = evaluateIptvCatchupAvailability(
      programmeStop: programme.stop,
      now: now,
      mode: catchUp.mode,
      source: catchUp.source,
      days: catchUp.days,
    );
    if (availability != IptvCatchupAvailability.available) return 'catchup_unavailable';
    final live = (_room.link ?? _room.data?.toString() ?? '').trim();
    final String url;
    try {
      url = buildIptvCatchupUrl(
        originalUrl: live,
        start: programme.start,
        stop: programme.stop,
        type: CatchupUrlType.playseek,
        now: now,
        mode: catchUp.mode,
        source: catchUp.source,
        correctionHours: catchUp.correctionHours,
      );
    } on Object {
      return 'invalid_play_url';
    }
    final epoch = _epoch;
    _catchup = programme;
    _room = _room.copyWith(
      catchUp: CatchUp(
        url: url,
        active: true,
        start: programme.start.millisecondsSinceEpoch,
        end: programme.stop.millisecondsSinceEpoch,
        mode: catchUp.mode,
        source: catchUp.source,
        days: catchUp.days,
        correctionHours: catchUp.correctionHours,
      ),
    );
    _notify();
    await ensureLocalNetworkFor([url], toast: toast);
    if (!_current(epoch)) return 'play_video_failed';
    await session.open(
      PlaybackRequest(
        site: site.id,
        plan: PlaybackPlan.of(LivePlayUrlResolution.lines([_iptvLine(url)]), onDemand: true),
        audioOnly: _audioOnly,
        volume: _volume(),
      ),
    );
    return _current(epoch) ? null : 'play_video_failed';
  }

  Future<void> _backToLive() async {
    if (_catchup == null) return;
    _catchup = null;
    _room = _room.withoutCatchUp();
    _notify();
    await _startStream(_epoch);
  }

  Future<void> _selectQuality(int index) async {
    if (_disposed || isArchive && archiveChanging) return;
    if (_archive case final archive?) {
      if (index >= 0 && index < _qualities.length && !archive.busy) {
        await archive.selectQuality('${_qualities[index].id}');
      }
      return;
    }
    if (_switching || _switchingLine || index < 0 || index >= _qualities.length) return;
    if (_stage != RoomStage.playing) return;
    if (index == _qualityIndex) {
      if (session.state.status == PlaybackStatus.playing) {
        await _writePlaybackPreference(() => store.playbackPreferences.rememberQuality(_room, _qualities[index]));
      }
      return;
    }
    _switching = true;
    _notify();
    try {
      final token = store.playbackPreferences.capture(_room, quality: true);
      await _openQuality(index, _epoch, userChoice: true, preferenceToken: token);
    } finally {
      _switching = false;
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

  Future<void> _resetQualityPreference() async {
    if (_disposed || isArchive || _interrupted || _switching || _switchingLine) return;
    _preferenceCapture.cancel();
    final room = _room;
    final epoch = _epoch;
    final opened = _opens;
    if (!await _writePlaybackPreference(() => store.playbackPreferences.resetQuality(room))) return;
    if (!_current(epoch) || _opens != opened || _room.identityKey != room.identityKey) return;
    _qualities = const [];
    await load();
  }

  Future<void> _resetLinePreference() async {
    if (_disposed || isArchive || _interrupted || _switching || _switchingLine) return;
    _preferenceCapture.cancel();
    final room = _room;
    final epoch = _epoch;
    final opened = _opens;
    if (!await _writePlaybackPreference(() => store.playbackPreferences.resetLine(room))) return;
    if (_current(epoch) && _opens == opened && _room.identityKey == room.identityKey) await load();
  }

  Future<void> _selectLine(int index) async {
    if (_switching || _switchingLine) return;
    final plan = session.plan;
    if (plan == null || index < 0 || index >= plan.sources.length) return;
    final source = plan.sources[index];
    if (index == session.state.lineIndex && session.state.status == PlaybackStatus.playing) {
      if (source is LineSource && !isArchive) {
        await _writePlaybackPreference(() => store.playbackPreferences.rememberLine(_room, source.line));
      }
      return;
    }
    if (source is LineSource && !isArchive) {
      final room = _room;
      final token = store.playbackPreferences.capture(room, quality: false);
      _preferenceCapture.arm(
        plan: plan,
        source: source,
        save: () => store.playbackPreferences.rememberLine(room, source.line, token: token),
      );
    }
    _switchingLine = true;
    _notify();
    try {
      await session.selectLine(index);
      _preferenceCapture.observeCurrent();
    } finally {
      _switchingLine = false;
      _notify();
    }
  }

  // Manual and automatic recovery share a per-room switch guard.
  static final _switchingProxy = Expando<bool>();

  Future<bool> _tryProxyFailover(String reason) async {
    final switchNode = onProxyFailover;
    if (_disposed || _interrupted || isArchive || switchNode == null || _switchingProxy[this] == true) return false;
    _switchingProxy[this] = true;
    try {
      return await switchNode(site.id, reason);
    } on Object {
      return false;
    } finally {
      _switchingProxy[this] = null;
    }
  }

  Future<void> _retry() async {
    if (isArchive) {
      await load(preservePause: true);
      return;
    }
    if (_stage == RoomStage.playing && session.state.status == PlaybackStatus.error) {
      final failure = session.state.failure;
      if (failure != SourceFailureKind.terminal) {
        final switched = await _tryProxyFailover('manual_retry');
        if (_disposed || _interrupted) return;
        if (switched) {
          await load();
          return;
        }
        await session.retry(refreshFirst: true);
        return;
      }
    }
    await load();
  }

  Future<void> _refreshDetail() async {
    if (isArchive) return;
    if (_interrupted || _disposed || _stage == RoomStage.loading) return;
    final epoch = _epoch;
    LiveRoom fetched;
    try {
      fetched = switch (site) {
        final LiveSiteSelectedRoomResolver selected => await selected.getSelectedRoomDetail(_room, refresh: true),
        final LiveSiteRoomRefresher refresher => await refresher.getRoomDetailForRefresh(roomId: _room.roomId),
        _ => await site.getRoomDetail(roomId: _room.roomId),
      };
    } on Object catch (error) {
      developer.log('Room refresh failed', name: 'LivePlay', error: error);
      return;
    }
    if (!_current(epoch) || fetched.isLiveStatusPending) return;
    final playing = _stage == RoomStage.playing;
    // A room that came on air starts playing (U.2g c8); a failed stream of a
    // broadcast that ended is reloaded. A room on air whose stream is
    // withheld keeps its danmaku; it is tried again by "重试". A carousel
    // video gives way to the broadcast when the streamer comes on air.
    final reload =
        (!playing && _stage != RoomStage.unplayable && fetched.isPlayableNow) ||
        (playing && !fetched.isPlayableNow && session.state.status == PlaybackStatus.error) ||
        (playing && _carousel && fetched.isPlayableNow);
    if (reload && (mayAutoStart?.call() ?? true)) {
      await load();
      return;
    }
    // Away from the app: only the state is updated; the start waits.
    if (reload) _startWhenBack = true;
    // A new broadcast while the session went on (C01.6): its danmaku
    // arguments may have changed, and the old connection may not end
    // (SHOWROOM, Kilakila, TwitCasting keep it open).
    final newBroadcast = playing && !reload && _isNewBroadcast(fetched);
    final argumentsRetired =
        playing &&
        !reload &&
        _room.danmakuData != null &&
        fetched.broadcastId != null &&
        fetched.broadcastId != _room.broadcastId &&
        fetched.danmakuData == null;
    if (newBroadcast || !fetched.isLiveNow) _vipCount = null;
    if (playing && !reload) _sawOffline = !fetched.isPlayableNow;
    _room = _room.mergeFrom(fetched).withAudienceFallbackFrom(_room);
    _notify();
    if (!playing || reload) return;
    if (newBroadcast || argumentsRetired) {
      unawaited(_renewDanmaku('a new broadcast'));
    } else if (danmaku.status == DanmakuStatus.closed) {
      // A refresh with arguments was merged in; one without asks the entry.
      unawaited(fetched.danmakuData == null ? _renewDanmaku('a closed connection') : _syncDanmaku(force: true));
    }
  }

  /// Whether [fetched] is another broadcast than the one playing: its start
  /// moved, or the room is on air again after a refresh found it off.
  bool _isNewBroadcast(LiveRoom fetched) {
    if (!fetched.isPlayableNow) return false;
    if (_sawOffline) return true;
    if (_room.broadcastId != null && fetched.broadcastId != null) return _room.broadcastId != fetched.broadcastId;
    final before = _room.startedAt;
    final after = fetched.startedAt;
    return before != null && after != null && after.difference(before).abs() > _startJitter;
  }

  /// A followed room's card gets the fresh detail (3.x
  /// `_updateFavoriteRoomSnapshot`); rooms not followed are untouched.
  Future<void> _saveFollowSnapshot() => _guard(() => store.follows.update([_room]), 'follow snapshot');
}
