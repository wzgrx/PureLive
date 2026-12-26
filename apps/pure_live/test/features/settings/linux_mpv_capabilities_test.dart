import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_editors.dart';

import '../../support.dart';
import 'settings_harness.dart';

void main() {
  setUpAll(loadStrings);
  test('issue300 Linux video choices contain only the effective embedded outputs', () {
    expect(mpvOptionsFor(MpvOptionKind.video, TargetPlatform.linux), ['libmpv', 'null']);
  });
  test('issue300 effective Linux video label matches the actual engine policy', () {
    const config = MpvEngineConfig(platform: MpvPlatform.linux, customOutput: true, videoOutputDriver: 'gpu-next');
    expect(effectiveMpvOption(MpvOptionKind.video, 'gpu-next', TargetPlatform.linux), config.videoOutput);
  });
  test('issue300 embedded Linux choices do not remove other platforms external outputs', () {
    expect(mpvOptionsFor(MpvOptionKind.video, TargetPlatform.windows), containsAll(['gpu', 'gpu-next', 'direct3d']));
    expect(mpvOptionsFor(MpvOptionKind.video, TargetPlatform.android), containsAll(['gpu', 'mediacodec_embed']));
    expect(mpvOptionsFor(MpvOptionKind.video, TargetPlatform.macOS), containsAll(['gpu', 'gpu-next']));
  });
  testWidgets('issue300 embedded Linux output explains the actual value without replacing a saved GPU preference', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final h = await pumpSettings(
      tester,
      arguments: 'playerKernel',
      seed: (settings) async {
        await settings.set(Settings.customPlayerOutput, true);
        await settings.set(Settings.videoOutputDriver, 'gpu-next');
      },
    );
    await expandSettingsAdvanced(tester, 'settings-advanced-playback');
    expect(
      find.descendant(
        of: settingsRow('video_output'),
        matching: find.text(mpvOptionName('libmpv', kind: MpvOptionKind.video)),
      ),
      findsOneWidget,
    );
    expect(h.settings.get(Settings.videoOutputDriver), 'gpu-next');
    await tapSettings(tester, settingsRow('video_output'));
    expect(find.byKey(const ValueKey('settings-mpv-option-libmpv')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-mpv-option-null')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-mpv-option-gpu')), findsNothing);
    expect(find.byKey(const ValueKey('settings-mpv-option-gpu-next')), findsNothing);
    expect(find.byKey(const ValueKey('settings-mpv-embedded-output')), findsOneWidget);
    expect(h.settings.get(Settings.videoOutputDriver), 'gpu-next');
    expect(tester.takeException(), isNull);
  });
  test('issue300 a known compiled table without Vulkan retains hardware auto-copy', () {
    final capabilities = MpvHardwareCapabilities.known(const {'vaapi', 'vdpau', 'cuda'});
    for (final selected in ['vulkan', 'vulkan-copy']) {
      final config = MpvEngineConfig(platform: MpvPlatform.linux, customOutput: true, hardwareDecoder: selected);
      expect(config.hwdecFor(software: false, capabilities: capabilities), 'auto-copy', reason: selected);
      expect(config.hwdecFor(software: true, capabilities: capabilities), 'no');
    }
  });

  test('issue300 Linux options exclude only a proven absent Vulkan family', () {
    final capabilities = MpvHardwareCapabilities.known(const {'vaapi', 'vdpau', 'cuda'});
    final choices = mpvOptionsFor(MpvOptionKind.decoder, TargetPlatform.linux, capabilities: capabilities);
    expect(choices, isNot(contains('vulkan')));
    expect(choices, isNot(contains('vulkan-copy')));
    expect(choices, containsAll(['auto-copy', 'vaapi-copy', 'vdpau-copy', 'nvdec-copy']));
  });

  test('issue300 unknown and Vulkan-capable custom libraries and other platforms remain legal', () {
    for (final capabilities in [
      const MpvHardwareCapabilities.unknown(),
      MpvHardwareCapabilities.known(const {'vulkan'}),
    ]) {
      const config = MpvEngineConfig(platform: MpvPlatform.linux, customOutput: true, hardwareDecoder: 'vulkan');
      expect(config.hwdecFor(software: false, capabilities: capabilities), 'vulkan-copy');
      expect(
        mpvOptionsFor(MpvOptionKind.decoder, TargetPlatform.linux, capabilities: capabilities),
        containsAll(['vulkan', 'vulkan-copy']),
      );
    }
    final known = MpvHardwareCapabilities.known(const {'vaapi'});
    const windows = MpvEngineConfig(platform: MpvPlatform.windows, customOutput: true, hardwareDecoder: 'vulkan');
    expect(windows.hwdecFor(software: false, capabilities: known), 'vulkan');
    expect(mpvOptionsFor(MpvOptionKind.decoder, TargetPlatform.windows, capabilities: known), contains('vulkan'));
  });

  test('issue300 a finite table is known while malformed native introspection stays unknown', () {
    final types = enumerateMpvHardwareDevices(
      next: (previous) => previous < 3 ? previous + 1 : 0,
      name: (type) => ['vaapi', 'vdpau', 'cuda'][type - 1],
    );
    expect(types.deviceTypes, {'vaapi', 'vdpau', 'cuda'});
    expect(enumerateMpvHardwareDevices(next: (_) => 1, name: (_) => 'vaapi').deviceTypes, isNull);
    expect(enumerateMpvHardwareDevices(next: (_) => -1, name: (_) => 'vaapi').deviceTypes, isNull);
    expect(enumerateMpvHardwareDevices(next: (_) => 1, name: (_) => null).deviceTypes, isNull);
    expect(
      enumerateMpvHardwareDevices(next: (_) => throw StateError('unavailable'), name: (_) => 'vulkan').deviceTypes,
      isNull,
    );
  });

  testWidgets('issue300 live library metadata updates the settings and preserves a saved Vulkan choice', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final metadata = StreamController<MpvHardwareCapabilities>.broadcast();
    final h = await pumpSettings(
      tester,
      arguments: 'playerKernel',
      seed: (settings) async {
        await settings.set(Settings.customPlayerOutput, true);
        await settings.set(Settings.videoHardwareDecoder, 'vulkan');
      },
      overrides: [mpvHardwareCapabilitiesProvider.overrideWith((ref) => metadata.stream)],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await metadata.close();
    });
    await expandSettingsAdvanced(tester, 'settings-advanced-playback');
    await tapSettings(tester, settingsRow('hardware_decoder'));
    expect(find.byKey(const ValueKey('settings-mpv-option-vulkan')), findsOneWidget);
    metadata.add(MpvHardwareCapabilities.known(const {'vaapi', 'vdpau', 'cuda'}));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-mpv-option-vulkan')), findsNothing);
    expect(find.byKey(const ValueKey('settings-mpv-option-vulkan-copy')), findsNothing);
    expect(find.byKey(const ValueKey('settings-mpv-vulkan-unavailable')), findsOneWidget);
    expect(h.settings.get(Settings.videoHardwareDecoder), 'vulkan');
    metadata.add(MpvHardwareCapabilities.known(const {'vulkan', 'vaapi'}));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-mpv-option-vulkan')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-mpv-vulkan-unavailable')), findsNothing);
    metadata.add(const MpvHardwareCapabilities.unknown());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-mpv-option-vulkan')), findsOneWidget);
    expect(h.settings.get(Settings.videoHardwareDecoder), 'vulkan');
    expect(tester.takeException(), isNull);
  });

  testWidgets('issue300 unavailable-library explanation wraps on a narrow large-text page', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final h = await pumpSettings(
      tester,
      width: 320,
      height: 640,
      textScale: 2,
      page: const MpvOptionPage(kind: MpvOptionKind.decoder, title: '硬件解码器'),
      seed: (settings) async {
        await settings.set(Settings.videoHardwareDecoder, 'vulkan-copy');
      },
      overrides: [
        mpvHardwareCapabilitiesProvider.overrideWith(
          (ref) => Stream.value(MpvHardwareCapabilities.known(const {'vaapi'})),
        ),
      ],
    );
    expect(find.byKey(const ValueKey('settings-mpv-vulkan-unavailable')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-mpv-option-vulkan-copy')), findsNothing);
    expect(h.settings.get(Settings.videoHardwareDecoder), 'vulkan-copy');
    expect(tester.takeException(), isNull);
  });
}
