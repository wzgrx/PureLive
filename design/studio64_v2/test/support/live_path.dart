import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Use the visible controls of this board, including the overflow menu and
/// the nested conversation panel. Never open a tool by calling its callback.
Future<void> visitLiveRoom(
  WidgetTester t,
  String stage,
  List<String> commands,
  Future<void> Function() ready,
  Future<void> Function(Finder) press,
  Future<void> Function(String, Finder) check, {
  bool provider = false,
  bool localOnly = false,
  bool television = false,
}) async {
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder word(String text) => find.text(text, findRichText: true);
  Finder tip(String text) => find.byTooltip(text);
  Finder list(String id) => find.byKey(PageStorageKey(id));
  Future<void> reach(Finder item, {Finder? container}) async {
    if (item.hitTestable().evaluate().isNotEmpty) return;
    if (item.evaluate().isEmpty && container != null) {
      final sc = find.descendant(
        of: container,
        matching: find.byType(Scrollable),
      );
      await t.scrollUntilVisible(
        item,
        130,
        scrollable: sc.first,
        maxScrolls: 22,
      );
      await ready();
    }
    expect(item, findsWidgets, reason: 'missing $item');
    await t.ensureVisible(item.first);
    await ready();
  }

  if (stage == 'pip') {
    final pip = key('feed-pip');
    final before = t.getRect(pip);
    await t.dragFrom(
      before.centerLeft + const Offset(20, 0),
      const Offset(-64, -126),
    );
    await ready();
    final moved = t.getRect(pip);
    expect(moved.top, lessThan(before.top));
    await check('pip-move', pip);
    await t.drag(key('feed-pip-resize'), const Offset(64, 36));
    await ready();
    final larger = t.getRect(pip);
    expect(larger.width, greaterThan(moved.width));
    expect(larger.width / larger.height, closeTo(16 / 9, .001));
    expect(larger.right, lessThanOrEqualTo(before.right + .01));
    expect(larger.bottom, lessThanOrEqualTo(before.bottom + .01));
    await check('pip-resize', pip);
    await press(tip('静音'));
    await check('pip-mute', tip('取消静音'));
    await press(tip('取消静音'));
    if (larger.width >= 292) {
      await press(tip('关闭小窗弹幕'));
      await check('pip-comments', tip('开启小窗弹幕'));
      await press(tip('开启小窗弹幕'));
    }
    await press(tip('编辑工具'));
    await check('zones', word('区域布局'));
    for (final (i, title) in ['页头栏目', '筛选工具', '房间卡片', '主导航'].indexed) {
      final item = word('0${i + 1}  $title');
      await reach(item);
      await press(item);
      await check('region-${i + 1}', tip('返回区域'));
      await press(tip('返回区域'));
    }
    await press(word('取消'));
    expect(t.getRect(pip), larger);
    await press(tip('暂停'));
    await check('pip-hold', tip('继续播放'));
    await press(tip('继续播放'));
    await press(tip('返回直播间'));
    expect(commands.last, 'stage:main');
    await press(tip('关闭小窗'));
    expect(commands.last, 'route.Favorite');
    return;
  }
  if (stage == 'clean' || stage == 'lock') {
    final viewport = t.view.physicalSize;
    expect(
      word('09:41'),
      viewport.width > viewport.height ? findsOneWidget : findsNothing,
    );
    if (viewport.height > viewport.width) {
      expect(t.widget<Image>(key('fit-preview')).fit, BoxFit.contain);
      expect(key('fit-ambient'), findsOneWidget);
    }
    if (stage == 'lock') {
      await check('unlock', tip('解锁'));
      await press(tip('解锁'));
    } else {
      await check('reveal', key('room64-reveal'));
      await press(key('room64-reveal'));
    }
    expect(commands.last, 'stage:full');
    return;
  }
  if (localOnly) {
    expect(word('醒目留言'), findsNothing);
    expect(word('好清楚的雪山！'), findsNothing);
    if (word('本地弹幕').hitTestable().evaluate().isNotEmpty) {
      expect(word('当前平台仅支持本地弹幕'), findsOneWidget);
    }
  }
  if (provider && (stage == 'error' || stage == 'loading')) {
    final failed = stage == 'error';
    await check('station-pending', word(failed ? '暂时无法播放' : '正在连接直播源'));
    if (word('醒目留言').hitTestable().evaluate().isNotEmpty) {
      await press(word('醒目留言'));
      await check(
        'station-chat',
        word(failed ? '重新连接后继续接收醒目留言' : '正在等待连接 · 醒目留言'),
      );
      await press(word('弹幕列表'));
    }
    if (failed) {
      await press(word('重新连接'));
      expect(commands.last, 'stage:main');
      await check('station-retry', word('重新连接'));
    }
    final back = tip('返回').evaluate().isEmpty
        ? find.byType(BackButton)
        : tip('返回');
    await press(back);
    expect(commands.last, 'back');
    return;
  }
  if (stage == 'error' || stage == 'lost') {
    if (stage == 'error') {
      await press(word('切换直播间'));
      expect(commands.last, 'route.Favorite');
    }
    if (stage == 'lost') {
      final retry = word('重新连接');
      final origin = t.getCenter(retry);
      await t.drag(
        find.textContaining('这里是哪里呀', findRichText: true).first,
        const Offset(0, -175),
      );
      await ready();
      expect(t.getCenter(retry), origin);
      await press(word('醒目留言'));
      await check('lost-featured', retry);
      await press(word('弹幕列表'));
    }
    await press(word(stage == 'error' ? '重试' : '重新连接'));
    expect(commands.last, stage == 'lost' ? 'reconnect' : 'stage:main');
    if (stage == 'lost') {
      expect(word('弹幕连接中断'), findsNothing);
      await check('reconnected', word('弹幕列表'));
    } else {
      await check('retry-dispatch', word('暂时无法播放'));
    }
  }
  final entry = key('room64-menu').evaluate().isNotEmpty
      ? key('room64-menu')
      : tip('更多操作');
  if (entry.evaluate().isEmpty) {
    expect(stage, anyOf('loading', 'error'));
    await check('back-action', tip('返回'));
    await press(tip('返回'));
    expect(commands, isNotEmpty);
    return;
  }
  Future<void> menu() async {
    await press(entry);
    expect(list('more'), findsOneWidget);
  }

  Future<void> open(String parent, String label) async {
    final row = find.descendant(of: list(parent), matching: word(label));
    await reach(row, container: list(parent));
    await press(row);
  }

  Future<void> enter(String parent, String title, String id) async {
    await open(parent, title);
    await check('tool-$id', list(id));
  }

  Future<void> back(String parent) async {
    await press(tip('返回'));
    expect(list(parent), findsOneWidget);
  }

  await menu();
  await check('tools', list('more'));
  await open('more', '布局与操作');
  await check('room-layout', key('room64-save'));
  for (var i = 1; i <= 6; i++) {
    final tab = key('room64-zone-$i');
    await reach(tab);
    await press(tab);
    await check('room-zone-$i', key('room64-content-$i'));
    if (i == 2) {
      final listen = key('room64-edit-listen');
      await reach(listen, container: key('room64-options'));
      await press(find.descendant(of: listen, matching: find.byType(ListTile)));
      final lock = word('锁定位置');
      await reach(lock);
      await press(lock);
      await check('room-pin', word('解锁位置'));
      expect(word('移至画面下沿'), findsNothing);
      await press(word('解锁位置'));
      final move = word('移至画面下沿');
      await reach(move);
      await press(move);
      await ready();
      await check(
        'room-moved',
        listen.hitTestable(at: const Alignment(0, -.8)),
      );
    }
  }
  await press(word('取消'));
  expect(key('room64-save'), findsNothing);
  await check('room-cancel', entry);
  if (stage == 'loading' || stage == 'error') {
    final prefix = stage == 'loading' ? '连接成功后显示' : '重新连接后显示';
    expect(word(prefix + '弹幕'), findsOneWidget);
    final hint = word(prefix + '醒目留言');
    expect(word('这里是哪里呀？'), findsNothing);
    await press(word('醒目留言'));
    await check('pending-chat', hint);
    await press(word('弹幕列表'));
    await menu();
    expect(word('画质'), findsNothing);
    await enter('more', '弹幕设置', 'chat');
    await open('chat', '屏蔽');
    await check('chat-block', word('屏蔽管理'));
    await enter('chat', '屏蔽管理', 'blocks');
    await back('chat');
    await enter('chat', '标记管理', 'marks');
    await enter('marks', '山野来信', 'mark');
    await back('marks');
    await back('chat');
    await open('chat', '更多');
    await check('chat-more', word('本地互动'));
    expect(word('弹幕连接'), findsNothing);
    await back('more');
    await enter('more', '本地互动', 'local');
    for (final (sub, name) in [
      ('composer', '发送本地弹幕'),
      ('localStyle', '消息样式'),
      ('gift', '本地礼物'),
    ]) {
      await enter('local', name, sub);
      await back('local');
    }
    await back('more');
    await press(tip('关闭'));
    await check('room-return', entry);
    await menu();
    await open('more', '切换直播间');
    expect(commands.last, 'route.Favorite');
    await press(find.byType(BackButton));
    expect(commands.last, 'back');
    return;
  }
  for (final (id, title, option) in [
    ('quality', '画质', '蓝光 1080P'),
    ('line', '线路', '线路 2'),
    ('mode', '画面模式', '完整显示'),
  ]) {
    await menu();
    await open('more', title);
    if (id == 'mode') {
      final size = t.view.physicalSize;
      final portrait =
          size.height > size.width && (stage == 'full' || stage == 'vertical');
      expect(word(portrait ? '竖屏全屏画面模式' : '画面比例'), findsOneWidget);
      expect(word(portrait ? '氛围背景' : '居中裁剪'), findsOneWidget);
    }
    await check('select-$id', word(option));
    if (television) {
      if (id != 'mode') {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await ready();
        await check('station-focus-' + id, word(option));
      }
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await ready();
      if (id == 'mode') expect(word('画面比例'), findsNothing);
    } else {
      await press(word(option));
    }
    expect(list('more'), findsNothing);
  }
  await menu();
  for (final (id, title) in [
    ('cast', '选择投屏设备'),
    ('pipStyle', '小窗外观'),
    ('sleep', '定时关闭'),
    ('roomRecord', '本房间录制'),
    ('rewind', '直播回看'),
    ('chat', '弹幕设置'),
    ('local', '本地互动'),
    ('translate', '实时字幕与翻译'),
    ('insights', '统计与历史'),
    ('info', '房间信息'),
  ]) {
    await enter('more', title, id);
    if (id == 'chat') {
      await open('chat', '屏蔽');
      await check('chat-block', word('屏蔽管理'));
      await enter('chat', '屏蔽管理', 'blocks');
      await back('chat');
      await enter('chat', '标记管理', 'marks');
      await enter('marks', '山野来信', 'mark');
      await back('marks');
      await back('chat');
      await open('chat', '更多');
      if (localOnly) {
        await check('chat-more', word('本地互动'));
        expect(word('弹幕连接'), findsNothing);
      } else {
        await check('chat-more', word('弹幕连接'));
        await enter('chat', '弹幕连接', 'connect');
        await back('chat');
      }
    }
    if (id == 'roomRecord') {
      await enter(id, '录制设置', 'recordPrefs');
      await back(id);
    }
    if (id == 'local') {
      for (final (sub, name) in [
        ('composer', '发送本地弹幕'),
        ('localStyle', '消息样式'),
        ('gift', '本地礼物'),
      ]) {
        await enter(id, name, sub);
        await back(id);
      }
    }
    if (id == 'insights') {
      expect(word('18.6 万人气'), findsWidgets);
      await open(id, '留言历史');
      await check('history', list(id));
      await open(id, '本场数据');
      expect(word('18.6 万人气'), findsWidgets);
    }
    if (id == 'translate') {
      await enter(id, '字幕记录', 'transcript');
      await back(id);
    }
    await back('more');
  }
  await press(tip('关闭'));
  await check('room-return', entry);
  if (!television && (stage == 'full' || stage == 'vertical')) {
    await press(tip('锁定画面'));
    await check('lock-on', tip('解锁'));
    expect(tip('更多操作'), findsNothing);
    await press(tip('解锁'));
    await check('lock-off', tip('锁定画面'));
    await press(tip('发送本地弹幕'));
    await check('direct-compose', list('composer'));
    await press(tip('关闭'));
    await press(key('live-control-follow'));
    await check('follow-full', tip('取消关注'));
    await press(key('live-control-follow'));
  }
  final sc = word('醒目留言');
  if (sc.hitTestable().evaluate().isNotEmpty) {
    await press(sc);
    await check('featured', word('¥30'));
    await press(word('弹幕列表'));
    await check('messages', word('弹幕列表'));
    if (tip('消息设置').hitTestable().evaluate().isNotEmpty) {
      await press(tip('消息设置'));
      await check('direct-chat', list('chat'));
      await press(tip('关闭'));
    }
  }
  if (key('live-control-chatSettings').hitTestable().evaluate().isNotEmpty) {
    await press(key('live-control-chatSettings'));
    await check('direct-dan', list('chat'));
    await press(tip('关闭'));
  }
  final quality = key('live-quality').evaluate().isEmpty
      ? key('live-compact-stream')
      : key('live-quality');
  if (quality.hitTestable().evaluate().isNotEmpty) {
    await press(quality);
    await check('direct-stream', word('线路 · 线路 2'));
    await press(word('线路 · 线路 2'));
    await check('direct-lines', word('线路 1'));
    if (television) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await ready();
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await ready();
      expect(word('线路 1'), findsNothing);
    } else {
      await press(word('线路 1'));
    }
  }
  if (word('查看回放').hitTestable().evaluate().isNotEmpty) {
    await press(word('查看回放'));
    expect(commands.last, 'route.ReplayArchives');
  }
}
