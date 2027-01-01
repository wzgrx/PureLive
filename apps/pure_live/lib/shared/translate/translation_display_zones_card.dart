import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Crystal-clear 4-Zone Independent Display Controls shared between
/// `TranslationSettingsPage` and `TranslationControlSheet` (Live Room Sheet).
///
/// Clearly separates:
/// - **Portrait Layout**
///   1. Portrait · Streamer Speech Caption Zone (inside video)
///   2. Portrait · Bottom Chat & SuperChat List Zone (below video)
/// - **Landscape Fullscreen Layout**
///   3. Landscape · Top Flying Danmaku Zone (scrolling over video top)
///   4. Landscape · Bottom Streamer Speech Caption Zone (video bottom)
///
/// Every zone independently supports:
/// - 3 display states: `仅原文` (`sourceOnly`) / `仅译文` (`targetOnly`) / `双语` (`bilingual`)
/// - Independent bilingual stacking order (`译文在上 · 原文在下` vs `原文在上 · 译文在下`)
class TranslationDisplayZonesCard extends StatelessWidget {
  /// Creates the 4-zone display matrix.
  const new({
    required this.preferences,
    required this.onChanged,
    this.onOrientationFocused,
    this.keyPrefix = 'zone',
    this.compact = false,
    super.key,
  });

  /// Active translation preferences.
  final TranslationPreferences preferences;

  /// Persists updated preferences.
  final ValueChanged<TranslationPreferences> onChanged;

  /// Optional callback notifying the pinned live preview to switch between portrait (`false`)
  /// and landscape (`true`) when the user edits a zone in that orientation.
  final ValueChanged<bool>? onOrientationFocused;

  /// Prefix for deterministic test keys (`'room'` in live room sheet, `'settings'` in settings).
  final String keyPrefix;

  /// Compact padding for narrow live-room side/bottom panels.
  final bool compact;

  static String _stateSummary(TranslationDisplayMode mode, {required bool targetOnTop}) => switch (mode) {
    TranslationDisplayMode.sourceOnly => '仅原文',
    TranslationDisplayMode.targetOnly => '仅译文',
    TranslationDisplayMode.bilingual => targetOnTop ? '双语 · 译在上' : '双语 · 原在上',
  };

