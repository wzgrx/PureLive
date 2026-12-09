part of 'chat_list.dart';

/// The contrast a name in a viewer's colour keeps on its background (WCAG
/// AA for body text).
const double chatNameContrast = 4.5;

/// The WCAG contrast ratio of [a] and [b] (1 to 21), both taken opaque.
double contrastRatio(Color a, Color b) {
  final la = a.withValues(alpha: 1).computeLuminance();
  final lb = b.withValues(alpha: 1).computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

final Map<(int, int), Color> _readableNames = {};

/// The colour a viewer gave their message, for their name on [background]
/// (B08, audit B-5): the colour itself when it reads at [chatNameContrast],
/// else darker step by step on a light background (lighter on a dark one)
/// until it does. 3.x set every colour to one lightness, which left yellow
/// at 1.6:1 on white. Null for plain white or black messages, which take
/// the theme's colours.
Color? chatNameColor(LiveMessageColor color, Color background) {
  if (color == LiveMessageColor.white || (color.r == 0 && color.g == 0 && color.b == 0)) return null;
  final ground = background.withValues(alpha: 1);
  final key = ((color.r << 16) | (color.g << 8) | color.b, ground.toARGB32());
  if (_readableNames[key] case final known?) return known;
  if (_readableNames.length >= 512) _readableNames.clear();
  return _readableNames[key] = _readableOn(Color.fromARGB(255, color.r, color.g, color.b), ground);
}

Color _readableOn(Color color, Color background) {
  if (contrastRatio(color, background) >= chatNameContrast) return color;
  // Towards black or white, whichever the background stands further from
  // (one of them always reaches 4.5:1).
  final luminance = background.computeLuminance();
  final darker = (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05);
  final hsl = HSLColor.fromColor(color);
  var lightness = hsl.lightness;
  while (true) {
    lightness = (lightness + (darker ? -0.01 : 0.01)).clamp(0.0, 1.0);
    final next = hsl.withLightness(lightness).toColor();
    if (contrastRatio(next, background) >= chatNameContrast || lightness == 0 || lightness == 1) return next;
  }
}

/// The colour of [message]'s sender name on [background] (A08.10 G3, the
/// same rule on every line that names a sender): the platform's name colour
/// (B-14: 17LIVE), else the message's own colour (a coloured danmaku), each
/// made readable by [chatNameColor]; plain white or black ones take the
/// name role's secondary ink.
Color chatNameInk(LiveMessage message, Color background, ColorScheme scheme) =>
    chatNameColor(message.nameColor ?? message.color, background) ?? scheme.onSurfaceVariant;

/// The text a double tap copies (3.x: "用户名: 内容"). A local gift's words
/// already start with the name ("Pure Live 送出 辣条 ×1", A08.13); a
/// platform's gift is copied as its line says it, "名字: 送出 小心心 ×3"
/// (A08.11 c7).
String chatCopyText(LiveMessage message) {
  final name = chatSenderName(message);
  final words = chatMessageWords(message);
  return name.isEmpty ? words : '$name: $words';
}

/// What [message] says without its sender: a platform's gift in the gift
/// line's words ("送出 小心心 ×3", A08.11), anything else its text.
String chatMessageWords(LiveMessage message) => switch (message.gift) {
  final gift? when !message.isLocal => giftSentence(gift),
  _ => message.message,
};

/// The name shown before [message]'s words in its panel and copied with
/// them: none for a local gift, whose words name the sender (U.2k c10).
String chatSenderName(LiveMessage message) =>
    message.isLocal && message.type == LiveMessageType.gift ? '' : message.userName.trim();

/// Whether [line] has the long press, right click and double tap: a chat
/// line, a local gift's (A08.13; 3.x's local gift was a danmaku card) and a
/// platform's gift (A08.11 c7: copy, block the sender or the gift's name).
bool chatLineActionable(ChatLine line) =>
    line.message != null && (line.kind == ChatLineKind.chat || line.kind == ChatLineKind.gift);

final RegExp _chatLevelPrefix = RegExp(r'^lv\.?\s*', caseSensitive: false);

/// Normalized display level for [message] without a leading `Lv.` prefix, or
/// empty when absent or non-positive (`<= 0`).
String chatUserLevel(LiveMessage message) {
  var raw = message.userLevel.trim();
  if (raw.isEmpty) {
    final value = message.userLevelValue;
    return value != null && value > 0 ? '$value' : '';
  }
  raw = raw.replaceFirst(_chatLevelPrefix, '').trim();
  if (raw.isEmpty) return '';
  final parsed = int.tryParse(raw);
  if (parsed != null) return parsed > 0 ? '$parsed' : '';
  return raw;
}

/// The picture of a chat badge at [url]: the app's image cache (its proxy
/// and headers) when it is installed, else a plain request.
ImageProvider chatBadgeImage(String url) => switch (AppImageCache.manager) {
  final manager? => CachedNetworkImageProvider(url, cacheManager: manager, headers: networkImageHeaders(url)),
  null => NetworkImage(url, headers: networkImageHeaders(url)),
};

/// A colour the platform sent as `#RRGGBB` or `AARRGGBB`, or null.
Color? parsePlatformColor(String text) {
  final hex = text.trim().replaceFirst('#', '');
  final value = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
  return value == null ? null : Color(value);
}

/// The price as shown (D07.2, `superChatPriceLabel`): the platform's text,
/// else the number in the platform's unit in the app's words ("30 元",
/// "1000 六币"; [giftUnitText]), else the bare number. 3.x wrote `￥price`
/// for every platform, though only Bilibili, Douyu and Huya count yuan.
String superChatPrice(LiveSuperChatMessage superChat) =>
    superChatPriceLabel(superChat.price, superChat.unit, superChat.priceText, unitText: giftUnitText);
