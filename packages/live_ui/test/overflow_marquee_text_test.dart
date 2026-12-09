import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

const _long = 'A long label that cannot fit inside this narrow label slot';
const Key _fieldKey = ValueKey('field');
const Key _stillKey = ValueKey('still-sibling');

void _prepare(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}

Widget _host(
  Widget child, {
  double width = 120,
  double scale = 1,
  bool reduced = false,
  bool bold = false,
  bool tickers = true,
  TextDirection direction = TextDirection.ltr,
  GlobalKey<NavigatorState>? navigator,
}) => MaterialApp(
  navigatorKey: navigator,
  home: Scaffold(
    body: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale), disableAnimations: reduced, boldText: bold),
      child: TickerMode(
        enabled: tickers,
        child: Directionality(
          textDirection: direction,
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Ahem', fontSize: 20),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      ),
    ),
  ),
);

double _left(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dx;

Future<void> _advance(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('default and fitting labels stay still, with intrinsic loose and full tight widths', (tester) async {
    _prepare(tester);
    await tester.pumpWidget(_host(const OverflowMarqueeText(_long, key: _fieldKey)));
    final left = _left(tester, _long);
    await tester.pump(const Duration(seconds: 3));
    expect(_left(tester, _long), left);
    expect(tester.getSize(find.byKey(_fieldKey)).width, 120);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(
      _host(
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [Flexible(child: OverflowMarqueeText('fit', key: _fieldKey, enabled: true))],
        ),
        width: 200,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(_fieldKey)).width, lessThan(100));
    final fitted = _left(tester, 'fit');
    await tester.pump(const Duration(seconds: 3));
    expect(_left(tester, 'fit'), fitted);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overflow moves its text at a readable speed and leaves its frame and sibling still', (tester) async {
    _prepare(tester);
    await tester.pumpWidget(
      _host(
        const Row(
          children: [
            SizedBox(width: 120, child: OverflowMarqueeText(_long, key: _fieldKey, enabled: true)),
            Text('time', key: _stillKey),
          ],
        ),
        width: 300,
      ),
    );
    await tester.pump();
    final start = _left(tester, _long);
    final frame = tester.getRect(find.byKey(_fieldKey));
    final sibling = tester.getRect(find.byKey(_stillKey));
    await tester.pump(const Duration(seconds: 1));
    expect(_left(tester, _long), closeTo(start, 0.5), reason: 'initial one-second hold');
    await tester.pump(const Duration(seconds: 1));
    expect(start - _left(tester, _long), closeTo(18, 1));
    expect(tester.getRect(find.byKey(_fieldKey)), frame);
    expect(tester.getRect(find.byKey(_stillKey)), sibling);
    expect(find.text(_long), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('both edges are reached with a hold before the return trip', (tester) async {
    _prepare(tester);
    const text = 'abcdefgh';
    await tester.pumpWidget(_host(const OverflowMarqueeText(text, key: _fieldKey, enabled: true)));
    await tester.pump();
    final start = _left(tester, text);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 3));
    final edge = _left(tester, text);
    final distance = tester.getSize(find.text(text)).width - tester.getSize(find.byKey(_fieldKey)).width;
    expect(start - edge, closeTo(distance, 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_left(tester, text), closeTo(edge, 0.5), reason: 'end hold is not skipped');
    await tester.pump(const Duration(seconds: 1));
    expect(_left(tester, text), greaterThan(edge + 10));
    expect(_left(tester, text), lessThan(start));
  });

  testWidgets('fitting text can become overflowing and fit again without a leftover animation', (tester) async {
    _prepare(tester);
    await tester.pumpWidget(_host(const OverflowMarqueeText('fit', key: _fieldKey, enabled: true)));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(_host(const OverflowMarqueeText(_long, key: _fieldKey, enabled: true)));
    await tester.pump();
    final start = _left(tester, _long);
    await _advance(tester);
    expect(_left(tester, _long), lessThan(start - 10));
    await tester.pumpWidget(_host(const OverflowMarqueeText('fit', key: _fieldKey, enabled: true)));
    final fitted = _left(tester, 'fit');
    await tester.pump(const Duration(seconds: 3));
    expect(_left(tester, 'fit'), fitted);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('enabling and replacing a long label restart from its aligned endpoint', (tester) async {
    _prepare(tester);
    const replacement = 'A different long label with its own readable beginning';
    await tester.pumpWidget(_host(const OverflowMarqueeText(_long, key: _fieldKey)));
    final start = _left(tester, _long);
    await tester.pumpWidget(_host(const OverflowMarqueeText(_long, key: _fieldKey, enabled: true)));
    await _advance(tester);
    expect(_left(tester, _long), lessThan(start - 10));
    await tester.pumpWidget(_host(const OverflowMarqueeText(replacement, key: _fieldKey, enabled: true)));
    await tester.pump();
    expect(_left(tester, replacement), closeTo(start, 0.5));
    await tester.pump(const Duration(seconds: 1));
    expect(_left(tester, replacement), closeTo(start, 0.5));
    await tester.pump(const Duration(seconds: 1));
    expect(_left(tester, replacement), lessThan(start - 10));
    await tester.pumpWidget(_host(const OverflowMarqueeText(replacement, key: _fieldKey)));
    final stopped = _left(tester, replacement);
    await tester.pump(const Duration(seconds: 3));
    expect(_left(tester, replacement), stopped);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('width, style and text scale are remeasured before motion resumes', (tester) async {
    _prepare(tester);
    const text = 'abcdefghij';
    await tester.pumpWidget(_host(const OverflowMarqueeText(text, key: _fieldKey, enabled: true)));
    await _advance(tester);
    expect(_left(tester, text), lessThan(0));
    await tester.pumpWidget(_host(const OverflowMarqueeText(text, key: _fieldKey, enabled: true), width: 300));
    expect(_left(tester, text), closeTo(0, 0.5));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(
      _host(const OverflowMarqueeText(text, key: _fieldKey, enabled: true), width: 300, scale: 2),
    );
    await _advance(tester);
    expect(_left(tester, text), lessThan(-10));
    await tester.pumpWidget(
      _host(
        const OverflowMarqueeText(text, key: _fieldKey, enabled: true, style: TextStyle(fontSize: 10)),
        width: 300,
        scale: 2,
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(_left(tester, text), closeTo(0, 0.5));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('RTL starts at the reading edge and pans in the opposite direction', (tester) async {
    _prepare(tester);
    await tester.pumpWidget(
      _host(const OverflowMarqueeText(_long, key: _fieldKey, enabled: true), direction: TextDirection.rtl),
    );
    await tester.pump();
    final initial = _left(tester, _long);
    final textRight = tester.getTopRight(find.text(_long)).dx;
    final frameRight = tester.getTopRight(find.byKey(_fieldKey)).dx;
    expect(textRight, closeTo(frameRight, 1));
    await _advance(tester);
    expect(_left(tester, _long) - initial, closeTo(18, 1));
  });

  testWidgets('reduced motion, accessibility bold text and disabled tickers stay static', (tester) async {
    _prepare(tester);
    for (final mode in ['reduced', 'bold', 'tickers']) {
      await tester.pumpWidget(_host(const OverflowMarqueeText(_long, key: _fieldKey, enabled: true)));
      await _advance(tester);
      expect(_left(tester, _long), lessThan(-10));
      await tester.pumpWidget(
        _host(
          const OverflowMarqueeText(_long, key: _fieldKey, enabled: true),
          reduced: mode == 'reduced',
          bold: mode == 'bold',
          tickers: mode != 'tickers',
        ),
      );
      final stopped = _left(tester, _long);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(_left(tester, _long), stopped, reason: mode);
      expect(tester.binding.transientCallbackCount, 0, reason: mode);
    }
  });

  testWidgets('a covered route stops and returning to the route allows motion again', (tester) async {
    _prepare(tester);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _host(const OverflowMarqueeText(_long, key: _fieldKey, enabled: true), navigator: navigator),
    );
    await _advance(tester);
    final coveredRoute = navigator.currentState!.push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(seconds: 1),
        reverseTransitionDuration: const Duration(seconds: 1),
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final stopped = _left(tester, _long);
    await tester.pump(const Duration(seconds: 3));
    expect(_left(tester, _long), stopped);
    expect(tester.binding.transientCallbackCount, 0);
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await coveredRoute;
    await _advance(tester);
    expect(_left(tester, _long), lessThan(-10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('backgrounding stops resources and foregrounding restarts visibly', (tester) async {
    _prepare(tester);
    await tester.pumpWidget(_host(const OverflowMarqueeText(_long, key: _fieldKey, enabled: true)));
    await _advance(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    final stopped = _left(tester, _long);
    await tester.pump(const Duration(seconds: 3));
    expect(_left(tester, _long), stopped);
    expect(tester.binding.transientCallbackCount, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await _advance(tester);
    expect(_left(tester, _long), lessThan(-10));
  });

  testWidgets('a retained label outside a scroll viewport stops and can return', (tester) async {
    _prepare(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 100,
          child: SingleChildScrollView(
            controller: scroll,
            child: const Column(
              children: [
                SizedBox(width: 120, height: 40, child: OverflowMarqueeText(_long, key: _fieldKey, enabled: true)),
                SizedBox(height: 500),
              ],
            ),
          ),
        ),
      ),
    );
    await _advance(tester);
    expect(_left(tester, _long), lessThan(-10));
    scroll.jumpTo(200);
    await tester.pump();
    await tester.pump();
    final stopped = _left(tester, _long);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text(_long), findsOneWidget, reason: 'the widget was retained, not disposed by a lazy list');
    expect(_left(tester, _long), stopped);
    expect(tester.binding.transientCallbackCount, 0);
    scroll.jumpTo(0);
    await tester.pump();
    await _advance(tester);
    expect(_left(tester, _long), lessThan(-10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('one semantic label keeps its parent tap and long-press actions', (tester) async {
    _prepare(tester);
    final semantics = tester.ensureSemantics();
    try {
      var taps = 0;
      var holds = 0;
      await tester.pumpWidget(
        _host(
          GestureDetector(
            onTap: () => taps++,
            onLongPress: () => holds++,
            child: const OverflowMarqueeText(_long, key: _fieldKey, enabled: true),
          ),
        ),
      );
      await _advance(tester);
      expect(find.text(_long), findsOneWidget);
      expect(tester.getSemantics(find.byKey(_fieldKey)).label, _long);
      await tester.tap(find.byKey(_fieldKey));
      await tester.pump();
      expect(taps, 1);
      final press = await tester.startGesture(tester.getCenter(find.byKey(_fieldKey)));
      await tester.pump(const Duration(seconds: 1));
      await press.up();
      expect(holds, 1);
      expect(taps, 1);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('disposing during a hold or a trip leaves no ticker or delayed callback', (tester) async {
    _prepare(tester);
    for (final travelling in [false, true]) {
      await tester.pumpWidget(_host(const OverflowMarqueeText(_long, key: _fieldKey, enabled: true)));
      await tester.pump();
      if (travelling) await _advance(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('issue318 active drag pauses running marquee tickers and resumes after scrolling settles', (
    tester,
  ) async {
    _prepare(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SizedBox(
          height: 200,
          child: ListView(
            controller: scroll,
            children: const [
              SizedBox(width: 120, height: 40, child: OverflowMarqueeText(_long, key: _fieldKey, enabled: true)),
              SizedBox(height: 800),
            ],
          ),
        ),
      ),
    );
    await _advance(tester);
    final movedBeforeDrag = _left(tester, _long);
    expect(movedBeforeDrag, lessThan(-10));
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    // Start an active finger drag: isScrollingNotifier becomes true and the
    // marquee ticker stops immediately while the finger is dragging.
    final gesture = await tester.startGesture(const Offset(60, 100));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();
    expect(scroll.position.isScrollingNotifier.value, isTrue);
    final duringDrag = _left(tester, _long);
    await tester.pump(const Duration(seconds: 2));
    expect(_left(tester, _long), closeTo(duringDrag, 0.5), reason: 'marquee must pause while actively scrolling');
    expect(tester.binding.transientCallbackCount, 0, reason: 'no marquee ticker runs during active drag');

    // Release and settle: marquee resumes cleanly once scrolling stops.
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scroll.position.isScrollingNotifier.value, isFalse);
    await _advance(tester);
    expect(_left(tester, _long), lessThan(-10), reason: 'marquee resumes once scrolling finishes');
    expect(tester.takeException(), isNull);
  });

  testWidgets('issue318 resizing width during active drag avoids stale overflow and remeasures on settle', (
    tester,
  ) async {
    _prepare(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget buildAt(double width) => _host(
      SizedBox(
        height: 200,
        child: ListView(
          controller: scroll,
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                height: 40,
                child: const OverflowMarqueeText('abcdefghij', key: _fieldKey, enabled: true),
              ),
            ),
            const SizedBox(height: 800),
          ],
        ),
      ),
      width: 400,
    );

    await tester.pumpWidget(buildAt(120));
    await _advance(tester);
    expect(_left(tester, 'abcdefghij'), lessThan(-10));

    // Start dragging, then narrow mid-drag (must fall back to still without
    // stale SizedBox overflow), then widen to fit and release: remeasures on settle.
    final gesture = await tester.startGesture(const Offset(60, 100));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();
    expect(scroll.position.isScrollingNotifier.value, isTrue);

    await tester.pumpWidget(buildAt(80));
    expect(tester.getSize(find.byKey(_fieldKey)).width, closeTo(80, 0.5));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(buildAt(300));
    expect(tester.getSize(find.byKey(_fieldKey)).width, closeTo(300, 0.5));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scroll.position.isScrollingNotifier.value, isFalse);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.binding.transientCallbackCount, 0, reason: 'remeasured on settle at 300px where text fits');
    expect(tester.takeException(), isNull);
  });
}
