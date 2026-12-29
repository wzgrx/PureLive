import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

/// Drive the same local example through the visible player in every viewport.
/// The pending seek plate is a preview state, not a media-engine callback.
Future<void> visitArchivePlayer(
  WidgetTester t,
  String stage,
  List<String> areas,
  List<String> commands,
  Future<void> Function() ready,
  Future<void> Function(Finder) press,
  Future<void> Function(String, Finder) check,
  Future<void> Function(Finder) reveal,
  Future<void> Function(String? route) open,
) async {
  Finder word(String s) => find.text(s, findRichText: true);
  Finder tip(String s) => find.byTooltip(s);
  Finder key(String s) => find.byKey(ValueKey(s));
  Finder panel(String s) => find.byKey(PageStorageKey(s));
  Finder control(String s) => key('live-control-$s');
  Finder player(String s) => key('player-$s');
  Future<void> hit(Finder f) async {
    await reveal(f);
    await press(f);
  }

  final spec = t.widget<SurfaceFrame64>(find.byType(SurfaceFrame64).first).spec;
  final state = spec.previewRoute.stage;
  final timeline = player('timeline');
  final picture = player('picture');
  final play = control('playPause');
  final full = control('full');
  void checkFilm() {
    expect(t.getSize(picture).aspectRatio, closeTo(16 / 9, .001));
    expect(timeline, findsOneWidget);
    final slider = t.widget<Slider>(timeline);
    if (slider.onChanged != null) {
      final usable = t.getSize(timeline).width - slider.padding!.horizontal;
      expect(usable, greaterThanOrEqualTo(144), reason: spec.key);
    }
  }

  if (state == 'loading' || state == 'error') {
    checkFilm();
    expect(t.widget<Slider>(timeline).onChanged, isNull);
    expect(t.widget<ListTile>(player('rate')).enabled, isFalse);
    expect(player('options'), findsNothing);
    expect(player('edit'), findsNothing);
    expect(player('rewind'), findsNothing);
    expect(player('forward'), findsNothing);
    expect(player('live'), findsNothing);
    expect(play, findsNothing);
    if (state == 'loading') {
      await check('player-loading', word('正在加载回放'));
      await press(tip('返回'));
      expect(commands.last, 'back');
      return;
    }
    await press(player('retry'));
    await check('player-retry', play);
    expect(player('retry'), findsNothing);
    expect(t.widget<Slider>(timeline).onChanged, isNotNull);
  }
  if (state == 'clean') {
    expect(play, findsNothing);
    expect(timeline, findsNothing);
    final before = t.getRect(picture);
    await press(player('picture-touch'));
    await check('player-wake', full);
    expect(t.getRect(picture), before);
  }
  checkFilm();

  if (state == 'seek') {
    final pending = spec.id == 'detail.seek';
    final stamp = switch (spec.id) {
      'ui.replay.seek' => '00:18:32',
      'detail.seek' => '00:24:18',
      _ => '01:06:40',
    };
    await check(
      pending ? 'player-pending' : 'player-preview',
      word(pending ? '正在跳转到 $stamp' : '预览 $stamp'),
    );
    await press(player('picture-touch'));
    expect(player('preview'), findsNothing);
  }

  if (state == 'full' || state == 'clean') {
    expect(tip('退出全屏'), findsWidgets);
    await press(player('rate'));
    await check('player-full-rate', word('回放速度'));
    await press(word('1.5×'));
    expect(word('1.5×'), findsWidgets);
    await press(full);
    await check('player-exit', player('options'));
  }

  if (state == 'paused') {
    await press(tip('继续播放').hitTestable().first);
    await check('player-resume', tip('暂停'));
  } else {
    await press(play);
    await check('player-pause', tip('继续播放'));
    await press(play);
  }

  final initial = t.widget<Slider>(timeline).value;
  final bar = t.getRect(timeline);
  final drag = await t.startGesture(bar.center);
  await t.pump();
  await drag.moveBy(Offset(bar.width * .25, 0));
  await t.pump(const Duration(milliseconds: 100));
  await check('player-drag', player('preview'));
  await drag.up();
  await ready();
  expect(player('preview'), findsNothing);
  expect(t.widget<Slider>(timeline).value, isNot(initial));
  await check('player-seek', player('elapsed'));

  await hit(player('options'));
  await check('player-options', panel('archiveMenu'));
  await press(word('回放选集'));
  await check('player-episodes', panel('episodes'));
  await press(word('穿过云海'));
  await press(tip('关闭'));
  expect(t.widget<Slider>(timeline).value, 0);
  expect(word('第 2 集'), findsWidgets);

  // Seeking backward at the start must clamp, not wrap to the last chapter.
  await press(player('rewind'));
  expect(t.widget<Slider>(timeline).value, 0);
  await press(player('forward'));
  await check('player-forward', word('00:00:10'));
  await press(player('rewind'));
  await check('player-rewind', word('00:00:00'));

  await hit(player('scenes'));
  await check('player-chapters', panel('scenes'));
  await press(find.textContaining('登山', findRichText: true));
  await press(tip('关闭'));
  await check('player-chapter', word('00:12:45'));

  await hit(player('rate'));
  await check('player-rate', word('回放速度'));
  await press(word('1.25×'));
  expect(word('1.25×'), findsWidgets);

  await hit(player('captions'));
  await check('player-captions', panel('captions'));
  await press(word('显示字幕'));
  await press(tip('关闭'));
  await check('player-caption-on', word('日光越过了山顶'));
  await press(control('cap'));
  await press(word('显示字幕'));
  await press(tip('关闭'));
  expect(word('日光越过了山顶'), findsNothing);

  await press(control('listen'));
  await check('player-audio', word('仅播放声音'));
  await press(control('listen'));
  await press(control('toggleChat'));
  await check('player-hide-chat', tip('显示弹幕'));
  await press(control('toggleChat'));
  await press(control('chatSettings'));
  await check('player-chat', panel('chat'));
  await press(tip('关闭'));

  // A fitted quality caption and the narrow icon open the same menu.
  final stream = find.byWidgetPredicate(
    (w) =>
        w is InkWell &&
        (w.key == const ValueKey('live-compact-stream') ||
            w.key == const ValueKey('live-quality')),
  );
  await press(stream);
  await check('player-stream', word('线路 · 线路 1'));
  await press(word('画质 · 原画 1080P60'));
  await check('player-quality', word('蓝光 1080P'));
  await press(word('蓝光 1080P'));
  await press(stream);
  await press(word('线路 · 线路 1'));
  await check('player-lines', word('线路 2'));
  await press(word('线路 2'));

  await hit(player('edit'));
  await check('player-bottom', key('room64-content-3'));
  expect(key('room64-zone-1'), findsNothing);
  await press(key('player-zone-1'));
  await check('player-top', key('room64-content-2'));
  await press(key('room64-swap'));
  await press(key('room64-save'));
  await check(
    'player-moved',
    find.descendant(of: key('room64-lane-2'), matching: play),
  );
  await hit(player('edit'));
  await press(key('room64-swap'));
  await press(word('取消'));
  expect(
    find.descendant(of: key('room64-lane-2'), matching: play),
    findsOneWidget,
  );
  await hit(player('edit'));
  await press(key('room64-swap'));
  await press(key('room64-save'));
  expect(
    find.descendant(of: key('room64-lane-3'), matching: play),
    findsOneWidget,
  );

  await press(full);
  await check('player-full', tip('退出全屏'));
  checkFilm();
  expect(player('options'), findsNothing);
  expect(player('live').hitTestable(), findsOneWidget);
  await press(player('forward'));
  await check('player-full-forward', word('00:12:55'));
  await press(player('rewind'));
  expect(word('00:12:45'), findsWidgets);
  await press(tip('更多操作'));
  await check('player-full-menu', panel('archiveMenu'));
  await press(tip('关闭'));
  await press(tip('返回'));
  await check('player-return', player('options'));
  expect(word('1.25×'), findsWidgets);
  expect(word('00:12:45'), findsWidgets);
  await press(tip('返回'));
  expect(commands.last, 'back');

  // The test host records navigation. Mount the requested room and verify
  // both the original channel reference and the visible title.
  if (state == 'full' || state == 'clean') await press(full);
  await hit(player('live'));
  await open('route.LivePlay/history:0');
  await check('player-live', word('风起雪山，等日照金山'));
}
