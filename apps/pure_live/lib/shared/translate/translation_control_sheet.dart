import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';
import 'package:pure_live/shared/translate/transcript_drawer_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

export 'package:pure_live/shared/translate/transcript_drawer_sheet.dart';

/// Opens the controls inside the live room's existing single fluid sheet shell.
Future<void> showTranslationControlSheet(BuildContext context, {bool locked = false}) => showLiveFluidSheet<void>(
  context,
  title: '实时字幕与翻译',
  scrollableBody: false,
  forcedDark: Theme.of(context).brightness == Brightness.dark,
  body: (sheetContext) => TranslationControlSheet(
    locked: locked,
    onClose: () => Navigator.of(sheetContext).maybePop(),
    onOpenTranscript: () {
      Navigator.of(sheetContext).maybePop();
      unawaited(showTranscriptDrawerSheet(context));
    },
    onOpenSettings: () {
      Navigator.of(sheetContext).maybePop();
      unawaited(openSettingsDestination<void>(context, RoutePath.kLiveTranslation));
    },
  ),
);

/// Live engine status, explicit input choices, caption appearance and chat controls.
class TranslationControlSheet extends ConsumerWidget {
  /// Creates the controls, with navigation supplied by the existing room shell.
  const new({
    required this.onClose,
    required this.onOpenTranscript,
    required this.onOpenSettings,
    this.locked = false,
    super.key,
  });

  /// Whether the player screen lock is engaged.
  final bool locked;

  /// Closes the controls after entering caption position editing.
  final VoidCallback onClose;

  /// Opens the transcript drawer.
  final VoidCallback onOpenTranscript;

  /// Opens full settings and model downloads.
  final VoidCallback onOpenSettings;

  /// Formats the active millisecond offset as signed seconds.
  static String formatOffsetSeconds(int ms) => '${ms >= 0 ? '+' : ''}${(ms / 1000).toStringAsFixed(1)} 秒';

  static String _inputLabel(TranslationInputSource source) => switch (source) {
    TranslationInputSource.autoPreferExisting => '自动（优先已有字幕）',
    TranslationInputSource.existingSubtitleOnly => '仅已有字幕',
    TranslationInputSource.speechOnly => '语音实时识别',
  };

