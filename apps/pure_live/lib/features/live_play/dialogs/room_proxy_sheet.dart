import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';

/// Opens the half-screen non-dimming live-room VPN / proxy adjustment sheet.
Future<void> showLiveRoomProxySheet(BuildContext context, {required String site, required VoidCallback onReconnect}) =>
    showLiveFluidSheet<void>(
      context,
      title: '代理 / VPN · ${site.toUpperCase()}',
      scrollableBody: false,
      forcedDark: Theme.of(context).brightness == Brightness.dark,
      body: (sheetContext) => LiveRoomProxySheet(
        site: site,
        onReconnect: onReconnect,
        onOpenSettings: () {
          Navigator.of(sheetContext).maybePop();
          unawaited(openSettingsDestination<void>(context, RoutePath.kProxySubscriptions));
        },
      ),
    );

/// Interactive live-room VPN switcher allowing live latency & speed measurement,
/// mode switching, local v2ray/Clash takeover, per-site rule toggle, node
/// speed-testing, HUD visibility control, and instant stream reconnect.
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

  List<ProxyNode> _sortedNodes(ProxySubscriptionHost host) => List<ProxyNode>.of(host.nodes)
    ..sort((a, b) {
      final pa = host.probeResultFor(a.id, site: widget.site)?.ttfbMs ?? 99999;
      final pb = host.probeResultFor(b.id, site: widget.site)?.ttfbMs ?? 99999;
      return pa.compareTo(pb);
    });

  String _formatSpeed(int? kbps) {
    if (kbps == null || kbps <= 0) return '';
    if (kbps >= 1024) return '${(kbps / 1024.0).toStringAsFixed(1)} MB/s';
    return '$kbps KB/s';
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
        final rule = host.siteRules[site];
        final isDirect =
            rule?.mode == SiteRouteMode.direct || (rule == null && !SiteRoutingDefaults.requiresProxyByDefault(site));
        final nodes = _sortedNodes(host);
        final bridgeOk = host.localRelayAlive;
        return ListView(
          key: const ValueKey('live-room-proxy-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            _statusHeader(theme, cs, host, active, bridgeOk, isDirect),
            const SizedBox(height: 12),
            LiveSlidingSegmentBar<ProxyRoutingMode>(
              selected: host.routingMode,
              options: const [
                LiveSegmentOption(value: ProxyRoutingMode.manual, label: '手动/直连', key: ValueKey('room-vpn-manual')),
                LiveSegmentOption(value: ProxyRoutingMode.subscription, label: '订阅选优', key: ValueKey('room-vpn-auto')),
                LiveSegmentOption(
                  value: ProxyRoutingMode.localBridge,
                  label: '本机接管',
                  key: ValueKey('room-vpn-takeover'),
                ),
              ],
              onChanged: (mode) => unawaited(_switchMode(host, mode)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('room-vpn-detect-btn'),
                    onPressed: host.busy ? null : () => unawaited(host.discoverLocalClients()),
                    icon: const Icon(AppIcons.search, size: 18),
                    label: const Text('探测 v2ray / Clash'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('room-vpn-probe-btn'),
                    onPressed: host.busy || nodes.isEmpty
                        ? null
                        : () => unawaited(host.selectBestForSite(site, forceReprobe: true)),
                    icon: const Icon(AppIcons.playbackInfo, size: 18),
                    label: const Text('测速选最快'),
                  ),
                ),
              ],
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
                    key: const ValueKey('room-vpn-site-direct'),
                    dense: true,
                    title: Text('本平台（${site.toUpperCase()}）走代理'),
                    subtitle: Text(isDirect ? '当前直连，不经过代理节点' : '开启时自动使用最优节点或本机接管'),
                    value: !isDirect,
                    onChanged: (useProxy) => unawaited(_toggleSiteProxy(host, useProxy: useProxy)),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.45)),
                  SwitchListTile(
                    key: const ValueKey('room-vpn-show-badge-switch'),
                    dense: true,
                    title: const Text('直播间顶栏显示 VPN 延迟'),
                    subtitle: const Text('实时展示当前平台连通延迟 (ms)，点击可随时切换'),
                    value: host.showRoomVpnBadge,
                    onChanged: (enabled) => unawaited(host.setShowRoomVpnBadge(enabled)),
                  ),
                ],
              ),
            ),
            if (nodes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '快速切换节点（共 ${nodes.length} 个 · 点击立即重连）',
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
                    label: const Text('订阅与完整设置'),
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
    bool bridgeOk,
    bool isDirect,
  ) {
    final site = widget.site;
    final liveMs = host.liveLatencyMsFor(site);
    final speedText = _formatSpeed(host.liveSpeedKbpsFor(site));
    final probing = host.isLiveProbing(site);
    final failed = host.liveProbeFailed(site);
    final portLabel = host.localRelayPort;
    final title = active != null
        ? active.name
        : isDirect || host.routingMode == ProxyRoutingMode.manual
        ? '当前直连 · ${site.toUpperCase()}'
        : bridgeOk
        ? (host.activeRelayLabel ?? '本机代理已就绪 · :$portLabel')
        : '未连接本机代理 · :$portLabel';
    final latencyText = probing
        ? '测速中…'
        : liveMs != null
        ? '$liveMs ms'
        : failed
        ? '超时'
        : (bridgeOk ? '在线' : '离线');
    final badgeColor = failed
        ? cs.error
        : liveMs != null
        ? (liveMs <= 160 ? cs.primary : (liveMs <= 360 ? cs.tertiary : cs.error))
        : (bridgeOk ? cs.primary : cs.onSurfaceVariant);
    final detail = speedText.isNotEmpty
        ? '实测下行速度 $speedText · ${bridgeOk ? '端口 :$portLabel' : '直连模式'}'
        : (host.statusMessage ?? (bridgeOk ? '当前海外直播通过本机端口 :$portLabel 转发' : '可点下方一键探测接管本机 v2ray / Clash'));

    return Container(
      key: const ValueKey('room-vpn-telemetry-card'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: (bridgeOk ? cs.primaryContainer : cs.surfaceContainerHighest).withValues(alpha: 0.45),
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
          if (ms != null)
            Text(
              '$ms ms',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: ms < 150 ? cs.primary : cs.onSurfaceVariant,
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
      await host.setRoutingMode(ProxyRoutingMode.localBridge);
    }
    unawaited(host.probeLiveSiteLatency(widget.site, measureSpeed: true));
    widget.onReconnect();
  }
}
