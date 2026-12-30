import 'dart:convert';

import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late LiveStore store;
  late BackupService backup;

  setUp(() async {
    store = await memoryStore();
    backup = BackupService(store);
  });

  tearDown(() => store.close());

  group('TranslationStore & SealedTranslationSecretStore', () {
    test('defaults to OFF when absent and persists portable preferences + glossary across reloads', () async {
      expect(await store.translation.hasStoredPreferences(), isFalse);
      final initial = await store.translation.load();
      expect(initial.enabled, isFalse);

      final updated = initial.copyWith(
        enabled: true,
        targetLanguage: 'zh-TW',
        subtitleOffsetMs: 400,
        glossaryRevision: 2,
        glossary: const [
          GlossaryEntry(id: 'g1', sourceTerm: '草', targetTerm: '哈哈', sourceLanguage: 'ja', targetLanguage: 'zh-TW'),
        ],
      );
      await store.translation.save(updated);
      expect(await store.translation.hasStoredPreferences(), isTrue);

      final reloaded = await store.translation.reload();
      expect(reloaded.enabled, isTrue);
      expect(reloaded.targetLanguage, 'zh-TW');
      expect(reloaded.subtitleOffsetMs, 400);
      expect(reloaded.glossary.single.targetTerm, '哈哈');
    });

    test('seals device-local API keys, custom endpoints, and Companion credentials and redacts diagnostics', () async {
      final sec = store.translation.secrets;
      await sec.writeApiKey('deepseek', 'sk-proj-test1234567890abcd');
      await sec.writeCustomEndpoint('deepseek', 'https://relay.example.com/v1');
      await sec.writeCompanionCredentials(
        host: 'https://192.168.1.42:8443',
        token: 'comp-token-xyz987654',
        tlsFingerprint: 'sha256:abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789',
      );

      expect(await sec.readApiKey('deepseek'), 'sk-proj-test1234567890abcd');
      expect(await sec.readCustomEndpoint('deepseek'), 'https://relay.example.com/v1');
      final comp = await sec.readCompanionCredentials();
      expect(comp?.host, 'https://192.168.1.42:8443');
      expect(comp?.token, 'comp-token-xyz987654');
      expect(sec.maskSecret('sk-proj-test1234567890abcd'), 'sk-••••abcd');

      // Invalid provider IDs and non-HTTP endpoints rejected.
      await expectLater(sec.writeApiKey('bad/id', 'sk-1234'), throwsArgumentError);
      await expectLater(sec.writeCustomEndpoint('deepseek', 'file:///etc/passwd'), throwsArgumentError);

      // Diagnostic redaction scrubs secrets BEFORE truncation.
      final clean = sec.redactDiagnostics(
        'Authorization: Bearer secret-jwt key=sk-proj-test1234567890abcd comp=comp-token-xyz987654',
        extraSecrets: const ['comp-token-xyz987654'],
      );
      expect(clean, isNot(contains('secret-jwt')));
      expect(clean, isNot(contains('sk-proj-test1234567890abcd')));
      expect(clean, isNot(contains('comp-token-xyz987654')));
      expect(clean, isNot(contains(r'$1')));
    });

    test('BackupService enforces 7-category bidirectional isolation even with includeSensitiveData=true', () async {
      await store.translation.save(
        const TranslationPreferences(
          enabled: true,
          targetLanguage: 'ja',
          subtitleOffsetMs: 250,
          glossaryRevision: 4,
          glossary: [
            GlossaryEntry(id: 'g2', sourceTerm: 'GG', targetTerm: '好局', sourceLanguage: 'en', targetLanguage: 'ja'),
          ],
        ),
      );
      await store.translation.secrets.writeApiKey('openai', 'sk-never-export-9999999999');
      await store.translation.secrets.writeCustomEndpoint('openai', 'https://private.relay/v1');
      await store.translation.secrets.writeCompanionCredentials(
        host: 'https://192.168.1.50:18765',
        token: 'pair-secret-0000',
        tlsFingerprint: 'sha256:deadbeef0123456789abcdef0123456789abcdef0123456789abcdef01234567',
      );

      final exported = await backup.exportAll(includeSensitiveData: true);
      final encoded = jsonEncode(exported);
      expect(encoded, isNot(contains('sk-never-export-9999999999')));
      expect(encoded, isNot(contains('private.relay')));
      expect(encoded, isNot(contains('192.168.1.50')));
      expect(encoded, isNot(contains('pair-secret-0000')));
      expect(encoded, isNot(contains('deadbeef')));
      expect((exported['translation']! as Map)['translationTargetLanguage'], 'ja');

      // Import hostile payload into another store: strips all 5 blocked categories while keeping portable prefs.
      final other = await memoryStore();
      addTearDown(other.close);
      await other.translation.secrets.writeApiKey('openai', 'sk-local-device-keep-12345');

      final hostile = <String, Object?>{
        'backupVersion': 4,
        'settingsIncluded': true,
        'danmaku': {'hideDanmaku': false},
        'translation': {
          'translationTargetLanguage': 'zh-TW',
          'translationApiKey': 'sk-hostile-inject-123456',
          'translationCustomEndpoint': 'https://evil.example/v1',
          'translationCompanionHost': '192.168.1.99:18765',
          'translationOfflineModelDir': '/data/models.onnx',
          'translationTranscriptCache': '/tmp/cache.jsonl',
          'unknownExtraKey': 'drop-me',
        },
      };
      await BackupService(other).restoreAll(hostile);
      final restored = await other.translation.load();
      expect(restored.targetLanguage, 'zh-TW');
      // Device-local secret stays completely untouched!
      expect(await other.translation.secrets.readApiKey('openai'), 'sk-local-device-keep-12345');

      // Bidirectional transfer sanitizer strips nested secrets too.
      final sanitizedTransfer = BackupService.sanitizeTranslationTransfer(
        hostile,
        forExport: true,
        includeSensitiveBackup: true,
      );
      expect(jsonEncode(sanitizedTransfer), isNot(contains('sk-hostile-inject')));
      expect(jsonEncode(sanitizedTransfer), isNot(contains('models.onnx')));
    });
  });
}
