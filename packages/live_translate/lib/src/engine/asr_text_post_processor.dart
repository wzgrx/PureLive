/// Text normalization shared by streaming ASR and chat translation.
abstract final class AsrTextPostProcessor {
  static final _spaces = RegExp(r'\s+');
  static final _cjkGap = RegExp(
    r'(?<=[\u3040-\u30FF\u4E00-\u9FFF\u3000-\u303F\uFF00-\uFFEF]) (?=[\u3040-\u30FF\u4E00-\u9FFF\u3000-\u303F\uFF00-\uFFEF])',
  );
  static final _grunt = RegExp(r'^(?:uhh?|umm?|ah|eh|hmm|er)[.!?,…。，！？]*$', caseSensitive: false);
  static final _musicMicroHallucination = RegExp(r'^(?:the|a|an|hm|mm|la)[.!?,…。，！？~～♪♫]*$', caseSensitive: false);
  static final _repeat = RegExp(
    r'\b(the|a|an|i|to|of|in|is|it)(?: \1\b)+'
    r"|\b([a-z]+(?:['’][a-z]+)*)(?: \2\b){3,}",
    caseSensitive: false,
  );
  static final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
  static final _tokens = RegExp(r'\p{Script=Latin}+|[.!?。！？]', unicode: true);
  static const _acronyms = {
    'USA',
    'UK',
    'FPS',
    'NPC',
    'API',
    'VPN',
    'GPU',
    'CPU',
    'AI',
    'GG',
    'LOL',
    'OMG',
    'WTF',
    'IRL',
    'VOD',
    'TTS',
    'DLC',
    'RPG',
    'PVP',
    'PVE',
    'OK',
    'ID',
    'HP',
    'MP',
    'XP',
    'KD',
    'MVP',
    'CS',
    'RTA',
    'BGM',
    'AFK',
    'OP',
    'DPS',
    'RNG',
    'MMR',
    'ELO',
    'LAN',
    'USB',
    'TV',
    'HD',
    'HDR',
    'EZ',
    'GGWP',
    'VIP',
    'DM',
    'PM',
    'EU',
    'NA',
    'KR',
    'JP',
    'CN',
    'HK',
    'TW',
    'SEA',
  };

  /// Applies the same cleanup to partials and finals so committing does not change casing.
  static String cleanSpeechText(String raw, {bool isFinal = false}) {
    final text = raw.trim().replaceAll(_spaces, ' ').replaceAll(_cjkGap, '');
    if (text.isEmpty || _grunt.hasMatch(text)) return '';
    if (isFinal && _musicMicroHallucination.hasMatch(text)) return '';
    final deduped = text.replaceAllMapped(_repeat, (match) {
      final word = match[1] ?? match[2]!;
      return word == 'i' ? 'I' : word;
    });
    if (_grunt.hasMatch(deduped)) return '';
    if (isFinal && _musicMicroHallucination.hasMatch(deduped)) return '';

    var letters = 0;
    var upper = 0;
    for (final match in _latin.allMatches(text)) {
      final letter = match[0]!;
      letters++;
      if (letter != letter.toLowerCase()) upper++;
    }
    if (letters < 4 || upper * 100 < letters * 85) return deduped;

    var sentenceStart = true;
    return deduped.replaceAllMapped(_tokens, (match) {
      final token = match[0]!;
      if (!_latin.hasMatch(token)) {
        sentenceStart = true;
        return token;
      }
      final capitalize = sentenceStart;
      sentenceStart = false;
      final upper = token.toUpperCase();
      if (upper == 'I' || _acronyms.contains(upper)) return upper;
      final lower = token.toLowerCase();
      return capitalize ? lower[0].toUpperCase() + lower.substring(1) : lower;
    });
  }

  static final _chzzkEmote = RegExp(r'\{:[^\{\}\s]{1,48}:\}');

  static final _emotes = RegExp(
    r'(?:\[[^\[\]\s]{1,32}\]|【[^【】\s]{1,32}】|:[\w+-]{1,32}:)(?:\s*(?:\[[^\[\]\s]{1,32}\]|【[^【】\s]{1,32}】|:[\w+-]{1,32}:))+'
    r'|\b(Kappa|PogChamp|Pog|LUL|KEKW|KappaPride|monkaS|PepeHands)(?:\s+\1\b)+'
    r'|(?:\p{Extended_Pictographic}[\uFE0F\u200D]*\s*){2,}',
    unicode: true,
  );

  static final _invisible = RegExp(r'[\u034F\u061C\u200B-\u200F\u2060\uFEFF\u{E0000}-\u{E007F}]+', unicode: true);

  /// Removes invisible anti-dup tags and emote runs from the translation input
  /// without changing the original displayed message.
  static String cleanChatForTranslation(String raw) => raw
      .replaceAll(_invisible, '')
      .replaceAll(_chzzkEmote, ' ')
      .replaceAll(_emotes, ' ')
      .trim()
      .replaceAll(_spaces, ' ');
}
