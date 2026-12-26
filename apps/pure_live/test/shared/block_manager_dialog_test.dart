import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/danmaku/block_manager.dart';

import '../support.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

Future<AppServices> _pump(
  WidgetTester tester, {
  List<String> keywords = const [],
  List<String> users = const [],
  bool showUsers = false,
  Size size = const Size(393, 852),
  double scale = 1,
  bool directional = false,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(() async {
    final services = await testServices();
    await services.store.blockLists.replaceAll(BlockKind.keyword, keywords);
    await services.store.blockLists.replaceAll(BlockKind.user, users);
    return services;
  }))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  final strings = (await tester.runAsync(loadStrings))!;
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('block-qa-capture'),
      child: ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: LiveTheme(
              primaryColor: LiveTheme.brandBlue,
              fontFamily: Platform.environment['PURELIVE_FEEDBACK_FONT'] == null ? null : 'BlockNotoQA',
            ).light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                navigationMode: directional ? NavigationMode.directional : NavigationMode.traditional,
              ),
              child: child!,
            ),
            home: Scaffold(body: DanmakuBlockManager(showUsers: showUsers)),
          ),
        ),
      ),
    ),
  );
  if (settle) await _settle(tester);
  return services;
}

Future<void> _open(WidgetTester tester, BlockKind kind) async {
  final entry = find.byKey(ValueKey('block-manage-${kind.name}'));
  await tester.ensureVisible(entry);
  await tester.pumpAndSettle();
  await tester.tap(entry);
  await _settle(tester);
}

Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.byType(DialogCancelButton));
  await _settle(tester);
}

Future<List<String>> _list(WidgetTester tester, AppServices services, BlockKind kind) async =>
    (await tester.runAsync(() => services.store.blockLists.list(kind)))!;

Future<void> _png(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('block-qa-capture')));
  final bytes = (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final bytes = data!.buffer.asUint8List();
    final output = Platform.environment['PURELIVE_BLOCK_QA_OUT'];
    if (output != null) {
      final folder = await Directory(output).create(recursive: true);
      await File('${folder.path}/block-$name.png').writeAsBytes(bytes);
    }
    return bytes;
  }))!;
  expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
}

