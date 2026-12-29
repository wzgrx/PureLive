import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/shared/translate/companion_pairing_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';

/// The active cloud or LAN engine's configuration, probes, and usage controls.
class TranslationEngineSection extends StatelessWidget {
  /// Creates mode-specific configuration bound to the real host.
  const new({required this.host, super.key});

  /// Application translation coordinator.
  final TranslationHost host;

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
              subtitle: '连接同一局域网中的翻译与语音识别服务',
              value: host.companionHost.isEmpty ? '未配置' : host.companionHost,
              onTap: () => unawaited(showCompanionPairingSheet(context, host)),
            ),
            ListTile(
              key: const ValueKey('settings-translate-companion-probe'),
              leading: const Icon(AppIcons.lanAddress),
              title: const Text('探测主机健康状态'),
              subtitle: Text(host.connectionSummary),
              trailing: FilledButton.tonal(
                onPressed: host.testingConnection ? null : () => unawaited(host.testConnection()),
                child: Text(host.testingConnection ? '探测中…' : '探测'),
              ),
            ),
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
            subtitle: '推荐预设 · OpenCode Go (DeepSeek 1214 / Fast)',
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
            title: '云端语音识别服务（独立 ASR）',
            subtitle: host.cloudSelection.hasDecoupledSpeechProvider
                ? '已与文本模型解耦 · 语音 Key：${host.maskedSpeechApiKey}'
                : '可独立配置 Groq Whisper / 阿里云百炼 Qwen3-ASR / 本机 GPU ASR',
            value: host.cloudSelection.speechSummary,
            onTap: () => unawaited(showCloudProviderDialog(context, host)),
          ),
          ListTile(
            key: const ValueKey('settings-translate-test-conn'),
            leading: const Icon(AppIcons.settingsHardwareDecoding),
            title: const Text('一键测速与校验'),
            subtitle: Text(host.connectionSummary),
            trailing: FilledButton.tonal(
              key: const ValueKey('settings-translate-test-btn'),
              onPressed: host.testingConnection ? null : () => unawaited(host.testConnection()),
              child: Text(host.testingConnection ? '测速中…' : '测速'),
            ),
          ),
          ListTile(
            key: const ValueKey('settings-translate-latency-metrics'),
            leading: const Icon(AppIcons.logFile),
            title: const Text('实时流式延迟与 0ms 缓存命中'),
            subtitle: Text(host.latencyMetrics.summary),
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
                            : '当前文本预设仅提供文字翻译：CC 字幕、聊天与醒目留言可直接试译。主播语音识别可在上方独立配置 Groq Whisper / 阿里云百炼 Qwen3-ASR / 本机 GPU，或安装离线语音模型自动混跑。',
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
