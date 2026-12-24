import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';

import 'package:flutter_test/flutter_test.dart';

final class _Feed implements AccountContext {
  @override
  int generation = 0;
  @override
  Transport get anonymous => this;
  @override
  Future<String?> deviceId() async => null;
  @override
  Future<bool> hasLogin() async => false;
  int loads = 0;
  bool switchAccount = false;
  @override
  Future<String> read(
    Uri url, {
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 0,
  }) async {
    if (url.path == '/x/web-interface/search/type') {
      throw const Failure(Problem.transport, 'HTTP 412', httpStatus: 412);
    }
    if (switchAccount) generation++;
    loads++;
    if (url.path.endsWith('/onlives')) {
      return jsonEncode({
        'onlives': [
          {
            'genre_id': 0,
            'genre_name': 'Live',
            'lives': [
              for (int n = loads; n < loads + 31; n++)
                {'room_id': n, 'main_name': 'Host$n', 'room_url_key': 'Show$n'},
            ],
          },
        ],
      });
    }
    final page = int.parse(url.queryParameters['page']!);
    final search = url.path.endsWith('/search');
    final profile = {
      'name': 'Public$page',
      'id': page,
      'online': true,
      'private': page == 1,
      'adult': false,
      'follower_count': 17,
      'categories': [
        {'id': 8},
      ],
    };
    if (search) {
      return jsonEncode({
        'searchProfiles': {
          'data': [if (page <= 2) profile],
          'count': 1,
        },
      });
    }
    return jsonEncode({
      'data': [
        if (page <= 2) {...profile, 'adult': page == 1},
      ],
      'current_page': page,
      'last_page': 2,
      'per_page': 30,
    });
  }
}

void main() {
  test('Bilibili HTTP 412 is a restricted search, not an offline connection', () async {
    final site = Bilibili(_Feed());
    final restricted = throwsA(isA<Failure>()
        .having((e) => e.kind, 'reason', Problem.throttled)
        .having((e) => e.httpStatus, 'httpStatus', 412));
    await expectLater(site.browse(keyword: '游戏'), restricted);
    await expectLater(site.findHosts('游戏', page: 1), restricted);
  });

  final cancelled = throwsA(
    isA<Failure>().having((e) => e.kind, 'reason', Problem.cancelled),
  );

  test(
    'SHOWROOM lists share one fetch but keep their own position and account',
    () async {
      final feed = _Feed();
      final site = Showroom(feed);
      final home = site.openDirectory();
      final area = site.openDirectory(area: '0');
      final hosts = site.openHostSearch('host');
      final first = await Future.wait([home(1), area(1), hosts(1)]);
      expect(feed.loads, 1);
      for (final page in first) {
        expect(page.rooms.length, 30);
        expect(page.more, isTrue);
      }
      final last = await hosts(2);
      expect(last.rooms.single.id.value, '31');
      expect(last.more, isFalse);
      expect((await home(2)).rooms.single.id, last.rooms.single.id);
      expect(
        (await site.openRoomSearch('show31')(1)).rooms.single.id,
        last.rooms.single.id,
      );
      feed.generation++;
      await expectLater(area(2), cancelled);
      expect((await site.openDirectory()(1)).rooms.first.id.value, '2');
      expect(feed.loads, 2);
    },
  );

  test(
    'Picarto advances past filtered pages and preserves presenter facts',
    () async {
      final feed = _Feed();
      final site = Picarto(feed);
      final directory = site.openDirectory(area: '8');
      final search = site.openHostSearch('public');
      for (final read in [directory, search]) {
        final first = await read(1);
        expect(first.rooms, isEmpty);
        expect(first.more, isTrue);
        final second = await read(2);
        expect(second.rooms.single.id.value, 'Public2');
        expect(HostMatch.fromRoom(second.rooms.single).followers, 17);
        expect(second.more, identical(read, search));
        expect((await read(3)).more, isFalse);
      }
      expect(feed.loads, 5);
      feed.switchAccount = true;
      await expectLater(site.openDirectory()(1), cancelled);
      await expectLater(search(1), cancelled);
    },
  );
}
