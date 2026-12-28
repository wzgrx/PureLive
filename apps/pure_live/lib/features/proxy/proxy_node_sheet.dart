import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';

/// Formats a node endpoint with unambiguous IPv6 brackets.
String proxyNodeEndpoint(ProxyNode node) {
  final host = node.server;
  final address = host.contains(':') && !host.startsWith('[') ? '[$host]' : host;
  return '$address:${node.port}';
}

/// Compact timing indicator shared by the client list, node pool and detail view.
class ProxyLatencyBadge extends StatelessWidget {
  /// Displays a cached node measurement.
  const new({required this.probe, super.key}) : _localMs = null;

  /// Displays a successful loopback connection, including sub-millisecond results.
  const new local(int milliseconds, {super.key}) : _localMs = milliseconds, probe = null;

  /// Missing measurements are explicitly marked as untested.
  final NodeProbeResult? probe;
  final int? _localMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = probe;
    final ms = _localMs ?? result?.ttfbMs;
    final mbps = result?.throughputMbps;
    final failed = result != null && !result.isHealthy;
    final error = result?.error ?? '';
    final timeout = error.contains('超时') || error.contains('Timeout');
    final speedLabel = mbps != null && mbps > 0
        ? (mbps >= 8.0 ? '${(mbps / 8.0).toStringAsFixed(1)} MB/s' : '${(mbps * 128.0).round()} KB/s')
        : null;
    final label = failed
        ? (timeout ? '超时' : '失败')
        : ms == null
        ? '未测速'
        : (speedLabel == null ? '$ms ms' : '$ms ms · $speedLabel');
    final color = switch (ms) {
      _ when failed => theme.colorScheme.error,
      null => theme.colorScheme.onSurfaceVariant,
      < 140 => LiveColorTokens.of(context).success,
      _ => theme.colorScheme.secondary,
    };
    return Container(
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: AppRadii.md),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Opens live diagnostics and actions for a single subscription or controller node.
Future<void> showProxyNodeDetailSheet(BuildContext context, ProxySubscriptionHost host, ProxyNode node) async {
  final link = UriNodeParser.encodeShareUri(node);
  final bridge = node.subscriptionId.isEmpty && node.clashProxyName != null;
  final region = NodeRegionClassifier.regionDisplayName(node.regionCode);
  String? feedback;
  var showStatus = false;

  await showLiveFluidSheet<void>(
    context,
    title: '节点详情',
    body: (sheetContext) => StatefulBuilder(
      builder: (context, update) {
        Future<void> copyLink(String uri) async {
          final String message;
          try {
            await Clipboard.setData(ClipboardData(text: uri));
            message = '节点链接已复制，可在 v2rayNG 中从剪贴板导入';
          } on Object {
            if (context.mounted) update(() => feedback = '复制失败，请检查剪贴板权限');
            return;
          }
          if (context.mounted) update(() => feedback = message);
        }

        void run(Future<void> Function() action) {
          update(() {
            feedback = null;
            showStatus = true;
          });
          unawaited(action());
        }

        final theme = Theme.of(context);
        return ListenableBuilder(
          listenable: host,
          builder: (context, _) {
            final probe = host.probeResultFor(node.id);
            final message = feedback ?? (showStatus ? host.statusMessage : null);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(node.name, style: theme.textTheme.titleMedium)),
                      const SizedBox(width: 8),
                      ProxyLatencyBadge(probe: probe),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('${node.protocolBadge} · $region (${node.regionCode})'),
                  const SizedBox(height: 6),
                  Text('${bridge ? '本机中继' : '服务器'} · ${proxyNodeEndpoint(node)}'),
                  const SizedBox(height: 6),
                  Text(
                    bridge ? 'TLS / SNI · 由 Clash 管理' : 'TLS · ${node.tls ? '开启' : '关闭'}    SNI · ${node.sni ?? '默认'}',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    host.selector.driver is ClashApiBridgeDriver
                        ? '延迟由 Clash 控制器实测。优选操作会切换当前策略组。'
                        : '延迟包含 TCP 连接和可选的 TLS 握手。仅使用 UDP 的节点可能测速失败。',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: feedback == null && host.statusIsError
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.tonalIcon(
                    onPressed: host.busy ? null : () => run(() => host.probeSingleNode(node)),
                    icon: const Icon(AppIcons.playbackInfo),
                    label: const Text('立即测速'),
                  ),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                    onPressed: host.busy ? null : () => run(() => host.pinNodeGlobally(node)),
                    icon: const Icon(AppIcons.selected),
                    label: const Text('设为优选节点'),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: link == null ? null : () => unawaited(copyLink(link)),
                    icon: const Icon(AppIcons.copy),
                    label: const Text('复制节点链接（导入 v2rayNG）'),
                  ),
                  Text(
                    link != null
                        ? '链接含连接凭据，请勿公开分享。'
                        : (bridge ? 'Clash 未返回分享凭据，请从原订阅导入。' : '缺少凭据或协议暂不支持分享，请刷新或重新导入订阅。'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}
