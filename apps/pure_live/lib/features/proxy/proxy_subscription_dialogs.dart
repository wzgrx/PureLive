import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';

Future<String> _clipboardText() async {
  try {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text?.trim() ?? '';
  } on Object {
    return '';
  }
}

/// Opens a dialog to import a remote subscription URL (Clash / v2ray / sing-box / `sub://`).
Future<void> showImportSubscriptionUrlDialog(BuildContext context, ProxySubscriptionHost host) async {
  final urlCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final clipExtracted = SubscriptionParser.extractSubscriptionUrl(await _clipboardText());
  if (clipExtracted != null) {
    urlCtrl.text = clipExtracted.url;
    if (clipExtracted.name != null) nameCtrl.text = clipExtracted.name!;
  }
  if (!context.mounted) {
    urlCtrl.dispose();
    nameCtrl.dispose();
    return;
  }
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
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: '订阅链接',
                  hintText: 'https:// 或 sub://',
                  prefixIcon: Icon(AppIcons.openLink),
                ),
                maxLines: 3,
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
                title: const Text('优先通过本机代理下载'),
                subtitle: Text('当前端口 :${host.localRelayPort}，直连失败时自动尝试其他本机代理'),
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

/// Opens a dialog to paste Base64 v2rayN/v2rayNG nodes, Clash YAML, v2rayNG JSON, URI share links,
/// or a remote subscription URL (`https://...` / `sub://...`).
Future<void> showImportSubscriptionTextDialog(BuildContext context, ProxySubscriptionHost host) async {
  final textCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final clipText = await _clipboardText();
  if (clipText.isNotEmpty) textCtrl.text = clipText;
  if (!context.mounted) {
    textCtrl.dispose();
    nameCtrl.dispose();
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('剪贴板导入'),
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
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: '订阅或节点内容',
                hintText: '粘贴分享链接、Base64、Clash YAML 或 v2rayNG JSON',
                alignLabelWithHint: true,
              ),
              minLines: 4,
              maxLines: 8,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final raw = await _clipboardText();
            if (dialogContext.mounted && raw.isNotEmpty) textCtrl.text = raw;
          },
          child: const Text('重新粘贴'),
        ),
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
  final form = GlobalKey<FormState>();
  var allowClashControl = host.allowClashControl;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('端口与 API 配置'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Form(
                key: form,
                child: TextFormField(
                  controller: portCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'HTTP / Mixed 端口',
                    helperText: 'v2rayNG 10808 / 10809 · Clash 7897',
                    prefixIcon: Icon(AppIcons.lanAddress),
                  ),
                  validator: (value) {
                    final port = int.tryParse(value?.trim() ?? '');
                    return port == null || port < 1 || port > 65535 ? '请输入 1 至 65535 的端口' : null;
                  },
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                key: const ValueKey('proxy-allow-clash-control-switch'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('允许联动切换外部 Clash 策略组'),
                subtitle: const Text('默认关闭（仅只读转发 HTTP 端口，不修改外部软件全局节点）'),
                value: allowClashControl,
                onChanged: (v) => setState(() => allowClashControl = v),
              ),
              if (allowClashControl) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: apiCtrl,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Clash API 地址', hintText: 'http://127.0.0.1:9090'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: secretCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Clash API 密钥'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: groupCtrl,
                  decoration: const InputDecoration(labelText: '策略组名称', hintText: 'PROXY'),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() != true) return;
              final port = int.parse(portCtrl.text.trim());
              Navigator.of(dialogContext).pop();
              unawaited(
                host.configureBridge(
                  relayPort: port,
                  clashApiUrl: apiCtrl.text.trim(),
                  clashSecret: secretCtrl.text.trim(),
                  selectorGroup: groupCtrl.text.trim(),
                  allowClashControl: allowClashControl,
                ),
              );
            },
            child: const Text('保存'),
          ),
        ],
      ),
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
          for (final region in const ['HK', 'JP', 'SG', 'KR', 'TW', 'US'])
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
