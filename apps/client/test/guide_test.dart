import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart' show Mixer;
import 'package:astra_contracts/astra_contracts.dart' show Failure, Json, Programme, RequestDeadline;
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_providers/guide.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/guide.dart';

class _Delayed extends WebTransport {
  final ready = Completer<String>();
  int calls = 0;
  @override
  Future<Uint8List> bytes(
    Uri url, {
    Json? payload,
    bool followRedirects = true,
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 4194304,
    RequestDeadline? deadline,
  }) {
    calls++;
    return ready.future.then((text)=>Uint8List.fromList(utf8.encode(text)));
  }
}

void main() {
  test('an unmatched station respects the guide interval without blocking a manual refresh', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final net = _Delayed();
    final guide = ChannelGuide(db, net);
    final station = PlaylistSource.parse('Other,https://example.org/live', 'tv').single;
    db.savePlaylist('tv', 'TV', [station]);
    guide.setMaster(true);
    guide.toggleGuide('shared');
    expect(guide.availabilityFor(station).automatic, isTrue);
    const xml = '<tv><programme channel="one" start="20261220010000 +0800" '
        'stop="20261220020000 +0800"><title>News</title></programme></tv>';
    net.ready.complete(xml);
    await guide.refreshFor(station);
    expect(guide.programmes(station), isEmpty);
    expect(guide.availabilityFor(station).automatic, isFalse);
    expect(guide.availabilityFor(station).refresh, isTrue);
    await guide.refreshFor(station);
    expect(net.calls, 2);
    final expired = DateTime.now().subtract(Duration(hours: guide.syncHours + 1));
    db.setPreference('guideTime.shared', expired.millisecondsSinceEpoch);
    expect(guide.availabilityFor(station).automatic, isTrue);
    guide.toggleGuide('shared');
    expect(guide.availabilityFor(station).automatic, isFalse);
    final feed = Uri.parse('https://example.org/second.xml');
    final slot = guide.guideSlot('Second', feed: feed);
    await guide.addGuide('Second', slot: slot, current: () => true, feed: feed);
    guide.forList('tv', slot.id);
    if (!guide.guideEnabled(slot.id)) guide.toggleGuide(slot.id);
    expect(guide.availabilityFor(station).automatic, isFalse);
    db.setPreference('guideTime.' + slot.id, expired.millisecondsSinceEpoch);
    expect(guide.availabilityFor(station).automatic, isTrue);
    guide.setMaster(false);
    expect(guide.availabilityFor(station).automatic, isFalse);
  });

  test('an open station reads the refreshed guide identity and respects its manual binding', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final guide = ChannelGuide(db, WebTransport());
    final old = PlaylistSource.parse('Old,https://example.org/live', 'tv').single;
    db.savePlaylist('tv', 'TV', [old]);
    final parsed = parseGuide('<tv>'
        '<programme channel="Old" start="20261220010000 +0800" stop="20261220020000 +0800">'
        '<title>Previous</title></programme>'
        '<programme channel="金鹰卡通" start="20261220010000 +0800" stop="20261220020000 +0800">'
        '<title>Current</title></programme></tv>');
    db.replaceGuide('shared', parsed.programmes, parsed.names, parsed.count);
    expect(guide.programmes(old).single.name, 'Previous');
    const fresh = '''#EXTM3U
#EXTINF:-1 tvg-id="GoldenEagleCartoon.cn@SD" catchup-days="0",Golden Eagle Cartoon (576p)
https://example.org/live''';
    db.savePlaylist('tv', 'TV', PlaylistSource.parse(fresh, 'tv'));
    final channel = db.channels('tv').single;
    expect(channel.id, old.id);
    expect(guide.programmes(channel).single.name, 'Current');
    final snapshot = guide.scheduleFor(old);
    expect(snapshot.entries.single.name, 'Current');
    expect(snapshot.channel.station.days, 0);
    guide.map(old, 'Old');
    expect(guide.programmes(old).single.name, 'Previous');
    guide.map(old, null);
    expect(guide.programmes(old).single.name, 'Current');
  });

  test('a refreshed live station replaces VOD metadata except on locked channels', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    const initial = '''#EXTM3U
#EXTINF:-1 tvg-id="a" group-title="VOD",A
https://example.org/movie/a
#EXTINF:-1 tvg-id="b" group-title="Series",B
https://example.org/series/b''';
    final old = PlaylistSource.parse(initial, 'tv');
    db.savePlaylist('tv', 'TV', old);
    final a = old.first, b = old.last;
    db.favorite(a, true);
    db.watched(a, DateTime.utc(2026, 12, 21));
    const before = (hidden: false, automatic: true);
    expect(db.saveStationOptions(db.playlistRevision('tv')!, {
      a.id.key: (before: before, after: (hidden: true, automatic: true)),
      b.id.key: (before: before, after: (hidden: false, automatic: false)),
    }, current: () => true), isTrue);
    const live = '''#EXTM3U
#EXTINF:-1 tvg-id="b",New B
https://example.org/live/b
#EXTINF:-1 tvg-id="a",New A
https://example.org/live/a''';
    db.savePlaylist('tv', 'TV', PlaylistSource.parse(live, 'tv'));
    final locked = db.channels('tv').single;
    expect(locked.id, b.id);
    expect(locked.link, b.link);
    expect(locked.station.type, 'series');
    expect(locked.station.autoUpdate, isFalse);
    for (final updated in [db.channels('tv', includeHidden: true).last,
        db.favorites.single, db.history.single]) {
      expect(updated.id, a.id);
      expect(updated.link!.path, '/live/a');
      expect(updated.station.hidden, isTrue);
      expect(updated.finitePlayback, isFalse);
    }
  });

  test('a late first frame must not undo a playlist refresh from another window', () async {
    final dir = await Directory.systemTemp.createTemp('astra-iptv-');
    addTearDown(() => dir.delete(recursive: true));
    final path = dir.path + '/tv.db';
    final player = RoomStore.open(path);
    addTearDown(player.close);
    final editor = RoomStore.open(path);
    addTearDown(editor.close);
    const list = '''#EXTM3U
#EXTINF:-1 tvg-id="one" catchup="append" catchup-source="?old={catchup-id}",A
https://example.org/old''';
    final old = PlaylistSource.parse(list, 'tv').single;
    player.savePlaylist('tv', 'TV', [old]);
    player.favorite(old, true);
    final item = Programme(DateTime.utc(2025, 1), DateTime.utc(2025, 1, 1, 1), 'Show', catchupId: 'one');
    final playing = old.atProgramme(item);
    final now = DateTime.utc(2026, 12, 21);
    player.watched(playing, now);
    editor.savePlaylist('tv', 'TV', PlaylistSource.parse(list.replaceAll('old', 'new'), 'tv'));
    // The history card is a visit. A follow is always the live channel.
    final visit = editor.recentVisits().single.room;
    expect(visit.playbackTitle, 'Show');
    expect(item.sameSlot(visit.timeshift), isTrue);
    expect(visit.timeshift!.catchupId, isEmpty);
    expect(editor.favorites.single.timeshift, isNull);
    final revised = Programme(item.start, item.end.add(const Duration(minutes: 5)), 'Show');
    expect(Mixer.changedProgramme(playing, old.atProgramme(revised)), isTrue);
    expect(Mixer.changedProgramme(playing, visit), isFalse);
    var current = item;
    final refreshed = PlaylistSource(() => const [], currentChannel: player.currentChannel,
        programmes: (_) => [revised, current]);
    final restored = await refreshed.resolve(visit);
    expect(restored.lines.single.uri.toString(), 'https://example.org/new?new=one');
    current = Programme(item.start, item.end, item.name, catchupId: 'renewed');
    final retry = await refreshed.resolve(restored.room);
    expect(retry.lines.single.uri.toString(), 'https://example.org/new?new=renewed');
    final ambiguous = PlaylistSource(() => const [], programmes: (_) => [item, item]);
    await expectLater(ambiguous.resolve(visit), throwsA(isA<Failure>()));
    expect(player.favorites.single.link!.path, '/new');
    player.watched(playing, now.add(const Duration(seconds: 1)));
    expect(player.history.single.link!.path, '/new');
    expect(player.favorites.single.link!.path, '/new');
    expect(player.visits(old.id).visits, 2);
    final source = PlaylistSource(() => const [], currentChannel: player.currentChannel);
    final replay = await source.resolve(playing);
    expect(replay.room.timeshift, same(item));
    expect(replay.lines.single.uri.toString(), 'https://example.org/new?new=one');
    final live = await source.resolve(old);
    expect(live.room.timeshift, isNull);
    final previous = editor.recentVisits();
    // Equal timestamps must not let an old selection delete the new visit.
    player.watched(live.room, now.add(const Duration(seconds: 1)));
    expect(() => editor.removeVisits(previous), throwsA(isA<TransferChanged>()));
    expect(editor.history.single.timeshift, isNull);
    expect(live.lines.single.uri.toString(), 'https://example.org/new');
    player.favorite(old, false);
    player.favorite(old, true);
    expect(player.favorites.single.link!.path, '/new');
    player.favorite(old, false);
    final others = PlaylistSource.parse(
      'A,https://example.org/second\nB,https://example.org/third', 'other',
    );
    player.savePlaylist('other', 'Other', others);
    expect(player.writeFollowing([others.first, old, others.last], remove: false), 3);
    expect(player.favorites.map((r) => r.link!.path), ['/second', '/new', '/third']);
    player.editStations('tv', {old.id.key: true});
    expect(player.channels('tv'), isEmpty);
    expect(player.currentChannel(old).station.hidden, isTrue);
    player.deletePlaylist('tv');
    expect(player.channels('tv', includeHidden: true), isEmpty);
    expect(player.currentChannel(old), same(old));
  });

  test('M3U channel overrides keep valid replay defaults across midnight', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    const list = '''#EXTM3U catchup="append" catchup-days="4" catchup-correction="0.5" catchup-source="?begin={utc}&end={utcend}&minutes={duration:60}&id={catchup-id}"
#EXTINF:-1 tvg-id="One" catchup="" catchup-source=" " catchup-days="NaN" catchup-correction="bad",One
https://example.org/live.ts?keep=one&keep=two#player
#EXTINF:-1 catchup-days="0",Off
https://example.org/off
#EXTINF:-1 catchup-type="shift" catchup-correction="0",Shift
https://example.org/shift''';
    db.savePlaylist('list', 'list', PlaylistSource.parse(list, 'list'));
    final rows = parseGuide(
      '<tv><programme channel="One" start="20261220234500 +0800" '
      'stop="20261221001500 +0800" catchup-id="ep42"><title>夜间</title></programme></tv>',
    );
    db.replaceGuide('list', rows.programmes, rows.names, rows.count);
    final rooms = db.channels('list');
    final room = rooms.singleWhere((r) => r.name == 'One');
    final item = ChannelGuide(db, WebTransport()).programmes(room).single;
    final now = DateTime.utc(2026, 12, 21, 1);
    expect(room.station.days, 4);
    final url = room.station.playback(room.link!, item, now);
    String epoch(int minute) =>
        (DateTime.utc(2026, 12, 20, 16, minute).millisecondsSinceEpoch ~/ 1000).toString();
    expect(url.queryParametersAll, {
      'keep': ['one', 'two'],
      'begin': [epoch(15)],
      'end': [epoch(45)],
      'minutes': ['30'],
      'id': ['ep42'],
    });
    expect(url.fragment, 'player');
    expect(rooms.singleWhere((r) => r.name == 'Off').station.unavailable(item, now), '此频道已关闭回看');
    final shift = rooms.singleWhere((r) => r.name == 'Shift').station;
    expect(shift.mode, 'shift');
    expect(shift.correction, 0);
    final legacy = PlaylistSource.parse('''#EXTM3U
#EXTINF:-1 timeshift="" tvg-rec="2",Old
https://example.org/old''', 'old').single.station;
    expect(legacy.mode, 'shift');
    expect(legacy.days, 2);
  });

  test('M3U finite streams survive refresh without changing live channels', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    const list = '''#EXTM3U
#EXTINF:-1 group-title="VOD 电影",A
https://example.org/a
#EXTINF:-1,B
https://example.org/SERIES/b.mp4
#EXTINF:-1 group-title="Vodafone",C
https://example.org/live/c?next=/movie/c
#EXTINF:-1,D
https://example.org/movie/d.mp4''';
    final rows = PlaylistSource.parse(list, 'tv');
    db.savePlaylist('tv', 'tv', rows);
    db.savePlaylist('tv', 'tv', PlaylistSource.parse(list, 'tv'));
    final saved = db.channels('tv');
    expect({for (final r in saved) r.name: r.station.type},
        {'A': 'vod', 'B': 'series', 'C': 'live', 'D': 'vod'});
    expect(saved.where((r) => r.finitePlayback).map((r) => r.name), unorderedEquals(['A', 'B', 'D']));
    expect(saved.map((r) => r.id), unorderedEquals(rows.map((r) => r.id)));
  });

  test('a shared guide URL needs a unique matching label before replacement', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final net = _Delayed();
    final guide = ChannelGuide(db, net);
    final feed = Uri.parse('https://example.org/guide.xml');
    const xml = '<tv><programme channel="one" start="20261212010000 +0800" '
        'stop="20261212013000 +0800"><title>原节目</title></programme></tv>';
    final rows = parseGuide(xml);
    for (final label in ['甲', '乙']) {
      db.updateExternalGuide('tv-' + PlaylistSource.identifier(label),
          rows.programmes, rows.names, rows.count, newLabel: label, feed: feed);
    }
    final first = db.guideRevisions().singleWhere((row) => row.label == '甲');
    expect(
      () => guide.guideSlot('未知', feed: feed),
      throwsA(isA<Failure>().having((error) => error.description, 'reason', contains('原名'))),
    );
    final slot = guide.guideSlot('乙', feed: feed);
    expect(slot.before!.label, '乙');
    net.ready.complete(xml.replaceFirst('原节目', '新节目'));
    expect(await guide.addGuide('乙', slot: slot, current: () => true, feed: feed), isTrue);
    expect(db.guideRevision(first.id), first);
    expect(db.guideRevision(slot.id), isNot(slot.before));
    expect(net.calls, 1);
  });

  test(
    'playlist deletion survives a concurrent first fetch and a database reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('astra-channel-');
      addTearDown(() => dir.delete(recursive: true));
      final path = dir.path + '/client.db';
      final net = _Delayed();
      final db = RoomStore.open(path);
      try {
        final guide = ChannelGuide(db, net);
        final f = guide.ensureChannels(), duplicate = guide.ensureChannels();
        guide.remove(ChannelGuide.builtin);
        net.ready.complete('Test,https://example.org/channel.m3u8');
        await Future.wait([f, duplicate]);
        expect(db.playlists, isEmpty);
        expect(db.preference('builtinRemoved'), isTrue);
      } finally {
        db.close();
      }
      final newStore = RoomStore.open(path);
      addTearDown(newStore.close);
      final opened = ChannelGuide(newStore, net);
      await opened.ensureChannels();
      expect(net.calls, 1);
      expect(newStore.playlists, isEmpty);
      await opened.reload(channels: true);
      expect(opened.channels.single.name, 'Test');
    },
  );
  test('XMLTV uses channel and list identity, including midnight and explicit offsets', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    const list =
        '#EXTM3U\n#EXTINF:-1 tvg-id="CCTV1.cn@HD",CCTV-1\nhttps://example.org/one';
    final guide = ChannelGuide(db, WebTransport());
    const xml =
        '<tv><channel id="CCTV1"><display-name>CCTV-1</display-name></channel><programme channel="CCTV1" start="20261212235900 +0800" stop="20261213003000 +0800"><title>节目甲</title></programme></tv>';
    for (final key in ['first', 'second']) {
      db.savePlaylist(key, key, PlaylistSource.parse(list, key));
      final copy = xml.replaceFirst('节目甲', key);
      final parsed = parseGuide(copy);
      db.replaceGuide(key, parsed.programmes, parsed.names, parsed.count);
    }
    final first = guide.programmes(db.channels('first').single).single;
    expect(first.name, 'first');
    expect(guide.programmes(guide.channels.single).single.name, 'second');
    expect(first.contains(DateTime.utc(2026, 12, 12, 16)), isTrue);
    expect(first.contains(DateTime.utc(2026, 12, 12, 16, 30)), isFalse);
    expect(readGuideTime('20261312000000 +0800'), isNull);
    final shared = parseGuide(xml.replaceAll('CCTV1', 'StationX'));
    db.replaceGuide('shared', shared.programmes, shared.names, shared.count);
    guide.map(guide.channels.single, 'StationX');
    expect(guide.programmes(guide.channels.single).single.name, '节目甲');
    guide.remove('second');
    expect(guide.current, 'first');
    expect(db.preference('guideCount.second'), isNull);
    expect(() => parseGuide('<tv/>'), throwsFormatException);
  });
  test('subscription refresh deduplicates requests, preserves selection and never resurrects deleted lists', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final net = _Delayed();
    final guide = ChannelGuide(db, net);
    for (final k in ['a', 'b']) {
      db.savePlaylist(
        k,
        k,
        PlaylistSource.parse('A,rtp://239.1.2.3:10000', k),
        subscription: Uri.parse('https://example.org/x/list.m3u'),
      );
    }
    final jobs = [guide.sync('a'), guide.sync('a'), guide.sync('b')];
    guide.remove('b');
    db.savePlaylist(
      'c',
      'c',
      PlaylistSource.parse('C,https://example.org/video', 'c'),
    );
    net.ready.complete('B,./index.m3u8');
    await Future.wait(jobs);
    expect(net.calls, 2);
    expect(guide.current, 'c');
    expect(db.playlists.containsKey('b'), false);
    expect(db.channels('a').single.link?.path, '/x/index.m3u8');
    final failed = _Delayed()..ready.complete('');
    await ChannelGuide(db, failed).sync('a');
    expect(db.channels('a').single.name, 'B');
  });
}
