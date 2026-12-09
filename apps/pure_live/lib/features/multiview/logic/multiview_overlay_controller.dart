part of 'multiview_controller.dart';

/// Shared late result of one native-input pause, independent from room metadata.
final class _OverlayPauseAttempt {
  new(this.session, this.inputGeneration);
  final PlaybackSession session;
  final Object inputGeneration;
  bool failed = false;
}

/// Retained ownership of one pause caused by presentation, never a saved player.
final class _OverlayPark {
  new(
    this.cell,
    this.session,
    this.roomKey,
    this.epoch,
    this.resumeOwned,
    this.intentRevision,
    this.barrier, [
    this.pauseAttempt,
  ]);
  final MultiviewCell cell;
  final PlaybackSession? session;
  String? roomKey;
  int epoch;
  bool resumeOwned;
  int? intentRevision;
  Future<void> barrier;
  final _OverlayPauseAttempt? pauseAttempt;
  bool get pauseFailed => pauseAttempt?.failed ?? false;
  bool deferredExplicit = false;
  LiveRoom? deferredRoom;
  LivePlayQuality? deferredQuality;
}

/// Separates frame geometry from old grid capacity, decoder and quality policy.
final class _MultiviewOverlayOwner {
  new(this.owner);
  final MultiviewController owner;
  MultiviewOverlayConfig config = MultiviewOverlayConfig();
  bool initialized = false;
  int revision = 0;
  final Set<MultiviewCell> hidden = {};
  final Map<MultiviewCell, _OverlayPark> parks = {};
  final Map<MultiviewCell, Future<void>> _tails = {};
  bool isHidden(MultiviewCell cell) => hidden.contains(cell);
  int get maxAux => MultiviewOverlayConfig.maxAuxFor(owner.maxCells);

  // Reserve every usable visible request before assigning a fallback, so an
  // earlier newly-enabled role cannot steal a later role's current cell.
  Map<int, int> _effectiveBindings(MultiviewOverlayConfig requested) {
    final cells = owner._cells;
    if (cells.isEmpty) return const {};
    final main = requested.mainIndex.clamp(0, cells.length - 1);
    final roles = requested.slots.indexed.where((entry) => entry.$2.enabled).take(maxAux).toList();
    final reserved = <int>{
      for (final (_, slot) in roles)
        if (slot.cellIndex case final index? when index < cells.length && index != main) index,
    };
    final used = {main};
    final result = <int, int>{};
    for (final (slotIndex, slot) in roles) {
      var index = slot.cellIndex;
      if (index == null || index >= cells.length || used.contains(index)) {
        index = [
          for (var i = 0; i < cells.length; i++)
            if (!used.contains(i) && !reserved.contains(i)) i,
        ].firstOrNull;
      }
      if (index == null) continue;
      used.add(index);
      result[slotIndex] = index;
    }
    return result;
  }

  // Only called after _ensureOwned has established the existing software
  // budget. Materialize visible choices for UI edits and ordinary mementos;
  // TV's serializer still deliberately strips these runtime bindings.
  MultiviewOverlayConfig _withEffectiveBindings(MultiviewOverlayConfig requested) {
    if (owner._cells.isEmpty) return requested;
    final main = requested.mainIndex.clamp(0, owner._cells.length - 1);
    final bindings = _effectiveBindings(requested);
    final occupied = {main, ...bindings.values};
    return requested.copyWith(
      mainIndex: main,
      slots: [
        for (final (slotIndex, slot) in requested.slots.indexed)
          if (bindings[slotIndex] case final index?)
            slot.copyWith(cellIndex: index)
          else if (slot.cellIndex != null && occupied.contains(slot.cellIndex))
            slot.copyWith(clearCellIndex: true)
          else
            slot,
      ],
    );
  }

