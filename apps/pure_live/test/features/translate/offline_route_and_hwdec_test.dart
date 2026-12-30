import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/platform/offline_hymt_translator.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';

class _Engine extends Fake implements PlayerEngine, HardwareDecodeStatusSource, PlaybackStatsSource {
  int reads = 0;
  @override
  Future<PlaybackStats> readStats() async => throw StateError('stats read ${++reads}');
  @override
  Future<HardwareDecodeStatus> readHardwareDecodeStatus() async => HardwareDecodeStatus.copy;
  @override
  Stream<EngineEvent> get events => const Stream.empty();
  @override
  bool get reportsFrames => false;
  @override
  Future<void> open(EngineMedia media) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> dispose() async {}
}

void _worker(Map<String, Object?> init) {
  final reply = init['replyPort']! as SendPort;
  final rx = ReceivePort();
  reply
    ..send({'type': 'control', 'port': rx.sendPort})
    ..send({'type': 'ready'});
  rx.cast<Map<Object?, Object?>>().listen((msg) {
    if (msg['cmd'] == 'dispose') Isolate.exit(reply, {'type': 'disposed', 'freeOk': true});
    final id = msg['reqId'];
    reply.send({'type': 'done', 'reqId': id, 'rc': 1, 'text': '译文', 'finishReason': 0, 'totalMs': id});
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('room prefers decoder status and counts repeated volume limits', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    final engine = _Engine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(session.dispose);
    final room = LiveRoomController(
      room: liveRoom(),
      site: FakeSite(liveRoom()),
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: false,
      store: store,
    );
    addTearDown(room.dispose);
    await room.start();
    expect(await room.readHardwareVideoDecodeActive(), isTrue);
    expect(engine.reads, 0);
    final before = room.volumeIntentRevision;
    await room.setVolume(1);
    await room.setVolume(1);
    expect(room.volumeIntentRevision, before + 2);
  });

  Future<void> checkHyMt(String target, Set<String> packs) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final root = Directory.systemTemp.createTempSync();
    addTearDown(() => root.deleteSync(recursive: true));
    final offline = TranslationOfflineController(modelRootDir: root, onChanged: () {});
    for (final spec in [OfflineModelCatalog.senseVoiceSmallInt8, OfflineModelCatalog.hyMt3_18bQ4Km]) {
      final dir = Directory('${root.path}/${spec.modelId}')..createSync();
      for (final name in ['.ready', 'tokens.txt', offline.packManager.downloadUriFor(spec).pathSegments.last]) {
        File('${dir.path}/$name').writeAsStringSync('test');
      }
    }
    const prefs = TranslationPreferences();
    expect(offline.resolveHyMtConfig(prefs, 'auto')?.threads, 1);
    final config = offline.resolveHyMtConfig(prefs, 'auto', asrRunning: false)!;
    expect(config.threads, 2);
    final engine = OfflineHyMtEngine.forTesting(_worker);
    addTearDown(engine.dispose);
    expect(await engine.ensureLoaded(config.path, threads: config.threads), isTrue);
    OnDeviceOfflineTextTranslator.clearCache();
    final tx = OnDeviceOfflineTextTranslator(hyMtEngine: engine, installedMlKitLanguages: () => packs);
    const channel = MethodChannel('pure_live/offline_translate');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async => ++calls);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    TranslationRequest request({bool preview = false}) => TranslationRequest(
      requestId: 'r',
      epoch: const TranslationEpoch(),
      items: const [TranslationItem(id: 'a', text: 'What a wonderful day')],
      targetLanguage: target,
      isChat: !preview,
      isPreview: preview,
    );
    expect((await tx.translate(request()).single as TranslationResult).translatedText, '译文');
    expect(await tx.translate(request(preview: true)).toList(), isEmpty);
    expect((await tx.testConnection(targetLanguage: target)).ok, isTrue);
    expect(engine.lastTotalMs, 2, reason: 'The worker echoes the request number for chat and then the health probe');
    expect(calls, 0);
  }

  test('idle Android ASR leaves both threads for Hy-MT3 without ML Kit', () => checkHyMt('zh', {}));
  test('Android auto to English uses Hy-MT3 for chat and probe without packs', () => checkHyMt('en', {}));
  test('Android auto to English uses Hy-MT3 for chat and probe with English only', () => checkHyMt('en', {'en'}));
}
