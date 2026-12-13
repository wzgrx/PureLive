import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import '../astra_application.dart' show Catalog;

/// Only explicit platform status changes a card. An incomplete response
/// leaves the card intact until its own metadata request succeeds.
final class FollowRefresh {
  FollowRefresh(this.catalog, this.library);
  final Catalog catalog;
  final Library library;
  int _epoch = 0;
  void cancel() {
    _epoch++;
  }

  Future<({int updated, int pending})> run({Set<RoomId>? only,void Function()? changed,void Function(Room)? observed}) async {
    final ticket = ++_epoch;
    final bySource = <String, List<Room>>{};
    for (final room in library.favorites) {
      if (only!=null && !only.contains(room.id)) continue;
      if (['iptv', 'direct'].contains(room.id.source)) continue;
      (bySource[room.id.source] ??= []).add(room);
    }
    int updated = 0, pending = 0;
    final batches = <(StatusSource, List<Room>)>[];
    for (final e in bySource.entries) {
      final provider = catalog.all
          .where((source) => source.id == e.key)
          .firstOrNull;
      if (provider is! StatusSource) {
        pending += e.value.length;
        continue;
      }
      final size=provider is AccountSnapshotSource ? e.value.length:20;
      for (int i = 0; i < e.value.length; i += size) {
        batches.add((
          provider as StatusSource,
          e.value.skip(i).take(size).toList(),
        ));
      }
    }
    final blocked = <String>{};
    bool commit(Room room) {
      if (ticket != _epoch || !library.follows(room.id)) return false;
      library.refreshRoom(room);
      observed?.call(room);
      updated++;
      return true;
    }

    final queue = batches.iterator;
    final singles = <(StatusSource, Room)>[];
    Future<void> batch() async {
      while (ticket == _epoch && queue.moveNext()) {
        final (provider, rooms) = queue.current;
        final site = rooms.first.id.source;
        Map<RoomId, Room> replies = {};
        try {
          if (rooms.length > 1 && !blocked.contains(site))
            replies = await provider
                .statusBatch(rooms)
                .timeout(const Duration(seconds: 5));
        } on Failure catch (e) {
          if (e.kind == Problem.throttled || e.kind == Problem.cancelled) blocked.add(site);
        } catch (_) {}
        if (ticket != _epoch) return;
        for (final room in rooms) {
          final reply = replies[room.id];
          if (reply != null && reply.id == room.id) {
            commit(reply);
          } else {
            singles.add((provider, room));
          }
        }
        if (replies.isNotEmpty) changed?.call();
      }
    }

    final parallel=preferenceRules['maxConcurrentRefresh']!.normalize(
        library.preference('maxConcurrentRefresh')) as int;
    await Future.wait([batch(), if (parallel>1) batch()]);
    final tasks = singles.iterator;
    Future<void> single() async {
      while (ticket == _epoch && tasks.moveNext()) {
        final (provider, room) = tasks.current;
        final site = room.id.source;
        if (blocked.contains(site)) {
          pending++;
          continue;
        }
        try {
          final reply = await provider
              .status(room)
              .timeout(const Duration(seconds: 8));
          if (reply.id == room.id) {
            commit(reply);
          } else {
            pending++;
          }
        } on Failure catch (e) {
          if (e.kind == Problem.throttled || e.kind == Problem.cancelled) blocked.add(site);
          pending++;
        } catch (_) {
          pending++;
        }
        if (ticket==_epoch && (updated+pending)%12==0) changed?.call();
      }
    }

    await Future.wait([for(var i=0;i<parallel && i<singles.length;i++) single()]);
    return (updated: updated, pending: pending);
  }
}
