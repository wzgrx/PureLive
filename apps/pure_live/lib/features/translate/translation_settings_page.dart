import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_section.dart';
import 'package:pure_live/features/translate/translation_offline_section.dart';
import 'package:pure_live/features/translate/translation_settings_sections.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

/// Translation studio mounted under the existing secondary settings route.
class TranslationSettingsPage extends ConsumerWidget {
  /// Creates the studio, optionally embedded in a settings pane.
  const new({this.route, this.onBack, super.key});

  /// Existing settings route arguments.
  final RouteArgs? route;

  /// Optional navigation callback for a narrow settings pane.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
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
          return SettingsPageList(
            children: [
              TranslationPreviewBanner(preferences: prefs),
              TranslationPlaygroundCard(host: host),
              if (guard != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TranslateGuardBanner(model: guard),
                ),
              SettingsGroup(
                first: true,
                title: '01 · 基础与推理模式',
                children: [
                  SwitchListTile(
                    key: const ValueKey('settings-translate-enabled'),
                    title: const Text('启用实时字幕与翻译'),
                    subtitle: Text(prefs.enabled ? '已开启 · 进房后按需运行' : '默认关闭 · 零后台开销、零音频占用'),
                    value: prefs.enabled,
                    onChanged: (value) => unawaited(host.setEnabled(enabled: value)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: LiveSlidingSegmentBar<TranslationMode>(
                      selected: prefs.mode,
                      options: const [
                        LiveSegmentOption(
                          value: TranslationMode.localOffline,
                          label: '本机离线',
                          key: ValueKey('mode-localOffline'),
                        ),
                        LiveSegmentOption(
                          value: TranslationMode.cloudByok,
                          label: '云端 API',
                          key: ValueKey('mode-cloudByok'),
                        ),
                        LiveSegmentOption(
                          value: TranslationMode.companion,
                          label: '局域网主机',
                          key: ValueKey('mode-companion'),
                        ),
                      ],
                      onChanged: (mode) => unawaited(host.updatePreferences(host.preferences.copyWith(mode: mode))),
                    ),
                  ),
                  SettingsLinkRow(
                    icon: AppIcons.settingsLanguage,
                    title: '源语言',
                    value: prefs.sourceLanguage == 'auto' ? '自动识别' : translationLanguageLabel(prefs.sourceLanguage),
                    onTap: () => unawaited(showTranslationLanguagePicker(context, host, source: true)),
                  ),
                  SettingsLinkRow(
                    key: const ValueKey('settings-translate-target-lang'),
                    icon: AppIcons.allLanguages,
                    title: '目标语言',
                    value: translationLanguageLabel(prefs.targetLanguage),
                    onTap: () => unawaited(showTranslationLanguagePicker(context, host)),
                  ),
                  SwitchListTile(
                    title: const Text('优先使用已有字幕轨'),
                    subtitle: const Text('有 CC 字幕时直接翻译，节省语音识别开销并避免字幕重影'),
                    value: prefs.preferExistingSubtitles,
                    onChanged: (value) =>
                        unawaited(host.updatePreferences(host.preferences.copyWith(preferExistingSubtitles: value))),
                  ),
                ],
              ),
              if (prefs.mode == TranslationMode.localOffline)
                TranslationOfflineSection(host: host)
              else
                TranslationEngineSection(host: host),
              SettingsGroup(
                title: '03 · 字幕外观、术语表与隐私隔离',
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '译文字号 · ${prefs.targetFontSize.round()} sp',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Slider(
                          value: prefs.targetFontSize.clamp(12, 26),
                          min: 12,
                          max: 26,
                          divisions: 14,
                          onChanged: (value) =>
                              unawaited(host.updatePreferences(host.preferences.copyWith(targetFontSize: value))),
                        ),
                        Text(
                          '底衬透明度 · ${(prefs.scrimOpacity * 100).round()}%',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Slider(
                          value: prefs.scrimOpacity.clamp(0, 0.96),
                          max: 0.96,
                          divisions: 16,
                          onChanged: (value) =>
                              unawaited(host.updatePreferences(host.preferences.copyWith(scrimOpacity: value))),
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('字幕描边阴影'),
                    value: prefs.strokeEnabled,
                    onChanged: (value) =>
                        unawaited(host.updatePreferences(host.preferences.copyWith(strokeEnabled: value))),
                  ),
                  SettingsLinkRow(
                    key: const ValueKey('settings-translate-glossary'),
                    icon: AppIcons.iptvGuide,
                    title: '术语表编辑',
                    subtitle: '房间 > 主播 > 全局 · 专有名词与梗词随偏好同步',
                    value: '${prefs.glossary.length} 条',
                    onTap: () => unawaited(showGlossaryEditorDialog(context, host)),
                  ),
                  SettingsLinkRow(
                    key: const ValueKey('settings-translate-isolation'),
                    icon: AppIcons.settingsCompatMode,
                    title: 'WebDAV / 局域网隐私隔离',
                    subtitle: '7 类双向规则 · 5 类凭据与模型留在本机，偏好与术语可同步',
                    value: '查看规则',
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
