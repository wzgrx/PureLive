import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_contracts/astra_contracts.dart';

Future<void> main() async {
  final http = WebTransport();
  await Future.wait([
    for (final s in <Source>[Bilibili(http), Douyu(http)]) sample(s),
  ]);
}

Future<void> sample(Source s) async {
  try {
    final items = await s.browse();
    final first = await s.resolve(
      items.firstWhere((i) => i.status != Broadcast.offline),
    );
    print([
      s.id,
      first.lines.length,
      first.levels,
      first.currentLevel,
      first.routes.length,
      first.currentRoute,
      first.lines.first.quality,
      first.lines.map((l) => l.codec).toSet(),
    ]);
    final level = first.levels.keys
        .where((k) => k != first.currentLevel)
        .lastOrNull;
    if (level == null) return;
    final second = await (s as VariantSource).variant(
      first.room,
      level: level,
      route: first.currentRoute,
      codec: 'auto',
    );
    print([
      s.id,
      level,
      second.currentLevel,
      second.lines.length,
      second.lines.first.quality,
    ]);
    final next = first.routes.keys
        .where((v) => v != first.currentRoute)
        .firstOrNull;
    if (next != null) {
      final third = await (s as VariantSource).variant(
        first.room,
        level: first.currentLevel,
        route: next,
        codec: 'auto',
      );
      print([
        s.id,
        next,
        third.currentRoute,
        third.lines.length,
        third.lines.first.quality,
      ]);
    }
  } catch (e) {
    print([s.id, e.runtimeType]);
    exitCode = 1;
  }
}
