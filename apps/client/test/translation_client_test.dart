import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra/device_cipher.dart';
import 'package:astra/translation_host.dart';
import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/recordings.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_presentation/astra_presentation.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

final class _DelayedVault extends SealedStore {
  _DelayedVault(RoomStore store, DeviceCipher cipher) : super(store, cipher);

  final started = Completer<void>();
  final release = Completer<void>();
  int reads = 0;

  @override
  Future<String?> read(String purpose) async {
    if (!started.isCompleted) {
      started.complete();
      await release.future;
    }
    reads++;
    return super.read(purpose);
  }
}

final class _RecordingSpyHttpClient implements TranslationHttpClient {
  final List<Uri> requestedUris = [];

  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async {
    requestedUris.add(uri);
    return const TranslationHttpResponse(statusCode: 500, body: 'spy');
  }

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    Json body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async {
    requestedUris.add(uri);
    return const TranslationHttpResponse(statusCode: 500, body: 'spy');
  }

  @override
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required String contentType,
    required Uint8List fileBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async {
    requestedUris.add(uri);
    return const TranslationHttpResponse(statusCode: 200, body: '{"text":""}');
  }
}

final class _FakeAndroidMetricsDecoder implements MediaMetrics {
  _FakeAndroidMetricsDecoder(this.hardwareValue, {this.onRead});
  final void Function()? onRead;
  final String hardwareValue;

  @override
  Future<VideoMetrics?> metrics() async {
    onRead?.call();
    return VideoMetrics(engine: 'Android · Media3', hardware: hardwareValue);
  }

  @override
  Future<void> open(Line line) async {}

  @override
  Future<void> get rendered => Future.value();

  @override
  Stream<Failure> get failures => const Stream.empty();

  @override
  Future<void> pause(bool paused) async {}

  @override
  Future<void> volume(double percent) async {}

  @override
  Future<void> close() async {}
}

final class _FailingPrefLibrary implements Library {
  _FailingPrefLibrary(this._inner);
  final Library _inner;
  int _failAt = 0;
  int _setCount = 0;

  void armFailAt(int writeIndex) {
    _setCount = 0;
    _failAt = writeIndex;
  }

  @override
  Object? preference(String key) => _inner.preference(key);

  @override
  void setPreference(String key, Object? value) {
    if (_failAt > 0) {
      _setCount++;
      if (_setCount == _failAt) {
        _failAt = 0;
        throw StateError('simulated preference write failure');
      }
    }
    _inner.setPreference(key, value);
  }

  @override
  List<Room> get favorites => _inner.favorites;

  @override
  List<Room> get history => _inner.history;

  @override
  bool follows(RoomId id) => _inner.follows(id);

  @override
  void clearHistory() => _inner.clearHistory();

  @override
  String note(RoomId id) => _inner.note(id);

  @override
  List<Room> related(RoomId id) => _inner.related(id);

  @override
  void noSuchMethod(Invocation invocation) {}
}

Future<void> _waitForJob(
  ClientTranslationHost host,
  String id,
  RecordingSubtitlePhase phase,
) async {
  bool ready() => host.recordingSubtitleJob(id)?.phase == phase;
  if (ready()) return;
  await host.changes
      .firstWhere((_) => ready())
      .timeout(
        const Duration(seconds: 10),
        onTimeout: () => fail(
          'Expected $id to reach $phase, got ${host.recordingSubtitleJob(id)?.phase}',
        ),
      );
}