  MultiviewOverlayProjection? get projection {
    final cells = owner._cells;
    if (!config.enabled || cells.isEmpty) return null;
    final main = config.mainIndex.clamp(0, cells.length - 1);
    final bindings = _effectiveBindings(config);
    final used = {main, ...bindings.values};
    return MultiviewOverlayProjection(
      mainCellId: cells[main].id,
      mainIndex: main,
      auxiliaries: [
        for (final entry in bindings.entries)
          MultiviewOverlayPlacement(
            slotIndex: entry.key,
            cellId: cells[entry.value].id,
            cellIndex: entry.value,
            anchor: config.slots[entry.key].anchor,
            style: config.slots[entry.key].styleOverride ?? config.sharedStyle,
          ),
      ],
      parkedCellIds: {
        for (var i = 0; i < cells.length; i++)
          if (!used.contains(i)) cells[i].id,
      },
      revision: revision,
    );
  }

  Set<int> get visibleIndices {
    final overlay = projection;
    if (overlay != null) return overlay.visibleIndices.toSet();
    return {
      for (var i = 0; i < owner._cells.length; i++)
        if (owner._layout == MultiviewLayout.focus || i < owner._layout.capacity) i,
    };
  }

  void _ensureOwned() {
    var requested = 1 + config.requestedAuxCount.clamp(0, maxAux);
    if (config.mainIndex < owner.maxCells) requested = math.max(requested, config.mainIndex + 1);
    for (final slot in config.slots.where((s) => s.enabled).take(maxAux)) {
      if (slot.cellIndex != null && slot.cellIndex! < owner.maxCells) {
        requested = math.max(requested, slot.cellIndex! + 1);
      }
    }
    final target = requested.clamp(1, owner.maxCells);
    while (owner._cells.length < target) {
      owner._cells.add(owner._newCell());
    }
    config = _withEffectiveBindings(config);
  }

  Future<void> setConfig(MultiviewOverlayConfig next, {bool save = true}) async {
    if (owner._disposed) return;
    if (!next.valid) throw const FormatException('Invalid multiview overlay configuration');
    if (initialized && next == config) return;
    initialized = true;
    config = next;
    if (config.enabled) _ensureOwned();
    revision++;
    final pending = reconcile();
    owner._notify();
    if (save) unawaited(owner._save());
    await pending;
  }

  Future<void> setMain(int index) async {
    if (index < 0 || index >= owner._cells.length || index == config.mainIndex) return;
    final old = config.mainIndex;
    final slots = [
      for (final slot in config.slots)
        if (slot.cellIndex == index) slot.copyWith(cellIndex: old) else slot,
    ];
    await setConfig(config.copyWith(mainIndex: index, slots: slots, presetId: 'custom'));
    if (!owner._disposed) await owner.setAudioFocus(index);
  }

  Future<void> setCount(int count) {
    final requested = count.clamp(0, maxAux);
    final enabled = [
      for (final (index, slot) in config.slots.indexed)
        if (slot.enabled) index,
    ];
    if (enabled.length == requested) return Future<void>.value();
    final retained = enabled.take(requested).toSet();
    for (var index = 0; index < config.slots.length && retained.length < requested; index++) {
      retained.add(index);
    }
    return setConfig(
      config.copyWith(
        slots: [for (final (index, slot) in config.slots.indexed) slot.copyWith(enabled: retained.contains(index))],
        presetId: 'custom',
      ),
    );
  }

  Future<void> setAnchor(int index, MultiviewOverlayAnchor anchor) async {
    if (index < 0 || index >= config.slots.length) return;
    final before = config.slots[index].anchor;
    await setConfig(
      config.copyWith(
        slots: [
          for (final (i, slot) in config.slots.indexed)
            if (i == index)
              slot.copyWith(anchor: anchor)
            else if (slot.anchor == anchor)
              slot.copyWith(anchor: before)
            else
              slot,
        ],
        presetId: 'custom',
      ),
    );
  }

