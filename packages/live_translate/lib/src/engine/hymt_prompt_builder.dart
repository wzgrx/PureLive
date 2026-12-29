import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/engine/hymt_language_catalog.dart';

export 'package:live_translate/src/engine/hymt_language_catalog.dart';

/// Chat formats used by the local Hy-MT models.
enum HyMtModelFamily {
  /// HY-MT1.5 and Hy-MT3 1.8B.
  hyMt18b,

  /// Hy-MT3 7B.
  hyMt3_7b,

  /// Hy-MT3 30B-A3B with reasoning disabled.
  hyMt3_30bA3b,
}

/// Builds Hy-MT prompts with stable prefixes for standalone utterances.
abstract final class HyMtPromptBuilder {
  /// Cache discriminator for the prompt templates.
  static const String templateVersion = 'hymt3-v1';

  /// Single-token delimiter when joined without spaces.
  static const String batchSeparator = '|||';

  /// Replacement for a literal delimiter in input text.
  static const String batchEscapeToken = '‖‖‖';

  /// Largest supported chat batch.
  static const int maxMicroBatchItems = 3;

  /// Resolves a target tag to its official code and names.
  static HyMtLanguageEntry? languageEntry(String tag) => HyMtLanguageCatalog.languageEntry(tag);

  /// Resolves the name used in the translation instruction.
  static String targetLanguageName(String tag) => HyMtLanguageCatalog.targetLanguageName(tag);

  /// Defaults to the 1.8B wrapper for existing callers.
  static HyMtModelFamily familyForModelId(String? modelId) {
    final id = modelId?.trim().toLowerCase() ?? '';
    if (id.startsWith('hy-mt3-7b')) return HyMtModelFamily.hyMt3_7b;
    if (id.startsWith('hy-mt3-30b')) return HyMtModelFamily.hyMt3_30bA3b;
    return HyMtModelFamily.hyMt18b;
  }

  static String _wrap(String body, String? modelId) => switch (familyForModelId(modelId)) {
    HyMtModelFamily.hyMt18b => '<｜hy_begin▁of▁sentence｜><｜hy_User｜>$body<｜hy_Assistant｜>',
    HyMtModelFamily.hyMt3_7b => '<|startoftext|>$body<|extra_0|>',
    HyMtModelFamily.hyMt3_30bA3b =>
      '<｜hy_begin▁of▁sentence｜><｜reasoning_mode｜>reasoning_effort:no_think'
          '<｜hy_User｜>$body<｜hy_Assistant｜><think></think>',
  };

  static final _controls = RegExp(
    r'<｜hy_(?:[^<>｜]*｜>)?|｜>|<｜reasoning_mode｜>|<\|(?:startoftext|eos|pad)\|>'
    r'|<\|extra_(?:[^<>|]*\|>)?|<eos:(?:[^<>]*>)?|</?think>',
    caseSensitive: false,
  );
  static final _whitespace = RegExp(r'\s+');

  /// Replace markers with spaces so adjacent fragments cannot form a new token.
  static String sanitizeInput(String raw) => raw.replaceAll(_controls, ' ').replaceAll(_whitespace, ' ').trim();

  static bool _isChinese(String tag) {
    final lower = tag.trim().toLowerCase();
    return lower.isEmpty || lower.startsWith('zh') || lower == 'yue';
  }

  static String _termsBlock(List<({String source, String target})> terms, {required bool chinese}) {
    if (terms.isEmpty) return '';
    final seen = <String>{};
    final lines = <String>[];
    for (final term in terms) {
      final src = sanitizeInput(term.source);
      final tgt = sanitizeInput(term.target);
      if (src.isEmpty || tgt.isEmpty || !seen.add(src)) continue;
      lines.add(chinese ? '$src 翻译成 $tgt' : '$src translates to $tgt');
      if (lines.length == 6) break;
    }
    if (lines.isEmpty) return '';
    final body = lines.join('\n');
    return chinese ? '参考下面的翻译：\n$body\n' : 'Reference the following translations:\n$body\n\n';
  }

