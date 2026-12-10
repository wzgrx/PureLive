import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child, {bool reduceMotion = false}) => MaterialApp(
  theme: const LiveTheme().light,
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  test('AppIcons and TvIcons unify onto the Remix linear/filled icon family without collisions', () {
    final unified = <(IconData, IconData)>[
      (AppIcons.follow, Remix.add_line),
      (AppIcons.followed, Remix.check_line),
      (AppIcons.followHeart, Remix.heart_3_line),
      (AppIcons.followedHeart, Remix.heart_3_fill),
      (AppIcons.homeRecord, Remix.record_circle_line),
      (AppIcons.homeRecordSelected, Remix.record_circle_fill),
      (AppIcons.search, Remix.search_line),
      (AppIcons.submitSearch, Remix.search_line),
      (AppIcons.searchField, Remix.search_line),
      (AppIcons.filter, Remix.filter_3_line),
      (AppIcons.floatWindow, Remix.picture_in_picture_2_line),
      (AppIcons.settingsSplash, Remix.sparkling_2_line),
      (AppIcons.play, Remix.play_line),
      (AppIcons.pause, Remix.pause_line),
      (AppIcons.refresh, Remix.refresh_line),
      (AppIcons.fullscreen, Remix.fullscreen_line),
      (AppIcons.exitFullscreen, Remix.fullscreen_exit_line),
      (AppIcons.openExternal, Remix.external_link_line),
      (AppIcons.enterRoom, Remix.play_circle_line),
      (AppIcons.selected, Remix.check_line),
      (AppIcons.close, Remix.close_line),
      (AppIcons.navigate, Remix.arrow_right_s_line),
      (AppIcons.back, Remix.arrow_left_line),
      (AppIcons.appMenu, Remix.menu_line),
      (AppIcons.windowMinimize, Remix.subtract_line),
      (AppIcons.windowMaximize, Remix.checkbox_blank_line),
      (AppIcons.windowRestore, Remix.file_copy_2_line),
      (AppIcons.windowClose, Remix.close_line),
      // TV unified icons & collision fixes.
      (TvIcons.modeLive, Remix.live_line),
      (TvIcons.menuIptv, Remix.tv_2_line),
      (TvIcons.modeVideo, Remix.film_line),
      (TvIcons.menuVideo, Remix.clapperboard_line),
      (TvIcons.menuSearch, Remix.search_line),
      (TvIcons.wallpaperLocal, Remix.folder_image_line),
      (TvIcons.wallpaperLibrary, Remix.gallery_line),
      (TvIcons.menuChangeIcon, Remix.palette_line),
      (TvIcons.scheduledOpen, Remix.alarm_line),
      (TvIcons.liveInterruption, Remix.broadcast_line),
    ];
    for (final (actual, glyph) in unified) {
      expect(actual, glyph);
      expect(actual.fontPackage, 'remixicon');
    }
    // Critical semantic separation checks.
    expect(AppIcons.homeRecord, isNot(Remix.download_2_line));
    expect(AppIcons.filter, isNot(AppIcons.search));
    expect(AppIcons.enterRoom, isNot(AppIcons.openExternal));
    expect(AppIcons.syncAll, isNot(AppIcons.refresh));
    expect(AppIcons.settingsSplash, isNot(Remix.notification_4_line));
    expect(TvIcons.modeLive, isNot(TvIcons.menuIptv));
    expect(TvIcons.modeVideo, isNot(TvIcons.menuVideo));
    expect(TvIcons.wallpaperLocal, isNot(TvIcons.wallpaperLibrary));
    expect(TvIcons.menuChangeIcon, isNot(TvIcons.menuShown));
    expect(TvIcons.scheduledOpen, isNot(TvIcons.liveInterruption));
  });

  test('OnVideoColors.accent is the light tone of the primary colour in both themes (U.8)', () {
    final light = const LiveTheme().light.colorScheme;
    final dark = const LiveTheme().dark.colorScheme;
    expect(OnVideoColors.accent(light), light.inversePrimary);
    expect(OnVideoColors.accent(dark), dark.primary);
    expect(OnVideoColors.accent(light).computeLuminance(), greaterThan(0.28));
    expect(OnVideoColors.accent(dark).computeLuminance(), greaterThan(0.28));
  });

  testWidgets('DanmakuIcon renders crisp vector CustomPaint for on, off, and settings', (tester) async {
    expect(DanmakuIconKind.on.asset, endsWith('danmu_open.svg'));
    expect(DanmakuIconKind.off.asset, endsWith('danmu_close.svg'));
    expect(DanmakuIconKind.settings.asset, endsWith('danmu_setting.svg'));

    await tester.pumpWidget(
      _app(
        const IconTheme(
          data: IconThemeData(color: OnVideoColors.foreground, size: 26, shadows: OnVideoColors.shadows),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DanmakuIcon(DanmakuIconKind.on, semanticLabel: '开弹幕'),
              DanmakuIcon(DanmakuIconKind.off, semanticLabel: '关弹幕'),
              DanmakuIcon(DanmakuIconKind.settings, semanticLabel: '弹幕设置'),
            ],
          ),
        ),
      ),
    );
    for (final kind in DanmakuIconKind.values) {
      final icon = find.byWidgetPredicate((widget) => widget is DanmakuIcon && widget.kind == kind);
      expect(tester.getSize(icon), const Size(26, 26));
      expect(find.descendant(of: icon, matching: find.byType(CustomPaint)), findsOneWidget);
    }
  });

  testWidgets('PlatformLogo renders backing plate, DPR cacheWidth, and surface-safe accents', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: const LiveTheme().light,
        home: const MediaQuery(
          data: MediaQueryData(devicePixelRatio: 2),
          child: Scaffold(
            body: Center(child: PlatformLogo('niconico', size: 24, semanticLabel: 'Niconico')),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(PlatformLogo)), const Size(24, 24));
    expect(find.descendant(of: find.byType(PlatformLogo), matching: find.byType(DecoratedBox)), findsOneWidget);
    final image = tester.widget<Image>(find.descendant(of: find.byType(PlatformLogo), matching: find.byType(Image)));
    expect(image.image, isA<ResizeImage>());
    expect((image.image as ResizeImage).width, 48);

    // Near-black platforms lift on dark surfaces; neon platforms darken on light surfaces.
    expect(PlatformLogos.accentFor('niconico', Brightness.dark)!.computeLuminance(), greaterThan(0.3));
    expect(PlatformLogos.accentFor('kick', Brightness.light)!.computeLuminance(), lessThan(0.45));
  });

  RecordGlyphPainter glyphPainter(WidgetTester tester, RecordGlyphState state) =>
      tester
              .widget<CustomPaint>(
                find.descendant(
                  of: find.byKey(ValueKey('record-glyph-${state.name}')),
                  matching: find.byType(CustomPaint),
                ),
              )
              .painter!
          as RecordGlyphPainter;

  // docs/A-界面设计/A10-录制界面/A10.3-录制按钮和状态图标 (problem 02: the idle glyph's red dot looked like
  // recording).
  testWidgets('U.2a2: RecordGlyph is red only while recording; the rest take the icon colour', (tester) async {
    const ink = Color(0xFF43474E);
    final scheme = const LiveTheme().light.colorScheme;
    for (final state in RecordGlyphState.values) {
      await tester.pumpWidget(
        _app(
          IconTheme(
            data: const IconThemeData(color: ink),
            child: RecordGlyph(state: state),
          ),
          reduceMotion: true,
        ),
      );
      final painter = glyphPainter(tester, state);
      expect(tester.getSize(find.byKey(ValueKey('record-glyph-${state.name}'))), const Size.square(24));
      final glyph = find.descendant(
        of: find.byKey(ValueKey('record-glyph-${state.name}')),
        matching: find.byType(CustomPaint),
      );
      switch (state) {
        case RecordGlyphState.recording:
          expect(painter.colors, [LiveSemanticColors.recording, LiveSemanticColors.onRecording]);
          // The halo, the red disc, the white square.
          expect(
            glyph,
            paints
              ..circle(radius: 11)
              ..circle(radius: 10, color: LiveSemanticColors.recording)
              ..rrect(color: LiveSemanticColors.onRecording),
          );
        case RecordGlyphState.reconnecting:
          expect(painter.colors, [LiveSemanticColors.warningLight], reason: 'amber');
        case RecordGlyphState.failed:
          expect(painter.colors, [ink, scheme.error, scheme.onError]);
        case RecordGlyphState.idle ||
            RecordGlyphState.waiting ||
            RecordGlyphState.preparing ||
            RecordGlyphState.processing:
          expect(painter.colors, [ink], reason: '$state takes the colour of the icons beside it');
      }
      if (state != RecordGlyphState.recording) {
        expect(painter.colors, isNot(contains(LiveSemanticColors.recording)), reason: '$state is not red');
      }
    }
    // The idle glyph: a ring and a dot in the same ink, nothing else.
    await tester.pumpWidget(
      _app(
        const IconTheme(
          data: IconThemeData(color: ink),
          child: RecordGlyph(state: RecordGlyphState.idle),
        ),
      ),
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('record-glyph-idle')), matching: find.byType(CustomPaint)),
      paints
        ..circle(radius: 9, color: ink, style: PaintingStyle.stroke, strokeWidth: 2)
        ..circle(radius: 3.5, color: ink, style: PaintingStyle.fill),
    );
  });

  testWidgets('U.2a2: on the picture the glyph takes the dark tones; an explicit colour wins', (tester) async {
    await tester.pumpWidget(
      _app(const RecordGlyph(state: RecordGlyphState.reconnecting, onVideo: true, color: OnVideoColors.foreground)),
    );
    expect(glyphPainter(tester, RecordGlyphState.reconnecting).colors, [LiveSemanticColors.warningDark]);
    await tester.pumpWidget(
      _app(const RecordGlyph(state: RecordGlyphState.failed, onVideo: true, color: OnVideoColors.foreground)),
    );
    expect(glyphPainter(tester, RecordGlyphState.failed).colors, [
      OnVideoColors.foreground,
      OnVideoColors.error,
      OnVideoColors.onError,
    ]);
  });

  testWidgets('U.2a2: the recording halo breathes, preparing spins; less motion holds both still', (tester) async {
    await tester.pumpWidget(_app(const RecordGlyph(state: RecordGlyphState.recording)));
    expect(tester.hasRunningAnimations, isTrue, reason: 'the halo breathes');
    final before = glyphPainter(tester, RecordGlyphState.recording).haloOpacity;
    await tester.pump(const Duration(milliseconds: 600));
    expect(glyphPainter(tester, RecordGlyphState.recording).haloOpacity, isNot(before));

    await tester.pumpWidget(_app(const RecordGlyph(state: RecordGlyphState.recording), reduceMotion: true));
    expect(tester.hasRunningAnimations, isFalse);
    expect(glyphPainter(tester, RecordGlyphState.recording).haloOpacity, RecordGlyphPainter.haloRest);

    await tester.pumpWidget(_app(const RecordGlyph(state: RecordGlyphState.preparing)));
    expect(tester.hasRunningAnimations, isTrue, reason: 'the arc turns');
    await tester.pumpWidget(_app(const RecordGlyph(state: RecordGlyphState.preparing), reduceMotion: true));
    expect(tester.hasRunningAnimations, isFalse);

    // A join with progress follows it; idle, waiting, reconnecting and failed
    // never move.
    for (final state in [
      RecordGlyphState.idle,
      RecordGlyphState.waiting,
      RecordGlyphState.reconnecting,
      RecordGlyphState.failed,
    ]) {
      await tester.pumpWidget(_app(RecordGlyph(state: state)));
      expect(tester.hasRunningAnimations, isFalse, reason: '$state');
    }
    await tester.pumpWidget(_app(const RecordGlyph(state: RecordGlyphState.processing, progress: 0.45)));
    expect(tester.hasRunningAnimations, isFalse);
    expect(glyphPainter(tester, RecordGlyphState.processing).progress, 0.45);
    await tester.pumpWidget(_app(const RecordGlyph(state: RecordGlyphState.processing)));
    expect(tester.hasRunningAnimations, isTrue, reason: 'no progress yet: it spins');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('U.2a2: RecordingBadge says recording on red, reconnecting and joining on a dark pill', (tester) async {
    expect(formatRecordingTime(const Duration(minutes: 12, seconds: 34)), '12:34');
    expect(formatRecordingTime(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(formatRecordingTime(const Duration(seconds: -5)), '00:00');
    Color fill(RecordGlyphState state) =>
        (tester.widget<DecoratedBox>(find.byKey(ValueKey('recording-badge-${state.name}'))).decoration as BoxDecoration)
            .color!;

    await tester.pumpWidget(_app(const RecordingBadge(elapsed: Duration(minutes: 12, seconds: 34), label: '录制中')));
    final text = tester.widget<Text>(find.text('录制中 12:34'));
    expect(text.style?.fontFeatures, contains(const FontFeature.tabularFigures()));
    expect(text.style?.fontWeight, FontWeight.w600);
    expect(fill(RecordGlyphState.recording), LiveSemanticColors.recording);
    expect(find.byType(RecordGlyph), findsNothing, reason: 'a white dot on the red pill');
    await tester.pumpWidget(
      _app(const RecordingBadge(elapsed: Duration(minutes: 12, seconds: 34), label: '录制中', compact: true)),
    );
    expect(find.text('12:34'), findsOneWidget);

    await tester.pumpWidget(
      _app(
        const RecordingBadge(
          state: RecordGlyphState.reconnecting,
          elapsed: Duration(minutes: 12, seconds: 34),
          label: '重连中',
        ),
      ),
    );
    expect(find.text('重连中 12:34'), findsOneWidget);
    expect(fill(RecordGlyphState.reconnecting), OnVideoColors.scrim, reason: 'not red');
    expect(find.byKey(const ValueKey('record-glyph-reconnecting')), findsOneWidget);

    await tester.pumpWidget(
      _app(const RecordingBadge(state: RecordGlyphState.processing, progress: 0.456, label: '合成中')),
    );
    expect(find.text('合成中 45%'), findsOneWidget);
    expect(fill(RecordGlyphState.processing), OnVideoColors.scrim);
    expect(glyphPainter(tester, RecordGlyphState.processing).progress, 0.456);
    await tester.pumpWidget(
      _app(const RecordingBadge(state: RecordGlyphState.processing, progress: 0.456, label: '合成中', compact: true)),
    );
    expect(find.text('45%'), findsOneWidget);
    // Before FFmpeg reports: the word alone; compact, the spinning glyph alone.
    await tester.pumpWidget(_app(const RecordingBadge(state: RecordGlyphState.processing, label: '合成中')));
    expect(find.text('合成中'), findsOneWidget);
    await tester.pumpWidget(
      _app(const RecordingBadge(state: RecordGlyphState.processing, label: '合成中', compact: true)),
    );
    expect(find.byType(Text), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ListenableSelector rebuilds only when its part changes', (tester) async {
    final source = ValueNotifier<(int, String)>((1, 'a'));
    addTearDown(source.dispose);
    var builds = 0;
    await tester.pumpWidget(
      _app(
        ListenableSelector<String>(
          listenable: source,
          selector: () => source.value.$2,
          builder: (context, value, _) {
            builds++;
            return Text(value);
          },
        ),
      ),
    );
    expect(builds, 1);
    source.value = (2, 'a');
    await tester.pump();
    expect(builds, 1);
    source.value = (3, 'b');
    await tester.pump();
    expect(builds, 2);
    expect(find.text('b'), findsOneWidget);
  });

  test('roles: 5-step overlay ladder, distinct LIVE vs REC, scrim 56 %, unified TV focus & WCAG InkOnColor', () {
    final shade = OnVideoColors.shade(edge: VerticalDirection.down);
    expect(shade.colors.first, const Color(0x99000000));
    expect(shade.colors.last.a, 0);
    expect(AppScrims.modal, const Color(0x8F000000));
    expect(OnVideoColors.scrimMedium, AppScrims.modal);
    expect(OnVideoColors.scrimSubtle, AppScrims.subtle);
    expect(OnVideoColors.scrimStrong, AppScrims.strong);
    expect(OnVideoColors.scrimPanel, AppScrims.panel);

    // LIVE (#EF4444) != REC (#C81E32)
    expect(LiveSemanticColors.live, const Color(0xFFEF4444));
    expect(LiveSemanticColors.recording, const Color(0xFFC81E32));
    expect(LiveSemanticColors.live, isNot(LiveSemanticColors.recording));
    expect(LiveSemanticColors.recordingSoft, const Color(0x2EC81E32));
    expect(LiveSemanticColors.onLive, const Color(0xFFFFFFFF));
    expect(LiveSemanticColors.success(Brightness.light), isNot(LiveSemanticColors.success(Brightness.dark)));
    expect(LiveSemanticColors.info(Brightness.light), isNot(LiveSemanticColors.info(Brightness.dark)));

    // TV focus unified onto #F1F3F9 (zero #F2F2F2 drift).
    expect(TvColors.focusRing, const Color(0xFFF1F3F9));
    expect(LiveTvColors.focusFrame, TvColors.focusRing);

    // InkOnColor.on unified onto WCAG contrastOn.
    expect(InkOnColor.on(const Color(0xFFFFF3C4)), InkOnColor.contrastOn(const Color(0xFFFFF3C4)));
    expect(InkOnColor.on(const Color(0xFF1B3A6B)), InkOnColor.contrastOn(const Color(0xFF1B3A6B)));
    expect(const TextStyle().tabular.fontFeatures, [const FontFeature.tabularFigures()]);

    // Named swatches & dark-safe TV gradients.
    expect(LiveSwatches.namedCommon, hasLength(LiveSwatches.common.length));
    expect(LiveSwatches.namedCommon.first.$2, LiveTheme.brandBlue);
    expect(LiveSwatches.darkSafeGradients, isNotEmpty);
    for (final gradient in LiveSwatches.darkSafeGradients) {
      for (final stop in gradient.colors) {
        expect(stop.computeLuminance(), lessThan(0.25), reason: gradient.name);
      }
    }
  });

  testWidgets("AmbientBackdrop: 3.x's gradient under a 15 % veil; a cover decoded tiny over it", (tester) async {
    await tester.pumpWidget(_app(const SizedBox(width: 200, height: 300, child: AmbientBackdrop(cover: ''))));
    final boxes = tester.widgetList<DecoratedBox>(find.byType(DecoratedBox)).map((box) => box.decoration).toList();
    expect(boxes.whereType<BoxDecoration>().map((box) => box.gradient), contains(OnVideoColors.ambientFallback));
    expect(find.byKey(const ValueKey('ambient-backdrop-cover')), findsNothing);
    expect(tester.widget<ColoredBox>(find.byType(ColoredBox).last).color, OnVideoColors.ambientVeil);
    expect(ambientCoverDecodeWidth, lessThanOrEqualTo(32));
    expect(find.byType(ImageFiltered), findsNothing, reason: 'no blur per frame');
  });

  testWidgets("AmbientBackdrop: the blown-up cover stays inside the backdrop (the wide room's chat column)", (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const SizedBox(width: 200, height: 300, child: AmbientBackdrop(cover: 'https://example.com/cover.jpg'))),
    );
    final cover = find.byKey(const ValueKey('ambient-backdrop-cover'));
    expect(cover, findsOneWidget);
    final scaled = find.ancestor(of: cover, matching: find.byType(Transform));
    expect(tester.widget<Transform>(scaled.first).transform.getMaxScaleOnAxis(), greaterThan(1));
    final clip = find.ancestor(of: scaled.first, matching: find.byType(ClipRect));
    expect(
      find.descendant(of: find.byType(AmbientBackdrop), matching: clip),
      findsOneWidget,
      reason: 'a transform paints outside its box; only a clip keeps it off the chat column',
    );
  });

  test("U.13: the close button's red and the recording note keep 4.5:1 with their text", () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    expect(WindowButtonColors.closeHover, const Color(0xFFE81123));
    expect(contrast(WindowButtonColors.closeHover, WindowButtonColors.onCloseHover), greaterThan(4.5));
    const theme = LiveTheme(primaryColor: Color(0xFF2196F3));
    final light = theme.light.colorScheme;
    final dark = theme.dark.colorScheme;
    expect(contrast(light.error, LiveSemanticColors.recordingNote(Brightness.light)), greaterThan(4.5));
    expect(contrast(dark.error, LiveSemanticColors.recordingNote(Brightness.dark)), greaterThan(4.5));
  });

  test('A01.4 c4: a settings icon means one thing', () {
    // The two that read wrong on the phone.
    expect(AppIcons.settingsPhoneVolume, Remix.volume_up_line);
    expect(AppIcons.settingsAppProxy, AppIcons.settingsNetwork);
    // Same meaning, same icon.
    expect(AppIcons.settingsDesktopVolume, AppIcons.settingsPhoneVolume);
    expect(AppIcons.settingsDanmakuFont, AppIcons.appFont);
    expect(AppIcons.settingsExitMinutes, AppIcons.settingsExitTimer);
    // Different meanings, different icons.
    final apart = <(IconData, IconData)>[
      (AppIcons.settingsAppProxy, AppIcons.settingsPlatformList),
      (AppIcons.settingsLanguage, AppIcons.settingsNetwork),
      (AppIcons.recordPinyin, AppIcons.settingsLanguage),
      (AppIcons.roomCardSettings, AppIcons.multiview),
      (AppIcons.settingsAutoSleep, AppIcons.themeMode),
      (AppIcons.settingsDanmakuStyle, AppIcons.themeColor),
      (AppIcons.settingsDanmakuFont, AppIcons.fontSizes),
      (AppIcons.recordSegment, AppIcons.settingsVideo),
      (AppIcons.settingsAutoUpdate, AppIcons.settingsAutoRefresh),
      (AppIcons.settingsDouyuRenew, AppIcons.settingsAutoRefresh),
      (AppIcons.recordReconnect, AppIcons.settingsAutoRefresh),
      (AppIcons.settingsDownloadReset, AppIcons.settingsAutoRefresh),
      (AppIcons.resetLayout, AppIcons.settingsRefreshOnResume),
      (AppIcons.settingsRefreshRate, AppIcons.settingsHardwareDecoding),
      (AppIcons.settingsWindowSize, AppIcons.settingsVideoFit),
      (AppIcons.portraitHeight, AppIcons.cardLayout),
      (AppIcons.recordTimeout, AppIcons.settingsExitMinutes),
      (AppIcons.platformAccounts, Remix.accessibility_line),
    ];
    for (final (index, (a, b)) in apart.indexed) {
      expect(a, isNot(b), reason: 'pair $index');
    }
  });
}
