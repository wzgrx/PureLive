import 'dart:async';
import 'dart:io';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart' show EventChannel;

/// An absent signal must not clear a previously observed protection level.
Stream<ThermalSeverity> deviceThermalEvents() {
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    return const EventChannel('astra/thermal')
        .receiveBroadcastStream()
        .where((value) => ThermalSeverity.values.any((s) => s.name == value))
        .map((value) => ThermalSeverity.values.byName(value as String))
        .distinct();
  }
  if (Platform.isLinux) {
    return _linuxThermalEvents().where((s) => s != null).cast<ThermalSeverity>().distinct();
  }
  return const Stream.empty();
}

/// Use kernel trip points, not a generic CPU temperature threshold for every
/// GPU, battery or chassis sensor. Incomplete reads may raise protection.
Future<ThermalSeverity?> readLinuxThermalZones(Directory root) async {
  ThermalSeverity? maximum;
  var incomplete = false;
  Future<String?> read(File file) async {
    try {
      return (await file.readAsString()).trim();
    } on FileSystemException {
      return null;
    }
  }

  try {
    await for (final zone in root.list()) {
      if (zone is! Directory ||
          !RegExp(r'^thermal_zone\d+$').hasMatch(zone.path.split(Platform.pathSeparator).last)) continue;
      final temp = int.tryParse(await read(File('${zone.path}/temp')) ?? '');
      if (temp == null) {
        incomplete = true;
        continue;
      }
      try {
        await for (final entry in zone.list(followLinks: false)) {
          if (entry is! File || !RegExp(r'^trip_point_\d+_type$').hasMatch(entry.uri.pathSegments.last)) continue;
          final type = await read(entry);
          final level = switch (type) {
            'passive' => ThermalSeverity.serious,
            'critical' || 'hot' => ThermalSeverity.critical,
            'active' => ThermalSeverity.fair,
            _ => null,
          };
          if (level == null) {
            if (type == null) incomplete = true;
            continue;
          }
          final threshold = int.tryParse(await read(File(
            '${entry.path.substring(0, entry.path.length - 4)}temp',
          )) ?? '');
          if (threshold == null) {
            incomplete = true;
            continue;
          }
          if (threshold <= 0) continue;
          final value = temp >= threshold ? level : ThermalSeverity.nominal;
          if (value == ThermalSeverity.critical) return value;
          if (maximum == null || maximum.index < value.index) maximum = value;
        }
      } on FileSystemException {
        incomplete = true;
      }
    }
  } on FileSystemException {
    incomplete = true;
  }
  // Critical trips already returned above. A partially observed set cannot
  // prove that a previously critical zone cooled down.
  if (incomplete) return null;
  return maximum;
}

Stream<ThermalSeverity?> _linuxThermalEvents() async* {
  final root = Directory('/sys/class/thermal');
  if (!await root.exists()) return;
  while (true) {
    yield await readLinuxThermalZones(root);
    await Future<void>.delayed(const Duration(seconds: 3));
  }
}

/// One shared subscription for the live session, installation checks and
/// recording jobs. Mode changes may race the first reply or cancellation.
final class OfflineThermalMonitor {
  OfflineThermalMonitor(this.onChange, {this.events = deviceThermalEvents});

  final Stream<ThermalSeverity> Function() events;
  final void Function(ThermalSeverity) onChange;
  StreamSubscription<ThermalSeverity>? _subscription;
  Completer<void>? _initial;
  ThermalSeverity? _last;
  ThermalSeverity? get latest => _last;
  bool get listening => _initial != null;
  bool _sampled = false;
  bool get sampled => _sampled;
  bool get hot => _last == ThermalSeverity.serious || _last == ThermalSeverity.critical;
  bool get critical => _last == ThermalSeverity.critical;

  Future<void> start() {
    final current = _initial;
    if (current != null) return current.future;
    final first = _initial = Completer<void>();
    void ready() {
      if (!first.isCompleted) first.complete();
    }
    // A platform without this channel must not stall the player.
    final timeout = Timer(const Duration(seconds: 1), ready);
    unawaited(first.future.then((_) => timeout.cancel()));
    try {
      _subscription = events().listen((severity) {
        if (_initial != first) return;
        ready();
        if (_sampled && severity == _last) return;
        _sampled = true;
        _last = severity;
        onChange(severity);
      }, onError: (Object _) => ready(), onDone: ready);
    } catch (_) {
      ready();
    }
    return first.future;
  }

  void stop() {
    final first = _initial;
    _initial = null;
    _sampled = false;
    if (first != null && !first.isCompleted) first.complete();
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel().catchError((Object _) {}));
    }
  }
}
