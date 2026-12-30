import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Formatting and audio bounds for Peel Listen 1.
abstract final class PeelTextFormatter {
  static final _space = RegExp(r'\s+');
  static final _letter = RegExp(r'\p{L}', unicode: true);
  static const _punctuation = {'<.>': '.', '<,>': ',', '<?>': '?', '<!>': '!'};

  /// Resolves decoder tags, leaving spoken numbers intact during previews.
  static String tidy(String raw, {bool finalOutput = false}) {
    final output = StringBuffer();
    var capitalize = false;
    var uppercase = false;
    for (final token in raw.split(_space)) {
      if (token.isEmpty) continue;
      if (token.startsWith('<') && token.endsWith('>')) {
        if (token == '<cap>') capitalize = true;
        if (token == '<upp>') uppercase = true;
        final mark = _punctuation[token];
        if (mark != null && output.isNotEmpty) output.write(mark);
        continue;
      }
      if (output.isNotEmpty) output.write(' ');
      var word = token;
      if (uppercase) {
        word = word.toUpperCase();
      } else if (capitalize) {
        word = word.replaceFirstMapped(_letter, (m) => m[0]!.toUpperCase());
      }
      output.write(word);
      capitalize = uppercase = false;
    }
    final text = output.toString();
    return finalOutput ? toDigits(text) : text;
  }

  static const _small = [
    'zero',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
    'thirteen',
    'fourteen',
    'fifteen',
    'sixteen',
    'seventeen',
    'eighteen',
    'nineteen',
  ];
  static const _tens = ['twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];
  static final Map<String, int> _values = {
    for (final (i, word) in _small.indexed) word: i,
    for (final (i, word) in _tens.indexed) word: (i + 2) * 10,
  };
  static final _number = RegExp(r'\b(?:' + _values.keys.join('|') + r'|hundred|thousand|and)\b', caseSensitive: false);

  /// Converts English cardinal numbers while preserving punctuation and "one of".
  static String toDigits(String text) {
    final matches = _number.allMatches(text).toList();
    final result = StringBuffer();
    var cursor = 0;
    for (var i = 0; i < matches.length; i++) {
      final start = matches[i].start;
      String word(int index) => matches[index][0]!.toLowerCase();
      bool follows(int index) =>
          index < matches.length && text.substring(matches[index - 1].end, matches[index].start) == ' ';
      final first = _values[word(i)];
      if (first == null) continue;
      var group = first;
      var total = 0;
      while (follows(i + 1)) {
        final next = word(i + 1);
        if (next == 'hundred' && group > 0 && group < 10) {
          group *= 100;
        } else if (next == 'thousand' && total == 0 && group > 0) {
          total = group * 1000;
          group = 0;
        } else {
          final scale = word(i) == 'hundred' || word(i) == 'thousand';
          final skipAnd = scale && next == 'and' && follows(i + 2);
          final value = _values[skipAnd ? word(i + 2) : next];
          if (value == null || value == 0) break;
          if (!scale && !(group % 100 >= 20 && group % 10 == 0 && value < 10)) break;
          if (skipAnd) i++;
          group += value;
        }
        i++;
      }
      final end = matches[i].end;
      if (total + group == 1 && RegExp(r'^\s+of\b', caseSensitive: false).hasMatch(text.substring(end))) continue;
      result
        ..write(text.substring(cursor, start))
        ..write(total + group);
      cursor = end;
    }
    return (result..write(text.substring(cursor))).toString();
  }

  /// Right-pads short clips and keeps at most the first 30 seconds by default.
  static Float32List padWindow(Float32List samples, {int minSamples = 16000, int maxSamples = 480000}) {
    RangeError.checkValueInInterval(minSamples, 0, maxSamples, 'minSamples');
    if (samples.length > maxSamples) return Float32List.sublistView(samples, 0, maxSamples);
    if (samples.length >= minSamples) return samples;
    return Float32List(minSamples)..setAll(0, samples);
  }

  /// Atomically publishes one printable ASCII phrase per line, or returns null for an empty glossary.
  static Future<String?> writeHotwordsFile(Directory dir, Iterable<String> terms, {int maxTerms = 128}) async {
    final unique = <String, String>{};
    for (final raw in terms) {
      if (unique.length >= maxTerms) break;
      final term = raw.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim().replaceAll(_space, ' ');
      if (term.length > 48 || !RegExp('[a-zA-Z0-9]').hasMatch(term) || term.codeUnits.any((c) => c > 127)) continue;
      unique.putIfAbsent(term.toLowerCase(), () => term);
    }
    if (unique.isEmpty) return null;
    await dir.create(recursive: true);
    const name = 'peel_hotwords.txt';
    final temporary = await dir.createTemp('.peel-');
    try {
      final file = File(p.join(temporary.path, name));
      await file.writeAsString('${unique.values.join('\n')}\n', flush: true);
      return (await file.rename(p.join(dir.path, name))).path;
    } finally {
      await temporary.delete(recursive: true);
    }
  }
}
