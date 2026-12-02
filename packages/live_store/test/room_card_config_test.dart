import 'dart:convert';

import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('older backups without duration or scrolling keys retain their absent overrides', () async {
    final store = await memoryStore();
    final restored = await memoryStore();
    addTearDown(store.close);
    addTearDown(restored.close);
    const mobile = {'layout': 'compact', 'showAvatar': false};
    const desktop = {'cornerRadius': 8};
    await BackupService(store).restoreAll({
      'backupVersion': 3,
      'roomCard': {
        'mobilePreset': 'custom',
        'mobileConfig': mobile,
        'desktopPreset': 'custom',
        'desktopConfig': desktop,
      },
    });
    final exported = jsonDecode(jsonEncode(await BackupService(store).exportAll())) as Map<String, Object?>;
    await BackupService(restored).restoreAll(exported);
    for (final (setting, expected) in [
      (Settings.roomCardMobileConfig, mobile),
      (Settings.roomCardDesktopConfig, desktop),
    ]) {
      final config = restored.settings.get(setting);
      expect(config, expected);
      expect(config.containsKey('showLiveDuration'), isFalse);
      expect(config.containsKey('textScrollTarget'), isFalse);
    }
  });

  test('card visibility and the one scroll target survive full backup/restore for both devices', () async {
    final original = await memoryStore();
    final restored = await memoryStore();
    addTearDown(original.close);
    addTearDown(restored.close);
    const mobile = {'layout': 'compact', 'showLiveDuration': false, 'textScrollTarget': 'duration'};
    const desktop = {'showAnchorName': false, 'showLiveDuration': true, 'textScrollTarget': 'anchorName'};
    await original.settings.setAll({
      Settings.roomCardMobilePreset: 'custom',
      Settings.roomCardMobileConfig: mobile,
      Settings.roomCardDesktopPreset: 'custom',
      Settings.roomCardDesktopConfig: desktop,
    });
    final exported = jsonDecode(jsonEncode(await BackupService(original).exportAll())) as Map<String, Object?>;
    await BackupService(restored).restoreAll(exported);
    expect(restored.settings.get(Settings.roomCardMobileConfig), mobile);
    expect(restored.settings.get(Settings.roomCardDesktopConfig), desktop);
    expect(restored.settings.get(Settings.roomCardMobilePreset), 'custom');
    expect(restored.settings.get(Settings.roomCardDesktopPreset), 'custom');
  });

  test('malformed card imports fail before any settings are replaced', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.settings.set(Settings.themeMode, 'Dark');
    for (final config in <Object?>[
      {'showLiveDuration': 'false'},
      {'showLiveDuration': null},
      {'textScrollTarget': 'both'},
      {'textScrollTarget': 1},
      {'textScrollTarget': null},
      ['duration'],
    ]) {
      for (final target in ['mobileConfig', 'desktopConfig']) {
        await expectLater(
          BackupService(store).restoreAll({
            'backupVersion': 4,
            'theme': {'themeMode': 'Light'},
            'roomCard': {target: config},
          }),
          throwsFormatException,
        );
        expect(store.settings.get(Settings.themeMode), 'Dark');
        expect(store.settings.get(Settings.roomCardMobileConfig), isEmpty);
        expect(store.settings.get(Settings.roomCardDesktopConfig), isEmpty);
      }
    }
  });

  test('Hive repair drops damaged new fields while preserving older and valid preferences', () {
    final snapshot = LegacySnapshot.fromHive({
      Settings.roomCardMobileConfig.key: {
        'showAvatar': false,
        'showLiveDuration': 'false',
        'textScrollTarget': 'both',
        'futureField': 'retained',
      },
      Settings.roomCardDesktopConfig.key: {'showLiveDuration': false, 'textScrollTarget': 'anchorName'},
    });
    expect(snapshot.settings[Settings.roomCardMobileConfig], {'showAvatar': false, 'futureField': 'retained'});
    expect(snapshot.settings[Settings.roomCardDesktopConfig], {
      'showLiveDuration': false,
      'textScrollTarget': 'anchorName',
    });
  });
}
