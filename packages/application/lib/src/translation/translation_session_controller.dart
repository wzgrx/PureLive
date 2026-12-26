import 'dart:async';
import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';

import 'media_resource_arbiter.dart';
import 'message_batcher.dart';
import 'silence_hallucination_gate.dart';
import 'subtitle_normalizer.dart';
import 'translation_timeline.dart';

/// Input snapshot describing the MultiView audio/focus state for single-lease resolution (R6).
final class MultiViewLeaseInput {
  const MultiViewLeaseInput({
    required this.cells,
    this.focusedCellId,
    this.soundCellId,
    this.mixAudio = false,
    this.pinnedMixCellId,
    this.allMuted = false,
    this.explicitMutedCellId,
  });

  final Map<String, ({String roomId, int inputGeneration})> cells;
  final String? focusedCellId;
  final String? soundCellId;
  final bool mixAudio;
  final String? pinnedMixCellId;
  final bool allMuted;
  final String? explicitMutedCellId;
}

typedef _FailedAttempt = ({
  TranslationEpoch epoch,
  TranslationStateReason reason,
  TranslationErrorKind? kind,
});

typedef _LeaseTarget = ({
  String cellId,
  String roomId,
  int inputGeneration,
  MultiViewLeaseMode mode,
  int audioTrackEpoch,
  int providerEpoch,
});

/// Unique MultiView speech ownership resolver enforcing (R6 / P1-05 / P1-15 / P1-16).
final class MultiViewLeaseResolver {
  MultiViewLeaseResolver({
    this.acquireDebounce = const Duration(milliseconds: 300),
    this.onLeaseChanged,
  });

  final Duration acquireDebounce;
  final void Function(TranslationLease? lease, TranslationStateReason reason)?
  onLeaseChanged;

  TranslationLease? _activeLease;
  _LeaseTarget? _pendingTarget;
  Timer? _debounceTimer;
  int _leaseGeneration = 0;

  TranslationLease? get activeLease => _activeLease;
  int get activeSpeechLeaseCount => _activeLease == null ? 0 : 1;
  bool get hasPendingHandoff => _pendingTarget != null;