void main() {
  setUpAll(() async {
    if (Platform.environment['PURELIVE_BLOCK_QA_OUT'] != null) {
      final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      for (final font in manifest.cast<Map<String, dynamic>>()) {
        final loader = FontLoader(font['family'] as String);
        for (final asset in (font['fonts'] as List).cast<Map<String, dynamic>>()) {
          loader.addFont(rootBundle.load(asset['asset'] as String));
        }
        await loader.load();
      }
    }
    final path = Platform.environment['PURELIVE_FEEDBACK_FONT'];
    if (path != null) {
      final bytes = await File(path).readAsBytes();
      await (FontLoader('BlockNotoQA')..addFont(Future.syncValue(bytes.buffer.asByteData()))).load();
    }
  });

  testWidgets('issue320 counted entries keep both large lists out of the main settings page', (tester) async {
    await _pump(
      tester,
      keywords: List.generate(75, (index) => 'word $index'),
      users: List.generate(60, (index) => 'viewer $index'),
    );
    expect(find.byKey(const ValueKey('block-manage-keyword')), findsOneWidget);
    expect(find.byKey(const ValueKey('block-manage-user')), findsOneWidget);
    expect(find.byType(BlockChip), findsNothing);
    expect(find.byKey(const ValueKey('block-entry-dialog-keyword')), findsNothing);
    await _open(tester, BlockKind.keyword);
    expect(find.byKey(const ValueKey('block-entry-dialog-keyword')), findsOneWidget);
    expect(find.byKey(const ValueKey('block-entry-keyword-word 0')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('block-entry-keyword-word 74')),
      findsNothing,
      reason: 'unseen rows must be virtualized',
    );
  });

  testWidgets('search is literal, case insensitive and scoped to its own list', (tester) async {
    final words = ['prefix [literal]', 'a.*b', 'ordinary', '/a+/'];
    final services = await _pump(tester, keywords: words, users: ['Alice', 'a.*b']);
    await _open(tester, BlockKind.keyword);
    final field = find.byKey(const ValueKey('block-entry-search-keyword'));
    await tester.enterText(field, '.*');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('block-entry-keyword-a.*b')), findsOneWidget);
    expect(find.byKey(const ValueKey('block-entry-keyword-ordinary')), findsNothing);
    await tester.enterText(field, 'PREFIX [');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('block-entry-keyword-prefix [literal]')), findsOneWidget);
    await tester.enterText(field, 'no match');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('block-search-empty')), findsOneWidget);
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('block-entry-keyword-ordinary')), findsOneWidget);
    expect(await _list(tester, services, BlockKind.keyword), words);
    await _close(tester);
    await _open(tester, BlockKind.user);
    await tester.enterText(find.byKey(const ValueKey('block-entry-search-user')), '.*');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('block-entry-user-a.*b')), findsOneWidget);
    expect(find.byKey(const ValueKey('block-entry-keyword-a.*b')), findsNothing);
  });

  testWidgets('filtered removal has a visible undo restoring full source order without cross-kind edits', (
    tester,
  ) async {
    final services = await _pump(tester, keywords: ['alpha', 'middle target', 'omega'], users: ['middle target']);
    await _open(tester, BlockKind.keyword);
    await tester.enterText(find.byKey(const ValueKey('block-entry-search-keyword')), 'target');
    await tester.pumpAndSettle();
    await tester.tap(find.text('middle target'));
    expect(await _list(tester, services, BlockKind.keyword), ['alpha', 'middle target', 'omega']);
    final remove = find.byKey(const ValueKey('block-entry-remove-keyword-middle target'));
    expect(tester.getSize(remove).height, greaterThanOrEqualTo(48));
    await tester.tap(remove);
    await _settle(tester);
    expect(await _list(tester, services, BlockKind.keyword), ['alpha', 'omega']);
    expect(find.byKey(const ValueKey('block-undo-snack')).hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-toast-action')));
    await _settle(tester);
    expect(await _list(tester, services, BlockKind.keyword), ['alpha', 'middle target', 'omega']);
    expect(await _list(tester, services, BlockKind.user), ['middle target']);
    await tester.tap(remove);
    await _settle(tester);
    await tester.runAsync(() => services.store.blockLists.add(BlockKind.keyword, 'MIDDLE TARGET'));
    await tester.tap(find.byKey(const ValueKey('app-toast-action')));
    await _settle(tester);
    expect(await _list(tester, services, BlockKind.keyword), ['alpha', 'omega', 'MIDDLE TARGET']);
  });

  testWidgets('showUsers opens the user list once and does not reopen after close', (tester) async {
    await _pump(
      tester,
      keywords: List.generate(100, (index) => 'word $index'),
      users: ['Alice', 'Bob'],
      showUsers: true,
    );
    expect(find.byKey(const ValueKey('block-entry-dialog-user')), findsOneWidget);
    expect(find.byKey(const ValueKey('block-entry-user-Alice')).hitTestable(), findsOneWidget);
    await _close(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const ValueKey('block-entry-dialog-user')), findsNothing);
  });

  testWidgets('leaving a showUsers host does not leave a late dialog or active animation', (tester) async {
    await _pump(tester, showUsers: true, settle: false);
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    expect(find.byKey(const ValueKey('block-entry-dialog-user')), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('large source updates stay virtualized and matching results follow the store', (tester) async {
    final services = await _pump(
      tester,
      keywords: List.generate(1200, (index) => 'word $index'),
      users: List.generate(860, (index) => 'viewer $index'),
    );
    await _open(tester, BlockKind.keyword);
    final rows = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> && (widget.key! as ValueKey<String>).value.startsWith('block-entry-keyword-'),
    );
    expect(rows.evaluate().length, lessThan(30));
    await tester.enterText(find.byKey(const ValueKey('block-entry-search-keyword')), 'word 1199');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('block-entry-keyword-word 1199')), findsOneWidget);
    await tester.runAsync(() => services.store.blockLists.replaceAll(BlockKind.keyword, ['word 1199 updated']));
    await _settle(tester);
    expect(find.byKey(const ValueKey('block-entry-keyword-word 1199')), findsNothing);
    expect(find.byKey(const ValueKey('block-entry-keyword-word 1199 updated')), findsOneWidget);
    await _close(tester);
    await tester.runAsync(() => services.store.blockLists.add(BlockKind.keyword, 'after close'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow large text and a keyboard keep the list and close action reachable', (tester) async {
    final services = await _pump(
      tester,
      size: const Size(320, 640),
      scale: 2,
      keywords: ['很长的屏蔽关键词但依然可以管理'],
      users: ['测试观众'],
    );
    await _open(tester, BlockKind.keyword);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('block-entry-search-keyword'));
    await tester.ensureVisible(field);
    await tester.enterText(field, '关键词');
    await tester.pumpAndSettle();
    expect(find.byType(DialogCancelButton).hitTestable(), findsOneWidget);
    final remove = find.byKey(const ValueKey('block-entry-remove-keyword-很长的屏蔽关键词但依然可以管理'));
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await _settle(tester);
    expect(find.byKey(const ValueKey('block-undo-snack')).hitTestable(), findsOneWidget);
    expect(find.byType(DialogCancelButton).hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-toast-action')));
    await _settle(tester);
    expect(await _list(tester, services, BlockKind.keyword), ['很长的屏蔽关键词但依然可以管理']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('directional focus can reach and activate a remove control', (tester) async {
    final services = await _pump(
      tester,
      size: const Size(1280, 720),
      directional: true,
      users: ['TV viewer'],
      showUsers: true,
    );
    final button = find.byKey(const ValueKey('block-entry-remove-user-TV viewer'));
    final icon = find.descendant(of: button, matching: find.byType(Icon)).first;
    for (var attempt = 0; attempt < 10 && !Focus.of(tester.element(icon)).hasPrimaryFocus; attempt++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(Focus.of(tester.element(icon)).hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(await _list(tester, services, BlockKind.user), isEmpty);
  });

  testWidgets('large text has room for the full add-button label', (tester) async {
    await _pump(tester, size: const Size(320, 640), scale: 3);
    final button = find.byKey(const ValueKey('live-play-block-add'));
    final text = find.descendant(of: button, matching: find.byType(Text));
    final paragraph = tester.renderObject<RenderParagraph>(text);
    final textHeight = paragraph.getMaxIntrinsicHeight(tester.getSize(text).width);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(textHeight));
  });

  for (final shot in ['main', 'keywords', 'users-undo', 'narrow-large']) {
    testWidgets('block manager visual QA $shot', (tester) async {
      await _pump(
        tester,
        size: shot == 'narrow-large' ? const Size(320, 640) : const Size(393, 852),
        scale: shot == 'narrow-large' ? 2 : 1,
        keywords: shot == 'main'
            ? List.generate(75, (index) => '屏蔽关键词$index')
            : ['剧透', r'/^[0-9]+$/', 'a.*b', '请保持友善交流'],
        users: shot == 'main' ? List.generate(60, (index) => '测试观众$index') : ['路人甲', '观众乙', '频道助手', 'Viewer123'],
      );
      if (shot == 'narrow-large') {
        await _open(tester, BlockKind.keyword);
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        final field = find.byKey(const ValueKey('block-entry-search-keyword'));
        await tester.ensureVisible(field);
        await tester.enterText(field, '剧透');
        await tester.pumpAndSettle();
        expect(find.byType(DialogCancelButton).hitTestable(), findsOneWidget);
      }
      if (shot == 'keywords') await _open(tester, BlockKind.keyword);
      if (shot == 'users-undo') {
        await _open(tester, BlockKind.user);
        await tester.tap(find.byKey(const ValueKey('block-entry-remove-user-观众乙')));
        await _settle(tester);
      }
      await _png(tester, shot);
    });
  }
}
