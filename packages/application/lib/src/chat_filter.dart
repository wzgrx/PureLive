import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';

enum BlockReason { author, keyword, color, level, shape, automatic, repeat, similar }

/// One instance per room visit. Settings changes don't reset the counters.
/// No SQLite calls, pattern compilation or preference decoding in the hot path.
final class ChatFilter {
  ChatFilter(this.library) { reload(); }
  final Library library;
  final counts = <BlockReason,int>{};
  final _clock = Stopwatch()..start();
  final _exact = <String,int>{};
  final _near = ListQueue<(int,Set<int>)>();
  final _options = <String,Object>{};
  final _keywords = _WordIndex();
  final _patterns = <RegExp>[];
  final ignoredPatterns = <String>{};
  Set<String> _authors = {};
  int get blocked => counts.values.fold(0,(a,b) => a+b);

  static List<String> list(Library lib,String key) {
    final raw = lib.preference(key);
    if (raw is! List) return [];
    return raw.whereType<String>().map((s) => s.trim())
        .where((s) => s.isNotEmpty && s.length <= 500).take(10000).toList();
  }

  static bool masked(String name) => RegExp(r'[*＊]{2,}').hasMatch(name);

  /// Only simple, bounded expressions are compiled on the UI isolate.
  /// Reject grouped quantifiers and backreferences, retaining the original
  /// rule for display and editing in the block manager.
  static RegExp? pattern(String rule) {
    if (rule.length < 3 || rule.length > 130 || !rule.startsWith('/') || !rule.endsWith('/')) return null;
    final source = rule.substring(1,rule.length-1);
    final syntax = source.replaceAll(RegExp(r'\\[^0-9k]'),'');
    if (RegExp(r'[(){}]|\\[0-9k]').hasMatch(syntax) ||
        RegExp(r'[*+?]').allMatches(syntax).length > 1) return null;
    try {
      final regex = RegExp(source,caseSensitive:false,unicode:true);
      return regex.hasMatch('') ? null : regex;
    } on FormatException { return null; }
  }

  void reload() {
    _options.clear();
    for (final key in [
      'blockLongDanmaku','blockLongDanmakuLength','blockEmoteOnlyDanmaku','danmakuColoredOnly',
      'danmakuMinUserLevel','danmakuMinFansLevel','filterDouyuSuspectedAutomatedMessages',
      'collapseRepeatedDanmaku','repeatedDanmakuWindowSeconds','enableDanmakuSimilarityFilter',
      'danmakuSimilarityThreshold','danmakuSimilarityMaxCacheSize','danmakuSimilarityCacheDuration',
    ]) {
      _options[key] = preferenceRules[key]!.normalize(library.preference(key));
    }
    _authors = list(library,'blockedDanmakuUsers').where((s) => !masked(s)).map((s) => s.toLowerCase()).toSet();
    _keywords.clear();
    _patterns.clear();
    ignoredPatterns.clear();
    for (final rule in list(library,'shieldList')) {
      if (rule.startsWith('/') && rule.endsWith('/') && rule.length > 1) {
        final compiled = pattern(rule);
        if (compiled == null || _patterns.length == 64) {
          ignoredPatterns.add(rule);
        } else {
          _patterns.add(compiled);
        }
      } else {
        _keywords.add(rule.toLowerCase());
      }
    }
    _keywords.build();
    resetDuplicates();
  }

  // A seek can play the same cue again without changing any filter settings.
  void resetDuplicates() {
    _near.clear();
    _exact.clear();
  }

  bool flag(String key) => _options[key] == true;
  int limit(String key) => _options[key] as int;

  BlockReason? _blocked(ChatEvent e) {
    if (_authors.isNotEmpty && _authors.contains(e.author.trim().toLowerCase())) return BlockReason.author;
    if (_keywords.matches(e.text.toLowerCase())) return BlockReason.keyword;
    if (_patterns.isNotEmpty) {
      final sample = e.text.length > 256 ? e.text.substring(0,256) : e.text;
      if (_patterns.any((pattern) => pattern.hasMatch(sample))) return BlockReason.keyword;
    }
    return null;
  }

  /// Overlay-only choices (colour, badge levels and line length) never
  /// remove a viewer's message from an otherwise complete transcript.
  bool recordable(ChatEvent event) {
    if (_blocked(event)!=null) return false;
    if (event.kind!=ChatKind.text) return true;
    if (event.automated && flag('filterDouyuSuspectedAutomatedMessages')) return false;
    return _duplicate(event.text)==null;
  }

