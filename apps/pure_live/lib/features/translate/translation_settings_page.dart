import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_settings_sections.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

/// Secondary settings page for 「实时字幕与翻译」 mounted under Danmaku settings
/// (preserving the canonical 4-group × 12 primary settings entries strictly).
class TranslationSettingsPage extends ConsumerWidget {
  /// Creates the translation settings page.
  const new({this.route, this.onBack, super.key});

  /// Route arguments when opened via GoRouter / SettingsPane.
  final RouteArgs? route;

  /// Optional back callback when embedded in narrow SettingsPane.
  final VoidCallback? onBack;

  static String _modeLabel(TranslationMode mode) => switch (mode) {
    TranslationMode.cloudByok => '云端 BYOK',
    TranslationMode.companion => '局域网 Companion',
    TranslationMode.localOffline => 'PureLive AI 本机离线',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    final pal = StudioTranslatePalette.of(context);
    return Scaffold(
      key: const ValueKey('settings-page-live-translation'),
      appBar: settingsPageAppBar(
        context,
        title: '实时字幕与翻译',
        leading: onBack == null ? null : BackButton(onPressed: onBack),
      ),
      body: ListenableBuilder(
        listenable: host,
        builder: (context, _) {
          final prefs = host.preferences;
          final guard = host.activeGuardBanner;
          final isAiBuild = host.buildFlavor == TranslationBuildFlavor.pureLiveAi;

          return SettingsPageList(
            children: [
              TranslationPreviewBanner(preferences: prefs),
              if (guard != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TranslateGuardBanner(model: guard),
                ),
              SettingsGroup(
                first: true,
                title: '基础与推理模式',
                children: [
                  SwitchListTile(
                    key: const ValueKey('settings-translate-enabled'),
                    title: const Text('启用实时字幕与翻译'),
                    subtitle: Text(prefs.enabled ? '已开启 · 进房后按需运行' : '默认关闭 · 零后台开销、零音频占用'),
                    value: prefs.enabled,
                    onChanged: (v) => unawaited(host.setEnabled(enabled: v)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
                    child: SettingsChoiceChips<TranslationMode>(
                      selected: prefs.mode,
                      options: [
                        const (value: TranslationMode.cloudByok, label: '云端 BYOK', key: ValueKey('mode-cloudByok')),
                        const (value: TranslationMode.companion, label: '局域网主机', key: ValueKey('mode-companion')),
                        if (isAiBuild)
                          const (
                            value: TranslationMode.localOffline,
                            label: '本机离线',
                            key: ValueKey('mode-localOffline'),
                          ),
                      ],
                      onSelected: (mode) => unawaited(host.updatePreferences(prefs.copyWith(mode: mode))),
                    ),
                  ),
                  SettingsLinkRow(
                    key: const ValueKey('settings-translate-target-lang'),
                    icon: AppIcons.allLanguages,
                    title: '默认目标语言',
                    value: translationLanguageLabel(prefs.targetLanguage),
                    onTap: () {
                      final keys = translationTargetLanguages.keys.toList();
                      final next = keys[(keys.indexOf(prefs.targetLanguage) + 1) % keys.length];
                      unawaited(host.updatePreferences(prefs.copyWith(targetLanguage: next)));
                    },
                  ),
                  SwitchListTile(
                    title: const Text('优先使用已有字幕轨'),
                    subtitle: const Text('检测到可用文本字幕轨时免音频识别直译，并隐藏原生字幕防重影'),
                    value: prefs.preferExistingSubtitles,
                    onChanged: (v) => unawaited(host.updatePreferences(prefs.copyWith(preferExistingSubtitles: v))),
                  ),
                ],
              ),
              if (prefs.mode == TranslationMode.cloudByok)
                SettingsGroup(
                  title: '云端服务商 (BYOK)',
                  children: [
                    SettingsLinkRow(
                      key: const ValueKey('settings-translate-cloud-provider'),
                      icon: AppIcons.backup,
                      title: '服务商与模型预设',
                      subtitle: '内置 OpenCode Go (DeepSeek 1214 / Fast) / DeepSeek / Qwen / OpenAI / Gemini / DeepL / 本机 llama-server',
                      value: host.cloudSelection.summary,
                      onTap: () => unawaited(showCloudProviderDialog(context, host)),
                    ),
                    ListTile(
                      key: const ValueKey('settings-translate-latency-metrics'),
                      dense: true,
                      leading: const Icon(AppIcons.settingsHardwareDecoding),
                      title: const Text('实时流式延迟与 0ms 缓存命中'),
                      subtitle: Text(host.latencyMetrics.summary),
                    ),
                    SettingsLinkRow(
                      key: const ValueKey('settings-translate-api-key'),
                      icon: AppIcons.password,
                      title: '本机凭据与端点',
                      subtitle: '仅存本机加密库，永久排除出 WebDAV 与局域网同步',
                      value: host.maskedApiKey,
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
                    SettingsLinkRow(
                      key: const ValueKey('settings-translate-budget'),
                      icon: AppIcons.localCoins,
                      title: '单场 / 每日预算上限',
                      value: '${prefs.sessionBudgetCents}¢ / ${prefs.dailyBudgetCents}¢',
                      onTap: () => unawaited(showBudgetCapDialog(context, host)),
                    ),
                  ],
                ),
              if (prefs.mode == TranslationMode.companion)
                SettingsGroup(
                  title: '局域网翻译主机 (Companion)',
                  children: [
                    SettingsLinkRow(
                      key: const ValueKey('settings-translate-companion-host'),
                      icon: AppIcons.webDavServers,
                      title: '主机地址与配对密钥',
                      subtitle: '支持 GET /v1/health|capabilities|models、POST /v1/translate、WS /v1/speech',
                      value: host.companionHost.isEmpty ? '未配置' : host.companionHost,
                      onTap: () => unawaited(showCompanionConfigDialog(context, host)),
                    ),
                    ListTile(
                      key: const ValueKey('settings-translate-companion-probe'),
                      leading: const Icon(AppIcons.lanAddress),
                      title: const Text('探测局域网主机健康状态'),
                      subtitle: Text(host.connectionSummary),
                      trailing: FilledButton.tonal(
                        onPressed: host.testingConnection ? null : () => unawaited(host.testConnection()),
                        child: Text(host.testingConnection ? '探测中…' : '测速'),
                      ),
                    ),
                  ],
                ),
              SettingsGroup(
                title: 'PureLive AI 离线模型目录（5 项精简）与只读护栏',
                children: [
                  ListTile(
                    leading: const Icon(AppIcons.settingsPlayerKernel),
                    title: Text(isAiBuild ? '当前为 PureLive AI 版（可按需下载）' : '当前为 Standard 零膨胀版（0 ONNX）'),
                    subtitle: const Text(
                      '只读不可关护栏：>= 6GB RAM · ARM64 · <= ${OfflineGuardrailSpec.maxSharedThreads} 线程 · '
                      '内存 400/500 MB · RTF > ${OfflineGuardrailSpec.maxSustainedRtf} (30s) 降级 · 绝不自动切付费云端',
                    ),
                  ),
                  for (final model in OfflineModelCatalog.pureLiveAiModels)
                    ListTile(
                      key: ValueKey('offline-model-${model.modelId}'),
                      dense: true,
                      leading: Icon(
                        model.kind == OfflineModelKind.vad
                            ? AppIcons.roomGain
                            : model.kind == OfflineModelKind.streamingAsr
                            ? AppIcons.audioOnly
                            : AppIcons.settingsLanguage,
                        size: 20,
                        color: pal.brand,
                      ),
                      title: Text(model.displayName),
                      subtitle: Text(
                        '${(model.downloadBytes / (1024 * 1024)).round()} MB · 约 ${(model.estimatedMemoryBytes / (1024 * 1024)).round()} MB RAM · ${model.license}',
                      ),
                      trailing: Text(
                        isAiBuild ? '按需下载' : 'AI 版专属',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                      ),
                    ),
                ],
              ),
              SettingsGroup(
                title: '字幕外观、术语表与隐私隔离',
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '译文字号：${prefs.targetFontSize.round()} sp',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: pal.ink),
                        ),
                        Slider(
                          value: prefs.targetFontSize.clamp(12, 26),
                          min: 12,
                          max: 26,
                          divisions: 14,
                          onChanged: (v) => unawaited(host.updatePreferences(prefs.copyWith(targetFontSize: v))),
                        ),
                        Text(
                          '底衬透明度：${(prefs.scrimOpacity * 100).round()}%',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: pal.ink),
                        ),
                        Slider(
                          value: prefs.scrimOpacity.clamp(0, 0.96),
                          max: 0.96,
                          divisions: 16,
                          onChanged: (v) => unawaited(host.updatePreferences(prefs.copyWith(scrimOpacity: v))),
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('字幕描边阴影'),
                    value: prefs.strokeEnabled,
                    onChanged: (v) => unawaited(host.updatePreferences(prefs.copyWith(strokeEnabled: v))),
                  ),
                  SettingsLinkRow(
                    key: const ValueKey('settings-translate-glossary'),
                    icon: AppIcons.iptvGuide,
                    title: '术语表编辑',
                    subtitle: '支持 房间 > 主播 > 全局 作用域覆盖，可随配置同步',
                    value: '${prefs.glossary.length} 条',
                    onTap: () => unawaited(showGlossaryEditorDialog(context, host)),
                  ),
                  SettingsLinkRow(
                    key: const ValueKey('settings-translate-isolation'),
                    icon: AppIcons.settingsCompatMode,
                    title: 'WebDAV / 局域网 7 类双向隔离说明',
                    subtitle: '5 类本机凭据与模型永久禁同步 · 2 类偏好与术语允许同步',
                    value: _modeLabel(prefs.mode),
                    onTap: () => unawaited(showTranslationIsolationDialog(context)),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
