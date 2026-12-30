import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';

/// Friendly name of the engine selected for this session.
String translationEngineLabel(TranslationHost host) => switch (host.preferences.mode) {
  TranslationMode.localOffline => '本机离线',
  TranslationMode.companion => '局域网主机',
  TranslationMode.cloudByok => host.cloudSelection.summary,
};

/// Whether the selected cloud configuration still needs speech recognition setup.
bool translationNeedsSpeechSetup(TranslationHost host) {
  final cloud = host.cloudSelection;
  if (cloud.hasDecoupledSpeechProvider) {
    return cloud.speechPreset.requiresApiKey && host.maskedSpeechApiKey == '未配置';
  }
  return cloud.useDeepL || !{'openai', 'groq'}.contains(cloud.textPreset.name);
}

/// Configuration and runtime diagnostics derived from real host, native pack, and audio state.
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
      return cloud.hasDecoupledSpeechProvider
          ? '独立云端语音服务（${cloud.speechPreset.displayName}）尚未配置 API Key。'
          : '语音识别需配置独立云端语音服务（如 Groq Whisper / 阿里云百炼）或局域网主机。';
    }
    return null;
  }
  final hasHyMt = host.offline.hasInstalledHyMtModel;
  if (!host.offline.nativeSupported && !hasHyMt) {
    if (host.offline.isDesktopPlatform) {
      return '尚未下载本机离线翻译模型（Hy-MT3-1.8B），请前往离线模型管理下载，或改用局域网主机 / 云端 API。';
    }
    return '当前平台未启用本机离线神经翻译，请前往离线模型管理或配置局域网主机 / 云端 API。';
  }
  String normalize(String code) => code.trim().toLowerCase().split(RegExp('[-_]')).first;
  final target = normalize(prefs.targetLanguage);
  final source = normalize(prefs.sourceLanguage);
  if (host.offline.nativeSupported && !hasHyMt) {
    if (host.offline.lastListError != null) return '查询本机 ML Kit 语言包失败：${host.offline.lastListError}';
    final installed = {...host.offline.installedLanguages, 'en'};
    if (target.isNotEmpty && !installed.contains(target)) {
      return '缺少目标语言包（$target），请前往离线模型管理下载后才能译为目标语言。';
    }
    if (source != 'auto' && source.isNotEmpty && !installed.contains(source)) {
      return '缺少直播源语言包（$source），请前往离线模型管理下载。';
    }
  }
  if (prefs.inputSource != TranslationInputSource.existingSubtitleOnly) {
    if (!TranslationOfflineController.supportsLocalAsrForLanguage(prefs.sourceLanguage)) {
      return '当前语言暂不支持本机离线语音识别，请切换为弹幕翻译、已有字幕或云端 Whisper。';
    }
    final bundle = host.offline.resolveInstalledAsrBundle(sourceLanguage: prefs.sourceLanguage);
    if (bundle == null) {
      if (source == 'zh') {
        return '尚未下载中文离线语音模型：请前往离线模型管理下载「X-ASR 480ms」或「Paraformer 中文专精」以识别中文主播说话。';
      }
      if (source == 'ja' || source == 'ko' || source == 'yue') {
        return '尚未下载多语种离线语音模型：请前往离线模型管理下载对应「TinyASR 专项包」或「SenseVoice-Small」以识别日/韩/粤语主播说话。';
      }
      if (const {'th', 'vi', 'id', 'ms', 'tl', 'my', 'km', 'lo', 'hi', 'ar', 'fa', 'ur', 'ta', 'bn'}.contains(source)) {
        return '尚未下载东南亚/东方多语语音模型：请前往离线模型管理下载对应「TinyASR 专项包」或「Dolphin-Small」以识别该语种直播。';
      }
      return '尚未下载离线语音识别模型：请前往离线模型管理下载对应语言包（英文 Peel Listen 1 / 中文 X-ASR / 多语 SenseVoice / TinyASR 专项包）。';
    }
  }
  if (prefs.enabled && host.activeRoomKey.isNotEmpty) {
    final snap = host.snapshot;
    if (snap.state == TranslationRuntimeState.failed) {
      return snap.message.isNotEmpty ? '离线引擎异常：${snap.message}' : '离线语音或翻译引擎运行失败，请查看设置或重试。';
    }
    if (snap.state == TranslationRuntimeState.unavailable &&
        prefs.inputSource != TranslationInputSource.existingSubtitleOnly) {
      if (snap.message.isNotEmpty) return snap.message;
      if (host.audioObservationUnavailable) return '当前直连流协议暂不支持被动音频采集，请切换 FLV/HLS 线路或启用弹幕翻译。';
      if (!host.hasObservableAudioInput) return '正在切换到可采集音频的中继线路以启用离线语音字幕…';
    }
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
    final failed = prefs.enabled && host.snapshot.state == TranslationRuntimeState.failed;
    final needsSetup = prefs.enabled && issue != null;
    final guard = host.activeGuardBanner;
    final state = !prefs.enabled
        ? '已关闭'
        : preempted
        ? '录制让渡'
        : failed
        ? '运行异常'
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
        color: needsSetup || failed ? Theme.of(context).colorScheme.errorContainer : pal.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            children: [
              Icon(AppIcons.settingsHardwareDecoding, color: needsSetup || failed ? pal.red : pal.brand),
              Expanded(child: Text(translationEngineLabel(host), style: Theme.of(context).textTheme.titleSmall)),
              Text(state, style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
          Text(
            !prefs.enabled ? '开启后按当前引擎运行' : issue ?? guard?.message ?? host.latencyMetrics.summary,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (prefs.enabled && issue == null && host.vadFallbackNotice != null)
            Text(
              '语音门控提示：${host.vadFallbackNotice}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          if (needsSetup || failed)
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
