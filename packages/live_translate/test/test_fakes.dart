import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';

/// Generates a ~300 Hz speech-band square wave PCM16 payload (low ZCR, high RMS).
Uint8List makeSpeechPcm16(int sampleCount, int amplitude) {
  final bytes = Uint8List(sampleCount * 2);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < sampleCount; i++) {
    view.setInt16(i * 2, (i ~/ 26).isEven ? amplitude : -amplitude, Endian.little);
  }
  return bytes;
}

/// Generates a sine-wave PCM16 payload for VAD and audio tests.
Uint8List makeSinePcm16({
  required int sampleRate,
  required int durationMs,
  required double frequencyHz,
  required double amplitude,
}) {
  final count = (sampleRate * durationMs) ~/ 1000;
  final bytes = Uint8List(count * 2);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < count; i++) {
    final v = math.sin(2.0 * math.pi * frequencyHz * i / sampleRate) * amplitude;
    view.setInt16(i * 2, (v * 32767.0).round().clamp(-32768, 32767), Endian.little);
  }
  return bytes;
}

/// Fake [TextTranslator] with cost estimation, cancel tracking, and optional async gate.
final class FakeTextTranslator implements CostEstimatingTextTranslator {
  new({
    this.mode = TranslationMode.cloudByok,
    this.costPerRequestCents = 0.0,
    this.estimatedCostPerCharCents = 0.0,
    this.fail = false,
    this.translateGate,
    this.capabilitiesOverride,
  });

  @override
  String get id => 'fake_text';

  @override
  String get displayName => 'Fake Text';

  @override
  final TranslationMode mode;

  final double costPerRequestCents;
  final double estimatedCostPerCharCents;
  final TextCapabilities? capabilitiesOverride;
  bool fail;
  Completer<void>? translateGate;
  int cancelCount = 0;
  final List<TranslationRequest> requests = [];

  @override
  TextCapabilities get capabilities =>
      capabilitiesOverride ?? const TextCapabilities(supportsContextWindow: true, supportsGlossary: true);

  @override
  double estimateRequestCostCents({required int inputChars, int itemCount = 1}) => mode == TranslationMode.cloudByok
      ? (estimatedCostPerCharCents > 0 ? inputChars * estimatedCostPerCharCents : costPerRequestCents)
      : 0.0;

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) {
    requests.add(request);
    late StreamController<TranslationEvent> ctrl;
    ctrl = StreamController<TranslationEvent>(
      onListen: () async {
        if (translateGate != null && !translateGate!.isCompleted) {
          await translateGate!.future;
        }
        if (ctrl.isClosed) return;
        if (fail) {
          ctrl.add(
            TranslationFailure(
              requestId: request.requestId,
              error: const TranslationError(TranslationErrorKind.network, 'boom'),
            ),
          );
          await ctrl.close();
          return;
        }
        if (costPerRequestCents > 0) {
          ctrl.add(
            TranslationUsage(
              inputChars: request.items.fold<int>(0, (a, e) => a + e.text.length),
              estimatedCostCents: costPerRequestCents,
              isServerConfirmed: true,
            ),
          );
        }
        for (final item in request.items) {
          if (ctrl.isClosed) return;
          ctrl.add(
            TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: '[zh] ${item.text}'),
          );
        }
        await ctrl.close();
      },
      onCancel: () {
        cancelCount++;
      },
    );
    return ctrl.stream;
  }

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 12);
}

/// Fake [SpeechSession] capturing frames and pushing synthetic speech events.
final class FakeSpeechSession implements SpeechSession {
  final StreamController<SpeechEvent> controller = StreamController<SpeechEvent>.broadcast();
  final List<TimedAudioFrame> sentFrames = [];
  int finishCount = 0;
  bool cancelled = false;

  @override
  Stream<SpeechEvent> get events => controller.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {
    sentFrames.add(frame);
  }

  @override
  Future<void> finishInput() async {
    finishCount++;
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
    if (!controller.isClosed) await controller.close();
  }
}

/// Fake [SpeechProvider] supporting configurable modes, formats, and open gate.
final class FakeSpeechProvider implements CostEstimatingSpeechProvider {
  new({
    this.mode = TranslationMode.cloudByok,
    this.openCompleter,
    this.modes = const {SpeechMode.streamingAsr},
    this.acceptedFormats = const [AudioFormat.pcm16kMono],
    this.acceptedFormatsByMode = const {},
    this.modeOverrides = const {},
    this.centsPerMinute = 0.6,
  });

  @override
  String get id => 'fake_speech';

  @override
  String get displayName => 'Fake Speech';

  @override
  final TranslationMode mode;

  final Completer<void>? openCompleter;
  final Set<SpeechMode> modes;
  final List<AudioFormat> acceptedFormats;
  final Map<SpeechMode, List<AudioFormat>> acceptedFormatsByMode;
  final Map<SpeechMode, SpeechModeCapabilities> modeOverrides;
  final double centsPerMinute;
  int openCount = 0;
  SpeechRequest? lastRequest;
  FakeSpeechSession? lastSession;

  @override
  double get estimatedCentsPerMinute => centsPerMinute;

  @override
  SpeechCapabilities get capabilities => SpeechCapabilities(
    modes: modes,
    acceptedFormats: acceptedFormats,
    acceptedFormatsByMode: acceptedFormatsByMode,
    modeOverrides: modeOverrides,
    emitsTranslatedText: modes.contains(SpeechMode.directTranslation),
    supportsInterim: true,
    supportsNativeFinal: true,
    providesNoSpeechProb: true,
  );

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    openCount++;
    lastRequest = request;
    if (openCompleter != null) {
      await openCompleter!.future;
    }
    final s = FakeSpeechSession();
    lastSession = s;
    return s;
  }

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 20);
}

