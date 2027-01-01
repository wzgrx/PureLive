part of 'proxy_subscription_page.dart';

class _ConnectionCard extends StatelessWidget {
  const new({required this.host, required this.total, required this.healthy});

  final ProxySubscriptionHost host;
  final int total;
  final int healthy;

  String _strategyLabel(NodeSelectionStrategy strategy) => switch (strategy) {
    NodeSelectionStrategy.balanced => '智能综合',
    NodeSelectionStrategy.lowestLatency => '最佳延迟',
    NodeSelectionStrategy.highestSpeed => '最佳速度',
  };

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final embedded = host.embeddedCoreActive;
    final alive = embedded || host.localRelayAlive;
    final isManual = host.routingMode == ProxyRoutingMode.manual;
    final color = isManual ? cs.onSurfaceVariant : (alive ? tokens.success : cs.tertiary);

    final headline = switch (host.routingMode) {
      ProxyRoutingMode.manual => '代理未开启（全部直连）',
      ProxyRoutingMode.subscription => embedded ? '内置 VPN 运行中（无需外部软件）' : (total > 0 ? '内置 VPN 正在就绪…' : '内置 VPN 待导入订阅'),
      ProxyRoutingMode.localBridge =>
        alive
            ? '已接管外部软件 · ${host.activeRelayLabel ?? ':${host.localRelayPort}'}'
            : '等待接管本机 VPN 软件（:${host.localRelayPort}）',
      ProxyRoutingMode.system => alive ? '跟随系统代理 · ${host.activeRelayLabel ?? '已启用'}' : '跟随系统代理（未检测到系统 HTTP 代理）',
    };
    final activeTwitch = host.activeNodeFor('twitch');
    final subtitle = activeTwitch != null
        ? '当前优选：${activeTwitch.name} · 共 $total 节点（$healthy 可用）'
        : '共 $total 节点 · $healthy 可用 · 策略：${_strategyLabel(host.selectionStrategy)}';