void main() {
  group('ClientTranslationHost assembly, P0/P1 invariants & circuit breakers', () {
    late Directory tempDir;
    late Directory recDir;
    late RoomStore store;
    late SealedTranslationSecretStore secrets;
    late Recorder recorder;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('purelive_tr_client_');
      recDir = Directory('${tempDir.path}/recordings')
        ..createSync(recursive: true);
      store = RoomStore.open('${tempDir.path}/rooms.db');
      final vault = SealedStore(store, DeviceCipher(tempDir));
      secrets = SealedTranslationSecretStore(vault);
      final archive = DiskArchive(recDir);
      recorder = Recorder(
        Catalog(const [DirectSource()]),
        store,
        archive,
        const {},
        owner: true,
      );
    });

    tearDown(() async {
      store.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('dispose drains the full configuration snapshot before database close', () async {
      final vault = _DelayedVault(store, DeviceCipher(tempDir));
      final host = ClientTranslationHost(
        store: store,
        secrets: SealedTranslationSecretStore(vault),
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
      );
      expect(host.maskedApiKey, isNotEmpty);
      await vault.started.future;
      var closed = false;
      final drain = host.dispose();
      expect(host.dispose(), same(drain));
      final finished = drain.then((_) => closed = true);
      await Future<void>.value();
      expect(closed, isFalse);
      vault.release.complete();
      await finished;
      expect(vault.reads, greaterThanOrEqualTo(2));
    });

    test('wall revokes before probing another source and mute cancels a pending handoff', () async {
      final host = ClientTranslationHost(
        store: store, secrets: secrets, recorder: recorder,
        dataDirectory: tempDir, recordingDirectory: recDir,
        deviceRamGbOverride: 8, isArm64Override: true,
      );
      addTearDown(host.dispose);
      await host.setSessionEnabled(true);
      final rooms = [
        Room(RoomId('direct', 'a'), name: 'A', title: 'First'),
        Room(RoomId('direct', 'b'), name: 'B', title: 'Second'),
      ];
      var probes = 0;
      final decoders = [
        _FakeAndroidMetricsDecoder('software'),
        _FakeAndroidMetricsDecoder('software', onRead: () { probes++; }),
      ];
      void select(int? slot) => host.updateMultiViewLease(
        soundSlot: slot, visibleRooms: rooms, visibleDecoders: decoders, mixAudio: false,
      );
      final acquired = host.changes.firstWhere((_) => host.activeMultiViewLeaseSlot == 0);
      select(0);
      await acquired.timeout(const Duration(seconds: 3));
      final original = host.activeMultiViewLease;
      select(0);
      await Future<void>.delayed(Duration.zero);
      expect(host.activeMultiViewLease, same(original));
      select(1);
      expect(host.activeMultiViewLeaseSlot, isNull);
      expect(host.activeCaptionBinding, isNull);
      select(null);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(host.activeMultiViewLease, isNull);
      expect(probes, 0);
    });

    test('same decoder keeps captions for title changes but retires the previous programme', () async {
      final host = ClientTranslationHost(
        store: store, secrets: secrets, recorder: recorder,
        dataDirectory: tempDir, recordingDirectory: recDir,
        deviceRamGbOverride: 8, isArm64Override: true,
      );
      addTearDown(host.dispose);
      await host.setSessionEnabled(true);
      final decoder = _FakeAndroidMetricsDecoder('software');
      final id = RoomId('twitch', 'studio');
      void select(String show, String title) => host.updateMultiViewLease(
        soundSlot: 0, mixAudio: false, visibleDecoders: [decoder],
        visibleRooms: [
          Room(id, name: 'Studio', title: title,
              status: Broadcast.live, broadcastId: show),
        ],
      );
      Future<void> granted() => host.changes
          .firstWhere((_) => host.activeMultiViewLeaseSlot == 0)
          .timeout(const Duration(seconds: 3));
      final first = granted();
      select('101', 'Opening');
      await first;
      final old = host.activeMultiViewLease!;
      select('101', 'Updated title');
      await Future<void>.delayed(Duration.zero);
      expect(host.activeMultiViewLease, same(old));
      select('102', 'Next show');
      expect(host.activeMultiViewLeaseSlot, isNull);
      expect(host.activeCaptionBinding, isNull);
      await granted();
      final next = host.activeMultiViewLease!;
      expect(next.roomId, old.roomId);
      expect(next.inputGeneration, greaterThan(old.inputGeneration));
      expect(next.leaseGeneration, greaterThan(old.leaseGeneration));
    });

    test('R2 lazy startup (P1-6), P0-2 Standard disables restored localOffline, and P0-1 isolates DeepL vs speech credentials', () async {
      // Pre-seed enabled localOffline preference (simulating restored PureLive AI backup).
      const TranslationPreferences(
        enabled: true,
        mode: TranslationMode.localOffline,
      ).saveToLibrary(store);

      final host = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        deviceRamGbOverride: 8,
      );
      addTearDown(host.dispose);

      // P0-2: Standard flavor MUST force enabled == false when restoring localOffline!
      expect(host.preferences.enabled, isFalse);
      expect(host.preferences.mode, TranslationMode.cloudByok);
      // P1-6: Default/restored OFF host performs ZERO runtime allocation!
      expect(host.isRuntimeInitialized, isFalse);
      expect(host.snapshot.state, TranslationRuntimeState.off);
      expect(host.snapshot.authorization.anyActive, isFalse);

      // P0-1: Selecting DeepL and saving API key preserves DeepL and disables speech.
      await host.saveCloudConfig(
        providerId: 'deepl',
        textModel: 'deepl-api',
        speechProviderId: 'none',
        speechModel: '',
        apiKey: 'deepl-secret-key-9999:fx',
        customEndpoint: 'https://api-free.deepl.com/v2',
      );
      expect(host.cloudTextProviderId, 'deepl');
      expect(host.cloudSpeechProviderId, 'none');
      expect(host.recordingCapabilities.supportsSpeech, isFalse);
      expect(host.recordingCapabilities.supportsRecordingSrt, isFalse);
      expect(await secrets.readApiKey('deepl'), 'deepl-secret-key-9999:fx');
      expect(await secrets.readApiKey('openai-compatible'), isNull);
      expect(await secrets.readApiKey('speech_openai-compatible'), isNull);

      // P0-1: Separate speech provider key stays strictly isolated from DeepL.
      await host.saveCloudConfig(
        providerId: 'deepl',
        textModel: 'deepl-api',
        speechProviderId: 'openai-compatible',
        speechModel: 'whisper-1',
        speechApiKey: 'sk-speech-only-8888',
        speechEndpoint: 'https://speech.example.com/v1',
      );
      expect(host.cloudTextProviderId, 'deepl');
      expect(host.cloudSpeechProviderId, 'openai-compatible');
      expect(await secrets.readApiKey('deepl'), 'deepl-secret-key-9999:fx');
      expect(
        await secrets.readApiKey('speech_openai-compatible'),
        'sk-speech-only-8888',
      );
      expect(host.maskedApiKey, isNot(contains('secret-key')));
      expect(host.maskedApiKey, isNot(contains('speech-only')));
      // R7: Secrets never written into portable preferences JSON.
      final portable = TranslationPreferences.fromLibrary(store)
          .toPortableJson();
      expect(portable.toString(), isNot(contains('deepl-secret')));
      expect(portable.toString(), isNot(contains('sk-speech-only')));
    });

    test('local heat pauses running and resuming jobs at a saved checkpoint', () async {
      const TranslationPreferences(
        enabled: false,
        mode: TranslationMode.localOffline,
      ).saveToLibrary(store);
      final file = File.fromUri(recDir.uri.resolve('hot.mp4'))..writeAsBytesSync([1, 2, 3]);
      final captured = CapturedFile('hot.mp4', 'Host', 'direct:test',
          DateTime.now(), file.lengthSync());
      var level = ThermalSeverity.nominal;
      final readings = StreamController<ThermalSeverity>.broadcast(sync: true);
      addTearDown(readings.close);
      var calls = 0;
      final saved = Completer<void>();
      final interrupted = Completer<void>();
      const cue = RecordingSubtitleCue(
        startUs: RecordTimeUs(0), endUs: RecordTimeUs(1000000), sourceText: 'first',
      );
      final host = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.pureLiveAi,
        thermalEvents: () async* {
          yield level;
          yield* readings.stream;
        },
        recordingPostProcessor: ({
          required mediaFile, required resumeFrom, required isInterrupted,
          required registerCancel, required onCheckpoint,
        }) async {
          if (++calls == 1) {
            registerCancel(() {
              if (!interrupted.isCompleted) interrupted.complete();
            });
            await onCheckpoint(const RecordingSubtitleCheckpoint(
              recordingId: 'hot.mp4', completedUpToUs: RecordTimeUs(1000000),
              completedCueCount: 1,
            ), 0.5, completedCues: const [cue]);
            saved.complete();
            await interrupted.future;
            expect(isInterrupted(), isTrue);
            return const <RecordingSubtitleCue>[];
          }
          expect(resumeFrom?.completedUpToUs.us, 1000000);
          return const [RecordingSubtitleCue(
            startUs: RecordTimeUs(1000000), endUs: RecordTimeUs(2000000),
            sourceText: 'second',
          )];
        },
      );
      addTearDown(host.dispose);
      expect(readings.hasListener, isFalse);
      await host.startRecordingSubtitleJob(captured, const RecordingSubtitleExportOptions(
        targetLanguage: 'zh-CN', exportBilingual: false, exportOriginalOnly: true,
        exportTargetOnly: false, preferFastLogReuse: false,
      ));
      await saved.future.timeout(const Duration(seconds: 10));
      readings.add(level = ThermalSeverity.serious);
      await _waitForJob(host, captured.id, RecordingSubtitlePhase.paused);
      expect(host.recordingSubtitleJob(captured.id)?.errorMessage, contains('温度'));
      await host.resumeRecordingSubtitleJob(captured.id);
      await _waitForJob(host, captured.id, RecordingSubtitlePhase.paused);
      expect(calls, 1);
      level = ThermalSeverity.nominal;
      readings.add(level);
      await host.resumeRecordingSubtitleJob(captured.id);
      await _waitForJob(host, captured.id, RecordingSubtitlePhase.completed);
      expect(calls, 2);
      expect(await File.fromUri(recDir.uri.resolve('hot.original.srt')).readAsString(),
          allOf(contains('first'), contains('second')));
    });

    test('P1-2/3/4 real RecordingSubtitleExporter execution, preemption with checkpoint, auto-drain on recording finish, and P1-27 conservative hardware admission', () async {
      // Create real dummy media file on disk so RecordingSubtitleExporter validates it.
      final mediaFile = File('${recDir.path}/clip1.mp4')
        ..writeAsBytesSync([0, 1, 2, 3]);
      final gate = Completer<void>();
      final checkpointSaved = Completer<void>();
      var runs = 0;

      final host = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.pureLiveAi,
        // P1-27: No override -> unknown RAM/ABI must conservatively deny admission.
        recordingPostProcessor:
            ({
              required File mediaFile,
              required RecordingSubtitleCheckpoint? resumeFrom,
              required bool Function() isInterrupted,
              required void Function(void Function() cancelSession)
              registerCancel,
              required Future<void> Function(
                RecordingSubtitleCheckpoint checkpoint,
                double progress, {
                List<RecordingSubtitleCue> completedCues,
              })
              onCheckpoint,
            }) async {
              runs++;
              await onCheckpoint(
                const RecordingSubtitleCheckpoint(
                  recordingId: 'clip1.mp4',
                  completedUpToUs: RecordTimeUs(5000000),
                  completedCueCount: 1,
                ),
                0.5,
                completedCues: const [
                  RecordingSubtitleCue(
                    startUs: RecordTimeUs(0),
                    endUs: RecordTimeUs(3000000),
                    sourceText: 'Hello world',
                    translatedText: '你好世界',
                  ),
                ],
              );
              if (runs == 1) {
                checkpointSaved.complete();
                await gate.future;
                if (isInterrupted()) return const [];
              }
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(0),
                  endUs: RecordTimeUs(3000000),
                  sourceText: 'Hello world',
                  translatedText: '你好世界',
                ),
              ];
            },
      );
      addTearDown(host.dispose);

      // P1-27: Conservative default admission when RAM/ABI unverified.
      expect(host.hardwareAdmitted, isFalse);

      // Backgrounding, screen lock, DLNA cast circuit breakers when enabled.
      await host.setSessionEnabled(true);
      expect(host.isRuntimeInitialized, isTrue);
      final roomA = Room(RoomId('direct', 'a'), name: 'HostA', title: 'A');
      final roomB = Room(RoomId('direct', 'b'), name: 'HostB', title: 'B');
      host.attachRoom(roomA);
      await Future<void>.delayed(Duration.zero);

      host.notifyAppBackgrounded(true);
      await Future<void>.delayed(Duration.zero);
      expect(host.snapshot.state, TranslationRuntimeState.suspended);
      expect(host.snapshot.reason, TranslationStateReason.backgrounded);
      host.notifyAppBackgrounded(false);
      await Future<void>.delayed(Duration.zero);

      host.notifyScreenLocked(true);
      await Future<void>.delayed(Duration.zero);
      expect(host.snapshot.state, TranslationRuntimeState.suspended);
      expect(host.snapshot.reason, TranslationStateReason.screenLocked);
      host.notifyScreenLocked(false);
      await Future<void>.delayed(Duration.zero);

      host.notifyUnsupportedPlayback(true);
      await Future<void>.delayed(Duration.zero);
      expect(
        host.snapshot.reason,
        TranslationStateReason.standaloneOrCastNoAudio,
      );
      host.notifyUnsupportedPlayback(false);
      await Future<void>.delayed(Duration.zero);

      // P1-2/3: Real RecordingSubtitleExporter runs, gets preempted with checkpoint,
      // and automatically drains & writes real .srt when recording finishes!
      final captured = CapturedFile(
        'clip1.mp4',
        'HostA',
        'direct:a',
        DateTime.now(),
        mediaFile.lengthSync(),
      );
      await host.startRecordingSubtitleJob(
        captured,
        const RecordingSubtitleExportOptions(
          targetLanguage: 'zh-CN',
          exportBilingual: true,
          exportTargetOnly: false,
          exportOriginalOnly: false,
          preferFastLogReuse: false,
        ),
      );
      await _waitForJob(host, 'clip1.mp4', RecordingSubtitlePhase.running);
      expect(
        host.recordingSubtitleJob('clip1.mp4')?.phase,
        RecordingSubtitlePhase.running,
      );

      await checkpointSaved.future.timeout(const Duration(seconds: 10));
      // Feed the real recorder event through its subscription before continuing.
      final clip = Object();
      final started = recorder.changes.first;
      expect(recorder.trackMirror(clip, () async {}), isTrue);
      await started;
      gate.complete();
      await _waitForJob(host, 'clip1.mp4', RecordingSubtitlePhase.preempted);
      expect(
        host.recordingSubtitleJob('clip1.mp4')?.phase,
        RecordingSubtitlePhase.preempted,
      );
      expect(host.recordingSubtitleJob('clip1.mp4')?.checkpoint, isNotNull);

      // Finishing another capture must not resume the export over a mirror writer.
      host.notifyRecordingActive(true);
      host.notifyRecordingActive(false);
      expect(host.recordingSubtitleJob('clip1.mp4')?.phase, RecordingSubtitlePhase.preempted);
      expect(runs, 1);
      recorder.releaseMirror(clip);
      await _waitForJob(host, 'clip1.mp4', RecordingSubtitlePhase.completed);
      final finished = host.recordingSubtitleJob('clip1.mp4');
      expect(finished?.phase, RecordingSubtitlePhase.completed);
      expect(finished?.fileResults.length, 1);
      expect(finished!.fileResults.first.succeeded, isTrue);
      expect(
        await File(finished.fileResults.first.outputPath).exists(),
        isTrue,
      );

      // P1-12: Stale detachRoom for non-matching room is ignored.
      host.attachRoom(roomB);
      await Future<void>.delayed(Duration.zero);
      host.detachRoom(roomA.id.key);
      await Future<void>.delayed(Duration.zero);
      expect(host.activeListenable.value, isTrue);

      // P1-7: Disabling live translation tears down live runtime subscriptions,
      // and terminal recording jobs reset recordingJobsActiveListenable to false!
      expect(host.recordingJobsActiveListenable.value, isFalse);
      await host.setSessionEnabled(false);
      expect(host.isLiveRuntimeInitialized, isFalse);

      // P1-3: Cancel retains restartable spec so Retry restarts with a fresh jobId!
      final cancelGate = Completer<void>();
      final mediaFile2 = File('${recDir.path}/clip2.mp4')
        ..writeAsBytesSync([1, 2, 3, 4]);
      var runs2 = 0;
      final host2 = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.pureLiveAi,
        recordingPostProcessor:
            ({
              required File mediaFile,
              required RecordingSubtitleCheckpoint? resumeFrom,
              required bool Function() isInterrupted,
              required void Function(void Function() cancelSession)
              registerCancel,
              required Future<void> Function(
                RecordingSubtitleCheckpoint checkpoint,
                double progress, {
                List<RecordingSubtitleCue> completedCues,
              })
              onCheckpoint,
            }) async {
              runs2++;
              if (runs2 == 1) {
                await cancelGate.future;
                if (isInterrupted()) return const [];
              }
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(0),
                  endUs: RecordTimeUs(2000000),
                  sourceText: 'Retry ok',
                  translatedText: '重试成功',
                ),
              ];
            },
      );
      addTearDown(host2.dispose);
      final clip2 = CapturedFile(
        'clip2.mp4',
        'direct:a',
        'HostA',
        DateTime.now(),
        mediaFile2.lengthSync(),
      );
      await host2.startRecordingSubtitleJob(
        clip2,
        const RecordingSubtitleExportOptions(
          targetLanguage: 'zh-CN',
          exportBilingual: true,
          exportTargetOnly: false,
          exportOriginalOnly: false,
          preferFastLogReuse: false,
        ),
      );
      await _waitForJob(host2, 'clip2.mp4', RecordingSubtitlePhase.running);
      await host2.cancelRecordingSubtitleJob('clip2.mp4');
      cancelGate.complete();
      await _waitForJob(host2, 'clip2.mp4', RecordingSubtitlePhase.cancelled);
      expect(
        host2.recordingSubtitleJob('clip2.mp4')?.phase,
        RecordingSubtitlePhase.cancelled,
      );
      // Retry on cancelled job succeeds cleanly!
      await host2.retryRecordingSubtitleJob('clip2.mp4');
      await _waitForJob(host2, 'clip2.mp4', RecordingSubtitlePhase.completed);
      expect(
        host2.recordingSubtitleJob('clip2.mp4')?.phase,
        RecordingSubtitlePhase.completed,
      );

      // P1-16: Unpaired Companion host connect returns ok==false without erasing creds.
      await secrets.writeCompanionCredentials(
        host: 'https://paired.local:8443',
        token: 'valid-token-1234',
      );
      final res = await host2.connectCompanionHost(
        const CompanionHostView(
          id: 'https://other.local:8443',
          name: 'other.local',
          endpoint: 'https://other.local:8443',
          acceleratorSummary: 'CUDA',
          latencyMs: 5,
        ),
      );
      expect(res.ok, isFalse);
      expect(
        (await secrets.readCompanionCredentials())?.token,
        'valid-token-1234',
      );
    });

    test('r3 P0-1 default speechSharesTextCredentials=false, P1-7 OFF-state network ops have 0 recorder sub, P1-8 OFF prefs emit, P1-3 strict timeline guard', () async {
      final host = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        deviceRamGbOverride: 8,
      );
      addTearDown(host.dispose);

      // P0-1: Default speechSharesTextCredentials MUST be false even when
      // both text & speech default to openai-compatible.
      expect(host.cloudTextProviderId, 'openai-compatible');
      expect(host.cloudSpeechProviderId, 'openai-compatible');
      expect(host.cloudSpeechSharesTextCredentials, isFalse);

      // Saving only text credentials must NOT enable speech sharing or leak text key into speech.
      await host.saveCloudConfig(
        providerId: 'openai-compatible',
        textModel: 'gpt-4o-mini',
        speechProviderId: 'openai-compatible',
        speechModel: 'whisper-1',
        apiKey: 'sk-text-only-1111',
        customEndpoint: 'https://text-only.example.com/v1',
      );
      expect(host.cloudSpeechSharesTextCredentials, isFalse);
      expect(
        await secrets.readApiKey('openai-compatible'),
        'sk-text-only-1111',
      );
      expect(await secrets.readApiKey('speech_openai-compatible'), isNull);

      // Restoring a fresh host without explicit opt-in preserves speechSharesTextCredentials == false.
      final restored = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        deviceRamGbOverride: 8,
      );
      addTearDown(restored.dispose);
      expect(restored.cloudSpeechSharesTextCredentials, isFalse);

      // P1-7: Calling testConnection() / scanCompanionHosts() while OFF MUST NOT
      // attach recorder subscriptions or live runtime.
      expect(restored.isLiveRuntimeInitialized, isFalse);
      expect(restored.hasActiveRecorderSubscription, isFalse);
      final probe = await restored.testConnection();
      expect(probe.ok, isFalse);
      expect(restored.isLiveRuntimeInitialized, isFalse);
      expect(restored.hasActiveRecorderSubscription, isFalse);

      // P1-8: Updating preferences while already OFF MUST still emit on changes.
      var changeEvents = 0;
      final sub = restored.changes.listen((_) => changeEvents++);
      addTearDown(sub.cancel);
      restored.updatePreferences(
        restored.preferences.copyWith(targetLanguage: 'en-US'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(changeEvents, greaterThan(0));
      expect(restored.preferences.targetLanguage, 'en-US');

      // P1-3: Incomplete .timeline.json (missing finalized:true / hasValidRemuxMapping:true)
      // MUST be rejected cleanly instead of triggering fast-mode reuse!
      final mediaFile = File('${recDir.path}/clip3.mp4')
        ..writeAsBytesSync([9, 8, 7, 6]);
      File('${recDir.path}/clip3.mp4.timeline.json').writeAsStringSync(
        '{"attemptId":"att-1","finalDurationUs":5000000,"finalized":false,"hasValidRemuxMapping":true,"segments":[]}',
      );
      var fallbackCalled = false;
      final timelineHost = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.pureLiveAi,
        deviceRamGbOverride: 8,
        recordingPostProcessor:
            ({
              required File mediaFile,
              required RecordingSubtitleCheckpoint? resumeFrom,
              required bool Function() isInterrupted,
              required void Function(void Function() cancelSession)
              registerCancel,
              required Future<void> Function(
                RecordingSubtitleCheckpoint checkpoint,
                double progress, {
                List<RecordingSubtitleCue> completedCues,
              })
              onCheckpoint,
            }) async {
              fallbackCalled = true;
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(0),
                  endUs: RecordTimeUs(2000000),
                  sourceText: 'Fallback ASR',
                  translatedText: '离线回退识别',
                ),
              ];
            },
      );
      addTearDown(timelineHost.dispose);

      await timelineHost.startRecordingSubtitleJob(
        CapturedFile(
          'clip3.mp4',
          'direct:a',
          'HostA',
          DateTime.now(),
          mediaFile.lengthSync(),
        ),
        const RecordingSubtitleExportOptions(
          targetLanguage: 'zh-CN',
          exportBilingual: true,
          exportTargetOnly: false,
          exportOriginalOnly: false,
          preferFastLogReuse: true,
        ),
      );
      await _waitForJob(
        timelineHost,
        'clip3.mp4',
        RecordingSubtitlePhase.completed,
      );
      expect(fallbackCalled, isTrue);
      expect(
        timelineHost.recordingSubtitleJob('clip3.mp4')?.phase,
        RecordingSubtitlePhase.completed,
      );
    });

    test('r4 P0-1 frozen recording mode snapshot, P1-1 cloud config pref rollback, P1-3 retry recorder sub, P1-4 cloud budget guard, P1-5 MediaMetrics Android hwdec, P1-6 strict model SHA verification', () async {
      // P0-1: Recording job queued in Companion mode MUST NOT switch to paid BYOK
      // when live preferences later change to cloudByok!
      final spyHttp = _RecordingSpyHttpClient();
      final mediaFile = File('${recDir.path}/clip_p01.mp4')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final p01Host = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        httpClient: spyHttp,
        deviceRamGbOverride: 8,
      );
      addTearDown(p01Host.dispose);

      p01Host.updatePreferences(
        p01Host.preferences.copyWith(mode: TranslationMode.companion),
      );
      // Active recording queues the job before it runs.
      p01Host.notifyRecordingActive(true);
      await p01Host.startRecordingSubtitleJob(
        CapturedFile(
          'clip_p01.mp4',
          'direct:a',
          'HostA',
          DateTime.now(),
          mediaFile.lengthSync(),
        ),
        const RecordingSubtitleExportOptions(
          targetLanguage: 'zh-CN',
          exportBilingual: true,
          exportTargetOnly: false,
          exportOriginalOnly: false,
          preferFastLogReuse: false,
        ),
      );
      expect(
        p01Host.recordingSubtitleJob('clip_p01.mp4')?.phase,
        RecordingSubtitlePhase.queued,
      );

      // User switches live mode to paid BYOK, configures cloud keys, AND even pairs a
      // new Companion host AFTER submitting the job!
      await secrets.writeCompanionCredentials(
        host: 'https://newly-paired.example.invalid:8443',
        token: 'new-pair-token-9999',
      );
      await p01Host.saveCloudConfig(
        providerId: 'openai-compatible',
        textModel: 'gpt-4o-mini',
        speechProviderId: 'openai-compatible',
        speechModel: 'whisper-1',
        speechSharesTextCredentials: true,
        apiKey: 'sk-paid-cloud-secret-9999',
        customEndpoint: 'https://paid-cloud.example.invalid/v1',
      );
      p01Host.updatePreferences(
        p01Host.preferences.copyWith(mode: TranslationMode.cloudByok),
      );

      // Recording stops -> queued job drains using its frozen empty Companion snapshot
      // (NEITHER paid BYOK NOR the newly paired Companion host is contacted!).
      p01Host.notifyRecordingActive(false);
      await _waitForJob(p01Host, 'clip_p01.mp4', RecordingSubtitlePhase.failed);
      expect(
        p01Host.recordingSubtitleJob('clip_p01.mp4')?.phase,
        RecordingSubtitlePhase.failed,
      );
      expect(spyHttp.requestedUris, isEmpty);

      // P1-3: Terminal job released _recorderSub; retryRecordingSubtitleJob re-attaches it
      // even when NO live recording is currently active!
      expect(p01Host.hasActiveRecorderSubscription, isFalse);
      final retryGate = Completer<void>();
      final retryMedia = File('${recDir.path}/clip_retry_sub.mp4')
        ..writeAsBytesSync([4, 3, 2, 1]);
      var retryRuns = 0;
      final retryHost = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        deviceRamGbOverride: 8,
        recordingPostProcessor:
            ({
              required File mediaFile,
              required RecordingSubtitleCheckpoint? resumeFrom,
              required bool Function() isInterrupted,
              required void Function(void Function() cancelSession)
              registerCancel,
              required Future<void> Function(
                RecordingSubtitleCheckpoint checkpoint,
                double progress, {
                List<RecordingSubtitleCue> completedCues,
              })
              onCheckpoint,
            }) async {
              retryRuns++;
              if (retryRuns == 1) {
                throw StateError('first attempt fails');
              }
              await retryGate.future;
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(0),
                  endUs: RecordTimeUs(2000000),
                  sourceText: 'ok',
                  translatedText: '好',
                ),
              ];
            },
      );
      addTearDown(retryHost.dispose);
      await retryHost.startRecordingSubtitleJob(
        CapturedFile(
          'clip_retry_sub.mp4',
          'direct:a',
          'HostA',
          DateTime.now(),
          retryMedia.lengthSync(),
        ),
        const RecordingSubtitleExportOptions(
          targetLanguage: 'zh-CN',
          exportBilingual: true,
          exportTargetOnly: false,
          exportOriginalOnly: false,
          preferFastLogReuse: false,
        ),
      );
      await _waitForJob(
        retryHost,
        'clip_retry_sub.mp4',
        RecordingSubtitlePhase.failed,
      );
      expect(
        retryHost.recordingSubtitleJob('clip_retry_sub.mp4')?.phase,
        RecordingSubtitlePhase.failed,
      );
      expect(retryHost.hasActiveRecorderSubscription, isFalse);
      // Retry while OFF & NOT recording -> job becomes non-terminal BEFORE _syncRecordingPreemption(),
      // so _recorderSub stays attached while the retried job runs!
      await retryHost.retryRecordingSubtitleJob('clip_retry_sub.mp4');
      expect(retryHost.hasActiveRecorderSubscription, isTrue);
      retryGate.complete();
      await _waitForJob(
        retryHost,
        'clip_retry_sub.mp4',
        RecordingSubtitlePhase.completed,
      );
      expect(
        retryHost.recordingSubtitleJob('clip_retry_sub.mp4')?.phase,
        RecordingSubtitlePhase.completed,
      );
      expect(retryHost.hasActiveRecorderSubscription, isFalse);

      // P1-4: Cloud BYOK recording job aborts immediately when dailyBudgetCents is exhausted!
      final budgetMedia = File('${recDir.path}/clip_budget.mp4')
        ..writeAsBytesSync([5, 6, 7, 8]);
      final budgetHost = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        httpClient: spyHttp,
        deviceRamGbOverride: 8,
        recordingAudioExtractor: (_, _) async {
          // Two minutes of silent PCM16 mono at 16 kHz, on every test host.
          final writer = File('${recDir.path}/pcm_fixture.dart');
          await writer.writeAsString("""
import 'dart:io';
import 'dart:typed_data';
Future<void> main() async {
  final second=Uint8List(32000);
  for (var i=0; i<120; i++) { stdout.add(second); }
  await stdout.flush();
}
""");
          final root = Platform.environment['FLUTTER_ROOT'];
          final binary = root == null
              ? 'dart'
              : '$root/bin/cache/dart-sdk/bin/dart${Platform.isWindows ? ".exe" : ""}';
          return Process.start(binary, [writer.path]);
        },
      );
      addTearDown(budgetHost.dispose);
      budgetHost.updatePreferences(
        budgetHost.preferences.copyWith(
          mode: TranslationMode.cloudByok,
          dailyBudgetCents: 1,
        ),
      );
      await budgetHost.startRecordingSubtitleJob(
        CapturedFile(
          'clip_budget.mp4',
          'direct:a',
          'HostA',
          DateTime.now(),
          budgetMedia.lengthSync(),
        ),
        const RecordingSubtitleExportOptions(
          targetLanguage: 'zh-CN',
          exportBilingual: true,
          exportTargetOnly: false,
          exportOriginalOnly: false,
          preferFastLogReuse: false,
        ),
      );
      await _waitForJob(
        budgetHost,
        'clip_budget.mp4',
        RecordingSubtitlePhase.failed,
      );
      final budgetJob = budgetHost.recordingSubtitleJob('clip_budget.mp4');
      expect(budgetJob?.phase, RecordingSubtitlePhase.failed);
      expect(budgetJob?.errorMessage, contains('预算'));
      // P1-4: Bidirectional shared TranslationBudgetGuard — live controller immediately sees recording spend!
      expect(budgetHost.sharedBudgetGuard.dailyCostCents, greaterThan(0));
      await budgetHost.setSessionEnabled(true);
      expect(
        budgetHost.snapshot.dailyCostCents,
        closeTo(budgetHost.sharedBudgetGuard.dailyCostCents, 1e-6),
      );
      await budgetHost.setSessionEnabled(false);

      // P1-1: saveCloudConfig rolls back BOTH secrets AND non-secret preferences on failure!
      final failingStore = _FailingPrefLibrary(store);
      final rollbackHost = ClientTranslationHost(
        store: failingStore,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        deviceRamGbOverride: 8,
      );
      addTearDown(rollbackHost.dispose);
      await rollbackHost.saveCloudConfig(
        providerId: 'openai-compatible',
        textModel: 'gpt-4o-mini',
        speechProviderId: 'none',
        speechModel: '',
        apiKey: 'sk-before-rollback-1111',
      );
      failingStore.armFailAt(2);
      await expectLater(
        rollbackHost.saveCloudConfig(
          providerId: 'deepl',
          textModel: 'deepl-api',
          speechProviderId: 'none',
          speechModel: '',
          apiKey: 'deepl-should-rollback-2222',
        ),
        throwsStateError,
      );
      expect(rollbackHost.cloudTextProviderId, 'openai-compatible');
      expect(rollbackHost.cloudTextModel, 'gpt-4o-mini');
      expect(
        store.preference('translationCloudTextProvider'),
        'openai-compatible',
      );
      expect(await secrets.readApiKey('deepl'), isNull);
      expect(
        await secrets.readApiKey('openai-compatible'),
        'sk-before-rollback-1111',
      );

      // P1-5: AndroidDecoder-compatible MediaMetrics decoder verifies hardware decode!
      final androidHost = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.pureLiveAi,
        deviceRamGbOverride: 8,
        isArm64Override: true,
      );
      addTearDown(androidHost.dispose);
      expect(androidHost.hardwareAdmitted, isFalse);
      await androidHost.setSessionEnabled(true);
      androidHost.attachRoom(
        Room(RoomId('direct', 'android1'), name: 'A', title: 'Android'),
        decoder: _FakeAndroidMetricsDecoder('mediacodec'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(androidHost.hardwareAdmitted, isTrue);

      // P1-6: installOfflineModelFromManifest rejects missing SHA, HTML 200, SHA mismatch,
      // and accepts exact authoritative SHA-256!
      final payload = Uint8List.fromList(
        utf8.encode('REAL_ONNX_WEIGHTS_12345'),
      );
      final goodSha = sha256.convert(payload).toString();
      String? range;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        if (req.uri.path == '/resume') {
          range = req.headers.value('range');
          req.response.headers.contentType = ContentType.binary;
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set('Content-Range',
              'bytes 4-' + (payload.length - 1).toString() + '/' + payload.length.toString());
          req.response.add(payload.sublist(4));
        } else if (req.uri.path == '/html') {
          req.response.headers.contentType = ContentType.html;
          req.response.write('<html><body>Error</body></html>');
        } else {
          req.response.headers.contentType = ContentType.binary;
          req.response.add(payload);
        }
        await req.response.close();
      });
      final baseUrl = 'http://127.0.0.1:${server.port}';
      final modelDir = Directory('${tempDir.path}/model_p16');

      // 1) Missing expected SHA -> rejected (never self-hashes!)
      expect(
        await installOfflineModelFromManifest(
          OfflineModelItem(
            id: 'm1',
            title: 'M1',
            subtitle: '$baseUrl/good',
            diskSizeMb: 1,
            ramEstimateMb: 1,
            metadataNote: '',
            phase: OfflineModelPhase.notInstalled,
          ),
          modelDir,
          allowInsecureLoopbackForTest: true,
        ),
        isFalse,
      );
      // 2) text/html 200 page -> rejected!
      expect(
        await installOfflineModelFromManifest(
          OfflineModelItem(
            id: 'm1',
            title: 'M1',
            subtitle: '$baseUrl/html',
            diskSizeMb: 1,
            ramEstimateMb: 1,
            metadataNote: '',
            phase: OfflineModelPhase.notInstalled,
          ),
          modelDir,
          expectedSha256: goodSha,
          expectedBytes: payload.length,
          allowInsecureLoopbackForTest: true,
        ),
        isFalse,
      );
      // 3) SHA mismatch -> rejected & .partial cleaned up!
      expect(
        await installOfflineModelFromManifest(
          OfflineModelItem(
            id: 'm1',
            title: 'M1',
            subtitle: '$baseUrl/good',
            diskSizeMb: 1,
            ramEstimateMb: 1,
            metadataNote: '',
            phase: OfflineModelPhase.notInstalled,
          ),
          modelDir,
          expectedSha256: '0' * 64,
          expectedBytes: payload.length,
          allowInsecureLoopbackForTest: true,
        ),
        isFalse,
      );
      // 4) Authoritative SHA match -> succeeds & commits manifest.json + .onnx!
      expect(
        await installOfflineModelFromManifest(
          OfflineModelItem(
            id: 'm1',
            title: 'M1',
            subtitle: '$baseUrl/good',
            diskSizeMb: 1,
            ramEstimateMb: 1,
            metadataNote: '',
            phase: OfflineModelPhase.notInstalled,
          ),
          modelDir,
          expectedSha256: goodSha,
          expectedBytes: payload.length,
          allowInsecureLoopbackForTest: true,
        ),
        isTrue,
      );
      expect(await File('${modelDir.path}/m1.onnx').exists(), isTrue);
      expect(await File('${modelDir.path}/manifest.json').exists(), isTrue);

      final partial = File('${modelDir.path}/resume.onnx.partial');
      await partial.writeAsBytes(payload.sublist(0, 4));
      final resumeItem = OfflineModelItem(
        id: 'resume', title: 'Resume', subtitle: '$baseUrl/resume',
        diskSizeMb: 1, ramEstimateMb: 1, metadataNote: '',
        phase: OfflineModelPhase.paused,
      );
      Future<bool> resume(OfflineModelTransfer transfer) =>
          installOfflineModelFromManifest(
            resumeItem, modelDir, transfer: transfer,
            expectedSha256: goodSha, expectedBytes: payload.length,
            allowInsecureLoopbackForTest: true,
          );
      expect(await resume(OfflineModelTransfer()..pause()), isFalse);
      expect(range, isNull);
      expect(await partial.length(), 4);
      final transfer = OfflineModelTransfer();
      expect(await resume(transfer), isTrue);
      expect(range, 'bytes=4-');
      expect(transfer.bytes, payload.length);
      expect(await File('${modelDir.path}/resume.onnx').readAsBytes(), payload);
      expect(await partial.exists(), isFalse);

      // 5) P1-6 upgrade rollback: if manifest.json rename fails while upgrading an existing
      // healthy model, the previous finalWeight MUST be restored from .bak (never deleted)!
      final upgradeDir = Directory('${tempDir.path}/model_upgrade_rollback')
        ..createSync(recursive: true);
      final oldWeight = File('${upgradeDir.path}/m2.onnx')
        ..writeAsStringSync('OLD_HEALTHY_WEIGHTS');
      // Place a directory at manifest.json so file rename -> manifest.json throws!
      Directory('${upgradeDir.path}/manifest.json').createSync();
      expect(
        await installOfflineModelFromManifest(
          OfflineModelItem(
            id: 'm2',
            title: 'M2',
            subtitle: '$baseUrl/good',
            diskSizeMb: 1,
            ramEstimateMb: 1,
            metadataNote: '',
            phase: OfflineModelPhase.ready,
          ),
          upgradeDir,
          expectedSha256: goodSha,
          expectedBytes: payload.length,
          allowInsecureLoopbackForTest: true,
        ),
        isFalse,
      );
      expect(await oldWeight.exists(), isTrue);
      expect(await oldWeight.readAsString(), 'OLD_HEALTHY_WEIGHTS');
      expect(await File('${upgradeDir.path}/m2.onnx.bak').exists(), isFalse);
      expect(
        await File('${upgradeDir.path}/m2.onnx.partial').exists(),
        isFalse,
      );

      // 6) P0-1 concurrent startRecordingSubtitleJob race for same file.id:
      // second unawaited call MUST be rejected synchronously so frozen snapshot cannot be overwritten!
      final raceSpy = _RecordingSpyHttpClient();
      final raceMedia = File('${recDir.path}/clip_race.mp4')
        ..writeAsBytesSync([7, 7, 7, 7]);
      final raceHost = ClientTranslationHost(
        store: store,
        secrets: secrets,
        recorder: recorder,
        dataDirectory: tempDir,
        recordingDirectory: recDir,
        flavor: TranslationBuildFlavor.standard,
        httpClient: raceSpy,
        deviceRamGbOverride: 8,
      );
      addTearDown(raceHost.dispose);
      await secrets.clearCompanionCredentials();
      raceHost.updatePreferences(
        raceHost.preferences.copyWith(mode: TranslationMode.companion),
      );
      raceHost.notifyRecordingActive(true);
      final raceFile = CapturedFile(
        'clip_race.mp4',
        'direct:a',
        'HostA',
        DateTime.now(),
        raceMedia.lengthSync(),
      );
      const raceOpts = RecordingSubtitleExportOptions(
        targetLanguage: 'zh-CN',
        exportBilingual: true,
        exportTargetOnly: false,
        exportOriginalOnly: false,
        preferFastLogReuse: false,
      );
      // Fire first submission (Companion, no creds) WITHOUT awaiting, then flip mode to
      // cloudByok and fire a concurrent second submission for the exact same file.id!
      final f1 = raceHost.startRecordingSubtitleJob(raceFile, raceOpts);
      raceHost.updatePreferences(
        raceHost.preferences.copyWith(mode: TranslationMode.cloudByok),
      );
      final f2 = raceHost.startRecordingSubtitleJob(raceFile, raceOpts);
      await Future.wait([f1, f2]);
      raceHost.notifyRecordingActive(false);
      await _waitForJob(
        raceHost,
        'clip_race.mp4',
        RecordingSubtitlePhase.failed,
      );
      expect(
        raceHost.recordingSubtitleJob('clip_race.mp4')?.phase,
        RecordingSubtitlePhase.failed,
      );
      expect(raceSpy.requestedUris, isEmpty);
    });
  });
}
