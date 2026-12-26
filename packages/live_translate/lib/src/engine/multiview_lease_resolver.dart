import 'dart:async';

import 'package:live_translate/src/contracts/runtime_models.dart';

/// Input snapshot describing the MultiView audio/focus state for single-lease resolution.
final class MultiViewLeaseInput {
  /// Creates a MultiView lease resolution snapshot.
  const new({
    required this.cells,
    this.focusedCellId,
    this.soundCellId,
    this.mixAudio = false,
    this.pinnedMixCellId,
    this.allMuted = false,
    this.explicitMutedCellId,
  });

  /// Active MultiView cells keyed by cell ID.
  final Map<String, ({String roomId, int inputGeneration})> cells;

  /// Currently focused cell ID.
  final String? focusedCellId;

  /// Sole audible cell ID when [mixAudio] and [allMuted] are false.
  final String? soundCellId;

  /// Whether multiple cells currently play sound concurrently.
  final bool mixAudio;

  /// Explicitly pinned speech-translation cell when [mixAudio] is true.
  final String? pinnedMixCellId;

  /// Whether all cells are muted.
  final bool allMuted;

  /// Explicitly pinned speech-translation cell when [allMuted] is true.
  final String? explicitMutedCellId;
}

typedef _LeaseTarget = ({
  String cellId,
  String roomId,
  int inputGeneration,
  MultiViewLeaseMode mode,
  int audioTrackEpoch,
  int providerEpoch,
});

/// Unique MultiView speech ownership resolver enforcing `activeSpeechLeaseCount <= 1`
/// with 300ms handoff debounce to avoid thrashing on rapid cell focus changes.
final class MultiViewLeaseResolver {
  /// Creates a MultiView lease resolver.
  new({this.acquireDebounce = const Duration(milliseconds: 300), this.onLeaseChanged});

  /// Delay before granting a switched lease after revoking the prior one.
  final Duration acquireDebounce;

  /// Callback invoked whenever the active lease is revoked or granted.
  final void Function(TranslationLease? lease, TranslationStateReason reason)? onLeaseChanged;

  TranslationLease? _activeLease;
  _LeaseTarget? _pendingTarget;
  Timer? _debounceTimer;
  int _leaseGeneration = 0;

  /// Currently granted unique speech lease, if any.
  TranslationLease? get activeLease => _activeLease;

  /// Number of active speech leases (strictly `0` or `1`).
  int get activeSpeechLeaseCount => _activeLease == null ? 0 : 1;

  /// Whether a debounced handoff is pending.
  bool get hasPendingHandoff => _pendingTarget != null;

  /// Evaluates [input] and grants, keeps, debounces, or revokes the single speech lease.
  TranslationLease? update(
    MultiViewLeaseInput input, {
    int audioTrackEpoch = 0,
    int providerEpoch = 0,
    bool immediate = false,
  }) {
    final desired = _resolveTarget(input, audioTrackEpoch: audioTrackEpoch, providerEpoch: providerEpoch);
    if (desired == null) {
      _cancelPending();
      final reason = input.mixAudio
          ? TranslationStateReason.mixAudioUnassigned
          : input.allMuted
          ? TranslationStateReason.allMuted
          : TranslationStateReason.none;
      if (_activeLease != null) {
        _activeLease = null;
        onLeaseChanged?.call(null, reason);
      }
      return null;
    }

    final current = _activeLease;
    if (current != null &&
        current.cellId == desired.cellId &&
        current.roomId == desired.roomId &&
        current.inputGeneration == desired.inputGeneration &&
        current.audioTrackEpoch == desired.audioTrackEpoch &&
        current.providerEpoch == desired.providerEpoch &&
        current.mode == desired.mode) {
      _cancelPending();
      return current;
    }

    if (_pendingTarget != null && _pendingTarget == desired && !immediate) {
      return null;
    }

    final hadExistingOrPending = _activeLease != null || _pendingTarget != null;

    if (_activeLease != null) {
      _activeLease = null;
      onLeaseChanged?.call(null, TranslationStateReason.none);
    }

    _cancelPending();

    void grant(_LeaseTarget target) {
      _pendingTarget = null;
      _activeLease = TranslationLease(
        cellId: target.cellId,
        roomId: target.roomId,
        inputGeneration: target.inputGeneration,
        audioTrackEpoch: target.audioTrackEpoch,
        providerEpoch: target.providerEpoch,
        leaseGeneration: ++_leaseGeneration,
        mode: target.mode,
      );
      onLeaseChanged?.call(_activeLease, TranslationStateReason.none);
    }

    if (immediate || !hadExistingOrPending || acquireDebounce == Duration.zero) {
      grant(desired);
      return _activeLease;
    }

    _pendingTarget = desired;
    _debounceTimer = Timer(acquireDebounce, () {
      _debounceTimer = null;
      final target = _pendingTarget;
      if (target == null) return;
      grant(target);
    });
    return null;
  }

  /// Immediately revokes any active or pending lease.
  void revokeImmediate([TranslationStateReason reason = TranslationStateReason.none]) {
    _cancelPending();
    if (_activeLease != null) {
      _activeLease = null;
      onLeaseChanged?.call(null, reason);
    }
  }

  void _cancelPending() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pendingTarget = null;
  }

  _LeaseTarget? _resolveTarget(MultiViewLeaseInput input, {required int audioTrackEpoch, required int providerEpoch}) {
    if (input.allMuted) {
      final cellId = input.explicitMutedCellId;
      if (cellId == null || !input.cells.containsKey(cellId)) return null;
      final meta = input.cells[cellId]!;
      return (
        cellId: cellId,
        roomId: meta.roomId,
        inputGeneration: meta.inputGeneration,
        mode: MultiViewLeaseMode.mutedExplicit,
        audioTrackEpoch: audioTrackEpoch,
        providerEpoch: providerEpoch,
      );
    }
    if (input.mixAudio) {
      final cellId = input.pinnedMixCellId;
      if (cellId == null || !input.cells.containsKey(cellId)) return null;
      final meta = input.cells[cellId]!;
      return (
        cellId: cellId,
        roomId: meta.roomId,
        inputGeneration: meta.inputGeneration,
        mode: MultiViewLeaseMode.mixPinned,
        audioTrackEpoch: audioTrackEpoch,
        providerEpoch: providerEpoch,
      );
    }
    final cellId = input.soundCellId;
    if (cellId == null || !input.cells.containsKey(cellId)) return null;
    final meta = input.cells[cellId]!;
    return (
      cellId: cellId,
      roomId: meta.roomId,
      inputGeneration: meta.inputGeneration,
      mode: MultiViewLeaseMode.audioFollower,
      audioTrackEpoch: audioTrackEpoch,
      providerEpoch: providerEpoch,
    );
  }

  /// Disposes pending debounce timers and clears lease state.
  void dispose() {
    _cancelPending();
    _activeLease = null;
  }
}
