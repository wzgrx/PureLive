part of 'chat_list.dart';

/// One line of the chat list.
///
/// A08.10: every line that names a sender draws the name and the content in
/// the two [ChatText] roles, in both styles; what comes before the name is
/// always in one order (G5): "本地" or "对方", the platform's badges, the fan
/// medal, the level (Douyu), the name. With [showName] off ("显示用户名") the
/// sender's name and what belongs to them (badges, fan medal, level, avatar)
/// are left out and the line starts with what was said; "本地" and "对方" stay,
/// they are about the message.
class ChatLineView extends StatelessWidget {
  /// Creates the line.
  const new({
    required this.line,
    this.style = ChatListStyle.compact,
    this.showName = true,
    this.platform = '',
    this.emotes = EmoteTable.empty,
    this.onActions,
    this.onCopy,
    this.tag,
    this.userMark,
    this.giftRoom = GiftLineRoom.none,
    this.giftValueInYuan = false,
    this.sizing = ChatSizing.standard,
    this.translatedText,
    this.translationOnTop = false,
    this.chatDisplayMode = TranslationDisplayMode.bilingual,
    super.key,
  });

  /// The line.
  final ChatLine line;

  /// The room's platform ([SiteIds]): Douyu's levels have their own colours.
  final String platform;

  /// A mark before the name (the local interaction's "本地", U.2k).
  final Widget? tag;

  /// A stable sender mark supplied by the window-wide cached index.
  final MarkedChatUser? userMark;

  /// Compact line or card.
  final ChatListStyle style;

  /// Whether the line names its sender (the `showChatNames` setting).
  final bool showName;

  /// The platform's emoticons.
  final EmoteTable emotes;

  /// Opens copy and block (long press, right click).
  final VoidCallback? onActions;

  /// Copies the message (double tap).
  final VoidCallback? onCopy;

  /// The room's platform and streamer, for a gift line (A08.11).
  final GiftLineRoom giftRoom;

  /// A gift line writes its value in yuan ("礼物价值换算成元", A08.12).
  final bool giftValueInYuan;

  /// The list's text size and spacing ("列表文字大小", "行间距", A08.15):
  /// the text, the marks and the gaps of every kind of line but the system
  /// label's words.
  final ChatSizing sizing;

  /// Optional read-only sidecar translation rendered underneath chat/SC text.
  final String? translatedText;

  /// Whether translated chat text renders above the original line.
  final bool translationOnTop;

