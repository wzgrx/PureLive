import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/companion_pairing_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';

/// The active cloud or LAN engine's configuration, probes, desktop Companion host, and usage controls.
class TranslationEngineSection extends StatelessWidget {
  /// Creates mode-specific configuration bound to the real host.
  const new({required this.host, super.key});

  /// Application translation coordinator.
  final TranslationHost host;

  Future<void> _copy(String value, String label) async {
    if (value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    AppNavigator.toast('已复制 $label');
  }

  Widget _desktopCompanionServerCard(BuildContext context) {
    final server = host.companionServer;
    final cs = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final running = server.isRunning;
    final code = server.pairingCode;
    return Container(
      key: const ValueKey('desktop-companion-server-card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: running ? tokens.success.withValues(alpha: 0.6) : cs.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 10,
            children: [
              Icon(AppIcons.castDevice, color: running ? tokens.success : cs.primary),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      '本机内置 Companion 翻译主机（Desktop Server）',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      running
                          ? '运行中 · 活跃语音连接 ${server.activeClientCount} 路 · 手机/平板/电视可直连'
                          : '开启后共享本机 Hy-MT3 / 离线语音或云端能力给局域网移动设备',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey('desktop-companion-server-toggle'),
                value: running,
                onChanged: server.isBusy ? null : (enable) => unawaited(enable ? server.start() : server.stop()),
              ),
            ],
          ),
          SettingsSwitchRow(
            key: const ValueKey('desktop-companion-lan-toggle'),
            title: '允许同局域网设备接入（监听 0.0.0.0:18765）',
            subtitle: '关闭时仅监听 127.0.0.1 本机回环；局域网模式使用明文 HTTP + 6 位一次性配对码，仅限受信任家庭 Wi-Fi，公网请经 TLS 反向代理',
            enabled: !running && !server.isBusy,
            value: server.lanAccessible,
            onChanged: (enable) => server.setLanAccessible(enabled: enable),
          ),
          if (running) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '主机地址：${server.displayUrl}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        tooltip: '复制主机地址',
                        onPressed: () => unawaited(_copy(server.displayUrl, '主机地址')),
                        icon: const Icon(AppIcons.copy, size: 18),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          code.isEmpty ? '配对码已使用或过期（点击右侧刷新）' : '6 位一次性配对码：$code',
                          key: const ValueKey('desktop-companion-pairing-code'),
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                            letterSpacing: code.isEmpty ? 0 : 2,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (code.isNotEmpty)
                        IconButton(
                          tooltip: '复制配对码',
                          onPressed: () => unawaited(_copy(code, '6 位配对码')),
                          icon: const Icon(AppIcons.copy, size: 18),
                        ),
                      TextButton.icon(
                        key: const ValueKey('desktop-companion-rotate-code-btn'),
                        onPressed: server.rotatePairingCode,
                        icon: const Icon(AppIcons.refresh, size: 16),
                        label: const Text('刷新'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (server.statusMessage != null)
            Text(
              server.statusMessage!,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: server.statusIsError ? cs.error : cs.onSurfaceVariant),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: host,
    builder: (context, _) {
      if (host.preferences.mode == TranslationMode.companion) {
        return SettingsGroup(
          title: '02 · 局域网翻译主机',
          children: [
            SettingsLinkRow(
              key: const ValueKey('settings-translate-companion-host'),
              icon: AppIcons.webDavServers,
              title: '主机地址与配对密钥',
              subtitle: '连接同一局域网中的翻译与语音识别服务（默认端口 18765）',
              value: host.companionHost.isEmpty ? '未配置' : host.companionHost,
              onTap: () => unawaited(showCompanionPairingSheet(context, host)),
            ),
            SettingsLinkRow(
              key: const ValueKey('settings-translate-companion-probe'),
              icon: AppIcons.lanAddress,
              title: '探测主机健康状态',
              subtitle: host.connectionSummary,
              busy: host.testingConnection,
              chevron: false,
              value: host.testingConnection ? '探测中…' : '探测',
              onTap: host.testingConnection ? null : () => unawaited(host.testConnection()),
            ),
            if (host.offline.isDesktopPlatform) _desktopCompanionServerCard(context),
          ],
        );
      }
      final prefs = host.preferences;
      return SettingsGroup(
        title: '02 · 云端 API 引擎',
        children: [
          SettingsLinkRow(
            key: const ValueKey('settings-translate-cloud-provider'),
            icon: AppIcons.backup,
            title: '服务商与模型预设',
            subtitle: '支持 DeepSeek Flash / Qwen-MT / OpenCode Go / DeepL / 本机 Ollama',
            value: host.cloudSelection.summary,
            onTap: () => unawaited(showCloudProviderDialog(context, host)),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-translate-api-key'),
            icon: AppIcons.password,
            title: '文本 API Key 与端点',
            subtitle: '凭据仅存本机加密库，排除出 WebDAV 与局域网同步',
            value: host.maskedApiKey,
            onTap: () => unawaited(showCloudProviderDialog(context, host)),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-translate-cloud-speech'),
            icon: AppIcons.audioOnly,
            title: '云端语音识别服务（独立 ASR / 实时 WS）',
            subtitle: host.cloudSelection.hasDecoupledSpeechProvider
                ? '已与文本模型解耦 · 语音 Key：${host.maskedSpeechApiKey}'
                : '支持 Deepgram Nova-3 / 阿里云百炼 Qwen3 实时 WS / Groq Whisper / 本机 GPU',
            value: host.cloudSelection.speechSummary,
            onTap: () => unawaited(showCloudProviderDialog(context, host)),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-translate-test-conn'),
            icon: AppIcons.settingsHardwareDecoding,
            title: '一键测速与校验',
            subtitle: host.connectionSummary,
            busy: host.testingConnection,
            chevron: false,
            valueWidget: DecoratedBox(
              key: const ValueKey('settings-translate-test-btn'),
              decoration: BoxDecoration(color: LiveColorTokens.of(context).brandSoft, borderRadius: AppRadii.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Text(
                  host.testingConnection ? '测速中…' : '测速',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            onTap: host.testingConnection ? null : () => unawaited(host.testConnection()),
          ),
          SettingsRow(
            key: const ValueKey('settings-translate-latency-metrics'),
            icon: AppIcons.logFile,
            title: '实时流式延迟与 0ms 缓存命中',
            subtitle: host.latencyMetrics.summary,
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-translate-budget'),
            icon: AppIcons.localCoins,
            title: '单场 / 每日预算上限',
            subtitle:
                '今日已估 ¥${(host.estimatedDailyCostCents / 100).toStringAsFixed(2)} · 本场 ¥${(host.estimatedSessionCostCents / 100).toStringAsFixed(2)} · 超额自动熔断',
            value: '${prefs.sessionBudgetCents}¢ / ${prefs.dailyBudgetCents}¢',
            onTap: () => unawaited(showBudgetCapDialog(context, host)),
          ),
          if (translationNeedsSpeechSetup(host))
            Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    const Icon(AppIcons.audioOnly, size: 20),
                    Expanded(
                      child: Text(
                        host.cloudSelection.hasDecoupledSpeechProvider
                            ? '当前已选择独立云端语音识别（${host.cloudSelection.speechPreset.displayName}），请点上方「云端语音识别服务」补全对应的语音 API Key。'
                            : '当前文本预设仅提供文字翻译：CC 字幕、聊天与醒目留言可直接试译。主播语音识别可在上方独立配置 Deepgram Nova-3 / 阿里云百炼 Qwen3 实时 WS / Groq Whisper，或安装离线语音模型自动混跑。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
