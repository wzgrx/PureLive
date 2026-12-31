part of 'room_controller.dart';

extension _RoomLifecycleOps on LiveRoomController {
  static const List<Setting<Object>> _filterSettings = [
    Settings.collapseRepeatedDanmaku,
    Settings.repeatedDanmakuWindowSeconds,
    Settings.enableDanmakuSimilarityFilter,
    Settings.danmakuSimilarityThreshold,
    Settings.danmakuSimilarityCacheDuration,
    Settings.danmakuSimilarityMaxCacheSize,
    Settings.blockEmoteOnlyDanmaku,
    Settings.blockLongDanmaku,
    Settings.blockLongDanmakuLength,
    Settings.danmakuColoredOnly,
    Settings.danmakuMinUserLevel,
    Settings.danmakuMinFansLevel,
    Settings.filterDouyuSuspectedAutomatedMessages,
  ];

  void _logRecovery(PlaybackState state) {
    final failure = _failureDiagnostics.update(state);
    if (failure != null) {
      final line =
          'playback-engine-failure site=${site.id} room=${LiveRoomController.roomTag(_room.platform, _room.roomId)} $failure';
      AppLog.instance.warning('playback', line);
    }
    final attempt = state.recovery;
    if (attempt > _loggedRecovery) {
      final line = 'recovering #$attempt ${state.recoveryCause ?? '-'}';
      AppLog.instance.info('playback', line);
      debugPrint('playback: $line');
      final cause = state.recoveryCause;
      if (attempt % 3 == 2 &&
          onProxyFailover != null &&
          cause != null &&
          const {'playback_stall_timeout', 'buffering_stall_timeout', 'live_source_completed'}.contains(cause)) {
        unawaited(_recoverWithProxy(cause));
      }
    }
    _loggedRecovery = attempt;
  }

  Future<void> _recoverWithProxy(String cause) async {
    final epoch = _epoch;
    if (!await _tryProxyFailover(cause) || _disposed || _interrupted || epoch != _epoch) return;
    toast?.call(i18n('mini_window_reconnecting'));
    unawaited(session.retry(refreshFirst: true));
  }

  /// G03.1: one app log line per timed open (the room's entry), also on
  /// logcat (`adb logcat -s flutter | grep playback-timing`):
  /// `playback-timing site=bilibili room=1a2b3c route=direct engine=new
  /// result=playing detail=312 qualities=0 urls=405 engineReady=180 input=2
  /// load=96 firstFrame=640 playing=702 total=1697`.
  void _logTiming(PlaybackTiming timing) {
    final line = timing.line(room: LiveRoomController.roomTag(_room.platform, _room.roomId));
    AppLog.instance.info('playback', line);
    debugPrint(line);
  }

  void _logSiteFailure(String phase, Object error) {
    final kind = error is SiteError ? error.kind : error.runtimeType.toString();
    final code = switch (error) {
      ApiChanged(code: final code?) => ' code=${code.name}',
      StreamUnavailable(code: final code?) => ' code=${code.name}',
      _ => '',
    };
    final line =
        'playback-failure site=${site.id} room=${LiveRoomController.roomTag(_room.platform, _room.roomId)} phase=$phase kind=$kind$code';
    // Only stable types and a room hash: never the exception detail,
    // request headers, URLs, cookies or account identifiers.
    AppLog.instance.warning('playback', line);
  }