  BlockReason? _content(ChatEvent e) {
    if (e.attributedNotice) return _blocked(e);
    if (e.kind != ChatKind.text && e.kind != ChatKind.gift) return null;
    final rejected=_blocked(e);
    if (rejected!=null || e.kind==ChatKind.gift) return rejected;
    if (flag('danmakuColoredOnly') && (e.color & 0xffffff) == 0xffffff) return BlockReason.color;
    bool below(int? n,String key) => n != null && n >= 0 && n < limit(key);
    if (below(e.userLevel,'danmakuMinUserLevel') || below(e.fansLevel,'danmakuMinFansLevel')) {
      return BlockReason.level;
    }
    if (e.automated && flag('filterDouyuSuspectedAutomatedMessages')) return BlockReason.automatic;
    if (flag('blockLongDanmaku') && e.text.runes.length > limit('blockLongDanmakuLength')) return BlockReason.shape;
    if (flag('blockEmoteOnlyDanmaku')) {
      final plain = e.withoutPictures.trim();
      if ((plain.isEmpty && e.emotes.isNotEmpty) || _emoji.hasMatch(plain)) return BlockReason.shape;
    }
    return null;
  }

  static final _emoji = RegExp(
    r'^(?:\[[^\[\]\n]{1,20}\]|[\u{1f000}-\u{1faff}\u2600-\u27bf\ufe0f\u200d\s])+$', unicode:true);
  static final _spaces = RegExp(r'[\s!,?。！？.，]+');

  bool existing(ChatEvent event) => _content(event) == null;

  bool accepts(ChatEvent event) {
    final reason = _content(event) ?? (event.kind == ChatKind.text ? _duplicate(event.text) : null);
    if (reason == null) return true;
    counts.update(reason,(n) => n+1,ifAbsent:() => 1);
    return false;
  }

  BlockReason? _duplicate(String raw) {
    final exact = flag('collapseRepeatedDanmaku'), near = flag('enableDanmakuSimilarityFilter');
    if (!exact && !near) return null;
    final now = _clock.elapsedMilliseconds;
    final key = raw.trim().toLowerCase();
    if (exact) {
      final window = limit('repeatedDanmakuWindowSeconds') * 1000;
      while (_exact.isNotEmpty && now - _exact.values.first >= window) {
        _exact.remove(_exact.keys.first);
      }
      if (_exact.containsKey(key)) return BlockReason.repeat;
      if (_exact.length >= 2048) _exact.remove(_exact.keys.first);
      _exact[key] = now;
    }
    if (!near) return null;
    final runes = key.replaceAll(_spaces,'').runes.take(180).toList();
    if (runes.length < 2) return null;
    final pairs = <int>{for (int i=1;i<runes.length;i++) (runes[i-1] << 21) | runes[i]};
    while (_near.isNotEmpty && now - _near.first.$1 >= limit('danmakuSimilarityCacheDuration')*1000) {
      _near.removeFirst();
    }
    final threshold = limit('danmakuSimilarityThreshold');
    for (final item in _near) {
      final other = item.$2;
      final needed = (threshold * (other.length + pairs.length) + 199) ~/ 200;
      if (needed > other.length || needed > pairs.length) continue;
      int hits = 0, left = pairs.length;
      for (final value in pairs) {
        if (other.contains(value) && ++hits >= needed) return BlockReason.similar;
        if (--left + hits < needed) break;
      }
    }
    _near.add((now,pairs));
    if (_near.length > limit('danmakuSimilarityMaxCacheSize')) _near.removeFirst();
    return null;
  }
}

/// Failure links let the common literal-word path scan each message once.
class _WordIndex {
  final nodes = [_Step()];
  void clear() { nodes..clear()..add(_Step()); }
  void add(String word) {
    int at = 0;
    for (final unit in word.codeUnits) {
      if (nodes.length > 131072) return;
      at = nodes[at].next.putIfAbsent(unit,() { nodes.add(_Step()); return nodes.length - 1; });
    }
    nodes[at].end = true;
  }

  int _advance(int state,int unit) {
    while (state != 0 && !nodes[state].next.containsKey(unit)) {
      state = nodes[state].suffix;
    }
    return nodes[state].next[unit] ?? 0;
  }

  void build() {
    final queue = ListQueue<int>.from(nodes.first.next.values);
    while (queue.isNotEmpty) {
      final head = nodes[queue.removeFirst()];
      for (final edge in head.next.entries) {
        final next = nodes[edge.value];
        next.suffix = _advance(head.suffix,edge.key);
        next.end |= nodes[next.suffix].end;
        queue.add(edge.value);
      }
    }
  }

  bool matches(String text) {
    if (nodes.length == 1) return false;
    int at = 0;
    for (final unit in text.codeUnits) {
      at = _advance(at,unit);
      if (nodes[at].end) return true;
    }
    return false;
  }
}

final class _Step {
  final next = <int,int>{};
  bool end = false;
  int suffix = 0;
}
