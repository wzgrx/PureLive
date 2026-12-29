import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  testWidgets('narrow live controls keep both edges and every folded command reachable', (t) async {
    final actions = <RoomAction>[];
    Future<void> show(double width, {bool full = false, bool pick = true, double scale = 1}) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: SizedBox(width: width, height: 52, child: LiveControlBar(
            quality: '原画 1080P60 HDR 蓝光高帧率', line: '线路 1 · H.265 · FLV · 8 Mbps',
            paused: false, full: full, showPickers: pick, pickersEnabled: width >= 240,
            showTranslateButton: true,
            onAction: actions.add,
          )),
        ))),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    Finder hit(String key) => find.byKey(ValueKey(key));
    final bar = find.byType(LiveControlBar);
    final menu = hit('live-compact-stream');
    final fullscreen = hit('live-control-full');
    for (final width in <double>[145, 188, 189, 227, 228, 232, 233, 239, 277, 320, 321, 370, 393]) {
      for (final full in [false, true]) {
        await show(width, full: full, scale: 2);
        final bounds = t.getRect(bar);
        final left = t.getRect(hit('live-control-playPause'));
        final right = t.getRect(fullscreen);
        expect(left.left, greaterThanOrEqualTo(bounds.left));
        expect(right.right, lessThanOrEqualTo(bounds.right));
        expect(fullscreen.hitTestable(), findsOneWidget);
        final first = menu.evaluate().isEmpty ? hit('live-quality') : menu;
        expect(t.getSize(first).width, greaterThanOrEqualTo(44));
        final settings = hit('live-control-chatSettings');
        if (width >= 189) {
          expect(t.getRect(first).left, greaterThanOrEqualTo(t.getRect(settings).right + 5));
        }
        final toggle = hit('live-control-toggleChat');
        if (toggle.evaluate().isNotEmpty) {
          expect(t.getRect(toggle).right, lessThanOrEqualTo(t.getRect(settings).left));
        }
      }
    }
    await show(180, full: true);
    for (final label in ['隐藏弹幕', '弹幕设置', '发送本地弹幕']) {
      await t.tap(menu);
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    expect(actions, [RoomAction.toggleChat, RoomAction.chatSettings, RoomAction.compose]);
    await show(210, pick: false);
    await t.tap(menu);
    await t.pumpAndSettle();
    expect(find.textContaining('画质 ·'), findsNothing);
    await t.tap(find.text('刷新'));
    await t.pumpAndSettle();
    expect(actions.last, RoomAction.refresh);

    await show(400);
    // material_ui owns this Tooltip. Its RawTooltip deliberately has no
    // label because the outer Semantics describes the whole button.
    for (final entry in {
      'live-quality': '画质 · 原画 1080P60 HDR 蓝光高帧率',
      'live-line': '线路 1 · H.265 · FLV · 8 Mbps',
    }.entries) {
      final tooltip = find.ancestor(of: hit(entry.key), matching: find.byType(Tooltip));
      expect(t.widget<Tooltip>(tooltip).message, entry.value);
      expect(find.bySemanticsLabel(entry.value), findsOneWidget);
    }
    await t.tap(hit('live-line'));
    expect(actions.last, RoomAction.lines);
    Focus.of(t.element(find.byIcon(AstraIcons.full))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(actions.last, RoomAction.full);
  });
}
