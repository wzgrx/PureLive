import 'dart:async';

import 'package:live_translate/live_translate.dart';

/// Streams completed translations while keeping up to four calls in flight.
Stream<TranslationEvent> streamBoundedConcurrent<T>(
  List<T> items,
  Future<({TranslationEvent? event, bool abortBatch})> Function(T) translate, {
  TranslationCancelToken? cancelToken,
}) {
  final controller = StreamController<TranslationEvent>();
  var next = 0;
  void stop() {
    cancelToken?.removeListener(stop);
    unawaited(controller.close());
  }

  Future<void> run() async {
    while (!controller.isClosed && !(cancelToken?.isCancelled ?? false) && next < items.length) {
      final outcome = await translate(items[next++]);
      if (controller.isClosed || (cancelToken?.isCancelled ?? false)) return;
      if (outcome.event case final event?) controller.add(event);
      if (outcome.abortBatch) stop();
    }
  }

  controller
    ..onCancel = stop
    ..onListen = () {
      cancelToken?.addListener(stop);
      var running = 4;
      for (var i = 0; i < 4; i++) {
        unawaited(
          run()
              .catchError((Object error, StackTrace stack) {
                if (!controller.isClosed) controller.addError(error, stack);
                stop();
              })
              .whenComplete(() {
                if (--running == 0) stop();
              }),
        );
      }
    };
  return controller.stream;
}

/// Primary subtag of a language tag.
String shortOfflineLanguage(String code) => code.trim().toLowerCase().split(RegExp('[-_]')).first;

final _kana = RegExp(r'[\u3040-\u30FF]');

/// Avoid misclassifying Japanese kanji as already translated Chinese.
bool shouldShortCircuitTargetLanguage({
  required String text,
  required String sourceLanguage,
  required String targetLanguage,
  List<CommittedSentence> recentSentences = const [],
}) {
  final source = shortOfflineLanguage(sourceLanguage);
  final target = shortOfflineLanguage(targetLanguage);
  final automatic = source.isEmpty || source == 'auto';
  if (source == 'ja' || !target.startsWith('zh') || (!automatic && source != target)) return false;
  if (automatic && recentSentences.any((s) => _kana.hasMatch(s.sourceText) || _kana.hasMatch(s.translatedText))) {
    return false;
  }
  var han = 0;
  var latin = 0;
  var kana = 0;
  var hangul = 0;
  for (final r in text.runes) {
    if ((r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF)) {
      han++;
    } else if (r >= 0x3040 && r <= 0x30FF) {
      kana++;
    } else if (r >= 0xAC00 && r <= 0xD7AF) {
      hangul++;
    } else if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) {
      latin++;
    }
  }
  final total = han + latin + kana + hangul;
  return (!automatic || han >= 6) && total > 0 && han > 0 && kana == 0 && hangul == 0 && (han / total) >= 0.75;
}

final RegExp _spamPhraseRepeatRe = RegExp(
  r'\b(\S+(?:\s+\S+){0,3})(?:\s+\1){2,}\b',
  caseSensitive: false,
  unicode: true,
);
const Set<String> _keepUpperAcronyms = {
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
  'ADHD',
  'PTSD',
  'DJ',
  'TV',
  'PC',
  'PS5',
  'IQ',
};

/// Collapses repeated chat phrases before glossary matching.
String collapseOfflineChat(String text) => text.replaceAllMapped(_spamPhraseRepeatRe, (m) => m[1]!).trim();

/// Prepares chat/danmaku text for ML Kit without mutating cache keys or display text:
/// 1. Collapses 3+ repeated copy-pasta spam cycles (e.g. `LOOP IT LOOP IT LOOP IT`).
/// 2. Sentence-cases ALL-CAPS English shouting (`>= 2` words, `>= 80%` uppercase) while
///    preserving `@mentions`, numeric glossary placeholders, and common acronyms so ML Kit
///    translates shouted chat instead of returning it unchanged as an acronym.
String prepareOfflineChat(String text) {
  final collapsed = collapseOfflineChat(text);
  if (collapsed.isEmpty) return collapsed;
  final words = collapsed.split(RegExp(r'\s+'));
  if (words.length < 2) return collapsed;
  var letters = 0;
  var upper = 0;
  for (final r in collapsed.runes) {
    if (r >= 0x41 && r <= 0x5A) {
      letters++;
      upper++;
    } else if (r >= 0x61 && r <= 0x7A) {
      letters++;
    }
  }
  if (letters < 6 || upper * 100 < letters * 80) return collapsed;
  var firstNormalWord = true;
  final out = <String>[];
  for (final w in words) {
    if (w.startsWith('@') || w.contains('://') || RegExp(r'^\d+$').hasMatch(w)) {
      out.add(w);
      continue;
    }
    final bareUpper = w.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
    if (bareUpper == 'I' || _keepUpperAcronyms.contains(bareUpper)) {
      out.add(w);
      firstNormalWord = false;
      continue;
    }
    final lower = w.toLowerCase();
    if (firstNormalWord && lower.isNotEmpty) {
      firstNormalWord = false;
      final code = lower.codeUnitAt(0);
      if (code >= 0x61 && code <= 0x7A) {
        out.add(String.fromCharCode(code - 32) + lower.substring(1));
      } else {
        out.add(lower);
      }
    } else {
      out.add(lower);
    }
  }
  return out.join(' ');
}
