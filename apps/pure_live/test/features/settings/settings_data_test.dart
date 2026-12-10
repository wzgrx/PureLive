// Wave 3 D6 Data, Cache, Download, Diagnostics & Configuration Preview tests
// (ST-202..ST-206).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/backup/backup_page.dart';
import 'package:pure_live/features/backup/log_page.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/routes/route_path.dart';

import '../../support.dart';
import 'settings_harness.dart';

Finder _text(String text) => find.text(text);

Finder _inRow(String id, Finder matching) => find.descendant(of: settingsRow(id), matching: matching);

SettingsRow _rowWidget(WidgetTester tester, String id) => tester.widget<SettingsRow>(
  find.descendant(of: settingsRow(id), matching: find.byType(SettingsRow), matchRoot: true).first,
);

void main() {
  setUpAll(loadStrings);

  group('D6 cache, storage and download (ST-202..ST-205)', () {
    testWidgets('cache in Basic with red clear & recount icon; download in Advanced with folder picker', (
      tester,
    ) async {
      final h = await pumpSettings(
        tester,
        height: 3600,
        arguments: 'cache',
        overrides: [downloadDirectoryPickerProvider.overrideWithValue(() async => Directory.systemTemp.path)],
      );
      expectInOrder(tester, [
        for (final id in ['cache_size', 'refresh_covers_now', 'clear_cache']) settingsRow(id),
      ]);
      // Download directory lives inside collapsible D6 Advanced.
      expect(settingsRow('download_directory'), findsNothing);
      expect(_inRow('cache_size', _text(withoutOrphan('临时缩略图和表情文件；点一下重新计算'))), findsOneWidget);
      expect(_inRow('cache_size', find.byIcon(AppIcons.settingsRecount)), findsOneWidget);
      for (final id in ['refresh_covers_now', 'clear_cache']) {
        expect(_inRow(id, find.byIcon(Icons.chevron_right_rounded)), findsNothing, reason: id);
      }
      expect(
        _rowWidget(tester, 'clear_cache').titleColor,
        Theme.of(tester.element(settingsRow('clear_cache'))).colorScheme.error,
      );

      await expandSettingsAdvanced(tester, 'settings-advanced-general');
      expectInOrder(tester, [settingsRow('download_directory'), settingsRow('download_reset')]);
      expect(_inRow('download_directory', _text('默认')), findsOneWidget);
      expect(_text(withoutOrphan('下载目录用于安装包、下载的文件和字体；录制文件的位置在录制设置里。')), findsOneWidget);
      expect(_rowWidget(tester, 'download_reset').enabled, isFalse);
      expect(_inRow('download_reset', _text(withoutOrphan('现在用的就是默认目录'))), findsOneWidget);

      await tapSettings(tester, settingsRow('download_directory'));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();
      }
      expect(h.settings.get(Settings.downloadDirectoryPath), Directory.systemTemp.path);
      expect(_inRow('download_directory', _text('自定义')), findsOneWidget);
      expect(_rowWidget(tester, 'download_reset').enabled, isTrue);
      await tapSettings(tester, settingsRow('download_reset'));
      expect(h.settings.get(Settings.downloadDirectoryPath), '');
      expect(h.toasts, ['下载目录已更新', '下载目录已更新']);
    });

    testWidgets('ST-205: unavailable download directory picker shows explicit disabled reason', (tester) async {
      await pumpSettings(tester, height: 3600, arguments: 'cache');
      await expandSettingsAdvanced(tester, 'settings-advanced-general');
      expect(_rowWidget(tester, 'download_directory').enabled, isFalse);
      expect(_rowWidget(tester, 'download_directory').disabledReason, isNotNull);
    });

    testWidgets('clearing cache asks first and explains what stays', (tester) async {
      await pumpSettings(tester, height: 3600, arguments: 'cache');
      await tapSettings(tester, settingsRow('clear_cache'));
      expect(_text('确认清空本地缓存？'), findsOneWidget);
      expect(find.textContaining('录制、下载、字体和 IPTV 数据会完整保留'), findsOneWidget);
      await tapSettings(tester, find.text('取消'));
      expect(_text('确认清空本地缓存？'), findsNothing);
    });

    test('sizes read like 3.x', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(12939428), '12.34 MB');
    });
  });

  group('D6 Advanced Diagnostics & configuration preview (ST-206)', () {
    testWidgets('diagnostics subpage holds Logs and ConfigPreview; legacy route stays intact', (tester) async {
      await pumpSettings(tester, height: 3600, arguments: 'general');
      await expandSettingsAdvanced(tester, 'settings-advanced-general');
      await tapSettings(tester, settingsRow('diagnostics_entry'));
      expect(find.byKey(const ValueKey('settings-section-view-diagnostics')), findsOneWidget);
      expectInOrder(tester, [settingsRow('diagnostics_logs'), settingsRow('diagnostics_config_preview')]);
      expect(SettingsSection.log.route, RoutePath.kLogs);

      await tapSettings(tester, settingsRow('diagnostics_logs'));
      expect(find.byType(LogPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);

      await tapSettings(tester, settingsRow('diagnostics_config_preview'));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('settings-config-scroll')), findsOneWidget);
    });

    testWidgets('legacy configPreview deep link opens centered 820px preview with counts and tree', (tester) async {
      await pumpSettings(tester, width: 1280, height: 1200, arguments: 'configPreview');
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }
      expect(find.widgetWithText(AppBar, '本地配置预览'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-config-backup')), findsOneWidget);
      for (final label in ['favorites', 'history', 'tags', 'config_modules']) {
        expect(find.byKey(ValueKey('settings-config-stat-$label')), findsOneWidget);
      }
      expect(findWords('这里不显示账号 Cookie 和 WebDAV 设置'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('json-tree-app')),
          matching: find.byKey(const ValueKey('settings-config-scroll')),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('json-tree-app')), findsOneWidget);
      expect(find.byKey(const ValueKey('json-tree-app/autoRefreshTime')), findsOneWidget);
      await tapSettings(tester, find.byKey(const ValueKey('json-tree-app')));
      expect(find.byKey(const ValueKey('json-tree-app/autoRefreshTime')), findsNothing);
      expect(find.byKey(const ValueKey('json-tree-cookie')), findsNothing);
    });

    testWidgets('the config preview app bar action opens BackupPage inside the Settings content pane', (tester) async {
      final directory = (await tester.runAsync(() => Directory.systemTemp.createTemp('purelive-cfg-backup-')))!;
      addTearDown(() {
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });
      await pumpSettings(
        tester,
        width: 1280,
        height: 1200,
        arguments: 'configPreview',
        overrides: [backupDefaultFolderProvider.overrideWithValue(() async => directory)],
      );
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('settings-config-backup')));
      await settleSettingsFiles(tester);
      expect(find.byType(BackupPage), findsOneWidget);
    });

    testWidgets('the tree on its own: types and colours from the theme', (tester) async {
      final data = <String, Object?>{
        'backupVersion': 4,
        'app': {
          'name': 'x',
          'on': true,
          'list': ['a', 'b'],
        },
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(slivers: [JsonTreeSliver(data: data)]),
          ),
        ),
      );
      expect(find.text('backupVersion: 4', findRichText: true), findsOneWidget);
      expect(find.text('list: Array<String>[2]', findRichText: true), findsOneWidget);
      expect(find.byKey(const ValueKey('json-tree-app/list/0')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('json-tree-app/list')));
      await tester.pump();
      expect(find.byKey(const ValueKey('json-tree-app/list/0')), findsOneWidget);
    });
  });
}
