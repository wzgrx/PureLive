import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_core/live_core.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/danmaku/super_chat_stats.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

/// A super chat's remaining time as `mm:ss` (3.x `SuperChatCard`: whole
/// seconds rounded up, at most two hours).
String superChatRemaining(LiveSuperChatMessage superChat, DateTime now) {
  final left = superChat.endTime.difference(now).inMilliseconds;
  final seconds = left <= 0 ? 0 : (left / 1000).ceil().clamp(0, 7200);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(seconds ~/ 60)}:${two(seconds % 60)}';
}

/// The super chats on display (3.x `SuperChatPage`, docs/A-界面设计/A08-弹幕界面/A08.1-弹幕列表和弹幕设置页
/// c5–c7): newest first; one clock for the whole list redraws only the
/// times (3.x ran a timer per card); a platform without super chats says so
/// instead of "会显示在这里".
class SuperChatList extends StatefulWidget {
  /// Creates the list.
  const new({
    required this.messages,
    required this.now,
    this.history,
    this.scrollController,
    this.historyControlBuilder,
    this.platformName = '',
    this.platformHasSuperChats = true,
    this.translationOf,
    this.translationOnTop = false,
    this.displayMode = TranslationDisplayMode.bilingual,
    super.key,
  });

  /// Messages, oldest first (as they arrived).
  final List<LiveSuperChatMessage> messages;

  /// Session history, including expired cards; null hides the history control.
  final List<LiveSuperChatMessage>? history;

  /// Optional external scrolling, for example a TV remote's arrow keys.
  final ScrollController? scrollController;

  /// Optional input-specific control; the list still owns history visibility.
  final Widget Function({required bool shown, required VoidCallback toggle})? historyControlBuilder;

  /// The clock.
  final DateTime Function() now;

  /// The platform's name (the "none on this platform" line).
  final String platformName;

  /// Whether the platform has super chats at all (`LiveSite.hasSuperChats`).
  final bool platformHasSuperChats;

  /// Optional read-only sidecar translation resolver for SuperChat items.
  final String? Function(LiveSuperChatMessage superChat)? translationOf;

  /// Whether translated SuperChat text renders above the original message.
  final bool translationOnTop;

  /// Zone 2 display mode (`bilingual`, `targetOnly`, `sourceOnly`).
  final TranslationDisplayMode displayMode;

  @override
  State<SuperChatList> createState() => _SuperChatListState();
}

class _SuperChatListState extends State<SuperChatList> {
  late final ValueNotifier<DateTime> _clock = ValueNotifier(widget.now());
  Timer? _timer;
  bool _showHistory = false;
  bool _statsExpanded = false;
  SuperChatCategoryFilter _categoryFilter = SuperChatCategoryFilter.all;
  String? _tierFilter;

  List<LiveSuperChatMessage> get _past => [
    for (final card in widget.history ?? const <LiveSuperChatMessage>[])
      if (!widget.messages.any(card.isSameEventAs)) card,
  ];

  void _resetHistoryView() {
    _statsExpanded = false;
    _categoryFilter = SuperChatCategoryFilter.all;
    _tierFilter = null;
  }

