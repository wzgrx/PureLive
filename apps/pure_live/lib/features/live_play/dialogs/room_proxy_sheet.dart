import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';

/// Opens the live-room VPN / proxy panel inside PureLive's unified
/// [RoomPanelScope] (beneath the video in portrait, right sidebar in
/// landscape/wide, identical to Danmaku settings), falling back to
/// [showRoomPanelSheet] only outside a live room.
Future<void> showLiveRoomProxySheet(BuildContext context, {required String site, required VoidCallback onReconnect}) {
  final panels = RoomPanelScope.maybeOf(context);
  if (panels != null) {
    if (panels.value == RoomPanelKind.proxy) {
      panels.close();
    } else {
      panels.open(RoomPanelKind.proxy);
    }
    return Future<void>.value();
  }
  return showRoomPanelSheet(
    context,
    builder: (sheetContext, close) => RoomProxyPanel(
      site: site,
      onReconnect: onReconnect,
      onClose: close,
      dragToClose: MediaQuery.sizeOf(sheetContext).width < sidePanelBreakpoint,
    ),
  );
}

/// Unified [RoomSidePanel] wrapper for [LiveRoomProxySheet] so portrait mode
/// slides cleanly beneath the 16:9 video and landscape slides in from the right.
class RoomProxyPanel extends StatelessWidget {
  /// Creates the unified room proxy panel.
  const new({
    required this.site,
    required this.onReconnect,
    required this.onClose,
    this.dragToClose = false,
    super.key,
  });

  /// Active streaming platform ID.
  final String site;

  /// Triggers an immediate stream reconnect after a proxy change.
  final VoidCallback onReconnect;

  /// Closes the panel.
  final VoidCallback onClose;

  /// A downward drag on the header closes the panel (portrait).
  final bool dragToClose;

  @override
  Widget build(BuildContext context) => RoomSidePanel(
    key: const ValueKey('live-play-proxy-panel'),
    title: '代理 / VPN',
    subtitle: site.toUpperCase(),
    onClose: onClose,
    dragToClose: dragToClose,
    actions: [
      PanelLink(
        text: '订阅管理',
        onPressed: () {
          onClose();
          unawaited(openSettingsDestination<void>(context, RoutePath.kProxySubscriptions));
        },
      ),
    ],
    child: LiveRoomProxySheet(
      site: site,
      onReconnect: onReconnect,
      onOpenSettings: () {
        onClose();
        unawaited(openSettingsDestination<void>(context, RoutePath.kProxySubscriptions));
      },
    ),
  );
}

/// Interactive live-room VPN switcher supporting standalone embedded `sing-box`
/// subscriptions, local v2ray/Clash takeover, real-time latency + download speed
/// telemetry, automatic best-node selection (`智能综合 / 最佳延迟 / 最佳速度`),
/// per-site rule toggle, and instant stream reconnect.
class LiveRoomProxySheet extends ConsumerStatefulWidget {
  /// Creates the live-room VPN sheet.
  const new({required this.site, required this.onReconnect, required this.onOpenSettings, super.key});

  /// Active streaming platform ID (e.g. `twitch`, `youtube`, `huya`).
  final String site;

  /// Triggers an immediate stream reconnect after a VPN change.
  final VoidCallback onReconnect;

  /// Opens the full Proxy Subscriptions settings page.
  final VoidCallback onOpenSettings;

  @override
  ConsumerState<LiveRoomProxySheet> createState() => _LiveRoomProxySheetState();
}

