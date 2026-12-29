import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitTvMedia(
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
  final role = spec.meta['layout'];
  final scene = id.startsWith('ui.tv.') ? id.substring(6) : id;
  final frame = find.byType(SurfaceFrame64).first;
  Future<void> tap(String name) async {
    final f = key(name);
    if (f.hitTestable().evaluate().isEmpty) await reveal(f);
    await press(f);
  }

  Future<void> keypress(LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await ready();
  }

  Future<void> child(String trigger, String route, String step) async {
    final before = commands.length;
    await tap(trigger);
    expect(commands.length, before + 1, reason: trigger);
    expect(commands.last, route, reason: trigger);
    await open(route);
    expect(t.widget<SurfaceFrame64>(frame).spec.id, route);
    await check(step, frame);
    await open(null);
  }

  Future<void> edit(String label) async {
    final f = key('tool:media:' + label);
    await t.longPress(f.hitTestable().first);
    await ready();
    final back = find.byTooltip('返回区域');
    await check('tv-edit-one', back);
    await press(back);
    await check('tv-edit-map', key('area-panel-null'));
    await press(word('取消'));
    expect(key('area-panel-null'), findsNothing);
  }

  if (scene == 'detail.tvRestore') {
    await tap('detail:手机模式');
    await check('tv-alt-mode', key('detail:手机模式'));
    await tap('detail:自动');
    await check('tv-auto-mode', key('detail:自动'));
    await tap('detail:关闭');
    expect(commands.last, 'back');
    return;
  }
  if (scene == 'detail.tvUpdate') {
    await child('detail:查看更新', 'tv.shell.VersionPage', 'tv-version');
    await tap('detail:稍后');
    expect(commands.last, 'back');
    return;
  }
  if (scene == 'mode') {
    await child('option:视频', 'ui.tv.video-home', 'tv-switch-video');
    await child('option:音乐', 'ui.tv.music-now', 'tv-switch-music');
    await child('option:直播', 'tv.route.Initial', 'tv-switch-live');
    return;
  }
  if (role == 'confirm') {
    await keypress(LogicalKeyboardKey.select);
    expect(commands.last, 'back');
    await tap('safety:1');
    await check('tv-confirmed', word('示例操作未写入设备'));
    return;
  }
  if (role == 'form') {
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    if (scene == 'music-add' ||
        scene == 'music-import-url' ||
        scene == 'keyboard') {
      final action = spec.items.firstWhere(
        (s) => ['确认', '创建', '识别歌单'].contains(s),
      );
      await tap('option:' + action);
      await check(
        'tv-required',
        find.textContaining('请填写', findRichText: true),
      );
    }
    await t.enterText(
      field,
      scene == 'music-import-url' ? '123456789' : '周末听歌',
    );
    await ready();
    await check('tv-filled', field);
    final commit = spec.items.firstWhere(
      (s) => ['确认', '创建', '保存', '识别歌单'].contains(s),
    );
    await tap('option:' + commit);
    await check('tv-saved', word('已保存本次预览'));
    return;
  }
  if (role == 'state') {
    await child('safety:0', 'tv.shell.SettingsAccount', 'tv-account');
    await tap('safety:1');
    expect(commands.last, 'back');
    return;
  }
  if (role == 'comments') {
    await tap('chat:最新');
    await check('tv-newest', key('chat:最新'));
    await tap('chat:热门');
    await check('tv-most-liked', key('chat:热门'));
    await tap('leave');
    expect(commands.last, 'back');
    return;
  }
  if (role == 'choice') {
    final name = spec.items[1].split('=').first;
    await tap('option:' + name);
    if (scene == 'video-favorite') {
      await check('tv-add-folder', word('已加入' + name));
      await tap('option:' + name);
      await check('tv-remove-folder', word('已从' + name + '移出'));
    } else if (scene == 'music-quality') {
      await check('tv-quality-blocked', word('需要相应账号或音源支持'));
    } else {
      await check('tv-choice', word('已选择 ' + name));
      if (scene == 'video-quality') {
        await tap('option:1080P');
        await check('tv-quality-blocked', word('需要相应账号或音源支持'));
      }
    }
    await tap('leave');
    expect(commands.last, 'back');
    return;
  }
  if (role == 'drawer' || role == 'dialog') {
    final (option, dest) = switch (scene) {
      'music-queue' => ('云朵的形状', 'music-player'),
      'song' => ('加入歌单', 'music-save'),
      'music-save' => ('新建歌单并加入', 'music-add'),
      'video-parts' => ('第2段·前行', 'video-player'),
      'video-actions' => ('视频详情', 'video-detail'),
      'music-import' => ('输入歌单链接', 'music-import-url'),
      _ => throw StateError('uncovered dialog ' + scene),
    };
    await child('option:' + option, 'ui.tv.' + dest, 'tv-dialog-action');
    if (scene == 'video-actions')
      await child('option:从本机历史移除', 'ui.tv.video-confirm', 'tv-remove-video');
    await tap('leave');
    expect(commands.last, 'back');
    return;
  }
  if (role == 'batch') {
    await tap('tool:media:全选');
    await check('tv-select-all', word('已选 4 项'));
    await tap('tool:media:反选');
    await check('tv-invert', word('已选 0 项'));
    await tap('media-item:0');
    await tap('tool:media:确认导入');
    await check('tv-import-one', word('已确认 1 项 · 本地示例'));
    return;
  }
  if (scene.endsWith('-search')) {
    await tap('tool:media:输入关键词');
    final field = find.byType(TextField);
    await check('tv-search-input', field);
    await t.enterText(field, '海');
    await ready();
    await tap('save');
    await check('tv-search-results', word('正在查找 · 海'));
    await tap('tool:media:输入关键词');
    await t.enterText(field, '无对应结果');
    await ready();
    await tap('save');
    await check('tv-zero', word('暂无匹配结果'));
    await tap('retry');
    await check('tv-search-clear', word('大家在搜'));
    await tap(scene == 'video-search' ? 'suggestion:山野纪行' : 'suggestion:夏日海岸');
    await check('tv-trending', key('media-item:0'));
    await child('tool:media:手机输入', 'ui.tv.phone-input', 'tv-phone-input');
    return;
  }
  if (scene == 'music-mini') {
    await tap('mini-toggle');
    await check('tv-mini-pause', word('继续播放'));
    await tap('mini-next');
    await check('tv-mini-next', word('云朵的形状    ·    北辰'));
    await child('mini-open', 'ui.tv.music-player', 'tv-mini-open');
    return;
  }
  if (scene == 'video-player' || scene == 'music-player') {
    await tap('tool:media:暂停');
    await check('tv-paused', word('继续播放'));
    await tap('tool:media:暂停');
    final video = scene == 'video-player';
    await tap(video ? 'tool:media:下一集' : 'tool:media:下一首');
    await check('tv-skip', word('00:00'));
    if (video) {
      await child('tool:media:画质', 'ui.tv.video-quality', 'tv-quality');
      await child('tool:media:选集', 'ui.tv.video-parts', 'tv-parts');
      await child('tool:media:评论', 'ui.tv.video-comments', 'tv-comments');
    } else {
      await child('tool:media:音质', 'ui.tv.music-quality', 'tv-quality');
      await child('tool:media:播放队列', 'ui.tv.music-queue', 'tv-queue');
    }
    return;
  }
  if (scene == 'video-season') {
    final later = stage == 'scroll1';
    await tap(later ? 'tool:media:第 1–18 集' : 'tool:media:第 19–36 集');
    await check('tv-season-page', word(later ? '第 1 集' : '第 19 集'));
  }
  if (scene == 'video-home' ||
      scene == 'music-now' ||
      scene == 'music-playlists' ||
      scene == 'video-areas') {
    await edit(spec.items.first.split('=').first);
  }
  final links = switch (scene) {
    'music-now' => {'播放队列': 'music-queue', '播放模式': 'music-mode'},
    'music-playlists' => {'新建歌单': 'music-add', '导入歌单': 'music-import'},
    'music-list' => {'重命名': 'music-rename', '删除歌单': 'music-delete'},
    'music-recent' => {'清空最近播放': 'music-clear'},
    'music-daily' => {'选择推荐来源': 'music-source'},
    'video-home' => {'推荐': 'video-recommended', '热门': 'video-popular'},
    'video-mine' => {
      '关注': 'video-following',
      '稍后再看': 'video-later',
      '收藏夹': 'video-folders',
      '历史记录': 'video-history',
      '追番': 'anime',
      '追剧': 'series',
    },
    'video-space' => {'已关注': 'unfollow-creator', '作品排序': 'video-order'},
    'video-detail' => {
      '收藏': 'video-favorite',
      '选择分集': 'video-parts',
      '评论': 'video-comments',
    },
    'video-history' => {'删除记录': 'video-confirm'},
    'anime' => {'取消追番': 'unfollow-season'},
    _ => const <String, String>{},
  };
  for (final link in links.entries) {
    await child(
      'tool:media:' + link.key,
      'ui.tv.' + link.value,
      'tv-link-' + link.value,
    );
  }
  final dest = switch (scene) {
    'music-playlists' => 'music-list',
    'music-dynamics' => 'music-album',
    'music-mine' || 'music-artists' || 'music-follow' => 'music-author',
    'video-mine' || 'video-following' => 'video-space',
    'video-folders' => 'video-folder',
    'video-cinema' || 'anime' || 'series' => 'video-season',
    'video-detail' || 'video-season' => 'video-player',
    _ => scene.startsWith('music-') ? 'music-player' : 'video-detail',
  };
  await child('media-item:0', 'ui.tv.' + dest, 'tv-open-card');
}
