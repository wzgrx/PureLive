import 'package:live_ui/src/theme/text_wrapping.dart';
import 'package:material_ui/material_ui.dart';

/// Words searched for: rows under it mark them in their title and
/// explanation (the settings search).
class SettingsHighlight extends InheritedWidget {
  /// Marks [words] (lower case) under [child].
  const new({required this.words, required super.child, super.key});

  /// The words, lower case, not empty.
  final List<String> words;

  /// The words in scope, or none.
  static List<String> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsHighlight>()?.words ?? const [];

  @override
  bool updateShouldNotify(SettingsHighlight oldWidget) => oldWidget.words.join(' ') != words.join(' ');
}

/// [text] with [words] marked in a soft primary background; an
/// [explanation] never ends with a line of one character ([withoutOrphan]).
///
/// Strips **all** [wordJoiner] characters (not just the first) when matching
/// [words] so multi-paragraph explanations highlight accurately across every
/// line.
class HighlightedText extends StatelessWidget {
  /// Creates the text.
  const new(this.text, {required this.style, this.maxLines, this.words, this.explanation = false, super.key});

  /// The text.
  final String text;

  /// Its style.
  final TextStyle style;

  /// Lines before an ellipsis.
  final int? maxLines;

  /// Words to mark; [SettingsHighlight.of] when null.
  final List<String>? words;

  /// Whether [text] is an explanation (no one-character last line).
  final bool explanation;

  @override
  Widget build(BuildContext context) {
    final marks = words ?? SettingsHighlight.of(context);
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    final text = explanation ? withoutOrphan(this.text) : this.text;
    if (marks.isEmpty || text.isEmpty) return Text(text, style: style, maxLines: maxLines, overflow: overflow);

    // Strip all wordJoiner characters (replaceAll semantics) while keeping the
    // exact index map back into [text] so multi-paragraph explanations stay
    // aligned even when multiple joiners exist.
    final plainBuf = StringBuffer();
    final plainToOrig = <int>[];
    for (var i = 0; i < text.length; i++) {
      if (text[i] == wordJoiner) continue;
      plainBuf.write(text[i].toLowerCase());
      plainToOrig.add(i);
    }
    final plain = plainBuf.toString();
    final marked = List<bool>.filled(text.length, false);
    for (final rawWord in marks) {
      final word = rawWord.toLowerCase().replaceAll(wordJoiner, '');
      if (word.isEmpty) continue;
      var from = 0;
      while (true) {
        final at = plain.indexOf(word, from);
        if (at < 0 || at + word.length > plain.length) break;
        final origStart = plainToOrig[at];
        final origEnd = plainToOrig[at + word.length - 1];
        for (var i = origStart; i <= origEnd; i++) {
          marked[i] = true;
        }
        from = at + word.length;
      }
    }
    final background = Theme.of(context).colorScheme.primary.withValues(alpha: 0.22);
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || marked[i] != marked[start]) {
        spans.add(
          TextSpan(
            text: text.substring(start, i),
            style: marked[start] ? TextStyle(backgroundColor: background) : null,
          ),
        );
        start = i;
      }
    }
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
