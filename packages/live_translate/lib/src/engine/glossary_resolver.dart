import 'dart:convert';

import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';

/// Resolves scoped glossary entries with strict `room > streamer > global`
/// precedence, language-pair binding, full-width normalization, and longest-match priority.
abstract final class GlossaryResolver {
  /// Resolves active scoped [GlossaryEntry] objects (`room > streamer > global`)
  /// preserving [GlossaryEntry.matchMode] (`word`, `exact`, `contains`, `regex`,
  /// `keepOriginal`) and [GlossaryEntry.caseSensitive] for full-fidelity matching.
  static List<GlossaryEntry> resolveEntries({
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
      if (entry.matchMode != GlossaryMatchMode.keepOriginal && _normLang(entry.targetLanguage) != normTarget) {
        continue;
      }
      final entrySource = _normLang(entry.sourceLanguage);
      if (normSource != 'auto' && entrySource != 'auto' && entrySource != normSource) {
        continue;
      }
      if (entry.matchMode == GlossaryMatchMode.regex && !GlossaryEntry.isValidRegexPattern(entry.sourceTerm)) {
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

    final out = <GlossaryEntry>[];
    final seenNormalized = <String>{};
    for (final entry in matched) {
      // Regex metacharacters (\d vs \D, \s vs \S, \w vs \W) are case-sensitive even when matching case-insensitively.
      final rawNorm = entry.matchMode == GlossaryMatchMode.regex
          ? entry.sourceTerm.trim()
          : normalizeTerm(entry.sourceTerm, caseSensitive: entry.caseSensitive);
      if (rawNorm.isEmpty) continue;
      final csTag = entry.caseSensitive ? 'cs' : 'ci';
      final key = '${entry.matchMode.name}:$csTag:$rawNorm';
      if (seenNormalized.add(key)) {
        out.add(entry);
      }
    }
    return List.unmodifiable(out);
  }

  /// Resolves active glossary terms for the requested language pair and room/streamer context.
  static Map<String, String> resolve({
    required List<GlossaryEntry> entries,
    required String sourceLanguage,
    required String targetLanguage,
    String roomKey = '',
    String streamerKey = '',
  }) {
    final resolved = resolveEntries(
      entries: entries,
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
      roomKey: roomKey,
      streamerKey: streamerKey,
    );
    final out = <String, String>{};
    for (final entry in resolved) {
      out[entry.sourceTerm] = entry.matchMode == GlossaryMatchMode.keepOriginal ? entry.sourceTerm : entry.targetTerm;
    }
    return out;
  }

  /// Computes a deterministic, collision-free fingerprint of rich [GlossaryEntry] rules for cache keying.
  static String fingerprintEntries(List<GlossaryEntry> entries) {
    if (entries.isEmpty) return 'empty';
    final sorted = List<GlossaryEntry>.of(entries)
      ..sort((a, b) {
        final c1 = a.sourceTerm.compareTo(b.sourceTerm);
        if (c1 != 0) return c1;
        final c2 = a.matchMode.name.compareTo(b.matchMode.name);
        if (c2 != 0) return c2;
        final c3 = (a.caseSensitive ? 1 : 0).compareTo(b.caseSensitive ? 1 : 0);
        return c3 != 0 ? c3 : a.targetTerm.compareTo(b.targetTerm);
      });
    return jsonEncode([
      for (final e in sorted) [e.matchMode.name, e.caseSensitive, e.sourceTerm, e.targetTerm],
    ]);
  }

  /// Computes a deterministic, collision-free fingerprint of a resolved glossary map for cache keying.
  static String fingerprint(Map<String, String> resolvedGlossary) {
    if (resolvedGlossary.isEmpty) return 'empty';
    final keys = resolvedGlossary.keys.toList()..sort();
    return jsonEncode([
      for (final k in keys) [k, resolvedGlossary[k]],
    ]);
  }

  /// Merges [incoming] entries into [existing] according to [policy].
  static List<GlossaryEntry> mergeImport({
    required List<GlossaryEntry> existing,
    required List<GlossaryEntry> incoming,
    required GlossaryImportConflictPolicy policy,
  }) {
    String conflictKey(GlossaryEntry e) {
      final termKey = e.matchMode == GlossaryMatchMode.regex
          ? e.sourceTerm.trim()
          : normalizeTerm(e.sourceTerm, caseSensitive: e.caseSensitive);
      return '${e.scope.name}|${e.roomKey}|${e.streamerKey}|'
          '${_normLang(e.sourceLanguage)}>${_normLang(e.targetLanguage)}|'
          '${e.matchMode.name}|${e.caseSensitive ? 'cs' : 'ci'}|$termKey';
    }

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
