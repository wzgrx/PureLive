import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitCategory(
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
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder tip(String name) => find.byTooltip(name);
  Finder word(String name) => find.text(name, findRichText: true);
  Future<void> hit(Finder f) async {
    await reveal(f);
    await press(f);
  }

  Finder keyedRows(String prefix) => find.byWidgetPredicate(
    (w) =>
        w is ListTile &&
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith(prefix),
  );
  List<String> names = List<String>.of(areas);
  expect(names.length, 3);
  expect(names.first, '设置页头');
  expect(names.last, spec.title);
  final index = key('category-index');
  final field = key('category-filter');
  final restore = key('category-back');
  final body = key('category-body');
  final wide = index.evaluate().isNotEmpty;
  final filtered = field.evaluate().isNotEmpty;
  final empty = restore.evaluate().isNotEmpty;
  final tools = tip('编辑工具栏');
  if (stage == 'scroll1') {
    final setting = switch (spec.id) {
      'category.general' => 'auto_exit',
      'category.appearance' => 'language',
      'category.playback' => 'video_fit',
      'category.platforms' => 'auto_refresh',
      'subpage.portrait' => 'portrait_display',
      _ => null,
    };
    final id = switch (spec.id) {
      'category.accounts' => 'search.account_soop',
      'category.danmaku' => 'setting.danmaku_opacity',
      'category.recording' => 'search.rec_rw_timeout',
      'category.iptv' => 'search.iptv_epg_guide',
      'category.backupSync' => 'search.backup_dir_search',
      _ => setting == null ? null : 'setting.' + setting,
    };
    if (id != null) {
      final f = key('category-item-' + id);
      expect(f.hitTestable(), findsOneWidget, reason: spec.key);
      expect(
        t.getTopLeft(f).dy,
        greaterThanOrEqualTo(t.getTopLeft(body).dy - .5),
      );
      expect(
        t.getBottomRight(f).dy,
        lessThanOrEqualTo(t.getBottomRight(body).dy + .5),
      );
      if (const {
        'category.accounts',
        'category.iptv',
        'category.backupSync',
      }.contains(spec.id)) {
        expect(t.widget<ListTile>(f).tileColor, isNotNull);
        final list = find
            .descendant(of: body, matching: find.byType(Scrollable))
            .first;
        final pos = t.state<ScrollableState>(list).position;
        expect(
          pos.pixels,
          inInclusiveRange(pos.minScrollExtent, pos.maxScrollExtent),
        );
      }
      await check('category-anchor', f);
    }
  }
  if (wide) {
    expect(names[1], filtered ? '分类与筛选' : '分类目录');
    final current = find.descendant(
      of: index,
      matching: find.byWidgetPredicate((w) => w is ListTile && w.selected),
    );
    await check('category-current', current.hitTestable());
  }
  if (empty) expect(filtered, isFalse);
  await press(tools);
  await check('zones', word('区域布局'));
  for (final (i, name) in names.indexed) {
    await hit(word('0${i + 1}  $name'));
    await check('region-${i + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await press(word('取消'));

  if (filtered) {
    await t.enterText(field, '无此设置-64');
    await ready();
    await check('category-empty', word('没有匹配的设置'));
    await hit(word('查看全部设置'));
    expect(word('没有匹配的设置'), findsNothing);
    final tile = t.widget<ListTile>(keyedRows('category-item-').first);
    final label = (tile.title as Text).data!;
    await t.enterText(field, label);
    await ready();
    await check('category-match', find.byKey(tile.key!).hitTestable());
    await press(tip('清空筛选'));
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
  }

  // Only exposed, movable rows may be dragged. A protected row is never
  // substituted for a toggle, a radio group or a permission.
  final candidates = find.descendant(
    of: find.byWidgetPredicate((w) => w is LongPressDraggable),
    matching: keyedRows('category-item-'),
  );
  if (candidates.evaluate().isNotEmpty) {
    final tile = t.widget<ListTile>(candidates.first);
    final row = find.byKey(tile.key!);
    final label = (tile.title as Text).data!;
    await reveal(row);
    final sw = find.descendant(of: row, matching: find.byType(Switch));
    final old = sw.evaluate().isEmpty ? null : t.widget<Switch>(sw).value;
    await t.longPress(row.hitTestable().first);
    await ready();
    await check('category-hold', tip('返回区域'));
    await press(word('取消'));
    await reveal(row);
    final header = key('region-0');
    final gesture = await t.startGesture(t.getCenter(row.hitTestable().first));
    await t.pump(const Duration(milliseconds: 510));
    await gesture.moveTo(t.getTopLeft(header) + const Offset(61, 20));
    await t.pump();
    await gesture.up();
    await ready();
    final moved = find.descendant(of: header, matching: tip(label));
    await check('category-move', moved.hitTestable());
    expect(row, findsNothing);
    if (old != null) await press(moved);
    await press(tools);
    await press(tip('撤销'));
    await press(word('完成'));
    await reveal(row);
    await check('category-undo', row.hitTestable());
    if (old != null) {
      expect(t.widget<Switch>(sw).value, !old);
      await hit(sw);
      expect(t.widget<Switch>(sw).value, old);
    }
  }
  if (empty) {
    await hit(restore);
    expect(commands.last, 'category.playback');
    await open('category.playback');
    await check('category-available', key('category-body'));
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
    await check('category-fallback', restore);
    return;
  }
  if (spec.id == 'category.about') {
    final pref = find.descendant(
      of: key('category-item-search.auto_update'),
      matching: find.byType(Switch),
    );
    final initial = t.widget<Switch>(pref).value;
    await hit(pref);
    expect(t.widget<Switch>(pref).value, !initial);
    await hit(key('category-item-search.about_entry'));
    await open('route.About');
    final childSwitch = find.descendant(
      of: key('about:updateAuto'),
      matching: find.byType(Switch),
    );
    await reveal(childSwitch);
    expect(t.widget<Switch>(childSwitch).value, !initial);
    await check('category-child-auto', childSwitch);
    await press(childSwitch);
    expect(t.widget<Switch>(childSwitch).value, initial);
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
    await reveal(pref);
    expect(t.widget<Switch>(pref).value, initial);
    await check('category-parent-auto', pref);
  }
  if (spec.id == 'category.navigation') {
    await hit(key('category-item-setting.home_menus'));
    await open('setting.home_menus');
    await check('category-order', key('bar:关注'));
    await hit(tip('下移关注'));
    expect(
      t.getTopLeft(key('bar:关注')).dy,
      greaterThan(t.getTopLeft(key('bar:热门')).dy),
    );
    await check('category-reordered', key('bar:热门'));
    await hit(tip('上移关注'));
    expect(
      t.getTopLeft(key('bar:关注')).dy,
      lessThan(t.getTopLeft(key('bar:热门')).dy),
    );
    if (tip('返回').hitTestable().evaluate().isNotEmpty) {
      await press(tip('返回'));
      expect(commands.last, 'back');
    } else {
      // Wide lookup uses the category breadcrumb next to the main rail.
      await hit(word('导航与布局'));
      expect(commands.last, spec.id);
    }
    await open(null);
  }
  // Exercise the actual category tile, including the host's saved search and
  // scroll position. Opening a child directly would miss broken destinations.
  final mobile = const {'android', 'pad'}.contains(spec.profile);
  final paths = <String, Map<String, String>>{
    'category.danmaku': const {
      'search.video_danmaku_font': 'ui.settings.danmaku-fonts',
      'search.video_block_list': 'route.SettingsDanmuShield',
      'search.local_interaction_entry': 'route.LocalInteraction',
    },
    'category.accounts': const {
      'search.account_bilibili': 'ui.account.bili-accounts',
      'search.account_douyu': 'route.DouyuAccountCookie',
      'search.account_huya': 'route.HuyaCookie',
      'search.account_douyin': 'route.DouyinCookie',
      'search.account_kuaishou': 'route.KuaishouCookie',
      'search.account_yy': 'route.YyCookie',
      'search.account_xiaohongshu': 'ui.account.xhs',
      'search.account_twitch': 'route.TwitchCookie',
      'search.account_soop': 'route.Soop',
    },
    'category.recording': const {
      'search.rec_default_quality': 'search.rec_default_quality',
      'search.rec_directory': 'ui.record.directory',
      'search.rec_rw_timeout': 'search.rec_rw_timeout',
    },
    'category.iptv': const {
      'search.iptv_sources_link': 'route.Iptv',
      'search.iptv_sync_sources': 'search.iptv_sync_sources',
      'search.iptv_epg_guide': 'ui.iptv.guide',
    },
    'category.backupSync': const {
      'search.local_backup_entry': 'route.Backup',
      'search.backup_dir_search': 'route.Backup',
      'search.connect_webdav': 'route.WebDavPage',
      'search.connect_webdav_auto': 'ui.data.auto',
      'search.connect_lan_sync': 'route.RemoteSync',
      'search.connect_tv_sync': 'ui.data.tv-address',
    },
    'category.remoteCast': const {
      'search.playback_remote': 'route.PlaybackRemote',
      'search.connect_screen_mirror': 'ui.remote.screen',
    },
    'category.about': const {
      'search.online_update_entry': 'route.VersionPage',
      'search.version_history_entry': 'route.VersionHistory',
    },
    'subpage.diagnostics': const {
      'setting.diagnostics_logs': 'route.Logs',
      'setting.diagnostics_config_preview': 'ui.settings.config',
    },
    'subpage.audience': const {
      'setting.audience_platforms': 'setting.audience_platforms',
      'setting.audience_info': 'ui.settings.audience-data',
    },
    if (mobile)
      'subpage.backgroundPlay': const {
        'setting.background_guide_checks': 'setting.background_guide_checks',
      },
    if (mobile)
      'subpage.portrait': const {
        'setting.portrait_display': 'setting.portrait_display',
      },
    if (mobile || spec.profile == 'padmini')
      'category.platforms': const {
        'setting.platform_list': 'route.SettingsHotAreas',
        'setting.tags': 'route.SettingsTags',
        'setting.audience': 'subpage.audience',
      },
  }[spec.id];
  if (paths != null) {
    ScrollPosition position() => t
        .state<ScrollableState>(
          find.descendant(of: body, matching: find.byType(Scrollable)).first,
        )
        .position;
    for (final (i, step) in paths.entries.indexed) {
      final row = key('category-item-' + step.key);
      if (row.evaluate().isEmpty) {
        final pos = position();
        pos.jumpTo(pos.minScrollExtent);
        await ready();
        while (row.evaluate().isEmpty && pos.extentAfter > 0) {
          final before = pos.pixels;
          pos.jumpTo(
            (before + pos.viewportDimension * .8)
                .clamp(before, pos.maxScrollExtent)
                .toDouble(),
          );
          await ready();
          expect(pos.pixels, greaterThan(before), reason: step.key);
        }
      }
      expect(row, findsOneWidget, reason: step.key);
      final query = i == 0 && filtered
          ? (t.widget<ListTile>(row).title! as Text).data!
          : '';
      if (query.isNotEmpty) {
        await t.enterText(field, query);
        await ready();
      }
      await reveal(row);
      final offset = position().pixels;
      await press(row);
      expect(commands.last, step.value, reason: step.key);
      await open(step.value);
      final detail = find.byWidgetPredicate(
        (w) => w is SurfaceFrame64 && w.spec.id == step.value,
      );
      await check('category-detail-' + step.key.split('.').last, detail);

      // Never submit, log in or start an operation in a preview.
      // A related setting can display “关闭” as its *value*. Only the
      // actual return action restores the originating subpage and filter.
      final arrow = tip('返回').hitTestable();
      if (step.key == 'search.rec_directory' ||
          step.key == 'search.iptv_epg_guide') {
        // The true calling category stays painted but inert below the panel.
        final base = find.byWidgetPredicate(
          (w) => w is SurfaceFrame64 && w.spec.id == spec.id,
        );
        expect(base, findsOneWidget);
        expect(
          find.descendant(of: base, matching: tip('编辑工具栏')).hitTestable(),
          findsNothing,
        );
      }
      if (step.key == 'search.iptv_epg_guide') {
        expect(word('导入节目单'), findsWidgets);
        final apply = key('guide-apply');
        expect(t.widget<FilledButton>(apply).onPressed, isNull);
        await hit(key('guide-source-0'));
        await check('guide-file', word('匹配 12 个频道，另有 2 个待匹配。'));
        await hit(key('guide-source-1'));
        await check('guide-subscription', key('guide-source-1'));
        await press(apply);
        await check('guide-applied', word('已在预览中应用节目单'));
      }
      final close = tip('关闭').hitTestable();
      final exit = arrow.evaluate().isNotEmpty ? arrow : close;
      expect(exit, findsOneWidget, reason: step.value);
      await press(exit);
      expect(commands.last, 'back', reason: step.value);
      await open(null);
      expect(areas, names);
      expect(position().pixels, closeTo(offset, .5), reason: step.key);
      expect(row.hitTestable(), findsOneWidget, reason: step.key);
      if (filtered) expect(t.widget<TextField>(field).controller!.text, query);
      if (i == 0) await check('category-context', row);
      if (query.isNotEmpty) await press(tip('清空筛选'));
    }
  }
  if (wide) {
    final target = spec.id == 'category.appearance'
        ? 'navigation'
        : 'appearance';
    await hit(key('category-link-' + target));
    expect(commands.last, 'category.' + target);
    await open('category.' + target);
    await check('category-open', body);
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
    await check('category-return', body);
  }
}
