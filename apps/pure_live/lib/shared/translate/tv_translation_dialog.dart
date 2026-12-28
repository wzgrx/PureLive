import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';

/// Opens the single-focus Android TV D-Pad live translation menu modal.
Future<void> showTvTranslationMenuDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (dialogContext) => TvTranslationMenuDialog(onClose: () => Navigator.of(dialogContext).pop()),
);

/// Android TV single-focus (`2px solid #FFFFFF`) D-Pad real-time translation menu.
///
/// Supports Up/Down row focus, Left/Right option cycling, Enter/Select activation,
/// and Back/Esc close without stealing focus from underlying TV layers.
class TvTranslationMenuDialog extends ConsumerStatefulWidget {
  /// Creates a TV translation D-Pad dialog.
  const new({required this.onClose, super.key});

  /// Closes the dialog.
  final VoidCallback onClose;

  @override
  ConsumerState<TvTranslationMenuDialog> createState() => _TvTranslationMenuDialogState();
}

class _TvTranslationMenuDialogState extends ConsumerState<TvTranslationMenuDialog> {
  final List<FocusNode> _nodes = List.generate(7, (i) => FocusNode(debugLabel: 'tv-tr-$i'));
  int _focusedIndex = 0;

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  static String _inputLabel(TranslationInputSource src) => switch (src) {
    TranslationInputSource.autoPreferExisting => '自动（优先已有字幕）',
    TranslationInputSource.existingSubtitleOnly => '仅已有字幕',
    TranslationInputSource.speechOnly => '语音实时识别',
  };

  static String _modeLabel(TranslationMode mode) => switch (mode) {
    TranslationMode.cloudByok => '云端 BYOK',
    TranslationMode.companion => '局域网主机',
    TranslationMode.localOffline => '本机离线',
  };

  static String _displayLabel(TranslationDisplayMode m) => switch (m) {
    TranslationDisplayMode.bilingual => '双语',
    TranslationDisplayMode.targetOnly => '仅译文',
    TranslationDisplayMode.sourceOnly => '仅原文',
  };

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(translationHostProvider);
    final pal = StudioTranslatePalette.of(context, television: true);
    final availableModes = [
      TranslationMode.companion,
      TranslationMode.cloudByok,
      if (host.buildFlavor == TranslationBuildFlavor.pureLiveAi) TranslationMode.localOffline,
    ];
    final langs = translationTargetLanguages.keys.toList();

    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final prefs = host.preferences;
        final offsetMs = prefs.inputSource == TranslationInputSource.speechOnly
            ? prefs.speechOffsetMs
            : prefs.subtitleOffsetMs;

        void cycleInput(int delta) {
          const values = TranslationInputSource.values;
          final idx = (values.indexOf(prefs.inputSource) + delta) % values.length;
          unawaited(host.updatePreferences(prefs.copyWith(inputSource: values[idx < 0 ? idx + values.length : idx])));
        }

        void cycleMode(int delta) {
          final idx = (availableModes.indexOf(prefs.mode) + delta) % availableModes.length;
          unawaited(
            host.updatePreferences(prefs.copyWith(mode: availableModes[idx < 0 ? idx + availableModes.length : idx])),
          );
        }

        void cycleLang(int delta) {
          final idx = (langs.indexOf(prefs.targetLanguage) + delta) % langs.length;
          unawaited(host.updatePreferences(prefs.copyWith(targetLanguage: langs[idx < 0 ? idx + langs.length : idx])));
        }

        void cycleDisplay(int delta) {
          const values = TranslationDisplayMode.values;
          final idx = (values.indexOf(prefs.displayMode) + delta) % values.length;
          unawaited(host.updatePreferences(prefs.copyWith(displayMode: values[idx < 0 ? idx + values.length : idx])));
        }

