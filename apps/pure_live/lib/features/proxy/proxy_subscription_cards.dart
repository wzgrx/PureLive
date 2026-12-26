part of 'proxy_subscription_page.dart';

class _ConnectionCard extends StatelessWidget {
  const new({required this.host, required this.total, required this.healthy});

  final ProxySubscriptionHost host;
  final int total;
  final int healthy;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final theme = Theme.of(context);
    final alive = host.localRelayAlive;
    final color = alive ? tokens.success : theme.colorScheme.onSurfaceVariant;
    final port = host.localRelayPort;
    final label = host.activeRelayLabel ?? '未连接本机代理';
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
                    decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.12)),
                    child: Icon(alive ? AppIcons.checkPassed : AppIcons.lanAddress, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          alive ? label : '$label · :$port',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '共 $total 节点 · $healthy 可用',
                          style: theme.textTheme.bodyMedium?.copyWith(color: tokens.inkSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _status(context),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('proxy-btn-import-url'),
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12)),
                      onPressed: host.busy ? null : () => unawaited(showImportSubscriptionUrlDialog(context, host)),
                      icon: const Icon(AppIcons.openLink, size: 18),
                      label: const Text('导入链接'),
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
              const SizedBox(height: 6),
              OutlinedButton.icon(
                key: const ValueKey('proxy-btn-discover'),
                onPressed: host.busy ? null : () => unawaited(host.discoverLocalClients()),
                icon: const Icon(AppIcons.search, size: 18),
                label: const Text('探测本机 v2ray / Clash'),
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
        switch (host.routingMode) {
          ProxyRoutingMode.manual => '当前使用手动代理设置，导入订阅后将开启智能分流。',
          ProxyRoutingMode.subscription => '测速检查节点连通性，播放时请保持本机代理开启。',
          ProxyRoutingMode.localBridge => '请确认客户端已开启 HTTP 或 Mixed 端口。',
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
  Widget build(BuildContext context) => PanelCard(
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
                Expanded(child: Text(':${client.httpPort}${client.clashApiUrl == null ? '' : ' · API'}')),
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
    SubscriptionFormat.v2rayBase64 => 'Base64',
    SubscriptionFormat.clashYaml => 'Clash',
    SubscriptionFormat.singBoxJson => 'JSON',
    SubscriptionFormat.sip008Json => 'SIP008',
    SubscriptionFormat.uriList => 'URI',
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
            title: Text('尚未导入订阅'),
            subtitle: Text('导入 v2rayNG 订阅链接，或从剪贴板粘贴节点、Base64、Clash YAML 与 JSON 配置。'),
          ),
          ListTile(
            leading: Icon(AppIcons.lanAddress),
            title: Text('已有本机代理客户端？'),
            subtitle: Text('开启 v2rayNG 的 10808 / 10809 或 Clash 的 7897 端口，点击上方的「探测本机」即可接管。'),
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