/// Fake [AudioSource] exposing a broadcast event controller.
final class FakeAudioSource implements AudioSource {
  new({this.kind = AudioSourceKind.flvAudioTap, this.supportedFormats = const [AudioFormat.pcm16kMono]});

  final AudioSourceKind kind;
  final List<AudioFormat> supportedFormats;
  final StreamController<AudioEvent> controller = StreamController<AudioEvent>.broadcast();
  int openCount = 0;

  @override
  AudioSourceCapabilities get capabilities => AudioSourceCapabilities(kind: kind, supportedFormats: supportedFormats);

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    openCount++;
    return controller.stream;
  }

  @override
  Future<void> close() async {
    if (!controller.isClosed) await controller.close();
  }
}

/// Fake [SubtitleTrackSource] tracking native visibility and epoch updates.
final class FakeSubtitleSource implements SubtitleTrackSource {
  new({this.allowHideNative = true});

  final bool allowHideNative;
  bool nativeVisible = true;
  TranslationEpoch lastEpoch = const TranslationEpoch();
  final StreamController<SubtitleCueEvent> cues = StreamController<SubtitleCueEvent>.broadcast();
  final StreamController<List<SubtitleTrackInfo>> tracks = StreamController<List<SubtitleTrackInfo>>.broadcast();

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async => const [
    SubtitleTrackInfo(id: 't1', language: 'ja', isSelected: true),
  ];

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async => true;

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    if (!visible && !allowHideNative) return false;
    nativeVisible = visible;
    return true;
  }

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) {
    lastEpoch = epoch;
  }

  @override
  Stream<SubtitleCueEvent> get subtitleCues => cues.stream;

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks => tracks.stream;
}

/// In-memory [AtomicSrtSink] for SRT exporter tests.
final class MemorySrtSink implements AtomicSrtSink {
  final Map<String, String> partials = {};
  final Map<String, String> committed = {};
  final Set<String> failPaths = {};

  @override
  Future<void> writePartial(String partialPath, String content) async {
    for (final p in failPaths) {
      if (partialPath.contains(p)) throw StateError('disk_full');
    }
    partials[partialPath] = content;
  }

  @override
  Future<void> commitAtomic(String partialPath, String finalPath) async {
    final content = partials.remove(partialPath)!;
    committed[finalPath] = content;
  }

  @override
  Future<void> deleteIfExists(String path) async {
    partials.remove(path);
  }
}

/// Fake [TranslationHttpClient] recording calls and cancel tokens.
final class FakeHttpClient implements TranslationHttpClient {
  final List<({String method, Uri uri, Map<String, String> headers, Object? body})> calls = [];
  Future<TranslationHttpResponse> Function(String method, Uri uri, Object? body)? handler;
  TranslationCancelToken? lastCancelToken;

  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async {
    lastCancelToken = cancelToken;
    calls.add((method: 'GET', uri: uri, headers: headers, body: null));
    return await handler!('GET', uri, null);
  }

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async {
    lastCancelToken = cancelToken;
    calls.add((method: 'POST_JSON', uri: uri, headers: headers, body: body));
    return await handler!('POST_JSON', uri, body);
  }

  @override
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required String contentType,
    required Uint8List fileBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async {
    lastCancelToken = cancelToken;
    calls.add((method: 'POST_MULTIPART', uri: uri, headers: headers, body: {'fields': fields, 'fileBytes': fileBytes}));
    return await handler!('POST_MULTIPART', uri, {'fields': fields, 'fileBytes': fileBytes});
  }
}

/// Fake backpressure-aware [TranslationTextDuplex] for WebSocket tests.
final class FakeTextDuplex implements TranslationTextDuplex {
  final StreamController<List<int>> incoming = StreamController<List<int>>.broadcast();
  final List<String> sentTexts = [];
  final List<List<int>> sentBytes = [];
  Completer<void>? sendGate;
  bool closed = false;

  @override
  Stream<List<int>> get frames => incoming.stream;

  @override
  void write(List<int> data) => sentBytes.add(data);

  @override
  void sendText(String text) => sentTexts.add(text);

  Future<void> writeAsync(List<int> data) async {
    if (sendGate != null && !sendGate!.isCompleted) {
      await sendGate!.future;
    }
    sentBytes.add(data);
  }

  Future<void> sendTextAsync(String text) async {
    if (sendGate != null && !sendGate!.isCompleted) {
      await sendGate!.future;
    }
    sentTexts.add(text);
  }

  void pushJson(TranslationJson payload) => incoming.add(utf8.encode(jsonEncode(payload)));

  @override
  Future<void> close() async {
    closed = true;
    if (!incoming.isClosed) await incoming.close();
  }
}

/// Fake [TranslationSocketDialer] returning a predetermined [FakeTextDuplex].
final class FakeSocketDialer implements TranslationSocketDialer {
  new(this.duplex, {this.dialGate});

  final FakeTextDuplex duplex;
  final Completer<void>? dialGate;
  Uri? lastDialedUri;
  Map<String, String> lastHeaders = const {};

  @override
  Future<TranslationSocketDuplex> dial(Uri url, {Map<String, String> headers = const {}}) async {
    lastDialedUri = url;
    lastHeaders = headers;
    if (dialGate != null && !dialGate!.isCompleted) {
      await dialGate!.future;
    }
    return duplex;
  }
}
