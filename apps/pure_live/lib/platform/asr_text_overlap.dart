import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_vad_segmenter.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

final _controlMarkers = RegExp(r'<\|[^|>]*\|>|<sil>|<unk>');
final _spokenChar = RegExp(r'[^\s\p{P}]', unicode: true);
final _hanChar = RegExp(r'\p{Script=Han}', unicode: true);
final _cjkChar = RegExp(r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]', unicode: true);
final _cjkPrefix = RegExp(
  r'^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]{2,8}',
  unicode: true,
);
final _spacedAcronym = RegExp('(?<![A-Za-z0-9/])([a-zA-Z](?: [a-zA-Z]){1,4})(?![A-Za-z0-9/])');
final _hanFlankedSingleLetter = RegExp(r'([\p{Script=Han}])\s+([a-z])\s+([\p{Script=Han}])', unicode: true);
final _hanKnownAcronymBefore = RegExp(
  r'([\p{Script=Han}])\s*(id|ad|ap|hp|mp|xp|vp|gg|ez|kd|bo|pk|cd|qq|tv|ui|ai|vr|ar|ok|mv|bg|up|lol|fps|mvp|pvp|pve|npc|bgm|vod)(?![A-Za-z0-9/])',
  unicode: true,
);
final _hanKnownAcronymAfter = RegExp(
  r'(?<![A-Za-z0-9/])(id|ad|ap|hp|mp|xp|vp|gg|ez|kd|bo|pk|cd|qq|tv|ui|ai|vr|ar|ok|mv|bg|up|lol|fps|mvp|pvp|pve|npc|bgm|vod)\s*([\p{Script=Han}])',
  unicode: true,
);
final _hanTightAcronymMid = RegExp(r'([\p{Script=Han}]) ?([A-Z]{1,4}) ?([\p{Script=Han}])', unicode: true);
final _hanTightAcronymEnd = RegExp(r'([\p{Script=Han}]) ([A-Z]{2,4})(?=$|[，。！？、])', unicode: true);
final _hanTightAcronymStart = RegExp(r'(^|[，。！？、])([A-Z]{2,4}) ([\p{Script=Han}])', unicode: true);

