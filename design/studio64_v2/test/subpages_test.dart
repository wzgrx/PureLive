import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets(
    'Studio keeps migration, settings and local review actions separate',
    (t) async {
      final book = (await t.runAsync(() => Atlas64.load()))!;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final image = MemoryImage(File('samples/brand.png').readAsBytesSync());
      Map page = {}, device = {};
      final actions = <String>[];

      Future<void> open(
        String screen, {
        String profile = 'android',
        String? edit,
        String? selection,
      }) async {
        final id = screen.contains('.') ? screen : 'route.' + screen;
        final spec = book.keys[id + '--' + profile]!;
        t.view.physicalSize = Size(spec.width, spec.height);
        await t.pumpWidget(
          MaterialApp(
            home: SurfaceFrame64(
              key: UniqueKey(),
              spec: spec,
              initial: page,

              chrome: device,
              previewTool: edit,
              entrySection: selection,
              reduce: true,
              onSave: (v) => page = v,
              onChrome: (v) => device = v,
              image: (_) => image,
              onAction: actions.add,
            ),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 520));
        expect(t.takeException(), isNull, reason: '$screen/$profile');
      }

      Finder label(String s) => find.text(s, findRichText: true);

      Future<void> tap(Finder target) async {
        await t.ensureVisible(target.first);
        await t.tap(target.first);
        await t.pumpAndSettle();
      }

      await open('Settings');
      await t.enterText(find.byType(TextField).first, '原画');
      await t.pumpAndSettle();
      await tap(label('默认录制清晰度'));
      expect(actions.last, 'search.rec_default_quality');
      await open('search.rec_default_quality');
      await tap(label('蓝光4M'));
      expect(
        t
            .widget<ListTile>(
              find
                  .ancestor(of: label('蓝光4M'), matching: find.byType(ListTile))
                  .first,
            )
            .selected,
        isTrue,
      );
      await tap(find.byTooltip('清空搜索'));
      expect(label('设置'), findsWidgets);
      await open('search.rec_size_cap');
      expect(label('开启上方选项后即可调整'), findsOneWidget);
      await tap(label('限制录制文件总大小'));
      expect(label('开启上方选项后即可调整'), findsNothing);
      await open('search.rec_clear_all');
      await tap(find.widgetWithText(OutlinedButton, '清空录制文件目录'));
      await tap(label('取消'));
      expect(label('演示已完成'), findsNothing);
      await open('search.card_show_duration');
      expect(label('1:28'), findsNothing);
      expect(find.widgetWithText(ListTile, '显示已播时长'), findsOneWidget);
      await t.tap(find.widgetWithText(ListTile, '显示已播时长'));
      await t.pumpAndSettle();
      expect(label('1:28'), findsOneWidget);
      final actionCount = actions.length;
      final previewAt = t.getCenter(label('1:28'));
      expect(
        previewAt.dy,
        greaterThan(t.getBottomLeft(find.byType(TextField).first).dy),
      );
      await t.tapAt(previewAt);
      await t.pumpAndSettle();
      expect(actions, hasLength(actionCount));
      await open('search.account_huya');
      expect(label('斗鱼定时刷新播放地址'), findsNothing);
      await open('search.hud_position', profile: 'land');
      expect(
        t.getBottomLeft(label('右下')).dy,
        lessThan(t.view.physicalSize.height),
      );
      await open('search.account_douyu');
      await tap(label('管理斗鱼账号'));
      expect(actions.last, 'route.DouyuAccountCookie');
      await open('category.recording');
      await t.enterText(find.byType(TextField).first, '弹幕');
      await t.pumpAndSettle();
      expect(label('先开启「同时录制弹幕」'), findsOneWidget);
      await t.tap(label('同时录制弹幕').first);
      await t.pumpAndSettle();
      expect(label('先开启「同时录制弹幕」'), findsNothing);
      await open('category.danmaku');
      await t.enterText(find.byType(TextField).first, '帧率');
      await t.pumpAndSettle();
      expect(label('弹幕帧率跟随界面刷新率'), findsNWidgets(2));
      await t.tap(label('弹幕帧率跟随界面刷新率').first);
      await t.pumpAndSettle();
      expect(label('先关闭「弹幕帧率跟随界面刷新率」'), findsOneWidget);
      await open('subpage.diagnostics');
      await tap(label('日志管理'));
      expect(actions.last, 'route.Logs');
      await open('setting.pip_interval');
      t.widget<Slider>(find.byType(Slider).first).onChanged!(.4);
      await t.pumpAndSettle();
      expect(label('0.4 秒'), findsOneWidget);
      await open('setting.danmaku_font_size');
      t.widget<Slider>(find.byType(Slider).first).onChanged!(19.5);
      await t.pumpAndSettle();
      expect(label('19.5 sp'), findsOneWidget);
      await open('setting.tv_native_surface_view', profile: 'tv');
      expect(t.widget<Switch>(find.byType(Switch).first).value, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(t.widget<Switch>(find.byType(Switch).first).value, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(t.widget<Switch>(find.byType(Switch).at(1)).value, isFalse);
      expect(t.widget<Switch>(find.byType(Switch).first).value, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await t.pumpAndSettle();
      expect(t.widget<Switch>(find.byType(Switch).first).value, isFalse);
      await open('setting.home_menus');
      await t.tap(find.byTooltip('下移关注'));
      await t.pumpAndSettle();
      expect(
        t.getCenter(label('关注').first).dy,
        greaterThan(t.getCenter(label('热门').first).dy),
      );
      await open('QrScan');
      await tap(label('使用示例二维码'));
      expect(label('房间号 · 12345'), findsOneWidget);
      await open('VersionPage', profile: 'android--error');
      await tap(label('重试'));
      expect(label('预览下载'), findsOneWidget);
      await open('SettingsTags');
      await t.enterText(find.byType(TextField).first, '周末');
      await tap(label('添加分组'));
      expect(label('周末'), findsOneWidget);
      await tap(find.byTooltip('删除周末'));
      await tap(label('取消'));
      expect(label('周末'), findsOneWidget);
      await open('Recorder');
      await tap(find.byKey(const ValueKey('record-filter-1')));
      await tap(find.byKey(const ValueKey('record-action-0')));
      await t.pumpAndSettle();
      expect(label('录制已暂停'), findsOneWidget);
      await tap(label('查看已暂停任务'));
      expect(find.byTooltip('继续录制'), findsOneWidget);
      await tap(label('已保存文件'));
      expect(find.byTooltip('播放录像'), findsWidgets);
      await open('RecordSettings');
      await tap(label('录制中心'));
      expect(actions.last, 'route.Recorder');
      await open('Iptv');
      await tap(label('同步全部网络来源'));
      await tap(label('同步'));
      expect(label('已同步示例'), findsOneWidget);
      await open('Logs');
      await t.enterText(find.byType(TextField).first, '频道');
      await t.pumpAndSettle();
      expect(label('频道节目单加载失败'), findsWidgets);
      expect(label('切换清晰度完成'), findsNothing);
      await open('kit.notice');
      await tap(label('失败'));
      expect(label('暂时连接失败'), findsOneWidget);
      await open('SettingsDanmuShield');
      await t.enterText(find.byType(TextField).first, 'studio-test');
      await tap(find.byTooltip('添加关键词'));
      expect(label('studio-test'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'STUDIO-TEST');
      await tap(find.byTooltip('添加关键词'));
      expect(label('关键词已存在'), findsOneWidget);
      await tap(find.byTooltip('移除「studio-test」'));
      expect(label('studio-test'), findsNothing);
      await open('DouyuCookie');
      expect(label('抖音'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await open('DouyuAccountCookie');
      expect(label('斗鱼'), findsOneWidget);
      await open('BiliBiliQRLogin');
      expect(label('仅示意'), findsOneWidget);
      expect(label('仅预览扫码流程，请勿扫码。'), findsOneWidget);
      await tap(label('预览确认步骤'));
      await tap(label('继续'));
      expect(label('已预览确认步骤'), findsOneWidget);
      await open('Toolbox');
      await tap(label('填入示例'));
      expect(label('房间号 · 12345'), findsOneWidget);
      await tap(label('清空'));
      expect(
        t
            .widget<FilledButton>(
              find.ancestor(
                of: label('预览直播间'),
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNull,
      );
      await t.enterText(find.byType(TextField).first, '错误的链接');
      await t.pumpAndSettle();
      await tap(label('预览直播间'));
      expect(label('未识别房间，请检查平台和房间号'), findsOneWidget);
      await open('UserManage');
      expect(label('旧版云账号服务已停用'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      await open('SignIn');
      expect(label('平台账号'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await open('FollowBatch');
      await t.enterText(
        find.byType(TextField).first,
        'douyu.com/123 douyu.com/123 example.invalid',
      );
      await t.pump();
      expect(label('重复 1 条 · 未识别 1 条'), findsOneWidget);
      await tap(label('确认关注 · 1'));
      expect(label('确认批量关注'), findsOneWidget);
      await tap(label('取消'));
      expect(label('确认关注 · 1'), findsOneWidget);
      await open('ReplayArchives');
      await t.enterText(find.byType(TextField).first, 'no-such-room');
      await t.pumpAndSettle();
      expect(label('没有匹配的内容'), findsOneWidget);
      await tap(label('清空筛选'));
      await tap(label('全部日期'));
      await tap(label('近 7 天'));
      expect(label('近 7 天'), findsOneWidget);
      await tap(label('近 7 天'));
      await tap(label('自定范围'));
      expect(find.byType(RangeSlider), findsOneWidget);
      await tap(label('取消'));
      expect(label('近 7 天'), findsOneWidget);
      await tap(label('近 7 天'));
      await tap(label('自定范围'));
      final control = t.widget<RangeSlider>(find.byType(RangeSlider));
      control.onChanged!(const RangeValues(66, 70));
      await t.pump();
      await tap(label('应用'));
      expect(label('自定范围'), findsOneWidget);
      await open('ArchivePlayer', selection: '0:4349:15');
      expect(label('01:12:29'), findsWidgets);
      expect(
        t.widget<Slider>(find.byType(Slider).first).value,
        closeTo(.15, .001),
      );
      await open('ArchivePlayer', selection: '3:322:0');
      expect(label('00:05:22'), findsWidgets);
      expect(t.widget<Slider>(find.byType(Slider).first).value, 0);
      await open('ArchivePlayer');
      final bar = t.widget<Slider>(find.byType(Slider).first);
      bar.onChanged!(.5);
      await t.pump();
      expect(label('00:48:26'), findsWidgets);
      await tap(label('播放速度'));
      await tap(label('1.5×'));
      expect(label('1.5×'), findsWidgets);
      await open('ArchivePlayer', profile: 'land');
      final full = t.widget<Slider>(find.byType(Slider).first);
      full.onChanged!(.75);
      await t.pump();
      expect(label('01:12:39'), findsWidgets);
      await open('History');
      await t.enterText(find.byType(TextField).first, 'no-such-name');
      await t.pumpAndSettle();
      expect(label('没有匹配的观看记录'), findsOneWidget);
      await tap(label('清空筛选'));
      expect(label('风起雪山，等日照金山'), findsOneWidget);
      await open('site.douyu', profile: 'android--error');
      expect(label('今天的云好漂亮，像一幅画。'), findsNothing);
      await tap(label('重新连接'));
      expect(actions.last, 'stage:main');
      await open('site.iptv');
      expect(label('节目单'), findsOneWidget);
      expect(label('弹幕列表'), findsNothing);
      expect(label('正在播出'), findsOneWidget);
      await tap(label('明天'));
      expect(label('正在播出'), findsNothing);
      await tap(find.byTooltip('提醒我').first);
      expect(find.byTooltip('取消提醒'), findsOneWidget);
      await tap(find.byTooltip('取消提醒'));
      expect(find.byTooltip('取消提醒'), findsNothing);
      await tap(label('昨天'));
      expect(find.byTooltip('提醒我'), findsNothing);
      await open('site.twitch', profile: 'tv--error');
      expect(label('重新连接'), findsOneWidget);
      await open('SettingsHotAreas');
      final list = t.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.onReorderItem!(0, 1);
      await t.pumpAndSettle();
      expect(page['workspace']['siteOrder'].first, 'douyu');
      await open('SettingsHotAreas');
      expect(
        t.getTopLeft(label('斗鱼')).dy,
        lessThan(t.getTopLeft(label('哔哩哔哩')).dy),
      );
      await tap(find.byKey(const ValueKey('site-restore')));
      expect(page['workspace']['siteOrder'].first, 'douyu');
      await tap(find.widgetWithText(FilledButton, '恢复默认'));
      expect(
        t.getTopLeft(label('斗鱼')).dy,
        greaterThan(t.getTopLeft(label('哔哩哔哩')).dy),
      );
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
