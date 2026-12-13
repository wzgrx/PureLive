import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'room_audio.dart';
import '../astra_application.dart' show Catalog, Changed, WatchSession;

/// Keep sessions by identity, not by screen coordinates. A view may move
/// between slots and swap audio focus without restarting live playback.
final class Mixer {
  Mixer(this.catalog, this.library, this.create, this.changed, {this.software,this.maximum=4,this.retireDecoder});
  final void Function(Future<void>)? retireDecoder;
  final int maximum;
  final Catalog catalog;
  final Library library;
  final Decoder Function() create;
  final Decoder Function()? software;
  final Changed changed;
  final _playing = <String, WatchSession>{};
  final _levels = <String, double>{};
  final _volumes = <String, double>{};
  int _ticket = 0;
  bool _closed = false;
  Future<void> _retirement = Future.value();
  WatchSession? operator [](String key) => _playing[key];
  double level(String id) => _levels[id] ?? 100;
  Future<void> reconcile(
    Iterable<Room> visible,
    Map<String, double> volumes,
  ) async {
    if (_closed) return;
    final wanted = {for (final r in visible) r.id.key: r};
    if (wanted.length>maximum.clamp(1,9)) throw ArgumentError('已达本机多画面上限');
    final ticket = ++_ticket;
    _volumes
      ..clear()
      ..addAll(volumes);
    final obsolete = [
      for (final id in _playing.keys.toList())
        if (!wanted.containsKey(id)) _playing.remove(id)!.dispose(),
    ];
    _retirement = Future.wait([_retirement, ...obsolete]).then((_) {});
    await _retirement;
    if (_closed || ticket != _ticket) return;
    final order = wanted.entries.toList()
      ..sort((a, b) => (_volumes[a.key] ?? 0).compareTo(_volumes[b.key] ?? 0));
    for (final entry in order) {
      final id = entry.key;
      final active = _playing[id];
      if (active != null) {
        if (active.active != null) await _adjust(active);
      } else {
        final fresh = WatchSession(
          catalog,
          library,
          create,
          () {
            if (!_closed && _playing.containsKey(id)) changed();
          },
          software: software,retireDecoder:retireDecoder,
          initialVolume: () => _volumes[id] ?? 0,
          initialTrim: () => RoomAudio(library).trim(entry.value.id),
        );
        _playing[id] = fresh;
        unawaited(fresh.enter(entry.value));
      }
      if (ticket != _ticket || _closed) return;
    }
  }

  Future<void> _adjust(WatchSession session) async {
    try {
      await session.adjustAudio().timeout(const Duration(seconds:2));
    } catch (_) {
      // The slot can disappear while a native volume command is queued.
    }
  }

  void setLevel(String id, double value) => _levels[id] = value.clamp(0, 100);
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _ticket++;
    await Future.wait([
      _retirement,
      for (final s in _playing.values) s.dispose(),
    ]);
    _playing.clear();
  }
}
