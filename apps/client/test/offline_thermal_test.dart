import 'dart:async';
import 'dart:io';

import 'package:astra/offline_thermal.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('share the initial reading and ignore stale callbacks after stop', () async {
    final source = StreamController<ThermalSeverity>.broadcast(sync: true);
    final seen = <ThermalSeverity>[];
    final monitor = OfflineThermalMonitor(seen.add, events: () => source.stream);
    addTearDown(source.close);
    addTearDown(monitor.stop);
    final ready = monitor.start();
    expect(identical(ready, monitor.start()), isTrue);
    source.add(ThermalSeverity.critical);
    await ready;
    expect(monitor.critical, isTrue);
    source.add(ThermalSeverity.critical);
    expect(seen, [ThermalSeverity.critical]);
    monitor.stop();
    source.add(ThermalSeverity.nominal);
    expect(source.hasListener, isFalse);
    expect(monitor.sampled, isFalse);
    final next = monitor.start();
    source.addError(StateError('no current signal'));
    await next;
    expect(monitor.hot, isTrue);
    expect(monitor.sampled, isFalse);
    source.add(ThermalSeverity.fair);
    expect(monitor.hot, isFalse);
    expect(seen, [ThermalSeverity.critical, ThermalSeverity.fair]);
  });

  test('kernel trip points govern each zone independently', () async {
    final root = await Directory.systemTemp.createTemp('astra-thermal-');
    addTearDown(() => root.delete(recursive: true));
    expect(await readLinuxThermalZones(root), isNull);
    Future<File> sensor(int i, String type, int trip, int temp) async {
      final dir = await Directory.fromUri(root.uri.resolve('thermal_zone$i/')).create();
      Future<File> write(String name, String value) =>
          File.fromUri(dir.uri.resolve(name)).writeAsString(value);
      await write('trip_point_0_type', type);
      await write('trip_point_0_temp', trip.toString());
      return write('temp', temp.toString());
    }
    final soc = await sensor(0, 'passive', 85000, 80000);
    expect(await readLinuxThermalZones(root), ThermalSeverity.nominal);
    final board = await sensor(1, 'hot', 65000, 62000);
    await soc.writeAsString('85000');
    expect(await readLinuxThermalZones(root), ThermalSeverity.serious);
    await board.writeAsString('65000');
    expect(await readLinuxThermalZones(root), ThermalSeverity.critical);
    await soc.writeAsString('55000');
    await board.delete();
    expect(await readLinuxThermalZones(root), isNull);
  });
}
