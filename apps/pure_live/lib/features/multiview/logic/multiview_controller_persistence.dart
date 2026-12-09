part of 'multiview_controller.dart';

const List<Setting<Object>> _filterSettings = [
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

LiveRoom? _roomOrNull(Map<String, Object?> json) {
  try {
    final room = LiveRoom.fromJson(json);
    return room.platform.trim().isEmpty || room.roomId.trim().isEmpty ? null : room;
  } on Object {
    return null;
  }
}

/// What a restore needs (the danmaku and play data are fetched again).
Map<String, Object?> _cardFields(LiveRoom room) => LiveRoom(
  platform: room.platform,
  roomId: room.roomId,
  nick: room.nick,
  title: room.title,
  avatar: room.avatar,
  cover: room.cover,
).toJson();

extension _MultiviewControllerPersistence on MultiviewController {
  Future<void> _refreshAutoRoom(MultiviewCell cell) async {
    final room = cell.room;
    final site = cell._site;
    final epoch = cell._epoch;
    if (!store.settings.get(Settings.autoSwitchLiveFollows) || room == null || site == null || !cell.playing) return;
    if (!cell.playback.isActive || cell.playback.onDemand) return;
    try {
      final detail =
          await (site is LiveSiteSelectedRoomResolver
                  ? (site as LiveSiteSelectedRoomResolver).getSelectedRoomDetail(room, refresh: true)
                  : site.getRoomDetail(roomId: room.roomId))
              .timeout(const Duration(seconds: 10));
      if (!_current(cell, epoch) || !store.settings.get(Settings.autoSwitchLiveFollows)) return;
      if (detail.isExplicitlyOfflineNow) {
        cell._room = room.mergeFrom(detail);
        _notify();
      }
    } on Object {
      // Failed status checks are not evidence that a broadcast ended.
    }
  }

  Future<void> _reloadFilter() async {
    final settings = store.settings;
    final keywords = await store.blockLists.list(BlockKind.keyword);
    final users = await store.blockLists.list(BlockKind.user);
    if (_disposed) return;
    final filterSettings = DanmakuFilterSettings(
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
    _filter.settings = filterSettings;
    for (final cell in _cells) {
      cell._chat.filter.settings = filterSettings;
    }
  }

  // ---- the last arrangement ----

  Future<void> _load() async {
    try {
      final raw = await store.meta.get(persistSession ? MultiviewController.sessionKey : cellOptionsKey!);
      if (raw == null || _disposed) return;
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return;
      _fillAvailable = json['fillAvailable'] == true;
      if (persistSession) {
        _smallCellsLowQuality = json['smallCellsLowQuality'] == true;
        _danmakuEnabled = json['danmaku'] == true;
        _danmakuScope =
            MultiviewDanmakuScope.values.asNameMap()[json['danmakuScope']] ?? MultiviewDanmakuScope.selected;
      }
      final parsedOverlay = MultiviewOverlayConfig.fromJson(json['overlay']);
      if (parsedOverlay != null) {
        _overlay.config = parsedOverlay;
        _overlay.initialized = true;
        final count = json['ownedCellCount'];
        if (persistSession && count is int && count > _cells.length && count <= MultiviewController.desktopMaxCells) {
          while (_cells.length < math.min(count, maxCells)) {
            _cells.add(_newCell());
          }
        }
      }
      final savedLayout = MultiviewLayout.values.asNameMap()[json['layout']];
      final layout = savedLayout?.clampedTo(maxCells);
      if (persistSession &&
          layout != null &&
          layout != _layout &&
          _cells.every((cell) => cell.stage == CellStage.empty)) {
        if (parsedOverlay != null) {
          _layout = layout;
          while (_cells.length < math.min(layout.capacity, maxCells)) {
            _cells.add(_newCell());
          }
        } else {
          await setLayout(layout, save: false);
        }
      }
      if (json['cellOptions'] case final List<Object?> options) {
        for (var i = 0; i < options.length && i < _cells.length; i++) {
          if (options[i] case final Map<String, Object?> option) {
            _cells[i]._danmakuEnabled = option['danmaku'] != false;
            final fit = option['fit'];
            if (fit is int) _cells[i]._fitIndex = Settings.videoFitIndex.read(fit);
          }
        }
      }
      final rooms = json['rooms'];
      if (persistSession && rooms is List<Object?> && _cells.every((cell) => cell.stage == CellStage.empty)) {
        _savedRooms = [
          for (final item in rooms.take(maxCells))
            if (item is Map<String, Object?>) _roomOrNull(item) else null,
        ];
        if (_savedRooms.every((room) => room == null)) _savedRooms = const [];
      }
      if (parsedOverlay != null) {
        if (parsedOverlay.enabled) _overlay._ensureOwned();
        await _overlay.reconcile();
      }
      _notify();
    } on Object catch (error, stackTrace) {
      developer.log('Reading the last multi-view failed', name: 'Multiview', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _save() async {
    if ((!persistSession && cellOptionsKey == null) || _disposed || _restoring) return;
    // Editing presentation before the user chooses Restore is not a decision
    // to discard that visit. Never prefer pending data over any current room.
    final pendingRooms =
        persistSession &&
            _savedRooms.isNotEmpty &&
            _cells.every((cell) => cell.stage == CellStage.empty && cell.room == null)
        ? _savedRooms
        : null;
    final json = {
      if (persistSession) 'layout': _layout.name,
      if (_overlay.initialized) 'overlay': _overlay.config.toJson(includeBindings: persistSession),
      if (persistSession && _overlay.initialized) 'ownedCellCount': _cells.length,

      if (persistSession) 'smallCellsLowQuality': _smallCellsLowQuality,
      if (persistSession) 'danmaku': _danmakuEnabled,
      if (_fillAvailable) 'fillAvailable': true,
      if (persistSession && _danmakuScope != MultiviewDanmakuScope.selected) 'danmakuScope': _danmakuScope.name,
      if (_cells.any((cell) => !cell._danmakuEnabled || cell._fitIndex != null))
        'cellOptions': [
          for (final cell in _cells)
            {'danmaku': cell._danmakuEnabled, if (cell._fitIndex != null) 'fit': cell._fitIndex},
        ],
      if (persistSession)
        'rooms': pendingRooms != null
            ? [
                for (final room in pendingRooms)
                  if (room != null) _cardFields(room) else null,
              ]
            : [
                for (final cell in _cells)
                  if (cell.room case final room? when cell.stage != CellStage.empty) _cardFields(room) else null,
              ],
    };
    try {
      await store.meta.set(persistSession ? MultiviewController.sessionKey : cellOptionsKey!, jsonEncode(json));
    } on Object catch (error, stackTrace) {
      developer.log('Saving the multi-view failed', name: 'Multiview', error: error, stackTrace: stackTrace);
    }
  }

  /// Opens the rooms of the last visit in their cells.
  Future<void> _restoreLast() async {
    final rooms = _savedRooms;
    if (rooms.isEmpty || _disposed) return;
    _savedRooms = const [];
    _restoring = true;
    try {
      if (rooms.length > _cells.length) {
        if (_overlay.initialized) {
          while (_cells.length < math.min(rooms.length, maxCells)) {
            _cells.add(_newCell());
          }
          await _overlay.reconcile();
        } else {
          final target = MultiviewLayout.focus.clampedTo(maxCells);
          if (_layout != target) await setLayout(target, save: false);
          while (_cells.length < rooms.length && canAddCell) {
            addCell();
          }
        }
      }
      final pending = <Future<void>>[
        for (var i = 0; i < rooms.length && i < _cells.length; i++)
          if (rooms[i] case final room?) assign(i, room),
      ];
      _notify();
      await Future.wait(pending);
    } finally {
      _restoring = false;
    }
    await _save();
  }

  /// Forgets the last visit's rooms (the user starts afresh).
  void _dismissSaved() {
    if (_disposed) return;
    _savedRooms = const [];
    _notify();
    unawaited(_save());
  }
}
