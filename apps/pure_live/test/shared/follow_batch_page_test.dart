import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/follow_batch_page.dart';

import '../qa_capture.dart';
import '../support.dart';

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pumpAndSettle();
}

final class _PreviewSite extends LiveSite with LiveSiteLinks {
  new(this.id);
  @override
  final String id;
  @override
  String get name => id;
  @override
  String? roomIdFromUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri?.host == 'fixture.invalid' && uri!.pathSegments.length == 2 && uri.pathSegments.first == id
        ? uri.pathSegments.last
        : null;
  }
}

Future<AppServices> _previewHost(WidgetTester tester, {FollowBatchFilePicker? picker}) async {
  final services = (await tester.runAsync(testServices))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  await tester.runAsync(loadStrings);
  await prepareQaFonts(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        sitesProvider.overrideWithValue(
          SiteRegistry({
            SiteIds.bilibili: () => _PreviewSite(SiteIds.bilibili),
            SiteIds.huya: () => _PreviewSite(SiteIds.huya),
          }),
        ),
        if (picker != null) followBatchFilePickerProvider.overrideWithValue(picker),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: FollowBatchButton(key: const ValueKey('issue321-open'), rooms: () => const []),
        ),
      ),
    ),
  );
  await _tap(tester, find.byKey(const ValueKey('issue321-open')));
  await _tap(tester, find.text(i18n('follow_batch_import')));
  expect(find.byType(FollowBatchPage), findsOneWidget);
  return services;
}

