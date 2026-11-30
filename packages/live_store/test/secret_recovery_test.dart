import 'dart:typed_data';

import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

final class _RecoveringCipher implements SecretCipher {
  bool unavailable = true;
  int opens = 0;
  final FakeCipher delegate = const FakeCipher();

  @override
  Future<Uint8List> seal(String ref, String plain) => delegate.seal(ref, plain);

  @override
  Future<String> open(String ref, Uint8List sealed) async {
    opens++;
    if (unavailable) throw StateError('synthetic transient keystore failure');
    return await delegate.open(ref, sealed);
  }
}

void main() {
  test('issue271 retries unchanged ciphertext after the keystore recovers', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.secrets.setCookie('bilibili', 'fixture=only');
    final before = (await store.database.rows('SELECT sealed FROM secrets')).single.read<Uint8List>('sealed');
    final cipher = _RecoveringCipher();
    final secrets = await SecretStore.load(store.database, cipher);
    addTearDown(secrets.close);
    expect(secrets.unreadable, {SecretRefs.cookie('bilibili')});
    final changes = <String>[];
    final subscription = secrets.changes.listen(changes.add);
    addTearDown(subscription.cancel);
    cipher.unavailable = false;
    await secrets.reload();
    await Future<void>.delayed(Duration.zero);
    expect(secrets.cookieFor('bilibili'), 'fixture=only');
    expect(secrets.unreadable, isEmpty);
    expect(changes, [SecretRefs.cookie('bilibili')]);
    final after = (await store.database.rows('SELECT sealed FROM secrets')).single.read<Uint8List>('sealed');
    expect(after, before, reason: 'recovery never rewrites or deletes encrypted data');
    final opens = cipher.opens;
    await secrets.reload();
    expect(cipher.opens, opens, reason: 'readable unchanged values remain cached');
  });
}
