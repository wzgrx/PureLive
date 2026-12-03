// Copy only to the owned issue315 test path when the App test slot returns.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/danmaku_templates.dart';

Future<Map<String, Object?>> _sample(
  WidgetTester tester, {
  required double reported,
  required List<int> periods,
  required int frames,
  required int configured,
  required int count,
  bool automatic = false,
  bool pip = false,
}) async {
  final messages = StreamController<LiveMessage>.broadcast(sync: true);
  final retractions = StreamController<LiveRetraction>.broadcast(sync: true);
  final cap = resolvedDanmakuFps(
    automatic: automatic,
    configured: configured,
    mode: 'balanced',
    maxRefreshRate: reported,
    currentRefreshRate: reported,
    pip: pip,
  );
  try {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            height: 150,
            child: RepaintBoundary(
              child: DanmakuOverlay(
                messages: messages.stream,
                retractions: retractions.stream,
                look: const DanmakuLook(speed: 120),
                fps: cap,
                refreshRate: reported,
              ),
            ),
          ),
        ),
      ),
    );
    final entries = [
      for (var i = 0; i < count; i++)
        LiveMessage(
          type: LiveMessageType.chat,
          userName: 'Fixture',
          message: 'Local cadence $i',
          color: LiveMessageColor.white,
        ),
    ]..forEach(messages.add);
    await tester.pump();
    await tester.pump(Duration(microseconds: periods.first));
    final state = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));
    expect(state.flyingCount, count);
    final painted = state.paintCount;
    final recorded = state.recordCount;
    final left = state.rectOf(entries.first)!.left;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    var elapsed = 0;
    var lastPaint = state.paintCount;
    var lastIndex = 0;
    var maxGap = 0;
    final gaps = <int, int>{};
    for (var frame = 1; frame <= frames; frame++) {
      final period = periods[(frame - 1) % periods.length];
      elapsed += period;
      await tester.pump(Duration(microseconds: period));
      if (state.paintCount != lastPaint) {
        final gap = frame - lastIndex;
        gaps.update(gap, (n) => n + 1, ifAbsent: () => 1);
        if (gap > maxGap) maxGap = gap;
        lastIndex = frame;
        lastPaint = state.paintCount;
      }
    }
    final distance = left - state.rectOf(entries.first)!.left;
    expect(distance, closeTo(120 * elapsed / Duration.microsecondsPerSecond, 0.01));
    expect(state.recordCount - recorded, 0, reason: 'Extra paints must reuse the recorded text pictures');
    expect(state.pendingCount, 0);
    return {
      'reported_hz': reported,
      'delivered_periods_us': periods,
      'frames': frames,
      'elapsed_us': elapsed,
      'configured_fps': configured,
      'resolved_cap': cap,
      'automatic': automatic,
      'mini_floor': pip,
      'messages': count,
      'paint_count': state.paintCount - painted,
      'record_delta': state.recordCount - recorded,
      'max_paint_gap_ticks': maxGap,
      'gap_histogram': {for (final e in gaps.entries) e.key.toString(): e.value},
      'distance_px': distance,
    };
  } finally {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    await messages.close();
    await retractions.close();
  }
}

void main() {
  testWidgets(
    'issue315 matrix: preserve native-rate divisors and user caps while avoiding compounded lower-cadence skips',
    (tester) async {
      final observations = <Map<String, Object?>>[];
      for (final count in [1, 3]) {
        for (final auto in [false, true]) {
          for (final entry in [(90.0, 90, 45), (120.0, 120, 60), (144.0, 144, 48)]) {
            final row = await _sample(
              tester,
              reported: entry.$1,
              periods: [(1000000 / entry.$2).round()],
              frames: entry.$2,
              configured: 60,
              count: count,
              automatic: auto,
            );
            observations.add(row);
            expect(row['paint_count'], inInclusiveRange(entry.$3 - 1, entry.$3 + 1));
          }
          for (final entry in [
            (144.0, [16667], 60),
            (90.0, [16667, 16666], 60),
            (144.0, [33333], 30),
          ]) {
            final row = await _sample(
              tester,
              reported: entry.$1,
              periods: entry.$2,
              frames: entry.$3,
              configured: 60,
              count: count,
              automatic: auto,
            );
            observations.add(row);
            expect(row['paint_count'], inInclusiveRange(entry.$3 - 1, entry.$3 + 1));
            expect(
              row['max_paint_gap_ticks'],
              1,
              reason: 'Every actually delivered tick already meets the selected cap',
            );
          }
        }
        for (final cap in [30, 15]) {
          final row = await _sample(
            tester,
            reported: 144,
            periods: [16667],
            frames: 60,
            configured: cap,
            count: count,
            pip: cap == 15,
          );
          observations.add(row);
          expect(row['paint_count'], inInclusiveRange(cap - 1, cap + 1));
        }
      }
      final output = Platform.environment['PURELIVE315_METRICS_OUT'];
      if (output != null && output.isNotEmpty) {
        await tester.runAsync(() async {
          final file = File(output);
          await file.parent.create(recursive: true);
          if (file.existsSync()) throw StateError('Preserve previous issue315 software metrics');
          await file.writeAsString(
            '${const JsonEncoder.withIndent('  ').convert({'kind': 'Flutter widget software cadence replay', 'native_or_original_device_fps_measured': false, 'observations': observations})}\n',
          );
        });
      }
    },
  );
}