  /// Use context only for final speech. Pass [allowContext] as false for chat and previews.
  static String buildPrompt({
    required String sourceText,
    required String targetLanguage,
    List<({String source, String target})> matchedTerms = const [],
    List<CommittedSentence> recentSentences = const [],
    String? modelId,
    bool allowContext = true,
  }) {
    final source = sanitizeInput(sourceText);
    final chinese = _isChinese(targetLanguage);
    final name = sanitizeInput(targetLanguageName(targetLanguage));
    final terms = _termsBlock(matchedTerms, chinese: chinese);

    // Never search past a rejected last sentence for older context.
    if (allowContext && recentSentences.isNotEmpty) {
      final previous = sanitizeInput(recentSentences.last.sourceText);
      final question = previous.endsWith('?') || previous.endsWith('？');
      if (previous.isNotEmpty &&
          previous.length <= 64 &&
          previous.toLowerCase() != source.toLowerCase() &&
          !(question && source.length <= 40)) {
        final body = chinese
            ? '【背景信息】\n$previous\n\n$terms请结合背景信息将以下文本翻译为$name，注意只需要输出翻译后的结果，不要额外解释：\n\n【待翻译文本】\n$source'
            : '[Background Information]\n$previous\n\n${terms}Please translate the following text into $name, '
                  'taking the provided background information into consideration. Note that you should only output '
                  'the translated result without any additional explanation:\n\n[Source Text]\n$source';
        return _wrap(body, modelId);
      }
    }

    final emphasis = terms.isEmpty ? 'should only' : 'must ONLY';
    final body = chinese
        ? '$terms将以下文本翻译为$name，注意只需要输出翻译后的结果，不要额外解释：\n\n$source'
        : '${terms}Translate the following text into $name. Note that you $emphasis output the translated result '
              'without any additional explanation:\n\n$source';
    return _wrap(body, modelId);
  }

  /// Returns null when chat items need individual translation.
  static String? buildMicroBatchPrompt({
    required List<String> items,
    required String targetLanguage,
    List<({String source, String target})> matchedTerms = const [],
    String? modelId,
  }) {
    if (items.length < 2 || items.length > maxMicroBatchItems) return null;
    final escaped = <String>[];
    for (final item in items) {
      final text = sanitizeInput(item);
      if (text.isEmpty || text.contains(batchEscapeToken)) return null;
      final escapedItem = text.replaceAll(batchSeparator, batchEscapeToken);
      if (escapedItem.startsWith('|') || escapedItem.endsWith('|')) return null;
      escaped.add(escapedItem);
    }
    final joined = escaped.join(batchSeparator);
    final chinese = _isChinese(targetLanguage);
    final name = sanitizeInput(targetLanguageName(targetLanguage));
    final terms = _termsBlock(matchedTerms, chinese: chinese);
    final body = chinese
        ? '请将以下文本准确翻译为$name。\n你必须在译文中保留等量的分隔符「|||」，绝对不可遗漏、转义或翻译该符号，并注意分隔符的位置，不要额外解释：\n\n$joined'
        : 'Please accurately translate the following text into $name.\n'
              'You must retain the exact same number of delimiters "|||" in the translation. '
              'Strictly do not omit, escape, or translate these symbols, and pay close attention to their placement. '
              'Output only the translation:\n\n$joined';
    return _wrap('$terms$body', modelId);
  }

  static final _thoughts = RegExp(r'<think>.*?(?:</think>|$)', dotAll: true, caseSensitive: false);
  static final _fragment = RegExp(r'<(?:｜hy_|\|extra_|eos:|/?think)[^<>]*$');

  static String _stripMarkers(String raw) =>
      raw.replaceAll(_thoughts, '').replaceAll(_fragment, '').replaceAll(_controls, '').trim();

  static String _unquote(String text) {
    if (text.length >= 2 &&
        ((text.startsWith('"') && text.endsWith('"')) || (text.startsWith('“') && text.endsWith('”')))) {
      final inner = text.substring(1, text.length - 1).trim();
      if (!inner.contains('"') && !inner.contains('“')) return inner;
    }
    return text;
  }

  /// Reject the whole batch if the model loses alignment or returns a blank item.
  static List<String>? parseMicroBatchOutput(String rawOutput, {required int expectedCount}) {
    final output = _unquote(_stripMarkers(rawOutput));
    if (output.contains('$batchSeparator|')) return null;
    final parts = output.split(batchSeparator);
    if (parts.length != expectedCount) return null;
    for (var i = 0; i < parts.length; i++) {
      final item = parts[i].trim().replaceAll(batchEscapeToken, batchSeparator);
      parts[i] = _unquote(item.replaceAll(_whitespace, ' '));
      if (parts[i].isEmpty) return null;
    }
    return parts;
  }

  /// Discard reasoning and trailing explanations from a single translation.
  static String cleanOutput(String raw) {
    var text = _stripMarkers(raw);
    final blank = text.indexOf('\n\n');
    if (blank > 0) text = text.substring(0, blank).trim();
    return _unquote(text.replaceAll(_whitespace, ' '));
  }
}