class _LiveRoomProxySheetState extends ConsumerState<LiveRoomProxySheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(proxySubscriptionHostProvider).probeLiveSiteLatency(widget.site, measureSpeed: true));
    });
  }

  String _formatKiBps(int? kibps) {
    if (kibps == null || kibps <= 0) return '';
    if (kibps >= 1024) return '${(kibps / 1024.0).toStringAsFixed(1)} MB/s';
    return '$kibps KB/s';
  }

  String _formatMbps(double? mbps) {
    if (mbps == null || mbps <= 0) return '';
    if (mbps >= 8.0) return '${(mbps / 8.0).toStringAsFixed(1)} MB/s';
    return '${(mbps * 128.0).round()} KB/s';
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(proxySubscriptionHostProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final site = widget.site;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final active = host.activeNodeFor(site);
        final isDirect = !host.siteUsesProxy(site);
        final nodes = host.sortedNodes();
        final ready = host.embeddedCoreActive || host.localRelayAlive;
        return ListView(
          key: const ValueKey('live-room-proxy-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            _statusHeader(theme, cs, host, active, ready, isDirect),
            if (host.outerVpnConflictActive) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey('room-vpn-outer-conflict-banner'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Icon(AppIcons.warning, size: 16, color: cs.onTertiaryContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '已检测到系统 VPN / TUN，建议切为直连避免双重代理',
                        style: theme.textTheme.bodySmall?.copyWith(color: cs.onTertiaryContainer),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('room-vpn-outer-switch-direct'),
                      onPressed: () => unawaited(_switchMode(host, ProxyRoutingMode.manual)),
                      child: const Text('切直连'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            LiveSlidingSegmentBar<ProxyRoutingMode>(
              selected: host.routingMode,
              options: const [
                LiveSegmentOption(value: ProxyRoutingMode.manual, label: '关闭/直连', key: ValueKey('room-vpn-manual')),
                LiveSegmentOption(value: ProxyRoutingMode.subscription, label: '内置订阅', key: ValueKey('room-vpn-auto')),
                LiveSegmentOption(
                  value: ProxyRoutingMode.localBridge,
                  label: '本机软件',
                  key: ValueKey('room-vpn-takeover'),
                ),
                LiveSegmentOption(value: ProxyRoutingMode.system, label: '系统代理', key: ValueKey('room-vpn-system')),
              ],
              onChanged: (mode) => unawaited(_switchMode(host, mode)),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '自动选最佳节点策略',
                          style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        host.autoSelectBest ? '进房自动选优已开' : '手动选节点',
                        style: theme.textTheme.labelSmall?.copyWith(color: cs.primary),
                      ),
                    ],
                  ),
                  LiveSlidingSegmentBar<NodeSelectionStrategy>(
                    key: const ValueKey('room-vpn-strategy-bar'),
                    selected: host.selectionStrategy,
                    options: const [
                      LiveSegmentOption(
                        value: NodeSelectionStrategy.balanced,
                        label: '智能综合',
                        key: ValueKey('room-vpn-strategy-balanced'),
                      ),
                      LiveSegmentOption(
                        value: NodeSelectionStrategy.lowestLatency,
                        label: '最佳延迟',
                        key: ValueKey('room-vpn-strategy-latency'),
                      ),
                      LiveSegmentOption(
                        value: NodeSelectionStrategy.highestSpeed,
                        label: '最佳速度',
                        key: ValueKey('room-vpn-strategy-speed'),
                      ),
                    ],
                    onChanged: (strategy) => unawaited(
                      host.setSelectionStrategy(strategy).then((_) async {
                        if (host.nodes.isNotEmpty && host.routingMode != ProxyRoutingMode.manual) {
                          await host.selectBestForSite(site, forceReprobe: true);
                          await host.probeLiveSiteLatency(site, measureSpeed: true);
                          widget.onReconnect();
                        }
                      }),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('room-vpn-probe-btn'),
                          onPressed: host.busy || nodes.isEmpty
                              ? null
                              : () => unawaited(
                                  host.selectBestForSite(site, forceReprobe: true).then((ranked) async {
                                    await host.probeLiveSiteLatency(site, measureSpeed: true);
                                    if (ranked.isNotEmpty) {
                                      widget.onReconnect();
                                      AppNavigator.toast('已切换最佳节点：${ranked.first.node.name}');
                                    }
                                  }),
                                ),
                          icon: const Icon(AppIcons.playbackInfo, size: 18),
                          label: const Text('一键选最佳节点'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        key: const ValueKey('room-vpn-detect-btn'),
                        onPressed: host.busy ? null : () => unawaited(host.discoverLocalClients()),
                        icon: const Icon(AppIcons.search, size: 18),
                        label: const Text('探测软件'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (host.discoveredClients.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final client in host.discoveredClients) _discoveredClientTile(cs, host, client),
            ],
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    key: const ValueKey('room-vpn-auto-best-switch'),
                    dense: true,
                    title: const Text('自动选优 & 卡顿自动切节点'),
                    subtitle: const Text('进房自动选最佳节点，卡顿转圈时自动切至更快节点'),
                    value: host.autoSelectBest,
                    onChanged: (enabled) => unawaited(host.setAutoSelectBest(enabled)),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.45)),
                  SwitchListTile(
                    key: const ValueKey('room-vpn-site-direct'),
                    dense: true,
                    title: Text('本平台（${site.toUpperCase()}）走代理'),
                    subtitle: Text(isDirect ? '当前直连，不经过代理节点' : '开启时自动走内置 VPN 或本机接管'),
                    value: !isDirect,
                    onChanged: (useProxy) => unawaited(_toggleSiteProxy(host, useProxy: useProxy)),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.45)),
                  SwitchListTile(
                    key: const ValueKey('room-vpn-show-badge-switch'),
                    dense: true,
                    title: const Text('画质旁显示 VPN 延迟小图标'),
                    subtitle: const Text('在播放器画质切换旁实时展示平台延迟 (ms)'),
                    value: host.showRoomVpnBadge,
                    onChanged: (enabled) => unawaited(host.setShowRoomVpnBadge(enabled)),
                  ),
                ],
              ),
            ),
            if (nodes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '快速切换节点（共 ${nodes.length} 个 · 延迟 + 速度）',
                style: theme.textTheme.labelMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              for (final node in nodes.take(16)) _nodeTile(context, cs, host, node, active?.id == node.id),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('room-vpn-reconnect-btn'),
                    onPressed: () {
                      widget.onReconnect();
                      AppNavigator.toast('正在按当前代理重新拉流…');
                    },
                    icon: const Icon(AppIcons.refresh, size: 18),
                    label: const Text('立即重连直播'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('room-vpn-open-settings'),
                    onPressed: widget.onOpenSettings,
                    icon: const Icon(AppIcons.settings, size: 18),
                    label: const Text('导入订阅与设置'),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _statusHeader(
    ThemeData theme,
    ColorScheme cs,
    ProxySubscriptionHost host,
    ProxyNode? active,
    bool ready,
    bool isDirect,
  ) {
    final site = widget.site;
    final liveMs = host.liveLatencyMsFor(site);
    final speedText = _formatKiBps(host.liveSpeedKbpsFor(site));
    final probing = host.isLiveProbing(site);
    final failed = host.liveProbeFailed(site);
    final modeTag = isDirect || host.routingMode == ProxyRoutingMode.manual
        ? '直连'
        : host.routingMode == ProxyRoutingMode.system
        ? (host.activeRelayLabel ?? '跟随系统代理')
        : (host.embeddedCoreActive ? '内置 VPN 独立运行' : '本机软件 :${host.localRelayPort}');
    final title = active != null
        ? active.name
        : isDirect || host.routingMode == ProxyRoutingMode.manual
        ? '当前直连 · ${site.toUpperCase()}'
        : host.embeddedCoreActive
        ? '内置 VPN 已就绪'
        : ready
        ? (host.activeRelayLabel ?? '本机代理已就绪')
        : '未连接代理（点下方导入订阅或探测软件）';
    final latencyText = probing
        ? '测速中…'
        : liveMs != null
        ? '$liveMs ms'
        : failed
        ? '超时'
        : (ready ? '在线' : '离线');
    final badgeColor = failed
        ? cs.error
        : liveMs != null
        ? (liveMs <= 160 ? cs.primary : (liveMs <= 360 ? cs.tertiary : cs.error))
        : (ready ? cs.primary : cs.onSurfaceVariant);
    final detail = speedText.isNotEmpty
        ? '实测下行 $speedText · $modeTag'
        : isDirect
        ? '当前国内/直连路由，不经过代理节点'
        : (host.statusMessage ?? '$modeTag · 点击右侧刷新可实测延迟与下行速度');

    return Container(
      key: const ValueKey('room-vpn-telemetry-card'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: (ready ? cs.primaryContainer : cs.surfaceContainerHighest).withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(AppIcons.settingsAppProxy, size: 22, color: badgeColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              latencyText,
              style: theme.textTheme.labelSmall?.copyWith(
                color: badgeColor,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('room-vpn-live-ping-btn'),
            tooltip: '重新测量延迟与速度',
            visualDensity: VisualDensity.compact,
            onPressed: probing ? null : () => unawaited(host.probeLiveSiteLatency(site, measureSpeed: true)),
            icon: probing
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(AppIcons.refresh, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _discoveredClientTile(ColorScheme cs, ProxySubscriptionHost host, LocalClientCandidate client) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${client.name} · :${client.httpPort} (${client.latencyMs} ms)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton(
            onPressed: host.busy
                ? null
                : () => unawaited(
                    host.connectLocalClient(client).then((_) async {
                      await host.probeLiveSiteLatency(widget.site, measureSpeed: true);
                      widget.onReconnect();
                      AppNavigator.toast('已接管 :${client.httpPort} 并重新拉流');
                    }),
                  ),
            child: const Text('一键接管'),
          ),
        ],
      ),
    ),
  );

  Widget _nodeTile(BuildContext context, ColorScheme cs, ProxySubscriptionHost host, ProxyNode node, bool selected) {
    final probe = host.probeResultFor(node.id, site: widget.site);
    final ms = probe?.ttfbMs;
    final speed = _formatMbps(probe?.throughputMbps);
    final metricText = ms == null
        ? (probe != null && !probe.isHealthy ? '不可用' : '')
        : (speed.isEmpty ? '$ms ms' : '$ms ms · $speed');
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      selected: selected,
      selectedTileColor: cs.primaryContainer.withValues(alpha: 0.25),
      title: Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${node.protocolBadge} · ${node.regionCode} · ${node.server}:${node.port}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (metricText.isNotEmpty)
            Text(
              metricText,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: ms != null && ms < 160 ? cs.primary : cs.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          if (selected) ...[const SizedBox(width: 6), Icon(AppIcons.selected, size: 18, color: cs.primary)],
        ],
      ),
      onTap: () => unawaited(
        host
            .setSiteRule(SiteProxyRule(site: widget.site, mode: SiteRouteMode.pinnedNode, pinnedNodeId: node.id))
            .then((_) => host.selectBestForSite(widget.site))
            .then((_) => host.probeLiveSiteLatency(widget.site, measureSpeed: true))
            .then((_) {
              widget.onReconnect();
              AppNavigator.toast('已切换至 ${node.name} 并重新拉流');
            }),
      ),
    );
  }

  Future<void> _switchMode(ProxySubscriptionHost host, ProxyRoutingMode mode) async {
    await host.setRoutingMode(mode);
    unawaited(host.probeLiveSiteLatency(widget.site, measureSpeed: true));
    widget.onReconnect();
  }

  Future<void> _toggleSiteProxy(ProxySubscriptionHost host, {required bool useProxy}) async {
    await host.setSiteRule(
      SiteProxyRule(site: widget.site, mode: useProxy ? SiteRouteMode.proxyAuto : SiteRouteMode.direct),
    );
    if (useProxy && host.routingMode == ProxyRoutingMode.manual) {
      await host.setRoutingMode(host.nodes.isNotEmpty ? ProxyRoutingMode.subscription : ProxyRoutingMode.localBridge);
    }
    unawaited(host.probeLiveSiteLatency(widget.site, measureSpeed: true));
    widget.onReconnect();
  }
}
