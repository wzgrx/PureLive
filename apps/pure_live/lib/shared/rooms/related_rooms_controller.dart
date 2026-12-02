import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';

/// A preview tied to the exact input generation that produced it.
@immutable
final class RelatedRoomProposal {
  /// Creates a preview without writing an association.
  new({required this.room, required this.revision, required this.mergesGroups, required Set<String> members})
    : members = Set.unmodifiable(members);

  /// Durable target, stripped of session data before preview or storage.
  final LiveRoom room;

  /// Owner input generation.
  final int revision;

  /// The target already belongs to another explicit association group.
  final bool mergesGroups;

  /// Expected number of unique members after the union.
  int get memberCount => members.length;

  /// The exact membership that the confirmation previews, checked atomically.
  final Set<String> members;
}

/// One source of association state for ordinary and remote-control layouts.
/// Stale text, cancellation and leaving a dialog cannot commit a late result.
final class RelatedRoomsController extends ChangeNotifier {
  /// Creates the owner; [resolve] only returns a target and must not navigate.
  new({
    required this.room,
    required this.tools,
    required this.resolve,
    this.resolveTimeout = const Duration(seconds: 12),
  }) {
    _watch();
  }

  /// Current anchor identity.
  final LiveRoom room;

  /// Independent local association store.
  final RoomToolsStore tools;

  /// A bounded, cancellable room resolver supplied by app composition.
  final Future<LiveRoom?> Function(String text, CancelToken cancel) resolve;

  /// Other explicit group members, in saved order.
  List<LiveRoom> rooms = const [];

  /// Reading the initial group.
  bool loading = true;

  /// A preview or mutation is running.
  bool busy = false;

  /// Translation key of a failed operation, never the private pasted text.
  String? error;
  StreamSubscription<List<LiveRoom>>? _changes;
  CancelToken? _cancel;
  int _revision = 0;
  int _watchRevision = 0;
  bool _disposed = false;
  bool _mutating = false;

  /// A confirmed database write is running; unlike preview it cannot be cancelled.
  bool get mutating => _mutating;

  /// Total preview deadline, including local group validation.
  final Duration resolveTimeout;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _watch() {
    final revision = ++_watchRevision;
    unawaited(_changes?.cancel());
    loading = true;
    _changes = tools
        .watchRelated(room)
        .listen(
          (value) {
            if (_disposed || revision != _watchRevision) return;
            rooms = List.unmodifiable(value);
            loading = false;
            if (error == 'room_related_read_failed') error = null;
            _notify();
          },
          onError: (Object _) {
            if (_disposed || revision != _watchRevision) return;
            loading = false;
            error = 'room_related_read_failed';
            _notify();
          },
        );
  }

  /// Retries the local read, preserving the previous visible list on failure.
  void retry() {
    if (_disposed) return;
    _watch();
    _notify();
  }

  /// Fences an old preview before editing or opening another input surface.
  void cancelPending() {
    if (_mutating) return;
    _revision++;
    _cancel?.cancel();
    _cancel = null;
    busy = false;
    error = null;
    _notify();
  }

  /// Previews a pasted room link/code without writing or opening a player.
  Future<RelatedRoomProposal?> prepareText(String text) => _prepare((cancel) => resolve(text, cancel));

  /// Previews an explicitly picked follow/history under the same rules.
  Future<RelatedRoomProposal?> prepareRoom(LiveRoom target) => _prepare((_) async => target);

  bool _owns(int revision) => !_disposed && revision == _revision;
  bool _active(int revision) => _owns(revision) && !(_cancel?.isCancelled ?? false);
  Future<RelatedRoomProposal?> _prepare(Future<LiveRoom?> Function(CancelToken cancel) action) async {
    if (_disposed || _mutating) return null;
    cancelPending();
    final revision = _revision;
    final cancel = _cancel = CancelToken();
    busy = true;
    error = null;
    _notify();
    try {
      final work = () async {
        final target = await action(cancel);
        if (!_active(revision)) return null;
        return await _proposal(target, revision);
      }();
      final proposal = await Future.any<RelatedRoomProposal?>([work, cancel.whenCancelled.then((_) => null)]).timeout(
        resolveTimeout,
        onTimeout: () {
          cancel.cancel();
          return null;
        },
      );
      if (_owns(revision) && cancel.isCancelled && error == null) error = 'room_related_resolve_failed';
      return _active(revision) ? proposal : null;
    } on Object {
      if (_active(revision)) error = 'room_related_resolve_failed';
      return null;
    } finally {
      if (_owns(revision)) {
        busy = false;
        _notify();
      }
    }
  }

  Future<RelatedRoomProposal?> _proposal(LiveRoom? target, int revision) async {
    final ref = target == null ? null : RoomToolsStore.reference(target);
    if (ref == null) {
      error = 'room_related_resolve_failed';
      return null;
    }
    if (ref.hasSameIdentity(room)) {
      error = 'room_related_self';
      return null;
    }
    final current = await tools.relatedTo(room);
    final other = await tools.relatedTo(ref);
    if (!_active(revision)) return null;
    if (current.any(ref.hasSameIdentity)) {
      error = 'room_related_exists';
      return null;
    }
    final members = {
      room.identityKey,
      ref.identityKey,
      for (final value in [...current, ...other]) value.identityKey,
    };
    if (members.length > RoomToolsStore.maxGroupSize) {
      error = 'room_related_limit';
      return null;
    }
    return RelatedRoomProposal(room: ref, revision: revision, mergesGroups: other.isNotEmpty, members: members);
  }

  /// Commits only a still-current preview after the user confirmed it.
  Future<bool> commit(RelatedRoomProposal proposal) async {
    if (busy || !_active(proposal.revision)) return false;
    final revision = ++_revision;
    _cancel?.cancel();
    _cancel = null;
    busy = true;
    _mutating = true;
    error = null;
    _notify();
    try {
      final changed = await tools.associate(room, proposal.room, expectedMembers: proposal.members);
      if (_disposed || revision != _revision) return changed;
      if (!changed) error = 'room_related_changed';
      return changed;
    } on Object {
      if (!_disposed && revision == _revision) error = 'room_related_edit_failed';
      return false;
    } finally {
      _mutating = false;
      if (!_disposed && revision == _revision) {
        busy = false;
        _notify();
      }
    }
  }

  /// Removes one group member without touching follows, notes or other members.
  Future<bool> remove(LiveRoom target) async {
    if (_disposed || busy) return false;
    cancelPending();
    final revision = _revision;
    busy = true;
    _mutating = true;
    error = null;
    _notify();
    try {
      final changed = await tools.dissociate(room, target);
      if (!changed && _active(revision)) error = 'room_related_edit_failed';
      return changed;
    } on Object {
      if (_active(revision)) error = 'room_related_edit_failed';
      return false;
    } finally {
      _mutating = false;
      if (_active(revision)) {
        busy = false;
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    _cancel?.cancel();
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
