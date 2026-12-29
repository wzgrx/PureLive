import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  test(
    'surface hierarchy and legibility survive changing accents and OLED',
    () {
      double contrast(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
      }

      for (final mode in Brightness.values) {
        for (final oled in [false, true]) {
          for (final accent in [null, const Color(0xffffde28)]) {
            final scheme = AstraTheme.build(
              brightness: mode,
              oled: oled,
              accent: accent,
            ).colorScheme;
            expect(scheme.surface, isNot(scheme.surfaceContainerLow));
            expect(
              scheme.surface == Colors.black,
              mode == Brightness.dark && oled,
            );
            for (final background in [
              scheme.surface,
              scheme.surfaceContainerLow,
            ]) {
              expect(
                contrast(scheme.onSurface, background),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                contrast(scheme.onSurfaceVariant, background),
                greaterThanOrEqualTo(4.5),
              );
            }
            expect(
              contrast(scheme.onPrimary, scheme.primary),
              greaterThanOrEqualTo(4.5),
            );
          }
        }
      }
    },
  );

  test('only a static background can opt into real-time blur', () {
    AstraNavigationMaterial resolve({
      bool motion = false,
      bool high = false,
      bool reduced = false,
      bool wallpaper = true,
    }) => AstraNavigationMaterial.resolve(
      enabled: true,
      wallpaper: wallpaper,
      moving: motion,
      highContrast: high,
      reducedMotion: reduced,
    );
    expect(resolve(), AstraNavigationMaterial.frosted);
    expect(resolve(high: true), AstraNavigationMaterial.opaque);
    expect(resolve(wallpaper: false), AstraNavigationMaterial.tinted);
    expect(resolve(motion: true), AstraNavigationMaterial.tinted);
    expect(resolve(reduced: true), AstraNavigationMaterial.tinted);
  });

  testWidgets('phone app bar keeps a reachable follow action at large text', (
    t,
  ) async {
    var calls = 0;
    for (final scale in [1.0, 2.0]) {
      await t.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.dark, oled: true),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Center(
              child: SizedBox(
                width: 320,
                height: 480,
                child: Builder(
                  builder: (context) => Scaffold(
                    appBar: AppBar(
                      toolbarHeight: LiveRoomHeading.toolbarHeight(context),
                      leading: const BackButton(),
                      leadingWidth: 48,
                      titleSpacing: 4,
                      title: LiveRoomHeading(
                        title: '很长的直播间标题和节目名称',
                        host: '主播 · 平台',
                        following: false,
                        avatar: const CircleAvatar(),
                        onFollow: () => calls++,
                      ),
                      actions: [
                        IconButton(
                          onPressed: () {},
                          icon: const Icon(Icons.more_horiz),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final follow = find.byType(FilledButton);
      expect(t.getSize(follow).shortestSide, greaterThanOrEqualTo(44));
      await t.tap(follow);
      await t.pumpAndSettle();
    }
    expect(calls, 2);
  });
}
