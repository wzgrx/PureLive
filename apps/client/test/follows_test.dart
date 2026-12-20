import 'dart:convert';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

class Provider extends WebTransport {
  final sizes = <int>[];
  var singles = 0;
  @override
  Future<String> postJson(
    Uri uri,
    Json body, {
    required Map<String, String> headers,
  }) async {
    final ids = body['uids'] as List;
    sizes.add(ids.length);
    return jsonEncode({
      'code': 0,
      'data': {
        for (final n in ids)
          n: {
            'uid': n,
            'room_id': n == '3' ? '100' : n,
            'live_status': 0,
            'lock_till': '0000-00-00 00:00:00',
            'hidden_till': '0000-00-00 00:00:00',
          },
      },
    });
  }

  @override
  Future<String> read(
    Uri uri, {
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 0,
    RequestDeadline? deadline,
  }) async {
    singles++;
    if (!uri.path.endsWith('get_info'))
      throw StateError('Unexpected media lookup');
    final id = uri.queryParameters['room_id'];
    if (id == '3') throw const Failure(Problem.transport, 'offline');
    return jsonEncode({
      'code': 0,
      'data': {'room_id': id, 'uid': id, 'live_status': 1},
    });
  }
}

void main() {
  test('batch boundaries, rehydrated UID, ownership mismatch and failed metadata preserve the live card', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final n = Provider();
    final refresh = FollowRefresh(Catalog([Bilibili(n)]), db);
    for (int i = 1; i <= 23; i++) {
      db.favorite(
        Room(
          RoomId('bilibili', i.toString()),
          userId: i == 4 ? '' : i.toString(),
          name: 'Live',
          title: 'Title',
          status: Broadcast.live,
        ),
        true,
      );
    }
    final result = await refresh.run();
    expect(n.sizes..sort(), [3, 19]);
    expect(result.updated, 22);
    expect(result.pending, 1);
    expect(n.singles, 2);
    expect(db.favorites.where((r) => r.id.value == '4').single.userId, '4');
    expect(
      db.favorites.where((r) => r.id.value == '3').single.status,
      Broadcast.live,
    );
    n.sizes.clear();
    await refresh.run();
    expect(n.sizes..sort(), [3, 20]);
  });
}
