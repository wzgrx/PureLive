import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/studio64/ext_dispatch.dart';
import 'package:purelive_astra_ui/studio64.dart' show SurfaceSpec64;

SurfaceSpec64 _bpSpec(
  String id, {
  String profile = 'android',
  String stage = 'main',
  double width = 393,
  double height = 852,
  bool dark = false,
}) {
  final key = stage == 'main' ? '$id--$profile' : '$id--$profile--$stage';
  return SurfaceSpec64(
    [key, width, height, dark, 'extension', id, stage, ''],
    {'title': id, 'group': 'blueprint64', 'modes': const <String, dynamic>{}},
  );
}

Future<void> _mountBp(
  WidgetTester tester,
  SurfaceSpec64 spec, {
  double? scale,
  List<String>? toasts,
}) async {
  tester.view.physicalSize = Size(spec.width, spec.height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AstraTheme.build(
        brightness: spec.dark ? Brightness.dark : Brightness.light,
        television: spec.tv,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(spec.width, spec.height),
          textScaler: TextScaler.linear(scale ?? spec.scale),
        ),
        child: InteractionConfig64(
          data: InteractionConfigData64(
            motionProfile: MotionProfile64.ink,
            reducedMotion: true,
            television: spec.tv,
          ),
          child: Builder(
            builder: (ctx) {
              final built = buildStudioExtension64(
                ctx,
                spec,
                onBack: () {},
                onNavigate: (_) {},
                onToast: (m) => toasts?.add(m),
              );
              expect(
                built,
                isNotNull,
                reason: 'buildStudioExtension64 returned null for ${spec.key}',
              );
              return built!;
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const _pack9To11Stages = <String, List<String>>{
  'compliance.hymt_territory_notice': ['main', 'provider_notice', 'blocked_eu_uk_kr', 'opus_fallback'],
  'compliance.source_sbom': ['main', 'corresponding_source', 'mpv_ffmpeg_sbom', 'nonfree_blocked'],
  'compliance.distribution_flavors': ['main', 'sideload', 'google_play', 'apple_store'],
  'verification.certification_dashboard': ['main', 'milestone_locked', 'certified_ci', 'receipt_failed', 'frozen_escalation'],
  'system.trusted_update_preflight': ['main', 'manifest_verified', 'api26_27_signing', 'rotation_invalid', 'downgrade_blocked'],
  'record.crash_remux_recovery': ['main', 'interrupted_part', 'remux_progress', 'low_disk_paused'],
  'proxy.bootstrap_transport_health': ['main', 'bootstrap_direct', 'rhttp_h3', 'elf16k_wx_guard'],
  'translation.model_governance': ['main', 'sherpa_moonshine', 'license_rejected', 'single_ort_silence_gate'],
  'translation.multiview_lease': ['main', 'focus_audio_split', 'lease_transfer', 'captions_withdrawn'],
  'tv.surfaceview_lifecycle': ['main', 'underlay_focus', 'surface_recreated', 'stale_generation'],
  'client.desktop_host_lifecycle': ['main', 'windows_jobobject', 'macos_occluded', 'wayland_vaapi_mpris'],
  'replay.anchor_locked_seek': ['main', 'chapters', 'forward10_pts', 'boundary_clamped'],
  'room.read_anchor_moderation': ['main', 'history_locked', 'deletion_strike', 'timestamp_seek'],
  'iptv.epg_continuity': ['main', 'midnight_boundary', 'rtp_channel', 'cached_offline_retry'],
  'translation.pinned_settings': ['main', 'wide_split', 'cat1_tinyasr', 'cloud_byok'],
  'translation.companion_host': ['main', 'lan_http_warn', 'tls_pinned_pair', 'pairing_error_401'],
  'mini.translated_window': ['main', 'compact_240', 'controls_avoid', 'system_pip'],
  'translation.lease_isolation': ['main', 'pip_handoff', 'cross_room_guard', 'srt_pts_zero'],
  'system.v611_qa_matrix': ['main', 'soak_telemetry', 'fixes_16', 'qa_space_313b'],
};

void main() {
  test('studioSourceExt64 attributes all 19 Pack 9 + Pack 10 + Pack 11 identities', () {
    for (final id in _pack9To11Stages.keys) {
      expect(studioSourceExt64(id), isNotNull, reason: 'missing source for $id');
    }
  });

  testWidgets('All 19 Pack 9-11 identities x 78 stages render distinctly with 0 overflow', (
    tester,
  ) async {
    const viewports = [
      ('narrow', 320.0, 640.0, false, 1.35),
      ('android', 393.0, 852.0, false, 1.0),
      ('androidDark', 393.0, 852.0, true, 1.25),
      ('windows', 1280.0, 800.0, true, 1.0),
      ('fire', 1280.0, 720.0, true, 1.25),
    ];
    for (final entry in _pack9To11Stages.entries) {
      for (final stage in entry.value) {
        await _mountBp(
          tester,
          _bpSpec(entry.key, profile: 'android', stage: stage),
        );
        expect(tester.takeException(), isNull, reason: '${entry.key}--$stage');
        expect(
          find.byKey(ValueKey('bp-hero-${entry.key}-$stage')),
          findsOneWidget,
          reason: 'distinct hero for ${entry.key}--$stage',
        );
      }
      for (final vp in viewports) {
        await _mountBp(
          tester,
          _bpSpec(
            entry.key,
            profile: vp.$1,
            width: vp.$2,
            height: vp.$3,
            dark: vp.$4,
          ),
          scale: vp.$5,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '${entry.key} on ${vp.$1} (${vp.$2}x${vp.$3}@${vp.$5}x)',
        );
        expect(
          find.byKey(ValueKey('bp-hero-${entry.key}-main')),
          findsOneWidget,
          reason: 'hero missing for ${entry.key} on ${vp.$1}',
        );
      }
    }
  });
}