  /// Controls whether chat/SC displays bilingual, original only, or translation only.
  final TranslationDisplayMode chatDisplayMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final body = sizing.text(theme.textTheme.bodyLarge?.regular);
    // U.2k c10: a local danmaku or gift has its own line; both keep the
    // long press, right click and double tap (3.x; the gift's since A08.13).
    if (line.message case final message? when message.isLocal) {
      final local = LocalChatLine(message: message, showName: showName, sizing: sizing, merged: line.revision > 0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: onActions,
        onSecondaryTap: onActions,
        onDoubleTap: onCopy,
        child: local,
      );
    }
    switch (line.kind) {
      case ChatLineKind.system:
        // U.2a change 10: a small grey label in the middle; it keeps its
        // small size (a label, not a message), only its gap follows.
        return Padding(
          key: const ValueKey('live-play-system-line'),
          padding: EdgeInsets.symmetric(vertical: sizing.gap(4)),
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Text(
                  line.text,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.regular.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
        );
      case ChatLineKind.notice:
        final hasNoticeTranslation =
            (translatedText?.isNotEmpty ?? false) && chatDisplayMode != TranslationDisplayMode.sourceOnly;
        final noticeInk = scheme.onSecondaryContainer;
        final noticeBody = body?.copyWith(color: noticeInk);
        return Container(
          margin: EdgeInsets.symmetric(vertical: sizing.gap(3)),
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: sizing.gap(4)),
          decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(6)),
          child: Row(
            crossAxisAlignment: hasNoticeTranslation ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              Padding(
                padding: EdgeInsets.only(top: hasNoticeTranslation ? 2 : 0),
                child: Icon(AppIcons.chatNotice, size: 16 * sizing.scaleIn(theme), color: noticeInk),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: !hasNoticeTranslation
                    ? Text(line.text, style: noticeBody)
                    : chatDisplayMode == TranslationDisplayMode.targetOnly
                    ? Text.rich(
                        TextSpan(
                          children: [
                            chatInline(ChatTranslationBadge(ink: noticeInk)),
                            TextSpan(text: translatedText, style: noticeBody),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: translationOnTop
                            ? [
                                Text.rich(
                                  TextSpan(
                                    children: [
                                      chatInline(ChatTranslationBadge(ink: noticeInk)),
                                      TextSpan(text: translatedText, style: noticeBody),
                                    ],
                                  ),
                                ),
                                ChatOriginalNote(
                                  ink: noticeInk,
                                  child: Text(
                                    line.text,
                                    style: noticeBody?.copyWith(
                                      fontSize: (noticeBody.fontSize ?? 14) - 1.5,
                                      color: noticeInk.withValues(alpha: 0.78),
                                    ),
                                  ),
                                ),
                              ]
                            : [
                                Text(line.text, style: noticeBody),
                                ChatTranslationNote(
                                  text: translatedText!,
                                  ink: noticeInk,
                                  fontSize: (noticeBody?.fontSize ?? 14) - 1.5,
                                ),
                              ],
                      ),
              ),
            ],
          ),
        );
      case ChatLineKind.gift:
        // A08.11: one gift line for every platform (gift_line.dart).
        return giftLineOf(
          line,
          style: style,
          showName: showName,
          room: giftRoom,
          lead: _lead(Theme.of(context), line.message!),
          valueInYuan: giftValueInYuan,
          sizing: sizing,
          onActions: onActions,
          onCopy: onCopy,
        );
      case ChatLineKind.superChat:
        final superChat = line.superChat!;
        final background = parsePlatformColor(superChat.backgroundColor) ?? scheme.tertiaryContainer;
        final ink = InkOnColor.on(background);
        final name = showName ? superChat.userName.trim() : '';
        final scRich = Text.rich(
          TextSpan(
            children: [
              // The card's own ink: the name role's weight, not its colour.
              if (name.isNotEmpty) TextSpan(text: '$name · ', style: ChatText.name(theme, ink, sizing)),
              TextSpan(
                text: '${superChatPrice(superChat)}${ChatText.nameEnd}',
                style: ChatText.name(theme, ink, sizing),
              ),
              TextSpan(
                text: superChat.message,
                style: body?.copyWith(color: ink),
              ),
            ],
          ),
        );
        return Container(
          key: const ValueKey('live-play-super-chat-line'),
          margin: EdgeInsets.symmetric(vertical: sizing.gap(3)),
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: sizing.gap(4)),
          decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(6)),
          child: (translatedText?.isNotEmpty ?? false) && chatDisplayMode != TranslationDisplayMode.sourceOnly
              ? (chatDisplayMode == TranslationDisplayMode.targetOnly
                    ? Text.rich(
                        TextSpan(
                          children: [
                            if (name.isNotEmpty) TextSpan(text: '$name · ', style: ChatText.name(theme, ink, sizing)),
                            TextSpan(
                              text: '${superChatPrice(superChat)}${ChatText.nameEnd}',
                              style: ChatText.name(theme, ink, sizing),
                            ),
                            chatInline(ChatTranslationBadge(ink: ink)),
                            TextSpan(
                              text: translatedText,
                              style: body?.copyWith(color: ink),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: translationOnTop
                            ? [
                                Text.rich(
                                  TextSpan(
                                    children: [
                                      if (name.isNotEmpty)
                                        TextSpan(text: '$name · ', style: ChatText.name(theme, ink, sizing)),
                                      TextSpan(
                                        text: '${superChatPrice(superChat)}${ChatText.nameEnd}',
                                        style: ChatText.name(theme, ink, sizing),
                                      ),
                                      chatInline(ChatTranslationBadge(ink: ink)),
                                      TextSpan(
                                        text: translatedText,
                                        style: body?.copyWith(color: ink),
                                      ),
                                    ],
                                  ),
                                ),
                                ChatOriginalNote(
                                  ink: ink,
                                  child: Text(
                                    superChat.message,
                                    style: body?.copyWith(
                                      fontSize: (body.fontSize ?? 14) - 1.5,
                                      color: ink.withValues(alpha: 0.78),
                                    ),
                                  ),
                                ),
                              ]
                            : [
                                scRich,
                                ChatTranslationNote(
                                  text: translatedText!,
                                  ink: ink,
                                  fontSize: (body?.fontSize ?? 14) - 1.5,
                                ),
                              ],
                      ))
              : scRich,
        );
      case ChatLineKind.chat:
        final message = line.message!;
        final text = style == ChatListStyle.card ? _card(context, message) : _compact(context, message);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: onActions,
          onSecondaryTap: onActions,
          onDoubleTap: onCopy,
          child: text,
        );
    }
  }

  /// G5: what comes before the name, in one order on both styles.
  List<InlineSpan> _lead(ThemeData theme, LiveMessage message, [Color? background]) => [
    if (userMark case final mark?)
      TextSpan(
        text: '★ ',
        style: ChatText.name(
          theme,
          _readableOn(userMarkColor(mark, theme.colorScheme), background ?? theme.colorScheme.surface),
          sizing,
        )?.copyWith(fontWeight: FontWeight.w600),
      ),
    if (tag case final mark?) ...[chatInline(mark), const TextSpan(text: ' ')],
    // B-16 (E06.2 c3): a PK partner room's viewer, in the block of "本地".
    if (message.isFromOtherRoom)
      chatInline(
        ChatChip(
          key: const ValueKey('live-play-chat-other-room'),
          text: i18n('danmaku_other_room'),
          background: theme.colorScheme.tertiaryContainer,
          style: ChatChip.styleOf(theme, sizing)?.copyWith(color: theme.colorScheme.onTertiaryContainer),
        ),
      ),
    if (showName) ...[
      ..._badges(theme, message),
      ..._fans(theme, message, background ?? theme.colorScheme.surface),
      ..._level(theme, message, background ?? theme.colorScheme.surface),
    ],
  ];

  /// B-14 (E06.2 c2): the platform's badges before the name, in its order.
  List<InlineSpan> _badges(ThemeData theme, LiveMessage message) => [
    for (final (index, badge) in message.badges.indexed)
      if (badge.url.trim().isNotEmpty)
        chatInline(
          ChatBadge(
            key: ValueKey('live-play-chat-badge-$index'),
            url: badge.url.trim(),
            height: ChatBadge.height * sizing.scaleIn(theme),
          ),
        ),
  ];

  /// B06 c2: the fan medal ("粉丝牌 等级"), in the same block as the other
  /// marks (A08.10 G5). The shared [FanBadgeView] owns the drawing; this line
  /// supplies the site's native colours or level palette.
  List<InlineSpan> _fans(ThemeData theme, LiveMessage message, Color background) {
    final fans = message.fansName.trim();
    if (fans.isEmpty) return const [];
    final level = message.fansLevel.trim();
    final levelNumber = int.tryParse(level);
    final dark = theme.brightness == Brightness.dark;
    final tierColor = platform == SiteIds.douyu
        ? douyuFanBadgeColor(levelNumber ?? 0, dark: dark)
        : platform == SiteIds.huya
        ? huyaFanBadgeColor(levelNumber ?? 0, dark: dark)
        : null;
    return [
      chatInline(
        FanBadgeView(
          chipKey: const ValueKey('live-play-chat-fans'),
          theme: theme,
          sizing: sizing,
          name: fans,
          level: level,
          nativeColors: message.fansColors,
          color: tierColor,
          look: platform == SiteIds.douyu || platform == SiteIds.huya ? FanBadgeLook.tinted : FanBadgeLook.gradient,
          background: background,
        ),
      ),
    ];
  }

  /// The provided sender level before the name. Douyu keeps its native
  /// palette; other platforms use the readable neutral text role.
  List<InlineSpan> _level(ThemeData theme, LiveMessage message, Color background) {
    final level = chatUserLevel(message);
    if (level.isEmpty) return const [];
    final color = _readableOn(
      platform == SiteIds.douyu
          ? douyuUserLevelColor(int.tryParse(level) ?? 0, dark: theme.brightness == Brightness.dark)
          : theme.colorScheme.onSurfaceVariant,
      background,
    );
    final style = sizing.piece(
      theme.textTheme.labelSmall?.copyWith(fontSize: 11, height: 1.2, fontWeight: FontWeight.w600, color: color),
      theme,
    );
    return [
      TextSpan(
        text: 'Lv.$level ',
        semanticsLabel: '${i18n('danmaku_user_level', args: {'level': level})} ',
        style: style,
      ),
    ];
  }

  /// The name ("用户名：") in the name role, or nothing.
  List<InlineSpan> _name(ThemeData theme, LiveMessage message, Color background) {
    final name = message.userName.trim();
    if (!showName || name.isEmpty) return const [];
    return [
      TextSpan(
        text: '$name${ChatText.nameEnd}',
        style: ChatText.name(
          theme,
          userMark == null
              ? chatNameInk(message, background, theme.colorScheme)
              : _readableOn(userMarkColor(userMark!, theme.colorScheme), background),
          sizing,
        ),
      ),
    ];
  }

  /// What was said, with the platform's emoticons, in the content role.
  InlineSpan _words(ThemeData theme) => chatInline(
    EmoteText(line.segments(emotes), style: ChatText.content(theme, sizing: sizing)),
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
  );

  /// U.2a change 11, A08.10: "用户名：" in the name role (readable on the
  /// panel's surface, B08), then the message in the content role.
  Widget _translatedChatColumn(ThemeData theme, LiveMessage message, Color ground) {
    final leadAndName = [..._lead(theme, message, ground), ..._name(theme, message, ground)];
    final contentStyle = ChatText.content(theme, sizing: sizing);
    if (chatDisplayMode == TranslationDisplayMode.targetOnly) {
      return Text.rich(
        TextSpan(
          children: [
            ...leadAndName,
            chatInline(const ChatTranslationBadge()),
            TextSpan(text: translatedText, style: contentStyle),
          ],
        ),
      );
    }
    if (translationOnTop) {
      final origStyle = contentStyle?.copyWith(
        fontSize: ((contentStyle.fontSize ?? 14) - 1.5).clamp(10.0, 22.0),
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.82),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: [
                ...leadAndName,
                chatInline(const ChatTranslationBadge()),
                TextSpan(text: translatedText, style: contentStyle),
              ],
            ),
          ),
          ChatOriginalNote(child: EmoteText(line.segments(emotes), style: origStyle)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(TextSpan(children: [...leadAndName, _words(theme)])),
        ChatTranslationNote(text: translatedText!),
      ],
    );
  }

  Widget _compact(BuildContext context, LiveMessage message) {
    final theme = Theme.of(context);
    final ground = theme.colorScheme.surface;
    return Padding(
      key: const ValueKey('live-play-chat-line'),
      padding: EdgeInsets.symmetric(vertical: sizing.gap(4)),
      child: (translatedText?.isNotEmpty ?? false) && chatDisplayMode != TranslationDisplayMode.sourceOnly
          ? _translatedChatColumn(theme, message, ground)
          : Text.rich(TextSpan(children: [..._lead(theme, message), ..._name(theme, message, ground), _words(theme)])),
    );
  }

  /// 3.x `DanmakuItem`, on the theme's surfaces instead of fixed white.
  /// With the sender's avatar (B06 c2: Bilibili's `user.base.face`) the
  /// avatar takes the dot's place. The dot keeps the message's colour; the
  /// name and the words take the same roles as the compact line (A08.10).
  Widget _card(BuildContext context, LiveMessage message) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ground = scheme.surfaceContainerLowest;
    final dot = chatNameColor(message.color, ground) ?? scheme.onSurface;
    final name = message.userName.trim();
    final avatar = switch (message.data) {
      DanmakuSender(:final avatar) when showName && avatar.isNotEmpty => avatar,
      _ => '',
    };
    // A08.15 c3: the dot and the avatar grow with the list's text size, not
    // with the system's (as before); the dot sits on a first line of that
    // size and spacing (6 from the top at the theme's).
    final scale = sizing.scaleIn(theme);
    final dotSize = 8 * scale;
    final words = ChatText.content(theme, sizing: sizing);
    final first = (words?.fontSize ?? 14) * (words?.height ?? 1.5);
    return Padding(
      key: const ValueKey('live-play-chat-card'),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: sizing.gap(4)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ground,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: scheme.outlineVariant, width: 0.5),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: sizing.gap(8)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (avatar.isEmpty)
                Container(
                  key: const ValueKey('live-play-chat-dot'),
                  width: dotSize,
                  height: dotSize,
                  margin: EdgeInsets.only(top: math.max(0, ((first - dotSize) / 2).floorToDouble()), right: 10),
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                )
              else
                Padding(
                  key: const ValueKey('live-play-chat-avatar'),
                  padding: const EdgeInsets.only(right: 8),
                  child: CommonAvatar(avatarUrl: avatar, radius: 12 * scale, fallbackName: name),
                ),
              Expanded(
                child: (translatedText?.isNotEmpty ?? false)
                    ? _translatedChatColumn(theme, message, ground)
                    : Text.rich(
                        TextSpan(
                          children: [..._lead(theme, message, ground), ..._name(theme, message, ground), _words(theme)],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A badge the platform shows before a sender's name (B-14: 17LIVE's
/// prefix, attendance and level pictures; E06.2 c2): [height] high at its
/// own width, through the app's image cache. Nothing, and no gap, while it
/// loads or when it fails.
class ChatBadge extends StatelessWidget {
  /// Creates the badge of [url], [height] high (the list's text size makes
  /// it larger or smaller, A08.15 c3).
  const new({required this.url, double height = ChatBadge.height, super.key}) : size = height;

  /// The picture's address.
  final String url;

  /// This badge's height.
  final double size;

  /// The badge's height at the theme's text size.
  static const double height = 16;

  /// The gap after a badge that loaded.
  static const double gap = 4;

  Widget _picture(ImageProvider provider, int decoded) => Image(
    image: ResizeImage(provider, height: decoded),
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    gaplessPlayback: true,
    frameBuilder: (context, child, frame, _) => frame == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(right: gap),
            child: child,
          ),
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  @override
  Widget build(BuildContext context) {
    final decoded = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final inherited = LiveUiScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: imageCacheEpoch,
      builder: (context, epoch, _) {
        final manager = AppImageCache.manager;
        if (manager == null) return _picture(chatBadgeImage(url), decoded);
        return LiveUiScope(
          // Standalone chat tests/widgets may not have the app's outer scope.
          // Bind all image dependencies together; a replacement non-owned
          // manager must clear a factory belonging to the previous manager.
          config: LiveUiConfig(
            strings: inherited.strings,
            loadingStyle: inherited.loadingStyle,
            loadingColor: inherited.loadingColor,
            imageCacheManager: manager,
            imageHeaders: networkImageHeaders,
            imageRequestFactory: AppImageCache.imageRequestFactory,
            imageCacheEpoch: epoch,
          ),
          child: LiveNetworkImage(
            url: url,
            memCacheHeight: decoded,
            fit: BoxFit.contain,
            placeholder: (_) => const SizedBox.shrink(),
            error: (_) => const SizedBox.shrink(),
            imageBuilder: (_, provider) => _picture(provider, decoded),
          ),
        );
      },
    );
  }
}
