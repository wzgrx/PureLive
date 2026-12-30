part of 'live_play_page.dart';

extension _LivePlayPageRuntime on _LivePlayPageState {
  /// The parts of [room] on [site], playing on [session].
  RoomRuntime _newRuntime(
    LiveRoom room,
    LiveSite site, {
    required PlaybackSession session,
    required Object? playerConfig,
    bool initialAudioOnly = false,
    ArchiveSelection? initialArchive,
  }) {
    final store = ref.read(storeProvider);
    final danmaku = ref.read(danmakuProvider);
    final sites = ref.read(sitesProvider);
    final proxyHost = ref.read(appServicesProvider).proxyHost;
    if (initialArchive == null && proxyHost != null && proxyHost.siteUsesProxy(site.id)) {
      unawaited(proxyHost.ensureBestNodeForSite(site.id));
    }
    final controller = LiveRoomController(
      onProxyFailover: proxyHost == null
          ? null
          : (siteId, reason) async => await proxyHost.reportPlaybackStall(siteId, reason: reason) != null,
      room: room,
      site: site,
      archiveSiteOf: sites.maybeOf,
      initialArchive: initialArchive,
      archiveFactory: roomArchiveFactory(
        ref,
        session,
        firstVolume: initialArchive == null
            ? null
            : store.settings.get(Settings.globalVolumeMute)
            ? 0
            : store.settings.get(_platform.mobile ? Settings.defaultMobileVolume : Settings.defaultDesktopVolume),
      ),
      session: session,
      danmaku: danmaku.connectionFor(site.id),
      danmakuSupported: danmaku.supports(site.id),
      store: store,
      interruptions: PlaybackInterruptionRegistry.instance,
      mayRestoreInterruption: () =>
          mounted && _rotationForeground && liveRouteObserver.isPageVisible(ModalRoute.of(context)),
      mobile: _platform.mobile,
      toast: (message) => AppNavigator.toast(message),
      // 3.x's automatic ASMR mode: Android only.
      sleepSessionOnStart: _platform.android && store.settings.get(Settings.enableAsmrSleepMode),
      network: ref.read(networkProbeProvider),
      emotes: ref.read(emoteLibraryProvider),
      now: ref.read(roomClockProvider),
      initialAudioOnly: initialAudioOnly,
    );
    final background = RoomBackgroundPolicy(
      controller: controller,
      settings: store.settings,
      desktop: _platform.desktop,
      desktopMinimized: _platform.desktop ? DesktopWindow.minimized : null,
      // O01.3: a stream that failed away from the app is tried again as
      // soon as a network is back.
      online: ref.read(networkChangesProvider).map((kind) => kind != NetworkKind.none),
    )..start();
    final audioFocus = SystemAudioFocus.available
        ? (RoomAudioFocus(
            session: session,
            port: SystemAudioFocus.instance,
            mixWithOthers: store.settings.get(Settings.allowAudioMixing),
            mixingChanges: store.settings.watch(Settings.allowAudioMixing).skip(1),
            // Where the background policy would not let it play, the end
            // of a call waits for the app to come back.
            mayPlayNow: () =>
                !controller.interruptionHeld &&
                (background.mayStartInBackground ||
                    shouldContinueInBackground(
                      backgroundPlaybackEnabled: store.settings.get(Settings.enableBackgroundPlay),
                      sleepSessionActive: controller.sleepSessionActive,
                    )),
          )..start())
        : null;
    if (audioFocus != null) {
      // O01.3: a call away from the app keeps the foreground service until
      // the room resumes; a pause from the notification cancels the resume.
      background
        ..interrupted = (() => audioFocus.pausedUntilInterruptionEnds)
        ..onUserPause = audioFocus.forgetResume;
    }
    return RoomRuntime(
      controller: controller,
      session: session,
      orientation: RoomOrientationChoice(settings: store.settings, room: room),
      reconnect: ReconnectWatch(session.states),
      background: background,
      audioFocus: audioFocus,
      playerConfig: playerConfig,
      translationHost: ref.read(translationHostProvider),
      detachOnTaskRemoval: () {
        if (mounted) {
          _closingOnPurpose = true;
          AppNavigator.offAllNamed(RoutePath.kInitial);
        }
      },
    );
  }

