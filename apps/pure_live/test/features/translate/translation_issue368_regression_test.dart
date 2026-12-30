import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_hymt_translator.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

import '../../support.dart';

final class _Room extends Fake implements TranslationRoomBinding {
  bool? hw = true;
  @override
  final room = LiveRoom(platform: 'twitch', roomId: '368');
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

void _worker(Map<String, Object?> init) {
  final reply = init['replyPort']! as SendPort;
  final rx = ReceivePort();
  reply.send({'type': 'control', 'port': rx.sendPort});
  Timer(const Duration(milliseconds: 200), () => reply.send({'type': 'ready'}));
  rx.listen((dynamic msg) {
    if (msg is! Map) return;
    if (msg['cmd'] == 'dispose') {
      reply.send({'type': 'disposed', 'freeOk': true});
      rx.close();
    } else {
      reply.send({'type': 'done', 'reqId': msg['reqId'], 'rc': 1, 'text': '模型译文', 'finishReason': 0});
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pure_live/offline_translate');
  const prefs = TranslationPreferences(enabled: true, mode: .localOffline, translateVisibleChat: true);
  final ram = (5.4 * 1024 * 1024 * 1024).round();
  late TranslationHost host;
  late Directory root;
  late _Room room;
  var timeout = false;
  var calls = 0;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getDeviceTelemetry') {
          if (timeout) throw PlatformException(code: 'timeout');
          return {'totalRamBytes': ram, 'isArm64': true, 'hwDecoderAvailable': true};
        }
        if (call.method == 'translate') {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return {'text': '比赛马上开始', 'sourceLang': 'en'};
        }
        return null;
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    root = await Directory.systemTemp.createTemp('issue368');
    addTearDown(() => root.delete(recursive: true));
    room = _Room();
    addTearDown(room.translationSubtitleSource.close);
    host = TranslationHost(
      store: await LiveStore.memory(cipher: FakeCipher()),
      observeLifecycle: false,
      modelRootDir: root,
      hyMtEngine: OfflineHyMtEngine.forTesting(_worker),
    );
    addTearDown(() => (host..dispose()).store.close());
    await host.ready;
    await host.attachRoom(room);
  });

  test('nominal 6 GB Android ignores a stale decoder override and retains RAM on timeout', () async {
    final settings = host.store.settings;
    await settings.set(Settings.enableCodec, true);
    await settings.set(Settings.customPlayerOutput, false);
    await settings.set(Settings.videoHardwareDecoder, 'no');
    await host.updatePreferences(prefs);
    expect(host.snapshot.state, isNot(TranslationRuntimeState.unavailable));
    expect(host.snapshot.reason, isNot(TranslationStateReason.hardwareUnsupported));
    expect(host.deviceProfile.hardwareVideoDecodeVerified, isTrue);
    timeout = true;
    await host.pollDeviceGuardrailsForTest();
    timeout = false;
    expect(host.deviceProfile.telemetryTimedOut, isTrue);
    expect(host.deviceProfile.totalRamBytes, ram);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(host.deviceProfile.telemetryTimedOut, isFalse);
  });

  for (final initial in <bool?>[null, false]) {
    test('startup hwdec=$initial recovers before periodic polling', () async {
      room.hw = initial;
      await host.updatePreferences(prefs);
      final state = initial == null ? TranslationRuntimeState.preparing : TranslationRuntimeState.degraded;
      expect(host.snapshot.state, state);
      final reason = initial == null
          ? TranslationStateReason.hwDecodeProbing
          : TranslationStateReason.softwareVideoDecode;
      expect(host.snapshot.reason, reason);
      room.hw = true;
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(host.deviceProfile.hardwareVideoDecodeVerified, isTrue);
      expect(host.snapshot.state, TranslationRuntimeState.active);
    });
  }

  test('software decoding leaves existing subtitles available', () async {
    room.hw = false;
    room.translationSubtitleSource.registerTrack(const SubtitleTrackInfo(id: 'en'), []);
    await host.updatePreferences(prefs.copyWith(inputSource: .existingSubtitleOnly, translateVisibleChat: false));
    expect(host.deviceProfile.hardwareVideoDecodeState, HardwareVideoDecodeState.software);
    expect(host.snapshot.state, TranslationRuntimeState.active);
  });

  test('playground isolates cold load, cache hits and live timing', () async {
    await host.updatePreferences(prefs);
    const sample = 'This match starts in a minute';
    expect((await host.quickTranslate(sample)).ok, isTrue);
    expect((await host.quickTranslate(sample)).latencyMs, 0);
    expect((await host.quickTranslate('The players are taking their seats')).latencyMs, greaterThan(0));
    expect(calls, 2);
    expect(host.lastQuickTranslateLoadMs, 0);
    final dir = await Directory('${root.path}/${OfflineModelCatalog.hyMt3_18bQ4Km.modelId}').create();
    await File('${dir.path}/.ready').create();
    await File('${dir.path}/Hy-MT3-1.8B-Q4_K_M.gguf').writeAsString('fixture');
    final cold = await host.quickTranslate('The next round begins soon');
    expect(cold.translated, '模型译文');
    expect(host.lastQuickTranslateLoadMs, greaterThanOrEqualTo(200));
    expect(cold.latencyMs, lessThan(host.lastQuickTranslateLoadMs!));
    expect(host.lastTranslateLatencyMs, isNull);
    expect(host.totalTranslatedCount, 0);
  });
}
