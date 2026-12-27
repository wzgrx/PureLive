import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/proxy/proxy_node_sheet.dart';
import 'package:pure_live/features/proxy/proxy_subscription_dialogs.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/danmaku/setting_rows.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';

part 'proxy_subscription_cards.dart';

/// Settings sub-page for VPN/proxy subscription import, local `v2rayNG` / `Clash`
/// bridge auto-discovery, live-stream-aware node latency probing, and 34-platform
/// split-routing management.
class ProxySubscriptionPage extends ConsumerStatefulWidget {
  /// Creates the proxy subscription management page.
  const new({this.route, this.onBack, super.key});

  /// Route arguments when opened via router.
  final RouteArgs? route;

  /// Optional back callback when embedded inside a narrow Settings pane.
  final VoidCallback? onBack;

  @override
  ConsumerState<ProxySubscriptionPage> createState() => _ProxySubscriptionPageState();
}

class _ProxySubscriptionPageState extends ConsumerState<ProxySubscriptionPage> {
  String _selectedRegion = 'ALL';

  bool _showAllSites = false;

  static const _popularSites = ['youtube', 'twitch', 'kick', 'chzzk', 'tiktok', 'soop'];

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(proxySubscriptionHostProvider);
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final nodes = host.sortedNodes();
        final counts = <String, int>{'ALL': nodes.length};
        var healthy = 0;
        for (final node in nodes) {
          final code = node.regionCode.toUpperCase();
          counts[code] = (counts[code] ?? 0) + 1;
          if (host.probeResultFor(node.id)?.isHealthy ?? false) healthy++;
        }
        final region = counts.containsKey(_selectedRegion) ? _selectedRegion : 'ALL';
        final visible = region == 'ALL' ? nodes : nodes.where((n) => n.regionCode.toUpperCase() == region).toList();
        final sweep = host.busy || nodes.isEmpty ? null : () => unawaited(host.sweepAllNodes());
        return Scaffold(
          key: const ValueKey('settings-page-proxy-subscriptions'),
          appBar: AppBar(
            title: const Text('代理订阅与智能选优'),
            leading: widget.onBack == null ? null : BackButton(onPressed: widget.onBack),
            actions: [
              IconButton(
                key: const ValueKey('proxy-btn-sweep'),
                tooltip: '测速',
                onPressed: sweep,
                icon: const Icon(AppIcons.playbackInfo),
              ),
              IconButton(
                key: const ValueKey('proxy-btn-bridge-config'),
                tooltip: '端口与 API 配置',
                onPressed: host.busy ? null : () => unawaited(showConfigureBridgeDialog(context, host)),
                icon: const Icon(AppIcons.settings),
              ),
            ],
          ),
          body: SettingsPageList(
            children: [
              _modeBar(host),
              const SizedBox(height: 12),
              _ConnectionCard(host: host, total: nodes.length, healthy: healthy),
              if (host.discoveredClients.isNotEmpty) ...[
                const _SectionTitle('已发现的本机客户端'),
                _LocalClientsCard(host: host),
              ],
              _SectionTitle('我的订阅（${host.subscriptions.length}）'),
              _SubscriptionsCard(host: host),
              if (nodes.isNotEmpty) ...[
                _SectionTitle(
                  '可用节点池（已按延迟排序）',
                  action: TextButton.icon(
                    onPressed: sweep,
                    icon: const Icon(AppIcons.playbackInfo, size: 18),
                    label: const Text('一键测速'),
                  ),
                ),
                _regionFilters(counts, region),
                for (final node in visible) _NodeRow(host: host, node: node),
              ],
              const _SectionTitle('平台智能分流'),
              _routingCard(host),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Widget _modeBar(ProxySubscriptionHost host) => LiveSlidingSegmentBar<ProxyRoutingMode>(
    key: const ValueKey('proxy-mode-segment'),
    selected: host.routingMode,
    onChanged: (mode) {
      if (!host.busy) unawaited(host.setRoutingMode(mode));
    },
    options: const [
      LiveSegmentOption(key: ValueKey('proxy-mode-manual'), value: ProxyRoutingMode.manual, label: '手动单代理'),
      LiveSegmentOption(
        key: ValueKey('proxy-mode-subscription'),
        value: ProxyRoutingMode.subscription,
        label: '订阅智能分流',
      ),
      LiveSegmentOption(key: ValueKey('proxy-mode-localBridge'), value: ProxyRoutingMode.localBridge, label: '本机软件接管'),
    ],
  );

  Widget _regionFilters(Map<String, int> counts, String selected) {
    final regions = counts.keys.where((code) => code != 'ALL').toList()..sort();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final code in ['ALL', ...regions])
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 8),
              child: ChoiceChip(
                label: Text('${code == 'ALL' ? '全部' : NodeRegionClassifier.regionDisplayName(code)} (${counts[code]})'),
                selected: selected == code,
                onSelected: (_) => setState(() => _selectedRegion = code),
              ),
            ),
        ],
      ),
    );
  }

  Widget _routingCard(ProxySubscriptionHost host) {
    final rest = SiteRoutingDefaults.overseasSites.where((site) => !_popularSites.contains(site)).toList();
    return PanelCard(
      children: [
        SwitchListTile(
          key: const ValueKey('proxy-route-translation-switch'),
          title: const Text('实时翻译 AI 接口走智能代理'),
          subtitle: const Text('国内模型建议直连，使用海外模型时可开启'),
          value: host.routeTranslation,
          onChanged: (enabled) => unawaited(host.setRouteTranslation(enabled)),
        ),
        const Divider(height: 1),
        SwitchListTile(
          key: const ValueKey('proxy-show-room-badge-switch'),
          title: const Text('直播间顶栏显示 VPN 速度与延迟'),
          subtitle: const Text('观看直播时直观显示实时延迟 (ms)，点击即可在房内测速、切节点与重连'),
          value: host.showRoomVpnBadge,
          onChanged: (enabled) => unawaited(host.setShowRoomVpnBadge(enabled)),
        ),
        const Divider(height: 1),
        for (final site in _popularSites) _siteRule(host, site),
        if (_showAllSites)
          for (final site in rest) _siteRule(host, site),
        if (rest.isNotEmpty)
          ListTile(
            title: Text(_showAllSites ? '收起' : '展开其余 ${rest.length} 个海外平台'),
            trailing: Icon(_showAllSites ? AppIcons.foldUp : AppIcons.dropDown),
            onTap: () => setState(() => _showAllSites = !_showAllSites),
          ),
      ],
    );
  }

  Widget _siteRule(ProxySubscriptionHost host, String site) {
    final rule = host.ruleFor(site);
    final active = host.activeNodeFor(site);
    final regions = SiteRoutingDefaults.profileFor(site).preferredRegions.join(' / ');
    final summary = switch (rule.mode) {
      SiteRouteMode.auto => active == null ? '智能选优 · $regions' : '当前优选 · ${active.name}',
      SiteRouteMode.direct => '始终直连',
      SiteRouteMode.proxyAuto => '始终走最优代理',
      SiteRouteMode.pinnedRegion => '限定地区 · ${NodeRegionClassifier.regionDisplayName(rule.preferredRegion ?? '')}',
      SiteRouteMode.pinnedNode => '优选节点 · ${active?.name ?? '已指定'}',
    };
    return ListTile(
      key: ValueKey('proxy-site-rule-$site'),
      dense: true,
      title: Text(site.toUpperCase()),
      subtitle: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(AppIcons.forward, size: 18),
      onTap: () => unawaited(showSiteRoutingRuleSheet(context, host, site)),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const new(this.title, {this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        ),
        ?action,
      ],
    ),
  );
}

class _NodeRow extends StatelessWidget {
  const new({required this.host, required this.node});

  final ProxySubscriptionHost host;
  final ProxyNode node;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final region = NodeRegionClassifier.regionDisplayName(node.regionCode);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: AppRadii.md,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        title: Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              _Tag(node.protocolBadge),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$region · ${proxyNodeEndpoint(node)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        trailing: ProxyLatencyBadge(probe: host.probeResultFor(node.id)),
        onTap: () => unawaited(showProxyNodeDetailSheet(context, host, node)),
      ),
    );
  }
}
