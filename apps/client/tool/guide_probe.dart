import 'dart:io';
import 'dart:convert';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_providers/astra_providers.dart';

import '../lib/guide.dart';

Future<void> main(List<String> args) async {
  final db = RoomStore.open(':memory:');
  final guide = ChannelGuide(db, WebTransport());
  final uri = ChannelGuide.directory;
  final list = PlaylistSource.parse(
    await File(args[0]).readAsString(),
    ChannelGuide.builtin,
    base: uri,
  );
  db.savePlaylist(ChannelGuide.builtin, 'one', list);
  await guide.loadGuide(await File(args[1]).readAsBytes(), scope: 'shared');
  final withPrograms = list.where((r) => guide.programmes(r).isNotEmpty).length;
  print(
    jsonEncode({
      'programmes': guide.count,
      'channels': list.length,
      'withGuide': withPrograms,
      'guideChannels': guide.guideIds.length,
    }),
  );
  guide.remove(ChannelGuide.builtin);
  await guide.ensureChannels();
  if (guide.channels.isNotEmpty) throw StateError('re-added');
  db.close();
}
