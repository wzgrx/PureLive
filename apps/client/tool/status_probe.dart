import 'dart:io';

import 'package:astra_providers/astra_providers.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_adapters/astra_adapters.dart';

Future<void> main() async {
  final http = WebTransport();
  await Future.wait([
    for (final site in <Source>[Bilibili(http), Douyu(http)])
      () async {
        try {
          final cards = (await site.browse()).take(4).toList();
          final provider = site as BatchStatusSource;
          if (site.id == 'bilibili') {
            for (int i = 0; i < cards.length; i++) {
              if (cards[i].userId.isEmpty)
                cards[i] = await provider.status(cards[i]);
            }
          }
          final updated = await provider.statusBatch(cards);
          print(
            site.id +
                ' ' +
                updated.length.toString() +
                '/' +
                cards.length.toString() +
                ' identities confirmed',
          );
          if (updated.entries.any((e) => e.key != e.value.id)) exitCode = 2;
          final missing = cards
              .where((v) => !updated.containsKey(v.id))
              .toList();
          if (missing.isNotEmpty) {
            final singles = await Future.wait([
              for (final r in missing) provider.status(r),
            ]);
            final matched = singles
                .where((r) => missing.any((before) => before.id == r.id))
                .length;
            print(
              site.id +
                  ' single metadata ' +
                  matched.toString() +
                  '/' +
                  missing.length.toString(),
            );
            if (matched != missing.length) exitCode = 2;
          }
          if (cards.length < 2) exitCode = 2;
        } catch (e) {
          print([site.id, e.runtimeType]);
          exitCode = 1;
        }
      }(),
  ]);
}
