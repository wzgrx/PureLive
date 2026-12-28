import 'package:live_translate/src/contracts/provider_contracts.dart';

/// Builds official Tencent Hunyuan `HY-MT1.5-1.8B` chat prompts with a stable
/// instruction prefix for maximal KV-cache prefix reuse across consecutive
/// livestream utterances, matched-only terminology intervention, and compact
/// rolling context.
abstract final class HyMtPromptBuilder {
  static const String _bos = '<｜hy_begin▁of▁sentence｜>';
  static const String _user = '<｜hy_User｜>';
  static const String _assistant = '<｜hy_Assistant｜>';

  /// Maps BCP-47 target language tags to natural target names understood by HY-MT1.5.
  static String targetLanguageName(String tag) {
    final lower = tag.trim().toLowerCase();
    if (lower == 'zh-tw' || lower == 'zh-hant' || lower == 'zh-hk') return '繁体中文';
    if (lower.startsWith('zh')) return '中文';
    if (lower.startsWith('en')) return 'English';
    if (lower.startsWith('ja')) return 'Japanese';
    if (lower.startsWith('ko')) return 'Korean';
    if (lower.startsWith('es')) return 'Spanish';
    if (lower.startsWith('fr')) return 'French';
    if (lower.startsWith('de')) return 'German';
    if (lower.startsWith('ru')) return 'Russian';
    if (lower.startsWith('th')) return 'Thai';
    if (lower.startsWith('vi')) return 'Vietnamese';
    if (lower.startsWith('id')) return 'Indonesian';
    return tag.trim().isEmpty ? '中文' : tag.trim();
  }

  /// Formats a single utterance translation prompt using Tencent's official
  /// `HY-MT1.5-1.8B` training templates:
  /// - Standard (`ZH ⇄ XX` / `XX ⇄ XX`): maximal KV-cache prefix reuse (~150-250ms TTFT)
  /// - Matched-only terminology (`参考下面的翻译：...` before instruction)
  /// - Official contextual translation (`{prevSource}\n参考上面的信息，把下面的文本翻译成...`)
  static String buildPrompt({
    required String sourceText,
    required String targetLanguage,
    List<({String source, String target})> matchedTerms = const [],
    List<CommittedSentence> recentSentences = const [],
  }) {
    final cleanedSource = sourceText.trim();
    final lowerTarget = targetLanguage.trim().toLowerCase();
    final isChineseTarget = lowerTarget.isEmpty || lowerTarget.startsWith('zh');
    final buf = StringBuffer()
      ..write(_bos)
      ..write(_user);

    // Official HY-MT1.5 contextual template expects raw prior source text BEFORE the instruction.
    // Inspect ONLY the immediately preceding sentence (never walk backward past long utterances
    // to resurrect stale old questions) and skip standalone questions before short phrases to
    // prevent 1.8B context-prefix echo and maximize KV-cache prefix stability.
    var prevSource = '';
    if (recentSentences.isNotEmpty) {
      final candidate = recentSentences.last.sourceText.trim();
      final looksLikeQuestion = candidate.endsWith('?') || candidate.endsWith('？');
      final sameAsCurrent = candidate.toLowerCase() == cleanedSource.toLowerCase();
      if (candidate.isNotEmpty &&
          candidate.length <= 64 &&
          !sameAsCurrent &&
          !(looksLikeQuestion && cleanedSource.length <= 40)) {
        prevSource = candidate;
      }
    }
    if (prevSource.isNotEmpty) {
      buf
        ..write(prevSource)
        ..write('\n');
    }

    // Official HY-MT1.5 terminology intervention block (matched-only terms, max 6, exact-case dedup).
    final validTerms = <({String source, String target})>[];
    if (matchedTerms.isNotEmpty) {
      final seen = <String>{};
      for (final term in matchedTerms) {
        if (validTerms.length >= 6) break;
        final src = term.source.trim();
        final tgt = term.target.trim();
        if (src.isEmpty || tgt.isEmpty || !seen.add(src)) continue;
        validTerms.add((source: src, target: tgt));
      }
    }
    if (validTerms.isNotEmpty) {
      buf.write(isChineseTarget ? '参考下面的翻译：\n' : 'Reference translation:\n');
      for (final term in validTerms) {
        buf
          ..write(term.source)
          ..write(isChineseTarget ? ' 翻译成 ' : ' => ')
          ..write(term.target)
          ..write('\n');
      }
    }

    if (isChineseTarget) {
      final zhName = targetLanguageName(targetLanguage);
      if (prevSource.isNotEmpty) {
        buf.write('参考上面的信息，把下面的文本翻译成$zhName，注意不需要翻译上文，也不要额外解释：\n\n');
      } else {
        buf.write('将以下文本翻译为$zhName，注意只需要输出翻译后的结果，不要额外解释：\n\n');
      }
    } else {
      final langName = targetLanguageName(targetLanguage);
      if (prevSource.isNotEmpty) {
        buf.write(
          'Based on the above context, translate the following segment into $langName, '
          'without translating the context or adding explanation:\n\n',
        );
      } else {
        buf.write('Translate the following segment into $langName, without additional explanation.\n\n');
      }
    }

    buf
      ..write(cleanedSource)
      ..write(_assistant);
    return buf.toString();
  }

  /// Cleans minor formatting artifacts from raw HY-MT1.5 output.
  static String cleanOutput(String raw) {
    var out = raw.trim();
    if (out.isEmpty) return '';
    // Strip stray special marker fragments if cut near EOS.
    final markerIdx = out.indexOf('<｜hy_');
    if (markerIdx >= 0) out = out.substring(0, markerIdx).trim();
    // Collapse accidental multi-line explanations to the first crisp line if empty line follows.
    final blankIdx = out.indexOf('\n\n');
    if (blankIdx > 0) out = out.substring(0, blankIdx).trim();
    out = out.replaceAll(RegExp(r'\s*\n+\s*'), ' ').trim();
    // Remove balanced surrounding ASCII quotes if model echoed them around a short phrase.
    if (out.length >= 2 && ((out.startsWith('"') && out.endsWith('"')) || (out.startsWith('“') && out.endsWith('”')))) {
      final inner = out.substring(1, out.length - 1).trim();
      if (inner.isNotEmpty && !inner.contains('"') && !inner.contains('“')) {
        out = inner;
      }
    }
    return out;
  }
}
