import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

Future<List<String>> setupPeer(
  WidgetTester t,
  String view, {
  String profile = 'android',
  String phase = 'main',
  Size size = const Size(393, 852),
  bool dark = false,
  bool waiting = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final events = <String>[];
  final sync = view == 'sync',
      link = switch (phase) {
        'connected' => PeerLink.connected,
        'error' => PeerLink.disconnected,
        _ => PeerLink.available,
      };
  final child = view == 'mirror'
      ? IncomingMirror(
          source: '客厅电视',
          onStop: () async {
            events.add('stop');
          },
          frame: waiting
              ? null
              : const ColoredBox(
                  key: ValueKey('frame'),
                  color: Colors.blueGrey,
                ),
        )
      : PeerPanel(
          role: sync ? PeerRole.sync : PeerRole.remote,
          link: link,
          local: sync && phase != 'error',
          manual: phase == 'scroll1',
          device: '客厅电视',
          other: '书房电脑',
          code: '000 000',
          program: '雪山之巅，徒步大本营',
          canScan: !['windows', 'mac', 'miniwin', 'linux'].contains(profile),
          onBack: () => events.add('back'),
          onCommand: (action) => events.add(action.name),
          onManual: (address, code) =>
              events.add('manual ' + code.length.toString()),
        );
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: Scaffold(body: SafeArea(child: child)),
    ),
  );
  await t.pump(const Duration(milliseconds: 180));
  return events;
}

void main() {
  final cases = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final b in cases.where(
    (v) => ['sync', 'remote', 'mirror'].contains(v['view']),
  )) {
    testWidgets(b['key'] as String, (t) async {
      final view = b['view'] as String,
          stage = b['stage'] as String,
          profile = b['platform'] as String;
      final size = Size(
        (b['width'] as num).toDouble(),
        (b['height'] as num).toDouble(),
      );
      await setupPeer(
        t,
        view,
        profile: profile,
        phase: stage,
        size: size,
        dark: b['dark'] == true,
      );
      expect(t.takeException(), isNull);
      if (view == 'mirror') {
        final stop = find.text('停止接收').evaluate().isNotEmpty
            ? find.text('停止接收') : find.byTooltip('停止接收');
        expect(stop.hitTestable(),findsOneWidget);
        final bar = t.getRect(stop);
        expect(bar.top, greaterThanOrEqualTo(0));
        expect(bar.bottom, lessThan(70));
        expect(bar.right, lessThanOrEqualTo(size.width));
        expect(find.text('客厅电视 · 正在接收'), findsOneWidget);
        expect(
          t.getRect(find.byKey(const ValueKey('frame'))).overlaps(bar),
          isFalse,
        );
        expect(
          t.getRect(find.byTooltip('放大画面')).bottom,
          lessThanOrEqualTo(size.height),
        );
        return;
      }
      expect(
        find.text('本机配对码'),
        view == 'sync' && stage != 'error' ? findsOneWidget : findsNothing,
      );
      expect(find.text('000 000'), findsNothing);
      if (stage == 'connected') {
        expect(find.text('断开'), findsOneWidget);
        expect(find.text('配对'), findsNothing);
        if (view == 'remote') {
          expect(find.text('正在播放'), findsOneWidget);
          final ok = t.getRect(find.text('确定'));
          expect(ok.bottom, lessThan(size.height));
          expect(t.getRect(find.byTooltip('左')).overlaps(ok), isFalse);
        } else {
          final send = t.getRect(find.text('发送配置')),
              receive = t.getRect(find.text('接收配置'));
          expect(send.left, greaterThan(receive.right));
          expect(send.bottom, lessThan(size.height));
        }
      } else if (stage == 'error') {
        expect(find.text('重新连接'), findsOneWidget);
        expect(find.text('确定'), findsNothing);
        expect(find.text('正在播放'), findsNothing);
        expect(find.text('电视音量'), findsNothing);
      } else if (stage == 'scroll1') {
        expect(find.byType(TextField), findsNWidgets(2));
        expect(
          t.getRect(find.text('下一步')).bottom,
          lessThanOrEqualTo(size.height),
        );
      } else {
        expect(
          find.text('扫码连接'),
          ['windows', 'mac', 'miniwin', 'linux'].contains(profile)
              ? findsNothing
              : findsOneWidget,
        );
        expect(find.text('手动填入地址'), findsOneWidget);
      }
    });
  }
  testWidgets('Disconnect cancels remote commands and leaves one retry', (
    t,
  ) async {
    final actions = await setupPeer(t, 'remote', phase: 'connected');
    await t.tap(find.text('确定'));
    await t.tap(find.byTooltip('暂停'));
    expect(actions, ['confirm', 'pause']);
    final retry = await setupPeer(t, 'remote', phase: 'error');
    await t.pumpAndSettle();
    expect(find.byTooltip('暂停'), findsNothing);
    await t.tap(find.text('重新连接'));
    expect(retry, ['retry']);
  });
  testWidgets(
    'Account state is a separate opt-in, not a side effect of pairing',
    (t) async {
      final actions = await setupPeer(t, 'sync', phase: 'connected');
      await t.tap(find.text('发送配置'));
      await t.tap(find.text('接收配置'));
      expect(actions, ['selectForSending', 'receivePreview']);
      expect(find.text('不传输登录信息'), findsOneWidget);
    expect(find.text('本地互动记录需要单独选择。'), findsOneWidget);
    expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
      await t.tap(find.text('显示'));
      await t.pump();
      expect(find.text('000 000'), findsOneWidget);
      await t.tap(find.text('收起'));
      await t.pump();
      expect(find.text('000 000'), findsNothing);
    },
  );
  testWidgets('Manual form validates input and clears a submitted code', (
    t,
  ) async {
    final actions = await setupPeer(
      t,
      'remote',
      phase: 'scroll1',
      profile: 'land',
      size: const Size(780, 360),
    );
    await t.tap(find.text('下一步'));
    await t.pumpAndSettle();
    expect(actions, isEmpty);
    await t.enterText(find.byType(TextField).first, 'example.invalid:9988');
    await t.enterText(find.byType(TextField).last, '00a0000');
    await t.ensureVisible(find.text('下一步'));
    await t.pumpAndSettle();
    await t.tap(find.text('下一步'));
    await t.pumpAndSettle();
    expect(actions, ['manual 6']);
    expect(
      t.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
  });
  testWidgets(
    'Receiver stays on the waiting page when cancellation is dismissed',
    (t) async {
      final events = await setupPeer(t, 'mirror', waiting: true);
      expect(find.text('正在连接镜像画面…'), findsOneWidget);
      await t.tap(find.byTooltip('停止接收'));
      await t.pump(const Duration(milliseconds: 350));
      await t.pump(const Duration(milliseconds: 350));
      await t.tap(find.text('取消'));
      await t.pump(const Duration(milliseconds: 350));
      await t.pump(const Duration(milliseconds: 350));
      expect(events, isEmpty);
      expect(find.text('正在连接镜像画面…'), findsOneWidget);
    },
  );
  testWidgets('Mirror returns a single stop command after confirmation', (
    t,
  ) async {
    final events = await setupPeer(t, 'mirror');
    await t.tap(find.byTooltip('返回'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('停止接收'),
      ),
    );
    await t.pumpAndSettle();
    expect(events, ['stop']);
  });
}
