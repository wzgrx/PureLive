import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';

/// Probes Apple speech support before selecting an on-device provider.
abstract final class AppleSpeechAnalyzerBridge {
  static const _methods = MethodChannel('pure_live/apple_speech_analyzer');
  static const _events = EventChannel('pure_live/apple_speech_analyzer_events');

  /// Missing plugins, older systems and unsupported locales use the offline fallback.
  static Future<bool> isAvailableForLocale(String languageCode, {MethodChannel? channel}) async {
    if (channel == null && !Platform.isIOS && !Platform.isMacOS) return false;
    try {
      final result = await (channel ?? _methods).invokeMapMethod<String, Object?>('isAvailable', {
        'locale': languageCode,
      });
      return result?['available'] == true;
    } on Object {
      return false;
    }
  }
}

/// Streaming transcription through Apple's on-device SpeechAnalyzer.
final class AppleSpeechAnalyzerProvider implements SpeechProvider {
  /// Channel overrides allow offline tests without an Apple runtime.
  const new({this._channel, this._eventChannel});

  final MethodChannel? _channel;
  final EventChannel? _eventChannel;

  @override
  String get id => 'apple_speech_analyzer';

  @override
  String get displayName => 'Apple SpeechAnalyzer';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  SpeechCapabilities get capabilities => const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr},
    acceptedFormats: [AudioFormat.pcm16kMono],
    supportsInterim: true,
    supportsNativeFinal: true,
    requiresContinuousAudio: true,
    supportsClientEndpointing: false,
    silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
  );

  @override
  Future<ProviderHealthResult> testConnection() async {
    final watch = Stopwatch()..start();
    final ok = await AppleSpeechAnalyzerBridge.isAvailableForLocale(Platform.localeName, channel: _channel);
    return ProviderHealthResult(
      ok: ok,
      authenticated: ok,
      latencyMs: watch.elapsedMilliseconds,
      supportsNativeFinal: ok,
    );
  }

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    if (request.mode != SpeechMode.streamingAsr || request.format != AudioFormat.pcm16kMono) {
      throw const TranslationError(TranslationErrorKind.unsupportedFormat, 'Expected streaming mono PCM16 at 16 kHz');
    }
    final channel = _channel ?? AppleSpeechAnalyzerBridge._methods;
    final sessionId = ++_nextSessionId;
    await channel.invokeMethod<void>('open', {'locale': request.resolvedAsrLanguage, 'sessionId': sessionId});
    return _AppleSpeechSession(request.epoch, sessionId, channel, _eventChannel ?? AppleSpeechAnalyzerBridge._events);
  }

  static int _nextSessionId = 0;
}

final class _AppleSpeechSession implements SpeechSession {
  new(this.epoch, this.sessionId, this.channel, EventChannel eventChannel) {
    _subscription = eventChannel
        .receiveBroadcastStream(sessionId)
        .listen(_onResult, onError: _events.addError, onDone: _events.close);
  }

  final TranslationEpoch epoch;
  final int sessionId;
  final MethodChannel channel;
  final _events = StreamController<SpeechEvent>();
  late final StreamSubscription<dynamic> _subscription;
  int _utterance = 0;
  int _revision = 0;
  int _start = 0;
  int _end = 0;
  bool _finished = false;
  bool _closed = false;

  @override
  Stream<SpeechEvent> get events => _events.stream;

  void _onResult(Object? event) {
    if (_closed || event is! Map || (event['sessionId'] ?? sessionId) != sessionId) return;
    final text = (event['text'] as String?)?.trim();
    final type = event['type'];
    if (text == null || text.isEmpty || (type != 'partial' && type != 'final')) return;
    final rawStartUs = event['startUs'] as int?;
    final rawEndUs = event['endUs'] as int?;
    final id = _utterance.toString();
    if (type == 'partial') {
      final startUs = rawStartUs ?? 0;
      _start = _revision == 0 ? startUs : math.max(_start, startUs);
      final endUs = math.max(_start + 1, rawEndUs ?? 0);
      _end = _revision == 0 ? endUs : math.max(_end, endUs);
      final start = MediaTimeUs(_start);
      final end = MediaTimeUs(_end);
      _events.add(SpeechPartial(utteranceId: id, revision: ++_revision, text: text, startUs: start, endUs: end));
    } else {
      final finalStart = rawStartUs ?? (_revision > 0 ? _start : 0);
      final finalEnd = math.max(finalStart + 1, rawEndUs ?? (_revision > 0 ? _end : finalStart + 1));
      final start = MediaTimeUs(finalStart);
      final end = MediaTimeUs(finalEnd);
      _events.add(SpeechFinal(utteranceId: id, text: text, startUs: start, endUs: end));
      _utterance++;
      _revision = 0;
      _start = 0;
      _end = 0;
    }
  }

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed || _finished || frame.epoch != epoch) return;
    if (frame.format != AudioFormat.pcm16kMono) {
      throw const TranslationError(TranslationErrorKind.unsupportedFormat, 'Expected mono PCM16 at 16 kHz');
    }
    await channel.invokeMethod<void>('feedPcm', {
      'sessionId': sessionId,
      'pcm': frame.data,
      'startUs': frame.mediaStartUs.us,
      'discontinuity': frame.discontinuity,
    });
  }

  @override
  Future<void> finishInput() async {
    if (_closed || _finished) return;
    _finished = true;
    await channel.invokeMethod<void>('finish', {'sessionId': sessionId});
  }

  @override
  Future<void> cancel() async {
    if (_closed) return;
    _closed = true;
    await _subscription.cancel();
    unawaited(_events.close());
    await channel.invokeMethod<void>('close', {'sessionId': sessionId});
  }
}
