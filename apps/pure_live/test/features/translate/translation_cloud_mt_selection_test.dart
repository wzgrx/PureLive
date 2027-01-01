import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_cloud_config_dialog.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

import '../../support.dart';

final class _Http extends Fake implements TranslationHttpClient;

void main() {
  test('cloud translation detects Hunyuan and preserves manual plain-text mode', () async {
    const auto = CloudProviderSelection(textPreset: OpenAiProviderPreset.ollama, textModel: 'tencent/Hunyuan-MT-7B');
    expect(auto.isAutoDedicatedMtModel, isTrue);
    expect(auto.toJson(), isNot(contains('plainTextMtMode')));
    final manual = auto.copyWith(textModel: 'custom', plainTextMtMode: true);
    final restored = CloudProviderSelection.fromJson(manual.toJson());
    expect(restored.plainTextMtMode, isTrue);
    expect(restored.copyWith(useDeepL: true).effectivePlainTextMtMode, isFalse);
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    for (final cloud in [auto, restored]) {
      final text = await buildCloudTextTranslator(cloud: cloud, secrets: store.translation.secrets, http: _Http());
      expect((text! as OpenAiCompatibleTextTranslator).usesDedicatedPlainTextMt, isTrue);
    }
  });

  testWidgets('cloud dialog auto-locks plain-text MT switch on Hunyuan-MT and saves manual override', (tester) async {
    final store = (await tester.runAsync(() => LiveStore.memory(cipher: FakeCipher())))!;
    final host = TranslationHost(store: store);
    addTearDown(() async {
      await tester.runAsync(() async {
        host.dispose();
        await store.close();
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TranslationCloudConfigDialog(host: host)),
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('cloud-plain-text-mt-switch'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

    final modelField = find.widgetWithText(TextField, '文本翻译模型');
    await tester.ensureVisible(modelField);
    await tester.enterText(modelField, 'tencent/Hunyuan-MT-7B');
    await tester.pump();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
  });
}
