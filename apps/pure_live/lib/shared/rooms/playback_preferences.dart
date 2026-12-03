import 'dart:async';
import 'dart:developer' as developer;

import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';

/// Moves a matching stable line first while retaining every recovery candidate.
PlaybackPlan preferredRoomPlaybackPlan(LiveStore store, LiveRoom room, PlaybackPlan plan) {
  final preference = store.playbackPreferences.of(room);
  final selected = plan.sources.indexWhere((source) => source is LineSource && preference.matchesLine(source.line));
  if (selected <= 0) return plan;
  return PlaybackPlan(
    sources: [plan.sources[selected], ...plan.sources.take(selected), ...plan.sources.skip(selected + 1)],
    queryPolicies: plan.queryPolicies,
    variantSelectors: plan.variantSelectors,
    appliedQualityData: plan.appliedQualityData,
    onDemand: plan.onDemand,
    start: plan.start,
  );
}

/// Commits an explicit choice only once its original playback actually plays.
/// A replaced plan/room, failed manual line or disposed owner cannot save it.
final class PlaybackPreferenceCapture {
  /// Observes one controller-owned session; [current] fences room/epoch changes.
  new({required this.session, required this.current}) {
    _states = session.states.listen((_) => observeCurrent());
  }

  /// The original native session.
  final PlaybackSession session;

  /// Whether this session still belongs to its original controller owner.
  final bool Function() current;
  late final StreamSubscription<PlaybackState> _states;
  PlaybackPlan? _plan;
  PlaybackSource? _source;
  Future<void> Function()? _save;
  bool _closed = false;

  /// Replaces prior intent before the new manual operation starts.
  void arm({required PlaybackPlan plan, required Future<void> Function() save, PlaybackSource? source}) {
    _plan = plan;
    _source = source;
    _save = save;
  }

  /// Invalidates pending intent when an automatic owner replaces the input.
  void cancel() {
    _plan = null;
    _source = null;
    _save = null;
  }

  /// Reconciles synchronous fake engines and already-delivered real events.
  void observeCurrent() {
    if (_closed || _save == null) return;
    if (!current()) {
      cancel();
      return;
    }
    if (!identical(session.plan, _plan)) return;
    final state = session.state;
    if (state.status == PlaybackStatus.error || state.status == PlaybackStatus.completed) {
      cancel();
      return;
    }
    if (state.status != PlaybackStatus.playing) return;
    final save = _save!;
    final source = _source;
    cancel();
    if (source != null && !identical(state.source, source)) return;
    unawaited(_guard(save));
  }

  Future<void> _guard(Future<void> Function() save) async {
    try {
      await save();
    } on Object catch (error) {
      developer.log('Playback preference write failed: ${error.runtimeType}', name: 'PlaybackPreferences');
    }
  }

  /// Idempotently fences callbacks before releasing this controller owner.
  void dispose() {
    if (_closed) return;
    _closed = true;
    cancel();
    unawaited(_states.cancel());
  }
}
