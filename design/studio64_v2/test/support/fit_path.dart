import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitFit(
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
  final spec = t.widget<SurfaceFrame64>(find.byType(SurfaceFrame64).first).spec;
  final id = spec.id;
  Finder word(String label) => find.text(label, findRichText: true);
  Finder key(String name) => find.byKey(ValueKey(name));
  const fits = <String, BoxFit>{
    '完整显示': BoxFit.contain,
    '居中裁剪': BoxFit.cover,
    '拉伸铺满': BoxFit.fill,
    '按高度': BoxFit.fitHeight,
    '按宽度': BoxFit.fitWidth,
    '仅缩小': BoxFit.scaleDown,
  };
  // The supplied square-ish sample is well outside the portrait crop range.
  const portrait = <String, BoxFit>{
    '完整显示': BoxFit.contain,
    '氛围背景': BoxFit.contain,
    '适度裁剪': BoxFit.contain,
    '铺满画面': BoxFit.cover,
  };
  const follow = '跟随全局画面比例';
  final wall = id == 'ui.multi.aspect';
  final settings = id.startsWith('setting.');
  final vertical =
      id == 'setting.portrait_display' || id == 'ui.room.portrait-fit';
  final options = vertical ? portrait : fits;

  Finder imageAt(int i) => key('tv-fit-$i');
  Future<void> tvRow(String label) async {
    final row = key('option:$label');
    await reveal(row);
    await press(row);
    if (spec.kind == 'choice' && row.evaluate().isNotEmpty) {
      final viewport = find
          .ancestor(of: row, matching: find.byType(ListView))
          .first;
      final bounds = t.getRect(viewport);
      final item = t.getRect(row);
      expect(item.top, greaterThanOrEqualTo(bounds.top - .5), reason: label);
      expect(item.bottom, lessThanOrEqualTo(bounds.bottom + .5), reason: label);
    }
  }

  Future<void> tvSelect(String label, String value) async {
    await tvRow(label);
    final choice = find.descendant(
      of: find.byType(GridView),
      matching: word(value),
    );
    final option = find
        .ancestor(of: choice, matching: find.byType(InkWell))
        .first;
    await reveal(option);
    await press(option);
    expect(
      find.descendant(of: key('option:$label'), matching: word(value)),
      findsOneWidget,
    );
  }

  void split() {
    final a = t.getRect(imageAt(0)), b = t.getRect(imageAt(1));
    expect(a.right, b.left);
    expect(a.top, b.top);
    expect(a.height, spec.height);
    expect(b.height, spec.height);
    expect(b.right, spec.width);
  }

  if (spec.tv && !id.contains('overlay') && id != 'ui.tv.multi-layout') split();
  if (id == 'ui.tv.multi-options') {
    // TV puts IgnorePointer around its label so that the row owns focus.
    final row = key('option:画面比例');
    await reveal(row);
    await press(row);
    await check('tv-fit-open', word(follow));
    await press(find.byTooltip('关闭'));
    expect(find.descendant(of: row, matching: word('自动')), findsOneWidget);
    for (final (i, label) in [...fits.keys, follow].indexed) {
      await press(row);
      final option = find
          .ancestor(of: word(label), matching: find.byType(InkWell))
          .first;
      await reveal(option);
      await press(option);
      final selected = find.descendant(of: row, matching: word(label));
      expect(t.widget<Image>(imageAt(0)).fit, fits[label] ?? BoxFit.contain);
      expect(t.widget<Image>(imageAt(1)).fit, BoxFit.contain);
      split();
      await check('tv-fit-$i', selected);
    }
    await tvRow('画面边框');
    expect(key('tv-fit-border'), findsNothing);
    await tvRow('画面边框');
    await check('tv-frame', key('tv-fit-border'));
    return;
  }
  if (spec.tv) {
    final body = imageAt(0);
    switch (id) {
      case 'ui.tv.multi-confirm':
      case 'ui.tv.multi-help':
        await check('tv-safe', key('safety:0'));
        await press(key('safety:0'));
        expect(commands.last, 'back');
        return;
      case 'ui.tv.multi-link':
        await t.enterText(
          find.byType(TextField).first,
          'https://live.bilibili.com/6',
        );
        await ready();
        await check('tv-link', find.byType(TextField));
        await tvRow('识别房间');
        await check('tv-link-result', word('已保存本次预览'));
        return;
      case 'ui.tv.multi-record':
        await check('tv-record', key('option:录制设置'));
        await tvRow('录制设置');
        expect(commands.last, 'tv.shell.RecordSettings');
        return;
      case 'ui.tv.multi-actions':
        await tvRow('暂停');
        expect(word('画面 1 · 已暂停'), findsOneWidget);
        await check('tv-pause', word('继续'));
        await tvRow('暂停');
        expect(word('画面 1 · 正在播放'), findsOneWidget);
        await tvRow('画面设置');
        expect(commands.last, 'ui.tv.multi-options');
        return;
      case 'ui.tv.multi-overlay':
        final area = t.getRect(imageAt(1));
        expect(area.width, lessThan(spec.width / 2));
        await tvSelect('位置', '左下角');
        final moved = t.getRect(imageAt(1));
        expect(moved.left, lessThan(area.left));
        expect(moved.top, greaterThan(area.top));
        await check('tv-corner', imageAt(1));
        await tvSelect('形状', '圆形');
        expect(t.getSize(imageAt(1)).aspectRatio, 1);
        await tvSelect('大小', '20%');
        expect(t.getSize(imageAt(1)).width, lessThan(area.width));
        await tvRow('边框');
        await check('tv-small', imageAt(1));
        await tvSelect('主画面', '画面2');
        expect(
          find.descendant(of: key('option:辅画面'), matching: word('画面1')),
          findsOneWidget,
        );
        await check('tv-swap', body);
        break;
      case 'ui.tv.shared-overlay':
        await tvRow('启用主辅叠加');
        split();
        await check('tv-overlay-off', body);
        await tvRow('启用主辅叠加');
        await tvSelect('辅画面数量', '3');
        expect(word('三角悬浮'), findsOneWidget);
        await check('tv-three', imageAt(3));
        await tvRow('布局方案');
        expect(commands.last, 'ui.tv.overlay-preset');
        return;
      case 'ui.tv.multi-layout':
        for (final (i, count) in [2, 2, 4, 6, 9].indexed) {
          await tvRow(spec.items[i]);
          expect(imageAt(count), findsNothing);
          final menu = t.getRect(key('option:左右双屏'));
          for (int n = 0; n < count; n++) {
            expect(t.getRect(imageAt(n)).right, lessThan(menu.left));
          }
          if (i == 1) expect(t.getRect(body).bottom, t.getRect(imageAt(1)).top);
          await check('tv-layout-$i', imageAt(count - 1));
        }
        await tvRow('主辅叠加');
        expect(commands.last, 'ui.tv.multi-overlay');
        return;
      case 'ui.tv.overlay-choice':
        final first = t.widget<Image>(body).image;
        await tvRow(spec.items.last);
        expect(t.widget<Image>(body).image, isNot(first));
        await check('tv-pick-main', imageAt(1));
        break;
      case 'ui.tv.overlay-preset':
        for (final (i, count) in [1, 4, 5].indexed) {
          await tvRow(spec.items[i]);
          expect(imageAt(count + 1), findsNothing);
          await check('tv-preset-$i', imageAt(count));
        }
        break;
      default:
        expect([
          'ui.tv.multi-danmaku',
          'ui.tv.multi-quality',
          'ui.tv.multi-line',
        ], contains(id));
        for (final (i, label) in spec.items.indexed) {
          await tvRow(label);
          await check('tv-pick-$i', word('已选择 ' + label));
        }
    }
    await press(key('leave'));
    expect(commands.last, 'back');
    return;
  }

  expect(const {
    'setting.video_fit',
    'setting.portrait_display',
    'ui.room.fit',
    'ui.room.portrait-fit',
    'ui.multi.aspect',
  }, contains(id));
  Finder cell(int number) => find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == '画面 $number',
  );
  BoxFit? rendered([int number = 2]) {
    final image = wall
        ? find.descendant(of: cell(number), matching: find.byType(Image)).first
        : key('fit-preview');
    return t.widget<Image>(image).fit;
  }

  Future<void> tapLabel(String label, {bool upwards = false}) async {
    final item = word(label);
    if (item.evaluate().isEmpty && !settings) {
      final list = find
          .descendant(
            of: key('${spec.key}-surface'),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(
        item,
        upwards ? -90 : 90,
        scrollable: list,
        maxScrolls: 10,
      );
      await ready();
    }
    await reveal(item);
    await press(item);
  }

  void selected(String label) {
    final tile = find.widgetWithText(ListTile, label);
    if (wall) {
      expect(
        find.descendant(
          of: tile,
          matching: find.byIcon(Icons.radio_button_checked),
        ),
        findsOneWidget,
      );
    } else {
      expect(t.widget<ListTile>(tile).selected, isTrue, reason: label);
    }
  }

  final initial = wall
      ? follow
      : vertical
      ? '氛围背景'
      : '完整显示';
  selected(initial);
  expect(rendered(), BoxFit.contain);
  if (vertical) {
    expect(word('强制竖屏'), findsNothing);
    expect(StudioVideoModes64.portraitFit('balanced', .82, 1), BoxFit.contain);
    expect(StudioVideoModes64.portraitFit('balanced', .9, 1), BoxFit.cover);
    expect(StudioVideoModes64.portraitFit('balanced', 1.22, 1), BoxFit.contain);
  }
  for (final (i, entry) in options.entries.indexed) {
    await tapLabel(entry.key);
    selected(entry.key);
    expect(rendered(), entry.value, reason: '${spec.key} ${entry.key}');
    if (vertical) {
      final reduced = MediaQuery.disableAnimationsOf(
        t.element(key('fit-preview')),
      );
      expect(
        key('fit-ambient'),
        entry.key == '氛围背景' && !reduced ? findsOneWidget : findsNothing,
      );
    }
    if (wall) expect(rendered(1), BoxFit.contain);
    await check('fit-$i', word(entry.key).hitTestable());
  }
  if (wall) {
    await press(cell(1));
    await tapLabel('拉伸铺满', upwards: true);
    expect(rendered(1), BoxFit.fill);
    expect(rendered(2), BoxFit.scaleDown);
    await check('fit-independent', word('选中 1 号画面'));
    await press(cell(2));
    selected('仅缩小');
    await tapLabel(follow, upwards: true);
    selected(follow);
    expect(rendered(1), BoxFit.fill);
    expect(rendered(2), BoxFit.contain);
    await check('fit-follow', word(follow).hitTestable());
  } else if (id == 'ui.room.fit') {
    await tapLabel('水平镜像');
    await check('fit-mirror', key('fit-mirror'));
    expect(rendered(), BoxFit.scaleDown);
    await tapLabel('水平镜像');
    expect(key('fit-mirror'), findsNothing);
  } else if (vertical) {
    await tapLabel(initial, upwards: true);
    selected(initial);
    expect(rendered(), BoxFit.contain);
    await check('fit-ambient', word(initial).hitTestable());
  }
  if (!settings) {
    await press(find.byTooltip('关闭'));
    expect(commands.last, 'back');
  }
}
