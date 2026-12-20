import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const views = [
  "platformCenter",
  "biliScan",
  "biliWebsite",
  "linkBox",
  "platformHuyaCookie",
  "platformDouyuAccountCookie",
  "platformDouyinCookie",
  "platformTwitchCookie",
  "platformYyCookie",
  "platformSoop",
  "platformDouyuCookie",
  "platformKuaishouCookie",
];

void main() {
  final matrix =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final row in matrix.where((row) => views.contains(row['view']))) {
    testWidgets(row['key'], (t) async {
      final view = row['view'] as String, stage = row['stage'] as String;
      t.view.physicalSize = Size(row['width'] * 1.0, row['height'] * 1.0);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final child = switch (view) {
        'platformCenter' => PlatformHub(
          onBack: () {},
          onOpen: (_) {},
          section: int.tryParse(stage.replaceFirst('scroll', '')) ?? 0,
        ),
        'biliScan' || 'biliWebsite' => BiliLoginChoice(
          onBack: () {},
          expired: stage == 'error',
          fromWeb: view == 'biliWebsite',
        ),
        'linkBox' => RoomLinkTools(
          onBack: () {},
          onOpen: (_) {},
          onTool: (_) {},
        ),
        _ => PlatformAccountView(
          onBack: () {},
          provider: LoginProvider.fromPage(view),
          invalid: stage == 'error',
          showRenewal: stage == 'scroll1',
        ),
      };
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: row['dark'] ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(body: SafeArea(child: child)),
        ),
      );
      await t.pumpAndSettle();
      final target = switch (view) {
        'platformCenter' =>
          stage.startsWith('scroll') && row['width'] >= 880 ||
                  stage == 'scroll3'
              ? 'SOOP'
              : stage == 'scroll2'
              ? '快手'
              : stage == 'scroll1'
              ? '斗鱼'
              : '全部',
        'biliScan' => stage == 'error' ? '刷新二维码' : '模拟扫码',
        'linkBox' => '跳转房间',
        _ =>
          stage == 'error'
              ? '格式有误，请复制完整的 Cookie 后重试。'
              : stage == 'scroll1'
              ? '定时刷新播放地址'
              : '保存',
      };
      final box = t.getRect(target == '定时刷新播放地址'
          ? find.widgetWithText(SwitchListTile, target)
          : find.text(target));
      expect(box.center.dy, inInclusiveRange(0, t.view.physicalSize.height));
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('QR expiry resets without transferring errors to Cookie pane', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BiliLoginChoice(onBack: () {}, expired: true)),
      ),
    );
    await t.tap(find.text('刷新二维码'));
    await t.pumpAndSettle();
    expect(find.text('模拟扫码'), findsOneWidget);
    await t.tap(find.text('填写 Cookie'));
    await t.pumpAndSettle();
    expect(find.text('清空'), findsOneWidget);
    expect(find.text('二维码已失效'), findsNothing);
  });
  testWidgets('Room change cancels pending line selection', (t) async {
    final calls = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoomLinkTools(
            onBack: () {},
            onOpen: (_) {},
            onTool: (_) {},
            onDirect: (r, q, l) async {
              calls.add([r.room, q, l].join('/'));
              return true;
            },
          ),
        ),
      ),
    );
    Future<void> tap(String s) async {
      await t.ensureVisible(find.text(s));
      await t.tap(find.text(s));
      await t.pumpAndSettle();
    }

    await t.enterText(
      find.byType(TextField),
      '分享 https://live.bilibili.com/321',
    );
    await t.pump();
    await tap('获取直链');
    await tap('高清');
    await tap('线路 2');
    await t.enterText(find.byType(TextField), 'https://www.douyu.com/111');
    await t.pump();
    expect(find.text('复制直链'), findsNothing);
    expect(calls, isEmpty);
    await tap('获取直链');
    await tap('原画');
    await tap('线路 1');
    await tap('复制直链');
    expect(calls, ['111/原画/线路 1']);
  });
}
