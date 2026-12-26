import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';
import 'package:pure_live/shared/translate/transcript_drawer_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

export 'package:pure_live/shared/translate/transcript_drawer_sheet.dart';

/// Opens the live translation control drawer inside PureLive's half-screen fluid sheet.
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

/// Live room control drawer for master switch, input source, target language,
/// display mode, `-3s ~ +3s` time offset, drag positioning, and chat/SC toggles.
class TranslationControlSheet extends ConsumerWidget {
  /// Creates a live translation control sheet.
  const new({
    required this.onClose,
    required this.onOpenTranscript,
    required this.onOpenSettings,
    this.locked = false,
    super.key,
  });

  /// Whether the player screen lock is engaged.
  final bool locked;

  /// Closes this drawer.
  final VoidCallback onClose;

  /// Opens the transcript drawer.
  final VoidCallback onOpenTranscript;

  /// Opens full translation settings.
  final VoidCallback onOpenSettings;

  /// Formats millisecond offset as signed seconds (`+0.3 秒`).
  static String formatOffsetSeconds(int ms) => '${ms >= 0 ? '+' : ''}${(ms / 1000).toStringAsFixed(1)} 秒';

  static String _inputLabel(TranslationInputSource source) => switch (source) {
    TranslationInputSource.autoPreferExisting => '自动（优先已有字幕）',
    TranslationInputSource.existingSubtitleOnly => '仅已有字幕',
    TranslationInputSource.speechOnly => '语音实时识别',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    final pal = StudioTranslatePalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final prefs = host.preferences;
        final isSpeechDomain = prefs.inputSource == TranslationInputSource.speechOnly;
        final offsetMs = isSpeechDomain ? prefs.speechOffsetMs : prefs.subtitleOffsetMs;
        final guard = host.activeGuardBanner;

        return SingleChildScrollView(
          key: const ValueKey('translation-control-sheet'),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              if (guard != null) TranslateGuardBanner(model: guard, onAction: onOpenSettings),
              _card(pal, [
                SwitchListTile(
                  key: const ValueKey('translate-master-switch'),
                  title: Text(
                    '实时翻译',
                    style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: pal.ink),
                  ),
                  subtitle: Text(
                    prefs.enabled ? '会话已开启 · 可控制字幕与聊天附注' : '默认关闭 · 零音频订阅、零外发、零负载',
                    style: textTheme.bodySmall?.copyWith(color: pal.sub),
                  ),
                  value: prefs.enabled,
                  onChanged: (v) => unawaited(host.setEnabled(enabled: v)),
                ),
                _navRow(
                  pal,
                  textTheme,
                  icon: AppIcons.switchLine,
                  title: '输入来源',
                  trailing: _inputLabel(prefs.inputSource),
                  onTap: () {
                    const values = TranslationInputSource.values;
                    final next = values[(values.indexOf(prefs.inputSource) + 1) % values.length];
                    unawaited(host.updatePreferences(prefs.copyWith(inputSource: next)));
                  },
                ),
                _navRow(
                  pal,
                  textTheme,
                  icon: AppIcons.allLanguages,
                  title: '目标语言',
                  trailing: translationLanguageLabel(prefs.targetLanguage),
                  onTap: () {
                    final keys = translationTargetLanguages.keys.toList();
                    final next = keys[(keys.indexOf(prefs.targetLanguage) + 1) % keys.length];
                    unawaited(host.updatePreferences(prefs.copyWith(targetLanguage: next)));
                  },
                ),
              ]),
              _card(pal, [
                _displayModePicker(pal, textTheme, host, prefs),
                _offsetControls(pal, textTheme, host, offsetMs),
                _navRow(
                  pal,
                  textTheme,
                  icon: AppIcons.dragHandle,
                  title: '调整字幕位置',
                  trailing: locked ? '已锁屏' : '进入拖拽',
                  disabled: locked || !prefs.enabled,
                  onTap: () {
                    host.setPositionEditing(editing: true);
                    onClose();
                  },
                ),
              ]),
              _card(pal, [
                SwitchListTile(
                  key: const ValueKey('translate-sc-switch'),
                  title: Text('翻译醒目留言', style: textTheme.bodyLarge?.copyWith(color: pal.ink)),
                  subtitle: Text('优先翻译 SC，只读附注不改写原弹幕', style: textTheme.bodySmall?.copyWith(color: pal.sub)),
                  value: prefs.translateSuperChat,
                  onChanged: (v) => unawaited(host.updatePreferences(prefs.copyWith(translateSuperChat: v))),
                ),
                SwitchListTile(
                  key: const ValueKey('translate-chat-switch'),
                  title: Text('翻译可见聊天', style: textTheme.bodyLarge?.copyWith(color: pal.ink)),
                  subtitle: Text('仅微批翻译聊天区可见消息，不改动飘屏弹幕', style: textTheme.bodySmall?.copyWith(color: pal.sub)),
                  value: prefs.translateVisibleChat,
                  onChanged: (v) => unawaited(host.updatePreferences(prefs.copyWith(translateVisibleChat: v))),
                ),
              ]),
              _card(pal, [
                _navRow(
                  pal,
                  textTheme,
                  icon: AppIcons.logFile,
                  title: '字幕记录',
                  trailing: '已记录 ${host.transcriptEntries.length} 条',
                  onTap: onOpenTranscript,
                ),
                _navRow(
                  pal,
                  textTheme,
                  icon: AppIcons.settings,
                  title: '完整翻译设置',
                  trailing: host.cloudSelection.summary,
                  onTap: onOpenSettings,
                ),
              ]),
            ],
          ),
        );
      },
    );
  }

  Widget _displayModePicker(
    StudioTranslatePalette pal,
    TextTheme textTheme,
    TranslationHost host,
    TranslationPreferences prefs,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(
          '显示方式',
          style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: pal.ink),
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: pal.bar, borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                for (final opt in const [
                  (TranslationDisplayMode.bilingual, '双语'),
                  (TranslationDisplayMode.targetOnly, '仅译文'),
                  (TranslationDisplayMode.sourceOnly, '仅原文'),
                ])
                  Expanded(
                    child: InkWell(
                      key: ValueKey('format-${opt.$1.name}'),
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => unawaited(host.updatePreferences(prefs.copyWith(displayMode: opt.$1))),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: prefs.displayMode == opt.$1 ? pal.soft : OnVideoColors.clear,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          opt.$2,
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: prefs.displayMode == opt.$1 ? FontWeight.w600 : FontWeight.w400,
                            color: prefs.displayMode == opt.$1 ? pal.brand : pal.dim,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _offsetControls(StudioTranslatePalette pal, TextTheme textTheme, TranslationHost host, int offsetMs) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '字幕偏移',
                        style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: pal.ink),
                      ),
                      Text('范围 -3.0s ~ +3.0s，步进 0.1s', style: textTheme.bodySmall?.copyWith(color: pal.sub)),
                    ],
                  ),
                ),
                if (offsetMs != 0)
                  TextButton(
                    key: const ValueKey('offset-reset'),
                    onPressed: () => unawaited(host.resetOffset()),
                    child: const Text('重置'),
                  ),
              ],
            ),
            Row(
              children: [
                _stepBtn(
                  pal,
                  textTheme,
                  key: const ValueKey('offset-minus'),
                  label: '-0.1s',
                  onTap: offsetMs <= -3000 ? null : () => unawaited(host.adjustOffsetMs(-100)),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      formatOffsetSeconds(offsetMs),
                      key: const ValueKey('offset-value'),
                      style: (textTheme.bodyLarge ?? const TextStyle()).tabular.copyWith(
                        fontWeight: FontWeight.w600,
                        color: pal.brand,
                      ),
                    ),
                  ),
                ),
                _stepBtn(
                  pal,
                  textTheme,
                  key: const ValueKey('offset-plus'),
                  label: '+0.1s',
                  onTap: offsetMs >= 3000 ? null : () => unawaited(host.adjustOffsetMs(100)),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _card(StudioTranslatePalette pal, List<Widget> children) => Material(
    color: pal.canvas,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: pal.line.withValues(alpha: 0.55)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 1, indent: 14, endIndent: 14, color: pal.line.withValues(alpha: 0.7)),
          children[i],
        ],
      ],
    ),
  );

  Widget _navRow(
    StudioTranslatePalette pal,
    TextTheme textTheme, {
    required IconData icon,
    required String title,
    required String trailing,
    VoidCallback? onTap,
    bool disabled = false,
  }) => InkWell(
    onTap: disabled ? null : onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: disabled ? pal.sub : pal.brand),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title, style: textTheme.bodyLarge?.copyWith(color: disabled ? pal.sub : pal.ink)),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              trailing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: textTheme.bodySmall?.copyWith(color: disabled ? pal.sub : pal.brand, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 4),
          Icon(AppIcons.forward, size: 18, color: disabled ? pal.line : pal.sub),
        ],
      ),
    ),
  );

  Widget _stepBtn(
    StudioTranslatePalette pal,
    TextTheme textTheme, {
    required Key key,
    required String label,
    VoidCallback? onTap,
  }) => Material(
    color: pal.bar,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 64, minHeight: 40),
        child: Center(
          child: Text(
            label,
            style: (textTheme.bodyMedium ?? const TextStyle()).tabular.copyWith(
              fontWeight: FontWeight.w600,
              color: onTap == null ? pal.sub.withValues(alpha: 0.45) : pal.ink,
            ),
          ),
        ),
      ),
    ),
  );
}
