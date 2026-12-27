import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Friendly name of the engine selected for this session.
String translationEngineLabel(TranslationHost host) => switch (host.preferences.mode) {
  TranslationMode.localOffline => '本机离线',
  TranslationMode.companion => '局域网主机',
  TranslationMode.cloudByok => host.cloudSelection.summary,
};

/// Whether the selected text service needs a separate Whisper service for speech.
bool translationNeedsSpeechSetup(TranslationHost host) {
  final cloud = host.cloudSelection;
  return cloud.useDeepL || !{'openai', 'groq'}.contains(cloud.textPreset.name);
}

/// Configuration diagnostics derived from real host and native pack state.
String? translationConfigurationIssue(TranslationHost host) {
  final prefs = host.preferences;
  if (prefs.mode == TranslationMode.companion) {
    if (host.companionHost.isEmpty) return '请填写主机地址与配对密钥，然后探测连接。';
    if (!host.companionConnected) return '主机尚未通过健康探测，请检查地址与配对状态。';
    return null;
  }
  if (prefs.mode == TranslationMode.cloudByok) {
    final cloud = host.cloudSelection;
    if ((cloud.useDeepL || cloud.textPreset.requiresApiKey) && host.maskedApiKey == '未配置') {
      return '当前服务商尚未配置 API Key。';
    }
    if (prefs.inputSource == TranslationInputSource.speechOnly && translationNeedsSpeechSetup(host)) {
      return '语音识别需要 OpenAI / Groq Whisper 服务或局域网主机。';
    }
    return null;
  }
  if (!host.offline.nativeSupported) return '离线神经翻译适用于 Android；桌面端可配置本机服务或局域网主机。';
  String normalize(String code) => code.toLowerCase().split(RegExp('[-_]')).first;
  final installed = host.offline.installedLanguages;
  final target = normalize(prefs.targetLanguage);
  final source = normalize(prefs.sourceLanguage);
  if (!installed.contains(target)) return '请先下载目标语言包与直播源语言包。';
  if (source == 'auto' ? !installed.any((code) => code != target) : !installed.contains(source)) {
    return '目标包已安装，请继续下载直播源语言包。';
  }
  if (prefs.inputSource == TranslationInputSource.speechOnly && !host.offline.hasInstalledAsrBundle) {
    return '本机文字翻译已就绪；下载 Streaming Zipformer EN 20M 即可离线听语音出双语字幕。';
  }
  return null;
}

/// Compact live engine diagnostics with a direct route to missing configuration.
class TranslationEngineStatusStrip extends StatelessWidget {
  /// Creates the status strip inside the existing fluid sheet shell.
  const new({required this.host, required this.onOpenSettings, super.key});

  /// Current application translation coordinator.
  final TranslationHost host;

  /// Opens complete engine configuration and model management.
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final prefs = host.preferences;
    final issue = translationConfigurationIssue(host);
    final preempted = host.snapshot.reason == TranslationStateReason.recordPreempted;
    final needsSetup = prefs.enabled && issue != null;
    final guard = host.activeGuardBanner;
    final state = !prefs.enabled
        ? '已关闭'
        : preempted
        ? '录制让渡'
        : needsSetup
        ? '待配置'
        : guard != null
        ? '已暂停'
        : host.isRuntimeActive
        ? '运行中'
        : '准备中';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: needsSetup ? Theme.of(context).colorScheme.errorContainer : pal.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            children: [
              Icon(AppIcons.settingsHardwareDecoding, color: needsSetup ? pal.red : pal.brand),
              Expanded(child: Text(translationEngineLabel(host), style: Theme.of(context).textTheme.titleSmall)),
              Text(state, style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
          Text(
            !prefs.enabled ? '开启后按当前引擎运行' : issue ?? guard?.message ?? host.latencyMetrics.summary,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (needsSetup)
            FilledButton.icon(
              onPressed: onOpenSettings,
              icon: const Icon(AppIcons.settings),
              label: const Text('前往配置 / 下载模型'),
            ),
        ],
      ),
    );
  }
}
