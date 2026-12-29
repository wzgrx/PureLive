import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  const screen = Size(870, 400);
  const safe = EdgeInsets.fromLTRB(42, 4, 0, 6);
  PlaybackStatusLayout layout({
    bool controls = true,
    bool seekable = false,
    double scale = 1,
    Size viewport = screen,
    Map<Alignment, double>? sizes,
  }) => PlaybackStatusLayout.resolve(
    viewport: viewport,
    safe: safe,
    scaler: TextScaler.linear(scale),
    controls: controls,
    seekable: seekable,
    fontSizes: sizes ?? {Alignment.topLeft: 11},
  );

  test('K90 clock keeps the first message below the entire chip', () {
    final shown = layout();
    expect(shown.clearance.top, greaterThan(56 + safe.top));
    expect(
      shown.clearance.top,
      shown.padding.top + shown.heights[Alignment.topLeft]! + 4,
    );
    expect(shown.clearance.bottom, 0);
    final hiddenBars = layout(controls: false);
    expect(shown.clearance.top - hiddenBars.clearance.top, 44);
    expect(hiddenBars.clearance.top, greaterThan(12 + safe.top));
    expect(layout(sizes: {}).clearance, EdgeInsets.zero);
    expect(layout(viewport: const Size(300, 140)).visible, isFalse);
  });
  test('Only occupied corners claim space, even with large text or a short recording', () {
    final answer = layout(
      seekable: true,
      scale: 2,
      sizes: {
        Alignment.topRight: 18,
        Alignment.topLeft: 11,
        Alignment.bottomLeft: 48,
      },
    );
    expect(
      answer.clearance.top,
      answer.padding.top + answer.heights[Alignment.topRight]! + 4,
    );
    expect(
      answer.clearance.bottom,
      answer.padding.bottom + answer.heights[Alignment.bottomLeft]! + 4,
    );
    expect(answer.clearance.vertical, lessThan(screen.height));
    final lower = layout(sizes: {Alignment.bottomRight: 12});
    expect(lower.clearance.top, 0);
    expect(lower.clearance.bottom, greaterThan(safe.bottom + 64));
  });
  testWidgets('Drawing and reserved bounds agree for opposing status chips', (
    t,
  ) async {
    final geometry = layout(
      viewport: const Size(480, 240),
      scale: 1.65,
      sizes: {Alignment.topLeft: 24, Alignment.bottomRight: 12},
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 480,
            height: 240,
            child: PlaybackStatusLayer(
              layout: geometry,
              content: {
                Alignment.topLeft: const Text(
                  '100%  12:34',
                  style: TextStyle(fontSize: 24),
                ),
                Alignment.bottomRight: const Text(
                  '1000 MiB/s',
                  style: TextStyle(fontSize: 12),
                ),
              },
            ),
          ),
        ),
      ),
    );
    final chips = t
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(PlaybackStatusLayer),
            matching: find.byType(DecoratedBox),
          ),
        )
        .toList();
    final top = t.getRect(find.byWidget(chips.first));
    final lower = t.getRect(find.byWidget(chips.last));
    expect(top.bottom, lessThanOrEqualTo(geometry.clearance.top - 4 + .01));
    expect(
      lower.top,
      greaterThanOrEqualTo(240 - geometry.clearance.bottom + 4 - .01),
    );
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Studio uses the player status layer before placing the danmaku',
    (t) async {
      t.view.physicalSize = const Size(830, 388);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveRoomSurface(
              state: LiveState.full,
              title: '直播',
              host: '主播',
              video: const ColoredBox(color: Colors.black),
              onLocalMessage: (_) {},
              onAction: (_) {},
              quality: '原画',
              line: '线路 1',
              indicators: const Text('80%  14:57'),
              danmaku: const Align(
                alignment: Alignment.topLeft,
                child: Text('首行消息'),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(PlaybackStatusLayer), findsOneWidget);
      expect(
        t.getRect(find.text('80%  14:57')).bottom,
        lessThan(t.getRect(find.text('首行消息')).top),
      );
      expect(t.takeException(), isNull);
    },
  );
}
