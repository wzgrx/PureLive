import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';

/// Resolves scoped glossary entries with strict `room > streamer > global`
/// precedence, language-pair binding, full-width normalization, and longest-match priority.
abstract final class GlossaryResolver {
  /// Resolves active glossary terms for the requested language pair and room/streamer context.
  static Map<String, String> resolve({
    required List<GlossaryEntry> entries,
    required String sourceLanguage,
    required String targetLanguage,
    String roomKey = '',
    String streamerKey = '',
  }) {
    final normSource = _normLang(sourceLanguage);
    final normTarget = _normLang(targetLanguage);
    final matched = <GlossaryEntry>[];

    for (final entry in entries) {
      if (_normLang(entry.targetLanguage) != normTarget) continue;
      final entrySource = _normLang(entry.sourceLanguage);
      if (normSource != 'auto' && entrySource != 'auto' && entrySource != normSource) {
        continue;
      }
      final scopeMatches = switch (entry.scope) {
        GlossaryScope.global => true,
        GlossaryScope.streamer => streamerKey.isNotEmpty && entry.streamerKey == streamerKey,
        GlossaryScope.room => roomKey.isNotEmpty && entry.roomKey == roomKey,
      };
      if (scopeMatches) matched.add(entry);
    }

    matched.sort((a, b) {
      final scopeCmp = _scopeRank(b.scope).compareTo(_scopeRank(a.scope));
      if (scopeCmp != 0) return scopeCmp;
      return b.sourceTerm.length.compareTo(a.sourceTerm.length);
    });

    final out = <String, String>{};
    final seenNormalized = <String>{};
    for (final entry in matched) {
      final normTerm = normalizeTerm(entry.sourceTerm, caseSensitive: entry.caseSensitive);
      if (normTerm.isEmpty) continue;
      if (seenNormalized.add(normTerm)) {
        out[entry.sourceTerm] = entry.targetTerm;
      }
    }
    return out;
  }

  /// Computes a deterministic fingerprint of a resolved glossary map for cache keying.
  static String fingerprint(Map<String, String> resolvedGlossary) {
    if (resolvedGlossary.isEmpty) return 'empty';
    final keys = resolvedGlossary.keys.toList()..sort();
    final buf = StringBuffer();
    for (final k in keys) {
      buf
        ..write(k)
        ..write('=')
        ..write(resolvedGlossary[k])
        ..write(';');
    }
    return buf.toString();
  }

  /// Merges [incoming] entries into [existing] according to [policy].
  static List<GlossaryEntry> mergeImport({
    required List<GlossaryEntry> existing,
    required List<GlossaryEntry> incoming,
    required GlossaryImportConflictPolicy policy,
  }) {
    String conflictKey(GlossaryEntry e) =>
        '${e.scope.name}|${e.roomKey}|${e.streamerKey}|'
        '${_normLang(e.sourceLanguage)}>${_normLang(e.targetLanguage)}|'
        '${normalizeTerm(e.sourceTerm, caseSensitive: e.caseSensitive)}';

    final byKey = <String, GlossaryEntry>{for (final e in existing) conflictKey(e): e};

    for (final item in incoming) {
      final k = conflictKey(item);
      if (!byKey.containsKey(k)) {
        byKey[k] = item;
      } else {
        switch (policy) {
          case GlossaryImportConflictPolicy.overwrite:
            byKey[k] = item;
          case GlossaryImportConflictPolicy.keepExisting:
          case GlossaryImportConflictPolicy.skip:
            break;
        }
      }
    }
    return List.unmodifiable(byKey.values);
  }

  /// Normalizes full-width ASCII characters to half-width and collapses whitespace.
  static String normalizeTerm(String input, {bool caseSensitive = false}) {
    final buf = StringBuffer();
    for (final rune in input.trim().runes) {
      if (rune == 0x3000) {
        buf.writeCharCode(0x20);
      } else if (rune >= 0xFF01 && rune <= 0xFF5E) {
        buf.writeCharCode(rune - 0xFEE0);
      } else {
        buf.writeCharCode(rune);
      }
    }
    final collapsed = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return caseSensitive ? collapsed : collapsed.toLowerCase();
  }

  static String _normLang(String lang) => lang.trim().toLowerCase();

  static int _scopeRank(GlossaryScope scope) => switch (scope) {
    GlossaryScope.global => 0,
    GlossaryScope.streamer => 1,
    GlossaryScope.room => 2,
  };
}
