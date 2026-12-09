import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late LiveStore store;
  setUp(() async => store = await memoryStore());
  tearDown(() => store.close());

  test('issue337 old settings and backups keep the embedded-player default', () async {
    expect(store.settings.get(Settings.standaloneMpvWindow), isFalse);
    expect(Settings.byKey('standaloneMpvWindow'), Settings.standaloneMpvWindow);
    expect(Settings.standaloneMpvWindow.section, 'player');
    expect(Settings.standaloneMpvWindow.scope, SettingScope.synced);
    await BackupService(store).restoreAll({
      'backupVersion': 4,
      'player': {'enableCodec': true},
    });
    expect(store.settings.get(Settings.standaloneMpvWindow), isFalse);
    expect(store.settings.isSet(Settings.standaloneMpvWindow), isFalse);
  });

  test('issue337 an explicit window choice round-trips without changing expert outputs', () async {
    await store.settings.set(Settings.standaloneMpvWindow, true);
    final backup = await BackupService(store).exportAll();
    expect((backup['player']! as Map)['standaloneMpvWindow'], isTrue);
    final other = await memoryStore();
    addTearDown(other.close);
    await BackupService(other).restoreAll(backup);
    expect(other.settings.get(Settings.standaloneMpvWindow), isTrue);
    expect(other.settings.get(Settings.customPlayerOutput), isFalse);
    expect(other.settings.get(Settings.videoOutputDriver), 'gpu');
    expect(other.settings.get(Settings.enableCodec), isTrue);
  });
}
