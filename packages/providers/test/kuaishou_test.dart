import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Guest implements Transport {
  final rows = <Json>[];

  @override
  Future<String> read(
    Uri url, {
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 0,
  }) async {
    expect(url.path, '/u/room42');
    return 'window.__INITIAL_STATE__=' +
        jsonEncode({
          'liveroom': {'playList': rows},
        });
  }
}

Json _live(String author, String link) => {
  'author': {'id': author},
  'isLiving': true,
  'liveStream': {
    'id': 'show42',
    'url': link,
    'playUrls': {
      'representation': [
        {'url': 'https://cdn.example.org/live.flv'},
      ],
    },
  },
};

void main() {
  const address = 'https://m.gifshow.com/fw/live/room42';
  final room = Room(RoomId('kuaishou', 'room42'), name: 'room', title: 'test');

  test('returning to a room accepts its exact public link despite an author alias', () async {
    final http = _Guest();
    final site = Kuaishou(http);
    http.rows.add(_live('another', '${address}0'));
    http.rows.add(_live('alias', '$address?share=1'));
    final media = await site.resolve(room);
    expect(media.room.id, room.id);
    expect(media.lines, hasLength(1));
    expect(await site.broadcast(room.id), 'show42');
  });

  test('a foreign or ambiguous alias never binds playback to another room', () async {
    final http = _Guest();
    final site = Kuaishou(http);
    for (final link in [
      '${address}0',
      'https://m.gifshow.com.example.org/fw/live/room42',
      'https://m.gifshow.com/other/room42',
      address,
    ]) {
      http.rows
        ..clear()
        ..add(_live('other', link));
      if (link == address) http.rows.add(_live('second', link));
      await expectLater(site.resolve(room), throwsA(isA<Failure>()));
    }
  });
}
