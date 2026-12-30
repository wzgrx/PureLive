import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

/// Real interactive walkthrough coverage for all 51 PureLive 6.4+ Feature Pack
/// extension identities (`batch.py --extensions-only --paths-only` / `--review`).
Future<void> visitExtension(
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
  final host = t.widget<SurfaceFrame64>(find.byType(SurfaceFrame64).first);
  final id = host.spec.id;
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder word(String text) => find.text(text, findRichText: true);

  Future<void> show(Finder target) async {
    if (target.hitTestable().evaluate().isNotEmpty) return;
    final scrollables = find.byType(Scrollable);
    if (target.evaluate().isEmpty && scrollables.evaluate().isNotEmpty) {
      for (var i = 0; i < scrollables.evaluate().length; i++) {
        try {
          await t.scrollUntilVisible(
            target,
            180,
            scrollable: scrollables.at(i),
            maxScrolls: 16,
          );
          await ready();
          if (target.evaluate().isNotEmpty) break;
        } catch (_) {}
      }
    }
    if (target.evaluate().isNotEmpty && target.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(
        target.evaluate().first,
        alignment: 0.5,
      );
      await ready();
    }
    if (target.evaluate().isNotEmpty && target.hitTestable().evaluate().isEmpty) {
      await reveal(target);
    }
  }

  Future<void> tapKey(String name) async {
    final target = key(name);
    await show(target);
    await press(target);
  }

  switch (id) {
    case 'proxy.hub':
      await check('init', key('proxy-hub-zero-vpn-conflict'));
      await tapKey(stage == 'bridge' ? 'proxy-mode-singbox' : 'proxy-mode-clash');
      await check('mode-switch', key('proxy-hub-zero-vpn-conflict'));

    case 'proxy.nodes':
      await tapKey('proxy-region-SG');
      await check('region-sg', key('proxy-node-sg-edge-01'));
      await tapKey('proxy-node-sg-edge-01');
      await check('select-node', key('proxy-node-sg-edge-01'));

    case 'proxy.room_sheet':
      await check('hud-overvideo', key('proxy-room-hud'));
      await tapKey('proxy-room-rule-toggle');
      await check('rule-toggle', key('proxy-room-hud'));

    case 'proxy.tv':
      await check('tv-hints', word('确定键切换 / 左右切栏'));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await ready();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await ready();
      await check('tv-select', word('确定键切换 / 左右切栏'));

    case 'translation.zones4':
      await check('preview', key('z4-preview-portrait'));
      await tapKey('z4-p_speech-flip');
      await check('flip-order', key('z4-p_speech-flip'));

    case 'translation.engines_v2':
      await check('webdav-guard', key('engine-webdav-secret-badge'));
      await tapKey('engine-card-ml_kit');
      await check('engine-mlkit', key('engine-card-ml_kit'));

    case 'translation.hud_dual':
      await check('dual-hud', key('dual-latency-hud'));
      await tapKey('hud-dual-flip-btn');
      await check('dual-flip', key('dual-latency-hud'));

    case 'translation.multiview_cc':
      await tapKey('mvcc-tile-2');
      await check('focus-tile-2', key('mvcc-caption-2'));
      await tapKey('mvcc-mode-toggle');
      await check('mode-toggle', key('mvcc-tile-2'));

    case 'craft64.liquid_glass':
      await tapKey('craft-glass-overvideo-switch');
      await check('overvideo-toggle', key('craft-glass-overvideo-switch'));

    case 'craft64.motion_physics':
      await tapKey('carry-toggle');
      await check('number-carry', key('motion-number-carry'));
      await tapKey(stage == 'cancel' ? 'kf-mid' : 'kf-cancel');
      await check('keyframe-switch', key('motion-number-unit'));

    case 'craft64.dnd_zones':
      await tapKey('dnd-move-right');
      await check('sibling-shift', key('dnd-chip-play'));
      await tapKey('dnd-chip-play');
      await tapKey('dnd-try-remove');
      await check('required-guard', key('dnd-chip-play'));

    case 'craft64.theme_matrix':
      await tapKey('theme-accent-1');
      await check('accent-switch', key('theme-hc-polarity'));
      await tapKey('theme-hc-polarity');
      await check('hc-polarity', key('theme-hc-polarity'));

    case 'client.macos_window':
      await check('traffic-inset', key('macos-traffic-inset'));
      await tapKey('macos-key-⌘R');
      await check('shortcut-refresh', key('macos-refresh-count'));

    case 'client.desktop_tray':
      await tapKey('tray-menu-mute');
      await check('tray-mute', key('tray-menu-mute'));
      await tapKey('cursor-wake-reset');
      await check('cursor-reset', key('cursor-step-down'));

    case 'client.fold_ios_safe':
      if (key('fold-posture-toggle').evaluate().isNotEmpty) {
        await tapKey('fold-posture-toggle');
        await check('fold-hinge', key('fold-hinge-band'));
      } else {
        await tapKey('ios-orientation-toggle');
        await check('ios-island', key('ios-island-band'));
      }

    case 'client.room_quick_switch':
      if (key('room-quick-switch-drawer').evaluate().isEmpty) {
        await tapKey('room-primary-switch-btn');
      }
      await check('quick-drawer', key('room-quick-switch-drawer'));
      await tapKey('quick-host-h2');
      await check('host-switched', word('海滨公路日落骑行'));

    case 'tv.issue362_align':
      await tapKey('align-ruler-toggle');
      await check('ruler-toggle', key('align-ruler-toggle'));

    case 'tv.issue362_dpad_guard':
      if (host.spec.tv) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await ready();
        await check('dpad-guard', key('tv-dpad-ok'));
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await ready();
        await check('dpad-ok-toggle', key('tv-dpad-ok'));
      } else {
        await tapKey('tv-dpad-right');
        await check('dpad-guard', key('tv-dpad-ok'));
        await tapKey('tv-dpad-ok');
        await check('dpad-ok-toggle', key('tv-dpad-ok'));
      }

    case 'tv.issue362_caption_focus':
      await tapKey('caption-focus-down');
      await check('focus-step', key('caption-focus-up'));

    case 'system.issue361_362_update':
      await tapKey('vod-seek-fwd');
      await check('anchor-seek', key('vod-seek-fwd'));

    case 'room.zone4_tabs':
      await tapKey('zone4-add-sc');
      await check('add-sc', key('zone4-sc-flow'));
      await tapKey('zone4-compact-toggle');
      await check('compact-toggle', key('zone4-tab-bar'));

    case 'room.sc_ticker_rail':
      await tapKey('sc-multicurrency-toggle');
      await check('currency-toggle', key('sc-rail-amount'));
      await tapKey('sc-simulate-add');
      await check('simulate-sc', key('sc-rail-count'));

    case 'room.discussion_filters':
      await tapKey('filters-blocks-toggle');
      await check('blocks-toggle', key('filters-count-flow'));
      await tapKey('filters-note-toggle');
      await check('note-toggle', key('filters-count-flow'));

    case 'room.vpn_live_slot':
      await tapKey(stage == 'direct' ? 'vpn-mode-overseas' : 'vpn-mode-direct');
      await check('vpn-mode-switch', key('vpn-slot-chip'));

    case 'platforms.badges_ranks':
      await tapKey('badges-level-toggle');
      await check('level-toggle', key('badges-region-tabs'));
      await tapKey('badges-unified-toggle');
      await check('unified-toggle', key('badges-region-tabs'));

    case 'platforms.gifts_combos':
      await tapKey('combo-plus-one');
      await check('combo-inc', key('gifts-combo-flow'));
      await tapKey('combo-merge-toggle');
      await check('merge-toggle', key('gifts-combo-flow'));

    case 'platforms.rich_formats':
      await tapKey('rich-deletion-toggle');
      await check('deletion-toggle', key('rich-mode-tabs'));
      await check('bidi-present', key('rich-bidi-card'));

    case 'platforms.all35_matrix':
      await check('count-flow', key('all35-count-flow'));
      await tapKey(stage == 'overseas' ? 'all35-site-twitch' : 'all35-site-bilibili');
      await check('site-nav', key('all35-count-flow'));

    case 'system.resilience_matrix':
      await tapKey('resilience-audioonly-switch');
      await check('audioonly-toggle', key('resilience-audioonly-switch'));

    case 'system.perf_frame_budget':
      await tapKey('perf-glass-downgrade-switch');
      await check('glass-downgrade', key('perf-glass-banner'));
      await tapKey('perf-dedupe-switch');
      await check('dedupe-toggle', key('perf-glass-banner'));

    case 'system.a11y_privacy_i18n':
      if (stage == 'i18n_de') {
        await tapKey('i18n-tab-ru');
        await check('i18n-ru', key('i18n-sample-caption'));
        await tapKey('privacy-mask-toggle');
        await check('privacy-toggle', key('privacy-mask-toggle'));
      } else {
        await tapKey('privacy-mask-toggle');
        await check('privacy-toggle', key('privacy-mask-toggle'));
        await tapKey('i18n-tab-ru');
        await check('i18n-ru', key('i18n-sample-caption'));
      }

    case 'system.hardware_schedule':
      await tapKey('schedule-swap-priority');
      await check('priority-swap', key('schedule-conflict-0'));
      await tapKey('schedule-sleep-plus');
      await check('sleep-plus', key('schedule-sleep-minutes'));

    case 'compliance.hymt_territory_notice':
    case 'compliance.source_sbom':
    case 'compliance.distribution_flavors':
    case 'verification.certification_dashboard':
    case 'system.trusted_update_preflight':
    case 'record.crash_remux_recovery':
    case 'proxy.bootstrap_transport_health':
    case 'translation.model_governance':
    case 'translation.multiview_lease':
    case 'tv.surfaceview_lifecycle':
    case 'client.desktop_host_lifecycle':
    case 'replay.anchor_locked_seek':
    case 'room.read_anchor_moderation':
    case 'iptv.epg_continuity':
    case 'translation.pinned_settings':
    case 'translation.companion_host':
    case 'mini.translated_window':
    case 'translation.lease_isolation':
    case 'system.v611_qa_matrix':
      const bpTabSwitch = <String, (String mainTab, String altId, String altTab)>{
        'compliance.hymt_territory_notice': ('Apache-2.0 总览', 'blocked_eu_uk_kr', '历史退役拦截'),
        'compliance.source_sbom': ('许可总览', 'mpv_ffmpeg_sbom', '媒体 SBOM'),
        'compliance.distribution_flavors': ('三轨矩阵', 'google_play', 'Google Play'),
        'verification.certification_dashboard': ('信任域总览', 'certified_ci', 'CERTIFIED_CI'),
        'system.trusted_update_preflight': ('预检总览', 'manifest_verified', '清单验签'),
        'record.crash_remux_recovery': ('恢复队列', 'remux_progress', '重封装进度'),
        'proxy.bootstrap_transport_health': ('双平面总览', 'elf16k_wx_guard', '16KiB W^X'),
        'translation.model_governance': ('治理总览', 'single_ort_silence_gate', '单 ORT 与静音门'),
        'translation.multiview_lease': ('租约总览', 'lease_transfer', '租约移交'),
        'tv.surfaceview_lifecycle': ('Underlay 稳态', 'surface_recreated', '表面重建'),
        'client.desktop_host_lifecycle': ('三桌面总览', 'windows_jobobject', 'Win JobObject'),
        'replay.anchor_locked_seek': ('PTS 锚定', 'forward10_pts', '+10s 前跳'),
        'room.read_anchor_moderation': ('讨论流总览', 'history_locked', '上翻锁锚点'),
        'iptv.epg_continuity': ('EPG 总览', 'midnight_boundary', '跨午夜与缺档'),
        'translation.pinned_settings': ('顶固预览', 'cat1_tinyasr', 'Cat 1 离线矩阵'),
        'translation.companion_host': ('主机运行态', 'tls_pinned_pair', 'TLS 指纹锁定'),
        'mini.translated_window': ('标准小窗翻译', 'compact_240', '<240dp 折叠'),
        'translation.lease_isolation': ('双持有租约', 'cross_room_guard', '跨房零串味'),
        'system.v611_qa_matrix': ('发版总览', 'qa_space_313b', '313B <-> 32K'),
      };
      final pair = bpTabSwitch[id]!;
      await check('hero-init', key('bp-hero-$id-$stage'));
      final act = key('bp-act-$id');
      if (act.evaluate().isNotEmpty) {
        await show(act);
        await press(act);
      }
      final targetStage = stage == pair.$2 ? 'main' : pair.$2;
      final targetLabel = stage == pair.$2 ? pair.$1 : pair.$3;
      final tabFinder = find.descendant(
        of: key('bp-tabs-$id'),
        matching: find.text(targetLabel, findRichText: true),
      );
      await show(tabFinder);
      await press(tabFinder);
      await check('tab-switch', key('bp-hero-$id-$targetStage'));

    default:
      throw StateError('Unhandled Studio 6.4 extension identity: $id');
  }
}
