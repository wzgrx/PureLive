import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/proxy/proxy_subscription_dialogs.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/danmaku/setting_rows.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';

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

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const gb = 1024 * 1024 * 1024;
    const mb = 1024 * 1024;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
    if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(0)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  static String _ruleSummary(SiteProxyRule rule, String site) => switch (rule.mode) {
    SiteRouteMode.auto => SiteRoutingDefaults.requiresProxyByDefault(site) ? '默认最优代理' : '默认国内直连',
    SiteRouteMode.direct => '强制直连',
    SiteRouteMode.proxyAuto => '强制最优代理',
    SiteRouteMode.pinnedRegion => '限定 ${rule.preferredRegion ?? ''}',
    SiteRouteMode.pinnedNode => '已锁定节点',
  };

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(proxySubscriptionHostProvider);
    final tokens = LiveColorTokens.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      key: const ValueKey('settings-page-proxy-subscriptions'),
      appBar: settingsPageAppBar(
        context,
        title: '代理订阅与智能选优',
        leading: widget.onBack == null ? null : BackButton(onPressed: widget.onBack),
      ),
      body: ListenableBuilder(
        listenable: host,
        builder: (context, _) {
          final nodes = host.nodes;
          final regions = <String>{'ALL', for (final n in nodes) n.regionCode}.toList();
          if (!regions.contains(_selectedRegion)) _selectedRegion = 'ALL';
          final visibleNodes = _selectedRegion == 'ALL'
              ? nodes
              : nodes.where((n) => n.regionCode == _selectedRegion).toList();

          return SettingsPageList(
            children: [
              // 1. Global Routing Mode Switch
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LiveSlidingSegmentBar<ProxyRoutingMode>(
                  key: const ValueKey('proxy-mode-segment'),
                  selected: host.routingMode,
                  onChanged: (mode) => unawaited(host.setRoutingMode(mode)),
                  options: const [
                    LiveSegmentOption(
                      key: ValueKey('proxy-mode-manual'),
                      value: ProxyRoutingMode.manual,
                      label: '手动单代理',
                    ),
                    LiveSegmentOption(
                      key: ValueKey('proxy-mode-subscription'),
                      value: ProxyRoutingMode.subscription,
                      label: '订阅智能分流',
                    ),
                    LiveSegmentOption(
                      key: ValueKey('proxy-mode-localBridge'),
                      value: ProxyRoutingMode.localBridge,
                      label: '本机软件接管',
                    ),
                  ],
                ),
              ),

              // 2. Status Banner & Quick Actions
              if (host.statusMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    key: const ValueKey('proxy-status-banner'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: tokens.brandSoft,
                      borderRadius: AppRadii.md,
                      border: Border.all(color: tokens.brand.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        if (host.busy)
                          const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                          ),
                        Expanded(
                          child: Text(
                            host.statusMessage!,
                            style: theme.textTheme.bodySmall?.copyWith(color: tokens.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    key: const ValueKey('proxy-btn-import-url'),
                    onPressed: host.busy ? null : () => unawaited(showImportSubscriptionUrlDialog(context, host)),
                    icon: const Icon(AppIcons.openLink, size: 18),
                    label: const Text('导入订阅链接'),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('proxy-btn-import-text'),
                    onPressed: host.busy ? null : () => unawaited(showImportSubscriptionTextDialog(context, host)),
                    icon: const Icon(AppIcons.copy, size: 18),
                    label: const Text('剪贴板导入 (v2ray/Clash)'),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('proxy-btn-discover'),
                    onPressed: host.busy ? null : () => unawaited(host.discoverLocalClients()),
                    icon: const Icon(AppIcons.search, size: 18),
                    label: const Text('探测本机 v2ray / Clash'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('proxy-btn-sweep'),
                    onPressed: host.busy || nodes.isEmpty ? null : () => unawaited(host.sweepAllNodes()),
                    icon: const Icon(AppIcons.playbackInfo, size: 18),
                    label: const Text('一键测速'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('proxy-btn-bridge-config'),
                    onPressed: () => unawaited(showConfigureBridgeDialog(context, host)),
                    icon: const Icon(AppIcons.settings, size: 18),
                    label: Text('端口 :${host.localRelayPort}'),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 3. Discovered Local VPN Clients (Zero Android VpnService Conflict)
              if (host.discoveredClients.isNotEmpty) ...[
                const _SectionLabel('已探测到本机代理客户端（免 VpnService 冲突）'),
                PanelCard(
                  children: [
                    for (final c in host.discoveredClients)
                      ListTile(
                        title: Text(c.name),
                        subtitle: Text(
                          '127.0.0.1:${c.httpPort}${c.clashApiUrl != null ? ' · 控制面 ${c.clashApiUrl}' : ' · 本地 HTTP 中继'}',
                        ),
                        trailing: FilledButton(
                          onPressed: host.busy ? null : () => unawaited(host.connectLocalClient(c)),
                          child: const Text('一键接管'),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],

              // 4. Imported Subscriptions
              _SectionLabel('已导入订阅（${host.subscriptions.length}）'),
              if (host.subscriptions.isEmpty)
                const PanelCard(
                  children: [
                    ListTile(
                      title: Text('尚未导入订阅'),
                      subtitle: Text('支持 v2rayNG / v2rayN Base64、Clash / Mihomo YAML、sing-box JSON 与 SIP008'),
                    ),
                  ],
                )
              else
                PanelCard(
                  children: [
                    for (final sub in host.subscriptions)
                      ListTile(
                        key: ValueKey('proxy-sub-${sub.id}'),
                        title: Text(sub.name),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${sub.nodeCount} 节点 · 格式 ${sub.format.name}'),
                            if (sub.userInfo != null && sub.userInfo!.totalBytes > 0) ...[
                              const SizedBox(height: 4),
                              LinearProgressIndicator(value: sub.userInfo!.usageRatio, minHeight: 4),
                              const SizedBox(height: 2),
                              Text(
                                '已用 ${_formatBytes(sub.userInfo!.usedBytes)} / ${_formatBytes(sub.userInfo!.totalBytes)}',
                                style: theme.textTheme.labelSmall?.copyWith(color: tokens.inkSecondary),
                              ),
                            ],
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (sub.hasRemoteUrl)
                              IconButton(
                                tooltip: '刷新订阅',
                                icon: const Icon(AppIcons.refresh, size: 20),
                                onPressed: host.busy ? null : () => unawaited(host.refreshSubscription(sub.id)),
                              ),
                            IconButton(
                              tooltip: '删除订阅',
                              icon: const Icon(AppIcons.close, size: 20),
                              onPressed: () => unawaited(host.removeSubscription(sub.id)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 14),

              // 5. Node Pool & Region Filter
              if (nodes.isNotEmpty) ...[
                _SectionLabel('可用节点池（${visibleNodes.length} / ${nodes.length}）'),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final code in regions)
                        Padding(
                          padding: const EdgeInsets.only(right: 6, bottom: 8),
                          child: ChoiceChip(
                            label: Text(
                              code == 'ALL' ? '全部' : '${NodeRegionClassifier.regionDisplayName(code)} ($code)',
                            ),
                            selected: _selectedRegion == code,
                            onSelected: (_) => setState(() => _selectedRegion = code),
                          ),
                        ),
                    ],
                  ),
                ),
                PanelCard(
                  children: [for (final node in visibleNodes.take(30)) _buildNodeTile(context, host, node, tokens)],
                ),
                const SizedBox(height: 14),
              ],

              // 6. Site-Aware Split Routing (34 Platforms + Live Translation)
              const _SectionLabel('平台智能分流（海外自动选优 / 国内直连）'),
              PanelCard(
                children: [
                  SwitchListTile(
                    key: const ValueKey('proxy-route-translation-switch'),
                    title: const Text('实时翻译 AI 接口走智能代理'),
                    subtitle: const Text('OpenCode Go / 国内模型默认直连；若使用海外 OpenAI / Gemini 可开启'),
                    value: host.routeTranslation,
                    onChanged: (v) => unawaited(host.setRouteTranslation(v)),
                  ),
                  for (final site in SiteRoutingDefaults.overseasSites) _buildSiteRuleTile(context, host, site, tokens),
                ],
              ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  Widget _buildNodeTile(BuildContext context, ProxySubscriptionHost host, ProxyNode node, LiveColorTokens tokens) {
    final probe = host.probeResultFor(node.id);
    final delayText = probe == null ? '未测速' : (probe.isHealthy ? '${probe.ttfbMs} ms' : (probe.error ?? '不可达'));
    return ListTile(
      dense: true,
      title: Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${node.protocolBadge} · ${node.regionCode} · ${node.server}:${node.port}'),
      trailing: Text(
        delayText,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: probe != null && probe.isHealthy ? tokens.success : tokens.inkSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildSiteRuleTile(BuildContext context, ProxySubscriptionHost host, String site, LiveColorTokens tokens) {
    final rule = host.ruleFor(site);
    final activeNode = host.activeNodeFor(site);
    final profile = SiteRoutingDefaults.profileFor(site);
    final regions = profile.preferredRegions.isEmpty ? '直连' : profile.preferredRegions.join('/');
    return ListTile(
      key: ValueKey('proxy-site-rule-$site'),
      title: Text(site.toUpperCase()),
      subtitle: Text(activeNode != null ? '当前最优：${activeNode.name} (${activeNode.regionCode})' : '亲和地区：$regions'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _ruleSummary(rule, site),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: tokens.inkSecondary),
          ),
          const SizedBox(width: 4),
          const Icon(AppIcons.forward, size: 18),
        ],
      ),
      onTap: () => unawaited(showSiteRoutingRuleSheet(context, host, site)),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const new(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
    ),
  );
}