    return PanelCard(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.14)),
                    child: Icon(
                      isManual ? AppIcons.networkSource : (alive ? AppIcons.checkPassed : AppIcons.lanAddress),
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(headline, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _status(context),
              if (host.outerVpnConflictActive) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('proxy-outer-vpn-conflict-banner'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: AppRadii.md),
                  child: Row(
                    children: [
                      Icon(AppIcons.warning, size: 18, color: cs.onTertiaryContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '检测到系统级 VPN / TUN 已开启，与内置 sing-box 重叠可能导致双重代理降速。',
                          style: theme.textTheme.bodySmall?.copyWith(color: cs.onTertiaryContainer),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('proxy-outer-vpn-switch-direct'),
                        onPressed: host.busy ? null : () => unawaited(host.setRoutingMode(ProxyRoutingMode.manual)),
                        child: const Text('切换直连'),
                      ),
                    ],
                  ),
                ),
              ],
              if (host.routingMode == ProxyRoutingMode.system) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const ValueKey('proxy-btn-refresh-system'),
                  onPressed: host.busy ? null : () => unawaited(host.refreshSystemProxyState()),
                  icon: const Icon(AppIcons.refresh, size: 18),
                  label: const Text('重新读取系统代理配置'),
                ),
              ],
              const SizedBox(height: 14),
              if (total > 0 && !isManual) ...[
                FilledButton.icon(
                  key: const ValueKey('proxy-btn-auto-best'),
                  onPressed: host.busy ? null : () => unawaited(host.selectBestForSite('twitch', forceReprobe: true)),
                  icon: const Icon(AppIcons.playbackInfo, size: 18),
                  label: Text('一键自动选择最佳节点（${_strategyLabel(host.selectionStrategy)}）'),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('proxy-btn-import-url'),
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12)),
                      onPressed: host.busy ? null : () => unawaited(showImportSubscriptionUrlDialog(context, host)),
                      icon: const Icon(AppIcons.openLink, size: 18),
                      label: const Text('导入订阅链接'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('proxy-btn-import-text'),
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12)),
                      onPressed: host.busy ? null : () => unawaited(showImportSubscriptionTextDialog(context, host)),
                      icon: const Icon(AppIcons.copy, size: 18),
                      label: const Text('剪贴板导入'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('proxy-btn-discover'),
                onPressed: host.busy ? null : () => unawaited(host.discoverLocalClients()),
                icon: const Icon(AppIcons.search, size: 18),
                label: const Text('扫描本机已开启的 v2rayNG / Clash / FlClash'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _status(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final error = host.statusIsError;
    final message =
        host.statusMessage ??
        host.embeddedCoreError ??
        switch (host.routingMode) {
          ProxyRoutingMode.manual => '当前为直连模式。粘贴订阅链接后将自动切换至「内置 VPN」，无需开启其他 VPN 软件。',
          ProxyRoutingMode.subscription =>
            host.embeddedCoreActive
                ? '内置 sing-box 核心已在后台独立运行，可直接关闭手机其他 VPN 软件并观看海外直播。'
                : '导入订阅链接或节点后，内置 sing-box 核心将自动启动并为您选出最快节点。',
          ProxyRoutingMode.localBridge =>
            host.allowClashControl
                ? '当前已开启 Clash API 策略组联控，选优时将同步切换外部软件策略组。'
                : '当前为只读端口转发（不修改外部软件全局节点）；点击下方「扫描本机」可识别端口。',
          ProxyRoutingMode.system => '当前读取操作系统 HTTP/HTTPS 代理配置，海外直播走系统代理，国内直播保持直连。',
        };
    return Container(
      key: const ValueKey('proxy-status-banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: error ? scheme.errorContainer : tokens.brandSoft, borderRadius: AppRadii.md),
      child: Row(
        children: [
          if (host.busy)
            const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
          else
            Icon(
              error ? AppIcons.warning : AppIcons.networkSource,
              color: error ? scheme.onErrorContainer : tokens.brand,
              size: 18,
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: error ? scheme.onErrorContainer : tokens.ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _LocalClientsCard extends StatelessWidget {
  const new({required this.host});

  final ProxySubscriptionHost host;

  @override
  Widget build(BuildContext context) {
    if (host.discoveredClients.isEmpty) {
      return PanelCard(
        children: [
          ListTile(
            leading: const Icon(AppIcons.lanAddress),
            title: const Text('尚未扫描到运行中的外部 VPN 客户端'),
            subtitle: const Text('若希望接管外部软件，请先开启 v2rayNG / Clash / FlClash，再点击上方扫描按钮。'),
            trailing: FilledButton.tonal(
              onPressed: host.busy ? null : () => unawaited(host.discoverLocalClients()),
              child: const Text('立即扫描'),
            ),
          ),
        ],
      );
    }
    return PanelCard(
      children: [
        for (final client in host.discoveredClients)
          ListTile(
            title: Text(client.name),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  ProxyLatencyBadge.local(client.latencyMs),
                  const SizedBox(width: 8),
                  Expanded(child: Text(':${client.httpPort}${client.clashApiUrl == null ? '' : ' · API 已发现'}')),
                ],
              ),
            ),
            trailing: FilledButton(
              onPressed: host.busy ? null : () => unawaited(host.connectLocalClient(client)),
              child: const Text('一键接管'),
            ),
          ),
      ],
    );
  }
}

class _SubscriptionsCard extends StatelessWidget {
  const new({required this.host});

  final ProxySubscriptionHost host;

  static String _formatBytes(int bytes) {
    final units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var index = 0;
    while (value >= 1024 && index < units.length - 1) {
      index++;
      value /= 1024;
    }
    return '${value.toStringAsFixed(index == 0 ? 0 : 1)} ${units[index]}';
  }

  static String _format(SubscriptionFormat format) => switch (format) {
    SubscriptionFormat.v2rayBase64 => 'V2Ray',
    SubscriptionFormat.clashYaml => 'Clash',
    SubscriptionFormat.singBoxJson => 'sing-box',
    SubscriptionFormat.sip008Json => 'SIP008',
    SubscriptionFormat.uriList => '分享链接',
    SubscriptionFormat.unknown => '其他',
  };

  @override
  Widget build(BuildContext context) {
    final subscriptions = host.subscriptions;
    if (subscriptions.isEmpty) {
      return const PanelCard(
        children: [
          ListTile(
            leading: Icon(AppIcons.openLink),
            title: Text('还没有导入订阅'),
            subtitle: Text('支持 V2Ray / Clash / sing-box 订阅链接或分享节点。导入后纯应用独立运行，无需再打开其他 VPN 软件。'),
          ),
        ],
      );
    }
    return PanelCard(
      children: [
        for (final sub in subscriptions) ...[
          if (sub != subscriptions.first) const Divider(height: 1),
          Padding(
            key: ValueKey('proxy-sub-${sub.id}'),
            padding: const EdgeInsets.fromLTRB(16, 10, 6, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(sub.name, style: Theme.of(context).textTheme.titleSmall)),
                    if (sub.hasRemoteUrl)
                      IconButton(
                        tooltip: '刷新订阅',
                        icon: const Icon(AppIcons.refresh, size: 20),
                        onPressed: host.busy ? null : () => unawaited(host.refreshSubscription(sub.id)),
                      ),
                    IconButton(
                      tooltip: '删除订阅',
                      icon: const Icon(AppIcons.delete, size: 20),
                      onPressed: host.busy ? null : () => unawaited(host.removeSubscription(sub.id)),
                    ),
                  ],
                ),
                Row(
                  children: [
                    _Tag(_format(sub.format)),
                    const SizedBox(width: 8),
                    Text('${sub.nodeCount} 节点', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
                if (sub.userInfo case final usage? when usage.totalBytes > 0) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: LinearProgressIndicator(value: usage.usageRatio, minHeight: 4),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '已用 ${_formatBytes(usage.usedBytes)} / ${_formatBytes(usage.totalBytes)}',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: LiveColorTokens.of(context).inkSecondary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(color: theme.colorScheme.secondaryContainer, borderRadius: AppRadii.md),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
