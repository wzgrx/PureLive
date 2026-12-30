import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/atlas.dart';

void main() {
  Map read(String name) => jsonDecode(File('assets/$name.json').readAsStringSync());
  final base = read('catalog'), ext = read('catalog_extensions');
  final baseKeys = {for (final row in base['boards']) row[0] as String};
  final Map entries = ext['entries'];
  final List boards = ext['boards'], packs = ext['packs'];
  const phase5 = {
    'room.zone4_tabs': ['highlights', 'compact'],
    'room.sc_ticker_rail': ['expanded', 'multicurrency'],
    'room.discussion_filters': ['marked', 'blocks'],
    'room.vpn_live_slot': ['tray', 'direct'],
    'platforms.badges_ranks': ['western', 'krjp'],
    'platforms.gifts_combos': ['burst', 'unmerged'],
    'platforms.rich_formats': ['bidi', 'overflow'],
    'platforms.all35_matrix': ['overseas', 'domestic'],
    'system.resilience_matrix': ['agegate', 'audioonly'],
    'system.perf_frame_budget': ['storm', 'unfocused'],
    'system.a11y_privacy_i18n': ['privacy', 'i18n_de'],
    'system.hardware_schedule': ['storage', 'schedule'],
  };

  const phase7 = {
    'compliance.hymt_territory_notice': (
      ['android', 'androidDark', 'windows'],
      ['provider_notice', 'blocked_eu_uk_kr', 'opus_fallback'],
    ),
    'compliance.source_sbom': (
      ['android', 'mac', 'linux'],
      ['corresponding_source', 'mpv_ffmpeg_sbom', 'nonfree_blocked'],
    ),
    'compliance.distribution_flavors': (
      ['android', 'ios', 'mac'],
      ['sideload', 'google_play', 'apple_store'],
    ),
    'verification.certification_dashboard': (
      ['windows', 'androidDark', 'linux'],
      ['milestone_locked', 'certified_ci', 'receipt_failed', 'frozen_escalation'],
    ),
    'system.trusted_update_preflight': (
      ['android', 'androidDark', 'fire'],
      ['manifest_verified', 'api26_27_signing', 'rotation_invalid', 'downgrade_blocked'],
    ),
    'record.crash_remux_recovery': (
      ['android', 'ios', 'windows'],
      ['interrupted_part', 'remux_progress', 'low_disk_paused'],
    ),
    'proxy.bootstrap_transport_health': (
      ['android', 'androidDark', 'windows'],
      ['bootstrap_direct', 'rhttp_h3', 'elf16k_wx_guard'],
    ),
    'translation.model_governance': (
      ['android', 'windows', 'androidDark'],
      ['sherpa_moonshine', 'license_rejected', 'single_ort_silence_gate'],
    ),
    'translation.multiview_lease': (
      ['fold', 'ipad', 'windows'],
      ['focus_audio_split', 'lease_transfer', 'captions_withdrawn'],
    ),
    'tv.surfaceview_lifecycle': (
      ['tv', 'fire'],
      ['underlay_focus', 'surface_recreated', 'stale_generation'],
    ),
    'client.desktop_host_lifecycle': (
      ['windows', 'mac', 'linux'],
      ['windows_jobobject', 'macos_occluded', 'wayland_vaapi_mpris'],
    ),
    'replay.anchor_locked_seek': (
      ['android', 'ipad', 'tv'],
      ['chapters', 'forward10_pts', 'boundary_clamped'],
    ),
    'room.read_anchor_moderation': (
      ['android', 'androidDark', 'windows'],
      ['history_locked', 'deletion_strike', 'timestamp_seek'],
    ),
    'iptv.epg_continuity': (
      ['android', 'tv', 'ipad'],
      ['midnight_boundary', 'rtp_channel', 'cached_offline_retry'],
    ),
  };

  const pack11 = {
    'translation.pinned_settings': (
      ['android', 'androidDark', 'windows'],
      ['wide_split', 'cat1_tinyasr', 'cloud_byok'],
    ),
    'translation.companion_host': (
      ['windows', 'mac', 'android'],
      ['lan_http_warn', 'tls_pinned_pair', 'pairing_error_401'],
    ),
    'mini.translated_window': (
      ['android', 'androidDark', 'windows'],
      ['compact_240', 'controls_avoid', 'system_pip'],
    ),
    'translation.lease_isolation': (
      ['android', 'ipad', 'windows'],
      ['pip_handoff', 'cross_room_guard', 'srt_pts_zero'],
    ),
    'system.v611_qa_matrix': (
      ['windows', 'android', 'mac'],
      ['soak_telemetry', 'fixes_16', 'qa_space_313b'],
    ),
  };

  test('base inventory remains locked to the original catalog', () {
    expect(base['boards'], hasLength(10139));
    expect(baseKeys, hasLength(10139));
    expect(base['entries'], hasLength(1120));
    // prepare.py recomputes this digest from the sorted keys before merging.
    expect(File('inventory.sha256').readAsStringSync().trim(),
        'e115479125b264c231399d7269ebcf7f4811c0f50942254f0768fcf556783b9b');
  });

  test('Settings and categories include translation and proxy entries', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final atlas = await Atlas64.load();
    for (final id in ['route.Settings', 'category.danmaku', 'category.general']) {
      final directory = atlas.entries[id]['directory'] as Map;
      expect(directory.keys, containsAll([
        'translation.settings', 'proxy.hub',
        'translation.pinned_settings', 'translation.companion_host',
      ]), reason: id);
    }
  });

  test('extension packs, identities and surface modes are disjoint from base', () {
    expect(ext['version'], 1);
    expect(packs.map((p) => p['id']), unorderedEquals([
      'proxy_vpn', 'translation_v2', 'craft_64_motion', 'multi_client_chrome', 'tv_issues_362',
      'portrait_discussion', 'platform_ecosystem', 'blindspots_64',
      'blueprint_compliance', 'blueprint_runtime', 'mainline_v611',
    ]));
    expect(ext['groups'].keys, unorderedEquals(packs.map((p) => p['group'])));
    expect(entries.keys, unorderedEquals([
      'proxy.hub', 'proxy.nodes', 'proxy.room_sheet', 'proxy.tv',
      'translation.zones4', 'translation.engines_v2', 'translation.hud_dual', 'translation.multiview_cc',
      'craft64.liquid_glass', 'craft64.motion_physics', 'craft64.dnd_zones', 'craft64.theme_matrix',
      'client.macos_window', 'client.desktop_tray', 'client.fold_ios_safe', 'client.room_quick_switch',
      'tv.issue362_align', 'tv.issue362_dpad_guard', 'tv.issue362_caption_focus', 'system.issue361_362_update',
      ...phase5.keys,
      ...phase7.keys,
      ...pack11.keys,
    ]));
    expect(entries.keys.where((base['entries'] as Map).containsKey), isEmpty);
    expect(boards, hasLength(511));
    expect(base['entries'].length + entries.length, 1171);
    final seen = {...baseKeys}, profiles = <String>{};
    for (final row in boards) {
      if (row case [String key, num w, num h, bool _, String _, String _, String _, String _]) {
        expect(w > 0 && h > 0 && w.isFinite && h.isFinite, isTrue, reason: key);
        expect(seen.add(key), isTrue, reason: key);
        final parts = key.split('--');
        expect(parts.length, inInclusiveRange(2, 3), reason: key);
        expect(parts, everyElement(isNotEmpty), reason: key);
        profiles.add(parts[1]);
        expect(entries, contains(parts.first), reason: key);
        expect(entries[parts.first]['modes'], contains(parts.length == 2 ? 'main' : parts.last), reason: key);
      } else {
        fail('Invalid surface row: $row');
      }
    }
    expect(seen, hasLength(10650));
    expect(profiles, unorderedEquals(['android', 'androidDark', 'narrow', 'ios', 'ipad', 'fold',
      'windows', 'mac', 'linux', 'tv', 'fire', 'large']));
  });

  test('each Phase 7 blueprint Pack 9+10+11 identity covers every profile x stage', () {
    final allExtKeys = boards.map((row) => row[0] as String).toSet();
    final bpAll = {...phase7, ...pack11};
    bpAll.forEach((id, cfg) {
      final (profs, alts) = cfg;
      final Map modes = entries[id]['modes'];
      expect(modes.keys, unorderedEquals(['main', ...alts]), reason: id);
      for (final prof in profs) {
        expect(allExtKeys, contains('$id--$prof'), reason: '$id--$prof');
        for (final stage in alts) {
          expect(allExtKeys, contains('$id--$prof--$stage'), reason: '$id--$prof--$stage');
        }
      }
    });
  });

  test('each Phase 5 identity covers its main and both alternate stages', () {
    phase5.forEach((id, stages) {
      final Map modes = entries[id]['modes'];
      expect(modes.keys, unorderedEquals(['main', ...stages]), reason: id);
      final keys = boards.map((row) => row[0] as String).where((k) => k.startsWith('$id--'));
      final mainCount = id == 'room.zone4_tabs' || id == 'room.vpn_live_slot' ? 6 : 5;
      expect(keys.where((k) => k.split('--').length == 2), hasLength(mainCount), reason: id);
      for (final stage in stages) {
        expect(keys.where((k) => k.endsWith('--$stage')), hasLength(2), reason: '$id $stage');
      }
    });
  });

  test('parity scan reflects catalog totals, source counts and platform evidence', () {
    final manifest = read('parity_manifest');
    final Map m = manifest['metrics'], counts = manifest['counts'];
    expect(m.keys, containsAll(['U', 'V', 'D', 'M', 'E', 'R', 'P', 'B']));
    expect(counts['base_boards'], baseKeys.length);
    expect(counts['base_identities'], base['entries'].length);
    expect(counts['extension_boards'], boards.length);
    expect(counts['extension_identities'], entries.length);
    expect(m['U']['boards'], baseKeys.length + boards.length);
    expect(m['U']['identities'], base['entries'].length + entries.length);
    expect(m['V']['base_boards'], baseKeys.length);
    expect(m['V']['rendered_frames'], counts['rendered_frames']);
    expect(m['E']['packs'], packs.length);
    expect(m['E']['boards'], boards.length);
    expect(m['E']['identities'], entries.length);
    expect(m['E']['pack_summary'], hasLength(11));
    final Map bp = manifest['blueprint_coverage'];
    expect(bp['identities'], hasLength(19));
    expect(bp['board_count'], 230);
    expect(bp['stage_count'], 78);
    expect(manifest['android_toolchain']['compileSdk'], '37.2');
    expect(manifest['android_toolchain']['media3'], '1.11.2');
    final Map ecosystem = manifest['ecosystem_35'], blindspots = manifest['blindspot_coverage'];
    expect(ecosystem['total_platforms'], 35);
    expect(ecosystem['buckets'], {'domestic': 18, 'overseas': 16, 'iptv': 1});
    expect(ecosystem['missing_icons'], isEmpty);
    expect(ecosystem['missing_site_entries'], isEmpty);
    expect(counts['platform_icons'], 35);
    expect(counts['catalog_sites'], 35);
    expect(m['P']['boards'], 36);
    expect(blindspots['areas'], hasLength(4));
    expect(blindspots['board_count'], 36);
    expect(m['B']['stages'], 12);
    final Map discussion = manifest['portrait_discussion_coverage'];
    expect(discussion['board_count'], 38);
    expect(discussion['vpn_tool_slot'], isTrue);
    expect(discussion['flags'], unorderedEquals(['scTicker', 'filterBar', 'giftMerge']));
    for (final value in [m['V']['rendered_frames'], m['V']['rendered_base'],
      m['D']['design64'], m['D']['layout64'], m['D']['shaders'],
      m['M']['production_files'], m['M']['room64']]) {
      expect(value, greaterThan(0));
    }
    final cleanRoot = manifest['clean_root'] == true;
    for (final value in [m['R']['presentation_files'], m['R']['client_files'],
      m['R']['astra_ui_imports']]) {
      expect(value, cleanRoot ? greaterThanOrEqualTo(0) : greaterThan(0));
    }
    final List platforms = manifest['platforms'];
    expect(platforms.map((p) => p['name']), unorderedEquals(['Android Phone',
      'Android Tablet/Fold', 'Android TV / Fire TV', 'iOS', 'iPadOS', 'Windows', 'macOS', 'Linux']));
    for (final p in platforms) {
      expect(p['status'], matches(cleanRoot ? r'\[未实测\]' : (p['name'] == 'Windows' ? '历史|待核验' : r'\[未实测\]')));
      expect(p['evidence'], isNotEmpty);
    }
  });

  test('open issues, mainline features and historical feedback link to extensions', () {
    final manifest = read('parity_manifest');
    final List issues = manifest['issues'], features = manifest['mainline_features'];
    final List clusters = manifest['historical_clusters'];
    expect(issues.map((i) => i['id']), unorderedEquals(['#361', '#362', '#363', '#364', '#365']));
    expect(features.map((f) => f['id']), unorderedEquals(['live_proxy', 'live_translate_v2', 'mainline_v611']));
    expect(clusters, hasLength(7));
    for (final item in [...issues, ...features, ...clusters]) {
      expect(item['boards'], allOf(isNotEmpty, everyElement(isIn(entries.keys))), reason: item['id']);
    }
    final Map census = manifest['github_census'];
    const totals = {'issues_total': 258, 'issues_open': 0, 'issues_closed': 258,
      'prs_total': 105, 'prs_merged': 103, 'prs_closed_unmerged': 2, 'feedback_csv_rows': 358};
    totals.forEach((key, value) => expect(census[key], value, reason: key));
    expect(census['master_release'], 'v6.1.1+6102');
    expect(census['master_commit'], '413f5467c');
    expect(census['feedback_csv_unverified'], greaterThan(0));
    expect(census['unverified_topics'], isNotEmpty);
    expect((census['domains'] as Map).keys, containsAll([
      'TV_Remote_Focus_Decode', 'MultiClient_Desktop_Apple', 'MultiView_PiP_Mini',
      'Danmaku_Chat_SC', 'Translation_Captions', 'Proxy_VPN_Net', 'Record_Replay_Schedule',
      'Playback_Audio_Codec', 'Browse_UI_Customize_Stats', 'Sync_Backup_Update_Sign',
      'IPTV_EPG_RTP', 'Sites_Auth_Links', 'Other',
    ]));
  });
}
