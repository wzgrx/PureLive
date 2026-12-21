import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('two guide identities on one feed keep their own locked programmes', () async {
    final root = await Directory.systemTemp.createTemp('astra-epg-');
    addTearDown(() => root.delete(recursive: true));
    final source = File.fromUri(root.uri.resolve('pure_live.db'));
    final old = sqlite3.open(source.path);
    final start = DateTime.utc(2026, 12, 20, 23, 30).microsecondsSinceEpoch;
    try {
      old.execute('''
        PRAGMA user_version=4;
        CREATE TABLE follows (identity, position, room);
        CREATE TABLE history (identity, seq, room);
        CREATE TABLE settings (key, value);
        INSERT INTO settings VALUES ('selectedSourceId', '"b"');
        CREATE TABLE iptv_playlists (id, position, name, format, source, last_refresh);
        INSERT INTO iptv_playlists VALUES ('p', 0, '频道', 'm3u', '', NULL);
        CREATE TABLE iptv_channels (id, playlist_id, position, name, stream_url, tvg_id,
          tvg_name, tvg_logo, group_title, channel_number, stream_type, catchup_mode,
          catchup_source, catchup_days, catchup_correction_hours, http_headers,
          favorite, hidden, sort_order, auto_update);
        CREATE TABLE iptv_epg_sources (id, position, name, source, last_refresh);
        CREATE TABLE iptv_epg_channels (source_id, position, channel_id, display_name);
        CREATE TABLE iptv_epg_programmes (source_id, channel_id, start, stop, title,
          subtitle, description, category, episode_num, catchup_id);
        CREATE TABLE iptv_epg_mappings (playlist_id, channel_id, epg_channel_key,
          epg_source_id, origin, locked);
      ''');
      for (final (index, id) in ['a', 'b'].indexed) {
        old.execute('''
          INSERT INTO iptv_channels VALUES ('$id', 'p', $index, '频道$id',
            'https://example.org/$id', '1', '', '', '', 1, 'live', NULL,
            NULL, NULL, NULL, NULL, 0, 0, 0, 1);
          INSERT INTO iptv_epg_sources VALUES
            ('$id', $index, '节目源$id', 'https://example.org/tv.xml', NULL);
          INSERT INTO iptv_epg_channels VALUES ('$id', 0, '1', '同名台');
          INSERT INTO iptv_epg_programmes VALUES ('$id', '1', $start,
            $start + 3600000000, '节目$id', NULL, NULL, NULL, NULL, '回看$id');
          INSERT INTO iptv_epg_mappings VALUES
            ('p', '$id', 'epg:["$id","1"]', '$id', 'manual', 1);
        ''');
      }
    } finally {
      old.close();
    }

    final path = root.uri.resolve('astra.db').toFilePath();
    final store = RoomStore.open(path);
    try {
      final plan = (await store.readClosedLegacy(source)).televisionOnly();
      expect(plan.television!.sources, 2);
      expect(store.merge(plan, withTv: true), isTrue);
      expect(store.merge(plan, withTv: true), isFalse);
    } finally {
      store.close();
    }

    final reopened = RoomStore.open(path);
    addTearDown(reopened.close);
    final list = reopened.playlists.keys.single;
    final channels = reopened.channels(list);
    expect(channels, hasLength(2));
    expect(reopened.importedGuides[reopened.defaultGuide], '节目源b');
    for (final (i, id) in ['a', 'b'].indexed) {
      final channel = channels[i];
      final row = reopened.guideRows(list, channel, const []).single;
      expect(row.name, '节目$id');
      expect(row.catchupId, '回看$id');
      expect(row.start.microsecondsSinceEpoch, start);
      expect(row.end.difference(row.start), const Duration(hours: 1));
      expect(reopened.importedGuides[reopened.boundGuide(channel.id)], '节目源$id');
    }
  });

  test(
    'import sees committed WAL rows and leaves a closed database alone',
    () async {
      final root = await Directory.systemTemp.createTemp('astra 旧库 #');
      addTearDown(() => root.delete(recursive: true));
      final file = File.fromUri(root.uri.resolve('pure_live.db'));
      final store = RoomStore.open(':memory:');
      addTearDown(store.close);

      final writer = sqlite3.open(file.path);
      try {
        writer.execute('''
        PRAGMA user_version=4;
        PRAGMA journal_mode=WAL;
        PRAGMA wal_autocheckpoint=0;
        CREATE TABLE follows (identity TEXT, position INTEGER, room TEXT);
        CREATE TABLE history (identity TEXT, seq INTEGER, room TEXT);
        CREATE TABLE settings (key TEXT, value TEXT);
        PRAGMA wal_checkpoint(TRUNCATE);
        INSERT INTO follows VALUES ('douyu:24', 0,
          '{"platform":"douyu","roomId":"24","nick":"主播","title":"直播间"}');
      ''');
        expect(File('${file.path}-wal').lengthSync(), greaterThan(0));
        await expectLater(
          store.readClosedLegacy(file),
          throwsA(isA<FormatException>()),
        );
        final live = await store.readLegacy(file);
        expect(live.favorites.single.id.key, 'douyu:24');
      } finally {
        writer.close();
      }

      final before = await file.readAsBytes();
      final closed = await store.readLegacy(file);
      expect(closed.favorites.single.id.key, 'douyu:24');
      expect(await file.readAsBytes(), before);
      expect(root.listSync().map((item) => item.path), [file.path]);
    },
  );
}
