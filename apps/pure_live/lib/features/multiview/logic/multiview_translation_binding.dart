import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// Adapts one audible [MultiviewCell] to [TranslationRoomBinding] so MultiView
/// cells share the exact single-room live caption, ASR, and subtitle pipeline
/// while strictly preserving `activeSpeechLeaseCount <= 1`.
final class MultiviewCellTranslationBinding implements TranslationRoomBinding, TranslationPlaybackClockBinding {
  /// Creates a binding for a single playing MultiView cell.
  new({required this.cellId, required this.room, required this.session, required this.onReopenForAudio});

  /// Stable cell ID owning this binding.
  final int cellId;

  @override
  final LiveRoom room;

  /// Active playback session of the bound cell.
  final PlaybackSession session;

  /// Callback used to re-open the cell's stream via observable loopback relay.
  final Future<void> Function() onReopenForAudio;
  bool _disposed = false;

  /// Marks this binding detached so stale callbacks become no-ops.
  void markDisposed() => _disposed = true;

  @override
  SubtitleTrackSource? get translationSubtitleSource => _disposed ? null : session.subtitleTrackSource;

  @override
  Object? get translationMediaInput => _disposed ? null : session.input;

  @override
  Stream<Object?> get translationMediaInputChanges => _disposed ? const Stream.empty() : session.inputChanges;

  @override
  Duration? get playbackPosition => _disposed ? null : session.livePosition;

  @override
  Stream<Duration> get playbackPositionChanges => _disposed ? const Stream.empty() : session.livePositionChanges;

  @override
  double get playbackRate => _disposed ? 1.0 : session.playbackRate;

  @override
  Future<double?> readDemuxerStartTimeSeconds() =>
      _disposed ? Future.syncValue(null) : session.readDemuxerStartTimeSeconds();

  @override
  bool get isPlaybackPaused => _disposed || session.state.status == PlaybackStatus.paused;

  @override
  Future<bool?> readHardwareVideoDecodeActive() async {
    if (_disposed) return null;
    final engine = session.engine;
    const timeout = Duration(milliseconds: 500);
    try {
      final HardwareDecodeStatus status;
      if (engine case final HardwareDecodeStatusSource hwSource) {
        status = await hwSource.readHardwareDecodeStatus().timeout(timeout);
      } else if (engine case final PlaybackStatsSource source) {
        final stats = await source.readStats().timeout(timeout);
        status = stats.hardwareDecodeStatus;
      } else {
        return null;
      }
      return switch (status) {
        HardwareDecodeStatus.zeroCopy || HardwareDecodeStatus.copy => true,
        HardwareDecodeStatus.software || HardwareDecodeStatus.fallbackToSoftware => false,
        HardwareDecodeStatus.unknown => null,
      };
    } on Object {
      return null;
    }
  }

  @override
  Future<void> reopenForAudioObservation() async {
    if (_disposed) return;
    if (session.input is ObservableMediaInput) return;
    if (session.state.status == PlaybackStatus.paused) return;
    final plan = session.plan;
    final lineIndex = session.state.lineIndex;
    if (plan != null && lineIndex >= 0 && lineIndex < plan.sources.length) {
      await session.selectLine(lineIndex);
      return;
    }
    await onReopenForAudio();
  }
}

/// Coordinates MultiView live translation attachment for both standard
/// (`MultiviewPage`) and Android TV (`TvDualViewPane`) walls.
///
/// Enforces a single live speech/subtitle attachment following the currently
/// audible cell (or selected audible cell when mix-audio is on), automatically
/// re-attaching whenever the user toggles translation ON mid-session or swaps
/// audio focus between cells.
final class MultiviewTranslationCoordinator {
  /// Creates a coordinator linking [controller] with [host].
  new({required this.controller, required this.host}) {
    host.addListener(_onHostChanged);
  }

  /// MultiView wall controller.
  final MultiviewController controller;

  /// App-wide translation host.
  final TranslationHost host;

  MultiviewCellTranslationBinding? _binding;
  int? _lastSelectedCellId;
  bool _lastHostEnabled = false;
  bool _disposed = false;

  /// Stable ID of the single MultiView cell currently receiving live translated captions.
  int? get activeCellId => _binding?.cellId;

  void _onHostChanged() {
    if (_disposed) return;
    final enabled = host.preferences.enabled;
    if (enabled != _lastHostEnabled) {
      _lastHostEnabled = enabled;
      sync(selectedCellId: _lastSelectedCellId);
    }
  }

  /// Synchronizes MultiView cell states and binds the single audible cell to [host].
  void sync({int? selectedCellId}) {
    if (_disposed) return;
    _lastSelectedCellId = selectedCellId;
    final enabled = host.preferences.enabled;
    _lastHostEnabled = enabled;
    final cells = controller.cells;

    if (!enabled) {
      _detachCurrent();
      return;
    }

    unawaited(
      host.syncMultiview(
        TranslationMultiviewState(
          cells: [for (final cell in cells) (id: cell.id, roomKey: cell.room?.identityKey)],
          audioIndex: controller.audioIndex,
          mixAudio: controller.mixAudio,
          allMuted: controller.allMuted,
          focusedCellId: selectedCellId,
        ),
      ),
    );

    final targetIndex = _resolveActiveIndex(cells, selectedCellId);
    if (targetIndex == null) {
      _detachCurrent();
      return;
    }
    final cell = cells[targetIndex];
    final room = cell.room;
    final session = cell.session;
    if (room == null || session == null) {
      _detachCurrent();
      return;
    }

    final existing = _binding;
    if (existing != null &&
        existing.cellId == cell.id &&
        existing.room.identityKey == room.identityKey &&
        identical(existing.session, session)) {
      return;
    }

    _detachCurrent();
    final cellId = cell.id;
    final next = MultiviewCellTranslationBinding(
      cellId: cellId,
      room: room,
      session: session,
      onReopenForAudio: () async {
        final idx = controller.cells.indexWhere((c) => c.id == cellId);
        if (idx >= 0) await controller.retry(idx);
      },
    );
    _binding = next;
    unawaited(host.attachRoom(next));
  }

  int? _resolveActiveIndex(List<MultiviewCell> cells, int? selectedCellId) {
    if (controller.allMuted || cells.isEmpty) return null;
    if (!controller.mixAudio) {
      final idx = controller.audioIndex;
      if (idx >= 0 && idx < cells.length && cells[idx].room != null && cells[idx].session != null) {
        return idx;
      }
      return null;
    }
    // In mix-audio mode, keep strictly one active caption cell: prefer selected cell if audible, else audioIndex.
    if (selectedCellId != null) {
      final selIdx = cells.indexWhere((c) => c.id == selectedCellId);
      if (selIdx >= 0 &&
          controller.isCellAudible(selIdx) &&
          cells[selIdx].room != null &&
          cells[selIdx].session != null) {
        return selIdx;
      }
    }
    final idx = controller.audioIndex;
    if (idx >= 0 && idx < cells.length && cells[idx].room != null && cells[idx].session != null) {
      return idx;
    }
    for (var i = 0; i < cells.length; i++) {
      if (controller.isCellAudible(i) && cells[i].room != null && cells[i].session != null) return i;
    }
    return null;
  }

  void _detachCurrent() {
    final prev = _binding;
    if (prev == null) return;
    _binding = null;
    prev.markDisposed();
    unawaited(host.detachRoom(prev));
  }

  /// Releases listeners, detaches any bound cell, and exits MultiView lease mode.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    host.removeListener(_onHostChanged);
    _detachCurrent();
    unawaited(host.leaveMultiview());
  }
}
