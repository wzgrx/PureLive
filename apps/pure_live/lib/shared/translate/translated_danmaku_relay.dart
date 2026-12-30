import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_translate/live_translate.dart';

/// The caption snapshot supplied by the translation host.
typedef CaptionSegment = LiveCaptionEntry;

final _whitespace = RegExp(r'\s+');

String _singleLine(String text) => text.replaceAll(_whitespace, ' ').trim();

/// Formats flying chat while retaining the original sender, timing and presentation.
LiveMessage formatTranslatedDanmakuMessage(
  LiveMessage msg,
  String translated,
  TranslationPreferences prefs, {
  bool compactSingleLine = false,
}) {
  final mode = prefs.danmakuDisplayMode;
  if (mode == TranslationDisplayMode.sourceOnly) return msg;

  var text = compactSingleLine ? _singleLine(translated) : translated;
  if (mode == TranslationDisplayMode.bilingual) {
    final source = compactSingleLine ? _singleLine(msg.message) : msg.message;
    if (!compactSingleLine || source != text) {
      final separator = compactSingleLine ? ' · ' : '\n';
      text = prefs.effectiveDanmakuTargetOnTop ? '$text$separator$source' : '$source$separator$text';
    }
  }
  if (text == msg.message) return msg;
  return LiveMessage(
    type: msg.type,
    userName: msg.userName,
    userId: msg.userId,
    message: text,
    color: msg.color,
    data: msg.data,
    userLevel: msg.userLevel,
    fansLevel: msg.fansLevel,
    userLevelValue: msg.userLevelValue,
    fansLevelValue: msg.fansLevelValue,
    suspectedAutomated: msg.suspectedAutomated,
    fansName: msg.fansName,
    fansColors: msg.fansColors,
    isLocal: msg.isLocal,
    messageId: msg.messageId,
    sentAt: msg.sentAt,
    style: msg.style,
    replayed: msg.replayed,
    lateLiveDelivery: msg.lateLiveDelivery,
    emotes: msg.emotes,
    sourceRoomId: msg.sourceRoomId,
    nameColor: msg.nameColor,
    badges: msg.badges,
  );
}

/// Selects at most two caption lines, prioritizing translations below 240 logical pixels.
({String primary, String? secondary})? formatMiniCaptionLines(
  CaptionSegment? caption,
  TranslationPreferences prefs, {
  required double windowWidth,
}) {
  if (caption == null || !prefs.enabled) return null;
  final source = _singleLine(caption.sourceText);
  final translated = _singleLine(caption.translatedText ?? '');
  if (source.isEmpty && translated.isEmpty) return null;

  final narrow = windowWidth < 240;
  switch (prefs.displayMode) {
    case TranslationDisplayMode.sourceOnly:
      if (source.isEmpty) return null;
      return (primary: source, secondary: null);
    case TranslationDisplayMode.targetOnly:
      return (primary: translated.isEmpty ? source : translated, secondary: null);
    case TranslationDisplayMode.bilingual:
      if (translated.isEmpty) return (primary: source, secondary: null);
      if (narrow || source.isEmpty || source == translated) {
        return (primary: translated, secondary: null);
      }
      return prefs.targetOnTop ? (primary: translated, secondary: source) : (primary: source, secondary: translated);
  }
}

/// Relays live chat immediately when possible and resolves translations independently.
final class TranslatedDanmakuRelay {
  /// Starts listening to [source]. The optional age limit applies only to pending translations.
  new({
    required Stream<LiveMessage> source,
    required this._roomKeyOf,
    required this._preferencesOf,
    required this._epochSignatureOf,
    required this._resolveTranslation,
    bool Function()? isEnabled,
    this._compactSingleLine = false,
    this._maxArrivalAge,
    DateTime Function()? now,
  }) : _isEnabled = isEnabled ?? (() => true),
       _now = now ?? DateTime.now {
    _subscription = source.listen(_onMessage, onError: _output.addError, onDone: _onDone);
  }

  final String Function() _roomKeyOf;
  final TranslationPreferences Function() _preferencesOf;
  final String Function() _epochSignatureOf;
  final Future<String?> Function(LiveMessage msg, {String? roomKey}) _resolveTranslation;
  final bool Function() _isEnabled;
  final bool _compactSingleLine;
  final Duration? _maxArrivalAge;
  final DateTime Function() _now;
  final _output = StreamController<LiveMessage>.broadcast(sync: true);
  late final StreamSubscription<LiveMessage> _subscription;
  var _generation = 0;
  var _pending = 0;
  var _sourceDone = false;
  var _disposed = false;

  /// Stable broadcast stream shared by overlay listeners.
  Stream<LiveMessage> get stream => _stream;

  late final Stream<LiveMessage> _stream = _output.stream;

  /// Discards outstanding results across pause, visibility or room changes.
  void invalidatePending() => _generation++;

  void _onMessage(LiveMessage msg) {
    if (_disposed) return;
    final prefs = _preferencesOf();
    if (!_isEnabled() ||
        !prefs.enabled ||
        prefs.danmakuDisplayMode == TranslationDisplayMode.sourceOnly ||
        msg.type != LiveMessageType.chat ||
        msg.isLocal ||
        msg.gift != null ||
        msg.message.trim().isEmpty) {
      _output.add(msg);
      return;
    }
    _pending++;
    unawaited(_translate(msg).whenComplete(_onTranslationDone));
  }

  void _onTranslationDone() {
    _pending--;
    _closeIfDrained();
  }

  Future<void> _translate(LiveMessage msg) async {
    final generation = _generation;
    final roomKey = _roomKeyOf();
    final epoch = _epochSignatureOf();
    final arrivedAt = _now();
    String? translated;
    try {
      translated = await _resolveTranslation(msg, roomKey: roomKey);
    } on Object {
      // Provider failures use the same freshness checks as successful results.
      translated = null;
    }
    if (_disposed || generation != _generation || roomKey != _roomKeyOf() || epoch != _epochSignatureOf()) return;
    if (_maxArrivalAge != null && _now().difference(arrivedAt) > _maxArrivalAge) return;

    final prefs = _preferencesOf();
    if (translated == null || translated.trim().isEmpty || !_isEnabled() || !prefs.enabled) {
      _output.add(msg);
      return;
    }
    _output.add(formatTranslatedDanmakuMessage(msg, translated, prefs, compactSingleLine: _compactSingleLine));
  }

  void _onDone() {
    _sourceDone = true;
    _closeIfDrained();
  }

  // A finite source can end before its last translation arrives.
  void _closeIfDrained() {
    if (_sourceDone && _pending == 0 && !_disposed) unawaited(_output.close());
  }

  /// Stops delivery immediately without waiting for translation providers.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _subscription.cancel();
    } finally {
      await _output.close();
    }
  }
}
