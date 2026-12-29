import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitReplay(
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
  final videos = [
    'route.VideoCatalog',
    'ui.media.platforms',
    'detail.videoBrowser',
  ].contains(spec.id);
  final douyu = ['route.DouyuVod', 'ui.replay.douyu'].contains(spec.id);
  final huya = spec.id == 'route.HuyaArchives';
  final creator = spec.id == 'ui.replay.creator';
  final card = key('archive-card-0');
  final field = find.byType(TextField).first;
  final sort = tip('从旧到新');
  Future<void> input(String text) async {
    await t.enterText(field, text);
    await ready();
  }

  final edit = tip('区域布局');
  await press(edit);
  await check('zones', word('区域布局'));
  for (var z = 0; z < 4; z++) {
    final row = key('area-row-$z');
    if (row.evaluate().isEmpty) continue;
    await reveal(row);
    if (find.descendant(of: row, matching: word('固定')).evaluate().isNotEmpty)
      continue;
    await press(row);
    await check('region-${z + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await press(word('取消'));
  await t.longPress(sort.hitTestable().first);
  await ready();
  await check('entry-hold', tip('返回区域'));
  await press(tip('返回区域'));
  await press(word('取消'));
  if (stage == 'loading') {
    expect(card, findsOneWidget);
    expect(t.widget<InkWell>(card).onTap, isNull);
    await check('vod-wait', card);
    await press(tip('停止加载'));
    await check('vod-stop', word('已停止加载'));
    expect(card, findsNothing);
    await press(word('重新加载'));
    await check('vod-resume', card);
    expect(t.widget<InkWell>(card).onTap, isNotNull);
  } else if (stage == 'error') {
    await press(word('重试'));
    await check('vod-retry', card);
  } else if (stage == 'empty' || spec.id == 'detail.archiveEmpty') {
    final clear = word('清空筛选');
    await press(
      clear.evaluate().isEmpty ? word(videos ? '换一批视频' : '查看全部日期') : clear,
    );
    await check('vod-clear', card);
  }
  if (spec.id == 'detail.archiveMore') {
    await press(word('追加失败，重新加载'));
    await check('vod-more', word('已显示全部回放'));
  }
  if (videos) {
    if (spec.id != 'ui.media.platforms') await press(tip('视频分类'));
    await check('vod-genres', word('旅行'));
    await press(word('旅行'));
    await check('vod-travel', card);
    await press(word('全部'));
    await press(tip('视频分类'));
    await press(word('快手'));
    await check('vod-site', card);
    await press(tip('刷新目录'));
    await check('vod-reload', card);
  } else {
    if (douyu) {
      await press(word('回看记录'));
      await check('vod-history', card);
      await press(word('视频投稿'));
      await check('vod-posts', card);
      await press(word('回放推荐'));
      await check('vod-home', card);
    } else if (!huya && !creator) {
      await press(word('最近观看'));
      await check('vod-history', card);
      await press(word('全部回放'));
      await press(word('SOOP'));
      await check('vod-site', card);
    }
    final date = word('近 30 天').evaluate().isNotEmpty
        ? word('近 30 天')
        : word('全部日期');
    await press(date);
    await check('vod-date', word('近 7 天'));
    await reveal(word('自定范围'));
    await press(word('自定范围'));
    await check('vod-window', find.byType(RangeSlider));
    await press(word('取消'));
    await press(date);
    await press(word('近 7 天'));
    await check('vod-week', word('近 7 天'));
  }
  await press(sort);
  await check('vod-sort', tip('从新到旧'));
  await press(tip('从新到旧'));
  await input('not-a-title-404');
  await check('vod-empty', word('没有匹配的内容'));
  await press(word('清空筛选'));
  await press(key('archive-author-0'));
  expect(t.widget<TextField>(field).controller!.text, isNotEmpty);
  await check('vod-creator', tip('清空搜索'));
  await press(tip('清空搜索'));
  final drag = await t.startGesture(t.getCenter(sort.hitTestable().first));
  await t.pump(const Duration(milliseconds: 530));
  final header = key('region-0');
  await drag.moveTo(t.getTopLeft(header) + const Offset(78, 20));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(of: header, matching: tip('切换顺序'));
  await check('vod-move', moved.hitTestable());
  await press(moved);
  await check('vod-moved-sort', card);
  await press(card);
  expect(commands.last, startsWith('route.ArchivePlayer/'));
  await open(commands.last);
  expect(t.widget<SurfaceFrame64>(frame).spec.id, 'route.ArchivePlayer');
  await check('vod-open', frame);
}