/// Removes model control tokens before deduplication and emission.
String cleanAsrText(String text) => text.replaceAll(_controlMarkers, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Normalizes Paraformer's Mandarin + Latin spacing artifacts (`没看 i d 好吧` -> `没看ID好吧`,
/// `主 a 的` -> `主A的`) without altering pure-English utterances or multi-letter brand words
/// (`Valorant`, `Mac mini`, `iPhone 16`, `a/b`). Strictly idempotent and only called for `paraformer`.
String normalizeParaformerText(String text) {
  var out = cleanAsrText(text);
  if (out.isEmpty || !_hanChar.hasMatch(out)) return out;
  out = out.replaceAllMapped(_spacedAcronym, (m) => m.group(1)!.replaceAll(' ', '').toUpperCase());
  String prev;
  do {
    prev = out;
    out = out.replaceAllMapped(
      _hanFlankedSingleLetter,
      (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}${m.group(3)}',
    );
  } while (out != prev);
  out = out.replaceAllMapped(_hanKnownAcronymBefore, (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}');
  out = out.replaceAllMapped(_hanKnownAcronymAfter, (m) => '${m.group(1)!.toUpperCase()}${m.group(2)}');
  do {
    prev = out;
    out = out.replaceAllMapped(_hanTightAcronymMid, (m) => '${m.group(1)}${m.group(2)}${m.group(3)}');
  } while (out != prev);
  out = out.replaceAllMapped(_hanTightAcronymEnd, (m) => '${m.group(1)}${m.group(2)}');
  out = out.replaceAllMapped(_hanTightAcronymStart, (m) => '${m.group(1)}${m.group(2)}${m.group(3)}');
  return out.replaceAll(RegExp(r'\s+'), ' ').trim();
}

final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
const _repetitions = {'哈哈', '呵呵', '嘻嘻', '谢谢', '好的', '来了', '没事', '走走', '看看', '等等', '加油', '可以', '真的'};

/// Strips 2..8 CJK characters or 1..3 duplicated boundary words when an ASR segment splits across a hard
/// length ceiling (eliminates stutter like `"tell them" / "tell them that..."`).
String dedupAsrBoundaryOverlap(String previousFinal, String nextSegment, {bool hardSplit = true}) {
  final prev = previousFinal.trim();
  final next = nextSegment.trim();
  if (prev.isEmpty || next.isEmpty) return next;
  final prefix = _cjkPrefix.firstMatch(next)?.group(0);
  if (prefix != null) {
    final chars = prefix.runes.toList();
    for (var n = chars.length; n >= 2; n--) {
      final overlap = String.fromCharCodes(chars, 0, n);
      if (n == 2 && _repetitions.contains(overlap)) continue;
      if (prev.endsWith(overlap)) return next.substring(overlap.length).trimLeft();
    }
  }
  String normWord(String w) => _cjkChar.hasMatch(w) ? '' : w.toLowerCase().replaceAll(_nonWord, '');
  final prevWords = prev.split(RegExp(r'\s+'));
  final nextWords = next.split(RegExp(r'\s+'));
  if (prevWords.isEmpty || nextWords.length < 2) return next;
  final maxK = math.min<int>(3, math.min<int>(prevWords.length, nextWords.length - 1));
  for (var k = maxK; k >= 1; k--) {
    var matched = true;
    for (var i = 0; i < k; i++) {
      final a = normWord(prevWords[prevWords.length - k + i]);
      final b = normWord(nextWords[i]);
      if (a.isEmpty || a != b || (k == 1 && (!hardSplit || a.runes.length < 3))) {
        matched = false;
        break;
      }
    }
    if (matched) {
      return nextWords.sublist(k).join(' ').trim();
    }
  }
  return next;
}

/// Audio and text context for the immediate continuation of a forced split.
final class AsrSplitOverlap {
  static const _nonSpeech = {'<|BGM|>', '<|Music|>', '<|Applause|>', '<|Laughter|>', '<|Cry|>'};
  static const _carrySamples = 5600;
  List<double> _tail = const [];
  String _previous = '';
  int? _nextStart;

  /// Clears both contexts on discontinuities, natural pauses and empty results.
  void reset() {
    _tail = const [];
    _previous = '';
    _nextStart = null;
  }

  /// Prepends split audio only when the next window is contiguous.
  List<double> window(List<double> samples, {int? start}) =>
      start != _nextStart || _tail.isEmpty ? samples : [..._tail, ...samples];

  /// Filters model events before a final can consume the split context.
  VadDecodeResult resolve(
    sherpa.OfflineRecognizerResult raw,
    Float32List samples, {
    required String modelType,
    required bool strict,
    required int decodeUs,
    bool? hardSplit,
    int? start,
    int? mediaEnd,
  }) {
    final isSenseVoice = modelType == 'sense_voice';
    final lang = isSenseVoice ? raw.lang.replaceAll('<|', '').replaceAll('|>', '').trim().toLowerCase() : '';
    final text = modelType == 'paraformer' ? normalizeParaformerText(raw.text) : cleanAsrText(raw.text);
    if (strict && isSenseVoice && _nonSpeech.contains(raw.event) && samples.isNotEmpty) {
      // SenseVoice also tags fast commentary over game music as BGM.
      final charsPerSecond = _spokenChar.allMatches(text).length / (samples.length / 16000);
      if (charsPerSecond < 2.5) {
        if (hardSplit != null) reset();
        return (text: '', lang: lang, decodeUs: decodeUs);
      }
    }
    final result = hardSplit == null
        ? text
        : commit(text, samples, hardSplit: hardSplit, start: start, mediaEnd: mediaEnd);
    return (text: result, lang: lang, decodeUs: decodeUs);
  }

  /// Retains only the most recent hard boundary, never the preceding window.
  String commit(String text, List<double> samples, {required bool hardSplit, int? start, int? mediaEnd}) {
    final cleaned = start != _nextStart || _previous.isEmpty ? text : dedupAsrBoundaryOverlap(_previous, text);
    if (hardSplit && cleaned.isNotEmpty) {
      _previous = cleaned;
      _tail = samples.sublist(math.max(0, samples.length - _carrySamples));
      _nextStart = mediaEnd ?? (start == null ? null : start + samples.length);
    } else {
      reset();
    }
    return cleaned;
  }
}

/// Returns true when a fast continuous streaming utterance has reached a clean natural
/// sentence or clause boundary so ultra-fast talkers (~220-280 WPM) commit smoothly every
/// ~2.4-4.5 s instead of accumulating 30-word walls of text until the hard length ceiling.
bool shouldEarlyCommitOnlineUtterance(String text, {required int utteranceAudioUs, required bool isUltraLow}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;
  final last = trimmed[trimmed.length - 1];
  final isTerminal = last == '.' || last == '?' || last == '!' || last == '。' || last == '？' || last == '！';
  final isClause = last == ',' || last == ';' || last == '，' || last == '；';
  if (!isTerminal && !isClause) return false;
  final words = trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  final chars = trimmed.runes.length;
  if (isTerminal) {
    final minUs = isUltraLow ? 2400000 : 3200000;
    final minWords = isUltraLow ? 11 : 14;
    final minChars = isUltraLow ? 18 : 24;
    return utteranceAudioUs >= minUs && (words >= minWords || chars >= minChars);
  }
  final minClauseUs = isUltraLow ? 3600000 : 4800000;
  final minClauseWords = isUltraLow ? 17 : 22;
  final minClauseChars = isUltraLow ? 28 : 36;
  return utteranceAudioUs >= minClauseUs &&
      (words >= minClauseWords || chars >= minClauseChars) &&
      !endsWithDanglingConnector(trimmed.substring(0, trimmed.length - 1));
}

/// Returns true when [text] ends with a dangling clause connector (`because`, `and`, `but`, ...),
/// signalling the VAD should allow a short breath hold rather than chopping mid-sentence.
bool endsWithDanglingConnector(String text) => VadPolicy.endsWithDanglingConnector(text);
