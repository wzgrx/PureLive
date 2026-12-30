import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

import '../../support.dart';

final class _FakeRoom extends Fake implements TranslationRoomBinding {
  bool? hw = true;

  @override
  final room = LiveRoom(platform: 'twitch', roomId: 'status368', title: 'Japanese Live');

  @override
  final translationMediaInput = Object();

  @override
  final translationMediaInputChanges = const Stream<Object?>.empty();

  @override
  final VodSubtitleTrackBridge translationSubtitleSource = VodSubtitleTrackBridge();

  @override
  bool get isPlaybackPaused => false;

  @override
  Future<bool?> readHardwareVideoDecodeActive() async => hw;
}

Future<void> _seedAsrAndHyMt(Directory root) async {
  final asr = await Directory('${root.path}/${OfflineModelCatalog.senseVoiceSmallInt8.modelId}').create();
  await File('${asr.path}/.ready').create();
  await File('${asr.path}/model.int8.onnx').writeAsString('x');
  await File('${asr.path}/tokens.txt').writeAsString('a 0\n');
  final hy = await Directory('${root.path}/${OfflineModelCatalog.hyMt3_18bQ4Km.modelId}').create();
  await File('${hy.path}/.ready').create();
  await File('${hy.path}/Hy-MT3-1.8B-Q4_K_M.gguf').writeAsString('gguf');
}

Widget _wrap(TranslationHost host) => MaterialApp(
  theme: const LiveTheme().dark,
  home: Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: TranslationEngineStatusStrip(host: host, onOpenSettings: () {}),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pure_live/offline_translate');
  const prefs = TranslationPreferences(enabled: true, mode: TranslationMode.localOffline, translateVisibleChat: true);

  testWidgets('Issue #368 status strip renders distinct badges and never mislabels hardware/probing as 待配置', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var ramBytes = 8 * 1024 * 1024 * 1024;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isSupported') return true;
        if (call.method == 'listInstalled') return <String>[];
        if (call.method == 'getDeviceTelemetry') {
          return {'totalRamBytes': ramBytes, 'isArm64': true, 'hwDecoderAvailable': true};
        }
        return null;
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('status368')))!;
    final room = _FakeRoom();
    final store = (await tester.runAsync(() => LiveStore.memory(cipher: FakeCipher())))!;
    final host = TranslationHost(store: store, observeLifecycle: false, modelRootDir: root);
    addTearDown(() async {
      await tester.runAsync(() async {
        host.dispose();
        await room.translationSubtitleSource.close();
        await store.close();
        if (root.existsSync()) await root.delete(recursive: true);
      });
    });
    await tester.runAsync(() async {
      await host.ready;
      await host.attachRoom(room);
    });

    // 1. Genuinely missing models -> 待配置 + 前往配置 / 下载模型.
    await tester.runAsync(() => host.updatePreferences(prefs));
    await tester.pumpWidget(_wrap(host));
    expect(find.text('待配置'), findsOneWidget);
    expect(find.text('前往配置 / 下载模型'), findsOneWidget);

    // 2. Seed SenseVoice + Hy-MT3 WITHOUT ML Kit packs; hwdec probing -> 检测中 (no 待配置, no CTA).
    await tester.runAsync(() async {
      await _seedAsrAndHyMt(root);
      await host.offline.refresh();
      room.hw = null;
      await host.pollDeviceGuardrailsForTest();
    });
    await tester.pumpWidget(_wrap(host));
    expect(find.text('检测中'), findsOneWidget);
    expect(find.text('待配置'), findsNothing);
    expect(find.text('前往配置 / 下载模型'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // 3. Confirmed software decode -> 软解模式 (no 待配置).
    room.hw = false;
    await tester.runAsync(host.pollDeviceGuardrailsForTest);
    await tester.pumpWidget(_wrap(host));
    expect(find.text('软解模式'), findsOneWidget);
    expect(find.text('待配置'), findsNothing);

    // 4. Verified hardware decode with SenseVoice + Hy-MT3 (no ML Kit) -> 运行中 + optional ML Kit tip.
    room.hw = true;
    await tester.runAsync(host.pollDeviceGuardrailsForTest);
    await tester.pumpWidget(_wrap(host));
    expect(find.text('运行中'), findsOneWidget);
    expect(find.text('待配置'), findsNothing);
    expect(find.textContaining('Hy-MT3 独立驱动'), findsOneWidget);

    // 5. Genuine low RAM (4.2 GiB) -> 硬件受限 with real GB diagnostic (no 待配置).
    ramBytes = (4.2 * 1024 * 1024 * 1024).round();
    await tester.runAsync(host.pollDeviceGuardrailsForTest);
    await tester.pumpWidget(_wrap(host));
    expect(find.text('硬件受限'), findsOneWidget);
    expect(find.textContaining('4.2 GB'), findsOneWidget);
    expect(find.text('待配置'), findsNothing);
    // Unmount before teardown so no widget listens after host.dispose().
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
