import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

void main() {
  for (final ai in [true, false]) {
    final route = 'translation.settings--windows${ai ? '--tr_2_ai' : ''}';
    testWidgets('$route uses Cat 1–4 settings', (t) async {
      await t.binding.setSurfaceSize(const Size(1366, 820));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final spec = SurfaceSpec64([
        route, 1366, 820, true, 'translation', '翻译设置',
        ai ? '2.ai' : '2.settings', '场景',
      ], {'title': '翻译设置', 'group': 'translation'});
      await t.pumpWidget(MaterialApp(home: SurfaceFrame64(
        spec: spec, onAction: (_) {}, image: AssetImage.new, reduce: true,
      )));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final panel = t.widget<TranslationSettingsPanel>(find.byType(TranslationSettingsPanel));
      expect(panel.companionHosts.map((host) => host.endpoint), [
        'http://192.168.1.24:18765', 'http://192.168.1.38:18765',
      ]);
      expect(panel.estimatedRuntimeRamMb, ai ? 202 : 0);
      expect(find.textContaining(RegExp('Zipformer|MarianMT')), findsNothing);
      if (ai) {
        for (final name in ['Silero VAD v6.3', 'X-ASR 480ms', 'Peel Listen 1',
            'TinyLID / TinyASR v10', 'Hy-MT3 · Apache-2.0']) {
          expect(find.text(name), findsOneWidget);
        }
        expect(find.text('已落盘 140 MB / 预留总计 592 MB'), findsOneWidget);
      } else {
        expect(panel.offlineModels, isEmpty);
        expect(find.textContaining('9 套语音预设'), findsOneWidget);
      }
    });
  }
}