  void _emit(TranslationPreferences next, {required bool landscape}) {
    onOrientationFocused?.call(landscape);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final prefs = preferences;
    final pad = compact ? 12.0 : 14.0;

    final portraitCaptionMode = prefs.displayMode;
    final portraitCaptionTop = prefs.targetOnTop;

    final portraitChatMode = prefs.chatDisplayMode;
    final portraitChatTop = prefs.chatTargetOnTop;

    final landscapeDanmakuMode = prefs.danmakuDisplayMode;
    final landscapeDanmakuTop = prefs.effectiveDanmakuTargetOnTop;

    final landscapeCaptionMode = prefs.effectiveLandscapeCaptionDisplayMode;
    final landscapeCaptionTop = prefs.effectiveLandscapeCaptionTargetOnTop;
    final allSourceOnly = !prefs.needsAnyTextTranslation();

    return Column(
      key: ValueKey('$keyPrefix-display-zones-root'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: compact ? 10 : 12,
      children: [
        // ── Group 1: Portrait Layout (2 Independent Zones) ──
        _orientationCard(
          context,
          cs: cs,
          tokens: tokens,
          pad: pad,
          badgeIcon: AppIcons.orientationPortrait,
          badgeLabel: '竖屏状态',
          title: '竖屏分区显示',
          subtitle: '上方视频主播语音字幕与下方聊天列表独立设置',
          trailing: _pureSourceChip(context, cs: cs, tokens: tokens, allSourceOnly: allSourceOnly),
          children: [
            _zoneBlock(
              context,
              cs: cs,
              zoneKey: ValueKey('$keyPrefix-zone-portrait-caption'),
              indexTag: '1',
              title: '竖屏 · 主播语音字幕区',
              hint: '显示在竖屏视频画面内',
              statusText: _stateSummary(portraitCaptionMode, targetOnTop: portraitCaptionTop),
              mode: portraitCaptionMode,
              segmentKey: ValueKey('$keyPrefix-portrait-caption-mode'),
              optionKeyBuilder: keyPrefix == 'room' ? (m) => ValueKey('format-${m.name}') : null,
              onModeChanged: (mode) => _emit(prefs.copyWith(displayMode: mode), landscape: false),
              targetOnTop: portraitCaptionTop,
              orderKey: ValueKey('$keyPrefix-portrait-caption-order'),
              onOrderChanged: (top) => _emit(prefs.copyWith(targetOnTop: top), landscape: false),
            ),
            Divider(height: 1, color: tokens.borderSubtle),
            _zoneBlock(
              context,
              cs: cs,
              zoneKey: ValueKey('$keyPrefix-zone-portrait-chat'),
              indexTag: '2',
              title: '竖屏 · 下方聊天与醒目留言区',
              hint: '显示在视频下方的弹幕列表与 SC 卡片',
              statusText: !prefs.translateVisibleChat && portraitChatMode != TranslationDisplayMode.sourceOnly
                  ? '仅译 SC（点击下方模式开启全部聊天翻译）'
                  : _stateSummary(portraitChatMode, targetOnTop: portraitChatTop),
              statusWarn: !prefs.translateVisibleChat && portraitChatMode != TranslationDisplayMode.sourceOnly,
              mode: portraitChatMode,
              segmentKey: ValueKey('$keyPrefix-portrait-chat-mode'),
              onModeChanged: (mode) => _emit(
                prefs.copyWith(
                  chatDisplayMode: mode,
                  translateVisibleChat: mode != TranslationDisplayMode.sourceOnly || prefs.translateVisibleChat,
                ),
                landscape: false,
              ),
              targetOnTop: portraitChatTop,
              orderKey: ValueKey('$keyPrefix-portrait-chat-order'),
              onOrderChanged: (top) => _emit(prefs.copyWith(chatTargetOnTop: top), landscape: false),
            ),
          ],
        ),

        // ── Group 2: Landscape Fullscreen Layout (2 Independent Zones) ──
        _orientationCard(
          context,
          cs: cs,
          tokens: tokens,
          pad: pad,
          badgeIcon: AppIcons.fullscreen,
          badgeLabel: '横屏全屏',
          title: '横屏分区显示',
          subtitle: '上方飘屏弹幕与下方主播语音字幕独立设置',
          children: [
            _zoneBlock(
              context,
              cs: cs,
              zoneKey: ValueKey('$keyPrefix-zone-landscape-danmaku'),
              indexTag: '3',
              title: '横屏 · 上方飘屏弹幕区',
              hint: '横屏画面上方滚动飘屏弹幕（双语支持上下两行叠排）',
              statusText: _stateSummary(landscapeDanmakuMode, targetOnTop: landscapeDanmakuTop),
              mode: landscapeDanmakuMode,
              segmentKey: ValueKey('$keyPrefix-landscape-danmaku-mode'),
              onModeChanged: (mode) => _emit(
                prefs.copyWith(
                  danmakuDisplayMode: mode,
                  translateVisibleChat: mode != TranslationDisplayMode.sourceOnly || prefs.translateVisibleChat,
                ),
                landscape: true,
              ),
              targetOnTop: landscapeDanmakuTop,
              orderKey: ValueKey('$keyPrefix-landscape-danmaku-order'),
              onOrderChanged: (top) => _emit(prefs.copyWith(danmakuTargetOnTop: top), landscape: true),
            ),
            Divider(height: 1, color: tokens.borderSubtle),
            _zoneBlock(
              context,
              cs: cs,
              zoneKey: ValueKey('$keyPrefix-zone-landscape-caption'),
              indexTag: '4',
              title: '横屏 · 下方主播语音字幕区',
              hint: '横屏画面底部的主播语音转录与翻译字幕',
              statusText: _stateSummary(landscapeCaptionMode, targetOnTop: landscapeCaptionTop),
              mode: landscapeCaptionMode,
              segmentKey: ValueKey('$keyPrefix-landscape-caption-mode'),
              onModeChanged: (mode) => _emit(prefs.copyWith(landscapeDisplayMode: mode), landscape: true),
              targetOnTop: landscapeCaptionTop,
              orderKey: ValueKey('$keyPrefix-landscape-caption-order'),
              onOrderChanged: (top) => _emit(prefs.copyWith(landscapeCaptionTargetOnTop: top), landscape: true),
            ),
          ],
        ),
      ],
    );
  }

  Widget _pureSourceChip(
    BuildContext context, {
    required ColorScheme cs,
    required LiveColorTokens tokens,
    required bool allSourceOnly,
  }) {
    final theme = Theme.of(context);
    final tv = SettingsRowStyle.tvOf(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 96),
      child: FocusRing(
        borderRadius: AppRadii.pill,
        gap: -1,
        color: tv ? TvColors.focusRing : null,
        child: Material(
          key: ValueKey('$keyPrefix-pure-source-bar'),
          color: allSourceOnly ? cs.secondaryContainer : cs.surfaceContainerHighest.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: allSourceOnly ? null : ValueKey('$keyPrefix-pure-source-preset'),
            borderRadius: BorderRadius.circular(999),
            onTap: allSourceOnly ? null : () => onChanged(preferences.toPureSourceOnly()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Text(
                allSourceOnly ? '仅原文中' : '一键仅原文',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: allSourceOnly ? cs.onSecondaryContainer : cs.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _orientationCard(
    BuildContext context, {
    required ColorScheme cs,
    required LiveColorTokens tokens,
    required double pad,
    required IconData badgeIcon,
    required String badgeLabel,
    required String title,
    required String subtitle,
    required List<Widget> children,
    Widget? trailing,
  }) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Padding(
        padding: EdgeInsets.all(pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: compact ? 10 : 12,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Icon(badgeIcon, size: 13, color: cs.onPrimaryContainer),
                      Text(
                        badgeLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 6), trailing],
              ],
            ),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _zoneBlock(
    BuildContext context, {
    required ColorScheme cs,
    required Key zoneKey,
    required String indexTag,
    required String title,
    required String hint,
    required String statusText,
    required TranslationDisplayMode mode,
    required Key segmentKey,
    required ValueChanged<TranslationDisplayMode> onModeChanged,
    required bool targetOnTop,
    required Key orderKey,
    required ValueChanged<bool> onOrderChanged,
    Key Function(TranslationDisplayMode)? optionKeyBuilder,
    bool statusWarn = false,
  }) {
    final theme = Theme.of(context);
    return Column(
      key: zoneKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        Row(
          children: [
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: mode == TranslationDisplayMode.sourceOnly
                    ? cs.surfaceContainerHighest
                    : cs.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                indexTag,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: mode == TranslationDisplayMode.sourceOnly ? cs.onSurfaceVariant : cs.primary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 6),
            Flexible(
              flex: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: statusWarn
                      ? cs.tertiaryContainer.withValues(alpha: 0.8)
                      : (mode == TranslationDisplayMode.sourceOnly
                            ? cs.surfaceContainerHighest.withValues(alpha: 0.7)
                            : cs.secondaryContainer.withValues(alpha: 0.75)),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: statusWarn
                        ? cs.onTertiaryContainer
                        : (mode == TranslationDisplayMode.sourceOnly ? cs.onSurfaceVariant : cs.onSecondaryContainer),
                  ),
                ),
              ),
            ),
          ],
        ),
        Text(hint, style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
        LiveSlidingSegmentBar<TranslationDisplayMode>(
          key: segmentKey,
          selected: mode,
          options: [
            for (final opt in const [
              (TranslationDisplayMode.sourceOnly, '仅原文'),
              (TranslationDisplayMode.targetOnly, '仅译文'),
              (TranslationDisplayMode.bilingual, '双语'),
            ])
              LiveSegmentOption(value: opt.$1, label: opt.$2, key: optionKeyBuilder?.call(opt.$1)),
          ],
          onChanged: onModeChanged,
        ),
        if (mode == TranslationDisplayMode.bilingual)
          LayoutBuilder(
            key: orderKey,
            builder: (context, constraints) {
              final useFullLabels = constraints.maxWidth >= 320;
              return Row(
                children: [
                  Text('双语顺序', style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      spacing: 6,
                      children: [
                        Expanded(
                          child: _orderChip(
                            context,
                            key: ValueKey('$keyPrefix-$indexTag-order-target-top'),
                            label: useFullLabels ? '译文在上 · 原文在下' : '译文在上',
                            selected: targetOnTop,
                            onTap: () => onOrderChanged(true),
                          ),
                        ),
                        Expanded(
                          child: _orderChip(
                            context,
                            key: ValueKey('$keyPrefix-$indexTag-order-source-top'),
                            label: useFullLabels ? '原文在上 · 译文在下' : '原文在上',
                            selected: !targetOnTop,
                            onTap: () => onOrderChanged(false),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _orderChip(
    BuildContext context, {
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tv = SettingsRowStyle.tvOf(context);
    return FocusRing(
      borderRadius: BorderRadius.circular(8),
      gap: -1,
      color: tv ? TvColors.focusRing : null,
      child: Material(
        color: selected ? cs.primaryContainer : cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? cs.primary.withValues(alpha: 0.65) : cs.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
