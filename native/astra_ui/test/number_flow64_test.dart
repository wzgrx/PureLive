import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  group('NumberFlow64', () {
    testWidgets('uses RTL integer keying on 99 -> 100 and zero ShaderMask', (
      tester,
    ) async {
      final key = GlobalKey<NumberFlow64State>();
      var text = '99';

      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (ctx, setState) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NumberFlow64(
                      key: key,
                      text: text,
                      throttle: Duration.zero,
                      style: const TextStyle(fontSize: 24),
                    ),
                    TextButton(
                      onPressed: () => setState(() => text = '100'),
                      child: const Text('bump'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ShaderMask), findsNothing);
      expect(key.currentState!.displayedParts.raw, '99');

      await tester.tap(find.text('bump'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final tr = key.currentState!.currentTransition;
      expect(tr.shouldInstantReplace, isFalse);
      expect(tr.trend, 1);
      expect(tr.enteredKeys, contains('int:2'));
      expect(tr.digitDeltas['int:1'], 1);
      expect(tr.digitDeltas['int:0'], 1);
      expect(key.currentState!.isAnimating, isTrue);
      expect(find.byType(ShaderMask), findsNothing);

      await tester.pumpAndSettle();
      expect(key.currentState!.isAnimating, isFalse);
      expect(key.currentState!.displayedParts.raw, '100');
    });

    testWidgets('keeps % suffix aligned across same-width updates (83% -> 84%)', (
      tester,
    ) async {
      final key = GlobalKey<NumberFlow64State>();
      var text = '83%';

      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.dark),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (ctx, setState) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NumberFlow64(
                      key: key,
                      text: text,
                      throttle: Duration.zero,
                      style: const TextStyle(fontSize: 22),
                    ),
                    TextButton(
                      onPressed: () => setState(() => text = '84%'),
                      child: const Text('step'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      final initialPostX = key.currentState!.currentPostOffsetX;
      expect(initialPostX, greaterThan(0));

      await tester.tap(find.text('step'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final midPostX = key.currentState!.currentPostOffsetX;
      expect(midPostX, closeTo(initialPostX, 0.01));

      await tester.pumpAndSettle();
      final finalPostX = key.currentState!.currentPostOffsetX;
      expect(finalPostX, closeTo(initialPostX, 0.01));
    });

    testWidgets('instantly snaps on unit change (9,999 -> 1.0万) without rolling', (
      tester,
    ) async {
      final key = GlobalKey<NumberFlow64State>();
      var text = '9,999';

      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (ctx, setState) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NumberFlow64(
                      key: key,
                      text: text,
                      throttle: Duration.zero,
                    ),
                    TextButton(
                      onPressed: () => setState(() => text = '1.0万'),
                      child: const Text('unit'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('unit'));
      await tester.pump();

      expect(key.currentState!.currentTransition.unitChanged, isTrue);
      expect(key.currentState!.currentTransition.shouldInstantReplace, isTrue);
      expect(key.currentState!.isAnimating, isFalse);
      expect(key.currentState!.displayedParts.raw, '1.0万');
    });

    testWidgets('exposes single Semantics node for full text with excluded children', (
      tester,
    ) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: const Scaffold(
              body: Center(
                child: NumberFlow64(
                  text: '12.4 Mbps',
                  throttle: Duration.zero,
                ),
              ),
            ),
          ),
        );

        final node = tester.getSemantics(find.byType(NumberFlow64));
        expect(node.label, '12.4 Mbps');
        expect(node.childrenCount, 0);
      } finally {
        semanticsHandle.dispose();
      }
    });

    testWidgets('instantly snaps under ink profile, reducedMotion, and disabled TickerMode', (
      tester,
    ) async {
      Future<void> verifySnap({
        required InteractionConfigData64 cfg,
        bool tickerEnabled = true,
      }) async {
        final key = GlobalKey<NumberFlow64State>();
        var text = '41%';

        await tester.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: TickerMode(
              enabled: tickerEnabled,
              child: InteractionConfig64(
                data: cfg,
                child: Scaffold(
                  body: Center(
                    child: StatefulBuilder(
                      builder: (ctx, setState) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          NumberFlow64(
                            key: key,
                            text: text,
                            throttle: const Duration(milliseconds: 300),
                          ),
                          TextButton(
                            onPressed: () => setState(() => text = '88%'),
                            child: const Text('go'),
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

        await tester.tap(find.text('go'));
        await tester.pump();
        expect(key.currentState!.isAnimating, isFalse);
        expect(key.currentState!.displayedParts.raw, '88%');
      }

      await verifySnap(
        cfg: const InteractionConfigData64(motionProfile: MotionProfile64.ink),
      );
      await verifySnap(
        cfg: const InteractionConfigData64(reducedMotion: true),
      );
      await verifySnap(
        cfg: const InteractionConfigData64(motionProfile: MotionProfile64.spring),
        tickerEnabled: false,
      );
    });

    testWidgets('300ms trailing-edge throttle guarantees final value always lands', (
      tester,
    ) async {
      final key = GlobalKey<NumberFlow64State>();
      var text = '10%';
      late StateSetter setOuter;

      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (ctx, setState) {
                  setOuter = setState;
                  return NumberFlow64(
                    key: key,
                    text: text,
                    throttle: const Duration(milliseconds: 300),
                  );
                },
              ),
            ),
          ),
        ),
      );

      // Leading edge emits immediately.
      setOuter(() => text = '11%');
      await tester.pump();
      expect(key.currentState!.displayedParts.raw, '11%');

      // Rapid burst inside 300ms window coalesces to trailing value.
      setOuter(() => text = '12%');
      await tester.pump(const Duration(milliseconds: 50));
      setOuter(() => text = '13%');
      await tester.pump(const Duration(milliseconds: 50));
      setOuter(() => text = '99%');
      await tester.pump(const Duration(milliseconds: 50));
      expect(key.currentState!.displayedParts.raw, '11%');

      // Once 300ms window elapses, final value '99%' lands reliably.
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(key.currentState!.displayedParts.raw, '99%');
    });

    testWidgets(
      'switching throttle to Duration.zero mid-window flushes pending value even when text is unchanged',
      (tester) async {
        final key = GlobalKey<NumberFlow64State>();
        var text = '10%';
        var throttle = const Duration(milliseconds: 300);
        late StateSetter setOuter;

        await tester.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: Center(
                child: StatefulBuilder(
                  builder: (ctx, setState) {
                    setOuter = setState;
                    return NumberFlow64(
                      key: key,
                      text: text,
                      throttle: throttle,
                    );
                  },
                ),
              ),
            ),
          ),
        );

        // Leading emit lands immediately.
        setOuter(() => text = '11%');
        await tester.pump();
        expect(key.currentState!.displayedParts.raw, '11%');

        // Trailing update queued inside active 300ms window.
        setOuter(() => text = '77%');
        await tester.pump(const Duration(milliseconds: 50));
        expect(key.currentState!.displayedParts.raw, '11%');

        // Disabling throttle mid-window with identical text must flush '77%'.
        setOuter(() => throttle = Duration.zero);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(key.currentState!.displayedParts.raw, '77%');
      },
    );
  });
}
