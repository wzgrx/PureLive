import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  group('TranslationPreferences & Defaults', () {
    test('defaults to strictly OFF with clamped offsets and 6-item AI catalog', () {
      const prefs = TranslationPreferences();
      expect(prefs.enabled, isFalse);
      expect(prefs.mode, TranslationMode.cloudByok);
      expect(prefs.inputSource, TranslationInputSource.autoPreferExisting);
      expect(prefs.displayMode, TranslationDisplayMode.bilingual);
      expect(prefs.subtitleOffsetMs, 0);
      expect(prefs.speechOffsetMs, 0);
      expect(prefs.translateSuperChat, isTrue);
      expect(prefs.translateVisibleChat, isFalse);
      expect(prefs.preferExistingSubtitles, isTrue);
      expect(prefs.offlineCatalog.length, 6);

      final ids = prefs.offlineCatalog.map((m) => m.modelId).toSet();
      expect(ids, {
        'silero-vad-v6',
        'x-asr-480ms-zh-en-punct-int8',
        'paraformer-zh-2024-03-09',
        'parakeet-tdt-110m-en-int8',
        'sensevoice-small-int8-2025',
        'hy-mt3-1.8b-q4km',
      });
      for (final m in prefs.offlineCatalog) {
        final lower = '${m.modelId} ${m.displayName}'.toLowerCase();
        expect(lower, isNot(contains('nllb')));
        expect(lower, isNot(contains('ml kit')));
      }

      final clamped = prefs.copyWith(subtitleOffsetMs: 9999, speechOffsetMs: -9999);
      expect(clamped.subtitleOffsetMs, 3000);
      expect(clamped.speechOffsetMs, -3000);
    });

    test('portable JSON round-trip preserves allowed settings and glossary only', () {
      final prefs = const TranslationPreferences().copyWith(
        enabled: true,
        targetLanguage: 'zh-TW',
        subtitleOffsetMs: 300,
        speechOffsetMs: -200,
        glossaryRevision: 3,
        glossary: const [
          GlossaryEntry(
            id: 'g1',
            sourceTerm: '草',
            targetTerm: '哈哈',
            sourceLanguage: 'ja',
            targetLanguage: 'zh-TW',
            scope: GlossaryScope.room,
            roomKey: 'youtube:abc',
          ),
        ],
        captionAnchors: const {'douyinVertical': CaptionAnchor(anchorY: 0.8)},
      );

      final portable = prefs.toPortableJson();
      final restored = TranslationPreferences.fromPortableJson(portable);
      expect(restored.enabled, isTrue);
      expect(restored.targetLanguage, 'zh-TW');
      expect(restored.subtitleOffsetMs, 300);
      expect(restored.speechOffsetMs, -200);
      expect(restored.glossaryRevision, 3);
      expect(restored.glossary.single.targetTerm, '哈哈');
      expect(restored.captionAnchors['douyinVertical']?.anchorY, 0.8);
    });
  });

  group('OfflineGuardrailSpec & ModelManifest', () {
    test('all hardware tier recommendations resolve to catalog models', () {
      final catalog = {
        for (final model in OfflineModelCatalog.allRunnableModels) model.modelId,
        for (final model in OfflineModelCatalog.desktopCompanionTextModels) model.modelId,
      };
      final recommended = {
        for (final tier in OfflinePerformanceTier.values) ...tier.recommendedAsrIds,
        for (final client in OfflineClientFormFactor.values)
          for (final tier in client.tiers) ...tier.recommendedModelIds,
      };
      expect(recommended.difference(catalog), isEmpty);
    });

    test('guardrails are read-only, require 5 GiB visible RAM, and forbid cloud fallback', () {
      const guard = OfflineGuardrailSpec();
      expect(guard.canDisable, isFalse);
      expect(guard.allowAutoSwitchToPaidCloud, isFalse);
      expect(guard.immediateThermalProtection, isTrue);
      expect(OfflineGuardrailSpec.maxSharedThreads, 2);
      expect(OfflineGuardrailSpec.targetAiMemoryBytes, 400 * 1024 * 1024);
      expect(OfflineGuardrailSpec.degradeAiMemoryBytes, 500 * 1024 * 1024);
      expect(OfflineGuardrailSpec.maxSustainedRtf, 0.7);
      expect(OfflineGuardrailSpec.rtfSustainWindow, const Duration(seconds: 30));

      const gib = 1024 * 1024 * 1024;
      expect(
        guard.isHardwareEligible(totalRamBytes: 4 * gib, isArm64: true, hardwareVideoDecodeVerified: true),
        isFalse,
      );
      expect(
        guard.isHardwareEligible(totalRamBytes: 6 * gib, isArm64: false, hardwareVideoDecodeVerified: true),
        isFalse,
      );
      expect(
        guard.isHardwareEligible(totalRamBytes: 6 * gib, isArm64: true, hardwareVideoDecodeVerified: true),
        isTrue,
      );
    });

    test('offline admission distinguishes reserved RAM, missing telemetry and decoder state', () {
      const ai = TranslationBuildFlavor.pureLiveAi;
      const gib = 1024 * 1024 * 1024;
      final eligible = evaluateOfflineHardwareAdmission(
        DeviceTranslationProfile(buildFlavor: ai, totalRamBytes: (5.4 * gib).round()),
      );
      expect(eligible.status, OfflineHardwareAdmissionStatus.eligible);
      expect(eligible.allowsLocalSpeech, isTrue);
      final low = evaluateOfflineHardwareAdmission(
        DeviceTranslationProfile(buildFlavor: ai, totalRamBytes: (4.5 * gib).round()),
      );
      expect(low.status, OfflineHardwareAdmissionStatus.ramInsufficient);
      expect(low.message, contains('4.5 GB'));
      expect(low.allowsLocalText, isFalse);
      for (final profile in const [
        DeviceTranslationProfile(buildFlavor: ai, isArm64: false, totalRamBytes: 0),
        DeviceTranslationProfile(buildFlavor: ai, totalRamBytes: 4 * gib, telemetryTimedOut: true),
      ]) {
        final admission = evaluateOfflineHardwareAdmission(profile);
        expect((admission.isHardDeviceRejection, admission.allowsLocalText), (true, false));
      }
      const cases = {
        DeviceTranslationProfile(): OfflineHardwareAdmissionStatus.buildFlavorStandard,
        DeviceTranslationProfile(buildFlavor: ai, isArm64: false): OfflineHardwareAdmissionStatus.abiUnsupported,
        DeviceTranslationProfile(buildFlavor: ai, totalRamBytes: 0):
            OfflineHardwareAdmissionStatus.telemetryUnavailable,
        DeviceTranslationProfile(buildFlavor: ai, telemetryTimedOut: true):
            OfflineHardwareAdmissionStatus.telemetryUnavailable,
        DeviceTranslationProfile(buildFlavor: ai, hardwareVideoDecodeState: .probing):
            OfflineHardwareAdmissionStatus.hwDecodeProbing,
        DeviceTranslationProfile(buildFlavor: ai, hardwareVideoDecodeVerified: false):
            OfflineHardwareAdmissionStatus.hwDecodeUnavailable,
      };
      for (final entry in cases.entries) {
        final admission = evaluateOfflineHardwareAdmission(entry.key);
        expect(admission.status, entry.value);
        expect(admission.allowsLocalSpeech, isFalse);
      }
    });

    test('offline decoder changes preserve CC and gate speech only when requested', () async {
      const mode = TranslationMode.localOffline;
      const ai = TranslationBuildFlavor.pureLiveAi;
      const prefs = TranslationPreferences(enabled: true, mode: mode, inputSource: .existingSubtitleOnly);
      const software = DeviceTranslationProfile(buildFlavor: ai, hardwareVideoDecodeState: .software);
      final session = TranslationSessionController(initialPreferences: prefs, deviceProfile: software);
      final subtitles = FakeSubtitleSource();
      final speech = FakeSpeechProvider(mode: mode);
      addTearDown(session.dispose);
      await session.configureEndpoints(
        subtitleSource: subtitles,
        textTranslator: FakeTextTranslator(mode: mode),
        speechProvider: speech,
        audioSource: FakeAudioSource(),
      );
      await session.enterRoom(roomKey: 'cc');
      expect(session.snapshot.state, TranslationRuntimeState.active);
      expect(session.snapshot.reason, TranslationStateReason.none);
      expect(subtitles.cues.hasListener, isTrue);
      final auto = prefs.copyWith(inputSource: .autoPreferExisting);
      await session.updatePreferences(auto);
      expect(session.snapshot.state, TranslationRuntimeState.active);

      final wantsSpeech = auto.copyWith(preferExistingSubtitles: false);
      await session.updatePreferences(wantsSpeech);
      expect(session.snapshot.reason, TranslationStateReason.softwareVideoDecode);
      expect(session.snapshot.state, TranslationRuntimeState.degraded);
      expect(session.snapshot.capabilities.supportsTextTranslation, isTrue);
      expect(session.snapshot.capabilities.supportsExistingSubtitles, isTrue);
      expect(session.snapshot.authorization.effectiveSuperChat, isTrue);
      session.updateDeviceProfile(const DeviceTranslationProfile(buildFlavor: ai, hardwareVideoDecodeState: .probing));
      await session.updatePreferences(wantsSpeech);
      expect(session.snapshot.state, TranslationRuntimeState.preparing);
      expect(session.snapshot.reason, TranslationStateReason.hwDecodeProbing);
      expect(session.snapshot.capabilities.supportsSpeech, isFalse);
      expect(session.snapshot.capabilities.supportsTextTranslation, isTrue);
      expect(speech.openCount, 0);

      session.updateDeviceProfile(const DeviceTranslationProfile(buildFlavor: ai, isArm64: false));
      await session.updatePreferences(prefs);
      expect(session.snapshot.state, TranslationRuntimeState.active);
      expect(session.snapshot.capabilities.supportsTextTranslation, isFalse);
      expect(session.snapshot.capabilities.supportsSourceText, isTrue);
      expect(session.snapshot.authorization.effectiveCaption, isTrue);
      expect(subtitles.cues.hasListener, isTrue);
    });

    test('peak disk calculation includes remaining download, install, workspace, margin', () {
      const m = OfflineModelCatalog.paraformerZhGeneralInt8;
      final needed = m.requiredAdditionalDiskBytes();
      expect(needed, greaterThan(m.downloadBytes + m.installedBytes));
      final resumed = m.requiredAdditionalDiskBytes(alreadyDownloadedBytes: 50 * 1024 * 1024);
      expect(resumed, lessThan(needed));
    });
  });

  group('WebDAV & LAN 7-Category Bidirectional Isolation', () {
    test('rules declare all 7 categories with 5 permanently blocked and 2 allowed', () {
      expect(TranslationSyncIsolation.rules.length, 7);
      final blocked = TranslationSyncIsolation.rules.where((r) => r.isPermanentlyBlocked).toList();
      final allowed = TranslationSyncIsolation.rules.where((r) => !r.isPermanentlyBlocked).toList();
      expect(blocked.length, 5);
      expect(allowed.length, 2);
    });

    test('export and import strip all 5 blocked categories even with includeSensitiveBackup=true', () {
      final raw = <String, Object?>{
        'translationTargetLanguage': 'zh-CN',
        'translationSubtitleOffsetMs': 200,
        'translationApiKey': 'sk-1234567890abcdef',
        'translationAuthToken': 'tok_secret_value',
        'translationCustomEndpoint': 'https://custom.example.com/v1',
        'translationCompanionHost': '192.168.1.50:18765',
        'translationCompanionToken': 'pair-secret-1234',
        'translationCompanionTlsFingerprint': 'sha256:abcdef',
        'translationOfflineModelDir': '/data/user/0/models',
        'translationTranscriptCache': '/tmp/transcript.jsonl',
        'translationRecordingPartialDir': '/tmp/rec.partial',
      };

      final exported = TranslationSyncIsolation.sanitizeForExport(raw, includeSensitiveBackup: true);
      expect(exported.keys, {'translationTargetLanguage', 'translationSubtitleOffsetMs'});

      final imported = TranslationSyncIsolation.sanitizeForImport(raw);
      expect(imported.keys, {'translationTargetLanguage', 'translationSubtitleOffsetMs'});
    });

    test(r'diagnostic redaction scrubs keys, bearer tokens, and pairing secrets without literal $1', () {
      const raw =
          'Authorization: Bearer abc.def.ghi DeepL-Auth-Key dl-secret-999 https://alice:pass123@host.lan/v1 key=sk-1234567890abcdef token=mysecret123';
      final clean = TranslationSyncIsolation.redactDiagnostic(raw);
      expect(clean, isNot(contains(r'$1')));
      expect(clean, contains('Authorization: [REDACTED]'));
      expect(clean, contains('DeepL-Auth-Key [REDACTED]'));
      expect(clean, contains('https://[REDACTED]:[REDACTED]@host.lan/v1'));
      expect(clean, isNot(contains('sk-1234567890abcdef')));
      expect(clean, isNot(contains('abc.def.ghi')));
      expect(clean, isNot(contains('dl-secret-999')));
      expect(clean, isNot(contains('pass123')));
      expect(clean, isNot(contains('mysecret123')));
    });

    test('recursively sanitizes nested Lists, non-translation maps, and validates glossary/anchor schemas', () {
      final raw = <String, Object?>{
        'nestedSection': {
          'items': [
            'safe-value',
            'sk-nested-secret-9876543210',
            '/etc/local/model.onnx',
            {'ok': 1, 'translationApiKey': 'sk-hidden-key-123456', 'bearer': 'Bearer leaked.jwt.token'},
          ],
        },
        'translationGlossary': {
          'revision': 2,
          'entries': [
            {
              'id': 'ok1',
              'sourceTerm': '草',
              'targetTerm': '哈哈',
              'sourceLanguage': 'ja',
              'targetLanguage': 'zh-CN',
              'scope': 'global',
            },
            {
              'id': 'bad1',
              'sourceTerm': 'https://evil.example/key',
              'targetTerm': 'bad',
              'sourceLanguage': 'ja',
              'targetLanguage': 'zh-CN',
              'scope': 'global',
            },
          ],
        },
      };

      final cleaned = TranslationSyncIsolation.sanitizeForExport(raw, includeSensitiveBackup: true);
      final items = (cleaned['nestedSection']! as TranslationJson)['items']! as List<Object?>;
      expect(items, contains('safe-value'));
      expect(items.any((e) => e.toString().contains('sk-nested')), isFalse);
      expect(items.any((e) => e.toString().contains('.onnx')), isFalse);
      final nestedMap = items.whereType<TranslationJson>().single;
      expect(nestedMap['ok'], 1);
      expect(nestedMap.containsKey('translationApiKey'), isFalse);
      expect(nestedMap.containsKey('bearer'), isFalse);

      final glossary = cleaned['translationGlossary']! as TranslationJson;
      expect((glossary['entries']! as List<Object?>).length, 1);
    });

    test('sanitizeTranslationSection strictly allows only validated portable schema & scalar types', () {
      final dirty = <String, Object?>{
        'translationTargetLanguage': 'ja',
        'translationSubtitleOffsetMs': 300,
        'translationApiKey': 'sk-secret-value-123456',
        'unknownExtraField': 'should-be-stripped',
        'companionHost': '192.168.1.99:18765',
        'translationGlossary': {
          'revision': 5,
          'entries': [
            {
              'id': 'g1',
              'sourceTerm': '配信',
              'targetTerm': '直播',
              'sourceLanguage': 'ja',
              'targetLanguage': 'zh-CN',
              'scope': 'global',
            },
          ],
        },
        'translationCaptionAnchors': {
          'portrait': {'x': 0.5, 'y': 0.8},
        },
      };

      final clean = TranslationSyncIsolation.sanitizeTranslationSection(dirty);
      expect(clean['translationTargetLanguage'], 'ja');
      expect(clean['translationSubtitleOffsetMs'], 300);
      expect(clean.containsKey('translationApiKey'), isFalse);
      expect(clean.containsKey('unknownExtraField'), isFalse);
      expect(clean.containsKey('companionHost'), isFalse);
      expect(clean.containsKey('translationGlossary'), isTrue);
      expect(clean.containsKey('translationCaptionAnchors'), isTrue);

      expect(
        TranslationSyncIsolation.sanitizeTranslationSection({
          'translationEnabled': {'nested': '/etc/passwd'},
        }),
        isEmpty,
      );
      expect(
        TranslationSyncIsolation.sanitizeTranslationSection({'translationTargetLanguage': 'https://evil.example/key'}),
        isEmpty,
      );
      expect(TranslationSyncIsolation.sanitizeTranslationSection({'translationEnabled': true}), {
        'translationEnabled': true,
      });
    });

    test('SpeechCapabilities.formatsForMode, shared TranslationClock, and synchronous TranslationCancelToken', () {
      const caps = SpeechCapabilities(
        modes: {SpeechMode.streamingAsr, SpeechMode.chunkedAsr},
        acceptedFormats: [AudioFormat.pcm24kMono, AudioFormat.pcm16kMono],
        acceptedFormatsByMode: {
          SpeechMode.streamingAsr: [AudioFormat.pcm24kMono],
          SpeechMode.chunkedAsr: [AudioFormat.pcm16kMono, AudioFormat.pcm24kMono],
        },
      );
      expect(caps.formatsForMode(SpeechMode.streamingAsr), [AudioFormat.pcm24kMono]);
      expect(caps.formatsForMode(SpeechMode.chunkedAsr), [AudioFormat.pcm16kMono, AudioFormat.pcm24kMono]);

      final t1 = TranslationClock.nowUs();
      final t2 = TranslationClock.nowUs();
      expect(t2, greaterThanOrEqualTo(t1));
      expect(TranslationClock.nowMonotonic().us, greaterThanOrEqualTo(t2));

      final token = TranslationCancelToken();
      var fired = 0;
      token
        ..addListener(() => fired++)
        ..cancel();
      expect(token.isCancelled, isTrue);
      expect(fired, 1);
      token.addListener(() => fired++);
      expect(fired, 2);
    });
  });

  group('Authorization, CaptionIdentity, Epoch & RecordingTimelineSnapshot', () {
    test('TranslationAuthorization forces all 4 gates OFF when sessionEnabled is false', () {
      const caps = TranslationCapabilities(
        supportsTextTranslation: true,
        supportsSpeech: true,
        supportsSourceText: true,
        supportsTranslatedText: true,
      );
      final authOff = TranslationAuthorization.evaluate(
        sessionEnabled: false,
        captionEnabled: true,
        scPreference: true,
        chatPreference: true,
        speechRequired: true,
        capabilities: caps,
        leaseGranted: true,
        resourceGranted: true,
        budgetGranted: true,
      );
      expect(authOff.effectiveCaption, isFalse);
      expect(authOff.effectiveSuperChat, isFalse);
      expect(authOff.effectiveVisibleChat, isFalse);
      expect(authOff.effectiveSpeech, isFalse);
      expect(authOff.anyActive, isFalse);
    });

    test('LiveCaptionEntry respects mediaEndUs and freezes 4.5s fallback while paused', () {
      const timed = LiveCaptionEntry(
        identity: CaptionIdentity(
          epoch: TranslationEpoch(),
          utteranceId: 'u1',
          mediaStartUs: MediaTimeUs(1000000),
          mediaEndUs: MediaTimeUs(3000000),
        ),
        phase: CaptionPhase.committed,
        translationStatus: CaptionTranslationStatus.ready,
        sourceText: 'hello',
        translatedText: '你好',
      );
      expect(
        timed.isExpired(
          currentMediaUs: const MediaTimeUs(2900000),
          currentMonotonicUs: const MonotonicTimeUs(99000000),
        ),
        isFalse,
      );
      expect(
        timed.isExpired(
          currentMediaUs: const MediaTimeUs(3000000),
          currentMonotonicUs: const MonotonicTimeUs(99000000),
        ),
        isTrue,
      );

      const openEnded = LiveCaptionEntry(
        identity: CaptionIdentity(epoch: TranslationEpoch(), utteranceId: 'u2', mediaStartUs: MediaTimeUs(1000000)),
        phase: CaptionPhase.committed,
        translationStatus: CaptionTranslationStatus.ready,
        sourceText: 'live',
        translatedText: '直播',
        updatedAtMonotonicUs: MonotonicTimeUs(1000000),
      );
      expect(
        openEnded.isExpired(
          currentMediaUs: const MediaTimeUs(10000000),
          currentMonotonicUs: const MonotonicTimeUs(9000000),
          paused: true,
        ),
        isFalse,
      );
      expect(
        openEnded.isExpired(
          currentMediaUs: const MediaTimeUs(10000000),
          currentMonotonicUs: const MonotonicTimeUs(5500000),
          pausedDurationUs: 2000000,
        ),
        isFalse,
      );
      expect(
        openEnded.isExpired(
          currentMediaUs: const MediaTimeUs(10000000),
          currentMonotonicUs: const MonotonicTimeUs(5500000),
        ),
        isTrue,
      );
    });

    test('RecordingTimelineSnapshot.finalized defensively copies segments', () {
      final mutable = <RecordingSegmentSlice>[
        const RecordingSegmentSlice(segmentIndex: 0, startUs: RecordTimeUs(0), durationUs: 10000000),
      ];
      final snap = RecordingTimelineSnapshot.finalized(
        recordingId: 'rec_1',
        attemptId: 'a1',
        version: 1,
        segments: mutable,
      );
      mutable.clear();
      expect(snap.segments.length, 1);
      expect(() => snap.segments.clear(), throwsUnsupportedError);
    });
  });
}