        return FocusScope(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
              widget.onClose();
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
              final repeat = event is KeyRepeatEvent;
              final delta = key == LogicalKeyboardKey.arrowRight ? 1 : -1;
              switch (_focusedIndex) {
                case 0:
                  if (!repeat) unawaited(host.setEnabled(enabled: !prefs.enabled));
                  return KeyEventResult.handled;
                case 1:
                  if (!repeat) cycleInput(delta);
                  return KeyEventResult.handled;
                case 2:
                  if (!repeat) cycleMode(delta);
                  return KeyEventResult.handled;
                case 3:
                  if (!repeat) cycleLang(delta);
                  return KeyEventResult.handled;
                case 4:
                  if (!repeat) cycleDisplay(delta);
                  return KeyEventResult.handled;
                case 5:
                  unawaited(host.adjustOffsetMs(delta * 100));
                  return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Dialog(
            key: const ValueKey('tv-translation-dialog'),
            backgroundColor: CaptionOverlayColors.tvDialogSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(21),
              side: BorderSide(color: pal.line),
            ),
            insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640, maxHeight: 580),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(AppIcons.localOverlay, size: 24, color: pal.brand),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '实时字幕与翻译',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w600, color: pal.ink),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(10)),
                          child: Text(
                            _modeLabel(prefs.mode),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600, color: pal.brand),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _TvMenuItemRow(
                              key: const ValueKey('tv-tr-row-enabled'),
                              focusNode: _nodes[0],
                              autofocus: true,
                              label: '实时翻译',
                              value: prefs.enabled ? '开启' : '关闭',
                              onFocus: () => setState(() => _focusedIndex = 0),
                              onActivate: () => unawaited(host.setEnabled(enabled: !prefs.enabled)),
                            ),
                            _TvMenuItemRow(
                              key: const ValueKey('tv-tr-row-input'),
                              focusNode: _nodes[1],
                              label: '输入来源',
                              value: '◀ ${_inputLabel(prefs.inputSource)} ▶',
                              onFocus: () => setState(() => _focusedIndex = 1),
                              onActivate: () => cycleInput(1),
                            ),
                            _TvMenuItemRow(
                              key: const ValueKey('tv-tr-row-engine'),
                              focusNode: _nodes[2],
                              label: '推理方式',
                              value: '◀ ${_modeLabel(prefs.mode)} ▶',
                              onFocus: () => setState(() => _focusedIndex = 2),
                              onActivate: () => cycleMode(1),
                            ),
                            _TvMenuItemRow(
                              key: const ValueKey('tv-tr-row-lang'),
                              focusNode: _nodes[3],
                              label: '目标语言',
                              value: '◀ ${translationLanguageLabel(prefs.targetLanguage)} ▶',
                              onFocus: () => setState(() => _focusedIndex = 3),
                              onActivate: () => cycleLang(1),
                            ),
                            _TvMenuItemRow(
                              key: const ValueKey('tv-tr-row-format'),
                              focusNode: _nodes[4],
                              label: '显示方式',
                              value: '◀ ${_displayLabel(prefs.displayMode)} ▶',
                              onFocus: () => setState(() => _focusedIndex = 4),
                              onActivate: () => cycleDisplay(1),
                            ),
                            _TvMenuItemRow(
                              key: const ValueKey('tv-tr-row-offset'),
                              focusNode: _nodes[5],
                              label: '字幕偏移',
                              value: '◀ ${offsetMs >= 0 ? '+' : ''}${(offsetMs / 1000).toStringAsFixed(1)} 秒 ▶',
                              tabular: true,
                              onFocus: () => setState(() => _focusedIndex = 5),
                              onActivate: () => unawaited(host.adjustOffsetMs(100)),
                            ),
                            _TvMenuItemRow(
                              key: const ValueKey('tv-tr-row-companion'),
                              focusNode: _nodes[6],
                              label: '配置局域网翻译主机',
                              value: host.companionHost.isEmpty ? '未配置 >' : '已配置 >',
                              onFocus: () => setState(() => _focusedIndex = 6),
                              onActivate: () => unawaited(showCompanionConfigDialog(context, host)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '电视端建议：2–4 GB 电视首选「局域网主机（接家里电脑/Mac 7B 算力）」或「云端 BYOK」，防内存不足闪退',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.brand),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '上下移动 · 左右切换 · 确定操作 · 返回关闭菜单',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: pal.sub),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TvMenuItemRow extends StatefulWidget {
  const new({
    required this.focusNode,
    required this.label,
    required this.value,
    required this.onFocus,
    required this.onActivate,
    this.autofocus = false,
    this.tabular = false,
    super.key,
  });

  final FocusNode focusNode;
  final String label;
  final String value;
  final VoidCallback onFocus;
  final VoidCallback onActivate;
  final bool autofocus;
  final bool tabular;

  @override
  State<_TvMenuItemRow> createState() => _TvMenuItemRowState();
}

class _TvMenuItemRowState extends State<_TvMenuItemRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context, television: true);
    final active = widget.focusNode.hasPrimaryFocus || _focused;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: active ? pal.soft : pal.canvas,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: active ? OnVideoColors.foreground : OnVideoColors.clear, width: 2),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(13),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            focusNode: widget.focusNode,
            autofocus: widget.autofocus,
            onFocusChange: (hasFocus) {
              setState(() => _focused = hasFocus);
              if (hasFocus) widget.onFocus();
            },
            onTap: widget.onActivate,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        widget.label,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: _focused ? FontWeight.w600 : FontWeight.w400, color: pal.ink),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      flex: 2,
                      child: Text(
                        widget.value,
                        textAlign: TextAlign.end,
                        style: (Theme.of(context).textTheme.titleMedium ?? const TextStyle()).copyWith(
                          fontFeatures: widget.tabular ? const [FontFeature.tabularFigures()] : null,
                          fontWeight: FontWeight.w400,
                          color: _focused ? OnVideoColors.foreground : pal.sub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
