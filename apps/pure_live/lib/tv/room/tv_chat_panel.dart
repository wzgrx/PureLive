import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/live_play/logic/room_chat.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/translate/chat_translation_support.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';

/// Forced-Dark 10-foot read-only complete chat drawer (`TV-047`, Sheet 12).
///
/// Reads directly from the active [LiveRoomController.chat] feed without
/// creating another socket or embedding the 4-tab mobile `ChatPanel`.
/// D-pad Up/Down and PageUp/PageDown scroll cleanly with an explicit
/// [ScrollController]; Back / Escape / Left closes the drawer and restores
/// focus to the caller.
class TvChatPanel extends StatefulWidget {
  /// Never creates another room, socket, feed or playback session.
  const new({required this.controller, required this.onClose, super.key});

  /// Current room owns the same filtered chat and moderation state.
  final LiveRoomController controller;

  /// Returns focus to the caller.
  final VoidCallback onClose;

  /// Standardized Forced-Dark TV room drawer width (380dp on 960×540 canvas).
  static const double width = 380;

  @override
  State<TvChatPanel> createState() => _TvChatPanelState();
}

class _TvChatPanelState extends State<TvChatPanel> {
  final FocusNode _body = FocusNode(debugLabel: 'tv complete chat');
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _body.requestFocus();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _body.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final backResult = RoomBackChannel.instance.handleKeyBack(event, widget.onClose);
    if (backResult == KeyEventResult.handled) return backResult;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    final older = key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp;
    final newer = key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.pageDown;
    if (!older && !newer) return KeyEventResult.ignored;
    if (_scroll.hasClients) {
      final position = _scroll.position;
      if (position.hasContentDimensions) {
        final page = key == LogicalKeyboardKey.pageUp || key == LogicalKeyboardKey.pageDown;
        final step = page ? position.viewportDimension * 0.8 : TvScale.of(context).px(120);
        position.jumpTo(
          (position.pixels + (older ? step : -step)).clamp(position.minScrollExtent, position.maxScrollExtent),
        );
      }
    }
    return KeyEventResult.handled;
  }

  List<InlineSpan> _messageSpans(BuildContext context, ChatLine line, EmoteTable emotes, TextStyle bodyStyle) {
    final fallbackTable = emotes.withUnicodeFallback;
    if (line.kind == ChatLineKind.chat && line.message != null) {
      final segments = chatSegments(line.message!, fallbackTable);
      final hasEmote = segments.any((s) => s is ChatEmoteSegment);
      if (!hasEmote) {
        return [TextSpan(text: EmoteText.plainText(segments), style: bodyStyle)];
      }
      return [
        for (final segment in segments)
          switch (segment) {
            ChatTextSegment(:final text) => TextSpan(text: text, style: bodyStyle),
            ChatEmoteSegment(:final url, :final alt, :final asset) when url.trim().isEmpty && asset.trim().isEmpty =>
              TextSpan(text: replaceUnmatchedEmoteCodes(alt), style: bodyStyle),
            ChatEmoteSegment(:final alt) => WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: EmoteText([segment], style: bodyStyle, emoteScale: 1.35, key: ValueKey('tv-chat-emote-$alt')),
            ),
          },
      ];
    }
    return [TextSpan(text: replaceUnmatchedEmoteCodes(line.text), style: bodyStyle)];
  }

  String? _resolveLineTranslation(ChatLine line, TranslationHost? host) {
    if (host == null || !host.preferences.enabled) return null;
    if (host.preferences.chatDisplayMode == TranslationDisplayMode.sourceOnly) return null;
    final roomKey = widget.controller.room.identityKey;
    if (line.kind == ChatLineKind.superChat && line.superChat != null) {
      return buildSuperChatTranslationResolver(host: host, roomKey: roomKey)?.call(line.superChat!);
    }
    if ((line.kind == ChatLineKind.chat || line.kind == ChatLineKind.notice) &&
        line.message != null &&
        isTranslatableChatMessage(line.message!)) {
      final presId = 'chat-${line.id}';
      final raw = line.message!.message.isNotEmpty ? line.message!.message : line.text;
      final hit = host.lookupMessageTranslation(roomKey, presId, sourceText: raw, message: line.message);
      if (hit != null) return hit.translatedText;
      host.submitChatMessage(presId, line.message!, roomKey: roomKey);
    }
    return null;
  }

  Widget _lineCard(BuildContext context, ChatLine line, EmoteTable emotes, TranslationHost? host) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final sender = switch (line.kind) {
      ChatLineKind.superChat => line.superChat?.userName ?? '',
      ChatLineKind.chat || ChatLineKind.gift || ChatLineKind.notice => line.message?.userName ?? '',
      ChatLineKind.system => '',
    };
    final accentTint = switch (line.kind) {
      ChatLineKind.superChat => palette.accent.withValues(alpha: 0.18),
      ChatLineKind.gift => palette.statusWarn.withValues(alpha: 0.14),
      ChatLineKind.notice || ChatLineKind.system => palette.low,
      ChatLineKind.chat => palette.card,
    };
    final nameColor = switch (line.kind) {
      ChatLineKind.superChat => palette.accent,
      ChatLineKind.gift => palette.statusWarn,
      ChatLineKind.notice || ChatLineKind.system => palette.textSecondary,
      ChatLineKind.chat => palette.accent,
    };
    final translated = _resolveLineTranslation(line, host)?.trim() ?? '';
    final mode = host?.preferences.chatDisplayMode ?? TranslationDisplayMode.bilingual;
    final onTop = host?.preferences.chatTargetOnTop ?? false;
    final origLine = Text.rich(
      TextSpan(
        children: [
          if (line.kind == ChatLineKind.superChat && line.superChat != null)
            TextSpan(
              text: 'SC ¥${line.superChat!.price} · ',
              style: scale.font(TvTextSize.small, weight: FontWeight.w700, color: palette.accent).tabular,
            ),
          if (sender.isNotEmpty)
            TextSpan(
              text: '$sender: ',
              style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: nameColor),
            ),
          ..._messageSpans(
            context,
            line,
            emotes,
            scale.font(
              TvTextSize.small,
              color: line.kind == ChatLineKind.system ? palette.textSecondary : palette.text,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
    final Widget bodyContent;
    if (translated.isEmpty || mode == TranslationDisplayMode.sourceOnly) {
      bodyContent = origLine;
    } else if (mode == TranslationDisplayMode.targetOnly) {
      bodyContent = Text.rich(
        TextSpan(
          children: [
            if (line.kind == ChatLineKind.superChat && line.superChat != null)
              TextSpan(
                text: 'SC ¥${line.superChat!.price} · ',
                style: scale.font(TvTextSize.small, weight: FontWeight.w700, color: palette.accent).tabular,
              ),
            if (sender.isNotEmpty)
              TextSpan(
                text: '$sender: ',
                style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: nameColor),
              ),
            TextSpan(
              text: translated,
              style: scale.font(TvTextSize.small, color: palette.text, height: 1.35),
            ),
          ],
        ),
      );
    } else {
      final transNote = Text(
        translated,
        style: scale.font(TvTextSize.small, color: palette.textSecondary, height: 1.35),
      );
      bodyContent = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: onTop
            ? [transNote, SizedBox(height: scale.px(3)), origLine]
            : [origLine, SizedBox(height: scale.px(3)), transNote],
      );
    }
    return Container(
      margin: EdgeInsets.only(bottom: scale.px(6)),
      padding: EdgeInsets.symmetric(horizontal: scale.px(12), vertical: scale.px(8)),
      decoration: BoxDecoration(
        color: accentTint,
        borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
        border: line.kind == ChatLineKind.superChat ? Border.all(color: palette.accent.withValues(alpha: 0.5)) : null,
      ),
      child: bodyContent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final drawerWidth = math.min(scale.px(TvChatPanel.width), MediaQuery.sizeOf(context).width * 0.44);
    return TvOverlayFocusScope(
      debugLabel: 'tv complete chat scope',
      child: Focus(
        focusNode: _body,
        autofocus: true,
        onKeyEvent: _key,
        child: Container(
          key: const ValueKey('tv-complete-chat-panel'),
          width: drawerWidth,
          color: palette.drawerSurface,
          padding: EdgeInsets.fromLTRB(
            scale.px(20),
            scale.px(TvOverscan.vertical),
            scale.px(20),
            scale.px(TvOverscan.vertical),
          ),
          child: _withEmotes(
            context,
            (context, emotes) => _withHost(
              context,
              (context, host) => ListenableBuilder(
                listenable: host == null ? widget.controller.chat : Listenable.merge([widget.controller.chat, host]),
                builder: (context, _) {
                  final lines = widget.controller.chat.lines;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              i18n('danmaku_list'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: scale.font(TvTextSize.title, weight: FontWeight.w600, color: palette.text),
                            ),
                          ),
                          if (lines.isNotEmpty)
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: scale.px(8), vertical: scale.px(2)),
                              decoration: BoxDecoration(
                                color: palette.highest,
                                borderRadius: BorderRadius.circular(scale.px(TvRadius.pill)),
                              ),
                              child: Text(
                                '${lines.length}',
                                style: scale
                                    .font(TvTextSize.small, weight: FontWeight.w600, color: palette.textSecondary)
                                    .tabular,
                              ),
                            ),
                        ],
                      ),
                      SizedBox(height: scale.px(12)),
                      Expanded(
                        child: lines.isEmpty
                            ? Center(
                                child: Text(
                                  i18n('no_data'),
                                  style: scale.font(TvTextSize.body, color: palette.textSecondary),
                                ),
                              )
                            : Scrollbar(
                                controller: _scroll,
                                thumbVisibility: true,
                                child: ListView.builder(
                                  key: const ValueKey('live-play-chat'),
                                  controller: _scroll,
                                  reverse: true,
                                  padding: EdgeInsets.only(right: scale.px(6)),
                                  itemCount: lines.length,
                                  itemBuilder: (context, index) =>
                                      _lineCard(context, lines[lines.length - 1 - index], emotes, host),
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
        ),
      ),
    );
  }

  Widget _withHost(BuildContext context, Widget Function(BuildContext context, TranslationHost? host) builder) {
    if (context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() == null) {
      return builder(context, null);
    }
    return Consumer(builder: (context, ref, _) => builder(context, ref.watch(translationHostProvider)));
  }

  Widget _withEmotes(BuildContext context, Widget Function(BuildContext context, EmoteTable emotes) builder) {
    if (context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() == null) {
      return builder(context, EmoteTable.emptyWithUnicodeFallback);
    }
    return EmoteTableBuilder(platform: widget.controller.room.platform, builder: builder);
  }
}
