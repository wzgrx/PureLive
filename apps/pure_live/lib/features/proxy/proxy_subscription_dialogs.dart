import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';

/// Opens a dialog to import a remote subscription URL (Clash / v2ray / sing-box).
Future<void> showImportSubscriptionUrlDialog(BuildContext context, ProxySubscriptionHost host) async {
  final urlCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  var viaLocalRelay = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('导入订阅链接'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('proxy-import-url-field'),
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: '订阅 URL（Clash / v2ray / sing-box）',
                  hintText: 'https://...',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('proxy-import-name-field'),
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '备注名称（可选）'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('通过本机代理下载订阅'),
                subtitle: Text('若订阅地址直连被屏蔽，将通过 127.0.0.1:${host.localRelayPort} 拉取'),
                value: viaLocalRelay,
                onChanged: (v) => setState(() => viaLocalRelay = v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('取消')),
          FilledButton(
            key: const ValueKey('proxy-import-url-submit'),
            onPressed: () {
              final url = urlCtrl.text.trim();
              if (url.isEmpty) return;
              Navigator.of(dialogContext).pop();
              unawaited(
                host
                    .importFromUrl(url, name: nameCtrl.text.trim(), viaLocalRelay: viaLocalRelay)
                    .then<void>((_) {}, onError: (_) {}),
              );
            },
            child: const Text('导入'),
          ),
        ],
      ),
    ),
  );
  urlCtrl.dispose();
  nameCtrl.dispose();
}

/// Opens a dialog to paste Base64 v2rayN/v2rayNG nodes, Clash YAML, or URI share links.
Future<void> showImportSubscriptionTextDialog(BuildContext context, ProxySubscriptionHost host) async {
  final textCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final clip = await Clipboard.getData(Clipboard.kTextPlain);
  final clipText = clip?.text?.trim() ?? '';
  if (clipText.isNotEmpty) textCtrl.text = clipText;
  if (!context.mounted) {
    textCtrl.dispose();
    nameCtrl.dispose();
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('从剪贴板 / 文本导入节点'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('proxy-import-text-name'),
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: '配置名称（可选，如 v2rayNG 导出）'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('proxy-import-text-field'),
              controller: textCtrl,
              decoration: const InputDecoration(
                labelText: '粘贴 vless/vmess/trojan/ss/hy2 链接、Base64 或 Clash YAML',
                alignLabelWithHint: true,
              ),
              minLines: 4,
              maxLines: 8,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('取消')),
        FilledButton(
          key: const ValueKey('proxy-import-text-submit'),
          onPressed: () {
            final text = textCtrl.text.trim();
            if (text.isEmpty) return;
            Navigator.of(dialogContext).pop();
            unawaited(host.importFromText(text, name: nameCtrl.text.trim()));
          },
          child: const Text('解析并导入'),
        ),
      ],
    ),
  );
  textCtrl.dispose();
  nameCtrl.dispose();
}

/// Opens a dialog to configure local `v2rayNG` / `Clash` / `Mihomo` ports and optional Clash API secret.
Future<void> showConfigureBridgeDialog(BuildContext context, ProxySubscriptionHost host) async {
  final portCtrl = TextEditingController(text: '${host.localRelayPort}');
  final apiCtrl = TextEditingController(text: host.clashApiUrl);
  final secretCtrl = TextEditingController(text: host.clashApiSecret);
  final groupCtrl = TextEditingController(text: host.clashGroup);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('本机代理 / Clash API 配置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: portCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '本机 HTTP 端口（v2rayNG: 10809 / Clash: 7897）'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: apiCtrl,
              decoration: const InputDecoration(labelText: 'Clash 控制面 URL（可选，如 http://127.0.0.1:9090）'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: secretCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Clash API Secret（仅存加密密钥库）'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: groupCtrl,
              decoration: const InputDecoration(labelText: '自动切换策略组名（如 PROXY）'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            final port = int.tryParse(portCtrl.text.trim()) ?? host.localRelayPort;
            Navigator.of(dialogContext).pop();
            unawaited(
              host.configureBridge(
                relayPort: port,
                clashApiUrl: apiCtrl.text.trim(),
                clashSecret: secretCtrl.text.trim(),
                selectorGroup: groupCtrl.text.trim(),
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
  portCtrl.dispose();
  apiCtrl.dispose();
  secretCtrl.dispose();
  groupCtrl.dispose();
}

/// Opens a compact sheet to set a platform's routing policy (`自动` / `直连` / `最优代理` / `限定地区`).
Future<void> showSiteRoutingRuleSheet(BuildContext context, ProxySubscriptionHost host, String site) async {
  final current = host.ruleFor(site);
  await showLiveFluidSheet<void>(
    context,
    title: '$site 分流策略',
    body: (sheetCtx) {
      Future<void> pick(SiteProxyRule rule) async {
        await host.setSiteRule(rule);
        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('跟随默认分流（海外自动最优 / 国内直连）'),
            trailing: current.mode == SiteRouteMode.auto ? const Icon(AppIcons.selected) : null,
            onTap: () => unawaited(pick(SiteProxyRule(site: site))),
          ),
          ListTile(
            title: const Text('始终走最优代理节点'),
            trailing: current.mode == SiteRouteMode.proxyAuto ? const Icon(AppIcons.selected) : null,
            onTap: () => unawaited(pick(SiteProxyRule(site: site, mode: SiteRouteMode.proxyAuto))),
          ),
          ListTile(
            title: const Text('始终直连（不走代理）'),
            trailing: current.mode == SiteRouteMode.direct ? const Icon(AppIcons.selected) : null,
            onTap: () => unawaited(pick(SiteProxyRule(site: site, mode: SiteRouteMode.direct))),
          ),
          for (final region in const ['JP', 'SG', 'KR', 'TW', 'US'])
            ListTile(
              title: Text('限定 ${NodeRegionClassifier.regionDisplayName(region)} ($region) 最快节点'),
              trailing: current.mode == SiteRouteMode.pinnedRegion && current.preferredRegion == region
                  ? const Icon(AppIcons.selected)
                  : null,
              onTap: () =>
                  unawaited(pick(SiteProxyRule(site: site, mode: SiteRouteMode.pinnedRegion, preferredRegion: region))),
            ),
        ],
      );
    },
  );
}