void main() {
  testWidgets('issue321 export stays scrollable at 320x360 2x before and after unsupported selection error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rooms = [
      LiveRoom(platform: SiteIds.huya, roomId: '12345', nick: 'Synthetic room'),
      LiveRoom(platform: SiteIds.iptv, roomId: 'https://fixture.invalid/live.m3u8?token=SYNTHETIC_ONLY'),
    ];
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      for (final room in rooms) {
        await services.store.follows.add(room);
      }
      return services;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(loadStrings);
    var saves = 0;
    await prepareQaFonts(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          followBatchSaverProvider.overrideWithValue((name, bytes) async {
            saves++;
            return null;
          }),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(useMaterial3: true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: FollowBatchButton(key: const ValueKey('review-open-batch'), rooms: () => rooms, export: true),
          ),
        ),
      ),
    );
    await _tap(tester, find.byKey(const ValueKey('review-open-batch')));
    await _tap(tester, find.text(i18n('follow_batch_export')));
    expect(tester.takeException(), isNull);
    await captureQaFrame(tester, 'issue321-export-narrow-initial');
    final save = find.byKey(const ValueKey('follow-batch-export-save'));
    expect(
      find.descendant(of: save, matching: find.text('导出')),
      findsOneWidget,
      reason: 'The Chinese confirmation must be localized, not a fallback key.',
    );
    expect(save.hitTestable(), findsOneWidget);
    await _tap(tester, save);
    expect(saves, 0, reason: 'Existing unsupported-identity guard must remain before system picker');
    expect(find.byKey(const ValueKey('follow-batch-export-error')).hitTestable(), findsOneWidget);
    await captureQaFrame(tester, 'issue321-export-narrow-error');
    for (var i = 0; i < 2; i++) {
      final row = find.byKey(ValueKey('follow-batch-export-row-$i'));
      await tester.scrollUntilVisible(
        row,
        80,
        scrollable: find
            .descendant(of: find.byKey(const ValueKey('follow-batch-export-scroll')), matching: find.byType(Scrollable))
            .first,
        duration: const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(row).value, isTrue);
    }
    expect(tester.takeException(), isNull);
    final cancel = find.widgetWithText(TextButton, i18n('cancel')).last;
    expect(cancel.hitTestable(), findsOneWidget);
    await _tap(tester, cancel);
    expect(await tester.runAsync(services.store.follows.count), 2);
  });

  testWidgets('issue321 public export reports a generic read failure without opening an empty exporter', (
    tester,
  ) async {
    final room = LiveRoom(platform: SiteIds.huya, roomId: '12345');
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      await services.store.follows.add(room);
      await services.store.database.run('DROP TABLE follows');
      return services;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(loadStrings);
    final messages = <String>[];
    final previous = AppNavigator.toast;
    AppNavigator.toast = messages.add;
    addTearDown(() => AppNavigator.toast = previous);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Scaffold(
            body: FollowBatchButton(key: const ValueKey('review-public-batch'), rooms: () => [room], export: true),
          ),
        ),
      ),
    );
    await _tap(tester, find.byKey(const ValueKey('review-public-batch')));
    await _tap(tester, find.text(i18n('follow_batch_export')));
    expect(tester.takeException(), isNull, reason: 'SQLite details must not escape an unawaited public action');
    expect(find.byKey(const ValueKey('follow-batch-export-save')), findsNothing);
    expect(messages, [i18n('follow_batch_export_failed')]);
    expect(messages.join(), isNot(contains('SqliteException')));
    expect(messages.join(), isNot(contains('DROP TABLE')));
    expect(messages.join(), isNot(contains('no such table')));
  });
  testWidgets('issue321 import preview filters selection and commits only confirmed rooms without playback', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = await _previewHost(tester);
    final input = find.byKey(const ValueKey('follow-batch-input'));
    await tester.ensureVisible(input);
    await tester.enterText(
      input,
      '[直播分享] https://fixture.invalid/bilibili/7\nhttps://fixture.invalid/bilibili/8\nhttps://fixture.invalid/bilibili/7',
    );
    await _tap(tester, find.byKey(const ValueKey('follow-batch-recognize')));
    expect(await tester.runAsync(services.store.follows.count), 0);
    expect(find.byType(LiveVideoView), findsNothing);
    expect(find.byKey(const ValueKey('follow-batch-hidden-selected')), findsNothing);
    final filter = find.byKey(const ValueKey('follow-batch-filter'));
    await tester.ensureVisible(filter);
    await tester.enterText(filter, '7');
    await _tap(tester, find.byKey(const ValueKey('follow-batch-invert')));
    expect(find.text('筛选外另有 1 项已选中').hitTestable(), findsOneWidget);
    await captureQaFrame(tester, 'issue321-import-filtered-preview');
    await _tap(tester, find.byKey(const ValueKey('follow-batch-commit')));
    expect(find.byType(FollowBatchPage), findsNothing);
    final followed = (await tester.runAsync(services.store.follows.all))!;
    expect(followed.map((r) => r.roomId), ['8']);
    expect(find.byType(LiveVideoView), findsNothing);
  });
  testWidgets('issue321 explicit file preview cancellation imports neither accounts nor rooms', (tester) async {
    var reads = 0;
    final services = await _previewHost(
      tester,
      picker: (maxBytes) async {
        reads++;
        return (
          name: 'synthetic-follows.json',
          bytes: Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'schema': 'fixture-only',
                'followUsers': [
                  {'siteId': 'bilibili', 'roomId': '99', 'userName': '课程房间'},
                ],
                'accounts': {'cookie': 'SYNTHETIC_ONLY'},
              }),
            ),
          ),
        );
      },
    );
    await _tap(tester, find.byKey(const ValueKey('follow-batch-file')));
    expect(reads, 1);
    expect(find.textContaining('synthetic-follows.json'), findsOneWidget);
    expect(find.byKey(const ValueKey('follow-batch-source-summary')), findsOneWidget);
    expect(find.byKey(const ValueKey('follow-batch-input')), findsNothing);
    expect(await tester.runAsync(services.store.follows.count), 0);
    expect(find.textContaining('SYNTHETIC_ONLY'), findsNothing);
    await captureQaFrame(tester, 'issue321-import-file-preview');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(await tester.runAsync(services.store.follows.count), 0);
    expect(find.byType(LiveVideoView), findsNothing);
  });
  testWidgets('issue321 a late file-picker result cannot replace newly edited input', (tester) async {
    final picked = Completer<({String name, Uint8List bytes})?>();
    final services = await _previewHost(tester, picker: (_) => picked.future);
    await _tap(tester, find.byKey(const ValueKey('follow-batch-file')));
    final input = find.byKey(const ValueKey('follow-batch-input'));
    await tester.ensureVisible(input);
    await tester.enterText(input, '42');
    picked.complete((
      name: 'late.json',
      bytes: Uint8List.fromList(utf8.encode('[{"siteId":"bilibili","roomId":"99"}]')),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.text('late.json'), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, '42');
    expect(await tester.runAsync(services.store.follows.count), 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
  });
}
