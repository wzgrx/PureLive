import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(
  WidgetTester tester,
  WidgetBuilder dialog, {
  Size size = const Size(740, 520),
  double scale = 2,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: const LiveTheme().light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(context: context, builder: dialog),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('opt-in keeps ordinary-height title and actions fixed while the body scrolls', (tester) async {
    await _open(
      tester,
      (context) => AppDialog(
        title: 'Size',
        allowShortViewportScroll: true,
        content: Column(children: [for (var i = 0; i < 30; i++) Text('Item $i')]),
        actions: [TextButton(onPressed: () {}, child: const Text('Apply'))],
      ),
    );
    expect(find.byKey(const ValueKey('app-dialog-compact-scroll')), findsNothing);
    final title = tester.getRect(find.text('Size'));
    final action = tester.getRect(find.text('Apply'));
    await tester.drag(find.byKey(const ValueKey('app-dialog-body')), const Offset(0, -180));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(find.text('Size')), title);
    expect(tester.getRect(find.text('Apply')), action);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an open field retains its controller and focus through IME fallback and back', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final applied = <String>[];
    await _open(
      tester,
      (context) => AppDialog(
        title: 'Size',
        allowShortViewportScroll: true,
        onEnter: () => applied.add(controller.text),
        content: TextField(controller: controller),
        actions: [
          const DialogCancelButton(label: 'Cancel'),
          DialogActionButton(label: 'Apply', onPressed: () => applied.add(controller.text)),
        ],
      ),
    );
    expect(find.byKey(const ValueKey('app-dialog-compact-scroll')), findsNothing);
    await tester.enterText(find.byType(TextField), '99');
    final inputState = tester.state(find.byType(TextField));
    final focused = FocusManager.instance.primaryFocus;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byKey(const ValueKey('app-dialog-compact-scroll')), findsOneWidget);
    expect(tester.state(find.byType(TextField)), same(inputState));
    expect(FocusManager.instance.primaryFocus, same(focused));
    expect(controller.text, '99');
    tester.view.resetViewInsets();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byKey(const ValueKey('app-dialog-compact-scroll')), findsNothing);
    expect(tester.state(find.byType(TextField)), same(inputState));
    expect(FocusManager.instance.primaryFocus, same(focused));
    Focus.of(tester.element(find.text('Apply'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(applied, ['99']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(AppDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bounded virtual list keeps its own scroll viewport even when opt-in is set', (tester) async {
    await _open(
      tester,
      (context) => AppDialog(
        title: 'Items',
        allowShortViewportScroll: true,
        scrollable: false,
        content: ListView.builder(itemCount: 100, itemExtent: 48, itemBuilder: (context, index) => Text('Item $index')),
        actions: [TextButton(onPressed: () {}, child: const Text('Close'))],
      ),
      size: const Size(740, 320),
      scale: 1,
    );
    expect(find.byKey(const ValueKey('app-dialog-compact-scroll')), findsNothing);
    expect(find.text('Item 0'), findsOneWidget);
    final title = tester.getRect(find.text('Items'));
    await tester.drag(find.byType(ListView), const Offset(0, -144));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Item 0'), findsNothing);
    expect(tester.getRect(find.text('Items')), title);
    expect(tester.takeException(), isNull);
  });
}
