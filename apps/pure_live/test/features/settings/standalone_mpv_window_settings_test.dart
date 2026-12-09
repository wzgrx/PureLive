import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/music_player.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';

import '../../support.dart';
import 'settings_harness.dart';

void main() {
  setUpAll(loadStrings);

  test('issue337 the standalone row is limited to Windows/Linux and resets with the player page', () {
    final entry = settingsCatalog.singleWhere((entry) => entry.id == 'standalone_mpv_window');
    expect(entry.section, SettingsSection.playerKernel);
    expect(entry.title, 'player_standalone_mpv_window');
    expect(entry.description, 'player_standalone_mpv_window_summary');
    expect(kernelSettings, contains(Settings.standaloneMpvWindow));
    for (final platform in TargetPlatform.values) {
      expect(
        entry.when(SettingsEnv(platform: platform)),
        platform == TargetPlatform.windows || platform == TargetPlatform.linux,
        reason: platform.name,
      );
    }
  });

  testWidgets('issue337 the visible switch saves one opt-in and leaves expert outputs alone', (tester) async {
    final h = await pumpSettings(tester, arguments: 'playerKernel', height: 2000);
    expect(
      find.ancestor(
        of: settingsRow('standalone_mpv_window'),
        matching: find.byTooltip(i18n('player_standalone_mpv_window_hint')),
      ),
      findsOneWidget,
    );
    expect(h.settings.get(Settings.standaloneMpvWindow), isFalse);
    await tapSettings(tester, settingsRow('standalone_mpv_window'));
    expect(h.settings.get(Settings.standaloneMpvWindow), isTrue);
    expect(h.settings.get(Settings.customPlayerOutput), isFalse);
    expect(h.settings.get(Settings.videoOutputDriver), 'gpu');
    expect(h.settings.get(Settings.enableCodec), isTrue);
    await tapSettings(tester, settingsRow('standalone_mpv_window'));
    expect(h.settings.get(Settings.standaloneMpvWindow), isFalse);
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows, TargetPlatform.linux}));

  test('issue337 TV single rooms follow the setting while multiview and music refuse it', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    await store.settings.set(Settings.standaloneMpvWindow, true);
    await store.settings.set(Settings.customPlayerOutput, true);
    await store.settings.set(Settings.videoOutputDriver, 'gpu-next');
    final previous = debugDefaultTargetPlatformOverride;
    addTearDown(() => debugDefaultTargetPlatformOverride = previous);
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      debugDefaultTargetPlatformOverride = platform;
      final room = tvEngineConfig(store.settings);
      expect(room.standaloneWindow, isTrue, reason: platform.name);
      expect(room.videoOutput, 'gpu-next', reason: platform.name);
      final cells = tvEngineConfig(store.settings, allowLiveRewind: false, allowStandaloneWindow: false);
      expect(cells.standaloneWindow, isFalse, reason: platform.name);
      expect(cells.videoOutput, 'libmpv', reason: platform.name);
      expect(cells.liveRewindEnabled, isFalse);
      expect(musicEngineConfig(store.settings).standaloneWindow, isFalse, reason: platform.name);
    }
  });
}
