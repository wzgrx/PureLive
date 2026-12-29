/// Applies opt-in speech repairs without translating the source transcript.
final class AsrGlossaryCorrector {
  new _();

  static final _term = RegExp(r"^[\p{L}\p{N}][\p{L}\p{M}\p{N} '_-]*$", unicode: true);
  static final _cjk = RegExp(r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]', unicode: true);

  static Iterable<({String source, String? repair})> _terms(Map<String, String> glossary) sync* {
    for (final entry in glossary.entries.take(128)) {
      final key = entry.key.trim();
      final explicit = key.startsWith('asr:');
      final source = explicit ? key.substring(4).trim() : key;
      if (source.length > 64 || !_term.hasMatch(source)) continue;
      final target = entry.value.trim();
      final repair = explicit || source.toLowerCase() == target.toLowerCase();
      if (explicit && (target.length > 64 || !_term.hasMatch(target))) continue;
      yield (source: source, repair: repair ? target : null);
    }
  }

  /// Repairs spelling using the session glossary.
  static String apply(String text, Map<String, String> glossary) => repairSameScriptTerms(text, glossary);

  /// Only case corrections and explicit `asr:` pairs may change a transcript.
  static String repairSameScriptTerms(String text, Map<String, String> glossary) {
    final repairs = <String, String>{};
    for (final term in _terms(glossary)) {
      if (term.repair != null && term.source != term.repair) repairs[term.source.toLowerCase()] = term.repair!;
    }
    if (repairs.isEmpty || text.isEmpty) return text;
    final keys = repairs.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    final pattern = keys
        .map((key) {
          final literal = RegExp.escape(key);
          return _cjk.hasMatch(key) ? literal : '(?<![\\p{L}\\p{M}\\p{N}_])$literal(?![\\p{L}\\p{M}\\p{N}_])';
        })
        .join('|');
    // One pass prevents a repair from becoming the input of another rule.
    return text.replaceAllMapped(RegExp(pattern, caseSensitive: false, unicode: true), (match) {
      final word = match[0]!;
      return repairs[word.toLowerCase()] ?? word;
    });
  }

  /// Builds a deduplicated Sherpa hotword list, excluding translation targets.
  static String buildHotwordsContent(Map<String, String> glossary, {int maxTerms = 64}) {
    if (maxTerms <= 0) return '';
    final words = <String, String>{};
    for (final term in _terms(glossary)) {
      final word = term.repair ?? term.source;
      words[word.toLowerCase()] = word;
      if (words.length >= maxTerms) break;
    }
    return words.values.join('\n');
  }
}