  void _toggleHistory() {
    setState(() {
      _showHistory = !_showHistory;
      if (!_showHistory) _resetHistoryView();
    });
    _sync();
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(SuperChatList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  /// One clock while there is something to count down (c6).
  void _sync() {
    if (_showHistory && _past.isEmpty) {
      _showHistory = false;
      _resetHistoryView();
    }
    _clock.value = widget.now();
    if (widget.messages.isEmpty || _showHistory) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _clock.value = widget.now());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock.dispose();
    super.dispose();
  }

  void _selectCategory(SuperChatCategoryFilter filter) {
    setState(() {
      _categoryFilter = filter;
      if (_tierFilter != null &&
          ((filter == SuperChatCategoryFilter.membershipOnly && _tierFilter != SuperChatTierIds.membership) ||
              (filter == SuperChatCategoryFilter.superChatOnly && _tierFilter == SuperChatTierIds.membership))) {
        _tierFilter = null;
      }
    });
  }

  void _selectTier(String tierId) {
    setState(() {
      _tierFilter = _tierFilter == tierId ? null : tierId;
      if (_tierFilter == SuperChatTierIds.membership && _categoryFilter == SuperChatCategoryFilter.superChatOnly) {
        _categoryFilter = SuperChatCategoryFilter.all;
      } else if (_tierFilter != null &&
          _tierFilter != SuperChatTierIds.membership &&
          _categoryFilter == SuperChatCategoryFilter.membershipOnly) {
        _categoryFilter = SuperChatCategoryFilter.all;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final history = _past;
    final stats = _showHistory ? computeSuperChatStats(widget.history ?? const [], widget.messages) : null;
    final historyStats = _showHistory ? computeSuperChatStats(history, const []) : null;
    final hasFilter = _categoryFilter != SuperChatCategoryFilter.all || _tierFilter != null;
    final messages = _showHistory ? filterSuperChats(history, _categoryFilter, tierId: _tierFilter) : widget.messages;
    final Widget body;
    if (messages.isEmpty) {
      body = _SuperChatEmpty(
        subtitle: _showHistory && hasFilter
            ? i18n('super_chat_stats_filter_empty')
            : history.isNotEmpty && !_showHistory
            ? i18n('super_chat_history_available')
            : widget.platformHasSuperChats
            ? i18n('super_chat_empty_subtitle')
            : i18n('super_chat_unsupported', args: {'platform': widget.platformName}),
      );
    } else {
      body = ListView.builder(
        key: const ValueKey('live-play-super-chats'),
        controller: widget.scrollController,
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: messages.length,
        // c5 (E2): the newest on top.
        itemBuilder: (context, index) {
          final superChat = messages[messages.length - 1 - index];
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: SuperChatCard(
              key: ValueKey('super-chat-$index'),
              superChat: superChat,
              clock: _clock,
              historical: _showHistory,
              translatedText: widget.displayMode == TranslationDisplayMode.sourceOnly
                  ? null
                  : widget.translationOf?.call(superChat),
              translationOnTop: widget.translationOnTop,
              displayMode: widget.displayMode,
            ),
          );
        },
      );
    }
    if (history.isEmpty) return body;
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Tooltip(
            message: i18n('super_chat_session_history_scope'),
            child:
                widget.historyControlBuilder?.call(shown: _showHistory, toggle: _toggleHistory) ??
                TextButton.icon(
                  key: const ValueKey('super-chat-history-toggle'),
                  onPressed: _toggleHistory,
                  icon: const Icon(AppIcons.watchHistory, size: 18),
                  label: Text(i18n(_showHistory ? 'super_chat_hide_history' : 'super_chat_show_history')),
                ),
          ),
        ),
        if (_showHistory && stats != null && historyStats != null && !stats.isEmpty)
          _SuperChatStatsHeader(
            stats: stats,
            historyStats: historyStats,
            expanded: _statsExpanded,
            categoryFilter: _categoryFilter,
            tierFilter: _tierFilter,
            onToggleExpanded: () => setState(() => _statsExpanded = !_statsExpanded),
            onSelectCategory: _selectCategory,
            onSelectTier: _selectTier,
          ),
        Expanded(child: body),
      ],
    );
  }
}

class _SuperChatStatsHeader extends StatelessWidget {
  const new({
    required this.stats,
    required this.historyStats,
    required this.expanded,
    required this.categoryFilter,
    required this.tierFilter,
    required this.onToggleExpanded,
    required this.onSelectCategory,
    required this.onSelectTier,
  });

  final SuperChatStats stats;
  final SuperChatStats historyStats;
  final bool expanded;
  final SuperChatCategoryFilter categoryFilter;
  final String? tierFilter;
  final VoidCallback onToggleExpanded;
  final ValueChanged<SuperChatCategoryFilter> onSelectCategory;
  final ValueChanged<String> onSelectTier;