  Future<void> _serial(MultiviewCell cell, Future<void> Function() action) {
    final result = (_tails[cell] ?? Future<void>.value()).then((_) => action());
    final safe = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        developer.log('Overlay presentation failed', name: 'Multiview', error: error.runtimeType);
      },
    );
    _tails[cell] = safe;
    return safe;
  }

  bool _same(_OverlayPark hold) =>
      !owner._disposed &&
      owner._cells.contains(hold.cell) &&
      identical(hold.cell._session, hold.session) &&
      hold.cell._epoch == hold.epoch &&
      hold.cell.room?.identityKey == hold.roomKey;

  Future<void> reconcile() {
    if (owner._disposed) return Future<void>.value();
    final visible = visibleIndices;
    final work = <Future<void>>[];
    var changed = false;
    for (final (index, cell) in owner._cells.indexed) {
      final hide = !visible.contains(index);
      if (hide) {
        if (hidden.add(cell)) {
          changed = true;
          work.add(_park(cell));
        }
      } else {
        if (hidden.remove(cell)) {
          changed = true;
          work.add(_unpark(cell));
        } else if (parks.containsKey(cell)) {
          work.add(_unpark(cell));
        }
      }
      cell._autoSwitch.suspend(
        value:
            hide ||
            owner._interrupted ||
            !(owner.mayActInForeground?.call() ?? true) ||
            !(owner.mayAutomaticallySwitch?.call() ?? true),
      );
    }
    hidden.removeWhere((cell) => !owner._cells.contains(cell));
    parks.removeWhere((cell, _) => !owner._cells.contains(cell));
    if (changed) revision++;
    owner._applyVolumes();
    unawaited(owner._syncDanmaku());
    return Future.wait(work);
  }

  Future<void> _park(MultiviewCell cell) {
    final session = cell._session;
    session?.setPresentationVisible(visible: false);
    var hold = parks[cell];
    if (hold == null || !_same(hold)) {
      final resume = session?.wantsPlayback ?? cell._stage == CellStage.resolving;
      final before = session?.playIntentRevision;
      final attempt = session == null ? null : _OverlayPauseAttempt(session, session.inputGeneration);
      final pause = resume && session != null ? session.pause() : Future<void>.value();
      hold = _OverlayPark(
        cell,
        session,
        cell.room?.identityKey,
        cell._epoch,
        resume,
        session == null ? null : (resume ? before! + 1 : before),
        pause,
        attempt,
      );
      final owned = hold;
      owned.barrier = pause.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          if (owned.pauseAttempt != null) owned.pauseAttempt!.failed = true;
          owned.resumeOwned = false;
          final current = parks[cell];
          if (identical(current?.pauseAttempt, owned.pauseAttempt)) current?.resumeOwned = false;
          developer.log('Overlay pause failed', name: 'Multiview', error: error.runtimeType);
        },
      );
      parks[cell] = hold;
    }
    final saved = hold;
    return _serial(cell, () async {
      await saved.barrier;
      final attempt = saved.pauseAttempt;
      if (attempt == null || !hidden.contains(cell) || !_ownsInput(cell, attempt)) return;
      final currentSession = attempt.session;
      {
        // Metadata/room epochs can change while this old native input is still
        // held. Only the input stamp, not that metadata, authorizes quiescence.
        final muted = await _attempt(() => currentSession.setVolume(0));
        if (!_ownsInput(cell, attempt)) return;
        final videoOff = await _attempt(() => currentSession.setAudioOnly(enabled: true));
        if (!_ownsInput(cell, attempt)) return;
        if (attempt.failed || !muted || !videoOff) {
          saved.resumeOwned = false;
          final current = parks[cell];
          if (identical(current?.pauseAttempt, attempt)) current?.resumeOwned = false;
          cell._interruptionNeedsReload = true;
          // PlaybackSession.stop owns native error handling and tracked input
          // retirement. Do not dispose or mutate a later assignment here.
          final pending = parks[cell];
          final beforeStop = currentSession.playIntentRevision;
          final mayRebase =
              pending != null &&
              pending.deferredExplicit &&
              pending.intentRevision == beforeStop &&
              _same(pending) &&
              identical(pending.pauseAttempt, attempt);
          final stopping = currentSession.stop();
          // Only this exact native fallback may advance the pending explicit
          // request's stamp. Reentrant or later user pause/stop stays newer.
          if (mayRebase && identical(parks[cell], pending) && currentSession.playIntentRevision == beforeStop + 1) {
            pending.intentRevision = beforeStop + 1;
          }
          await stopping;
          owner.toast?.call(i18n('multiview_overlay_failed'));
          owner._notify();
        }
      }
    });
  }

  bool _ownsInput(MultiviewCell cell, _OverlayPauseAttempt attempt) =>
      !owner._disposed &&
      owner._cells.contains(cell) &&
      identical(cell._session, attempt.session) &&
      attempt.session.inputGeneration == attempt.inputGeneration;

  Future<bool> _attempt(Future<void> Function() work) async {
    try {
      await work();
      return true;
    } on Object catch (error) {
      developer.log('Overlay quiescence fallback failed', name: 'Multiview', error: error.runtimeType);
      return false;
    }
  }

  Future<void> _unpark(MultiviewCell cell) => _serial(cell, () async {
    final hold = parks[cell];
    if (hold == null) return;
    await hold.barrier;
    if (!_same(hold) || hidden.contains(cell) || owner._interrupted || !(owner.mayActInForeground?.call() ?? true)) {
      return;
    }
    final session = hold.session;
    final intentCurrent = session == null || session.playIntentRevision == hold.intentRevision;
    if (hold.deferredRoom != null) {
      if ((!hold.resumeOwned && !hold.deferredExplicit) || !intentCurrent) {
        parks.remove(cell);
        return;
      }
      final room = hold.deferredRoom!;
      final quality = hold.deferredQuality;
      parks.remove(cell);
      final index = owner._cells.indexOf(cell);
      if (index >= 0) await owner.assign(index, room, preferredQuality: quality);
      return;
    }
    if (session != null) {
      session.setPresentationVisible(visible: !cell._offscreen);
      await session.setAudioOnly(enabled: cell._offscreen);
      if (hold.resumeOwned && intentCurrent && session.state.status == PlaybackStatus.paused) {
        await session.resume();
      }
    }
    if (!hidden.contains(cell) && identical(parks[cell], hold)) parks.remove(cell);
    owner._applyVolumes();
  });

  /// Records an explicit hidden assignment without stopping/reopening its input.
  void deferAssignment(MultiviewCell cell, LiveRoom room, {required bool automatic, LivePlayQuality? quality}) {
    final old = parks[cell];
    final resume = !automatic || (old?.resumeOwned ?? cell._session?.wantsPlayback ?? false);
    cell._epoch++;
    cell._scope?.cancel();
    cell._scope = null;
    if (cell._journalRoomKey != room.identityKey) owner._closeWatchJournal(cell);
    cell
      .._room = room
      .._site = owner.siteOf(room.platform)
      .._requestedQuality = quality
      .._stage = CellStage.resolving
      .._failure = null
      .._switching = false;
    final hold =
        _OverlayPark(
            cell,
            cell._session,
            room.identityKey,
            cell._epoch,
            resume,
            automatic ? old?.intentRevision ?? cell._session?.playIntentRevision : cell._session?.playIntentRevision,
            old?.barrier ?? Future<void>.value(),
            old?.pauseAttempt,
          )
          ..deferredExplicit = !automatic
          ..deferredRoom = room
          ..deferredQuality = quality;
    parks[cell] = hold;
    owner._notify();
    unawaited(owner._save());
  }

  /// An older asynchronous resolver may finish after its cell was parked.
  bool deferResolved(MultiviewCell cell, LivePlayQuality quality) {
    if (!hidden.contains(cell)) return false;
    final room = cell.room;
    if (room == null) return true;
    final old = parks[cell];
    final hold =
        _OverlayPark(
            cell,
            cell._session,
            room.identityKey,
            cell._epoch,
            old?.resumeOwned ?? true,
            old?.intentRevision ?? cell._session?.playIntentRevision,
            old?.barrier ?? Future<void>.value(),
            old?.pauseAttempt,
          )
          ..deferredExplicit = old?.deferredExplicit ?? false
          ..deferredRoom = room
          ..deferredQuality = quality;
    parks[cell] = hold;
    return true;
  }

  void manualPause(MultiviewCell cell) {
    final hold = parks[cell];
    if (hold != null) {
      hold
        ..resumeOwned = false
        ..deferredExplicit = false;
    }
  }

  void forget(MultiviewCell cell) {
    hidden.remove(cell);
    parks.remove(cell);
    unawaited(_tails.remove(cell));
  }

  void clear() {
    hidden.clear();
    parks.clear();
    _tails.clear();
  }
}
