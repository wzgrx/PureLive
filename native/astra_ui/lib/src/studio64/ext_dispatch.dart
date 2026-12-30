import 'package:material_ui/material_ui.dart';

import 'ext_blindspots_64.dart';
import 'ext_blueprint64_compliance.dart';
import 'ext_blueprint64_runtime.dart';
import 'ext_craft_motion.dart';
import 'ext_mainline_v611.dart';
import 'ext_multiclient_chrome.dart';
import 'ext_platform_ecosystem.dart';
import 'ext_portrait_discussion.dart';
import 'ext_proxy_vpn.dart';
import 'ext_translation_v2.dart';
import 'ext_tv_issues.dart';
import 'framework.dart';

/// Maps all 51 PureLive 6.4+ extension UI identities (11 Feature Packs) to their
/// owning source module for Studio 6.4 Source/Code Map attribution.
String? studioSourceExt64(String id) => switch (id) {
  'proxy.hub' ||
  'proxy.nodes' ||
  'proxy.room_sheet' ||
  'proxy.tv' => 'studio64/ext_proxy_vpn.dart',
  'translation.zones4' ||
  'translation.engines_v2' ||
  'translation.hud_dual' ||
  'translation.multiview_cc' => 'studio64/ext_translation_v2.dart',
  'craft64.liquid_glass' ||
  'craft64.motion_physics' ||
  'craft64.dnd_zones' ||
  'craft64.theme_matrix' => 'studio64/ext_craft_motion.dart',
  'client.macos_window' ||
  'client.desktop_tray' ||
  'client.fold_ios_safe' ||
  'client.room_quick_switch' => 'studio64/ext_multiclient_chrome.dart',
  'tv.issue362_align' ||
  'tv.issue362_dpad_guard' ||
  'tv.issue362_caption_focus' ||
  'system.issue361_362_update' => 'studio64/ext_tv_issues.dart',
  'room.zone4_tabs' ||
  'room.sc_ticker_rail' ||
  'room.discussion_filters' ||
  'room.vpn_live_slot' => 'studio64/ext_portrait_discussion.dart',
  'platforms.badges_ranks' ||
  'platforms.gifts_combos' ||
  'platforms.rich_formats' ||
  'platforms.all35_matrix' => 'studio64/ext_platform_ecosystem.dart',
  'system.resilience_matrix' ||
  'system.perf_frame_budget' ||
  'system.a11y_privacy_i18n' ||
  'system.hardware_schedule' => 'studio64/ext_blindspots_64.dart',
  'compliance.hymt_territory_notice' ||
  'compliance.source_sbom' ||
  'compliance.distribution_flavors' ||
  'verification.certification_dashboard' ||
  'system.trusted_update_preflight' ||
  'record.crash_remux_recovery' ||
  'proxy.bootstrap_transport_health' =>
    'studio64/ext_blueprint64_compliance.dart',
  'translation.model_governance' ||
  'translation.multiview_lease' ||
  'tv.surfaceview_lifecycle' ||
  'client.desktop_host_lifecycle' ||
  'replay.anchor_locked_seek' ||
  'room.read_anchor_moderation' ||
  'iptv.epg_continuity' => 'studio64/ext_blueprint64_runtime.dart',
  'translation.pinned_settings' ||
  'translation.companion_host' ||
  'mini.translated_window' ||
  'translation.lease_isolation' ||
  'system.v611_qa_matrix' => 'studio64/ext_mainline_v611.dart',
  _ => null,
};

/// Dispatches any PureLive 6.4+ Feature Pack identity to its dedicated
/// interactive flagship widget, returning `null` for canonical 10,139 boards.
Widget? buildStudioExtension64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return buildExtProxyVpn64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtTranslationV264(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtCraftMotion64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtMultiClientChrome64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtTvIssues64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtPortraitDiscussion64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtPlatformEcosystem64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtBlindspots64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtBlueprint64Compliance64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtBlueprint64Runtime64(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      ) ??
      buildExtMainlineV61164(
        context,
        spec,
        onBack: onBack,
        onNavigate: onNavigate,
        onToast: onToast,
      );
}