  /// Makes [runtime] the page's room, with this visit's local interaction
  /// (U.2k: it holds no subscription, so the room it talks to may be one the
  /// floating window hands back, U.2j) and mini window (U.2j).
  void _attachRoom(RoomRuntime runtime, {bool automatic = false}) {
    _runtime = runtime;
    _unregisterPresentation ??= PlaybackInterruptionRegistry.instance.register(
      resource: this,
      owner: this,
      suspend: _suspendPresentation,
    );
    if (widget.route.arguments case LiveRoomArgs(:final onRetire)) {
      onRetire?.call(_pageRetired.future);
    }
    if (widget.route.arguments case final ArchiveRoomArguments args) {
      args.onRetire?.call(_pageRetired.future);
    }
    final controller = _controller = runtime.controller;
    _autoRoomSwitch?.setRoom(controller.room, automatic: automatic);
    controller.addListener(_syncAutoRoomSwitch);
    unawaited(_autoRoomStates?.cancel());
    _autoRoomStates = runtime.session.states.listen((_) => _syncAutoRoomSwitch());
    _syncAutoRoomSwitch();
    _orientation = runtime.orientation;
    _reconnect = runtime.reconnect;
    final store = ref.read(storeProvider);
    final settings = store.settings;
    _local = LocalRoomSession(
      interaction: ref.read(localInteractionProvider),
      room: controller,
      overlayShown: () => localOverlayShown(settings),
      toast: (message) => AppNavigator.toast(message),
      // D08.1 c6: what was sent here before comes back.
      events: store.localEvents,
    );
    _mini =
        RoomMiniWindow(
            controller: controller,
            settings: settings,
            leaveFullscreen: _exitFullscreen,
            closeRoom: _closeOnPurpose,
            shrinkToMini: _shrinkToMini,
          )
          ..addListener(_onMini)
          ..startAutoPip();
  }

  Future<PlaybackInterruptionRestore?> _suspendPresentation() async {
    if (!mounted || _presentationHeld) return null;
    final runtime = _runtime;
    final display = _display;
    final systemFullscreen = DesktopWindow.fullScreen.value;
    final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    final forceLandscape = _restorePortrait;
    final policy = FullscreenOrientation.of(_layoutSettings().policy);
    _presentationHeld = true;
    Future<void> restore(bool resume) async {
      try {
        bool current() =>
            resume &&
            mounted &&
            identical(_runtime, runtime) &&
            _rotationForeground &&
            liveRouteObserver.isPageVisible(ModalRoute.of(context));
        if (!current()) return;
        if (_display != display) _mutate(() => _display = display);
        if (_platform.desktop) {
          await DesktopWindow.setFullScreen(on: systemFullscreen);
          return;
        }
        if (!_platform.mobile) return;
        if (display == RoomDisplay.inline) {
          await SystemUiVisibility.restore();
          if (current()) await ScreenOrientation.restore(sideways: sideways);
          return;
        }
        await SystemUiVisibility.fullscreen();
        if (!current()) return;
        if (display == RoomDisplay.portraitFullscreen) {
          await ScreenOrientation.portrait();
        } else if (!forceLandscape && policy == FullscreenOrientation.followSystem) {
          await ScreenOrientation.free();
        } else {
          await ScreenOrientation.landscape();
        }
      } finally {
        _presentationHeld = false;
      }
    }

    return restore;
  }

  /// Lets go of the parts [_attachRoom] made.
  void _detachRoom() {
    _controller?.removeListener(_syncAutoRoomSwitch);
    unawaited(_autoRoomStates?.cancel());
    _autoRoomStates = null;
    _local?.dispose();
    _local = null;
    _mini
      ?..removeListener(_onMini)
      ..dispose();
    _mini = null;
  }

