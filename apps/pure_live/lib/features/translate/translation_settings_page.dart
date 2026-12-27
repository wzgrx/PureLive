import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_section.dart';
import 'package:pure_live/features/translate/translation_offline_section.dart';
import 'package:pure_live/features/translate/translation_settings_sections.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/translate/glossary_manager_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

/// PureLive Studio translation settings page (Sheet 04 & 05 full restoration).
class TranslationSettingsPage extends ConsumerWidget {
  /// Creates the studio, optionally embedded in a settings pane.
  const new({this.route, this.onBack, super.key});

  /// Existing settings route arguments.
  final RouteArgs? route;

  /// Optional navigation callback for a narrow settings pane.
  final VoidCallback? onBack;

  TranslationPreferences _applyPreset(TranslationPreferences prefs, TranslationAppearancePreset preset) =>
      switch (preset) {
        TranslationAppearancePreset.clean => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 15,
          sourceFontSize: 12,
          scrimOpacity: 0.50,
          strokeEnabled: true,
        ),
        TranslationAppearancePreset.cinema => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 17,
          sourceFontSize: 13,
          scrimOpacity: 0.78,
          strokeEnabled: true,
        ),
        TranslationAppearancePreset.highContrast => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 18,
          sourceFontSize: 14,
          scrimOpacity: 0.90,
          strokeEnabled: true,
        ),
        TranslationAppearancePreset.standard => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 15,
          sourceFontSize: 12,
          scrimOpacity: 0.74,
          strokeEnabled: true,
        ),
      };

  String _silenceLabel(SilenceGateLevel level) => switch (level) {
    SilenceGateLevel.standard => '标准（通用直播）',
    SilenceGateLevel.strict => '严格（适合歌回与纯音乐）',
  };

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
          final leftCol = <Widget>[
            TranslationPreviewBanner(preferences: prefs),
            TranslationPlaygroundCard(host: host),
            if (guard != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TranslateGuardBanner(model: guard),
              ),
            _modeGroup(context, host, prefs),
            if (prefs.mode == TranslationMode.localOffline)
              TranslationOfflineSection(host: host)
            else
              TranslationEngineSection(host: host),
          ];
          final rightCol = <Widget>[_appearanceGroup(context, host, prefs)];
          return LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 680;
              if (!wide) {
                return SettingsPageList(children: [...leftCol, ...rightCol]);
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Column(children: leftCol)),
                        const SizedBox(width: 14),
                        Expanded(child: Column(children: rightCol)),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _modeGroup(BuildContext context, TranslationHost host, TranslationPreferences prefs) => SettingsGroup(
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
            LiveSegmentOption(value: TranslationMode.localOffline, label: '本机离线', key: ValueKey('mode-localOffline')),
            LiveSegmentOption(value: TranslationMode.cloudByok, label: '云端 API', key: ValueKey('mode-cloudByok')),
            LiveSegmentOption(value: TranslationMode.companion, label: '局域网主机', key: ValueKey('mode-companion')),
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
  );

  Widget _appearanceGroup(BuildContext context, TranslationHost host, TranslationPreferences prefs) => SettingsGroup(
    title: '03 · 字幕外观、静音门控、术语表与隐私隔离',
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('外观预设', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (preset, label) in const [
                  (TranslationAppearancePreset.clean, '清爽'),
                  (TranslationAppearancePreset.cinema, '影院'),
                  (TranslationAppearancePreset.highContrast, '高对比'),
                  (TranslationAppearancePreset.standard, '默认'),
                ])
                  ChoiceChip(
                    key: ValueKey('preset-${preset.name}'),
                    label: Text(label),
                    selected: prefs.appearancePreset == preset,
                    onSelected: (_) => unawaited(host.updatePreferences(_applyPreset(prefs, preset))),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('译文字号 · ${prefs.targetFontSize.toStringAsFixed(0)} sp', style: Theme.of(context).textTheme.bodyMedium),
            Slider(
              value: prefs.targetFontSize.clamp(12, 26),
              min: 12,
              max: 26,
              divisions: 14,
              onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(targetFontSize: value))),
            ),
            Text('原文字号 · ${prefs.sourceFontSize.toStringAsFixed(0)} sp', style: Theme.of(context).textTheme.bodyMedium),
            Slider(
              value: prefs.sourceFontSize.clamp(10, 22),
              min: 10,
              max: 22,
              divisions: 12,
              onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(sourceFontSize: value))),
            ),
            Text('底衬透明度 · ${(prefs.scrimOpacity * 100).round()}%', style: Theme.of(context).textTheme.bodyMedium),
            Slider(
              value: prefs.scrimOpacity.clamp(0, 1),
              divisions: 20,
              onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(scrimOpacity: value))),
            ),
          ],
        ),
      ),
      SwitchListTile(
        key: const ValueKey('settings-caption-target-on-top'),
        title: const Text('主播字幕译文在上'),
        subtitle: Text(prefs.targetOnTop ? '当前：上方译文 · 下方原文（双语模式）' : '当前：上方原文 · 下方译文（双语模式）'),
        value: prefs.targetOnTop,
        onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(targetOnTop: value))),
      ),
      SwitchListTile(
        key: const ValueKey('settings-chat-target-on-top'),
        title: const Text('弹幕 / 聊天翻译上下翻转（译文在上）'),
        subtitle: Text(prefs.chatTargetOnTop ? '当前：上方译文 · 下方原文（聊天与醒目留言）' : '当前：上方原文 · 下方译文（聊天与醒目留言）'),
        value: prefs.chatTargetOnTop,
        onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(chatTargetOnTop: value))),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Container(
          key: const ValueKey('settings-chat-order-preview'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: prefs.chatTargetOnTop
                ? [
                    Row(
                      children: [
                        Text(
                          'Viewer：',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary),
                        ),
                        const ChatTranslationBadge(),
                        Expanded(child: Text('这波残局操作太秀了！', style: Theme.of(context).textTheme.bodyMedium)),
                      ],
                    ),
                    ChatOriginalNote(
                      child: Text('Insane clutch play right there!', style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ]
                : [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Viewer：',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary),
                          ),
                          TextSpan(
                            text: 'Insane clutch play right there!',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const ChatTranslationNote(text: '这波残局操作太秀了！'),
                  ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Text('零延迟推理档位', style: Theme.of(context).textTheme.bodyMedium),
            LiveSlidingSegmentBar<TranslationLatencyProfile>(
              key: const ValueKey('settings-translate-latency-profile'),
              selected: prefs.latencyProfile,
              options: const [
                LiveSegmentOption(
                  value: TranslationLatencyProfile.ultraLow,
                  label: '极速零延迟',
                  key: ValueKey('settings-latency-ultraLow'),
                ),
                LiveSegmentOption(
                  value: TranslationLatencyProfile.balanced,
                  label: '均衡',
                  key: ValueKey('settings-latency-balanced'),
                ),
                LiveSegmentOption(
                  value: TranslationLatencyProfile.accurate,
                  label: '精准',
                  key: ValueKey('settings-latency-accurate'),
                ),
              ],
              onChanged: (profile) => unawaited(host.updatePreferences(prefs.copyWith(latencyProfile: profile))),
            ),
          ],
        ),
      ),
      SwitchListTile(
        key: const ValueKey('settings-translate-show-hud'),
        title: const Text('直播间顶栏显示实时翻译延迟'),
        subtitle: const Text('观看直播时直观展示译文延迟 (ms)，点击徽章即可实时调节'),
        value: prefs.showLatencyHud,
        onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(showLatencyHud: value))),
      ),
      SwitchListTile(
        title: const Text('字幕描边阴影'),
        value: prefs.strokeEnabled,
        onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(strokeEnabled: value))),
      ),
      SwitchListTile(
        key: const ValueKey('settings-translate-letterbox'),
        title: const Text('宽屏优先放下方黑边区'),
        subtitle: const Text('iPad 与桌面横屏存在上下黑边时，优先把字幕放进底部黑边不遮画面'),
        value: prefs.preferLetterboxBottom,
        onChanged: (value) => unawaited(host.updatePreferences(prefs.copyWith(preferLetterboxBottom: value))),
      ),
      SettingsLinkRow(
        key: const ValueKey('settings-translate-silence-gate'),
        icon: AppIcons.audioOnly,
        title: '静音幻觉门控',
        subtitle: '防止歌回或纯音乐期间模型误编台词',
        value: _silenceLabel(prefs.silenceGateLevel),
        onTap: () => unawaited(
          host.updatePreferences(
            prefs.copyWith(
              silenceGateLevel: prefs.silenceGateLevel == SilenceGateLevel.standard
                  ? SilenceGateLevel.strict
                  : SilenceGateLevel.standard,
            ),
          ),
        ),
      ),
      SettingsLinkRow(
        key: const ValueKey('settings-translate-glossary'),
        icon: AppIcons.iptvGuide,
        title: '分房间术语表',
        subtitle: '当前房间 > 主播级 > 全局 · 支持批量 JSON 导入导出',
        value: '${prefs.glossary.length} 条',
        onTap: () => unawaited(showGlossaryManagerSheet(context, host)),
      ),
      SettingsLinkRow(
        key: const ValueKey('settings-translate-isolation'),
        icon: AppIcons.password,
        title: 'WebDAV / 局域网隐私隔离',
        subtitle: '7 类双向规则 · 5 类凭据与模型留在本机，偏好与术语可同步',
        value: '查看规则',
        onTap: () => unawaited(showTranslationIsolationDialog(context)),
      ),
    ],
  );
}
