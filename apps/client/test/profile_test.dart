import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compressed profile restores durable data, respects local notes, and excludes local paths and subscriptions', () {
    final old = RoomStore.open(':memory:'), db = RoomStore.open(':memory:');
    addTearDown(old.close);
    addTearDown(db.close);
    final a = Room(
      RoomId('bilibili', '23'),
      name: 'A',
      title: 'T',
      userId: '1',
      link: Uri.parse('https://example.org/secretPath'),
    );
    final b = Room(RoomId('douyu', '24'), name: 'B', title: 'T2');
    final c = Room(RoomId('huya', 'a'), name: 'C', title: 'T3');
    final direct = Room(
      RoomId('direct', '33'),
      name: 'privateFile',
      title: 'local',
      link: Uri.file('/privateFile'),
    );
    old.favorite(a, true);
    old.favorite(direct, true);
    old.setPreference('feed.a', 'secretPath');
    old.setPreference('detailedLines', true);
    old.setTags([a.id.key], '阅读', remove: false);
    old.annotate(a, '原备注');
    old.annotate(b, '另一条');
    old.connectRooms(a, b);
    old.watched(a, DateTime.utc(2026));
    old.watched(a, DateTime.utc(2026, 2));
    final text = old.exportProfile();
    expect(text, isNot(contains('secretPath')));
    expect(text, isNot(contains('privateFile')));
    final plan = db.previewBytes(
      Uint8List.fromList(gzip.encode(utf8.encode(text))),
    );
    db.favorite(c, true);
    db.annotate(a, '新备注');
    expect(db.merge(plan), isTrue);
    expect(db.merge(plan), isFalse);
    expect(db.favorites.length, 2);
    expect(db.history.single.userId, '1');
    expect(db.note(a.id), '新备注');
    expect(db.note(b.id), '另一条');
    expect(db.related(b.id).single.id, a.id);
    expect(db.tagsFor(a.id), ['阅读']);
    expect(db.visits(a.id).visits, 2);
    expect(db.preference('detailedLines'), true);
    db.merge(plan, replaceFollows: true);
    expect(db.favorites.single.id, a.id);
    db.disconnect(a.id);
    expect(db.related(b.id), isEmpty);
    db.clearHistory();
    expect(db.visits(a.id).visits, 0);
  });
}
