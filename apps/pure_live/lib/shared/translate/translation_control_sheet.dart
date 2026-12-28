import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/panels/room_panel.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';
import 'package:pure_live/shared/translate/glossary_manager_sheet.dart';
import 'package:pure_live/shared/translate/transcript_drawer_sheet.dart';
import 'package:pure_live/shared/translate/translation_display_zones_card.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

export 'package:pure_live/shared/translate/transcript_drawer_sheet.dart';

/// Opens the real-time subtitle & translation controls inside PureLive's
/// unified [RoomPanelScope] (beneath the video in portrait, right sidebar in
/// landscape/wide, identical to Danmaku settings), falling back to
/// [showRoomPanelSheet] only outside a live room.
Future<void> showTranslationControlSheet(BuildContext context, {bool locked = false}) {
  final panels = RoomPanelScope.maybeOf(context);
  if (panels != null) {
    if (panels.value == RoomPanelKind.translation) {
      panels.close();
    } else {
      panels.open(RoomPanelKind.translation);
    }
    return Future<void>.value();
  }
  return showRoomPanelSheet(
    context,
    builder: (sheetContext, close) => RoomTranslationPanel(
      locked: locked,
      onClose: close,
      dragToClose: MediaQuery.sizeOf(sheetContext).width < sidePanelBreakpoint,
    ),
  );
}

/// Unified [RoomSidePanel] wrapper for [TranslationControlSheet].
class RoomTranslationPanel extends StatelessWidget {
  /// Creates the unified room translation panel.
  const new({required this.onClose, this.locked = false, this.dragToClose = false, super.key});

  /// Closes the panel.
  final VoidCallback onClose;

  /// Whether the player screen lock is engaged.
  final bool locked;

  /// A downward drag on the header closes the panel (portrait).
  final bool dragToClose;

  @override
  Widget build(BuildContext context) {
    final panels = RoomPanelScope.maybeOf(context);
    return RoomSidePanel(
      key: const ValueKey('live-play-translation-panel'),
      title: '实时字幕与翻译',
      onClose: onClose,
      dragToClose: dragToClose,
      actions: [
        PanelLink(
          text: '完整设置',
          onPressed: () {
            onClose();
            unawaited(openSettingsDestination<void>(context, RoutePath.kLiveTranslation));
          },
        ),
      ],
      child: TranslationControlSheet(
        locked: locked,
        onClose: onClose,
        onOpenTranscript: () {
          if (panels != null) {
            panels.open(RoomPanelKind.transcript);
          } else {
            onClose();
            unawaited(showTranscriptDrawerSheet(context));
          }
        },
        onOpenGlossary: () {
          if (panels != null) {
            panels.open(RoomPanelKind.glossary);
          } else {
            onClose();
            unawaited(showGlossaryManagerSheet(context));
          }
        },
        onOpenSettings: () {
          onClose();
          unawaited(openSettingsDestination<void>(context, RoutePath.kLiveTranslation));
        },
      ),
    );
  }
}

/// Live engine status, explicit input choices, caption appearance and chat controls.
class TranslationControlSheet extends ConsumerWidget {
  /// Creates the controls, with navigation supplied by the existing room shell.
  const new({
    required this.onClose,
    required this.onOpenTranscript,
    required this.onOpenSettings,
    this.onOpenGlossary,
    this.locked = false,
    super.key,
  });

  /// Whether the player screen lock is engaged.
  final bool locked;

  /// Closes the controls after entering caption position editing.
  final VoidCallback onClose;

  /// Opens the transcript drawer.
  final VoidCallback onOpenTranscript;