  Future<void> _chooseInput(BuildContext context, TranslationHost host) async {
    final choice = await showLiveFluidSheet<TranslationInputSource>(
      context,
      title: '输入来源',
      body: (sheetContext) => ListenableBuilder(
        listenable: host,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final source in TranslationInputSource.values)
              ListTile(
                title: Text(_inputLabel(source)),
                selected: source == host.preferences.inputSource,
                trailing: source == host.preferences.inputSource ? const Icon(AppIcons.selected) : null,
                onTap: () => Navigator.of(sheetContext).pop(source),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    await host.updatePreferences(host.preferences.copyWith(inputSource: choice));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final prefs = host.preferences;
        final speech = prefs.inputSource == TranslationInputSource.speechOnly;
        final offset = speech ? prefs.speechOffsetMs : prefs.subtitleOffsetMs;
        final guard = host.activeGuardBanner;
        return SingleChildScrollView(
          key: const ValueKey('translation-control-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TranslationEngineStatusStrip(host: host, onOpenSettings: onOpenSettings),
              if (guard != null) TranslateGuardBanner(model: guard, onAction: onOpenSettings),
              _group(context, [
                SwitchListTile(
                  key: const ValueKey('translate-master-switch'),
                  title: const Text('实时翻译'),
                  subtitle: Text(prefs.enabled ? '字幕与聊天按需翻译' : '关闭时零音频订阅、零后台负载'),
                  value: prefs.enabled,
                  onChanged: (value) => unawaited(host.setEnabled(enabled: value)),
                ),
                _link(
                  icon: AppIcons.switchLine,
                  title: '输入来源',
                  value: _inputLabel(prefs.inputSource),
                  onTap: () => unawaited(_chooseInput(context, host)),
                ),
                _link(
                  icon: AppIcons.allLanguages,
                  title: '目标语言',
                  value: translationLanguageLabel(prefs.targetLanguage),
                  onTap: () => unawaited(showTranslationLanguagePicker(context, host)),
                ),
              ]),
              _group(context, [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Text('显示方式', style: Theme.of(context).textTheme.titleSmall),
                      LiveSlidingSegmentBar<TranslationDisplayMode>(
                        selected: prefs.displayMode,
                        options: [
                          for (final opt in const [
                            (TranslationDisplayMode.bilingual, '双语'),
                            (TranslationDisplayMode.targetOnly, '仅译文'),
                            (TranslationDisplayMode.sourceOnly, '仅原文'),
                          ])
                            LiveSegmentOption(value: opt.$1, label: opt.$2, key: ValueKey('format-${opt.$1.name}')),
                        ],
                        onChanged: (mode) =>
                            unawaited(host.updatePreferences(host.preferences.copyWith(displayMode: mode))),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(speech ? '语音字幕偏移' : '文字字幕偏移', style: Theme.of(context).textTheme.titleSmall),
                          ),
                          TextButton(
                            key: const ValueKey('offset-reset'),
                            onPressed: offset == 0 ? null : () => unawaited(host.resetOffset()),
                            child: const Text('重置'),
                          ),
                        ],
                      ),
                      Text('范围 -3.0s ~ +3.0s · 步进 0.1s', style: Theme.of(context).textTheme.bodySmall),
                      Row(
                        children: [
                          FilledButton.tonal(
                            key: const ValueKey('offset-minus'),
                            onPressed: offset <= -3000 ? null : () => unawaited(host.adjustOffsetMs(-100)),
                            child: const Text('-0.1s'),
                          ),
                          Expanded(
                            child: Text(
                              formatOffsetSeconds(offset),
                              key: const ValueKey('offset-value'),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          FilledButton.tonal(
                            key: const ValueKey('offset-plus'),
                            onPressed: offset >= 3000 ? null : () => unawaited(host.adjustOffsetMs(100)),
                            child: const Text('+0.1s'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _link(
                  icon: AppIcons.dragHandle,
                  title: '调整字幕位置',
                  value: locked ? '已锁屏' : '进入拖拽',
                  onTap: locked || !prefs.enabled
                      ? null
                      : () {
                          host.setPositionEditing(editing: true);
                          onClose();
                        },
                ),
              ]),
              _group(context, [
                SwitchListTile(
                  key: const ValueKey('translate-sc-switch'),
                  title: const Text('翻译醒目留言'),
                  subtitle: const Text('优先翻译 SC，保留原文并显示译文附注'),
                  value: prefs.translateSuperChat,
                  onChanged: (value) =>
                      unawaited(host.updatePreferences(host.preferences.copyWith(translateSuperChat: value))),
                ),
                SwitchListTile(
                  key: const ValueKey('translate-chat-switch'),
                  title: const Text('翻译可见聊天'),
                  subtitle: const Text('仅翻译聊天区可见消息，保持飘屏弹幕原样'),
                  value: prefs.translateVisibleChat,
                  onChanged: (value) =>
                      unawaited(host.updatePreferences(host.preferences.copyWith(translateVisibleChat: value))),
                ),
              ]),
              _group(context, [
                _link(
                  icon: AppIcons.logFile,
                  title: '字幕记录',
                  value: '已记录 ${host.transcriptEntries.length} 条',
                  onTap: onOpenTranscript,
                ),
                _link(
                  icon: AppIcons.settings,
                  title: '完整翻译设置',
                  value: translationEngineLabel(host),
                  onTap: onOpenSettings,
                ),
              ]),
            ],
          ),
        );
      },
    );
  }

  Widget _group(BuildContext context, List<Widget> children) => Material(
    color: LiveColorTokens.of(context).surface2,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );

  Widget _link({required IconData icon, required String title, required String value, VoidCallback? onTap}) => ListTile(
    enabled: onTap != null,
    leading: Icon(icon, size: 20),
    title: Text(title),
    subtitle: Text(value),
    trailing: const Icon(AppIcons.forward, size: 18),
    onTap: onTap,
  );
}