  TranslationLease? update(
    MultiViewLeaseInput input, {
    int audioTrackEpoch = 0,
    int providerEpoch = 0,
    bool immediate = false,
  }) {
    final desired = _resolveTarget(
      input,
      audioTrackEpoch: audioTrackEpoch,
      providerEpoch: providerEpoch,
    );
    if (desired == null) {
      _cancelPending();
      final reason = input.allMuted
          ? TranslationStateReason.allMuted
          : input.mixAudio
          ? TranslationStateReason.mixAudioUnassigned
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

    if (immediate ||
        !hadExistingOrPending ||
        acquireDebounce == Duration.zero) {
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

  void revokeImmediate([
    TranslationStateReason reason = TranslationStateReason.none,
  ]) {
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

  _LeaseTarget? _resolveTarget(
    MultiViewLeaseInput input, {
    required int audioTrackEpoch,
    required int providerEpoch,
  }) {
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

  void dispose() {
    _cancelPending();
    _activeLease = null;
  }
}

/// Tracks session & daily translation cost with atomic reservations & calendar rollover (P1-13 / P1-14).
final class TranslationBudgetGuard {
  TranslationBudgetGuard({DateTime Function()? calendarClock, this.ledger})
    : _calendarClock = calendarClock ?? DateTime.now {
    _dayStamp = _currentDayStamp();
  }

  final DateTime Function() _calendarClock;
  late int _dayStamp;
  final TranslationDailyLedger? ledger;
  // Prior runs and other windows own the rest of the database total. Only
  // release our own excess. Persist before dispatch, not on clean shutdown.
  static const _units = 1000000;
  static const _audioBlock = _units ~/ 10;
  int _outside = 0, _held = 0;
  bool _loaded = false, _storageError = false;
  bool get storageError => _storageError;

  int _exposure(double extra) =>
      ((_dailyCostCents + inFlightEstimatedCents + extra) * _units).ceil();

  bool _writeExposure(int next, {int limit = 0}) {
    final db = ledger;
    if (db == null) return true;
    if (next == _held && _loaded && !_storageError) return true;
    try {
      final result = db.adjustTranslationUsage(
        _dayStamp, next - _held, exclusiveLimit: limit,
      );
      if (result.applied) _held = next;
      if (result.total < _held) throw StateError('本机翻译用量记录已变化');
      _outside = result.total - _held;
      _loaded = true;
      _storageError = false;
      return result.applied;
    } catch (_) {
      _storageError = true;
      return false;
    }
  }

  // Do not synchronously journal every PCM packet. A crash can retain at
  // most 0.1 cent of slack beyond the outstanding requests in this host.
  bool _cover(double extra, int dailyLimit) {
    if (ledger == null) return true;
    if (_storageError) return false;
    final needed = _exposure(extra);
    if (_held >= needed) return true;
    final limit = dailyLimit > 0 ? dailyLimit * _units : 0;
    if (extra > 0 && extra < .01) {
      final block = ((needed + _audioBlock - 1) ~/ _audioBlock) * _audioBlock;
      if (block != needed && (limit == 0 || block + _outside < limit)) {
        if (_writeExposure(block, limit: limit)) return true;
        if (_storageError) return false;
      }
    }
    return _writeExposure(needed, limit: limit);
  }

  void _settled() {
    if (ledger == null) return;
    final needed = _exposure(0);
    if (needed > _held || _held - needed >= _audioBlock ||
        inFlightEstimatedCents <= 1e-9) {
      _writeExposure(needed);
    }
  }

  void refreshLedger() {
    _rolloverDayIfNeeded();
    if (ledger == null) return;
    _loaded = false;
    _writeExposure(_exposure(0));
  }

  void _loadLedger() {
    if (!_loaded && !_storageError && ledger != null) {
      _writeExposure(_exposure(0));
    }
  }
  double _sessionCostCents = 0.0;
  double _dailyCostCents = 0.0;
  double _inFlightEstimatedCents = 0.0;
  double _recordingPending = 0.0;
  bool _serverUsageAvailable = false;

  double get sessionCostCents => _sessionCostCents;
  double get visibleDailyCostCents {
    _rolloverDayIfNeeded();
    return _dailyCostCents + _outside / _units;
  }

  double get dailyCostCents {
    _rolloverDayIfNeeded();
    _loadLedger();
    return _dailyCostCents + _outside / _units;
  }

  double get inFlightEstimatedCents => _inFlightEstimatedCents + _recordingPending;

  RecordingTranslationBudget recordingJob({int limitCents = 0}) =>
      RecordingTranslationBudget._(this, limitCents);
  bool get serverUsageAvailable {
    _rolloverDayIfNeeded();
    return _serverUsageAvailable;
  }

  void resetSession() {
    _sessionCostCents = 0.0;
  }

  void resetDaily() {
    if (ledger != null) {
      refreshLedger();
      return;
    }
    _serverUsageAvailable = false;
    _dailyCostCents = 0.0;
    _dayStamp = _currentDayStamp();
  }

  bool tryReserve({
    required int sessionBudgetCents,
    required int dailyBudgetCents,
    required double estimatedCents,
  }) {
    _rolloverDayIfNeeded();
    if (!estimatedCents.isFinite || estimatedCents < 0) return false;
    final safeEst = estimatedCents;
    if (!isWithinBudget(
      sessionBudgetCents: sessionBudgetCents,
      dailyBudgetCents: dailyBudgetCents,
      upcomingEstimatedCents: safeEst,
    )) {
      return false;
    }
    if (!_cover(safeEst, dailyBudgetCents)) return false;
    _inFlightEstimatedCents += safeEst;
    return true;
  }

  void reserveInFlight(double estimatedCents) {
    if (estimatedCents.isFinite && estimatedCents > 0) {
      _rolloverDayIfNeeded();
      _inFlightEstimatedCents += estimatedCents;
      _settled();
    }
  }

  void settleUsage({
    required double costCents,
    required bool isServerConfirmed,
    double reservedCents = 0.0,
  }) {
    _rolloverDayIfNeeded();
    if (reservedCents.isFinite && reservedCents > 0) {
      _inFlightEstimatedCents = (_inFlightEstimatedCents - reservedCents).clamp(
        0.0,
        double.infinity,
      );
    }
    if (costCents.isFinite && costCents > 0) {
      _sessionCostCents += costCents;
      _dailyCostCents += costCents;
    }
    if (isServerConfirmed && costCents > 0) _serverUsageAvailable = true;
    if (costCents > 0 || reservedCents > 0) _settled();
  }

  bool isWithinBudget({
    required int sessionBudgetCents,
    required int dailyBudgetCents,
    double upcomingEstimatedCents = 0.0,
  }) {
    _rolloverDayIfNeeded();
    _loadLedger();
    if (_storageError || !upcomingEstimatedCents.isFinite || upcomingEstimatedCents < 0) {
      return false;
    }
    final pendingSession =
        _sessionCostCents + _inFlightEstimatedCents + upcomingEstimatedCents;
    final pendingDaily =
        _dailyCostCents + _outside / _units + inFlightEstimatedCents + upcomingEstimatedCents;
    if (sessionBudgetCents > 0 && pendingSession >= sessionBudgetCents) {
      return false;
    }
    if (dailyBudgetCents > 0 && pendingDaily >= dailyBudgetCents) {
      return false;
    }
    return true;
  }

  void _rolloverDayIfNeeded() {
    final nowStamp = _currentDayStamp();
    if (nowStamp != _dayStamp) {
      // In-flight work counts against the settlement day. Release only
      // this host's unspent allowance from the previous calendar day.
      final pending = inFlightEstimatedCents;
      if (ledger != null && _held > 0) {
        _writeExposure((_dailyCostCents * _units).ceil());
      }
      _dayStamp = nowStamp;
      _dailyCostCents = 0.0;
      _outside = _held = 0;
      _loaded = _storageError = _serverUsageAvailable = false;
      if (pending > 0 && ledger != null) _writeExposure(_exposure(0));
    }
  }

  int _currentDayStamp() {
    final d = _calendarClock();
    return d.year * 10000 + d.month * 100 + d.day;
  }
}

/// One post-processing job keeps its own ceiling across retries. Its pending
/// and settled costs consume daily capacity, never the current live lease.
final class RecordingTranslationBudget {
  RecordingTranslationBudget._(this._shared, this.limitCents);
  final TranslationBudgetGuard _shared;
  final int limitCents;
  double _spent = 0;
  double _pending = 0;

  double get spentCents => _spent;
  double get pendingCents => _pending;

  bool tryReserve(double estimate, {required int dailyBudgetCents}) {
    if (!estimate.isFinite || estimate < 0 || limitCents < 0) return false;
    if (limitCents > 0 && _spent + _pending + estimate >= limitCents) return false;
    if (!_shared.isWithinBudget(
      sessionBudgetCents: 0,
      dailyBudgetCents: dailyBudgetCents,
      upcomingEstimatedCents: estimate,
    )) return false;
    if (!_shared._cover(estimate, dailyBudgetCents)) return false;
    _pending += estimate;
    _shared._recordingPending += estimate;
    return true;
  }

  void settleUsage({
    required double costCents,
    required bool isServerConfirmed,
    required double reservedCents,
  }) {
    _shared._rolloverDayIfNeeded();
    if (reservedCents.isFinite && reservedCents > 0) {
      final release = reservedCents.clamp(0.0, _pending);
      _pending -= release;
      _shared._recordingPending =
          (_shared._recordingPending - release).clamp(0.0, double.infinity);
    }
    if (costCents.isFinite && costCents > 0) {
      _spent += costCents;
      _shared._dailyCostCents += costCents;
    }
    if (isServerConfirmed && costCents > 0) _shared._serverUsageAvailable = true;
    if (costCents > 0 || reservedCents > 0) _shared._settled();
  }
}

/// Hardware telemetry snapshot used to enforce non-disableable PureLive AI guardrails (R3).
final class DeviceTranslationProfile {
  const DeviceTranslationProfile({
    this.buildFlavor = TranslationBuildFlavor.standard,
    this.totalRamBytes = 8 * 1024 * 1024 * 1024,
    this.isArm64 = true,
    this.hardwareVideoDecodeVerified = true,
  });

  final TranslationBuildFlavor buildFlavor;
  final int totalRamBytes;
  final bool isArm64;
  final bool hardwareVideoDecodeVerified;
}

/// Bounded serial audio sender guaranteeing strictly ordered `send()` / `finishInput()`
/// bounded by BOTH duration (`<= 10s`, accommodating standard 6-10s HLS segments) AND bytes (`<= 512 KiB`),
/// propagating upstream pause/resume backpressure, coalescing redundant pending `finishInput`
/// barriers without EVER dropping the trailing EOF/final-utterance barrier, and emitting Gap
/// callbacks on frame drop (P0-4 / P1-1 / P1-2 / P1-17).
final class _SerialAudioSender {
  _SerialAudioSender({
    required this.session,
    required this.onFrameDispatched,
    required this.onDropGap,
    required this.onError,
    this.onBackpressureChanged,
  });

  static const int maxDurationUs = 10000000;
  static const int maxBytes = 512 * 1024;
  static const int _highWaterDurationUs = 8000000;
  static const int _lowWaterDurationUs = 5000000;
  static const int _highWaterBytes = 400 * 1024;
  static const int _lowWaterBytes = 256 * 1024;
  static const int maxPendingControlTasks = 4;

  final SpeechSession session;
  final void Function(TimedAudioFrame frame) onFrameDispatched;
  final void Function(int droppedFrames) onDropGap;
  final void Function(Object error) onError;
  final void Function(bool paused)? onBackpressureChanged;

  final Queue<_AudioSendTask> _queue = Queue();
  int _queuedDurationUs = 0;
  int _queuedBytes = 0;
  int _pendingControlTasks = 0;
  bool _backpressured = false;
  bool _draining = false;
  bool _closed = false;

  void _updateBackpressure() {
    if (_closed) return;
    if (!_backpressured &&
        (_queuedDurationUs >= _highWaterDurationUs ||
            _queuedBytes >= _highWaterBytes)) {
      _backpressured = true;
      onBackpressureChanged?.call(true);
    } else if (_backpressured &&
        _queuedDurationUs <= _lowWaterDurationUs &&
        _queuedBytes <= _lowWaterBytes) {
      _backpressured = false;
      onBackpressureChanged?.call(false);
    }
  }

  void enqueueFrame(TimedAudioFrame frame) {
    if (_closed) return;
    final frameBytes = frame.data.length;
    final frameDurUs = frame.durationUs > 0 ? frame.durationUs : 0;

    // Evict oldest audio frames ONLY (never evict `finishInput` control barriers!).
    var dropped = 0;
    while (_queue.isNotEmpty &&
        (_queuedDurationUs + frameDurUs > maxDurationUs ||
            _queuedBytes + frameBytes > maxBytes)) {
      _AudioSendTask? oldestFrame;
      for (final t in _queue) {
        if (t.frame != null) {
          oldestFrame = t;
          break;
        }
      }
      if (oldestFrame == null) break;
      _queue.remove(oldestFrame);
      _queuedDurationUs -= oldestFrame.frame!.durationUs > 0
          ? oldestFrame.frame!.durationUs
          : 0;
      _queuedBytes -= oldestFrame.frame!.data.length;
      dropped++;
    }
    if (dropped > 0) {
      onDropGap(dropped);
    }

    _queue.add(_AudioSendTask.frame(frame));
    _queuedDurationUs += frameDurUs;
    _queuedBytes += frameBytes;
    _updateBackpressure();
    _pump();
  }

  /// P0-4 / P1-2: Coalesce consecutive trailing `finishInput` barriers; when saturated
  /// with new audio after prior barriers, evict the OLDEST intermediate barrier and ALWAYS
  /// append the new finish barrier at the tail so the final utterance/EOF is never dropped!
  Future<void> enqueueFinishInput() {
    if (_closed) return Future.value();
    // If tail is already a finish barrier (no audio frames added since), coalesce onto its future!
    if (_queue.isNotEmpty && _queue.last.frame == null) {
      return _queue.last.done!.future;
    }
    while (_pendingControlTasks >= maxPendingControlTasks) {
      _AudioSendTask? oldestBarrier;
      for (final t in _queue) {
        if (t.frame == null) {
          oldestBarrier = t;
          break;
        }
      }
      if (oldestBarrier == null) break;
      _queue.remove(oldestBarrier);
      _pendingControlTasks--;
      if (oldestBarrier.done != null && !oldestBarrier.done!.isCompleted) {
        oldestBarrier.done!.complete();
      }
    }
    final done = Completer<void>();
    _queue.add(_AudioSendTask.finish(done));
    _pendingControlTasks++;
    _pump();
    return done.future;
  }

  void close() {
    _closed = true;
    _queuedDurationUs = 0;
    _queuedBytes = 0;
    _pendingControlTasks = 0;
    if (_backpressured) {
      _backpressured = false;
      onBackpressureChanged?.call(false);
    }
    while (_queue.isNotEmpty) {
      final task = _queue.removeFirst();
      if (task.done != null && !task.done!.isCompleted) {
        task.done!.complete();
      }
    }
  }

  void _pump() {
    if (_draining || _closed) return;
    _draining = true;
    unawaited(_drainLoop());
  }

  Future<void> _drainLoop() async {
    try {
      while (!_closed && _queue.isNotEmpty) {
        final task = _queue.removeFirst();
        if (task.frame != null) {
          _queuedDurationUs -= task.frame!.durationUs > 0
              ? task.frame!.durationUs
              : 0;
          _queuedBytes -= task.frame!.data.length;
          _updateBackpressure();
        } else if (_pendingControlTasks > 0) {
          _pendingControlTasks--;
        }
        try {
          if (task.frame != null) {
            await session.send(task.frame!);
            onFrameDispatched(task.frame!);
          } else {
            await session.finishInput();
          }
        } catch (e) {
          if (!_closed) onError(e);
        } finally {
          if (task.done != null && !task.done!.isCompleted) {
            task.done!.complete();
          }
        }
      }
    } finally {
      _draining = false;
      if (!_closed && _queue.isNotEmpty) _pump();
    }
  }
}

final class _AudioSendTask {
  const _AudioSendTask.frame(this.frame) : done = null;
  const _AudioSendTask.finish(this.done) : frame = null;
  final TimedAudioFrame? frame;
  final Completer<void>? done;
}

final class _InFlightCaptionTranslation {
  _InFlightCaptionTranslation({
    required this.subscription,
    required this.completer,
    required this.cancelToken,
    required this.isPreview,
    required this.isFromExistingSubtitle,
  });

  final StreamSubscription<TranslationEvent> subscription;
  final Completer<void> completer;
  final TranslationCancelToken cancelToken;
  final bool isPreview;
  final bool isFromExistingSubtitle;

  void cancelSynchronously() {
    // P0-3: Abort underlying pending HTTP transport synchronously on OFF/teardown!
    cancelToken.cancel();
    unawaited(subscription.cancel().catchError((Object _) {}));
    if (!completer.isCompleted) completer.complete();
  }
}

final class _PendingOfflineMtJob {
  const _PendingOfflineMtJob({
    required this.detectedLanguage,
    required this.identity,
    required this.sourceText,
    required this.stablePrefix,
    required this.isFromExistingSubtitle,
    required this.dispatchGen,
    required this.textEpoch,
    required this.displaySeq,
  });

  final CaptionIdentity identity;
  final String sourceText;
  final String stablePrefix;
  final String detectedLanguage;
  final bool isFromExistingSubtitle;
  final int dispatchGen;
  final int textEpoch;
  final int displaySeq;
}

/// Master pure-Dart translation orchestrator closing all Astra R1 & R2 P0/P1 findings.
final class TranslationSessionController {
  TranslationSessionController({
    TranslationPreferences initialPreferences = const TranslationPreferences(),
    DeviceTranslationProfile deviceProfile = const DeviceTranslationProfile(),
    MediaResourceArbiter? resourceArbiter,
    SubtitleRenderArbiter? renderArbiter,
    CaptionTranscriptStore? transcriptStore,
    MessageTranslationStore? messageStore,
    OfflineExecutionBudget? offlineExecutionBudget,
    TranslationBudgetGuard? budgetGuard,
    Duration leaseDebounce = const Duration(milliseconds: 300),
    int Function()? monotonicClockUs,
    DateTime Function()? calendarClock,
    bool Function(TimedAudioFrame frame)? vadEvaluator,
  }) : _prefs = initialPreferences,
       _deviceProfile = deviceProfile,
       resourceArbiter = resourceArbiter ?? MediaResourceArbiter(),
       renderArbiter = renderArbiter ?? SubtitleRenderArbiter(),
       transcriptStore = transcriptStore ?? CaptionTranscriptStore(),
       messageStore = messageStore ?? MessageTranslationStore(),
       offlineExecutionBudget =
           offlineExecutionBudget ?? OfflineExecutionBudget(),
       // P1-24: Share single process-wide monotonic Stopwatch origin with media layer!
       _monotonicClockUs = monotonicClockUs ?? TranslationClock.nowUs,
       _vadEvaluator = vadEvaluator {
    this.budgetGuard =
        budgetGuard ?? TranslationBudgetGuard(calendarClock: calendarClock);
    _messageBatcher = MessageBatcher(
      store: this.messageStore,
      clock: calendarClock,
    );
    _leaseResolver = MultiViewLeaseResolver(
      acquireDebounce: leaseDebounce,
      onLeaseChanged: _handleLeaseChanged,
    );
    _silenceGate = SilenceHallucinationGate(level: _prefs.silenceGateLevel);
    this.resourceArbiter.addAvailabilityListener(_onArbiterAvailable);
    this.offlineExecutionBudget.addAvailabilityListener(
      _onOfflineBudgetAvailable,
    );
    _snapshot = _computeSnapshot();
  }

  final MediaResourceArbiter resourceArbiter;
  final SubtitleRenderArbiter renderArbiter;
  final CaptionTranscriptStore transcriptStore;
  final MessageTranslationStore messageStore;
  final OfflineExecutionBudget offlineExecutionBudget;
  final int Function() _monotonicClockUs;
  final bool Function(TimedAudioFrame frame)? _vadEvaluator;

  final TranslationTimeline timeline = TranslationTimeline();
  final SubtitleNormalizer subtitleNormalizer = SubtitleNormalizer();
  final HypothesisStabilizer stabilizer = HypothesisStabilizer();
  late final TranslationBudgetGuard budgetGuard;
  late final MessageBatcher _messageBatcher;
  late final MultiViewLeaseResolver _leaseResolver;
  late final SilenceHallucinationGate _silenceGate;

  final StreamController<TranslationRuntimeSnapshot> _stateController =
      StreamController<TranslationRuntimeSnapshot>.broadcast();
  final StreamController<LiveCaptionEntry?> _captionController =
      StreamController<LiveCaptionEntry?>.broadcast();

  TranslationPreferences _prefs;
  DeviceTranslationProfile _deviceProfile;
  TranslationRuntimeSnapshot _snapshot = const TranslationRuntimeSnapshot();
  LiveCaptionEntry? _activeCaption;

  String _roomKey = '';
  String _roomTitle = '';
  String _streamerName = '';
  String _category = '';
  String _playerId = 'primary';
  int _roomInputGeneration = 0;

  TextTranslator? _textTranslator;
  SpeechProvider? _speechProvider;
  AudioSource? _audioSource;
  SubtitleTrackSource? _subtitleSource;
  String _activeTextModel = '';

  // Subtitle state & startup serialization (P1-08)
  StreamSubscription<SubtitleCueEvent>? _subtitleSub;
  StreamSubscription<List<SubtitleTrackInfo>>? _subtitleTrackSub;
  int _subtitleStartupGen = 0;
  bool _hasUsableTextSubtitleTrack = false;
  bool _discoveringSubtitles = false;

  bool _pendingTracks(SubtitleTrackSource source) =>
      source is SubtitleTrackDiscovery && source.subtitleDiscoveryPending;
  String? _selectedSubtitleTrackId;
  bool _startingSubtitle = false;

  // Speech state & startup serialization (P0-2 / P0-4 / P1-01 / P1-03 / P1-13 / P1-18 / P1-33)
  StreamSubscription<AudioEvent>? _audioSub;
  StreamSubscription<SpeechEvent>? _speechSub;
  SpeechSession? _speechSession;
  _SerialAudioSender? _audioSender;
  MediaResourcePermit? _speechPermit;
  OfflineThreadPermit? _offlineAsrPermit;
  AudioFormat? _negotiatedAudioFormat;
  SpeechMode? _activeSpeechMode;
  TranslationMode? _activeSpeechBillingMode;
  double _activeSpeechCentsPerMinute = 0.6;
  double _activeSpeechReservedCents = 0.0;
  TranslationCancelToken? _pendingSpeechOpenCancelToken;
  TranslationCancelToken? _activeSpeechCancelToken;
  int _speechStartupGen = 0;
  int _speechSessionGen = 0;
  bool _openingSpeech = false;
  int _activeSpeechUnbilledAudioUs = 0;
  int? _gracefulFinishingStartupGen;
  Completer<void>? _gracefulIdleCompleter;
  final Map<String, String> _pendingDirectSpeechSource = {};
  final LinkedHashMap<String, ({int lastRev, bool committed, int displaySeq})>
  _directTranslationState = LinkedHashMap();
  final Set<String> _evictedDirectTranslationIds = {};
  int _evictedDirectTranslationMaxSeq = 0;
  bool _offlineAsrWaitingForBudget = false;
  bool _evidenceConsumeScheduled = false;
  MediaTimeUs? _pendingConsumeEndUs;

  // Global dispatch generation, room/subtitle/multiview transitions & in-flight caption translations
  int _dispatchGeneration = 0;
  int _textProviderEpoch = 0;
  int _subtitleSourceEpoch = 0;
  final Map<String, int> _subtitleOwnershipAcquireGenByPlayer = {};
  int _nextSubtitleAcquireGen = 0;
  int _roomTransitionGen = 0;
  int _multiViewTransitionGen = 0;
  int _endpointTransitionGen = 0;
  final Set<_InFlightCaptionTranslation> _inFlightCaptionTranslations = {};
  final Queue<_PendingOfflineMtJob> _pendingOfflineMtQueue = Queue();
  static const int _maxPendingOfflineMtJobs = 4;
  final Set<OfflineThreadPermit> _ownedOfflinePermits = {};

  // Reconcile coalescing (P1-01)
  bool _reconciling = false;
  bool _reconcilePending = false;

  // Lifecycle, ordering & guardrail state
  bool _backgrounded = false;
  bool _screenLocked = false;
  bool _playbackPaused = false;
  // Binding a provider can wait for outstanding audio and subtitle shutdown.
  // An input snapshot from before that wait must not undo a later player event.
  int _pauseRevision = 0, _positionRevision = 0, _rateRevision = 0;
  bool _standaloneOrCastWithoutSyncAudio = false;
  bool _multiViewMode = false;
  Set<String> _visibleRoomKeys = const {};
  void Function(TranslationLease)? _deferredGrant;
  // A cooler OS reading removes only the thermal restriction. Memory and
  // sustained RTF failures remain latched until a successful recheck.
  bool _previewLimited = false;
  bool _mtLimited = false;
  bool _asrLimited = false;
  bool get _thermalCritical => _thermalSeverity == ThermalSeverity.critical;
  bool get _thermalPreviewBlocked =>
      _thermalCritical || _thermalSeverity == ThermalSeverity.serious;
  bool get _previewDisabledByGuardrail => _previewLimited || _thermalPreviewBlocked;
  bool get _localMtDisabledByGuardrail => _mtLimited || _thermalCritical;
  bool get _localAsrDisabledByGuardrail => _asrLimited || _thermalCritical;
  double _currentRtf = 0.0;
  MonotonicTimeUs? _rtfOverloadSinceUs;
  int _estimatedAiMemoryBytes = 0;
  ThermalSeverity _thermalSeverity = ThermalSeverity.nominal;
  int _consecutiveTranslationFailures = 0;
  TranslationEpoch? _textOutcomeEpoch;
  int _lastTextOutcome = -1;
  _FailedAttempt? _speechFailure;
  _FailedAttempt? _textFailure;

  TranslationStateReason _failureReason(Object? error, {bool audio = false}) {
    final kind = error is TranslationError ? error.kind : null;
    if (audio || kind == TranslationErrorKind.audioSourceLost) {
      return TranslationStateReason.noAudioSource;
    }
    if (_prefs.mode == TranslationMode.localOffline) {
      return TranslationStateReason.modelLoadFailed;
    }
    return switch (kind) {
      TranslationErrorKind.permission || TranslationErrorKind.authentication ||
      TranslationErrorKind.sessionExpired => TranslationStateReason.authFailed,
      TranslationErrorKind.quotaExceeded => TranslationStateReason.providerQuota,
      TranslationErrorKind.rateLimited => TranslationStateReason.providerBusy,
      TranslationErrorKind.modelUnavailable || TranslationErrorKind.unsupportedLanguage ||
      TranslationErrorKind.unsupportedFormat => TranslationStateReason.modelLoadFailed,
      _ => TranslationStateReason.networkError,
    };
  }

  void _failSpeech(int generation, Object? error, {bool audio = false}) {
    if (_disposed || generation != _speechStartupGen || !_prefs.enabled ||
        _isSuspended()) return;
    // Settle and detach synchronously. Never publish an error from the old
    // stream after an asynchronous cancellation or a room handoff.
    _speechFailure = (
      epoch: timeline.epoch,
      reason: _failureReason(error, audio: audio),
      kind: error is TranslationError ? error.kind : null,
    );
    // Keep final translations for history, but retire the interrupted stream
    // before cancellation callbacks can repopulate the live overlay.
    _retiredSpeechThrough = _latestDisplaySeq;
    unawaited(_teardownSpeechPipeline());
    if (_activeCaption?.isFromExistingSubtitle == false) _setActiveCaption(null);
    _emitSnapshot(_computeSnapshot());
  }

  void _resetTextFailures() {
    _textFailure = null;
    _consecutiveTranslationFailures = 0;
    _lastTextOutcome = -1;
    _textOutcomeEpoch = timeline.epoch;
  }

  bool canRetryTranslation(String roomKey, TranslationRuntimeSnapshot expected) {
    if (_disposed || !_prefs.enabled || _isSuspended() || roomKey != _roomKey ||
        _roomKey.isEmpty || expected.epoch != timeline.epoch ||
        expected.reason != _snapshot.reason || expected.activeMode != _prefs.mode ||
        expected.activeLease != _leaseResolver.activeLease ||
        (_multiViewMode && (_leaseResolver.activeLease == null ||
            !_leaseMatchesCurrentRoom(_leaseResolver.activeLease!)))) return false;
    final speech = _speechFailure;
    final retrySpeech = speech?.epoch == expected.epoch && speech?.reason == expected.reason;
    final failure = retrySpeech ? speech : _textFailure;
    if (failure == null || failure.epoch != expected.epoch || failure.reason != expected.reason) {
      return false;
    }
    // A restarted Companion can recover a missing runtime in the same room.
    // Invalid language/format uses the same banner but needs settings changes.
    final modelRetry = expected.reason == TranslationStateReason.modelLoadFailed &&
        (_prefs.mode == TranslationMode.localOffline ||
         (_prefs.mode == TranslationMode.companion &&
          failure.kind == TranslationErrorKind.modelUnavailable));
    if (!modelRetry && expected.reason != TranslationStateReason.networkError &&
        expected.reason != TranslationStateReason.providerBusy &&
        expected.reason != TranslationStateReason.noAudioSource) return false;
    if (retrySpeech) return true;
    final line = _activeCaption;
    return line != null && line.identity.epoch == expected.epoch &&
        line.phase == CaptionPhase.committed &&
        line.translationStatus == CaptionTranslationStatus.failed &&
        _compatibleTextTranslator != null && _isBudgetGranted();
  }

  /// An explicit retry is scoped to the failed playback, never a new room,
  /// changed provider or different window. Leave a healthy speech tap alone.
  Future<void> retryTranslation(String roomKey, TranslationRuntimeSnapshot expected) async {
    if (!canRetryTranslation(roomKey, expected)) return;
    if (_speechFailure?.epoch == expected.epoch &&
        _speechFailure?.reason == expected.reason) {
      _speechFailure = null;
      await _requestReconcile();
      return;
    }
    final line = _activeCaption!;
    _resetTextFailures();
    // Results already in flight can update history, but must not supersede
    // this explicit retry while its provider request is pending.
    _lastTextOutcome = _latestDisplaySeq;
    _emitSnapshot(_computeSnapshot());
    await _translateUtterance(
      identity: line.identity,
      phase: line.phase,
      sourceText: line.sourceText,
      detectedLanguage: line.sourceLanguage,
      stablePrefix: line.sourceText,
      unstableTail: '',
      isPreview: false,
      isFromExistingSubtitle: line.isFromExistingSubtitle,
      explicitRetry: true,
    );
  }

  int _requestSeq = 0;
  int _latestDisplaySeq = 0;
  int _activeOverlayDisplaySeq = 0;
  int _retiredSpeechThrough = 0;
  bool _disposed = false;

  final List<CommittedSentence> _contextWindow = [];

  Stream<TranslationRuntimeSnapshot> get stateStream => _stateController.stream;
  Stream<LiveCaptionEntry?> get captionStream => _captionController.stream;
  TranslationRuntimeSnapshot get snapshot => _snapshot;
  TranslationPreferences get preferences => _prefs;
  LiveCaptionEntry? get activeCaption => _activeCaption;
  MessageBatcher get messageBatcher => _messageBatcher;

  int _chatGeneration = 0;

  int? chatGenerationFor(String roomKey) {
    if (_disposed || !_prefs.enabled || _isSuspended() ||
        roomKey != _roomKey || _compatibleTextTranslator == null) return null;
    return _chatGeneration;
  }

  MultiViewLeaseResolver get leaseResolver => _leaseResolver;

  int get sharedOfflineThreadBudget => offlineExecutionBudget.maxSharedThreads;
  AudioFormat? get negotiatedAudioFormat => _negotiatedAudioFormat;
  SpeechMode? get activeSpeechMode => _activeSpeechMode;

  int get activeSpeechAudioConsumerCount => _audioSub == null ? 0 : 1;

  int get activeSpeechLeaseCount => _multiViewMode
      ? _leaseResolver.activeSpeechLeaseCount
      : resourceArbiter.activePermitsOf(
          MediaResourceKind.liveSpeechTranslation,
        );

  MonotonicTimeUs _nowMonotonic() => MonotonicTimeUs(_monotonicClockUs());

  TextTranslator? get _compatibleTextTranslator {
    final t = _textTranslator;
    if (t == null || t.mode != _prefs.mode) return null;
    if (t.mode == TranslationMode.localOffline &&
        _deviceProfile.buildFlavor != TranslationBuildFlavor.pureLiveAi) {
      return null;
    }
    return t;
  }

  SpeechProvider? get _compatibleSpeechProvider {
    final s = _speechProvider;
    if (s == null || s.mode != _prefs.mode) return null;
    if (s.mode == TranslationMode.localOffline &&
        _deviceProfile.buildFlavor != TranslationBuildFlavor.pureLiveAi) {
      return null;
    }
    return s;
  }

  /// Jointly negotiates `(SpeechMode, AudioFormat)` from source & provider capabilities (P0-4).
  ({SpeechMode mode, AudioFormat format})? _negotiateSpeechPlan({
    required AudioSource source,
    required SpeechProvider provider,
  }) {
    final modes = provider.capabilities.modes;
    if (modes.isEmpty) return null;

    final wantsDirect =
        modes.contains(SpeechMode.directTranslation) &&
        (_prefs.displayMode == TranslationDisplayMode.targetOnly ||
            _compatibleTextTranslator == null);

    final orderedModes = <SpeechMode>[
      if (wantsDirect) SpeechMode.directTranslation,
      if (modes.contains(SpeechMode.streamingAsr)) SpeechMode.streamingAsr,
      if (modes.contains(SpeechMode.chunkedAsr)) SpeechMode.chunkedAsr,
      for (final m in modes)
        if (m != SpeechMode.streamingAsr &&
            m != SpeechMode.chunkedAsr &&
            !(wantsDirect && m == SpeechMode.directTranslation))
          m,
    ];

    final srcFormats = source.capabilities.supportedFormats;
    for (final mode in orderedModes) {
      final modeFormats = provider.capabilities.formatsForMode(mode);
      for (final pf in modeFormats) {
        if (srcFormats.contains(pf)) {
          return (mode: mode, format: pf);
        }
      }
    }
    return null;
  }

  /// Binds providers & media adapters.
  /// P1-02: Swapping ONLY text translator does NOT bump speech epoch or break live speech!
  Future<void> configureEndpoints({
    TextTranslator? textTranslator,
    SpeechProvider? speechProvider,
    AudioSource? audioSource,
    SubtitleTrackSource? subtitleSource,
    String? playerId,
    String? textModel,
    bool? playbackPaused,
    MediaTimeUs? initialHistoryPosition,
    double? playbackRate,
  }) async {
    // P1-2: Guard concurrent endpoint reconfigurations with a monotonic transition generation!
    final epGen = ++_endpointTransitionGen;
    final pauseAtBind = _pauseRevision;
    final positionAtBind = _positionRevision;
    final rateAtBind = _rateRevision;
    final textChanged = !identical(textTranslator, _textTranslator) ||
        (textModel != null && textModel != _activeTextModel);
    final speechChanged = !identical(speechProvider, _speechProvider);
    final audioChanged = !identical(audioSource, _audioSource);
    final subtitleChanged = !identical(subtitleSource, _subtitleSource);
    final playerChanged =
        playerId != null && playerId.isNotEmpty && playerId != _playerId;

    // P1-4 / P1-5: Cancel text & subtitle MT work SYNCHRONOUSLY BEFORE any await teardown!
    if (textChanged) {
      _resetTextFailures();
      _textProviderEpoch++;
      // Reject new work on the previous endpoint while audio tears down.
      _textTranslator = null;
      _chatGeneration++;
      messageStore.clearAll();
      _cancelInFlightCaptionTranslations();
      _messageBatcher.suspendAndClear();
    }
    if (subtitleChanged || playerChanged) {
      _subtitleSourceEpoch++;
      _cancelInFlightSubtitleCaptionTranslations();
    }

    // A resume or rate change can reconcile while the old decoder is
    // closing. Retire both changing inputs before yielding, or the old tap
    // can reopen and look compatible with the new stream's audio format.
    final closing = <Future<void>>[];
    if (speechChanged || audioChanged || playerChanged) {
      _speechFailure = null;
      _audioSource = null;
      closing.add(_teardownSpeechPipeline());
    }
    if (subtitleChanged || playerChanged) {
      // Teardown captures the old source for native subtitle restoration.
      closing.add(_teardownSubtitlePipeline(releaseRenderOwnership: true));
      _subtitleSource = null;
    }
    if (closing.isNotEmpty) {
      await Future.wait(closing);
      if (_disposed || epGen != _endpointTransitionGen) return;
    }

    _textTranslator = textTranslator;
    _speechProvider = speechProvider;
    _audioSource = audioSource;
    _subtitleSource = subtitleSource;
    if (initialHistoryPosition != null && positionAtBind == _positionRevision) {
      timeline.updatePlaybackPosition(mediaTimeUs: initialHistoryPosition,
          monotonicTimeUs: _nowMonotonic(), isLiveEdge: false);
    }
    if (playbackPaused != null && pauseAtBind == _pauseRevision) {
      _playbackPaused = playbackPaused;
      timeline.setPaused(playbackPaused, _nowMonotonic());
    }
    if (playbackRate != null && rateAtBind == _rateRevision) {
      timeline.setPlaybackRate(playbackRate, _nowMonotonic());
    }
    if (playerId != null && playerId.isNotEmpty) {
      _playerId = playerId;
    }
    if (textModel != null) {
      _activeTextModel = textModel;
    }

    // P1-2: Replacing ONLY subtitleSource does NOT advance shared speech providerEpoch!
    if (speechChanged || audioChanged) {
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
    } else if (subtitleChanged) {
      _propagateSubtitleEpoch();
    }
    await _requestReconcile();
  }

  /// Updates user preferences with synchronous OFF cancellation & per-channel chat cleanup (P0-7 / P1-12 / P1-34 / P1-35).
  Future<void> updatePreferences(TranslationPreferences next) async {
    final prev = _prefs;
    final wasEnabled = prev.enabled;
    final modeChanged = prev.mode != next.mode;
    final langChanged =
        prev.sourceLanguage != next.sourceLanguage ||
        prev.targetLanguage != next.targetLanguage;
    final inputChanged =
        prev.inputSource != next.inputSource ||
        prev.preferExistingSubtitles != next.preferExistingSubtitles;

    _prefs = next;
    _silenceGate.level = next.silenceGateLevel;

    // P1-35: Trim or clear sliding context window immediately when size decreases!
    if (next.contextWindowSize <= 0) {
      _contextWindow.clear();
    } else {
      while (_contextWindow.length > next.contextWindowSize) {
        _contextWindow.removeAt(0);
      }
    }

    if (!next.enabled || modeChanged || langChanged ||
        prev.glossaryRevision != next.glossaryRevision) {
      _chatGeneration++;
      _messageBatcher.suspendAndClear();
      messageStore.clearAll();
    }

    // P1-12: Clear disabled chat channels immediately without disturbing enabled channels.
    if (prev.translateSuperChat && !next.translateSuperChat) {
      _messageBatcher.clearChannel(superChat: true);
    }
    if (prev.translateVisibleChat && !next.translateVisibleChat) {
      _messageBatcher.clearChannel(superChat: false);
    }

    // P0-1: Switching inference mode synchronously invalidates incompatible endpoints & offline telemetry!
    if (modeChanged) {
      if (_textTranslator != null && _textTranslator!.mode != next.mode) {
        _textTranslator = null;
      }
      if (_speechProvider != null && _speechProvider!.mode != next.mode) {
        _speechProvider = null;
      }
      if (next.mode != TranslationMode.localOffline) {
        _offlineAsrWaitingForBudget = false;
        _resetOfflineGuardrailFlags();
        _thermalSeverity = ThermalSeverity.nominal;
        _estimatedAiMemoryBytes = 0;
        _currentRtf = 0;
      }
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
    } else if (langChanged) {
      // P1-34: Language change resets subtitleNormalizer & advances provider epoch!
      subtitleNormalizer.reset();
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
    }

    if (!next.enabled) {
      // P0-1 / P0-7: Synchronous invalidation of ALL dispatch & active HTTP/WS paths BEFORE first await!
      _dispatchGeneration++;
      _speechStartupGen++;
      _subtitleStartupGen++;
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
      _cancelInFlightCaptionTranslations();
      _pendingSpeechOpenCancelToken?.cancel();
      _activeSpeechCancelToken?.cancel();
      _setActiveCaption(null);
      _emitSnapshot(_computeSnapshot());
      if (wasEnabled || _speechSession != null || _subtitleSub != null) {
        await _teardownActivePipelines(releaseRenderOwnership: true);
      }
      _emitSnapshot(_computeSnapshot());
      return;
    }

    if (modeChanged || langChanged || inputChanged) {
      _speechFailure = null;
      _resetTextFailures();
      _setActiveCaption(null);
    }
    if (modeChanged || langChanged) {
      _consecutiveTranslationFailures = 0;
      _contextWindow.clear();
      _dispatchGeneration++;
      _cancelInFlightCaptionTranslations();
      _pendingSpeechOpenCancelToken?.cancel();
      await _teardownSpeechPipeline();
    }
    if (inputChanged && next.inputSource == TranslationInputSource.speechOnly) {
      await _teardownSubtitlePipeline(releaseRenderOwnership: true);
    }

    await _requestReconcile();
  }

  /// Hardware evidence can arrive after the room is already playing. Keep
  /// its timeline, transcript, provider budget and MultiView lease alive.
  void updateHardwareProfile(DeviceTranslationProfile profile) {
    if (_disposed || profile.buildFlavor != _deviceProfile.buildFlavor) return;
    _deviceProfile = profile;
    if (_prefs.mode == TranslationMode.localOffline) {
      unawaited(_requestReconcile());
    }
  }

  /// Room switch: synchronously detaches BOTH pipelines and fences overlapping calls (P1-4 / P1-5).
  Future<void> enterRoom({
    required String roomKey,
    String roomTitle = '',
    String streamerName = '',
    String category = '',
    int? inputGeneration,
    bool clearPlaybackInputs = false,
  }) async {
    final previousRoom = _roomKey;
    final transitionGen = ++_roomTransitionGen;
    _setActiveCaption(null);

    // P1-4: Synchronously invalidate generations and detach active subscriptions FIRST!
    _dispatchGeneration++;
    _speechStartupGen++;
    _subtitleStartupGen++;
    _cancelInFlightCaptionTranslations();
    _messageBatcher.suspendAndClear();
    // Teardown captures the previous subtitle owner synchronously. Drop
    // both endpoints before yielding so a concurrent reconcile cannot
    // subscribe again to the player that is being released.
    final closing = _teardownActivePipelines(releaseRenderOwnership: true);
    if (clearPlaybackInputs) {
      _endpointTransitionGen++;
      _audioSource = null;
      _subtitleSource = null;
    }
    await closing;
    if (_disposed || transitionGen != _roomTransitionGen) return;
    _chatGeneration++;
    _roomKey = roomKey;
    _roomTitle = roomTitle;
    _streamerName = streamerName;
    _category = category;
    _roomInputGeneration = inputGeneration ?? (_roomInputGeneration + 1);

    timeline.onRoomChanged(monotonicTimeUs: _nowMonotonic());
    _propagateSubtitleEpoch();
    subtitleNormalizer.reset();
    stabilizer.reset();
    _silenceGate.reset();
    _contextWindow.clear();
    _speechFailure = null;
    _resetTextFailures();
    _activeOverlayDisplaySeq = 0;
    _hasUsableTextSubtitleTrack = false;
    _discoveringSubtitles = false;
    _selectedSubtitleTrackId = null;
    budgetGuard.resetSession();

    if (previousRoom.isNotEmpty && previousRoom != roomKey &&
        !_visibleRoomKeys.contains(previousRoom)) {
      transcriptStore.clearRoom(previousRoom);
      messageStore.clearRoom(previousRoom);
    }
    await _requestReconcile();
  }

  /// Source/line switch or upstream renewal (P1-34: resets subtitleNormalizer).
  Future<void> onSourceChanged() async {
    _dispatchGeneration++;
    _speechStartupGen++;
    _cancelInFlightCaptionTranslations();
    timeline.onSourceChanged();
    _propagateSubtitleEpoch();
    subtitleNormalizer.reset();
    stabilizer.reset();
    _silenceGate.reset();
    _setActiveCaption(null);
    if (_prefs.enabled) {
      await _teardownSpeechPipeline();
      await _requestReconcile();
    }
  }

  /// Seek or timeshift move (P1-03 / P1-07 / P1-34 / P2-1).
  Future<void> onSeek(
    MediaTimeUs targetMediaUs, {
    bool isLiveEdge = false,
  }) async {
    _dispatchGeneration++;
    _speechStartupGen++;
    _cancelInFlightCaptionTranslations();
    _setActiveCaption(null);
    final seekRevision = ++_positionRevision;
    final seekEpoch = timeline.onSeek(targetMediaUs, _nowMonotonic(), isLiveEdge: isLiveEdge);
    _propagateSubtitleEpoch();
    subtitleNormalizer.reset();
    stabilizer.reset();
    _silenceGate.reset();

    await _teardownSpeechPipeline();

    if (_disposed || !_prefs.enabled || !timeline.isCurrentEpoch(seekEpoch)) return;

    // P1-07: Local/VOD or timeshift-capable audio sources keep live ASR on seek instead of historical-only fallback!
    final canCaptureOffLiveEdge = _isAudioSourceEligibleOffLiveEdge();
    if (!isLiveEdge && !canCaptureOffLiveEdge && !_hasUsableTextSubtitleTrack) {
      // The decoder may have sent newer samples while cancellation awaited
      // the previous speech session. Do not rewind the overlay to the drag.
      if (seekRevision == _positionRevision) followHistory(targetMediaUs, force: true);
      return;
    }
    await _requestReconcile();
  }

  void clearTranscript(String roomKey) {
    if (_disposed) return;
    // Paused history may never receive another position tick. Only clear
    // the replayed entry, leaving live caption capture undisturbed.
    if (roomKey == _roomKey && !timeline.isLiveEdge &&
        !_hasUsableTextSubtitleTrack && !_isAudioSourceEligibleOffLiveEdge()) {
      _setActiveCaption(null);
    }
    transcriptStore.clearRoom(roomKey);
  }

  /// Follow the decoder's already-sampled DVR position. A normal tick must
  /// never restart speech, bump an epoch or send old text for translation.
  void followHistory(MediaTimeUs position, {bool force = false}) {
    if (_disposed || !_prefs.enabled || _isSuspended() || timeline.isLiveEdge ||
        _hasUsableTextSubtitleTrack || _isAudioSourceEligibleOffLiveEdge()) return;
    _positionRevision++;
    timeline.updatePlaybackPosition(
      mediaTimeUs: position, monotonicTimeUs: _nowMonotonic(),
    );
    final hit = transcriptStore.lookupAt(
      roomKey: _roomKey,
      mediaTimeUs: position,
      playbackEpoch: timeline.epoch,
      subtitleOffsetMs: _prefs.subtitleOffsetMs,
      speechOffsetMs: _prefs.speechOffsetMs,
    );
    if (!force && identical(hit, _activeCaption) &&
        _snapshot.state == TranslationRuntimeState.historical) return;
    _setActiveCaption(hit);
    _emitSnapshot(_computeSnapshot().copyWith(
      state: TranslationRuntimeState.historical,
      reason: TranslationStateReason.none,
      message: hit == null ? '当前时间段暂无语音字幕' : '',
    ));
  }

  Future<void> onAudioTrackChanged() async {
    _dispatchGeneration++;
    _speechStartupGen++;
    _cancelInFlightCaptionTranslations();
    timeline.onAudioTrackChanged();
    _propagateSubtitleEpoch();
    stabilizer.reset();
    _silenceGate.reset();
    _setActiveCaption(null);
    if (_prefs.enabled) {
      await _teardownSpeechPipeline();
      await _requestReconcile();
    }
  }

  /// Discard text from the outgoing frame without inventing a new media
  /// timestamp. Only onSeek with a confirmed position starts the new epoch.
  Future<void> onReplayPending() {
    _positionRevision++;
    _dispatchGeneration++;
    _cancelInFlightCaptionTranslations();
    _setActiveCaption(null);
    return onPlaybackPaused(true);
  }

  Future<void> onPlaybackPaused(bool paused) async {
    _pauseRevision++;
    _playbackPaused = paused;
    timeline.setPaused(paused, _nowMonotonic());
    if (!_prefs.enabled) return;
    if (paused) {
      _speechStartupGen++;
      await _teardownSpeechPipeline();
    }
    await _requestReconcile();
  }

  Future<void> onPlaybackRateChanged(double rate) async {
    _rateRevision++;
    timeline.setPlaybackRate(rate, _nowMonotonic());
    if (!_prefs.enabled) return;
    await _requestReconcile();
  }

  Future<void> onAppBackgrounded(bool backgrounded) =>
      _updateVisibility(backgrounded: backgrounded);

  Future<void> onScreenLocked(bool locked) =>
      _updateVisibility(locked: locked);

  Future<void> _updateVisibility({bool? backgrounded, bool? locked}) async {
    final wasHidden = _backgrounded || _screenLocked;
    _backgrounded = backgrounded ?? _backgrounded;
    _screenLocked = locked ?? _screenLocked;
    if (_disposed || !_prefs.enabled) return;
    if (!wasHidden && (_backgrounded || _screenLocked)) {
      // Invalidate the old display immediately. Committed history remains
      // available, but a live decoder can advance during suspension.
      _dispatchGeneration++;
      _speechStartupGen++;
      _subtitleStartupGen++;
      _cancelInFlightCaptionTranslations();
      _pendingSpeechOpenCancelToken?.cancel();
      _messageBatcher.suspendAndClear();
      _setActiveCaption(null);
      await _teardownActivePipelines(releaseRenderOwnership: false);
    }
    await _requestReconcile();
  }

  Future<void> onSpecialPlaybackMode({required bool noSyncAudio}) async {
    _standaloneOrCastWithoutSyncAudio = noSyncAudio;
    if (!_prefs.enabled) return;
    if (noSyncAudio) {
      _speechStartupGen++;
      await _teardownSpeechPipeline();
    }
    await _requestReconcile();
  }

  void _retainVisibleRooms(Set<String> visible) {
    for (final key in _visibleRoomKeys.difference(visible)) {
      transcriptStore.clearRoom(key);
      messageStore.clearRoom(key);
    }
    _visibleRoomKeys = visible;
  }

  void leaveMultiView() {
    if (!_multiViewMode) return;
    ++_multiViewTransitionGen;
    _deferredGrant = null;
    _leaseResolver.revokeImmediate();
    _multiViewMode = false;
    _retainVisibleRooms(const {});
  }

  Future<TranslationLease?> updateMultiViewState(
    MultiViewLeaseInput input, {
    bool immediate = false,
    void Function(TranslationLease)? onDeferredGrant,
  }) async {
    final mvGen = ++_multiViewTransitionGen;
    _deferredGrant = null;
    _retainVisibleRooms({for (final cell in input.cells.values) cell.roomId});
    final enteringMultiView = !_multiViewMode;
    _multiViewMode = true;
    if (!_prefs.enabled) {
      _leaseResolver.revokeImmediate(TranslationStateReason.userDisabled);
      return null;
    }
    // P1-1 / P1-3: Tear down any pre-existing non-MultiView speech session BEFORE granting a new lease,
    // and fence with `_multiViewTransitionGen` so a newer `allMuted`/MultiView update is never overwritten!
    if (enteringMultiView && (_speechSession != null || _openingSpeech)) {
      await _teardownSpeechPipeline();
      if (_disposed || mvGen != _multiViewTransitionGen || !_prefs.enabled) {
        return null;
      }
    }
    final lease = _leaseResolver.update(
      input,
      audioTrackEpoch: timeline.epoch.audioTrackEpoch,
      providerEpoch: timeline.epoch.providerEpoch,
      immediate: immediate,
    );
    if (_leaseResolver.hasPendingHandoff) _deferredGrant = onDeferredGrant;
    if (enteringMultiView && lease == null) {
      await _teardownSpeechPipeline();
      if (_disposed || mvGen != _multiViewTransitionGen) return null;
      await _requestReconcile();
    }
    return lease;
  }

  void _handleLeaseChanged(
    TranslationLease? lease,
    TranslationStateReason reason,
  ) {
    // P1-1 / P1-05: Bump speech startup gen ONLY (never audioTrackEpoch), and always tear down
    // any existing speech session before reconciling so the new lease opens a clean session!
    _speechStartupGen++;
    _speechFailure = null;
    _resetTextFailures();
    if (lease == null) {
      unawaited(_teardownSpeechPipeline());
      if (_activeCaption?.phase != CaptionPhase.committed) {
        _setActiveCaption(null);
      }
      _emitSnapshot(
        _computeSnapshot(
          overrideReason: reason != TranslationStateReason.none ? reason : null,
        ),
      );
      return;
    }
    // A debounced grant arrives after updateMultiViewState has returned.
    // Let the owner bind the selected decoder before opening a speech session.
    final bind = _deferredGrant;
    _deferredGrant = null;
    if (bind != null) {
      bind(lease);
      return;
    }
    unawaited(() async {
      if (_speechSession != null || _audioSub != null) {
        await _teardownSpeechPipeline();
      }
      await _requestReconcile();
    }());
  }

  void _onArbiterAvailable() {
    if (_disposed || !_prefs.enabled) return;
    unawaited(_requestReconcile());
  }

  void _onOfflineBudgetAvailable() {
    if (_disposed || !_prefs.enabled) return;
    if (_pendingOfflineMtQueue.isNotEmpty) {
      _drainNextPendingOfflineMt();
    }
    // P1-3: Wake offline ASR ONLY when ASR actually failed to acquire a budget permit
    // (never loop-retry a failing provider.open()!)
    if (_offlineAsrWaitingForBudget &&
        _prefs.mode == TranslationMode.localOffline &&
        _speechSession == null &&
        !_openingSpeech &&
        _roomKey.isNotEmpty &&
        _compatibleSpeechProvider != null &&
        _audioSource != null) {
      _offlineAsrWaitingForBudget = false;
      unawaited(_requestReconcile());
    }
  }

  Future<void> reportOfflineTelemetry({
    int? estimatedAiMemoryBytes,
    double? rtf,
    ThermalSeverity? thermalSeverity,
  }) async {
    if (_disposed || _prefs.mode != TranslationMode.localOffline) return;

    if (estimatedAiMemoryBytes != null) {
      _estimatedAiMemoryBytes = estimatedAiMemoryBytes;
    }
    if (rtf != null && rtf.isFinite) {
      _currentRtf = rtf;
      final now = _nowMonotonic();
      if (rtf > OfflineGuardrailSpec.maxSustainedRtf) {
        _rtfOverloadSinceUs ??= now;
        if (now.us - _rtfOverloadSinceUs!.us >=
            OfflineGuardrailSpec.rtfSustainWindow.inMicroseconds) {
          _previewLimited = true;
        }
      } else {
        _rtfOverloadSinceUs = null;
      }
    }
    if (thermalSeverity != null && thermalSeverity != _thermalSeverity) {
      _thermalSeverity = thermalSeverity;
      if (_thermalPreviewBlocked) {
        // Only committed translations enter the pending queue.
        for (final job in _inFlightCaptionTranslations.where((job) => job.isPreview).toList()) {
          _inFlightCaptionTranslations.remove(job);
          job.cancelSynchronously();
        }
        if (_activeCaption?.phase != CaptionPhase.committed) {
          _setActiveCaption(null);
        }
      }
      if (_thermalCritical) {
        // Invalidate running inference even when reconcile is waiting on open().
        _dispatchGeneration++;
        _cancelInFlightCaptionTranslations();
        _messageBatcher.suspendAndClear();
        _emitSnapshot(_computeSnapshot());
        await _teardownSpeechPipeline();
      }
    }

    if (_estimatedAiMemoryBytes > OfflineGuardrailSpec.degradeAiMemoryBytes) {
      _previewLimited = true;
      _mtLimited = true;
      _pendingOfflineMtQueue.clear();
      if (_estimatedAiMemoryBytes >
          OfflineGuardrailSpec.degradeAiMemoryBytes + 100 * 1024 * 1024) {
        _asrLimited = true;
        await _teardownSpeechPipeline();
      }
    } else if (_estimatedAiMemoryBytes >
        OfflineGuardrailSpec.targetAiMemoryBytes) {
      _previewLimited = true;
    }

    if (_prefs.enabled) {
      await _requestReconcile();
    }
  }

  Future<bool> recheckOfflineGuardrails() async {
    final memorySafe =
        _estimatedAiMemoryBytes <=
        (OfflineGuardrailSpec.targetAiMemoryBytes * 0.85).round();
    final rtfSafe = _currentRtf <= OfflineGuardrailSpec.maxSustainedRtf * 0.85;
    final thermalSafe =
        _thermalSeverity == ThermalSeverity.nominal ||
        _thermalSeverity == ThermalSeverity.fair;
    if (memorySafe && rtfSafe && thermalSafe) {
      _resetOfflineGuardrailFlags();
      await _requestReconcile();
      return true;
    }
    return false;
  }

  void _resetOfflineGuardrailFlags() {
    _previewLimited = false;
    _mtLimited = false;
    _asrLimited = false;
    _rtfOverloadSinceUs = null;
  }

  Future<void> handleSubtitleCue(SubtitleCueEvent cue) async {
    if (_disposed || !_prefs.enabled || _isSuspended()) return;
    if (!_snapshot.authorization.effectiveCaption) return;
    if (!timeline.isCurrentEpoch(cue.epoch)) return;
    if (_prefs.inputSource == TranslationInputSource.speechOnly) return;

    if (cue.clearsScreen) {
      if (cue.trackId != _selectedSubtitleTrackId ||
          _activeCaption?.isFromExistingSubtitle != true) return;
      _subtitleSourceEpoch++;
      _cancelInFlightSubtitleCaptionTranslations();
      subtitleNormalizer.reset();
      _setActiveCaption(null);
      return;
    }
    final normalized = subtitleNormalizer.normalize(cue);
    if (normalized == null) return;

    final now = _nowMonotonic();
    final identity = CaptionIdentity(
      epoch: cue.epoch,
      utteranceId: normalized.utteranceId,
      sourceRevision: normalized.sourceRevision,
      translationRevision: normalized.translationRevision,
      previewRevisionCount: normalized.previewRevisionCount,
      mediaStartUs: normalized.startUs,
      mediaEndUs: normalized.endUs,
      hasMediaTiming: cue.hasMediaTiming && cue.endUs != null,
    );

    final translator = _compatibleTextTranslator;
    final effectiveDisplay = _snapshot.activeDisplayMode;
    final canTranslate =
        translator != null &&
        _snapshot.capabilities.supportsTextTranslation &&
        effectiveDisplay != TranslationDisplayMode.sourceOnly &&
        _isBudgetGranted();

    if (!canTranslate ||
        (!normalized.isFinal &&
            (!normalized.shouldTriggerPreviewTranslation ||
                _isPreviewDisabled()))) {
      final sameUtterancePreview =
          _activeCaption?.identity.utteranceId == identity.utteranceId
          ? _activeCaption?.translatedText
          : null;
      final entry = LiveCaptionEntry(
        identity: identity,
        phase: normalized.isFinal
            ? CaptionPhase.committed
            : CaptionPhase.stabilized,
        translationStatus: sameUtterancePreview != null
            ? CaptionTranslationStatus.preview
            : CaptionTranslationStatus.empty,
        sourceText: normalized.fullText,
        stableSourcePrefix: normalized.fullText,
        translatedText: sameUtterancePreview,
        sourceLanguage: cue.language,
        targetLanguage: _prefs.targetLanguage,
        updatedAtMonotonicUs: now,
        isFromExistingSubtitle: true,
      );
      final displaySeq = ++_latestDisplaySeq;
      _setOverlayCaptionIfNewer(entry, displaySeq);
      if (entry.phase == CaptionPhase.committed) {
        transcriptStore.upsertCommitted(_roomKey, entry);
      }
      return;
    }

    await _translateUtterance(
      identity: identity,
      phase: normalized.isFinal
          ? CaptionPhase.committed
          : CaptionPhase.stabilized,
      detectedLanguage: cue.language,
      sourceText: normalized.fullText,
      stablePrefix: normalized.fullText,
      unstableTail: '',
      isPreview: !normalized.isFinal,
      isFromExistingSubtitle: true,
    );
  }

  Future<bool> handleChatEvent(ChatEvent event, String presentationId) {
    if (!_prefs.enabled || _isSuspended() ||
        (_prefs.mode == TranslationMode.localOffline && _localMtDisabledByGuardrail)) {
      return Future.value(false);
    }
    final translator = _compatibleTextTranslator;
    if (translator == null) return Future.value(false);
    final capturedTextEpoch = _textProviderEpoch;
    var source = _prefs.sourceLanguage;
    if (translator case final OfflineLanguageAccess local) {
      source = OfflineLanguageMatrix.sourceFor(source, event.withoutPictures);
      if (source == 'auto' || !local.offlineLanguages.canTranslate(source, _prefs.targetLanguage)) {
        return Future.value(false);
      }
    }
    final glossary = _resolveCurrentGlossary(source);
    return _messageBatcher.enqueue(
      event: event,
      presentationId: presentationId,
      roomKey: _roomKey,
      epoch: timeline.epoch,
      authorization: _snapshot.authorization,
      translator: translator,
      sourceLanguage: source,
      targetLanguage: _prefs.targetLanguage,
      model: _activeTextModel,
      glossary: glossary,
      glossaryRevision: _prefs.glossaryRevision,
      isEpochCurrent: timeline.isCurrentEpoch,
      isAuthorized: () =>
          !_disposed &&
          _prefs.enabled &&
          !_isSuspended() &&
          capturedTextEpoch == _textProviderEpoch &&
          identical(_textTranslator, translator),
      isAuthorizedForChannel: ({required bool isSuperChat}) => isSuperChat
          ? _snapshot.authorization.effectiveSuperChat
          : _snapshot.authorization.effectiveVisibleChat,
      canSpendBudget: _isBudgetGranted,
      reserveBudget: (chars, itemCount) => _tryReserveTextCost(
        chars,
        itemCount: itemCount,
        translator: translator,
      ),
      onSettleUsage: (u, reserved) {
        budgetGuard.settleUsage(
          costCents: u.estimatedCostCents,
          isServerConfirmed: u.isServerConfirmed,
          reservedCents: reserved,
        );
        if (!_isBudgetGranted()) {
          unawaited(_requestReconcile());
        }
      },
      acquireOfflinePermit: translator.mode == TranslationMode.localOffline
          ? () {
              final permit = offlineExecutionBudget.acquirePermit(
                'offline_chat',
                requestedThreads: 1,
              );
              if (permit != null) _ownedOfflinePermits.add(permit);
              return permit;
            }
          : null,
      releaseOfflinePermit: translator.mode == TranslationMode.localOffline
          ? (permit) {
              _ownedOfflinePermits.remove(permit);
              permit.release();
              // P1-7: Wake queued offline MT work when a chat offline permit frees!
              _drainNextPendingOfflineMt();
            }
          : null,
    );
  }

  TranslationCapabilities computeCapabilities() {
    if (!_prefs.enabled) return TranslationCapabilities.disabled;

    final isOffline = _prefs.mode == TranslationMode.localOffline;
    if (isOffline) {
      if (_deviceProfile.buildFlavor != TranslationBuildFlavor.pureLiveAi) {
        return const TranslationCapabilities(
          supportsCaptionOverlay: true,
          supportsTextTranslation: false,
          supportsSpeech: false,
          supportsExistingSubtitles: false,
          unavailableReason: 'PureLive Standard 不包含离线运行时，请使用云端或局域网翻译主机',
        );
      }
      final eligible = _prefs.guardrails.isHardwareEligible(
        totalRamBytes: _deviceProfile.totalRamBytes,
        isArm64: _deviceProfile.isArm64,
        hardwareVideoDecodeVerified: _deviceProfile.hardwareVideoDecodeVerified,
      );
      if (!eligible) {
        return const TranslationCapabilities(
          supportsCaptionOverlay: true,
          supportsTextTranslation: false,
          supportsSpeech: false,
          supportsExistingSubtitles: false,
          unavailableReason: '设备内存低于 6GB 或未满足本机离线准入条件',
        );
      }
    }

    final text = _compatibleTextTranslator;
    final speech = _compatibleSpeechProvider;
    final audio = _audioSource;

    final textCaps = text?.capabilities;
    final speechCaps = speech?.capabilities;
    final audioAvailable = audio?.capabilities.isAvailable ?? false;

    final speechPlan = (audio != null && speech != null)
        ? _negotiateSpeechPlan(source: audio, provider: speech)
        : null;
    // P1-10: Resolve speech capabilities strictly for the negotiated SpeechMode!
    final resolvedSpeechCaps = speechCaps == null
        ? null
        : (speechPlan != null
              ? speechCaps.forMode(speechPlan.mode)
              : speechCaps);

    final missingPair = switch (text) {
      OfflineLanguageAccess local =>
        !local.offlineLanguages.canTranslate(_prefs.sourceLanguage, _prefs.targetLanguage),
      _ => false,
    };
    final missingSpeechLanguage = switch (speech) {
      OfflineLanguageAccess local => !local.offlineLanguages.canRecognize(_prefs.sourceLanguage),
      _ => false,
    };
    final textAvailable = text != null && !missingPair &&
        !(isOffline && _localMtDisabledByGuardrail);
    final speechAvailable =
        speech != null && !missingSpeechLanguage &&
        audioAvailable &&
        speechPlan != null &&
        !(isOffline && _localAsrDisabledByGuardrail) &&
        !_standaloneOrCastWithoutSyncAudio;

    final existingSubtitlesSupported = _subtitleSource != null;

    final supportsSource =
        (_prefs.inputSource != TranslationInputSource.speechOnly &&
            existingSubtitlesSupported) ||
        (speechAvailable && (resolvedSpeechCaps?.emitsSourceText ?? false));
    final supportsTranslated =
        textAvailable ||
        (speechAvailable && (resolvedSpeechCaps?.emitsTranslatedText ?? false));

    return TranslationCapabilities(
      supportsCaptionOverlay: true,
      supportsTextTranslation: textAvailable,
      supportsSpeech: speechAvailable,
      supportsSourceText: supportsSource,
      supportsTranslatedText: supportsTranslated,
      supportsExistingSubtitles: existingSubtitlesSupported,
      supportsRecordingSrt: isOffline ? speech != null && !missingSpeechLanguage : textAvailable || speechAvailable,
      supportsNativeFinal: resolvedSpeechCaps?.supportsNativeFinal ?? false,
      supportsGlossary: textCaps?.supportsGlossary ?? false,
      supportsContextWindow: textCaps?.supportsContextWindow ?? false,
      maxInputRealtimeFactor: resolvedSpeechCaps?.maxRealtimeFactor ?? 2.0,
      unavailableReason: missingSpeechLanguage
          ? '当前识别模型不支持所选原声语言，请调整源语言或更换识别模型'
          : missingPair
          ? '缺少所选语种的本机翻译模型，仍可查看原文'
          : isOffline && speech == null &&
              _prefs.inputSource == TranslationInputSource.speechOnly
          ? '请安装已校验的 Silero VAD 与 Zipformer，并检查 AI 语音运行库'
          : (audio != null && speech != null && speechPlan == null)
          ? '当前音源格式与语音引擎不兼容，暂不支持语音识别'
          : '',
    );
  }

  /// P1-01: Coalesced reconcile loop ensuring no state transition is ever dropped!
  Future<void> _requestReconcile() async {
    if (_disposed) return;
    if (_reconciling) {
      _reconcilePending = true;
      return;
    }
    _reconciling = true;
    try {
      do {
        _reconcilePending = false;
        await _reconcileRuntimeOnce();
      } while (_reconcilePending && !_disposed);
    } finally {
      _reconciling = false;
    }
  }

  Future<void> _reconcileRuntimeOnce() async {
    if (_disposed) return;

    if (!_prefs.enabled) {
      await _teardownActivePipelines(releaseRenderOwnership: true);
      _emitSnapshot(_computeSnapshot());
      return;
    }

    if (_prefs.mode == TranslationMode.localOffline) {
      final eligible =
          _deviceProfile.buildFlavor == TranslationBuildFlavor.pureLiveAi &&
          _prefs.guardrails.isHardwareEligible(
            totalRamBytes: _deviceProfile.totalRamBytes,
            isArm64: _deviceProfile.isArm64,
            hardwareVideoDecodeVerified:
                _deviceProfile.hardwareVideoDecodeVerified,
          );
      if (!eligible) {
        await _teardownActivePipelines(releaseRenderOwnership: true);
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.unavailable,
            overrideReason: TranslationStateReason.hardwareUnsupported,
          ),
        );
        return;
      }
    }

    final wantExistingSubtitles =
        _subtitleSource != null &&
        _prefs.inputSource != TranslationInputSource.speechOnly &&
        !_isSuspended();

    if (wantExistingSubtitles) {
      await _startSubtitlePipeline();
    } else {
      await _teardownSubtitlePipeline(
        releaseRenderOwnership:
            !_prefs.enabled ||
            _prefs.inputSource == TranslationInputSource.speechOnly,
      );
    }
    // P0-1: Guard against dispose() occurring while awaiting subtitle pipeline setup/teardown!
    if (_disposed) return;

    final nextSnapshot = _computeSnapshot();
    _emitSnapshot(nextSnapshot);

    final canRunSpeech =
        !_disposed &&
        _prefs.enabled &&
        _roomKey.isNotEmpty &&
        (timeline.isLiveEdge || _isAudioSourceEligibleOffLiveEdge()) &&
        !_isSuspended() &&
        nextSnapshot.authorization.effectiveSpeech &&
        !(_prefs.mode == TranslationMode.localOffline &&
            _localAsrDisabledByGuardrail);

    if (canRunSpeech) {
      // P0-1 / P1-10: If an active speech session's negotiated mode or format no longer matches
      // the current optimal plan, tear down and REVALIDATE full authorization before restarting!
      if (_speechSession != null &&
          _audioSource != null &&
          _compatibleSpeechProvider != null) {
        final desired = _negotiateSpeechPlan(
          source: _audioSource!,
          provider: _compatibleSpeechProvider!,
        );
        if (desired == null ||
            desired.mode != _activeSpeechMode ||
            desired.format != _negotiatedAudioFormat) {
          await _teardownSpeechPipeline();
          if (_disposed || !_prefs.enabled || _isSuspended()) return;
          final postSnapshot = _computeSnapshot();
          _emitSnapshot(postSnapshot);
          final stillCanRunSpeech =
              _roomKey.isNotEmpty &&
              (timeline.isLiveEdge || _isAudioSourceEligibleOffLiveEdge()) &&
              postSnapshot.authorization.effectiveSpeech &&
              !(_prefs.mode == TranslationMode.localOffline &&
                  _localAsrDisabledByGuardrail);
          if (!stillCanRunSpeech) return;
        }
      }
      await _startSpeechPipeline();
    } else {
      await _teardownSpeechPipeline();
    }
  }

  bool _isAudioSourceEligibleOffLiveEdge() {
    final caps = _audioSource?.capabilities;
    if (caps == null || !caps.isAvailable) return false;
    return caps.kind == AudioSourceKind.localMedia || caps.supportsTimeshift;
  }

  Future<void> _startSubtitlePipeline() async {
    final source = _subtitleSource;
    if (source == null || _subtitleSub != null || _startingSubtitle) return;
    _startingSubtitle = true;
    final gen = ++_subtitleStartupGen;
    final capturedPlayer = _playerId;

    try {
      source.updateSubtitleEpoch(timeline.epoch);
      final tracks = await source.listSubtitleTracks();
      if (_disposed ||
          gen != _subtitleStartupGen ||
          !_prefs.enabled ||
          _isSuspended() ||
          !identical(_subtitleSource, source) ||
          _playerId != capturedPlayer) {
        return;
      }

      await _reconcileSubtitleTrackOwnership(
        tracks,
        source: source,
        playerId: capturedPlayer,
        gen: gen,
      );
      if (_disposed || gen != _subtitleStartupGen) return;

      _subtitleTrackSub = source.subtitleTracks.listen((updatedTracks) {
        if (_disposed || gen != _subtitleStartupGen) return;
        unawaited(
          _handleSubtitleTracksChanged(
            updatedTracks,
            source: source,
            playerId: capturedPlayer,
            gen: gen,
          ),
        );
      }, onError: (_) {});

      _subtitleSub = source.subtitleCues.listen(
        (cue) {
          // P1-4: Fence subtitle cue callbacks against captured startup generation!
          if (_disposed || gen != _subtitleStartupGen ||
              cue.trackId != _selectedSubtitleTrackId) return;
          unawaited(handleSubtitleCue(cue));
        },
        onError: (_) {
          if (!_disposed && gen == _subtitleStartupGen) {
            unawaited(_teardownSubtitlePipeline(releaseRenderOwnership: true));
          }
        },
        onDone: () {
          if (!_disposed && gen == _subtitleStartupGen) {
            unawaited(_teardownSubtitlePipeline(releaseRenderOwnership: true));
          }
        },
      );
    } finally {
      _startingSubtitle = false;
    }
  }

  /// P1-08: Re-evaluates render ownership whenever selected subtitle track changes!
  Future<void> _handleSubtitleTracksChanged(
    List<SubtitleTrackInfo> updatedTracks, {
    required SubtitleTrackSource source,
    required String playerId,
    required int gen,
  }) async {
    final prevUsable = _hasUsableTextSubtitleTrack;
    final wasDiscovering = _discoveringSubtitles;
    final prevTrackId = _selectedSubtitleTrackId;
    if (wasDiscovering == _pendingTracks(source) &&
        prevTrackId == _findSelectedTextTrack(updatedTracks)?.id &&
        (prevTrackId == null || renderArbiter.ownerFor(playerId) ==
            SubtitleRenderOwner.translationOverlay)) return;
    await _reconcileSubtitleTrackOwnership(
      updatedTracks,
      source: source,
      playerId: playerId,
      gen: gen,
    );
    if (_disposed || gen != _subtitleStartupGen) return;
    if (wasDiscovering != _discoveringSubtitles ||
        prevUsable != _hasUsableTextSubtitleTrack ||
        prevTrackId != _selectedSubtitleTrackId) {
      await _requestReconcile();
    }
  }

  Future<void> _reconcileSubtitleTrackOwnership(
    List<SubtitleTrackInfo> tracks, {
    required SubtitleTrackSource source,
    required String playerId,
    required int gen,
  }) async {
    final prevTrackId = _selectedSubtitleTrackId;
    final selected = _findSelectedTextTrack(tracks);
    _discoveringSubtitles = _pendingTracks(source);
    _hasUsableTextSubtitleTrack = selected != null;
    _selectedSubtitleTrackId = selected?.id;
    // P1-4: Switching subtitle tracks on the SAME source bumps _subtitleSourceEpoch
    // and synchronously cancels in-flight MT for the previous track!
    if (prevTrackId != null && prevTrackId != _selectedSubtitleTrackId) {
      subtitleNormalizer.reset();
      if (_activeCaption?.isFromExistingSubtitle == true) _setActiveCaption(null);
      _subtitleSourceEpoch++;
      _cancelInFlightSubtitleCaptionTranslations();
    }

    if (selected != null) {
      // P1-2: Increment per-player acquire generation ONLY when actually acquiring new render ownership
      // (NEVER on OFF/teardown), so player B acquiring never strands player A's teardown release!
      final acquireGen = ++_nextSubtitleAcquireGen;
      _subtitleOwnershipAcquireGenByPlayer[playerId] = acquireGen;
      final lease = await renderArbiter.acquireTranslationOverlay(
        playerId: playerId,
        trackId: selected.id,
        source: source,
        previousTrackId: selected.id,
        previousNativeVisible: true,
        nowMonotonicUs: _nowMonotonic(),
      );
      if (_disposed ||
          gen != _subtitleStartupGen ||
          !_prefs.enabled ||
          _isSuspended() ||
          !identical(_subtitleSource, source)) {
        if (lease != null) {
          await _releaseSubtitleOwner(playerId, source, acquireGen);
        }
        return;
      }
      _emitSnapshot(_computeSnapshot());
    } else if (renderArbiter.ownerFor(playerId) ==
        SubtitleRenderOwner.translationOverlay) {
      final capturedAcquireGen =
          _subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0;
      if (await _releaseSubtitleOwner(playerId, source, capturedAcquireGen) && !_disposed) {
        _emitSnapshot(_computeSnapshot());
      }
    }
  }

  Future<bool> _releaseSubtitleOwner(
    String playerId, SubtitleTrackSource? source, int generation,
  ) async {
    // Player IDs are room keys. Retain a generation only while its owner
    // can still be released, and never discard a same-room replacement.
    bool current() => (_subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0) == generation;
    if (!current()) return false;
    await renderArbiter.release(playerId, source: source);
    if (!current()) return false;
    _subtitleOwnershipAcquireGenByPlayer.remove(playerId);
    return true;
  }

  SubtitleTrackInfo? _findSelectedTextTrack(List<SubtitleTrackInfo> tracks) {
    for (final t in tracks) {
      if (t.isSelected && !t.isImageBased) return t;
    }
    return null;
  }

  Future<void> _startSpeechPipeline() async {
    // P0-1: Synchronously reject speech startup after dispose() or OFF!
    if (_disposed ||
        !_prefs.enabled ||
        _speechSession != null ||
        _audioSub != null ||
        _speechFailure?.epoch == timeline.epoch ||
        _openingSpeech) {
      return;
    }
    final provider = _compatibleSpeechProvider;
    final source = _audioSource;
    if (provider == null || source == null) return;

    // P0-4: Jointly negotiate (SpeechMode, AudioFormat) BEFORE acquiring permit!
    final plan = _negotiateSpeechPlan(source: source, provider: provider);
    if (plan == null) {
      _emitSnapshot(
        _computeSnapshot(
          overrideState: TranslationRuntimeState.unavailable,
          overrideReason: TranslationStateReason.noAudioSource,
          overrideMessage: '当前音源格式与语音识别引擎不兼容',
        ),
      );
      return;
    }

    // P1-16: Acquire owned offline thread token for ASR.
    OfflineThreadPermit? offlineAsrToken;
    var offlineThreads = OfflineGuardrailSpec.maxSharedThreads;
    if (_prefs.mode == TranslationMode.localOffline) {
      offlineAsrToken = offlineExecutionBudget.acquirePermit(
        '$_playerId:offline_asr',
        requestedThreads: 1,
      );
      if (offlineAsrToken == null) {
        _offlineAsrWaitingForBudget = true;
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.degraded,
            overrideReason: TranslationStateReason.thermalOrRtf,
            overrideMessage: '离线共享线程预算已满',
          ),
        );
        return;
      }
      _offlineAsrWaitingForBudget = false;
      offlineThreads = offlineAsrToken.threads;
      _ownedOfflinePermits.add(offlineAsrToken);
    }

    _openingSpeech = true;
    final startupGen = ++_speechStartupGen;
    final epoch = timeline.epoch;
    final capturedLease = _leaseResolver.activeLease;
    final capturedRoom = _roomKey;
    final openCancelToken = TranslationCancelToken();
    _pendingSpeechOpenCancelToken = openCancelToken;
    // P1-10: Use mode-specific capabilities (never inherit streaming silence/translation flags in chunkedAsr!).
    final effectiveSpeechCaps = provider.capabilities.forMode(plan.mode);

    MediaResourcePermit? permit;
    SpeechSession? openedSession;
    StreamSubscription<SpeechEvent>? localSpeechSub;
    StreamSubscription<AudioEvent>? localAudioSub;
    _SerialAudioSender? localSender;
    var installed = false;
    var abortedByStaleTransition = false;

    try {
      permit = resourceArbiter.acquire(
        kind: MediaResourceKind.liveSpeechTranslation,
        ownerId: '$_playerId:$capturedRoom:g$startupGen',
        onPreempt: (_) {
          // P1-3: Fence preemption callback to THIS startupGen so a stale permit can NEVER
          // cancel a newer session's active cancelToken or speech pipeline!
          if (_disposed || startupGen != _speechStartupGen) {
            openCancelToken.cancel();
            return;
          }
          _speechStartupGen++;
          unawaited(_teardownSpeechPipeline());
          _emitSnapshot(
            _computeSnapshot(
              overrideState: TranslationRuntimeState.degraded,
              overrideReason: TranslationStateReason.recordPreempted,
            ),
          );
        },
      );
      if (permit == null) {
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.degraded,
            overrideReason: TranslationStateReason.recordPreempted,
          ),
        );
        return;
      }

      openedSession = await provider.open(
        SpeechRequest(
          epoch: epoch,
          mode: plan.mode,
          format: plan.format,
          sourceLanguage: _prefs.sourceLanguage,
          targetLanguage: _prefs.targetLanguage,
          glossary: _resolveCurrentGlossary(),
          silenceGateLevel: _prefs.silenceGateLevel,
          maxThreads: offlineThreads,
          cancelToken: openCancelToken,
        ),
      );

      // P0-2 / P0-3: Revalidate FULL speech authorization, cancelToken & invariants after await!
      final latestSnapshot = _computeSnapshot();
      final leaseStillValid =
          !_multiViewMode ||
          (_leaseResolver.activeLease != null &&
              _leaseResolver.activeLease == capturedLease &&
              _leaseMatchesCurrentRoom(_leaseResolver.activeLease!));

      final stillValid =
          !_disposed &&
          !openCancelToken.isCancelled &&
          startupGen == _speechStartupGen &&
          permit.isActive &&
          _prefs.enabled &&
          !_isSuspended() &&
          latestSnapshot.authorization.effectiveSpeech &&
          timeline.isCurrentEpoch(epoch) &&
          (timeline.isLiveEdge || _isAudioSourceEligibleOffLiveEdge()) &&
          _roomKey == capturedRoom &&
          identical(_speechProvider, provider) &&
          identical(_audioSource, source) &&
          provider.mode == _prefs.mode &&
          leaseStillValid &&
          _isBudgetGranted();

      if (!stillValid) {
        abortedByStaleTransition = !_disposed && _prefs.enabled;
        return;
      }

      // P1-03: Construct BOTH subscriptions into locals BEFORE publishing fields atomically!
      final sessionGen = ++_speechSessionGen;
      final activeSession = openedSession;
      final activePermit = permit;
      localSender = _SerialAudioSender(
        session: activeSession,
        onFrameDispatched: (f) {
          if (_disposed || startupGen != _speechStartupGen) return;
          _activeSpeechUnbilledAudioUs += f.durationUs;
        },
        onDropGap: (_) {
          _silenceGate.reset();
          stabilizer.reset();
        },
        onError: (error) => _failSpeech(startupGen, error),
        onBackpressureChanged: (paused) {
          if (_disposed || startupGen != _speechStartupGen) return;
          if (paused) {
            _audioSub?.pause();
          } else {
            _audioSub?.resume();
          }
        },
      );

      localSpeechSub = activeSession.events.listen(
        (ev) => unawaited(
          _handleSpeechEvent(
            ev,
            epoch: epoch,
            sessionGen: sessionGen,
            startupGen: startupGen,
            speechMode: plan.mode,
            caps: effectiveSpeechCaps,
          ),
        ),
        onError: (Object error) => _failSpeech(startupGen, error),
        onDone: () {
          if (_disposed || startupGen != _speechStartupGen) return;
          final idle = _gracefulIdleCompleter;
          if (_gracefulFinishingStartupGen == startupGen && idle != null) {
            if (!idle.isCompleted) idle.complete();
          } else {
            _failSpeech(startupGen, null);
          }
        },
      );

      final senderRef = localSender;
      localAudioSub = source
          .open(
            AudioRequest(
              epoch: epoch,
              preferredFormat: plan.format,
              roomId: capturedRoom,
            ),
          )
          .listen(
            (ev) => _handleAudioEvent(
              ev,
              epoch: epoch,
              startupGen: startupGen,
              expectedFormat: plan.format,
              caps: effectiveSpeechCaps,
              sender: senderRef,
            ),
            onError: (Object error) => _failSpeech(startupGen, error, audio: true),
            onDone: () {
              if (!_disposed && startupGen == _speechStartupGen) {
                unawaited(_gracefulFinishSpeech(startupGen, senderRef));
              }
            },
          );

      // Atomic publish once BOTH subscriptions & sender succeeded!
      _speechPermit = activePermit;
      _speechSession = activeSession;
      _audioSender = localSender;
      _speechSub = localSpeechSub;
      _audioSub = localAudioSub;
      _offlineAsrPermit = offlineAsrToken;
      _negotiatedAudioFormat = plan.format;
      _activeSpeechMode = plan.mode;
      // P1-6: Capture session's own billing mode & provider pricing rate!
      _activeSpeechBillingMode = provider.mode;
      _activeSpeechCentsPerMinute = provider is CostEstimatingSpeechProvider
          ? provider.estimatedCentsPerMinute
          : 0.6;
      _activeSpeechReservedCents = 0.0;
      _activeSpeechUnbilledAudioUs = 0;
      _activeSpeechCancelToken = openCancelToken;
      if (identical(_pendingSpeechOpenCancelToken, openCancelToken)) {
        _pendingSpeechOpenCancelToken = null;
      }
      installed = true;
    } catch (error) {
      _failSpeech(startupGen, error);
    } finally {
      _openingSpeech = false;
      if (identical(_pendingSpeechOpenCancelToken, openCancelToken)) {
        _pendingSpeechOpenCancelToken = null;
      }
      if (!installed) {
        localSender?.close();
        if (localAudioSub != null) {
          unawaited(localAudioSub.cancel().catchError((Object _) {}));
        }
        if (localSpeechSub != null) {
          unawaited(localSpeechSub.cancel().catchError((Object _) {}));
        }
        if (openedSession != null) {
          unawaited(openedSession.cancel().catchError((Object _) {}));
        }
        resourceArbiter.release(permit);
        if (offlineAsrToken != null) {
          _ownedOfflinePermits.remove(offlineAsrToken);
          offlineAsrToken.release();
        }
        // P1-01: Re-run reconcile if startup was invalidated by a newer state while still enabled!
        if (abortedByStaleTransition) {
          unawaited(_requestReconcile());
        }
      }
    }
  }

  /// P1-18: Single-flight graceful finish waiting for provider finalization/done with bounded deadline.
  Future<void> _gracefulFinishSpeech(
    int startupGen,
    _SerialAudioSender sender,
  ) async {
    if (_gracefulFinishingStartupGen == startupGen) return;
    _gracefulFinishingStartupGen = startupGen;
    final idleCompleter = Completer<void>();
    _gracefulIdleCompleter = idleCompleter;
    try {
      await sender.enqueueFinishInput().timeout(const Duration(seconds: 2));
      await idleCompleter.future.timeout(const Duration(milliseconds: 500));
    } catch (_) {
      // Deadline elapsed or session closed; proceed to teardown.
    } finally {
      if (identical(_gracefulIdleCompleter, idleCompleter)) {
        _gracefulIdleCompleter = null;
      }
      if (_gracefulFinishingStartupGen == startupGen) {
        _gracefulFinishingStartupGen = null;
      }
    }
    if (!_disposed && startupGen == _speechStartupGen) {
      await _teardownSpeechPipeline();
    }
  }

  void _handleAudioEvent(
    AudioEvent event, {
    required TranslationEpoch epoch,
    required int startupGen,
    required AudioFormat expectedFormat,
    required SpeechCapabilities caps,
    required _SerialAudioSender sender,
  }) {
    if (_disposed ||
        startupGen != _speechStartupGen ||
        !timeline.isCurrentEpoch(epoch) ||
        !_prefs.enabled ||
        _isSuspended()) {
      return;
    }

    switch (event) {
      case AudioAnchorEvent():
        if (timeline.isCurrentEpoch(event.anchor.epoch)) {
          timeline.establishAnchor(
            sourceTimeUs: event.anchor.sourceTimeUs,
            mediaTimeUs: event.anchor.mediaTimeUs,
            monotonicTimeUs: event.anchor.monotonicTimeUs,
            // Decoder PCM anchors may use default rate/edge values. User
            // speed and explicit time-shift state own the playback clock.
            isLiveEdge: timeline.isLiveEdge && event.anchor.isLiveEdge,
          );
        }
      case AudioGap():
        _silenceGate.reset();
        stabilizer.reset();
      case AudioSourceEnded():
        if (!event.unexpected) {
          unawaited(_gracefulFinishSpeech(startupGen, sender));
        } else {
          _failSpeech(startupGen, null, audio: true);
        }
      case AudioFrameEvent():
        final frame = event.frame;
        if (!timeline.isCurrentEpoch(frame.epoch)) return;
        if (frame.format != expectedFormat) {
          _failSpeech(startupGen, null, audio: true);
          return;
        }
        if (timeline.anchor == null &&
            frame.anchor != null &&
            timeline.isCurrentEpoch(frame.anchor!.epoch)) {
          timeline.establishAnchor(
            sourceTimeUs: frame.anchor!.sourceTimeUs,
            mediaTimeUs: frame.anchor!.mediaTimeUs,
            monotonicTimeUs: frame.anchor!.monotonicTimeUs,
            isLiveEdge: timeline.isLiveEdge && frame.anchor!.isLiveEdge,
          );
        }
        bool? externalVad;
        if (_vadEvaluator != null) {
          if (_prefs.mode == TranslationMode.localOffline) {
            // P1-16: Enforce shared 2-thread budget even for offline neural VAD.
            final vadPermit = offlineExecutionBudget.acquirePermit(
              'offline_vad',
              requestedThreads: 1,
            );
            if (vadPermit != null) {
              _ownedOfflinePermits.add(vadPermit);
              try {
                externalVad = _vadEvaluator(frame);
              } finally {
                _ownedOfflinePermits.remove(vadPermit);
                vadPermit.release();
              }
            }
          } else {
            externalVad = _vadEvaluator(frame);
          }
        }
        final gate = _silenceGate.evaluateAudio(
          frame,
          capabilities: caps,
          externalVadSpeech: externalVad,
        );
        switch (gate.action) {
          case AudioGateAction.forwardSpeech:
          case AudioGateAction.forwardSilenceContext:
            // P1-6: Per-frame pre-dispatch cloud audio budget reservation & immediate circuit-breaker!
            if (_activeSpeechBillingMode == TranslationMode.cloudByok &&
                frame.durationUs > 0) {
              final frameCostCents =
                  (frame.durationUs / 60000000.0) * _activeSpeechCentsPerMinute;
              final ok = budgetGuard.tryReserve(
                sessionBudgetCents: _prefs.sessionBudgetCents,
                dailyBudgetCents: _prefs.dailyBudgetCents,
                estimatedCents: frameCostCents,
              );
              if (!ok) {
                _speechStartupGen++;
                unawaited(_teardownSpeechPipeline());
                _emitSnapshot(
                  _computeSnapshot(
                    overrideState: TranslationRuntimeState.degraded,
                    overrideReason: TranslationStateReason.budgetExhausted,
                  ),
                );
                return;
              }
              _activeSpeechReservedCents += frameCostCents;
            }
            sender.enqueueFrame(frame);
          case AudioGateAction.emitEndOfSpeech:
            unawaited(sender.enqueueFinishInput());
          case AudioGateAction.dropSilence:
            break;
        }
    }
  }

  Future<void> _handleSpeechEvent(
    SpeechEvent event, {
    required TranslationEpoch epoch,
    required int sessionGen,
    required int startupGen,
    required SpeechMode speechMode,
    required SpeechCapabilities caps,
  }) async {
    // P1-1: Fence ALL speech events — including late SpeechUsage — against captured startupGen
    // so an already-torn-down session can NEVER double-settle or eat a newer session's reservation!
    if (_disposed || startupGen != _speechStartupGen) return;

    if (event is SpeechUsage) {
      // P1-1 / P1-6: Deduct ONLY the audio share covered by this usage event,
      // keeping reservations intact for any still-in-flight / queued frames!
      final billedSec = event.billedAudioSeconds > 0
          ? event.billedAudioSeconds
          : event.audioSeconds;
      final billedUs = (billedSec * 1000000).round();
      if (billedUs > 0) {
        _activeSpeechUnbilledAudioUs = (_activeSpeechUnbilledAudioUs - billedUs)
            .clamp(0, _activeSpeechUnbilledAudioUs);
      }
      final expectedReserve =
          _activeSpeechBillingMode == TranslationMode.cloudByok && billedSec > 0
          ? (billedSec / 60.0) * _activeSpeechCentsPerMinute
          : event.estimatedCostCents;
      final settledReserve = expectedReserve > _activeSpeechReservedCents
          ? _activeSpeechReservedCents
          : expectedReserve;
      _activeSpeechReservedCents = (_activeSpeechReservedCents - settledReserve)
          .clamp(0.0, double.infinity);
      budgetGuard.settleUsage(
        costCents: event.estimatedCostCents,
        isServerConfirmed: event.isServerConfirmed,
        reservedCents: settledReserve,
      );
      if (!_isBudgetGranted()) {
        _speechStartupGen++;
        await _teardownSpeechPipeline();
        await _requestReconcile();
      }
      return;
    }

    if (startupGen != _speechStartupGen ||
        !timeline.isCurrentEpoch(epoch) ||
        !_prefs.enabled ||
        _isSuspended()) {
      return;
    }

    final now = _nowMonotonic();
    final fallbackMediaUs = timeline.currentMediaUs(now);

    switch (event) {
      case SpeechUsage():
        break;
      case SpeechFailure():
        _failSpeech(startupGen, event.error);
      case SpeechEndpoint():
        break;
      case SpeechPartial():
        if (_thermalPreviewBlocked && _prefs.mode == TranslationMode.localOffline) return;
        final textGate = _silenceGate.evaluateTranscript(
          text: event.text,
          capabilities: caps,
          isFinal: false,
          noSpeechProb: event.noSpeechProb,
          avgLogProb: event.avgLogProb,
          compressionRatio: event.compressionRatio,
        );
        if (!textGate.accepted) {
          if (textGate.shouldResetContext) stabilizer.reset();
          return;
        }
        final namespaced = SpeechPartial(
          utteranceId: 's$sessionGen:${event.utteranceId}',
          revision: event.revision,
          text: event.text,
          startUs: event.startUs,
          endUs: event.endUs,
          noSpeechProb: event.noSpeechProb,
          avgLogProb: event.avgLogProb,
          compressionRatio: event.compressionRatio,
        );
        final stabilized = stabilizer.onPartial(
          epoch: epoch,
          event: namespaced,
          nowMonotonicUs: now,
          fallbackMediaStartUs: fallbackMediaUs,
          previewAllowed: !_isPreviewDisabled(),
        );
        if (stabilized == null) return;

        if (stabilized.phase == CaptionPhase.draft) {
          final seq = ++_latestDisplaySeq;
          _setOverlayCaptionIfNewer(
            LiveCaptionEntry(
              identity: stabilized.identity,
              phase: CaptionPhase.draft,
              translationStatus: CaptionTranslationStatus.empty,
              sourceText: stabilized.sourceText,
              stableSourcePrefix: '',
              unstableSourceTail: stabilized.sourceText,
              translatedText: null,
              sourceLanguage: _prefs.sourceLanguage,
              targetLanguage: _prefs.targetLanguage,
              updatedAtMonotonicUs: now,
            ),
            seq,
          );
          return;
        }

        // P1-33: In `directTranslation` mode, never trigger extra text MT billing!
        final effectiveDisplay = _snapshot.activeDisplayMode;
        if (speechMode != SpeechMode.directTranslation &&
            stabilized.shouldTriggerPreviewTranslation &&
            _compatibleTextTranslator != null &&
            _snapshot.capabilities.supportsTextTranslation &&
            effectiveDisplay != TranslationDisplayMode.sourceOnly &&
            _isBudgetGranted()) {
          await _translateUtterance(
            identity: stabilized.identity,
            phase: CaptionPhase.stabilized,
            sourceText: stabilized.sourceText,
            stablePrefix: stabilized.stablePrefix,
            unstableTail: stabilized.unstableTail,
            isPreview: true,
            isFromExistingSubtitle: false,
          );
        } else {
          final sameUtterancePreview =
              _activeCaption?.identity.utteranceId ==
                  stabilized.identity.utteranceId
              ? _activeCaption?.translatedText
              : null;
          final seq = ++_latestDisplaySeq;
          _setOverlayCaptionIfNewer(
            LiveCaptionEntry(
              identity: stabilized.identity,
              phase: CaptionPhase.stabilized,
              translationStatus: sameUtterancePreview != null
                  ? CaptionTranslationStatus.preview
                  : CaptionTranslationStatus.empty,
              sourceText: stabilized.sourceText,
              stableSourcePrefix: stabilized.stablePrefix,
              unstableSourceTail: stabilized.unstableTail,
              translatedText: sameUtterancePreview,
              sourceLanguage: _prefs.sourceLanguage,
              targetLanguage: _prefs.targetLanguage,
              updatedAtMonotonicUs: now,
            ),
            seq,
          );
        }
      case SpeechFinal():
        // P1-8: Evaluate against submitted audio window WITHOUT consuming prematurely so
        // delayed (>2.2s) multi-segment Whisper responses all match their audio window!
        final textGate = _silenceGate.evaluateTranscript(
          text: event.text,
          capabilities: caps,
          isFinal: true,
          consumeEvidence: false,
          noSpeechProb: event.noSpeechProb,
          avgLogProb: event.avgLogProb,
          compressionRatio: event.compressionRatio,
          segmentStartUs: event.startUs,
          segmentEndUs: event.endUs,
        );
        if (!textGate.accepted) {
          if (textGate.shouldResetContext) stabilizer.reset();
          return;
        }
        // P1-9: In `directTranslation`, preserve speech window evidence for the paired
        // `SpeechTranslation` event rather than consuming it on the source transcript!
        if (speechMode != SpeechMode.directTranslation) {
          _scheduleSpeechEvidenceConsume(event.endUs ?? event.startUs);
        }
        final namespaced = SpeechFinal(
          utteranceId: 's$sessionGen:${event.utteranceId}',
          text: event.text,
          startUs: event.startUs,
          endUs: event.endUs,
          isNativeFinal: event.isNativeFinal,
          noSpeechProb: event.noSpeechProb,
          avgLogProb: event.avgLogProb,
          compressionRatio: event.compressionRatio,
          detectedLanguage: event.detectedLanguage,
        );
        final finalized = stabilizer.onFinal(
          epoch: epoch,
          event: namespaced,
          fallbackMediaStartUs: fallbackMediaUs,
          anchored: timeline.anchor != null,
        );
        if (finalized == null) return;

        // P1-9 / P1-33: In `directTranslation` mode, correlate strictly by explicit utteranceId
        // (NO cross-utterance latest-string fallback!) and never dispatch duplicate TextTranslator billing.
        if (speechMode == SpeechMode.directTranslation) {
          _pendingDirectSpeechSource[finalized.identity.utteranceId] =
              finalized.sourceText;
          if (_pendingDirectSpeechSource.length > 32) {
            _pendingDirectSpeechSource.remove(
              _pendingDirectSpeechSource.keys.first,
            );
          }
          return;
        }

        final effectiveDisplay = _snapshot.activeDisplayMode;
        if (_compatibleTextTranslator != null &&
            _snapshot.capabilities.supportsTextTranslation &&
            effectiveDisplay != TranslationDisplayMode.sourceOnly &&
            _isBudgetGranted()) {
          await _translateUtterance(
            identity: finalized.identity,
            phase: CaptionPhase.committed,
            sourceText: finalized.sourceText,
            stablePrefix: finalized.stablePrefix,
            unstableTail: '',
            detectedLanguage: event.detectedLanguage,
            isPreview: false,
            isFromExistingSubtitle: false,
          );
        } else {
          final existingTarget =
              _activeCaption?.identity.utteranceId ==
                  finalized.identity.utteranceId
              ? _activeCaption?.translatedText
              : null;
          final committed = LiveCaptionEntry(
            identity: finalized.identity,
            phase: CaptionPhase.committed,
            translationStatus: existingTarget != null
                ? CaptionTranslationStatus.ready
                : CaptionTranslationStatus.empty,
            sourceText: finalized.sourceText,
            stableSourcePrefix: finalized.sourceText,
            translatedText: existingTarget,
            sourceLanguage: event.detectedLanguage.isNotEmpty
                ? event.detectedLanguage
                : _prefs.sourceLanguage,
            targetLanguage: _prefs.targetLanguage,
            updatedAtMonotonicUs: now,
          );
          final seq = ++_latestDisplaySeq;
          _setOverlayCaptionIfNewer(committed, seq);
          transcriptStore.upsertCommitted(_roomKey, committed);
        }
        if (_gracefulIdleCompleter != null &&
            !_gracefulIdleCompleter!.isCompleted) {
          _gracefulIdleCompleter!.complete();
        }
      case SpeechTranslation():
        final namespacedId = 's$sessionGen:${event.utteranceId}';
        // P1-8: Enforce monotonic revision for BOTH non-final and final events,
        // reject non-final downgrades of committed utterances, track evicted-ID watermark,
        // and NEVER let an older utterance overwrite a newer utterance on screen!
        final tracked = _directTranslationState[namespacedId];
        if (tracked != null) {
          if (event.revision <= tracked.lastRev) return;
          if (tracked.committed && !event.isFinal) return;
        }
        final evictedMatch = tracked == null
            ? transcriptStore.entryFor(_roomKey, namespacedId)
            : null;
        if (evictedMatch != null &&
            (!event.isFinal ||
                event.revision <= evictedMatch.identity.translationRevision)) {
          return;
        }
        final alreadyInTranscript = evictedMatch != null;
        final wasEvicted = _evictedDirectTranslationIds.contains(namespacedId);
        // P1-8: Reject any non-final event for an already-evicted utterance ID (even rev == 1, startUs == null),
        // and reject untracked late revisions (revision > 1) after eviction so old utterances never resurrect!
        if (wasEvicted && !event.isFinal) {
          return;
        }
        if (tracked == null &&
            !alreadyInTranscript &&
            !wasEvicted &&
            _evictedDirectTranslationMaxSeq > 0 &&
            event.revision > 1) {
          return;
        }

        final isAcceptedCorrection =
            event.isFinal &&
            ((tracked != null && tracked.committed) ||
                alreadyInTranscript ||
                wasEvicted);
        if (!isAcceptedCorrection) {
          final textGate = _silenceGate.evaluateTranscript(
            text: event.sourceText ?? event.targetText,
            capabilities: caps,
            isFinal: event.isFinal,
            consumeEvidence: false,
            noSpeechProb: event.noSpeechProb,
            segmentStartUs: event.startUs,
            segmentEndUs: event.endUs,
          );
          if (!textGate.accepted) return;
          if (event.isFinal) {
            _scheduleSpeechEvidenceConsume(event.endUs ?? event.startUs);
          }
        }

        final utteranceSeq =
            tracked?.displaySeq ??
            (wasEvicted || alreadyInTranscript
                ? _evictedDirectTranslationMaxSeq
                : ++_latestDisplaySeq);
        if (!wasEvicted) {
          _directTranslationState.remove(namespacedId);
          _directTranslationState[namespacedId] = (
            lastRev: event.revision,
            committed: (tracked?.committed ?? false) || event.isFinal,
            displaySeq: utteranceSeq,
          );
          while (_directTranslationState.length > 4096) {
            final oldestKey = _directTranslationState.keys.first;
            final evicted = _directTranslationState.remove(oldestKey);
            _evictedDirectTranslationIds.add(oldestKey);
            if (evicted != null &&
                evicted.displaySeq > _evictedDirectTranslationMaxSeq) {
              _evictedDirectTranslationMaxSeq = evicted.displaySeq;
            }
          }
        }

        // P1-9: Strict explicit utteranceId correlation only (zero cross-utterance fallback!).
        final correlatedSource = event.isFinal
            ? _pendingDirectSpeechSource.remove(namespacedId)
            : _pendingDirectSpeechSource[namespacedId];
        final priorSource = _activeCaption?.identity.utteranceId == namespacedId
            ? _activeCaption?.sourceText
            : null;
        final resolvedSource =
            (event.sourceText != null && event.sourceText!.isNotEmpty)
            ? event.sourceText!
            : (correlatedSource ?? priorSource ?? '');
        final identity = CaptionIdentity(
          epoch: epoch,
          utteranceId: namespacedId,
          sourceRevision: event.revision,
          translationRevision: event.revision,
          mediaStartUs: event.startUs ?? fallbackMediaUs,
          hasMediaTiming: timeline.anchor != null &&
              event.startUs != null && event.endUs != null,
          mediaEndUs: event.endUs,
        );
        final entry = LiveCaptionEntry(
          identity: identity,
          phase: event.isFinal
              ? CaptionPhase.committed
              : CaptionPhase.stabilized,
          translationStatus: event.isFinal
              ? CaptionTranslationStatus.ready
              : CaptionTranslationStatus.preview,
          sourceText: resolvedSource,
          stableSourcePrefix: resolvedSource,
          translatedText: event.targetText,
          sourceLanguage: _prefs.sourceLanguage,
          targetLanguage: _prefs.targetLanguage,
          updatedAtMonotonicUs: now,
        );

        final isActiveOnScreen =
            _activeCaption?.identity.utteranceId == namespacedId;
        final olderThanActiveMediaTime =
            !isActiveOnScreen &&
            _activeCaption != null &&
            event.startUs != null &&
            event.startUs!.us < _activeCaption!.identity.mediaStartUs.us;
        if (isAcceptedCorrection || alreadyInTranscript || wasEvicted) {
          // Late correction or evicted old ID: update on-screen overlay ONLY if still active!
          if (isActiveOnScreen) {
            _setActiveCaption(entry);
          }
        } else if (isActiveOnScreen ||
            (!olderThanActiveMediaTime &&
                utteranceSeq >= _activeOverlayDisplaySeq &&
                utteranceSeq > _evictedDirectTranslationMaxSeq)) {
          _setOverlayCaptionIfNewer(entry, utteranceSeq);
        }
        if (event.isFinal) {
          transcriptStore.upsertCommitted(_roomKey, entry);
          if (_gracefulIdleCompleter != null &&
              !_gracefulIdleCompleter!.isCompleted) {
            _gracefulIdleCompleter!.complete();
          }
        }
    }
  }

  Future<void> _translateUtterance({
    String detectedLanguage = '',
    required CaptionIdentity identity,
    required CaptionPhase phase,
    required String sourceText,
    required String stablePrefix,
    required String unstableTail,
    required bool isPreview,
    required bool isFromExistingSubtitle,
    bool explicitRetry = false,
    int? queuedDisplaySeq,
  }) async {
    final translator = _compatibleTextTranslator;
    if (translator == null ||
        (_prefs.mode == TranslationMode.localOffline && _localMtDisabledByGuardrail) ||
        (isPreview && _isPreviewDisabled())) return;
    final epoch = identity.epoch;
    final dispatchGen = _dispatchGeneration;
    final textEpoch = _textProviderEpoch;
    final subSourceEpoch = _subtitleSourceEpoch;
    // Dequeuing an offline job must not make it newer than a reconnect.
    final displaySeq = queuedDisplaySeq ?? ++_latestDisplaySeq;
    final now = _nowMonotonic();

    final textToSend = isPreview ? stablePrefix : sourceText;
    final local = translator.mode == TranslationMode.localOffline;
    final source = translator is OfflineLanguageAccess
        ? OfflineLanguageMatrix.sourceFor(_prefs.sourceLanguage, textToSend,
            detected: detectedLanguage)
        : local && _prefs.sourceLanguage == 'auto' && detectedLanguage.isNotEmpty
            ? detectedLanguage : _prefs.sourceLanguage;

    // P1-10 / P1-14: Typed nullable budget reservation using provider pricing when available!
    final reservedCents = _tryReserveTextCost(
      textToSend.runes.length,
      itemCount: 1,
      translator: translator,
    );
    if (reservedCents == null) {
      if (phase == CaptionPhase.committed) {
        final fallback = LiveCaptionEntry(
          identity: identity,
          phase: CaptionPhase.committed,
          translationStatus: CaptionTranslationStatus.empty,
          sourceText: sourceText,
          stableSourcePrefix: sourceText,
          translatedText: null,
          sourceLanguage: source,
          targetLanguage: _prefs.targetLanguage,
          updatedAtMonotonicUs: now,
          isFromExistingSubtitle: isFromExistingSubtitle,
        );
        _setOverlayCaptionIfNewer(fallback, displaySeq);
        transcriptStore.upsertCommitted(_roomKey, fallback);
      }
      _emitSnapshot(
        _computeSnapshot(
          overrideState: TranslationRuntimeState.degraded,
          overrideReason: TranslationStateReason.budgetExhausted,
        ),
      );
      return;
    }

    // P1-7 / P1-16: Acquire owned offline thread token for MT.
    // On thread contention, NEVER silently drop a committed caption: publish its source text
    // to overlay & transcript immediately and queue bounded MT work to run once a permit frees!
    OfflineThreadPermit? offlineMtToken;
    var offlineThreads = OfflineGuardrailSpec.maxSharedThreads;
    if (_prefs.mode == TranslationMode.localOffline) {
      offlineMtToken = offlineExecutionBudget.acquirePermit(
        '$_playerId:offline_mt',
        requestedThreads: 1,
      );
      if (offlineMtToken == null) {
        budgetGuard.settleUsage(
          costCents: 0.0,
          isServerConfirmed: false,
          reservedCents: reservedCents,
        );
        if (phase == CaptionPhase.committed) {
          final fallback = LiveCaptionEntry(
            identity: identity,
            phase: CaptionPhase.committed,
            translationStatus: CaptionTranslationStatus.empty,
            sourceText: sourceText,
            stableSourcePrefix: sourceText,
            translatedText: null,
            sourceLanguage: source,
            targetLanguage: _prefs.targetLanguage,
            updatedAtMonotonicUs: now,
            isFromExistingSubtitle: isFromExistingSubtitle,
          );
          _setOverlayCaptionIfNewer(fallback, displaySeq);
          transcriptStore.upsertCommitted(_roomKey, fallback);
          if (_pendingOfflineMtQueue.length >= _maxPendingOfflineMtJobs) {
            _pendingOfflineMtQueue.removeFirst();
          }
          _pendingOfflineMtQueue.add(
            _PendingOfflineMtJob(
              detectedLanguage: source,
              identity: identity,
              sourceText: sourceText,
              stablePrefix: stablePrefix,
              isFromExistingSubtitle: isFromExistingSubtitle,
              dispatchGen: dispatchGen,
              textEpoch: textEpoch,
              displaySeq: displaySeq,
            ),
          );
        }
        return;
      }
      offlineThreads = offlineMtToken.threads;
      _ownedOfflinePermits.add(offlineMtToken);
    }

    if (phase == CaptionPhase.committed) {
      final sameUtterancePreview =
          _activeCaption?.identity.utteranceId == identity.utteranceId
          ? _activeCaption?.translatedText
          : null;
      _setOverlayCaptionIfNewer(
        LiveCaptionEntry(
          identity: identity,
          phase: CaptionPhase.committed,
          translationStatus: CaptionTranslationStatus.pending,
          sourceText: sourceText,
          stableSourcePrefix: sourceText,
          translatedText: sameUtterancePreview,
          sourceLanguage: source,
          targetLanguage: _prefs.targetLanguage,
          updatedAtMonotonicUs: now,
          isFromExistingSubtitle: isFromExistingSubtitle,
        ),
        displaySeq,
      );
    }

    final cancelToken = TranslationCancelToken();
    final req = TranslationRequest(
      requestId: 'cap_${++_requestSeq}',
      epoch: epoch,
      items: [TranslationItem(id: identity.utteranceId, text: textToSend)],
      sourceLanguage: source,
      targetLanguage: _prefs.targetLanguage,
      context: TranslationContext(
        roomId: _roomKey,
        roomTitle: _prefs.includeRoomMetadata ? _roomTitle : '',
        category: _prefs.includeRoomMetadata ? _category : '',
        streamerName: _prefs.includeRoomMetadata ? _streamerName : '',
        recentSentences: List.unmodifiable(_contextWindow),
        glossary: _resolveCurrentGlossary(source),
        glossaryRevision: _prefs.glossaryRevision,
      ),
      isPreview: isPreview,
      maxThreads: offlineThreads,
      cancelToken: cancelToken,
    );

    String? translated;
    TranslationError? failure;
    var failed = false;
    var usageSettled = false;

    // P0-3 / P0-7: Track subscription, completer & cancelToken so OFF aborts active HTTP transport synchronously!
    final completer = Completer<void>();
    late final _InFlightCaptionTranslation handle;
    late final StreamSubscription<TranslationEvent> sub;

    // A provider may throw before returning a stream. Subscribe first so
    // the normal completion path also releases the permit in that case.
    Stream<TranslationEvent> events() async* {
      if (!cancelToken.isCancelled) yield* translator.translate(req);
    }
    sub = events().listen(
          (ev) {
            if (ev is TranslationUsage) {
              if (usageSettled) return;
              usageSettled = true;
              budgetGuard.settleUsage(
                costCents: ev.estimatedCostCents,
                isServerConfirmed: ev.isServerConfirmed,
                reservedCents: reservedCents,
              );
              return;
            }
            if (_disposed ||
                dispatchGen != _dispatchGeneration ||
                textEpoch != _textProviderEpoch ||
                (isFromExistingSubtitle &&
                    subSourceEpoch != _subtitleSourceEpoch) ||
                !timeline.isCurrentEpoch(epoch) ||
                !_prefs.enabled ||
                _isSuspended()) {
              _inFlightCaptionTranslations.remove(handle);
              handle.cancelSynchronously();
              return;
            }
            switch (ev) {
              case TranslationResult():
                if (ev.requestId == req.requestId && ev.itemId == identity.utteranceId) {
                  translated = ev.translatedText.trim();
                }
              case TranslationFailure():
                if (ev.requestId == req.requestId) {
                  failure = ev.error;
                  failed = true;
                }
              case TranslationPartial():
              case TranslationUsage():
                break;
            }
          },
          onError: (Object error) {
            if (error is TranslationError) failure = error;
            failed = true;
            _inFlightCaptionTranslations.remove(handle);
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            _inFlightCaptionTranslations.remove(handle);
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );

    handle = _InFlightCaptionTranslation(
      subscription: sub,
      completer: completer,
      cancelToken: cancelToken,
      isPreview: isPreview,
      isFromExistingSubtitle: isFromExistingSubtitle,
    );
    _inFlightCaptionTranslations.add(handle);

    try {
      await completer.future;
    } finally {
      _inFlightCaptionTranslations.remove(handle);
      if (offlineMtToken != null) {
        _ownedOfflinePermits.remove(offlineMtToken);
        offlineMtToken.release();
        _drainNextPendingOfflineMt();
      }
      if (!usageSettled) {
        budgetGuard.settleUsage(
          costCents: failed ? 0.0 : reservedCents,
          isServerConfirmed: false,
          reservedCents: reservedCents,
        );
      }
    }

    if (_disposed || cancelToken.isCancelled ||
        dispatchGen != _dispatchGeneration ||
        textEpoch != _textProviderEpoch ||
        (isFromExistingSubtitle && subSourceEpoch != _subtitleSourceEpoch) ||
        !timeline.isCurrentEpoch(epoch) ||
        !_prefs.enabled ||
        _isSuspended()) {
      return;
    }

    final current = _activeCaption;
    if (current != null &&
        current.identity.utteranceId == identity.utteranceId &&
        current.identity.translationRevision > identity.translationRevision) {
      return;
    }

    // A slow preview or an older sentence must not clear or reinstate a
    // newer final sentence's failure. Still preserve its transcript entry.
    if (_textOutcomeEpoch != epoch) _resetTextFailures();
    final currentOutcome = !isPreview &&
        displaySeq > _lastTextOutcome &&
        !_isRetiredSpeech(isFromExistingSubtitle, displaySeq);
    if (currentOutcome) _lastTextOutcome = displaySeq;
    if (failed || translated == null || translated!.isEmpty) {
      if (currentOutcome) _consecutiveTranslationFailures++;
      if (phase == CaptionPhase.committed) {
        final fallback = LiveCaptionEntry(
          identity: identity,
          phase: CaptionPhase.committed,
          translationStatus: CaptionTranslationStatus.failed,
          sourceText: sourceText,
          stableSourcePrefix: sourceText,
          translatedText: null,
          sourceLanguage: source,
          targetLanguage: _prefs.targetLanguage,
          updatedAtMonotonicUs: _nowMonotonic(),
          isFromExistingSubtitle: isFromExistingSubtitle,
        );
        _setOverlayCaptionIfNewer(fallback, displaySeq);
        transcriptStore.upsertCommitted(_roomKey, fallback);
      }
      if (currentOutcome) {
        final reason = _failureReason(failure);
        if (explicitRetry || _consecutiveTranslationFailures >= 3 ||
            reason != TranslationStateReason.networkError) {
          _textFailure = (
            epoch: epoch,
            reason: reason,
            kind: failure?.kind,
          );
          _emitSnapshot(_computeSnapshot());
        }
      }
      return;
    }

    if (currentOutcome) {
      _consecutiveTranslationFailures = 0;
      if (_textFailure != null) {
        _textFailure = null;
        _emitSnapshot(_computeSnapshot());
      }
    }
    final resolvedTranslation = translated!;
    final entry = LiveCaptionEntry(
      identity: identity,
      phase: phase,
      translationStatus: phase == CaptionPhase.committed
          ? CaptionTranslationStatus.ready
          : CaptionTranslationStatus.preview,
      sourceText: sourceText,
      stableSourcePrefix: stablePrefix,
      unstableSourceTail: unstableTail,
      translatedText: resolvedTranslation,
      sourceLanguage: source,
      targetLanguage: _prefs.targetLanguage,
      updatedAtMonotonicUs: _nowMonotonic(),
      isFromExistingSubtitle: isFromExistingSubtitle,
    );

    _setOverlayCaptionIfNewer(entry, displaySeq);

    if (phase == CaptionPhase.committed) {
      transcriptStore.upsertCommitted(_roomKey, entry);
      if (_prefs.contextWindowSize > 0) {
        _contextWindow.add(
          CommittedSentence(
            utteranceId: identity.utteranceId,
            sourceText: sourceText,
            translatedText: resolvedTranslation,
            mediaStartUs: identity.mediaStartUs,
          ),
        );
        _contextWindow.sort(
          (a, b) => a.mediaStartUs.us.compareTo(b.mediaStartUs.us),
        );
        while (_contextWindow.length > _prefs.contextWindowSize) {
          _contextWindow.removeAt(0);
        }
      }
    }

    if (!_isBudgetGranted()) {
      await _requestReconcile();
    }
  }

  /// P1-10 / P1-14: Returns reserved cost (`>= 0.0`) or `null` if budget denied.
  /// Queries [CostEstimatingTextTranslator] when implemented so DeepL Pro pricing is accurate!
  double? _tryReserveTextCost(
    int charCount, {
    int itemCount = 1,
    TextTranslator? translator,
  }) {
    if (_prefs.mode != TranslationMode.cloudByok) return 0.0;
    final est = translator is CostEstimatingTextTranslator
        ? translator.estimateRequestCostCents(
            inputChars: charCount,
            itemCount: itemCount,
          )
        : (charCount.clamp(1, 4000) / 100.0) * 0.005;
    final ok = budgetGuard.tryReserve(
      sessionBudgetCents: _prefs.sessionBudgetCents,
      dailyBudgetCents: _prefs.dailyBudgetCents,
      estimatedCents: est,
    );
    return ok ? est : null;
  }

  void _scheduleSpeechEvidenceConsume(MediaTimeUs? endUs) {
    if (endUs != null) {
      if (_pendingConsumeEndUs == null || endUs.us > _pendingConsumeEndUs!.us) {
        _pendingConsumeEndUs = endUs;
      }
    }
    if (_evidenceConsumeScheduled) return;
    _evidenceConsumeScheduled = true;
    scheduleMicrotask(() {
      _evidenceConsumeScheduled = false;
      final cutoff = _pendingConsumeEndUs;
      _pendingConsumeEndUs = null;
      if (!_disposed) {
        _silenceGate.consumeSpeechEvidence(upToEndUs: cutoff);
      }
    });
  }

  void _drainNextPendingOfflineMt() {
    // P1-8: Recheck offline MT guardrails, mode & capabilities before starting queued MT!
    if (_disposed ||
        !_prefs.enabled ||
        _isSuspended() ||
        _prefs.mode != TranslationMode.localOffline ||
        _localMtDisabledByGuardrail ||
        _compatibleTextTranslator == null ||
        !_snapshot.capabilities.supportsTextTranslation ||
        _snapshot.activeDisplayMode == TranslationDisplayMode.sourceOnly) {
      _pendingOfflineMtQueue.clear();
      return;
    }
    while (_pendingOfflineMtQueue.isNotEmpty) {
      final job = _pendingOfflineMtQueue.removeFirst();
      if (job.dispatchGen != _dispatchGeneration ||
          job.textEpoch != _textProviderEpoch ||
          !timeline.isCurrentEpoch(job.identity.epoch)) {
        continue;
      }
      unawaited(
        _translateUtterance(
          identity: job.identity,
          detectedLanguage: job.detectedLanguage,
          phase: CaptionPhase.committed,
          sourceText: job.sourceText,
          stablePrefix: job.stablePrefix,
          unstableTail: '',
          isPreview: false,
          isFromExistingSubtitle: job.isFromExistingSubtitle,
          queuedDisplaySeq: job.displaySeq,
        ),
      );
      break;
    }
  }

  void _cancelInFlightSubtitleCaptionTranslations() {
    _pendingOfflineMtQueue.removeWhere((j) => j.isFromExistingSubtitle);
    final subtitleJobs = _inFlightCaptionTranslations
        .where((h) => h.isFromExistingSubtitle)
        .toList(growable: false);
    for (final h in subtitleJobs) {
      _inFlightCaptionTranslations.remove(h);
      h.cancelSynchronously();
    }
  }

  void _cancelInFlightCaptionTranslations() {
    _pendingOfflineMtQueue.clear();
    final active = _inFlightCaptionTranslations.toList(growable: false);
    _inFlightCaptionTranslations.clear();
    for (final h in active) {
      h.cancelSynchronously();
    }
  }

  bool _isRetiredSpeech(bool fromSubtitle, int displaySeq) =>
      !fromSubtitle && displaySeq <= _retiredSpeechThrough;

  void _setOverlayCaptionIfNewer(LiveCaptionEntry entry, int displaySeq) {
    if (_isRetiredSpeech(entry.isFromExistingSubtitle, displaySeq)) return;
    final current = _activeCaption;
    if (current != null &&
        current.identity.utteranceId != entry.identity.utteranceId &&
        displaySeq < _activeOverlayDisplaySeq) {
      return;
    }
    _activeOverlayDisplaySeq = displaySeq;
    _setActiveCaption(entry);
  }

  void _propagateSubtitleEpoch() {
    _subtitleSource?.updateSubtitleEpoch(timeline.epoch);
  }

  bool _isSuspended() =>
      _backgrounded ||
      _screenLocked ||
      _playbackPaused ||
      _standaloneOrCastWithoutSyncAudio;

  bool _isPreviewDisabled() =>
      _prefs.mode == TranslationMode.localOffline &&
      _previewDisabledByGuardrail;

  /// P1-06: Exact match on roomId & inputGeneration (no `== 1` wildcard!).
  bool _leaseMatchesCurrentRoom(TranslationLease lease) {
    if (_roomKey.isEmpty) return true;
    return lease.roomId == _roomKey &&
        (_roomInputGeneration == 0 ||
            lease.inputGeneration == _roomInputGeneration);
  }

  Map<String, String> _resolveCurrentGlossary([String? language]) => GlossaryResolver.resolve(
    entries: _prefs.glossary,
    sourceLanguage: language ?? _prefs.sourceLanguage,
    targetLanguage: _prefs.targetLanguage,
    roomKey: _roomKey,
    streamerKey: _streamerName,
  );

  bool _isBudgetGranted() {
    if (_prefs.mode == TranslationMode.localOffline ||
        _prefs.mode == TranslationMode.companion) {
      return true;
    }
    return budgetGuard.isWithinBudget(
      sessionBudgetCents: _prefs.sessionBudgetCents,
      dailyBudgetCents: _prefs.dailyBudgetCents,
    );
  }

  TranslationRuntimeSnapshot _computeSnapshot({
    TranslationRuntimeState? overrideState,
    TranslationStateReason? overrideReason,
    String? overrideMessage,
  }) {
    final caps = computeCapabilities();
    final budgetGranted = _isBudgetGranted();
    final resourceGranted = !resourceArbiter.hasActiveRecording;
    final leaseGranted =
        !_multiViewMode ||
        (_leaseResolver.activeLease != null &&
            _leaseMatchesCurrentRoom(_leaseResolver.activeLease!));

    final existingSubtitleSatisfies =
        _prefs.inputSource == TranslationInputSource.autoPreferExisting &&
        _prefs.preferExistingSubtitles &&
        _hasUsableTextSubtitleTrack;

    final awaitingSubtitles = _discoveringSubtitles &&
        (_prefs.inputSource == TranslationInputSource.existingSubtitleOnly ||
            (_prefs.inputSource == TranslationInputSource.autoPreferExisting &&
             _prefs.preferExistingSubtitles));
    final speechWanted =
        !awaitingSubtitles &&
        _prefs.inputSource != TranslationInputSource.existingSubtitleOnly &&
        !existingSubtitleSatisfies;
    final rateOk = timeline.playbackRate <= caps.maxInputRealtimeFactor;

    final suspended = _isSuspended();

    final auth = TranslationAuthorization.evaluate(
      sessionEnabled: _prefs.enabled && !suspended,
      captionEnabled: _prefs.enabled,
      scPreference: _prefs.translateSuperChat,
      chatPreference: _prefs.translateVisibleChat,
      speechRequired: speechWanted && rateOk &&
          (timeline.isLiveEdge || _isAudioSourceEligibleOffLiveEdge()),
      capabilities: caps,
      leaseGranted: leaseGranted,
      resourceGranted: resourceGranted,
      budgetGranted: budgetGranted,
    );

    TranslationRuntimeState state;
    TranslationStateReason reason;

    if (!_prefs.enabled) {
      state = TranslationRuntimeState.off;
      reason = TranslationStateReason.userDisabled;
    } else if (_backgrounded) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.backgrounded;
    } else if (_screenLocked) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.screenLocked;
    } else if (_playbackPaused) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.userPaused;
    } else if (_standaloneOrCastWithoutSyncAudio) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.standaloneOrCastNoAudio;
    } else if (awaitingSubtitles) {
      state = TranslationRuntimeState.preparing;
      reason = TranslationStateReason.none;
    } else if (!budgetGranted) {
      state = TranslationRuntimeState.degraded;
      reason = TranslationStateReason.budgetExhausted;
    } else if (!resourceGranted && speechWanted) {
      state = TranslationRuntimeState.degraded;
      reason = TranslationStateReason.recordPreempted;
    } else if (!rateOk && speechWanted) {
      state = TranslationRuntimeState.degraded;
      reason = TranslationStateReason.speedExceeded;
    } else if (_prefs.mode == TranslationMode.localOffline &&
        (_previewDisabledByGuardrail ||
            _localMtDisabledByGuardrail ||
            _localAsrDisabledByGuardrail)) {
      state = TranslationRuntimeState.degraded;
      reason = !_thermalPreviewBlocked &&
              _estimatedAiMemoryBytes > OfflineGuardrailSpec.targetAiMemoryBytes
          ? TranslationStateReason.memoryLimit
          : TranslationStateReason.thermalOrRtf;
    } else if (speechWanted && leaseGranted && _speechFailure?.epoch == timeline.epoch) {
      state = TranslationRuntimeState.failed;
      reason = _speechFailure!.reason;
    } else if (leaseGranted && _textFailure?.epoch == timeline.epoch) {
      state = _prefs.mode == TranslationMode.localOffline
          ? TranslationRuntimeState.degraded : TranslationRuntimeState.failed;
      reason = _textFailure!.reason;
    } else if (!caps.supportsSpeech && speechWanted && leaseGranted &&
        (_prefs.inputSource == TranslationInputSource.speechOnly ||
            (_roomKey.isNotEmpty && timeline.isLiveEdge && _audioSource != null))) {
      state = TranslationRuntimeState.unavailable;
      reason = _compatibleSpeechProvider == null
          ? (_prefs.mode == TranslationMode.localOffline
              ? TranslationStateReason.modelLoadFailed
              : TranslationStateReason.providerUnconfigured)
          : TranslationStateReason.noAudioSource;
    } else {
      state = TranslationRuntimeState.active;
      reason = TranslationStateReason.none;
    }

    return TranslationRuntimeSnapshot(
      state: overrideState ?? state,
      reason: overrideReason ?? reason,
      epoch: timeline.epoch,
      activeMode: _prefs.mode,
      activeInputSource: _prefs.inputSource,
      activeDisplayMode: caps.resolveDisplayMode(_prefs.displayMode),
      capabilities: caps,
      authorization: auth,
      activeLease: _leaseResolver.activeLease,
      renderOwner: renderArbiter.ownerFor(_playerId),
      previewDisabledByGuardrail: _isPreviewDisabled(),
      localMtDisabledByGuardrail:
          _prefs.mode == TranslationMode.localOffline &&
          _localMtDisabledByGuardrail,
      localAsrDisabledByGuardrail:
          _prefs.mode == TranslationMode.localOffline &&
          _localAsrDisabledByGuardrail,
      sessionCostCents: budgetGuard.sessionCostCents,
      dailyCostCents: budgetGuard.visibleDailyCostCents,
      budgetStorageError: budgetGuard.storageError,
      serverUsageAvailable: budgetGuard.serverUsageAvailable,
      currentRtf: _currentRtf,
      estimatedAiMemoryBytes: _estimatedAiMemoryBytes,
      thermalSeverity: _thermalSeverity,
      message: overrideMessage ?? caps.unavailableReason,
    );
  }

  void _emitSnapshot(TranslationRuntimeSnapshot next) {
    _snapshot = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void _setActiveCaption(LiveCaptionEntry? entry) {
    _activeCaption = entry;
    if (!_captionController.isClosed) {
      _captionController.add(entry);
    }
  }

  /// P0-1 / P0-2 / P0-3 / P1-6 / P1-13: Synchronously bumps `_speechStartupGen`, cancels BOTH
  /// pending WS/HTTP open AND active Whisper/streaming session cancel tokens BEFORE awaiting
  /// any subscription cancellation, settles any unbilled cloud audio against reserved budget,
  /// captures & detaches all fields, and releases permit + owned offline token in `finally`!
  Future<void> _teardownSpeechPipeline() async {
    _speechStartupGen++;
    final pendingOpenToken = _pendingSpeechOpenCancelToken;
    _pendingSpeechOpenCancelToken = null;
    pendingOpenToken?.cancel();

    final activeCancelToken = _activeSpeechCancelToken;
    _activeSpeechCancelToken = null;
    // P0-1: Synchronously abort in-flight Whisper HTTP upload BEFORE awaiting audioSub/speechSub cancel!
    activeCancelToken?.cancel();

    final audioSub = _audioSub;
    final speechSub = _speechSub;
    final session = _speechSession;
    final sender = _audioSender;
    final permit = _speechPermit;
    final asrToken = _offlineAsrPermit;
    final unbilledAudioUs = _activeSpeechUnbilledAudioUs;
    final billingMode = _activeSpeechBillingMode;
    final centsPerMinute = _activeSpeechCentsPerMinute;
    final reservedCents = _activeSpeechReservedCents;

    _audioSub = null;
    _speechSub = null;
    _speechSession = null;
    _audioSender = null;
    _speechPermit = null;
    _offlineAsrPermit = null;
    _negotiatedAudioFormat = null;
    _activeSpeechMode = null;
    _activeSpeechBillingMode = null;
    _activeSpeechCentsPerMinute = 0.6;
    _activeSpeechReservedCents = 0.0;
    _activeSpeechUnbilledAudioUs = 0;
    _offlineAsrWaitingForBudget = false;
    _pendingDirectSpeechSource.clear();
    _directTranslationState.clear();
    _evictedDirectTranslationIds.clear();
    _evictedDirectTranslationMaxSeq = 0;

    if (_gracefulIdleCompleter != null &&
        !_gracefulIdleCompleter!.isCompleted) {
      _gracefulIdleCompleter!.complete();
    }
    _gracefulIdleCompleter = null;
    _gracefulFinishingStartupGen = null;

    // P1-6 / P1-13: Settle unbilled cloud audio against THIS session's captured billing mode,
    // rate, and per-frame reserved cents!
    if (billingMode == TranslationMode.cloudByok &&
        (unbilledAudioUs > 0 || reservedCents > 0)) {
      final audioSeconds = unbilledAudioUs / 1000000.0;
      budgetGuard.settleUsage(
        costCents: (audioSeconds / 60.0) * centsPerMinute,
        isServerConfirmed: false,
        reservedCents: reservedCents,
      );
    }

    // P1-3: Release BOTH resource permit AND offline ASR thread permit SYNCHRONOUSLY before
    // awaiting async cancel calls so immediate MultiView switches & offline waiters never starve!
    resourceArbiter.release(permit);
    if (asrToken != null) {
      _ownedOfflinePermits.remove(asrToken);
      asrToken.release();
    }
    sender?.close();

    try {
      await audioSub?.cancel();
    } catch (_) {}
    try {
      await speechSub?.cancel();
    } catch (_) {}
    try {
      await session?.cancel();
    } catch (_) {}
  }

  Future<void> _teardownSubtitlePipeline({
    required bool releaseRenderOwnership,
  }) async {
    final hadPipeline =
        _subtitleSub != null ||
        _subtitleTrackSub != null ||
        _selectedSubtitleTrackId != null;
    if (!hadPipeline && !releaseRenderOwnership) return;
    _subtitleStartupGen++;
    // P1-4: Advance subtitle source epoch & cancel all in-flight existing-subtitle MT synchronously!
    _subtitleSourceEpoch++;
    _cancelInFlightSubtitleCaptionTranslations();
    final sub = _subtitleSub;
    final trackSub = _subtitleTrackSub;
    final source = _subtitleSource;
    final playerId = _playerId;
    final capturedAcquireGen =
        _subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0;

    _subtitleSub = null;
    _subtitleTrackSub = null;
    // P1-08: Reset tracked subtitle state on teardown!
    _hasUsableTextSubtitleTrack = false;
    _discoveringSubtitles = false;
    _selectedSubtitleTrackId = null;

    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await trackSub?.cancel();
    } catch (_) {}
    // P1-2: Skip release ONLY if a NEW subtitle render ownership acquisition started for THIS playerId!
    // Another player acquiring ownership or repeated OFF calls NEVER strand this playerId's release!
    if (releaseRenderOwnership &&
        await _releaseSubtitleOwner(playerId, source, capturedAcquireGen) &&
        !_disposed) {
      _emitSnapshot(_computeSnapshot());
    }
  }

  Future<void> _teardownActivePipelines({
    required bool releaseRenderOwnership,
  }) async {
    // P1-4: Synchronously initiate BOTH teardowns before the first await so neither
    // subtitle cues nor speech events can slip through while the other cancels!
    final speechDone = _teardownSpeechPipeline();
    final subtitleDone = _teardownSubtitlePipeline(
      releaseRenderOwnership: releaseRenderOwnership,
    );
    await Future.wait([speechDone, subtitleDone]);
  }

  Future<void> dispose() async {
    _disposed = true;
    _dispatchGeneration++;
    _speechStartupGen++;
    _subtitleStartupGen++;
    resourceArbiter.removeAvailabilityListener(_onArbiterAvailable);
    offlineExecutionBudget.removeAvailabilityListener(
      _onOfflineBudgetAvailable,
    );
    _deferredGrant = null;
    _leaseResolver.dispose();
    _cancelInFlightCaptionTranslations();
    _messageBatcher.dispose();
    await _teardownActivePipelines(releaseRenderOwnership: true);
    // P1-16: Release ONLY permits owned by THIS controller, never wiping global shared budget!
    for (final p in _ownedOfflinePermits.toList(growable: false)) {
      p.release();
    }
    _ownedOfflinePermits.clear();
    await _stateController.close();
    await _captionController.close();
    transcriptStore.clearAll();
    await messageStore.dispose();
  }
}
