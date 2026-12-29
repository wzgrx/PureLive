import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets(
    'Reordering never changes the feed, and reopening uses a visible default',
    (t) async {
      final book = (await t.runAsync(() => Atlas64.load()))!;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final image = MemoryImage(File('samples/brand.png').readAsBytesSync());
      Map page = {}, device = {};
      Set<String>? favorites;
      final actions = <String>[];
      Map<String, String> inventory = {};
      Future<void> open(
        String screen, {
        String profile = 'android',
        String? edit,
      }) async {
        final spec =
            book.keys[(screen.startsWith('tv.') ? screen : 'route.' + screen) +
                '--' +
                profile]!;
        t.view.physicalSize = Size(spec.width, spec.height);
        await t.pumpWidget(
          MaterialApp(
            home: SurfaceFrame64(
              key: UniqueKey(),
              spec: spec,
              initial: page,
              onInventory: (v) => inventory = v,
              chrome: device,
              previewTool: edit,
              reduce: true,
              onSave: (v) => page = v,
              onChrome: (v) => device = v,
              image: (_) => image,
              onAction: actions.add,
              followedAreas: favorites,
              onFollowedAreas: (set) => favorites = set,
            ),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 520));
        expect(t.takeException(), isNull, reason: '$screen/$profile');
      }

      Finder label(String s) => find.text(s, findRichText: true);
      await open('Areas', profile: 'narrow');
      await t.tap(find.byTooltip('关注分区 · 户外'));
      await t.pumpAndSettle();
      expect(favorites, contains('户外'));
      expect(actions, isEmpty);
      await open('FavoriteAreas');
      expect(find.byTooltip('取消关注分区 · 户外'), findsOneWidget);
      await t.tap(find.byTooltip('取消关注分区 · 户外'));
      await t.pumpAndSettle();
      expect(label('户外'), findsNothing);
      expect(favorites, isNot(contains('户外')));
      await t.tap(find.byTooltip('抖音 · 补充分区'));
      await t.pumpAndSettle();
      expect(actions.last, 'ui.discover.custom-area');
      expect(inventory.containsKey('button:customArea'), isTrue);
      favorites = null;
      page = {};
      device = {};

      Future<void> drag(String name, Offset dest) async {
        final origin = t.getCenter(label(name).first);
        final finger = await t.startGesture(origin);
        await t.pump(const Duration(milliseconds: 680));
        await finger.moveTo(dest);
        await t.pump(const Duration(milliseconds: 120));
        await finger.up();
        await t.pump();
        await t.pump(const Duration(milliseconds: 320));
        expect(t.takeException(), isNull);
      }

      await open('Favorite');
      // Exercise the actual top-right button, not just a preview parameter.
      for (final route in ['RecordPage', 'Recorder']) {
        for (final profile in [
          'android',
          'narrow',
          'land',
          'iosland',
          'ipad',
          'windows',
        ]) {
          page = {};
          device = {};
          await open(route, profile: profile);
          expect(
            inventory.keys.where((id) => id.startsWith('choice:录制任务')),
            isEmpty,
          );
          expect(inventory['tab:files'], contains('已保存文件'));
          if (profile == 'land' || profile == 'iosland') {
            expect(label('异常').hitTestable(), findsOneWidget, reason: profile);
            expect(label('存储位置').hitTestable(), findsOneWidget, reason: profile);
          }
          await t.tap(find.byTooltip('编辑工具栏'));
          await t.pumpAndSettle();
          expect(label('区域布局'), findsOneWidget, reason: route + '/' + profile);
          for (final old in ['工具库', '在画面上调整', '移除快捷入口', '固定到主导航', '上 · 左']) {
            expect(label(old), findsNothing);
          }
          for (final title in [
            '01  录制页头',
            '02  管理与筛选',
            '03  录制清单',
            '04  主导航',
          ]) {
            await t.scrollUntilVisible(
              label(title),
              100,
              scrollable: find
                  .descendant(
                    of: find.byKey(const ValueKey('area-panel-null')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
              maxScrolls: 10,
            );
            expect(label(title), findsOneWidget);
          }
          await t.tap(label('取消').last);
          await t.pumpAndSettle();
          expect(label('工具库'), findsNothing);
        }
      }
      page = {};
      await open('RecordPage');
      final firstWidth = t.getSize(label('阿岚在路上')).width;
      await drag('已保存文件', const Offset(210, 24));
      expect(page['workspace']['zoneItems']['tab:files'].first, 0);
      expect(label('已保存文件'), findsOneWidget);
      await t.tap(label('已保存文件'));
      await t.pumpAndSettle();
      expect(label('本地录像'), findsOneWidget);
      await t.tap(label('录制任务').first);
      await t.pumpAndSettle();
      expect(t.getSize(label('阿岚在路上')).width, firstWidth);
      await drag('已保存文件', const Offset(257, 818));
      expect(page['workspace']['zoneItems']['tab:files'].first, 3);
      await drag('已保存文件', const Offset(188, 83));
      expect(page['workspace']['zoneItems']['tab:files'].first, 1);
      await open('RecordPage', edit: 'dock');
      expect(label('区域布局'), findsOneWidget);
      await t.tap(label('03  录制清单'));
      await t.pumpAndSettle();
      await t.tap(label('隐藏'));
      await t.pumpAndSettle();
      await t.tap(label('取消'));
      await t.pumpAndSettle();
      expect(page['workspace']['recordCover'], isNull);
      page = {
        'rails': [
          <String>[],
          ['scan'],
          ['reload'],
          ['settings'],
        ],
      };
      await open('Recorder');
      expect(
        inventory.keys,
        containsAll(['tool:scan', 'tool:reload', 'tool:settings']),
      );
      expect(find.byTooltip('刷新'), findsOneWidget);
      await t.tap(find.byTooltip('编辑工具栏'));
      await t.pumpAndSettle();
      await t.tap(label('完成'));
      await t.pumpAndSettle();
      expect(page['rails'], [
        ['scan', 'reload', 'settings'],
        [],
        [],
        [],
      ]);
      page = {};
      device = {};
      await open('Popular', profile: 'phone360');
      expect(find.byTooltip('全部平台').hitTestable(), findsOneWidget);
      await open('Favorite');
      await drag('已开播', t.getCenter(label('未开播')));
      expect(page['workspace']['tabs'], ['rerun', 'offline', 'live']);
      await open('Favorite');
      expect(label('风起雪山，等日照金山'), findsOneWidget);
      final width = t.getSize(find.byType(GridView).first).width;
      await drag('录播', const Offset(127, 72));
      expect(page['workspace']['zoneItems']['tab:rerun'].first, 1);
      expect(page['workspace']['zoneItems'].containsKey('tab:live'), isFalse);
      await drag('未开播', const Offset(196, 815));
      expect(page['workspace']['zoneItems']['tab:offline'].first, 3);
      expect(page['workspace']['zoneItems']['tab:rerun'].first, 1);
      expect(t.getSize(find.byType(GridView).first).width, width);
      await open('Favorite');
      expect(label('已开播'), findsOneWidget);
      expect(label('录播'), findsOneWidget);
      expect(
        t.getCenter(label('录播')).dy,
        greaterThan(t.getCenter(label('已开播')).dy),
      );
      await open('Favorite', edit: 'zones');
      expect(label('区域布局'), findsOneWidget);
      for (final title in ['01  页头栏目', '02  筛选工具', '03  房间卡片', '04  主导航']) {
        expect(label(title), findsOneWidget);
      }
      await t.tap(label('取消'));
      await t.pumpAndSettle();
      await open('Favorite', edit: 'arrange');
      expect(label('自定义布局'), findsOneWidget);
      await t.tap(find.byTooltip('移除入口').first);
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(find.byTooltip('撤销'));
      await t.pump();
      await t.tap(label('取消'));
      await t.pumpAndSettle();
      expect(page['workspace']['tabs'], ['rerun', 'offline', 'live']);
      device = {};
      for (final screen in [
        'Favorite',
        'Popular',
        'Areas',
        'FavoriteAreas',
        'History',
        'RecordPage',
        'ReplayArchives',
      ]) {
        for (final profile in ['android', 'narrow', 'land', 'windows']) {
          for (int edge = 0; edge < 4; edge++) {
            page = {
              'workspace': {
                'headDock': edge,
                'align': edge % 3,
                'columns@live': 6,
                'tabs': ['iptv'],
              },
            };
            device = {'navSide': edge == 0 ? 4 : edge};
            await open(screen, profile: profile);
          }
          await open(screen, profile: profile, edit: 'arrange');
          expect(label('自定义布局'), findsOneWidget);
        }
      }
      device = {};
      page = {};
      await open('Favorite');
      final originalWidth = t.getSize(find.byType(GridView).first).width;
      final press = await t.startGesture(t.getCenter(label('未开播')));
      await t.pump(const Duration(milliseconds: 510));
      await press.moveTo(const Offset(194, 425));
      await t.pump();
      for (final removed in ['上 · 左', '固定到主导航', '下 · 中', '移至主菜单']) {
        expect(label(removed), findsNothing);
      }
      await press.up();
      await t.pumpAndSettle();
      expect(device, isEmpty);
      expect(page, isEmpty);
      expect(t.getSize(find.byType(GridView).first).width, originalWidth);
      await drag('热门', const Offset(118, 70));
      expect(device['zoneItems']['nav:Popular'].first, 1);
      expect(device['bar'], isNull);
      for (final profile in ['tv', 'tvwide', 'fire']) {
        device = {
          'tvSide': 1,
          'bar': ['Popular', 'Favorite', 'Settings', 'Search'],
        };
        await open('tv.route.Initial', profile: profile);
        await open('tv.route.Initial', profile: profile, edit: 'nav');
        expect(label('电视导航'), findsOneWidget);
      }
      page = {};
      device = {};
      await open('Favorite', edit: 'items');
      Future<void> pressChoice(String value) async {
        final target = label(value).hitTestable().last;
        await t.tap(target);
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
      }

      await pressChoice('01  页头栏目');
      await pressChoice('已开播');
      await pressChoice('筛选工具');
      await pressChoice('靠右');
      await pressChoice('12');
      await pressChoice('A');
      await t.tap(find.byTooltip('锁定此项'));
      await t.pump();
      await pressChoice('完成');
      await t.pumpAndSettle();
      expect(page['workspace']['zoneItems']['tab:live'].take(5).toList(), [
        1,
        2,
        3,
        1,
        1,
      ]);
      await open('Favorite');
      await drag('已开播', const Offset(211, 815));
      expect(page['workspace']['zoneItems']['tab:live'].first, 1);
      await open('Favorite', edit: 'items');
      await pressChoice('02  筛选工具');
      await pressChoice('已开播');
      await t.tap(find.byTooltip('解锁此项'));
      await t.pump();
      await pressChoice('页头栏目');
      await pressChoice('取消');
      await t.pumpAndSettle();
      expect(page['workspace']['zoneItems']['tab:live'].first, 1);
      expect(page['workspace']['zoneItems']['tab:live'][4], 1);
      page = {
        'workspace': {'frozen': 1},
      };
      await open('Favorite');
      await drag('未开播', const Offset(22, 421));
      expect(page['workspace']['zoneItems'], isNull);
      await t.tap(label('录播'));
      await t.pumpAndSettle();
      expect(label('漫步滨海湾花园'), findsOneWidget);
      page = {};
      device = {};
      for (final screen in [
        'Favorite',
        'Popular',
        'Areas',
        'Search',
        'LivePlay',
        'History',
        'Multiview',
        'Settings',
        'ArchivePlayer',
      ]) {
        for (final profile in ['android', 'land', 'narrow', 'windows']) {
          final key = 'route.' + screen + '--' + profile;
          if (!book.keys.containsKey(key)) continue;
          page = {};
          device = {};
          await open(screen, profile: profile);
          final actionKeys = inventory.keys.toList();
          final places = <String, dynamic>{};
          for (final (i, k) in actionKeys.take(12).indexed) {
            places[k] = [i % 2, i % 3, i % 6, i % 5, 0, i + 1];
          }
          page = {
            'workspace': {'zoneItems': places},
          };
          device = {'zoneItems': places};
          await open(screen, profile: profile);
        }
      }

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 1));
    },
  );
}
