import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_record/live_record.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/buttons/follow_button.dart';
import 'package:pure_live/features/live_play/buttons/record_button.dart';
import 'package:pure_live/features/live_play/buttons/room_menu_button.dart';
import 'package:pure_live/features/live_play/dialogs/room_proxy_sheet.dart';
import 'package:pure_live/features/live_play/layout/room_info_bar.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/record/record_state.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// The least width kept for the avatar and the names: the buttons turn into
/// their round forms before the names go below it.
const double roomHeaderTitleMinWidth = 100;

/// The live room's app bar row (3.x `LivePlayHeader`): avatar, streamer and
/// "平台 · 分区" (a tap opens the room details, E1), then follow, record and
/// the menu (docs/A-界面设计/A07-直播间界面/A07.1-竖屏普通布局, changes 1, 12, 13 and choice B).
class RoomHeader extends ConsumerStatefulWidget {
  /// Creates the row.
  const new({
    required this.controller,
    required this.onDetails,
    this.compactPortrait = false,
    this.showAudience = true,
    this.showClock = false,
    this.orientation,
    this.extraAction,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// Opens or closes the room details.
  final VoidCallback onDetails;

  /// Mobile portrait keeps the record action in the room menu.
  final bool compactPortrait;

  /// Shows compact audience heat & details chevron inline in the AppBar
  /// (retiring the redundant 48 px below-video strip, RM-005 / RM-010).
  final bool showAudience;

  /// Shows on-air duration beside audience in wide desktop headers (Sheet 07).
  final bool showClock;

  /// Original per-room choices moved into the compact menu.
  final RoomOrientationChoice? orientation;

  /// Optional extra leading action (e.g. wide-layout replay catalog button).
  final Widget? extraAction;

  @override
  ConsumerState<RoomHeader> createState() => _RoomHeaderState();
}

class _RoomHeaderState extends ConsumerState<RoomHeader> {
  StreamSubscription<List<RecordTask>>? _tasks;

  @override
  void initState() {
    super.initState();
    // The record button's width depends on its task ("自动录" is wider).
    _tasks = ref.read(recordingProvider)?.recorder?.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_tasks?.cancel());
    super.dispose();
  }

  double _pillWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: Theme.of(context).textTheme.labelLarge?.emphasis),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    // Padding 14 + mark 18 + gap 8 + text + padding 14, and 4 on each side.
    return width + 62;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final iptv = controller.site.id == SiteIds.iptv;
    final recording = ref.watch(recordingProvider);
    final task = iptv || recording == null || !recording.available ? null : recording.taskFor(controller.room);
    final recordable = !iptv && (recording?.available ?? false);
    return ListenableSelector<(bool, bool)>(
      listenable: controller,
      selector: () => (controller.isArchive, controller.archiveSelection?.room != null),
      builder: (context, _, _) => LayoutBuilder(
        builder: (context, constraints) {
          final follow = _pillWidth(context, i18n('followed'));
          final record = widget.compactPortrait || !recordable
              ? 0.0
              : autoRecordOn(task) && !task!.status.isActive
              ? _pillWidth(context, i18n('live_play_auto_record'))
              : kMinInteractiveDimension;
          final proxyHost = ref.read(proxySubscriptionHostProvider);
          final trHost = ref.read(translationHostProvider);
          final hasVpnPill =
              !iptv &&
              proxyHost.showRoomVpnBadge &&
              (SiteRoutingDefaults.requiresProxyByDefault(controller.site.id) ||
                  proxyHost.routingMode != ProxyRoutingMode.manual);
          final hasTrPill = !iptv && trHost.preferences.enabled && trHost.preferences.showLatencyHud;
          final hudBudget = (hasVpnPill ? 68.0 : 0.0) + (hasTrPill ? 76.0 : 0.0);
          final compact =
              (widget.compactPortrait && (hasVpnPill || hasTrPill)) ||
              constraints.maxWidth - follow - record - hudBudget - kMinInteractiveDimension - 4 <
                  roomHeaderTitleMinWidth;
          return Row(
            children: [
              Expanded(
                child: RoomTitle(
                  controller: controller,
                  onTap: widget.onDetails,
                  showLiveTitle: !iptv,
                  showAudience: widget.showAudience && !iptv && !controller.isArchive,
                  showClock: widget.showClock && !iptv && !controller.isArchive,
                ),
              ),
              ?widget.extraAction,
              // Rebuilt when the room changes identity, not for every chat
              // message; a tap reads the room as it is then.
              if (!controller.isArchive || controller.archiveSelection?.room != null)
                ListenableSelector<String>(
                  listenable: controller,
                  selector: () => controller.room.identityKey,
                  builder: (context, _, _) => FollowButton(
                    room: controller.archiveSelection?.room ?? controller.room,
                    latest: () => controller.archiveSelection?.room ?? controller.room,
                    compact: compact,
                  ),
                ),
              if (!iptv && !widget.compactPortrait)
                ListenableSelector<String>(
                  listenable: controller,
                  selector: () => controller.room.identityKey,
                  builder: (context, _, _) => RecordButton(
                    room: controller.room,
                    latest: () => controller.room,
                    compact: compact,
                    enabled: !controller.isArchive,
                  ),
                ),
              if (!iptv) _RoomHeaderTranslateButton(controller: controller),
              if (!iptv) _RoomHeaderProxyButton(controller: controller),
              RoomMenuButton(
                controller: controller,
                recordInMenu: widget.compactPortrait,
                orientation: widget.compactPortrait ? widget.orientation : null,
              ),
              const SizedBox(width: 4),
            ],
          );
        },
      ),
    );
  }
}

