import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitReplaySheet(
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

  final frame = find.byType(SurfaceFrame64).first;
  final spec = t.widget<SurfaceFrame64>(frame).spec;
  Finder active(Finder f) => f.hitTestable();
  Future<void> hit(Finder f) async {
    if (active(f).evaluate().isEmpty) await reveal(f.last);
    await press(f);
  }

  final calendar = spec.height < 460 && spec.width >= 560
      ? key('archive-calendar-short')
      : find.byType(CalendarDatePicker);
  final card = key('archive-card-0');
  final timeline = key('player-timeline');
  final isClear = spec.id == 'ui.replay.clear';
  final close = isClear ? word('取消') : tip('关闭');
  await press(close);
  expect(commands.last, 'back');
  await check('sheet-cancel', close);
  await open(null);
  switch (spec.id) {
    case 'ui.media.filter':
      await hit(word('清除筛选'));
      final field = find.byType(TextField).last;
      expect(t.widget<TextField>(field).controller!.text, isEmpty);
      await t.enterText(field, '雪山');
      await ready();
      await check('sheet-query', word('雪山'));
      await hit(word('查看视频'));
      await check('sheet-filtered', active(card));
      await press(tip('清空搜索'));
      await check('sheet-reset', active(card));
    case 'ui.media.author-order':
      await hit(word('作者名称升序'));
      await check('sheet-order', active(card));
    case 'ui.replay.collection':
      await hit(word('雪山徒步'));
      await check('sheet-series', active(card));
    case 'ui.replay.date':
      await hit(word('自定义日期'));
      await open('ui.replay.date-range');
      await check('sheet-dates', calendar);
      await open(null);
      await hit(word('近 7 天'));
      await check('sheet-week', active(card));
    case 'ui.replay.date-range':
      if (spec.height < 460 && spec.width >= 560) {
        await hit(tip('下个月'));
        await check('sheet-month', word('2026/12'));
        await hit(tip('上个月'));
      }
      await hit(find.descendant(of: calendar, matching: word('8')));
      await check('sheet-start', calendar);
      await hit(find.descendant(of: calendar, matching: word('22')));
      final confirm = find.textContaining('应用范围 · 共');
      await check('sheet-end', confirm);
      await hit(confirm);
      await check('sheet-applied', active(word('自定范围')));
    case 'ui.replay.clear':
      await hit(word('清空记录与进度'));
      final view = word('回看记录已清空 · 查看推荐');
      await check('sheet-clear', active(view));
      await hit(view);
      await check('sheet-home', active(card));
    case 'ui.replay.speed':
      await hit(word('精细调速'));
      await open('ui.replay.speed-panel');
      await check('sheet-fine', key('archive-speed-apply'));
      await open(null);
      await hit(word('1.5×'));
      await check('sheet-quick', word('1.50×'));
      await press(key('archive-speed-apply'));
      await check('sheet-speed', timeline);
    case 'ui.replay.speed-panel':
      await press(tip('加速'));
      await check('sheet-inc', tip('减速'));
      await press(tip('减速'));
      await press(tip('恢复默认'));
      await check('sheet-base', word('1.00×'));
      final slider = find.byType(Slider).last;
      await t.drag(slider, const Offset(24, 0));
      await ready();
      await check('sheet-slide', slider);
      await press(key('archive-speed-apply'));
      await check('sheet-speed', timeline);
    case 'ui.replay.scenes':
      await hit(word('主播回放'));
      await check('sheet-author', word('12 月 19 日'));
      await hit(word('12 月 19 日'));
      await check('sheet-selected', timeline);
      await open(null);
      await hit(word('穿过云海'));
      await check('sheet-episode', timeline);
    default:
      throw StateError(spec.id);
  }
}
