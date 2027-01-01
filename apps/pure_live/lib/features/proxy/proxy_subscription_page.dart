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

/// Intuitive VPN & proxy subscription settings page supporting:
/// 1. Built-in zero-TUN `sing-box` core (import V2Ray/Clash subscription & watch overseas live
///    streams standalone with ZERO external VPN app running);
/// 2. Local VPN app takeover (`FlClash / Clash Meta / v2rayNG`);
/// 3. Direct mode (no proxy);
/// plus Automatic Best-Node Selection (`智能综合 / 最佳延迟 / 最佳速度`) with real bandwidth race.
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

  static const _popularSites = ['twitch', 'youtube', 'kick', 'chzzk', 'tiktok', 'soop'];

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
                tooltip: '全部测速',
                onPressed: sweep,
                icon: const Icon(AppIcons.playbackInfo),
              ),
              IconButton(
                key: const ValueKey('proxy-btn-bridge-config'),
                tooltip: '高级端口与 Clash API',
                onPressed: host.busy ? null : () => unawaited(showConfigureBridgeDialog(context, host)),
                icon: const Icon(AppIcons.settings),
              ),
            ],
          ),
          body: SettingsPageList(
            children: [
              _ConnectionCard(host: host, total: nodes.length, healthy: healthy),
              const _SectionTitle('第一步 · 选择工作方式'),
              _modeSelectorCard(context, host),
              const _SectionTitle('第二步 · 自动选最佳节点策略'),
              _strategyCard(context, host),
              if (host.routingMode == ProxyRoutingMode.localBridge || host.discoveredClients.isNotEmpty) ...[
                const _SectionTitle('本机外部 VPN 软件（可选接管）'),
                _LocalClientsCard(host: host),
              ],
              _SectionTitle('我的订阅（${host.subscriptions.length}）'),
              _SubscriptionsCard(host: host),
              if (nodes.isNotEmpty) ...[
                _SectionTitle(
                  '节点列表（已按当前策略排序）',
                  action: TextButton.icon(
                    onPressed: sweep,
                    icon: const Icon(AppIcons.playbackInfo, size: 18),
                    label: const Text('全部测速'),
                  ),
                ),
                _regionFilters(counts, region),
                for (final node in visible) _NodeRow(host: host, node: node),
              ],
              const _SectionTitle('国内直连 / 海外分流规则'),
              _routingCard(host),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Widget _modeSelectorCard(BuildContext context, ProxySubscriptionHost host) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final mode = host.routingMode;
    final options = [
      (
        ProxyRoutingMode.subscription,
        const ValueKey('proxy-mode-subscription'),
        '内置 VPN（导入订阅 · 独立运行）',
        '推荐 · 导入 V2Ray / Clash 订阅即可直接看海外直播，关闭手机其他 VPN 软件也能用',
        AppIcons.openLink,
      ),
      (
        ProxyRoutingMode.localBridge,
        const ValueKey('proxy-mode-localBridge'),
        '接管手机 VPN 软件（v2ray / Clash）',
        '手机已开启 FlClash / Clash Meta / v2rayNG 时一键对接，默认只读转发不改动外部策略组',
        AppIcons.lanAddress,
      ),
      (
        ProxyRoutingMode.system,
        const ValueKey('proxy-mode-system'),
        '跟随系统代理（桌面推荐）',
        '自动读取系统 HTTP/HTTPS 代理配置，海外直播走系统代理，国内直连',
        AppIcons.settings,
      ),
      (
        ProxyRoutingMode.manual,
        const ValueKey('proxy-mode-manual'),
        '关闭代理（全部直连）',
        '不启动内置 VPN 核心，也不接管本机软件，所有直播间直接连接',
        AppIcons.networkSource,
      ),
    ];

    return PanelCard(
      key: const ValueKey('proxy-mode-segment'),
      children: [
        for (final (i, item) in options.indexed) ...[
          if (i > 0) const Divider(height: 1),
          InkWell(
            key: item.$2,
            onTap: host.busy ? null : () => unawaited(host.setRoutingMode(item.$1)),
            child: Container(
              color: mode == item.$1 ? cs.primaryContainer.withValues(alpha: 0.28) : null,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      mode == item.$1 ? AppIcons.checkPassed : item.$5,
                      size: 20,
                      color: mode == item.$1 ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.$3,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: mode == item.$1 ? cs.primary : null,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.$4,
                          style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _strategyCard(BuildContext context, ProxySubscriptionHost host) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final strategyDesc = switch (host.selectionStrategy) {
      NodeSelectionStrategy.balanced => '综合实测带宽（MB/s）、平台延迟（ms）与地区解锁，兼顾秒开与原画流畅',
      NodeSelectionStrategy.lowestLatency => '优先选择毫秒数（ms）最低的可用节点，打开直播间首帧最快',
      NodeSelectionStrategy.highestSpeed => '对低延迟候选节点执行真实下行带宽测速，选出最稳 1080P60 原画节点',
    };
    return PanelCard(
      children: [
        SwitchListTile(
          key: const ValueKey('proxy-auto-select-best-switch'),
          title: const Text('自动选择最佳节点 & 卡顿自动切换'),
          subtitle: const Text('进入海外直播间自动选优；若直播频繁转圈或断流，自动切换到下一个更快节点'),
          value: host.autoSelectBest,
          onChanged: (enabled) => unawaited(host.setAutoSelectBest(enabled)),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text('节点选优偏好', style: theme.textTheme.titleSmall),
              LiveSlidingSegmentBar<NodeSelectionStrategy>(
                key: const ValueKey('proxy-strategy-segment'),
                selected: host.selectionStrategy,
                options: const [
                  LiveSegmentOption(
                    key: ValueKey('proxy-strategy-balanced'),
                    value: NodeSelectionStrategy.balanced,
                    label: '智能综合',
                  ),
                  LiveSegmentOption(
                    key: ValueKey('proxy-strategy-latency'),
                    value: NodeSelectionStrategy.lowestLatency,
                    label: '最佳延迟',
                  ),
                  LiveSegmentOption(
                    key: ValueKey('proxy-strategy-speed'),
                    value: NodeSelectionStrategy.highestSpeed,
                    label: '最佳速度',
                  ),
                ],
                onChanged: (s) => unawaited(host.setSelectionStrategy(s)),
              ),
              Text(strategyDesc, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }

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
        const ListTile(
          dense: true,
          leading: Icon(AppIcons.checkPassed, size: 18),
          title: Text('国内平台默认直连（B站 / 抖音 / 虎牙 / 斗鱼等）'),
          subtitle: Text('仅海外平台自动走选优节点，不会拖慢国内直播'),
        ),
        const Divider(height: 1),
        SwitchListTile(
          key: const ValueKey('proxy-route-translation-switch'),
          title: const Text('实时翻译 AI 接口走智能代理'),
          subtitle: const Text('使用 DeepSeek / 离线模式建议保持关闭（直连）；海外 API 可开启'),
          value: host.routeTranslation,
          onChanged: (enabled) => unawaited(host.setRouteTranslation(enabled)),
        ),
        const Divider(height: 1),
        SwitchListTile(
          key: const ValueKey('proxy-show-room-badge-switch'),
          title: const Text('直播间画质旁显示 VPN 延迟小图标'),
          subtitle: const Text('实时展示当前平台延迟 (ms)，点击即可在房内一键选最佳节点'),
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
      SiteRouteMode.auto => active == null ? '自动选优 · 优先 $regions' : '当前最佳 · ${active.name}',
      SiteRouteMode.direct => '始终直连',
      SiteRouteMode.proxyAuto => '始终走最优代理',
      SiteRouteMode.pinnedRegion => '限定地区 · ${NodeRegionClassifier.regionDisplayName(rule.preferredRegion ?? '')}',
      SiteRouteMode.pinnedNode => '固定节点 · ${active?.name ?? '已指定'}',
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
    final probe = host.probeResultFor(node.id);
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
        trailing: ProxyLatencyBadge(probe: probe),
        onTap: () => unawaited(showProxyNodeDetailSheet(context, host, node)),
      ),
    );
  }
}