/// The avatar, the streamer's name (15, semi-bold) and "平台 · 分区" (12, the
/// secondary colour) of the room bar (U.2a change 1; 3.x showed both lines
/// at the same small size). Grey placeholders stand in while the room loads
/// without a name (E2).
class RoomTitle extends StatelessWidget {
  /// Creates the title.
  const new({
    required this.controller,
    this.onTap,
    this.showLiveTitle = true,
    this.showAudience = false,
    this.showClock = false,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// Opens the room details.
  final VoidCallback? onTap;

  /// Canonical room-topic title on line 1 across Portrait & Wide (RM-007).
  final bool showLiveTitle;

  /// Shows compact audience heat & details cue inline in subtitle (RM-010).
  final bool showAudience;

  /// Shows compact on-air duration beside audience in wide headers (RM-005).
  final bool showClock;

  @override
  Widget build(BuildContext context) =>
      ListenableSelector<(String, String, String, String, bool, String, RoomStage, String?, String?, bool)>(
        listenable: controller,
        selector: () {
          final room = controller.room;
          return (
            room.nick.trim(),
            room.avatar,
            room.platform,
            roomAreaShown(room.platform, room.area),
            controller.stage == RoomStage.loading,
            room.title.trim(),
            controller.stage,
            offlineMark(controller.stage, room),
            room.isRestricted && room.isLiveNow ? restrictionLabel(room.effectiveRestriction) : null,
            room.isRecord,
          );
        },
        builder: (context, value, _) {
          final (nick, avatar, platform, area, loading, title, stage, offline, restriction, replay) = value;
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final platformLabel = platformName(platform);
          final primary = showLiveTitle && title.isNotEmpty ? title : (nick.isEmpty ? platformLabel : nick);
          final secondary = [
            if (showLiveTitle && title.isNotEmpty && nick.isNotEmpty && nick != title) nick,
            platformLabel,
            if (area.isNotEmpty) platformAreaName(platform, area),
          ].join(' · ');
          final placeholder = nick.isEmpty && loading;
          final showStats = showAudience && stage != RoomStage.offline && stage != RoomStage.failed;
          // One stop for a screen reader (A05.1): the names and what a tap
          // opens; the avatar inside (32, the keyboard's stop) does the same.
          return Semantics(
            container: true,
            tooltip: onTap == null ? null : i18n('live_play_room_details'),
            child: InkWell(
              key: const ValueKey('live-play-title'),
              onTap: onTap,
              // The avatar is the keyboard's stop for the details (B09 c9); the
              // names around it are more room for a finger.
              canRequestFocus: false,
              borderRadius: AppRadii.md,
              // At least 48 to tap (A05.1): the two lines and the padding make 47.
              child: Container(
                key: const ValueKey('live-play-info'),
                constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    // B09 c9 (U.1c c9): the tappable avatar darkens under the
                    // pointer and when pressed, and draws the keyboard frame.
                    ExcludeSemantics(
                      child: CommonAvatar(
                        key: const ValueKey('live-play-avatar'),
                        avatarUrl: avatar,
                        radius: 16,
                        fallbackName: nick.isEmpty ? platformLabel : nick,
                        onTap: onTap,
                        tooltip: onTap == null ? null : i18n('live_play_room_details'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: placeholder
                          ? const Column(
                              key: ValueKey('live-play-title-placeholder'),
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SkeletonBar(width: 72, height: 14),
                                SizedBox(height: 6),
                                SkeletonBar(width: 112, height: 10),
                              ],
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (replay) ...[
                                      _HeaderTag(text: i18n('replay'), color: scheme.tertiary),
                                      const SizedBox(width: 6),
                                    ],
                                    if (offline != null) ...[
                                      _HeaderTag(
                                        key: const ValueKey('live-play-offline-tag'),
                                        text: offline,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    if (restriction != null) ...[
                                      _HeaderTag(
                                        key: const ValueKey('live-play-restriction-tag'),
                                        text: restriction,
                                        color: scheme.tertiary,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Expanded(
                                      child: Text(
                                        primary,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleMedium?.emphasis,
                                      ),
                                    ),
                                  ],
                                ),
                                LayoutBuilder(
                                  builder: (context, box) {
                                    final scale = MediaQuery.textScalerOf(context).scale(1);
                                    final inlineStats =
                                        showStats && scale <= 1.35 && box.maxWidth >= (showClock ? 240 : 140);
                                    return Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            secondary,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall?.regular.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                        if (inlineStats)
                                          Flexible(
                                            child: ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxWidth: math.min(showClock ? 216 : 120, box.maxWidth * 0.48),
                                              ),
                                              child: AudienceStrip(
                                                controller: controller,
                                                showClock: showClock,
                                                leadingSeparator: ' · ',
                                              ),
                                            ),
                                          ),
                                        if (onTap != null)
                                          Padding(
                                            padding: const EdgeInsetsDirectional.only(start: 2),
                                            child: Icon(AppIcons.dropDown, size: 14, color: scheme.onSurfaceVariant),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

/// Compact status badge inside [RoomTitle] (offline / replay / restriction).
class _HeaderTag extends StatelessWidget {
  const new({required this.text, required this.color, super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: AppRadii.xs),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: Text(text, maxLines: 1, style: Theme.of(context).textTheme.labelSmall?.emphasis.copyWith(color: color)),
    ),
  );
}

/// A still grey bar standing in for text that is loading (no shimmer,
/// UI_PLAN §7.4 rule 8).
class SkeletonBar extends StatelessWidget {
  /// Creates the bar.
  const new({required this.width, required this.height, super.key});

  /// The width.
  final double width;

  /// The height.
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    ),
  );
}

class _RoomHeaderTranslateButton extends ConsumerWidget {
  const new({required this.controller});

  final LiveRoomController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        if (!host.preferences.enabled || !host.preferences.showLatencyHud) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final ms = host.lastTranslateLatencyMs;
        final badge = host.activeLatencyBadgeText;
        final color = ms == null ? cs.primary : (ms <= 120 ? cs.primary : (ms <= 450 ? cs.tertiary : cs.error));
        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Tooltip(
            message: '实时翻译延迟 ($badge) · 点击调节零延迟档位与双语顺序',
            child: Material(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                key: const ValueKey('room-header-translate-btn'),
                borderRadius: BorderRadius.circular(999),
                onTap: () => unawaited(showTranslationControlSheet(context)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '译 $badge',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RoomHeaderProxyButton extends ConsumerStatefulWidget {
  const new({required this.controller});

  final LiveRoomController controller;

  @override
  ConsumerState<_RoomHeaderProxyButton> createState() => _RoomHeaderProxyButtonState();
}

class _RoomHeaderProxyButtonState extends ConsumerState<_RoomHeaderProxyButton> {
  Timer? _probeTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleProbe());
  }

  @override
  void didUpdateWidget(_RoomHeaderProxyButton old) {
    super.didUpdateWidget(old);
    if (old.controller.site.id != widget.controller.site.id) _scheduleProbe();
  }

  void _scheduleProbe() {
    _probeTimer?.cancel();
    if (!mounted) return;
    final host = ref.read(proxySubscriptionHostProvider);
    final site = widget.controller.site.id;
    final relevant = SiteRoutingDefaults.requiresProxyByDefault(site) || host.routingMode != ProxyRoutingMode.manual;
    if (!relevant || !host.showRoomVpnBadge) return;
    unawaited(host.probeLiveSiteLatency(site));
    _probeTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      final h = ref.read(proxySubscriptionHostProvider);
      if (h.showRoomVpnBadge) unawaited(h.probeLiveSiteLatency(widget.controller.site.id));
    });
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(proxySubscriptionHostProvider);
    final site = widget.controller.site.id;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final show =
            host.showRoomVpnBadge &&
            (SiteRoutingDefaults.requiresProxyByDefault(site) || host.routingMode != ProxyRoutingMode.manual);
        if (!show) return const SizedBox.shrink();
        final active = host.localRelayAlive || host.activeNodeFor(site) != null;
        final ms = host.liveLatencyMsFor(site);
        final failed = host.liveProbeFailed(site);
        final cs = Theme.of(context).colorScheme;
        final color = failed
            ? cs.error
            : ms != null
            ? (ms <= 160 ? cs.primary : (ms <= 360 ? cs.tertiary : cs.error))
            : (active ? cs.primary : cs.onSurfaceVariant);
        final label = ms != null ? '${ms}ms' : (failed ? '超时' : 'VPN');
        return Padding(
          padding: const EdgeInsets.only(right: 2),
          child: Tooltip(
            message: ms != null ? '代理 / VPN 延迟 $ms ms · 点击调节与换节点' : '代理 / VPN 调节与测速',
            child: Material(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                key: const ValueKey('room-header-vpn-btn'),
                borderRadius: BorderRadius.circular(999),
                onTap: () => unawaited(
                  showLiveRoomProxySheet(context, site: site, onReconnect: () => unawaited(widget.controller.retry())),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
