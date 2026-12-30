import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:purelive_astra_ui/src/studio64/settings_tier_catalog.dart';

void main() {
  test('direct entries use the original category indices and routes', () {
    expect([
      for (final entry in topLevelDirectSettings64)
        (entry.id, entry.groupIndex, entry.afterCategoryIndex,
            entry.targetRoute, entry.badge),
    ], [
      ('liveTranslation', 1, 3, 'translation.settings', 'Cat 1–4'),
      ('proxyVpn', 3, -1, 'proxy.hub', 'sing-box'),
    ]);
  });

  test('appearance opts into advanced while three categories opt into basic', () {
    for (final id in ['liquid_glass', 'liquid_glass_frost', 'custom_background',
        'loading_style', 'font_sizes', 'cross_spacing', 'main_spacing']) {
      expect(isAdvancedSetting64('category.appearance', 'setting.$id'), isTrue);
    }
    expect(isAdvancedSetting64('category.appearance', 'setting.theme'), isFalse);
    const basic = {
      'category.danmaku': ['search.video_danmaku_font', 'search.video_block_list',
        'search.local_interaction_entry', 'setting.pip_auto_scale'],
      'category.playback': ['setting.hardware_decoding', 'setting.playback_hud',
        'setting.live_play_desktop_split_pickers'],
      'category.general': ['setting.app_proxy', 'setting.player_proxy',
        'setting.local_watch_journal', 'setting.diagnostics_entry'],
    };
    for (final entry in basic.entries) {
      for (final id in entry.value) {
        expect(isAdvancedSetting64(entry.key, id), isFalse, reason: id);
      }
      expect(isAdvancedSetting64(entry.key, 'setting.unknown'), isTrue);
    }
    for (final category in ['category.accounts', 'category.navigation',
        'category.platforms', 'category.iptv', 'category.recording',
        'category.backupSync', 'category.remoteCast', 'category.about',
        'subpage.playback']) {
      expect(isAdvancedSetting64(category, 'setting.liquid_glass'), isFalse);
    }
  });

  test('danmaku presets retain their display order and rendering values', () {
    expect(danmakuPresets64.keys, ['默认均衡', '轻盈通透', '极简沉浸', '大屏护眼']);
    expect(danmakuPresets64.values, [
      (area: 100, opacity: 100, fontSize: 16, stroke: true),
      (area: 50, opacity: 75, fontSize: 15, stroke: true),
      (area: 25, opacity: 60, fontSize: 14, stroke: false),
      (area: 75, opacity: 90, fontSize: 20, stroke: true),
    ]);
  });

  test('TV groups contain unique controls with usable defaults and routes', () {
    expect(tvDirectSettings64.keys, ['appearance', 'navigation', 'playback',
      'danmaku', 'translation', 'proxy', 'accounts', 'general']);
    final groups = tvDirectSettings64.values.expand((items) => items);
    expect(groups.map((g) => g.rows.length), [4, 3, 4, 5, 5, 5, 4, 5, 5]);
    final rows = groups.expand((g) => g.rows);
    expect(rows.map((r) => r.id).toSet(), hasLength(rows.length));
    final choices = <String, String>{};
    final toggles = <String, bool>{};
    final links = <String, String?>{};
    for (final row in rows) {
      switch (row.kind) {
        case TvSettingKind64.choice:
          expect(row.choices, contains(row.initialValue));
          choices[row.title] = row.initialValue;
        case TvSettingKind64.toggle:
          toggles[row.title] = row.initialBool;
        case TvSettingKind64.link:
          expect(row.route, isNotEmpty);
          links[row.title] = row.route;
      }
    }
    expect(choices, {
      '界面模式': '自动', '主题颜色': '海蓝', '切换语言': '简体中文', '动效节奏': '利落轻快',
      '首选画质': '原画', '显示区域': '50%', '透明度': '80%',
    });
    expect(toggles, {
      '焦点放大': true, '导航栏始终展开': false, '硬件解码优先': true,
      '5% 过扫描安全边距': true, '显示飞行弹幕': true, '启用电视实时字幕': true,
      '双语上下翻转': false, '启用内置环回核心': true, '16 海外平台自动走代理': true,
      '启动时检查更新': true,
    });
    expect(links['电视实时字幕焦点设置'], 'tv.issue362_caption_focus');
    expect(links['局域网翻译主机 (18765)'], 'translation.companion_host');
    expect(links['离线模型与双语样式'], 'translation.settings');
    expect(links['代理订阅与分流 (sing-box)'], 'proxy.tv');
    expect(links['节点延迟测速'], 'proxy.nodes');
    expect(rows.singleWhere((r) => r.title == '主题颜色').swatchColor,
        const Color(0xFF2B6CE6));
    expect(rows.singleWhere((r) => r.title == '平台账号').initialValue, '已登录 0/9');
    expect(rows.singleWhere((r) => r.title == '检查更新').initialValue, 'v6.4');
  });
}
