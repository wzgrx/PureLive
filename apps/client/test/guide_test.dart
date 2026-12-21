import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart' show Failure, Json, RequestDeadline;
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
