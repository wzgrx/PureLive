import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  group('Curves64 & MotionTokens64 ink gate', () {
    test('Curves64 presets map unit interval smoothly', () {
      for (final curve in const [
        Curves64.appleStandard,
        Curves64.emphasizedDecel,
        Curves64.scrimFade,
      ]) {
        expect(curve.transform(0.0), closeTo(0.0, 1e-6));
        expect(curve.transform(0.5), inInclusiveRange(0.0, 1.0));
        expect(curve.transform(1.0), closeTo(1.0, 1e-6));
      }
    });

    test('MotionTokens64 blocks motion for ink, reducedMotion, ticker and appActive', () {
      expect(MotionTokens64.maybeSpringFor(MotionProfile64.ink), isNull);
      expect(
        MotionTokens64.maybeSpringFor(MotionProfile64.spring, reducedMotion: true),
        isNull,
      );
      expect(
        MotionTokens64.maybeSpringFor(MotionProfile64.spring, tickerEnabled: false),
        isNull,
      );
      expect(
        MotionTokens64.maybeSpringFor(MotionProfile64.spring, appActive: false),
        isNull,
      );
      expect(
        MotionTokens64.maybeSpringFor(MotionProfile64.spring),
        equals(MotionTokens64.spatial),
      );
      expect(
        MotionTokens64.maybeSpringFor(MotionProfile64.crisp),
        equals(MotionTokens64.snappy),
      );
      expect(
        MotionTokens64.menuDuration(MotionProfile64.ink, false),
        Duration.zero,
      );
      expect(
        MotionTokens64.panelDuration(
          MotionProfile64.spring,
          false,
          tickerEnabled: false,
        ),
        Duration.zero,
      );
    });
  });

  group('AsyncActionButton64 & CopyActionButton64', () {
    testWidgets('re-entrancy lock ignores taps while busy and transitions to done then idle', (
      tester,
    ) async {
      final completer = Completer<bool>();
      final states = <AsyncActionState64>[];
      var calls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: Center(
              child: AsyncActionButton64(
                key: const ValueKey('btn'),
                icon: Icons.refresh_rounded,
                doneResetDuration: const Duration(milliseconds: 300),
                onStateChanged: states.add,
                onAction: () {
                  calls++;
                  return completer.future;
                },
              ),
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byKey(const ValueKey('btn')));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));

      await tester.tap(find.byKey(const ValueKey('btn')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('btn')));
      await tester.pump();

      expect(calls, 1);
      expect(states, [AsyncActionState64.busy]);
      expect(find.byKey(const ValueKey('async-action-icon-busy')), findsOneWidget);

      completer.complete(true);
      await tester.pump();
      expect(states, [AsyncActionState64.busy, AsyncActionState64.done]);
      expect(find.byKey(const ValueKey('async-action-icon-done')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(
        states,
        [AsyncActionState64.busy, AsyncActionState64.done, AsyncActionState64.idle],
      );
      expect(find.byKey(const ValueKey('async-action-icon-idle')), findsOneWidget);
    });

    testWidgets('handles false return and thrown exception via error state and auto-reset', (
      tester,
    ) async {
      final states = <AsyncActionState64>[];
      Object? capturedError;
      var failWithThrow = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.dark),
          home: Scaffold(
            body: Center(
              child: AsyncActionButton64(
                key: const ValueKey('err-btn'),
                icon: Icons.cloud_sync_rounded,
                errorResetDuration: const Duration(milliseconds: 250),
                onStateChanged: states.add,
                onError: (e, _) => capturedError = e,
                onAction: () async {
                  if (failWithThrow) throw StateError('network down');
                  return false;
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('err-btn')));
      await tester.pump();
      await tester.pump();
      expect(states.last, AsyncActionState64.error);
      expect(find.byKey(const ValueKey('async-action-icon-error')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(states.last, AsyncActionState64.idle);

      failWithThrow = true;
      await tester.tap(find.byKey(const ValueKey('err-btn')));
      await tester.pump();
      await tester.pump();
      expect(capturedError, isA<StateError>());
      expect(states.last, AsyncActionState64.error);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(states.last, AsyncActionState64.idle);
    });

    testWidgets('ink and reducedMotion switch immediately without mid-morph overlap', (
      tester,
    ) async {
      Future<void> verifyInstant(InteractionConfigData64 cfg) async {
        final completer = Completer<bool>();
        await tester.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: InteractionConfig64(
              data: cfg,
              child: Scaffold(
                body: Center(
                  child: AsyncActionButton64(
                    key: const ValueKey('instant-btn'),
                    icon: Icons.favorite_border_rounded,
                    doneResetDuration: const Duration(milliseconds: 200),
                    onAction: () => completer.future,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('instant-btn')));
        await tester.pump();
        // No outgoing idle icon rendered alongside busy icon when snapped.
        expect(find.byKey(const ValueKey('async-action-icon-idle')), findsNothing);
        expect(find.byKey(const ValueKey('async-action-icon-busy')), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        completer.complete(true);
        await tester.pump();
        expect(find.byKey(const ValueKey('async-action-icon-busy')), findsNothing);
        expect(find.byKey(const ValueKey('async-action-icon-done')), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const ValueKey('async-action-icon-idle')), findsOneWidget);
      }

      await verifyInstant(
        const InteractionConfigData64(motionProfile: MotionProfile64.ink),
      );
      await verifyInstant(
        const InteractionConfigData64(reducedMotion: true),
      );
    });

    testWidgets('CopyActionButton64 writes clipboard, posts feedback island, and resets cleanly on dispose', (
      tester,
    ) async {
      String? copiedClipboard;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedClipboard = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      var notified = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: FeedbackIslandHost64(
            child: Scaffold(
              body: Center(
                child: CopyActionButton64(
                  key: const ValueKey('copy-btn'),
                  text: 'https://live.example/room/64',
                  feedbackMessage: '已复制直播间链接',
                  resetDuration: const Duration(milliseconds: 300),
                  onCopied: () => notified = true,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('copy-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(copiedClipboard, 'https://live.example/room/64');
      expect(notified, isTrue);
      expect(find.byKey(const ValueKey('async-action-icon-done')), findsOneWidget);
      expect(find.text('已复制直播间链接'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('async-action-icon-idle')), findsOneWidget);

      // Re-trigger and immediately unmount to confirm clean timer disposal.
      await tester.tap(find.byKey(const ValueKey('copy-btn')));
      await tester.pump();
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('supports TV focus activation via ActivateIntent', (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      var ran = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.dark, television: true),
          home: Scaffold(
            body: Center(
              child: AsyncActionButton64(
                icon: Icons.bolt_rounded,
                focusNode: focusNode,
                doneResetDuration: const Duration(milliseconds: 150),
                onAction: () async {
                  ran = true;
                  return true;
                },
              ),
            ),
          ),
        ),
      );

      focusNode.requestFocus();
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(ran, isTrue);
    });

    testWidgets(
      'unmounting during a throwing in-flight action suppresses onError and never crashes',
      (tester) async {
        final completer = Completer<bool>();
        var onErrorCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: Center(
                child: AsyncActionButton64(
                  key: const ValueKey('unmount-err-btn'),
                  icon: Icons.cloud_sync_rounded,
                  onError: (_, __) => onErrorCalls++,
                  onAction: () => completer.future,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('unmount-err-btn')));
        await tester.pump();

        // Unmount before the in-flight action throws.
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        completer.completeError(StateError('late failure after dispose'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(onErrorCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