  void _handleAutoRoomSwitch() {
    final controller = _controller;
    if (controller == null) return;
    controller.reevaluateInterruptionRestoration();
    final television = ref.read(televisionDeviceProvider);
    final tvReplay = controller.isArchive && showsTvInterface(ref.read(storeProvider).settings, television: television);
    if (!tvReplay) {
      _tvReplayEntered = false;
    } else if (!_tvReplayEntered) {
      _tvReplayEntered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(controller, _controller) && controller.isArchive && _display == RoomDisplay.inline) {
          unawaited(_enterFullscreen(landscape: true));
        }
      });
    }
    if (_rotation.active) _rotation.observe(controller.room, eligible: _canRotate);
    _autoRoomSwitch?.update(
      room: controller.room,
      playback: controller.session.state,
      resolving: controller.stage == RoomStage.loading || controller.switching || controller.switchingLine,
      unavailable: controller.stage == RoomStage.unplayable || controller.stage == RoomStage.failed,
      replay: controller.playingCarousel,
    );
  }

  bool get _canRotate {
    final controller = _controller;
    return mounted &&
        _rotationForeground &&
        !_pip &&
        !_details &&
        _panels.value == null &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        controller != null &&
        !controller.interruptionHeld &&
        !controller.isArchive &&
        !controller.switching &&
        !controller.switchingLine &&
        controller.sleepDeadline == null &&
        !controller.sleepTimerFinished &&
        (controller.stage == RoomStage.playing && controller.session.state.status == PlaybackStatus.playing ||
            controller.stage == RoomStage.offline && controller.room.isExplicitlyOfflineNow ||
            controller.stage == RoomStage.unplayable);
  }

  void _startRoomRotation(List<LiveRoom> rooms, RoomRotationOptions options) {
    final current = _controller?.room;
    final sites = ref.read(sitesProvider);
    final eligible = rooms.where((room) => sites.maybeOf(room.platform) != null).toList();
    if (current == null || eligible.length < 2) {
      AppNavigator.toast(i18n('room_rotation_unavailable'));
      return;
    }
    if (!eligible.any(current.hasSameIdentity)) _pickRoom(eligible.first, eligible);
    unawaited(saveRoomRotationOptions(ref.read(storeProvider).settings, options));
    _mutate(() {
      _rotationRooms = List.unmodifiable(eligible);
      _rotation.start(_rotationRooms, interval: options.interval, order: options.order);
    });
    unawaited(_queueRotationEdits?.cancel());
    _queueRotationEdits = ref
        .read(storeProvider)
        .savedRoomQueue
        .watch()
        .listen(
          (rooms) {
            if (!mounted || !_rotation.active) return;
            final available = rooms.where((room) => ref.read(sitesProvider).maybeOf(room.platform) != null).toList();
            if (_rotation.updateRooms(available)) _mutate(() => _rotationRooms = List.unmodifiable(available));
            if (!_rotation.active) {
              unawaited(_queueRotationEdits?.cancel());
              _queueRotationEdits = null;
            }
            _syncAutoRoomSwitch();
          },
          onError: (Object _) {
            if (mounted) {
              _stopRoomRotation();
              AppNavigator.toast(i18n('room_rotation_queue_failed'));
            }
          },
        );
    _panels.close();
    _syncAutoRoomSwitch();
  }

  void _stopRoomRotation() {
    unawaited(_queueRotationEdits?.cancel());
    _queueRotationEdits = null;
    _mutate(() {
      _rotation.stop();
      _rotationRooms = const [];
    });
  }

  bool _rotateTo(LiveRoom next) {
    if (!_canRotate || ref.read(sitesProvider).maybeOf(next.platform) == null) return false;
    _playlist = RoomPlaylist(_rotationRooms, current: next);
    _switchRoom(next, automatic: true);
    return true;
  }

  /// The portrait fullscreen's swipe let go past the switch (U.2b2): the
  /// room [step] places along the list.
  void _swipeTo(int step) {
    final playlist = _playlist;
    if (!mounted || playlist == null || !playlist.swipeable || _display != RoomDisplay.portraitFullscreen) return;
    _switchRoom(playlist.move(step));
  }

  bool _remoteChannel(int step) {
    final playlist = _playlist;
    if (!mounted || playlist == null || !playlist.swipeable) return false;
    _switchRoom(playlist.move(step));
    return true;
  }

  /// A room picked in the switch panel (U.2m c2): shown in this page on the
  /// same player, staying in fullscreen, like a swipe; the portrait
  /// fullscreen then swipes through [group], the list it was picked from.
  void _pickRoom(LiveRoom room, List<LiveRoom> group) {
    final sites = ref.read(sitesProvider);
    if (sites.maybeOf(room.platform) == null) {
      AppNavigator.toast(i18n('platform_retired'));
      return;
    }
    final usable = [
      for (final item in group)
        if (sites.maybeOf(item.platform) != null) item,
    ];
    _playlist = usable.isEmpty ? null : RoomPlaylist(usable, current: room);
    _switchRoom(room);
  }

  /// Shows [room] in this page on the same player (3.x `switchRoom` kept the
  /// page too): the room before stops and lets the player go, then [room]
  /// starts on it. Swipes meanwhile wait their turn, and only the last room
  /// starts.
  void _switchRoom(LiveRoom room, {bool automatic = false}) {
    final old = _runtime;
    final site = ref.read(sitesProvider).maybeOf(room.platform);
    if (old == null || site == null) return;
    if (!automatic && _rotation.active) _stopRoomRotation();
    unawaited(_autoFullscreen?.cancel());
    _autoFullscreen = null;
    _panels.close();
    _detachRoom();
    final runtime = _newRuntime(
      room,
      site,
      session: old.session,
      playerConfig: old.playerConfig,
      initialAudioOnly: automatic && old.controller.audioOnly,
    );
    _mutate(() {
      _attachRoom(runtime, automatic: automatic);
      // Everything of the room before is built afresh, the player too.
      _roomEpoch++;
      _memory = RoomViewMemory(panelStop: _memory.panelStop);
      _playerKey = GlobalKey(debugLabel: 'room-player');
      _details = false;
      _entryHint = false;
    });
    Future<void> release() async {
      try {
        // Handed over only once stopped: a stop still running would stop
        // what the next room opens.
        await old.dispose(keep: (_) {});
      } on Object catch (error, stack) {
        developer.log('Releasing the room before failed', name: 'LivePlay', error: error, stackTrace: stack);
      }
    }

    final previous = _handover;
    final handover = _handover = previous == null ? release() : previous.then((_) => release());
    unawaited(
      handover.whenComplete(() {
        if (identical(_handover, handover)) _handover = null;
        if (mounted && identical(_runtime, runtime) && !runtime.disposed) unawaited(runtime.controller.start());
      }),
    );
  }

  /// The player settings (M9) as the engine's configuration.
  static MpvEngineConfig _engineConfig(SettingsStore settings) {
    final platform = mpvPlatformOf(defaultTargetPlatform) ?? MpvPlatform.linux;
    final liveRewindEnabled = settings.get(Settings.livePlayRewind);
    final budget = MpvDemuxerBudget.forDevice(
      totalMemoryBytes: deviceMemoryBytes,
      android: platform == MpvPlatform.android,
      liveRewindEnabled: liveRewindEnabled,
    );
    return MpvEngineConfig(
      platform: platform,
      hardwareDecoding: settings.get(Settings.enableCodec),
      customOutput: settings.get(Settings.customPlayerOutput),
      standaloneWindow: settings.get(Settings.standaloneMpvWindow),
      videoOutputDriver: settings.get(Settings.videoOutputDriver),
      hardwareDecoder: settings.get(Settings.videoHardwareDecoder),
      audioOutputDriver: settings.get(Settings.audioOutputDriver),
      androidCompatibility: settings.get(Settings.playerCompatMode),
      rtxVideoSuperResolution: settings.get(Settings.enableRtxVsr),
      volumeGainDb: settings.get(Settings.volumeBoostDb),
      liveRewindEnabled: liveRewindEnabled,
      liveRewindDiskMiB: settings.get(Settings.livePlayRewindMiB),
      demuxerMaxBytes: budget.demuxerMaxBytes,
      demuxerMaxBackBytes: budget.demuxerMaxBackBytes,
      cacheSecs: budget.cacheSecs,
      demuxerReadaheadSecs: budget.demuxerReadaheadSecs,
    );
  }

  /// What decides whether a kept player fits ([PlayerStandby]): every field
  /// of [config] (it has no `==`).
  static Object engineConfigKey(MpvEngineConfig config) => (
    config.platform,
    config.hardwareDecoding,
    config.customOutput,
    config.standaloneWindow,
    config.videoOutputDriver,
    config.hardwareDecoder,
    config.audioOutputDriver,
    config.androidCompatibility,
    config.androidSurfaceView,
    config.rtxVideoSuperResolution,
    config.volumeGainDb,
    config.liveRewindEnabled,
    config.liveRewindDiskMiB,
    config.demuxerMaxBytes,
    config.demuxerMaxBackBytes,
    config.cacheSecs,
    config.demuxerReadaheadSecs,
  );

  /// Picture-in-picture or the desktop mini window began or ended.
  void _handleMiniChanged() {
    final mini = _mini;
    if (mounted && mini != null) _mutate(() => _pip = mini.compact);
  }

  /// The desktop mini window's ✕ (J3): the room closes without the floating
  /// window, back to the page before it.
  void _closeOnPurpose() {
    if (!mounted) return;
    _closingOnPurpose = true;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      AppNavigator.offAllNamed(RoutePath.kInitial);
    }
  }

  void _handlePanelChanged() {
    if (!mounted) return;
    _mutate(() {
      if (_panels.value != null) _details = false;
    });
  }
}