  /// Opens the glossary & slang manager.
  final VoidCallback? onOpenGlossary;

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
              _telemetryStrip(context, host),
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
              TranslationDisplayZonesCard(
                keyPrefix: 'room',
                compact: true,
                preferences: prefs,
                onChanged: (next) => unawaited(host.updatePreferences(next)),
              ),
              _group(context, [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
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
                      Text(
                        speech && offset < 0
                            ? '范围 -3.0s ~ +3.0s · 纯实时语音无法早于识别结果生成时刻显示'
                            : '范围 -3.0s ~ +3.0s · +0.1s 晚显示 / -0.1s 早显示',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 4,
                    children: [
                      Text(
                        '快捷字号 · ${prefs.targetFontSize.round()} sp · 底衬 ${(prefs.scrimOpacity * 100).round()}%',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Slider(
                        value: prefs.targetFontSize.clamp(12, 32),
                        min: 12,
                        max: 32,
                        divisions: 20,
                        onChanged: (v) =>
                            unawaited(host.updatePreferences(host.preferences.copyWith(targetFontSize: v))),
                      ),
                      Slider(
                        value: prefs.scrimOpacity.clamp(0, 1),
                        divisions: 20,
                        onChanged: (v) => unawaited(host.updatePreferences(host.preferences.copyWith(scrimOpacity: v))),
                      ),
                    ],
                  ),
                ),
                SwitchListTile(
                  key: const ValueKey('room-caption-glow-switch'),
                  title: const Text('字幕发光效果'),
                  subtitle: Text(prefs.glowEnabled ? '已开启光晕 · 可在完整设置调颜色与字体' : '开启霓虹 / 柔光轮廓'),
                  value: prefs.glowEnabled,
                  onChanged: (v) => unawaited(host.updatePreferences(host.preferences.copyWith(glowEnabled: v))),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      Text('延迟优化档位', style: Theme.of(context).textTheme.titleSmall),
                      LiveSlidingSegmentBar<TranslationLatencyProfile>(
                        key: const ValueKey('room-translate-latency-profile'),
                        selected: prefs.latencyProfile,
                        options: const [
                          LiveSegmentOption(
                            value: TranslationLatencyProfile.ultraLow,
                            label: '极速零延迟',
                            key: ValueKey('room-latency-ultraLow'),
                          ),
                          LiveSegmentOption(
                            value: TranslationLatencyProfile.balanced,
                            label: '均衡',
                            key: ValueKey('room-latency-balanced'),
                          ),
                          LiveSegmentOption(
                            value: TranslationLatencyProfile.accurate,
                            label: '精准',
                            key: ValueKey('room-latency-accurate'),
                          ),
                        ],
                        onChanged: (profile) =>
                            unawaited(host.updatePreferences(host.preferences.copyWith(latencyProfile: profile))),
                      ),
                      Text(switch (prefs.latencyProfile) {
                        TranslationLatencyProfile.ultraLow => '离线 0ms 微任务直出 · 推测式增量译文 · 智能高语速自然断句',
                        TranslationLatencyProfile.balanced => '35ms 离线合批 · 350ms 稳定预览 · 均衡自然断句',
                        TranslationLatencyProfile.accurate => '更长上下文缓冲 · 1.10s 完整整句断句',
                      }, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                SwitchListTile(
                  key: const ValueKey('room-translate-show-hud'),
                  title: const Text('画质旁显示翻译延迟小图标'),
                  subtitle: const Text('在播放器画质切换旁实时展示译文延迟 (ms)，点击可快速调节'),
                  value: prefs.showLatencyHud,
                  onChanged: (value) =>
                      unawaited(host.updatePreferences(host.preferences.copyWith(showLatencyHud: value))),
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
                  icon: AppIcons.iptvGuide,
                  title: '分房间术语表与黑话词库',
                  value: '自定义 ${prefs.glossary.length} 条 · 内置弹幕黑话已启',
                  onTap: () {
                    if (onOpenGlossary case final open?) {
                      open();
                    } else {
                      onClose();
                      unawaited(showGlossaryManagerSheet(context, host));
                    }
                  },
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

  Widget _telemetryStrip(BuildContext context, TranslationHost host) {
    final cs = Theme.of(context).colorScheme;
    final lastMs = host.lastTranslateLatencyMs;
    final avgMs = host.avgTranslateLatencyMs;
    final asrMs = host.lastAsrDecodeMs;
    final hitPct = host.fastPathHitRatePercent;
    final badgeColor = lastMs == null
        ? cs.primary
        : (lastMs <= 120 ? cs.primary : (lastMs <= 450 ? cs.tertiary : cs.error));
    return Container(
      key: const ValueKey('room-translate-telemetry-strip'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '当前 ${host.activeLatencyBadgeText}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: badgeColor,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '均 ${avgMs == null ? '--' : '${avgMs}ms'} · 语音 ${asrMs == null ? '--' : '${asrMs}ms'} · 快路径 $hitPct%',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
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
