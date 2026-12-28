import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/shared/translate/live_caption_overlay.dart';
import 'package:pure_live/shared/translate/translation_display_zones_card.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

void main() {
  group('Advanced Subtitle Appearance, Landscape Override & Tail Window', () {
    test('CaptionAppearanceConfig resolves independent landscape display mode, glow, colors, and font family', () {
      const prefs = TranslationPreferences(
        landscapeDisplayMode: TranslationDisplayMode.targetOnly,
        danmakuDisplayMode: TranslationDisplayMode.targetOnly,
        chatDisplayMode: TranslationDisplayMode.sourceOnly,
        targetTextColor: 0xFFFFE066,
        sourceTextColor: 0xFFA5F3FC,
        scrimColor: 0xFF1A1033,
        strokeColor: 0xFF1E3A8A,
        strokeWidth: 3.5,
        glowEnabled: true,
        glowColor: 0xFFF472B6,
        glowRadius: 14,
        fontFamily: 'custom',
        fontWeightIndex: 2,
        captionMaxLines: 4,
        captionHorizontalAlign: 'left',
        captionCornerRadius: 16,
      );

      final portrait = CaptionAppearanceConfig.fromPreferences(prefs, hasCustomFont: true);
      expect(portrait.displayMode, TranslationDisplayMode.bilingual);
      expect(portrait.fontFamily, 'PureLiveCustomSubtitle');
      expect(portrait.glowEnabled, isTrue);
      expect(portrait.glowRadius, 14);
      expect(portrait.strokeWidth, 3.5);
      expect(portrait.maxLines, 4);
      expect(portrait.horizontalAlign, TextAlign.left);
      expect(portrait.cornerRadius, 16);

      final landscape = CaptionAppearanceConfig.fromPreferences(prefs, isLandscape: true);
      expect(landscape.displayMode, TranslationDisplayMode.targetOnly);
      expect(landscape.fontFamily, isNull);
    });

    test('CaptionAppearanceConfig resolves independent landscape bilingual stacking order', () {
      const prefs = TranslationPreferences(
        targetOnTop: false,
        landscapeCaptionTargetOnTop: true,
        chatTargetOnTop: true,
        danmakuTargetOnTop: false,
      );
      final portrait = CaptionAppearanceConfig.fromPreferences(prefs);
      final landscape = CaptionAppearanceConfig.fromPreferences(prefs, isLandscape: true);
      expect(portrait.targetFirst, isFalse);
      expect(landscape.targetFirst, isTrue);
      expect(prefs.effectiveDanmakuTargetOnTop, isFalse);
    });

    testWidgets('StyledCaptionText renders stroke + neon glow cleanly with single Text semantics node', (tester) async {
      const appearance = CaptionAppearanceConfig(strokeWidth: 3, glowEnabled: true, glowRadius: 12);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: StyledCaptionText(
                text: '实时霓虹描边字幕测试',
                appearance: appearance,
                style: TextStyle(fontSize: 18, color: Color(0xFFFFE066)),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('实时霓虹描边字幕测试'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    test('StyledCaptionText.tailWindow keeps trailing words visible on long live utterances', () {
      const longSpeech =
          'So basically the edge of the map is going to be downtown and then we rotate straight into the final circle before anyone sees us.';
      final windowed = StyledCaptionText.tailWindow(longSpeech, maxLines: 2, maxWidth: 260, fontSize: 16);
      expect(windowed.startsWith('…'), isTrue);
      expect(windowed, contains('sees us.'));
      expect(windowed.length, lessThan(longSpeech.length));
    });

    test('shouldEarlyCommitOnlineUtterance commits fast speech at clean sentence/clause boundaries only', () {
      // Short early fragment must NOT commit prematurely
      expect(shouldEarlyCommitOnlineUtterance('Wait no.', utteranceAudioUs: 1200000, isUltraLow: true), isFalse);
      // Natural >=11-word sentence ending in terminal punctuation after >=2.4s commits cleanly
      expect(
        shouldEarlyCommitOnlineUtterance(
          'Okay guys listen we have to rotate around the left side right now.',
          utteranceAudioUs: 2600000,
          isUltraLow: true,
        ),
        isTrue,
      );
      // Dangling connector before comma must NOT chop mid-clause
      expect(
        shouldEarlyCommitOnlineUtterance(
          'Honestly chat I was trying to push that whole area all by myself earlier and because,',
          utteranceAudioUs: 4100000,
          isUltraLow: true,
        ),
        isFalse,
      );
      // Clean >=17-word comma clause after >=3.6s commits cleanly
      expect(
        shouldEarlyCommitOnlineUtterance(
          'Honestly chat I was trying to push that whole area all by myself earlier without any team help,',
          utteranceAudioUs: 4100000,
          isUltraLow: true,
        ),
        isTrue,
      );
    });

    testWidgets('TranslationDisplayZonesCard renders all 4 zones with independent 3-mode + bilingual order', (
      tester,
    ) async {
      var prefs = const TranslationPreferences(enabled: true);
      bool? lastFocusedLandscape;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) => TranslationDisplayZonesCard(
                  keyPrefix: 'test',
                  preferences: prefs,
                  onOrientationFocused: (v) => lastFocusedLandscape = v,
                  onChanged: (next) => setState(() => prefs = next),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('test-zone-portrait-caption')), findsOneWidget);
      expect(find.byKey(const ValueKey('test-zone-portrait-chat')), findsOneWidget);
      expect(find.byKey(const ValueKey('test-zone-landscape-danmaku')), findsOneWidget);
      expect(find.byKey(const ValueKey('test-zone-landscape-caption')), findsOneWidget);

      // Flip Zone 3 (Landscape Flying Danmaku) to bilingual and verify order toggle appears & focuses landscape.
      await tester.tap(
        find.descendant(of: find.byKey(const ValueKey('test-landscape-danmaku-mode')), matching: find.text('双语')),
      );
      await tester.pump();
      expect(prefs.danmakuDisplayMode, TranslationDisplayMode.bilingual);
      expect(prefs.translateVisibleChat, isTrue);
      expect(lastFocusedLandscape, isTrue);

      await tester.tap(find.byKey(const ValueKey('test-3-order-target-top')));
      await tester.pump();
      expect(prefs.danmakuTargetOnTop, isTrue);
    });
  });
}
