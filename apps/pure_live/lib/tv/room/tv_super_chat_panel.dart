import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/live_play/logic/room_chat.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/gift_words.dart';
import 'package:pure_live/shared/translate/chat_translation_support.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';

/// 100% native Forced-Dark TV SuperChat right drawer (`TV-048`, Sheet 12 & 20):
/// eliminates the glaring light-mode `#F0F4FF` card header, touch `✕` close
/// button, and `FittedBox(fit: BoxFit.fill)` double-scaling hack.
class TvSuperChatPanel extends StatefulWidget {
  /// Creates the dark TV SuperChat drawer.
  const new({required this.controller, required this.onClose, this.focusNode, super.key});

  /// The current room; the panel never opens another playback session.
  final LiveRoomController controller;

  /// Closes only the panel.
  final VoidCallback onClose;

  /// The page focuses this after mounting the panel.
  final FocusNode? focusNode;

  @override
  State<TvSuperChatPanel> createState() => _TvSuperChatPanelState();
}

class _TvSuperChatPanelState extends State<TvSuperChatPanel> {
  final ScrollController _scroll = ScrollController();
  final FocusNode _history = FocusNode(debugLabel: 'tv super chat history');
  bool _showHistory = false;
  bool _statsExpanded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.markSuperChatsRead();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _history.dispose();
    super.dispose();
  }

  void _focusHistoryOrBody(FocusNode body) {
    if (_history.context != null && _history.canRequestFocus) {
      _history.requestFocus();
    } else {
      body.requestFocus();
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final backResult = RoomBackChannel.instance.handleKeyBack(event, widget.onClose);
    if (backResult == KeyEventResult.handled) return backResult;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      if (FocusManager.instance.primaryFocus == node) {
        _focusHistoryOrBody(node);
      } else {
        final scope = FocusScope.of(context);
        if (key == LogicalKeyboardKey.arrowRight) {
          scope.nextFocus();
        } else {
          scope.previousFocus();
        }
      }
      return KeyEventResult.handled;
    }
    if (FocusManager.instance.primaryFocus == node &&
        const [LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter].contains(key)) {
      return KeyEventResult.handled;
    }
    final down = key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.pageDown;
    final up = key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp;
    if (!down && !up) return KeyEventResult.ignored;
    if (up && (!_scroll.hasClients || _scroll.offset <= 0)) {
      _focusHistoryOrBody(node);
      return KeyEventResult.handled;
    }
    widget.focusNode?.requestFocus();
    if (_scroll.hasClients) {
      final scale = TvScale.of(context);
      final page = key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.pageUp;
      final step = page ? _scroll.position.viewportDimension * 0.8 : scale.px(96);
      _scroll.jumpTo((_scroll.offset + (down ? step : -step)).clamp(0.0, _scroll.position.maxScrollExtent));
    }
    return KeyEventResult.handled;
  }

  String _priceLabel(LiveSuperChatMessage item) =>
      superChatPriceLabel(item.price, item.unit, item.priceText, unitText: giftUnitText).trim().replaceFirst('￥', '¥');

  @override
  Widget build(BuildContext context) {
    final hasScope = context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() != null;
    if (!hasScope) return _buildDrawer(context, null);
    return Consumer(builder: (context, ref, _) => _buildDrawer(context, ref.watch(translationHostProvider)));
  }

  Widget _buildDrawer(BuildContext context, TranslationHost? host) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final width = math.min(scale.px(380), MediaQuery.sizeOf(context).width * 0.44);
    return TvOverlayFocusScope(
      debugLabel: 'tv super chat scope',
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: true,
        onKeyEvent: _key,
        child: Container(
          key: const ValueKey('panel-super-chats'),
          width: width,
          color: palette.drawerSurface,
          padding: EdgeInsets.fromLTRB(
            scale.px(20),
            scale.px(TvOverscan.vertical),
            scale.px(20),
            scale.px(TvOverscan.vertical),
          ),
          child: ListenableBuilder(
            listenable: host == null ? widget.controller : Listenable.merge([widget.controller, host]),
            builder: (context, _) {
              final active = widget.controller.superChats;
              final history = widget.controller.superChatHistory;
              final past = [
                for (final card in history)
                  if (!active.any(card.isSameEventAs)) card,
              ];
              final hasHistory = past.isNotEmpty;
              final showHistory = _showHistory && hasHistory;
              final items = showHistory ? history.reversed.toList() : active;
              final stats = showHistory ? widget.controller.superChatStats : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.superChatMark, size: scale.px(22), color: palette.accent),
                      SizedBox(width: scale.px(8)),
                      Expanded(
                        child: Text(
                          i18n('super_chat'),
                          key: const ValueKey('room-panel-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scale.font(TvTextSize.title, weight: FontWeight.w600, color: palette.text),
                        ),
                      ),
                      if (hasHistory)
                        TvButton(
                          key: const ValueKey('super-chat-history-toggle'),
                          focusNode: _history,
                          small: true,
                          icon: AppIcons.watchHistory,
                          label: i18n(showHistory ? 'super_chat_hide_history' : 'super_chat_show_history'),
                          onTap: () => setState(() {
                            _showHistory = !showHistory;
                            if (!_showHistory) _statsExpanded = false;
                          }),
                        ),
                    ],
                  ),
                  SizedBox(height: scale.px(12)),
                  Divider(height: scale.px(1), thickness: scale.px(1), color: palette.divider),
                  SizedBox(height: scale.px(12)),
                  if (stats != null && !stats.isEmpty)
                    Container(
                      key: const ValueKey('super-chat-stats-card'),
                      margin: EdgeInsets.only(bottom: scale.px(12)),
                      padding: EdgeInsets.all(scale.px(12)),
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
                        border: Border.all(color: palette.divider),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: scale.px(8),
                                  runSpacing: scale.px(4),
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      i18n(
                                        'super_chat_stats_summary',
                                        args: {'count': '${stats.totalCount}', 'senders': '${stats.uniqueSenders}'},
                                      ),
                                      key: const ValueKey('super-chat-stats-summary'),
                                      style: scale.font(TvTextSize.small, color: palette.textSecondary).tabular,
                                    ),
                                    for (final total in stats.currencyTotals)
                                      Container(
                                        key: ValueKey('super-chat-currency-${total.key}'),
                                        padding: EdgeInsets.symmetric(horizontal: scale.px(8), vertical: scale.px(2)),
                                        decoration: BoxDecoration(
                                          color: palette.selected.withValues(alpha: 0.7),
                                          borderRadius: BorderRadius.circular(scale.px(TvRadius.pill)),
                                        ),
                                        child: Text(
                                          total.formatted,
                                          style: scale
                                              .font(TvTextSize.small, weight: FontWeight.w700, color: palette.accent)
                                              .tabular,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              SizedBox(width: scale.px(8)),
                              TvButton(
                                key: const ValueKey('super-chat-stats-toggle'),
                                small: true,
                                label: i18n(_statsExpanded ? 'super_chat_stats_collapse' : 'super_chat_stats_expand'),
                                onTap: () => setState(() => _statsExpanded = !_statsExpanded),
                              ),
                            ],
                          ),
                          if (_statsExpanded && stats.topSenders.isNotEmpty) ...[
                            SizedBox(height: scale.px(8)),
                            for (final sender in stats.topSenders.take(3))
                              Padding(
                                padding: EdgeInsets.only(top: scale.px(4)),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        sender.userName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: scale.font(TvTextSize.small, color: palette.text),
                                      ),
                                    ),
                                    SizedBox(width: scale.px(8)),
                                    Text(
                                      sender.currencyTotals.map((t) => t.formatted).join(' · '),
                                      style: scale
                                          .font(TvTextSize.small, weight: FontWeight.w600, color: palette.accent)
                                          .tabular,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: Text(
                              i18n('super_chat_empty'),
                              textAlign: TextAlign.center,
                              style: scale.font(TvTextSize.body, color: palette.textSecondary),
                            ),
                          )
                        : Scrollbar(
                            controller: _scroll,
                            child: ListView.separated(
                              controller: _scroll,
                              itemCount: items.length,
                              separatorBuilder: (_, _) => SizedBox(height: scale.px(10)),
                              itemBuilder: (context, index) {
                                final item = items[index];
                                return Container(
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    color: palette.card,
                                    borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
                                    border: Border.all(color: palette.accent.withValues(alpha: 0.45)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Container(
                                        color: palette.selected.withValues(alpha: 0.7),
                                        padding: EdgeInsets.symmetric(horizontal: scale.px(12), vertical: scale.px(8)),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                item.userName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: scale.font(
                                                  TvTextSize.body,
                                                  weight: FontWeight.w600,
                                                  color: palette.onSelected,
                                                ),
                                              ),
                                            ),
                                            SizedBox(width: scale.px(8)),
                                            Text(
                                              _priceLabel(item),
                                              style: scale
                                                  .font(
                                                    TvTextSize.small,
                                                    weight: FontWeight.w600,
                                                    color: palette.accent,
                                                  )
                                                  .tabular,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(scale.px(12)),
                                        child: _buildSuperChatMessageBody(scale, palette, item, host),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(top: scale.px(8)),
                    child: Text(
                      i18n('tv_play_settings_hint'),
                      style: scale.font(TvTextSize.small, color: palette.textSecondary),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSuperChatMessageBody(
    TvScale scale,
    TvPalette palette,
    LiveSuperChatMessage item,
    TranslationHost? host,
  ) {
    final resolver = host == null
        ? null
        : buildSuperChatTranslationResolver(host: host, roomKey: widget.controller.room.identityKey);
    final translated = resolver?.call(item)?.trim() ?? '';
    final mode = host?.preferences.chatDisplayMode ?? TranslationDisplayMode.bilingual;
    final onTop = host?.preferences.chatTargetOnTop ?? false;
    final mainStyle = scale.font(TvTextSize.body, color: palette.text, height: 1.45);
    final subStyle = scale.font(TvTextSize.small, color: palette.textSecondary, height: 1.4);
    if (translated.isEmpty || mode == TranslationDisplayMode.sourceOnly) {
      return Text(item.message, style: mainStyle);
    }
    if (mode == TranslationDisplayMode.targetOnly) {
      return Text(translated, style: mainStyle);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: onTop
          ? [Text(translated, style: mainStyle), SizedBox(height: scale.px(4)), Text(item.message, style: subStyle)]
          : [Text(item.message, style: mainStyle), SizedBox(height: scale.px(4)), Text(translated, style: subStyle)],
    );
  }
}
