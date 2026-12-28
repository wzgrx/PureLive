import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/live_caption_overlay.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

void main() {
  group('Portrait & Landscape Caption Layout (zero overflow)', () {
    testWidgets(
      'StyledCaptionText.fitTailToBox fits long Chinese translation completely within narrow portrait width',
      (tester) async {
        const longZh = '好的，所以基本上地图的边缘就在最下面，那里会是市中心，所有的城市建筑和装备物资都会刷新在那边！';
        const style = TextStyle(fontSize: 15, height: 1.3);
        final fitted = StyledCaptionText.fitTailToBox(
          longZh,
          style: style,
          maxWidth: 260,
          maxLines: 2,
          textScaler: TextScaler.noScaling,
        );
        expect(fitted, isNotEmpty);
        expect(fitted, endsWith('那边！'));

        final painter = TextPainter(
          text: TextSpan(text: fitted, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 2,
        )..layout(maxWidth: 260);
        addTearDown(painter.dispose);
        expect(painter.didExceedMaxLines, isFalse);
      },
    );

    testWidgets(
      'LiveCaptionOverlay renders long bilingual text cleanly on compact 16:9 portrait video without overflow',
      (tester) async {
        const viewport = Rect.fromLTWH(0, 0, 390, 220);
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 390,
                height: 220,
                child: LiveCaptionOverlay(
                  enabled: true,
                  geometry: CaptionLayoutGeometry(viewport: viewport, videoContent: viewport),
                  appearance: CaptionAppearanceConfig(
                    targetFontSize: 22,
                    sourceFontSize: 16,
                    strokeWidth: 3,
                    glowEnabled: true,
                    glowRadius: 12,
                  ),
                  caption: CaptionLineModel(
                    utteranceId: 'u1',
                    phase: CaptionPhase.committed,
                    sourceText: 'Okay so basically the edge of the map right at the bottom is going to be downtown.',
                    targetText: '好的，所以基本上地图的边缘就在最下面，那里会是市中心，所有城市建筑都在那边。',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('live-caption-card')), findsOneWidget);
      },
    );
  });
}
