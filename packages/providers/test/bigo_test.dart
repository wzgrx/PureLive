import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

final class _PublicSite implements AccountContext {
  @override
  int generation = 0;
  @override
  Transport get anonymous => this;
  @override
  Future<String?> deviceId() async => null;
  @override
  Future<bool> hasLogin() async => false;

  int lists = 0, visitor = 0, details = 0;
  bool deny = true, listDown = false, switchDuringLookup = false;
  final Json studio = {
    'clientBigoId': 'New_handle',
    'uid': '91',
    'nick_name': 'Wave_8',
    'needLogin': false,
    'alive': true,
    'isPaidShow': false,
    'roomId': '73',
  };

  @override
  Future<String> read(
    Uri url, {
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 0,
  }) async {
    if (url.path.endsWith('/72')) {
      lists++;
      if (listDown) throw const Failure(Problem.transport, 'list');
      return jsonEncode({
        'code': 0,
        'data': {
          'resCode': 0,
          'data': [
            {
              'bigo_id': 'Old_8',
              'owner': '91',
              'is_locked': 0,
              'nick_name': 'Wave_8',
              'room_topic': 'Set 9.0',
            },
            {
              'bigo_id': '22',
              'owner': '92',
              'is_locked': 1,
              'nick_name': 'Other',
              'room_topic': 'Wave_8',
            },
          ],
        },
      });
    }
    if (url.path.endsWith('/getInternalStudioInfo')) {
      details++;
      return jsonEncode({'code': 0, 'data': studio});
    }
    if (url.host != 'sec.bigo.sg') throw StateError('Unexpected media request');
    visitor++;
    final clock = url.path.endsWith('/t');
    if (switchDuringLookup && !clock) generation++;
    final reply = {
      'code': 0,
      if (clock) 'time': 1700000000,
      if (!clock && !deny) 'token': 'fixture',
    };
    return url.queryParameters['callback']! + '(' + jsonEncode(reply) + ')';
  }
}

void main() {
  test('BIGO public search preserves identities and locks without opening a player', () async {
    final web = _PublicSite(), site = Bigo(web);
    final rooms = await site.browse();
    final card = rooms.first;
    for (final term in ['OLD_8', 'https://www.bigo.tv/en/old_8', 'Set 9.0']) {
      expect((await site.search(term, 1)).single, same(card));
    }
    expect(await site.search('Wave_8', 1), rooms);
    expect(
      (await site.search('22', 1)).single.listingNotice,
      ListingNotice.password,
    );
    expect(await site.search('22', 2), isEmpty);
    expect([web.lists, web.visitor, web.details], [1, 0, 0]);

    // A numeric keyword survives a guest denial. A URL never becomes a fuzzy hit.
    expect((await site.search('9.0', 1)).single, same(card));
    final denied = isA<Failure>().having((e) => e.kind, 'kind', Problem.login);
    await expectLater(
      site.search('https://www.bigo.tv/Wave_8', 1),
      throwsA(denied),
    );
    await expectLater(site.resolve(card), throwsA(denied));
    expect(web.details, 0);
    web.generation++;
    expect((await site.search('Old_8', 1)).single, isNot(same(card)));
    expect(web.lists, 2);
  });

  test('BIGO confirms a renamed handle without moving a follow or exposing restricted media', () async {
    final web = _PublicSite()..deny = false;
    final site = Bigo(web);
    final original = (await site.browse()).first;
    web.studio['passRoom'] = true;
    final failure = await site
        .resolve(original)
        .then<Failure>(
          (_) => fail('unexpected playback'),
          onError: (Object e) => e as Failure,
        );
    expect(failure.kind, Problem.unsupported);
    final card = failure.roomDetails!;
    expect(card.id, original.id);
    expect(card.chatRoom, RoomId('bigo', 'New_handle'));
    expect(card.shareId, card.chatRoom);
    final stale = Room(
      original.id,
      name: '',
      title: '',
      userId: card.userId,
      facts: card.facts,
      link: Uri.parse('https://www.bigo.tv/Other'),
    );
    expect(stale.chatRoom, original.id);
    expect(stale.shareId, original.id);
    expect(card.userId, original.userId);
    expect(card.listingNotice, ListingNotice.password);
    expect(card.broadcastId, isEmpty);
    expect(card.shareId.sharePage, Uri.parse('https://www.bigo.tv/New_handle'));
    web.studio['uid'] = '999';
    await expectLater(
      site.status(original),
      throwsA(isA<Failure>().having((e) => e.kind, 'kind', Problem.malformed)),
    );
  });

  test(
    'a failed list still allows exact lookup, but an account change ends it',
    () async {
      final web = _PublicSite()
        ..deny = false
        ..listDown = true;
      final site = Bigo(web);
      const url = 'https://www.bigo.tv/New_handle';
      expect(
        (await site.search(url, 1)).single.id,
        RoomId('bigo', 'New_handle'),
      );
      web.switchDuringLookup = true;
      await expectLater(
        site.search(url, 1),
        throwsA(
          isA<Failure>().having((e) => e.kind, 'kind', Problem.cancelled),
        ),
      );
      expect(web.details, 1);
    },
  );
}