  Future<void> _start() async {
    if (_started || _disposed) return;
    _started = true;
    _subscriptions
      ..add(session.states.listen(_logRecovery))
      ..add(danmaku.events.listen(_onDanmaku))
      ..add(store.blockLists.watch(BlockKind.keyword).listen((_) => unawaited(_reloadFilter())))
      ..add(store.blockLists.watch(BlockKind.user).listen((_) => unawaited(_reloadFilter())))
      ..add(store.secrets.cookieChanges.listen((platform) => unawaited(_onLoginChanged(platform))));
    for (final setting in _filterSettings) {
      _subscriptions.add(store.settings.watch(setting).skip(1).listen((_) => unawaited(_reloadFilter())));
    }
    for (final setting in [Settings.enableDanmakuDisplay, Settings.enablePipDanmaku]) {
      _subscriptions.add(store.settings.watch(setting).skip(1).listen((_) => unawaited(_syncDanmaku())));
    }
    // A08.6 c3: the settings page changes it for the rooms already open.
    _subscriptions.add(store.settings.watch(Settings.showChatGifts).skip(1).listen(_onShowGifts));
    _subscriptions.add(
      store.settings
          .watch(Settings.roomVolumeGains)
          .skip(1)
          .listen(
            (_) => unawaited(
              _guard(() => session.setVolumeGainDb(RoomGain.effective(store.settings, _room)), 'room gain'),
            ),
          ),
    );
    _subscriptions.add(
      store.settings
          .watch(Settings.volumeBoostDb)
          .skip(1)
          .listen(
            (_) => unawaited(
              _guard(() => session.setVolumeGainDb(RoomGain.effective(store.settings, _room)), 'room gain'),
            ),
          ),
    );
    // A08.12: "只显示值钱的礼物" takes the cheap gift lines away at once.
    _subscriptions.add(store.settings.watch(Settings.chatGiftsAboveTier).skip(1).listen(_onGiftTier));
    _subscriptions.add(store.settings.watch(Settings.superChatIncludesMembership).skip(1).listen(_onMembershipCards));
    // B-7 (E06.2 c4): the platform refused the stored cookie and plays on
    // anonymously; it reports each cookie once, and the room says so.
    if (site case final LiveSiteCookieRefusals refusals) {
      _subscriptions.add(refusals.cookieRefusals.listen((_) => _onCookieRefused()));
    }
    // YouTube's connection reads "show all chat" when it starts (C01.6).
    if (site.id == SiteIds.youtube) {
      _subscriptions.add(
        store.settings.watch(Settings.youtubeShowAllChat).skip(1).listen((_) => unawaited(_syncDanmaku(force: true))),
      );
    }
    await _reloadFilter();
    if (_disposed) return;
    _initialized = true;
    if (_interrupted) {
      return;
    }
    if (_archiveSelection case final selection?) {
      if (_archiveOpening || _leavingArchive || _archive != null) return;
      await playArchive(selection);
      return;
    }
    if (sleepSessionOnStart) {
      _audioOnly = true;
      _sleepSession = true;
      setSleepTimer(enabled: true, minutes: store.settings.get(Settings.asmrSleepMinutes));
    }
    _armRefresh();
    await load();
  }

  Future<void> _reloadFilter() async {
    final settings = store.settings;
    final keywords = await store.blockLists.list(BlockKind.keyword);
    final users = await store.blockLists.list(BlockKind.user);
    if (_disposed) return;
    _filter.settings = DanmakuFilterSettings(
      collapseRepeated: settings.get(Settings.collapseRepeatedDanmaku),
      repeatedWindowSeconds: settings.get(Settings.repeatedDanmakuWindowSeconds),
      similarityEnabled: settings.get(Settings.enableDanmakuSimilarityFilter),
      similarityThreshold: settings.get(Settings.danmakuSimilarityThreshold),
      similarityCacheSeconds: settings.get(Settings.danmakuSimilarityCacheDuration),
      similarityMaxCacheSize: settings.get(Settings.danmakuSimilarityMaxCacheSize),
      blockedUsers: users,
      blockedKeywords: keywords,
      blockEmoteOnly: settings.get(Settings.blockEmoteOnlyDanmaku),
      blockLong: settings.get(Settings.blockLongDanmaku),
      blockLongLength: settings.get(Settings.blockLongDanmakuLength),
      coloredOnly: settings.get(Settings.danmakuColoredOnly),
      minUserLevel: settings.get(Settings.danmakuMinUserLevel),
      minFansLevel: settings.get(Settings.danmakuMinFansLevel),
      filterSuspectedAutomated: settings.get(Settings.filterDouyuSuspectedAutomatedMessages),
    );
  }

  void _disposeResources() {
    _watchJournal.close();
    _preferenceCapture.dispose();
    _unregisterInterruption?.call();
    _unregisterInterruption = null;
    if (_interruptionSnapshot case final snapshot?) session.endInterruption(snapshot.token);
    _interruptionSnapshot = null;
    _pendingInterruptionRestore = null;
    _interruptionRestoring = null;
    _interrupted = false;
    _archiveGeneration++;
    final archive = _archive;
    _archive = null;
    archive?.removeListener(_archiveChanged);
    archive?.dispose();
    _archiveRetirement = Future.wait<void>([
      _archiveRetirement,
      _archiveTransition.catchError((Object _) {}),
      if (archive != null) archive.retirement,
    ]).then((_) {});
    _disposed = true;
    _telemetry?.dispose();
    _nameHintTimer?.cancel();
    _nameHintTimer = null;
    for (final timer in _presenceTimers) {
      timer.cancel();
    }
    _presenceTimers.clear();
    _epoch++;
    _cancelRefreshTimer();
    _superChatTimer?.cancel();
    _superChatTimer = null;
    _superChatHistory = const [];
    _readSuperChats.clear();
    _superChats = const [];
    _sleepTimer?.cancel();
    _sleepTimer = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    unawaited(_qualityScope.close());
    unawaited(danmaku.close());
    _giftFlights.dispose();
    unawaited(_flying.close());
    unawaited(_retractions.close());
    chat.dispose();
    blocked.dispose();
  }
}
