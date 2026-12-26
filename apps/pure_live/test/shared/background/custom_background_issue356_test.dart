import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/background/custom_background.dart';

import '../../support.dart';

Future<File> _writeTestPng(Directory dir, String name) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = const Color(0xffcc4488));
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  final file = File('${dir.path}/$name')..writeAsBytesSync(bytes!.buffer.asUint8List(), flush: true);
  return file;
}

void main() {
  testWidgets(
    '#356: custom image background isolates wallpaper & blur in RepaintBoundary and suspends during playback',
    (tester) async {
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final folder = Directory('${services.dataRoot.path}/custom_background')..createSync(recursive: true);
      await tester.runAsync(() => _writeTestPng(folder, 'background-356.png'));
      await tester.runAsync(
        () => services.store.settings.set(Settings.customBackground, {
          'kind': 'image',
          'file': 'background-356.png',
          'mask': 0.5,
        }),
      );

      final theme = const LiveTheme().dark;
      final expectedCanvas = theme.scaffoldBackgroundColor;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: theme,
            builder: (_, child) => CustomBackgroundFrame(child: child!),
            home: const Scaffold(body: CustomBackgroundSurface(child: SizedBox(width: 120, height: 80))),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Wallpaper, content, and frosted blur surface each live in dedicated RepaintBoundaries.
      expect(find.byKey(const ValueKey('custom-background-layer')), findsOneWidget);
      expect(find.byKey(const ValueKey('custom-background-content')), findsOneWidget);
      expect(find.byKey(const ValueKey('custom-background-surface-blur')), findsOneWidget);
      expect(tester.widget(find.byKey(const ValueKey('custom-background-layer'))), isA<RepaintBoundary>());
      expect(tester.widget(find.byKey(const ValueKey('custom-background-content'))), isA<RepaintBoundary>());
      expect(tester.widget(find.byKey(const ValueKey('custom-background-surface-blur'))), isA<RepaintBoundary>());
      expect(CustomBackgroundFrame.activeOf(tester.element(find.byType(Scaffold))), isTrue);
      expect(CustomBackgroundFrame.baseBackgroundColorOf(tester.element(find.byType(Scaffold))), expectedCanvas);

      // While live playback is active, static wallpaper compositing is completely suspended.
      final release = CustomBackgroundFrame.suppressForPlayback();
      addTearDown(release);
      await tester.pump();
      expect(CustomBackgroundFrame.isPlaybackSuspended, isTrue);
      expect(find.byKey(const ValueKey('custom-background-layer')), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(CustomBackgroundFrame.activeOf(tester.element(find.byType(Scaffold))), isFalse);
      expect(Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor, expectedCanvas);

      // Releasing playback restores the isolated static wallpaper cleanly.
      release();
      await tester.pump();
      expect(CustomBackgroundFrame.isPlaybackSuspended, isFalse);
      expect(find.byKey(const ValueKey('custom-background-layer')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('#356: SpringPageTransition paints opaque theme backdrop mid-transition when Scaffold is transparent', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    await tester.runAsync(
      () => services.store.settings.set(Settings.customBackground, {'kind': 'color', 'color': 0xff8833aa, 'mask': 0.2}),
    );

    final theme = const LiveTheme().light;
    final expectedBackdrop = LiveColorTokens.fromTheme(theme).canvas;
    final controller = AnimationController(vsync: tester, duration: const Duration(milliseconds: 300), value: 0.5);
    addTearDown(controller.dispose);
    final secondary = AnimationController(vsync: tester, duration: const Duration(milliseconds: 300));
    addTearDown(secondary.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          theme: theme,
          builder: (_, child) => CustomBackgroundFrame(child: child!),
          home: RepaintBoundary(
            key: const ValueKey('transition-capture'),
            child: SpringPageTransition(
              animation: controller,
              secondaryAnimation: secondary,
              child: const Scaffold(body: SizedBox.expand()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Verify mid-transition (value = 0.5) renders opaque theme backdrop on the entering page
    // rather than letting the purple custom background bleed through transparently.
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('transition-capture')));
    final image = await tester.runAsync(boundary.toImage);
    final bytes = (await tester.runAsync(() => image!.toByteData()))!;
    final width = image!.width;
    final height = image.height;
    // Sample the right side of the frame (inside the entering sliding page).
    final px = (width * 0.8).round().clamp(0, width - 1);
    final py = (height * 0.5).round().clamp(0, height - 1);
    final offset = (py * width + px) * 4;
    final sampled = Color.fromARGB(
      bytes.getUint8(offset + 3),
      bytes.getUint8(offset),
      bytes.getUint8(offset + 1),
      bytes.getUint8(offset + 2),
    );
    image.dispose();
    expect(sampled, expectedBackdrop, reason: 'mid-transition page must carry opaque theme backdrop');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