  String _tierLabel(String id) => switch (id) {
    SuperChatTierIds.yuan2000 => '≥¥2000',
    SuperChatTierIds.yuan1000 => '≥¥1000',
    SuperChatTierIds.yuan500 => '≥¥500',
    SuperChatTierIds.yuan100 => '≥¥100',
    SuperChatTierIds.yuan50 => '≥¥50',
    SuperChatTierIds.yuanUnder50 => '<¥50',
    SuperChatTierIds.membership => i18n('super_chat_stats_tier_membership'),
    _ => i18n('super_chat_stats_tier_other'),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final captionStyle = theme.textTheme.bodySmall?.regular.copyWith(color: scheme.onSurfaceVariant);
    final labelStyle = theme.textTheme.labelMedium?.emphasis.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: DecoratedBox(
        key: const ValueKey('super-chat-stats-card'),
        decoration: BoxDecoration(
          color: LiveColorTokens.of(context).surface2,
          borderRadius: AppRadii.md,
          border: Border.all(color: LiveColorTokens.of(context).borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: const ValueKey('super-chat-stats-toggle'),
                borderRadius: BorderRadius.circular(8),
                onTap: onToggleExpanded,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                  child: Row(
                    children: [
                      Icon(AppIcons.playbackInfo, size: 16, color: scheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            Text(
                              i18n(
                                'super_chat_stats_summary',
                                args: {'count': '${stats.totalCount}', 'senders': '${stats.uniqueSenders}'},
                              ),
                              key: const ValueKey('super-chat-stats-summary'),
                              style: theme.textTheme.bodySmall?.emphasis.tabular.copyWith(color: scheme.onSurface),
                            ),
                            for (final total in stats.currencyTotals)
                              DecoratedBox(
                                key: ValueKey('super-chat-currency-${total.key}'),
                                decoration: BoxDecoration(
                                  color: scheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  child: Text(
                                    total.formatted,
                                    style: theme.textTheme.labelMedium?.emphasis.tabular.copyWith(
                                      color: scheme.onSecondaryContainer,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: i18n(expanded ? 'super_chat_stats_collapse' : 'super_chat_stats_expand'),
                        child: Icon(
                          expanded ? AppIcons.foldUp : AppIcons.dropDown,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                key: const ValueKey('super-chat-stats-filters'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 6,
                  children: [
                    AppChip(
                      key: const ValueKey('super-chat-filter-all'),
                      label: i18n('super_chat_stats_filter_all', args: {'count': '${historyStats.totalCount}'}),
                      selected: categoryFilter == SuperChatCategoryFilter.all,
                      showCheckmark: false,
                      onSelected: () => onSelectCategory(SuperChatCategoryFilter.all),
                    ),
                    AppChip(
                      key: const ValueKey('super-chat-filter-sc'),
                      label: i18n('super_chat_stats_filter_sc', args: {'count': '${historyStats.superChatCount}'}),
                      selected: categoryFilter == SuperChatCategoryFilter.superChatOnly,
                      showCheckmark: false,
                      onSelected: () => onSelectCategory(SuperChatCategoryFilter.superChatOnly),
                    ),
                    AppChip(
                      key: const ValueKey('super-chat-filter-membership'),
                      label: i18n(
                        'super_chat_stats_filter_membership',
                        args: {'count': '${historyStats.membershipCount}'},
                      ),
                      selected: categoryFilter == SuperChatCategoryFilter.membershipOnly,
                      showCheckmark: false,
                      onSelected: () => onSelectCategory(SuperChatCategoryFilter.membershipOnly),
                    ),
                  ],
                ),
              ),
              if (expanded) ...[
                const SizedBox(height: 6),
                Divider(height: 1, color: scheme.outlineVariant),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(
                    key: const ValueKey('super-chat-stats-details'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (stats.activeCount > 0) ...[
                          Text(
                            i18n(
                              'super_chat_stats_active_expired',
                              args: {'active': '${stats.activeCount}', 'expired': '${stats.expiredCount}'},
                            ),
                            key: const ValueKey('super-chat-stats-active-expired'),
                            style: captionStyle?.tabular,
                          ),
                          const SizedBox(height: 6),
                        ],
                        if (historyStats.tierBuckets.isNotEmpty) ...[
                          Text(i18n('super_chat_stats_tiers'), style: labelStyle),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final bucket in historyStats.tierBuckets)
                                AppChip(
                                  key: ValueKey('super-chat-tier-${bucket.id}'),
                                  label: bucket.yuanAmount != null
                                      ? '${_tierLabel(bucket.id)} · ${bucket.count} (${formatSuperChatYuan(bucket.yuanAmount!)})'
                                      : '${_tierLabel(bucket.id)} · ${bucket.count}',
                                  selected: tierFilter == bucket.id,
                                  showCheckmark: false,
                                  onSelected: () => onSelectTier(bucket.id),
                                ),
                            ],
                          ),
                        ],
                        if (stats.topSenders.isNotEmpty) ...[
                          if (historyStats.tierBuckets.isNotEmpty) const SizedBox(height: 10),
                          Text(i18n('super_chat_stats_top_senders'), style: labelStyle),
                          const SizedBox(height: 4),
                          for (final (index, sender) in stats.topSenders.indexed)
                            Padding(
                              key: ValueKey('super-chat-top-sender-$index'),
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Text(
                                    '${index + 1}. ',
                                    style: captionStyle?.tabular.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  Expanded(
                                    child: Text(
                                      sender.userName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.regular.copyWith(color: scheme.onSurface),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      sender.currencyTotals.isEmpty
                                          ? i18n('super_chat_stats_sender_count', args: {'count': '${sender.count}'})
                                          : '${i18n('super_chat_stats_sender_count', args: {'count': '${sender.count}'})} · ${sender.currencyTotals.map((t) => t.formatted).join(' · ')}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: captionStyle?.tabular,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        if (stats.capped) ...[
                          const SizedBox(height: 8),
                          Row(
                            key: const ValueKey('super-chat-stats-capped'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Icon(AppIcons.info, size: 14, color: scheme.onSurfaceVariant),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  i18n(
                                    'super_chat_stats_capped_note',
                                    args: {'limit': '${LiveRoomController.superChatHistoryLimit}'},
                                  ),
                                  style: captionStyle,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SuperChatEmpty extends StatelessWidget {
  const new({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      key: const ValueKey('live-play-super-chat-empty'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.chatEmpty, size: 42, color: scheme.primary),
            const SizedBox(height: 16),
            Text(i18n('super_chat_empty_title'), style: theme.textTheme.titleLarge?.emphasis.copyWith(fontSize: 18)),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// One super chat (3.x `SuperChatCard`, U.2e c6): the head in the platform's
/// colour with the picture, name, price, "SC" and the time left; the
/// message in the second colour, selectable, a double tap copies it; a
/// paid picture (YouTube's Super Sticker, D07.6) before the message. Ink is
/// chosen by contrast, no shadow, a thin edge. Narrow (under 280) or with
/// larger system text the head stacks (3.x).
class SuperChatCard extends StatelessWidget {
  /// Creates the card.
  const new({
    required this.superChat,
    required this.clock,
    this.historical = false,
    this.translatedText,
    this.translationOnTop = false,
    this.displayMode = TranslationDisplayMode.bilingual,
    super.key,
  });

  /// The message.
  final LiveSuperChatMessage superChat;

  /// The list's clock.
  final ValueListenable<DateTime> clock;

  /// A retained card is not a new active countdown.
  final bool historical;

  /// Optional read-only sidecar translation note rendered below the message.
  final String? translatedText;

  /// Whether translated text renders above the original SuperChat message.
  final bool translationOnTop;

  /// Zone 2 display mode (`bilingual`, `targetOnly`, `sourceOnly`).
  final TranslationDisplayMode displayMode;

  /// The side of a paid picture ([LiveSuperChatMessage.image]).
  static const double stickerSize = 56;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: superChat.message));
    AppNavigator.toast(i18n('copied_to_clipboard'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final top = parsePlatformColor(superChat.backgroundColor) ?? scheme.primaryContainer;
    final bottom = parsePlatformColor(superChat.backgroundBottomColor) ?? scheme.surfaceContainerHighest;
    final ink = InkOnColor.contrastOn(top);
    final muted = InkOnColor.contrastMutedOn(top);
    final bodyInk = InkOnColor.contrastOn(bottom);
    const radius = Radius.circular(12);
    final rawPrice = superChatPrice(superChat).trim().replaceFirst('￥', '¥');
    final bareNumeric = rawPrice.isNotEmpty && RegExp(r'^\d[\d,.\s]*$').hasMatch(rawPrice);
    final price = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // RM-064: only render the coin glyph when the price has no currency
        // symbol or unit of its own (never "[¥] ¥30" or "[¥] $5.00").
        if (bareNumeric) ...[
          const Icon(AppIcons.superChatPrice, size: 15, color: LiveSemanticColors.superChatGold),
          const SizedBox(width: 3),
        ],
        // D07.2: a price in the platform's words ("1000 六币", "₫1,000,000")
        // wraps in a narrow column with large text instead of overflowing.
        Flexible(
          child: Text(
            rawPrice,
            key: const ValueKey('super-chat-price'),
            style: theme.textTheme.titleSmall?.emphasis.tabular.copyWith(fontSize: 15, color: ink),
          ),
        ),
      ],
    );
    final mark = DecoratedBox(
      decoration: BoxDecoration(color: ink.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(AppIcons.superChatMark, size: 11, color: LiveSemanticColors.superChatGold),
            const SizedBox(width: 3),
            Text('SC', style: theme.textTheme.labelMedium?.emphasis.copyWith(fontSize: 12, color: muted)),
          ],
        ),
      ),
    );
    final time = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(AppIcons.superChatTime, size: 13, color: muted),
        const SizedBox(width: 3),
        ValueListenableBuilder<DateTime>(
          valueListenable: clock,
          builder: (context, now, _) => Text(
            !superChat.endTime.isAfter(now)
                ? i18n('super_chat_ended')
                : historical
                ? i18n('super_chat_history_label')
                : superChatRemaining(superChat, now),
            key: const ValueKey('super-chat-time'),
            style: theme.textTheme.labelMedium?.regular.tabular.copyWith(fontSize: 12, color: ink),
          ),
        ),
      ],
    );
    final avatar = Container(
      padding: const EdgeInsets.all(1.8),
      decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
      child: CommonAvatar(avatarUrl: superChat.face, radius: 20.2, fallbackName: superChat.userName),
    );
    final name = Text(
      superChat.userName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge?.emphasis.copyWith(color: ink, height: 1.2),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 280 || MediaQuery.textScalerOf(context).scale(14) > 14;
        final head = stacked
            ? Column(
                key: const ValueKey('super-chat-head-stacked'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      avatar,
                      const SizedBox(width: 10),
                      Expanded(child: name),
                    ],
                  ),
                  const SizedBox(height: 10),
                  price,
                  const SizedBox(height: 8),
                  mark,
                  const SizedBox(height: 6),
                  time,
                ],
              )
            : Row(
                children: [
                  avatar,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, const SizedBox(height: 5), price],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [mark, const SizedBox(height: 6), time]),
                ],
              );
        return DecoratedBox(
          key: const ValueKey('super-chat-card'),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(radius),
            border: Border.all(color: scheme.outlineVariant, width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                key: const ValueKey('super-chat-head'),
                decoration: BoxDecoration(
                  color: top,
                  borderRadius: const BorderRadius.vertical(top: radius),
                ),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9), child: head),
              ),
              DecoratedBox(
                key: const ValueKey('super-chat-body'),
                decoration: BoxDecoration(
                  color: bottom,
                  borderRadius: const BorderRadius.vertical(bottom: radius),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 13),
                  child: _withSticker(
                    context,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children:
                          (translatedText?.isNotEmpty ?? false) && displayMode == TranslationDisplayMode.targetOnly
                          ? [ChatTranslationNote(text: translatedText!, ink: bodyInk, fontSize: 14, emphasized: true)]
                          : (translatedText?.isNotEmpty ?? false) &&
                                displayMode != TranslationDisplayMode.sourceOnly &&
                                translationOnTop
                          ? [
                              ChatTranslationNote(text: translatedText!, ink: bodyInk, fontSize: 14, emphasized: true),
                              ChatOriginalNote(
                                ink: bodyInk,
                                child: GestureDetector(
                                  onDoubleTap: () => unawaited(_copy()),
                                  child: SelectableText(
                                    superChat.message,
                                    style: theme.textTheme.bodyMedium?.regular.copyWith(
                                      fontSize: 13,
                                      height: 1.45,
                                      color: bodyInk.withValues(alpha: 0.78),
                                    ),
                                  ),
                                ),
                              ),
                            ]
                          : [
                              GestureDetector(
                                onDoubleTap: () => unawaited(_copy()),
                                child: SelectableText(
                                  superChat.message,
                                  style: theme.textTheme.bodyLarge?.regular.copyWith(
                                    fontSize: 14,
                                    height: 1.5,
                                    color: bodyInk,
                                  ),
                                ),
                              ),
                              if ((translatedText?.isNotEmpty ?? false) &&
                                  displayMode != TranslationDisplayMode.sourceOnly)
                                ChatTranslationNote(text: translatedText!, ink: bodyInk, fontSize: 13),
                            ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// [text] after the paid picture, when the super chat is one; the
  /// picture is decoded at the size drawn through the app's image cache,
  /// and leaves no gap when it cannot be had.
  Widget _withSticker(BuildContext context, Widget text) {
    final address = superChat.image.trim();
    if (address.isEmpty) return text;
    final decoded = (stickerSize * MediaQuery.devicePixelRatioOf(context)).round();
    final sticker = Image(
      key: const ValueKey('super-chat-sticker'),
      image: ResizeImage(chatBadgeImage(address), width: decoded, height: decoded, policy: ResizeImagePolicy.fit),
      width: stickerSize,
      height: stickerSize,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sticker,
        const SizedBox(width: 10),
        Expanded(child: text),
      ],
    );
  }
}
