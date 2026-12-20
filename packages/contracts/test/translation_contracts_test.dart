import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TranslationPreferences & Defaults (R2)', () {
    test(
      'defaults to strictly OFF with clamped offsets and 5-item AI catalog',
      () {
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
        expect(prefs.offlineCatalog.length, 5);

        final ids = prefs.offlineCatalog.map((m) => m.modelId).toSet();
        expect(ids, {
          'silero-vad-v5',
          'streaming-zipformer-int8',
          'marian-mt-ja-zh-int8',
          'marian-mt-en-zh-int8',
          'marian-mt-ko-zh-int8',
        });
        // Forbidden models must never appear in the PureLive AI catalog.
        for (final m in prefs.offlineCatalog) {
          final lower = '${m.modelId} ${m.displayName}'.toLowerCase();
          expect(lower, isNot(contains('sensevoice')));
          expect(lower, isNot(contains('nllb')));
          expect(lower, isNot(contains('ml kit')));
        }

        final clamped = prefs.copyWith(
          subtitleOffsetMs: 9999,
          speechOffsetMs: -9999,
        );
        expect(clamped.subtitleOffsetMs, 3000);
        expect(clamped.speechOffsetMs, -3000);
      },
    );

    test(
      'portable JSON round-trip preserves allowed settings & glossary only',
      () {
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
          captionAnchors: const {
            'douyinVertical': CaptionAnchor(anchorX: 0.5, anchorY: 0.8),
          },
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
      },
    );
  });

  group('OfflineGuardrailSpec & ModelManifest (R3)', () {
    test(
      'guardrails are read-only, block <6GB RAM, and forbid cloud fallback',
      () {
        const guard = OfflineGuardrailSpec();
        expect(guard.canDisable, isFalse);
        expect(guard.allowAutoSwitchToPaidCloud, isFalse);
        expect(guard.immediateThermalProtection, isTrue);
        expect(OfflineGuardrailSpec.maxSharedThreads, 2);
        expect(OfflineGuardrailSpec.targetAiMemoryBytes, 400 * 1024 * 1024);
        expect(OfflineGuardrailSpec.degradeAiMemoryBytes, 500 * 1024 * 1024);
        expect(OfflineGuardrailSpec.maxSustainedRtf, 0.7);
        expect(
          OfflineGuardrailSpec.rtfSustainWindow,
          const Duration(seconds: 30),
        );

        const gib = 1024 * 1024 * 1024;
        expect(
          guard.isHardwareEligible(
            totalRamBytes: 4 * gib,
            isArm64: true,
            hardwareVideoDecodeVerified: true,
          ),
          isFalse,
        );
        expect(
          guard.isHardwareEligible(
            totalRamBytes: 6 * gib,
            isArm64: false,
            hardwareVideoDecodeVerified: true,
          ),
          isFalse,
        );
        expect(
          guard.isHardwareEligible(
            totalRamBytes: 6 * gib,
            isArm64: true,
            hardwareVideoDecodeVerified: true,
          ),
          isTrue,
        );
      },
    );

    test('peak disk calculation includes remaining download, install, workspace, margin', () {
      const m = OfflineModelCatalog.streamingZipformerInt8;
      final needed = m.requiredAdditionalDiskBytes(alreadyDownloadedBytes: 0);
      expect(needed, greaterThan(m.downloadBytes + m.installedBytes));
      final resumed = m.requiredAdditionalDiskBytes(
        alreadyDownloadedBytes: 50 * 1024 * 1024,
      );
      expect(resumed, lessThan(needed));
    });
  });

  group('WebDAV & LAN 7-Category Bidirectional Isolation (R7)', () {
    test(
      'rules declare all 7 categories with 5 permanently blocked and 2 allowed',
      () {
        expect(TranslationSyncIsolation.rules.length, 7);
        final blocked = TranslationSyncIsolation.rules
            .where((r) => r.isPermanentlyBlocked)
            .toList();
        final allowed = TranslationSyncIsolation.rules
            .where((r) => !r.isPermanentlyBlocked)
            .toList();
        expect(blocked.length, 5);
        expect(allowed.length, 2);
      },
    );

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

      final exported = TranslationSyncIsolation.sanitizeForExport(
        raw,
        includeSensitiveBackup: true,
      );
      expect(exported.keys, {
        'translationTargetLanguage',
        'translationSubtitleOffsetMs',
      });

      final imported = TranslationSyncIsolation.sanitizeForImport(raw);
      expect(imported.keys, {
        'translationTargetLanguage',
        'translationSubtitleOffsetMs',
      });

      final portableAccepted = PortablePreferences.accept(raw);
      expect(portableAccepted['translationTargetLanguage'], 'zh-CN');
      expect(portableAccepted['translationSubtitleOffsetMs'], 200);
      expect(portableAccepted.containsKey('translationApiKey'), isFalse);
      expect(portableAccepted.containsKey('translationCompanionHost'), isFalse);
      expect(
        portableAccepted.containsKey('translationOfflineModelDir'),
        isFalse,
      );
    });

    test('diagnostic redaction scrubs keys, bearer tokens, and pairing secrets without literal \$1', () {
      final raw =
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

    test('R7 recursively sanitizes nested Lists, non-translation maps, and validates glossary/anchor schemas (P0-5)', () {
      final raw = <String, Object?>{
        'nestedSection': {
          'items': [
            'safe-value',
            'sk-nested-secret-9876543210',
            '/etc/local/model.onnx',
            {
              'ok': 1,
              'translationApiKey': 'sk-hidden-key-123456',
              'bearer': 'Bearer leaked.jwt.token',
            },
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

      final cleaned = TranslationSyncIsolation.sanitizeForExport(
        raw,
        includeSensitiveBackup: true,
      );
      final items = (cleaned['nestedSection'] as Json)['items'] as List;
      expect(items, contains('safe-value'));
      expect(items.any((e) => e.toString().contains('sk-nested')), isFalse);
      expect(items.any((e) => e.toString().contains('.onnx')), isFalse);
      final nestedMap = items.whereType<Json>().single;
      expect(nestedMap['ok'], 1);
      expect(nestedMap.containsKey('translationApiKey'), isFalse);
      expect(nestedMap.containsKey('bearer'), isFalse);

      final glossary = cleaned['translationGlossary'] as Json;
      expect((glossary['entries'] as List).length, 1);
    });

    test('P0-5: sanitizeTranslationSection strictly allows only validated portable schema', () {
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
    });

    test('P0-4 & P1-24: SpeechCapabilities.formatsForMode & shared TranslationClock monotonicity', () {
      const caps = SpeechCapabilities(
        modes: {SpeechMode.streamingAsr, SpeechMode.chunkedAsr},
        acceptedFormats: [AudioFormat.pcm24kMono, AudioFormat.pcm16kMono],
        acceptedFormatsByMode: {
          SpeechMode.streamingAsr: [AudioFormat.pcm24kMono],
          SpeechMode.chunkedAsr: [
            AudioFormat.pcm16kMono,
            AudioFormat.pcm24kMono,
          ],
        },
      );
      expect(caps.formatsForMode(SpeechMode.streamingAsr), [
        AudioFormat.pcm24kMono,
      ]);
      expect(caps.formatsForMode(SpeechMode.chunkedAsr), [
        AudioFormat.pcm16kMono,
        AudioFormat.pcm24kMono,
      ]);

      final t1 = TranslationClock.nowUs();
      final t2 = TranslationClock.nowUs();
      expect(t2, greaterThanOrEqualTo(t1));
      expect(TranslationClock.nowMonotonic().us, greaterThanOrEqualTo(t2));
    });

    test('R3 P0-5 & P0-3: sanitizeTranslationSection rejects Map/List/URL in scalar keys & cancel token fires synchronously', () {
      final flatBadMap = TranslationSyncIsolation.sanitizeTranslationSection({
        'translationEnabled': {'nested': '/etc/passwd'},
      });
      expect(flatBadMap, isEmpty);

      final flatBadUrl = TranslationSyncIsolation.sanitizeTranslationSection({
        'translationTargetLanguage': 'https://evil.example/key',
      });
      expect(flatBadUrl, isEmpty);

      final flatGood = TranslationSyncIsolation.sanitizeTranslationSection({
        'translationEnabled': true,
      });
      expect(flatGood, {'translationEnabled': true});

      final flatSanitized = TranslationSyncIsolation.sanitizeForImport({
        'translationEnabled': {'evil': true},
        'translationSubtitleOffsetMs': 200,
      });
      expect(flatSanitized.containsKey('translationEnabled'), isFalse);
      expect(flatSanitized['translationSubtitleOffsetMs'], 200);

      final token = TranslationCancelToken();
      var fired = 0;
      token.addListener(() => fired++);
      token.cancel();
      expect(token.isCancelled, isTrue);
      expect(fired, 1);
      // Late listener fires immediately on already-cancelled token!
      token.addListener(() => fired++);
      expect(fired, 2);
    });
  });

  group('Authorization, CaptionIdentity, Epoch & TimelineAnchor', () {
    test('TranslationAuthorization forces all 4 gates OFF when sessionEnabled is false', () {
      const caps = TranslationCapabilities(
        supportsCaptionOverlay: true,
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
      final timed = LiveCaptionEntry(
        identity: const CaptionIdentity(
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

      final openEnded = LiveCaptionEntry(
        identity: const CaptionIdentity(
          epoch: TranslationEpoch(),
          utteranceId: 'u2',
          mediaStartUs: MediaTimeUs(1000000),
        ),
        phase: CaptionPhase.committed,
        translationStatus: CaptionTranslationStatus.ready,
        sourceText: 'live',
        translatedText: '直播',
        updatedAtMonotonicUs: const MonotonicTimeUs(1000000),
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
          paused: false,
          pausedDurationUs: 2000000,
        ),
        isFalse,
      );
      expect(
        openEnded.isExpired(
          currentMediaUs: const MediaTimeUs(10000000),
          currentMonotonicUs: const MonotonicTimeUs(5500000),
          paused: false,
        ),
        isTrue,
      );
    });

    test(
      'RecordingTimelineSnapshot.finalized defensively copies segments (P2-14)',
      () {
        final mutable = <RecordingSegmentSlice>[
          const RecordingSegmentSlice(
            segmentIndex: 0,
            startUs: RecordTimeUs(0),
            durationUs: 10000000,
          ),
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
      },
    );
  });
}
