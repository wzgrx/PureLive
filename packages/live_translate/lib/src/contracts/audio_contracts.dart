import 'dart:typed_data';

import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:meta/meta.dart';

/// Audio wire/PCM encoding negotiated between [AudioSource] and speech providers.
enum AudioEncoding {
  /// Signed 16-bit little-endian interleaved PCM.
  pcmS16le,

  /// 32-bit IEEE float interleaved PCM.
  pcmF32,

  /// AAC elementary/ADTS compressed frames.
  aac,

  /// Opus compressed frames.
  opus,
}

/// Granularity of timestamps produced by a speech provider.
enum TimestampSupport {
  /// No timestamps returned by the provider.
  none,

  /// Segment-level timestamps.
  segment,

  /// Word-level timestamps.
  word,
}

/// Physical/logical backend producing audio frames for translation.
enum AudioSourceKind {
  /// Direct PCM tap from the player audio graph.
  playerPcm,

  /// Zero-extra-connection FLV audio tag tap from loopback relay.
  flvAudioTap,

  /// Non-destructive HLS segment feed subscriber.
  hlsSegment,

  /// Local recording or VOD PCM source.
  localMedia,

  /// No synchronized audio source available.
  unavailable,
}

/// Immutable audio sample format descriptor.
@immutable
final class AudioFormat {
  /// Creates an audio format descriptor.
  const new({required this.encoding, required this.sampleRate, required this.channels});

  /// Standard 16 kHz mono signed 16-bit PCM.
  static const pcm16kMono = AudioFormat(encoding: AudioEncoding.pcmS16le, sampleRate: 16000, channels: 1);

  /// OpenAI Realtime GA 24 kHz mono signed 16-bit PCM.
  static const pcm24kMono = AudioFormat(encoding: AudioEncoding.pcmS16le, sampleRate: 24000, channels: 1);

  /// Audio sample encoding.
  final AudioEncoding encoding;

  /// Sample rate in Hz.
  final int sampleRate;

  /// Number of audio channels.
  final int channels;

  /// Bytes per sample for uncompressed PCM (`0` for compressed encodings).
  int get bytesPerSample => switch (encoding) {
    AudioEncoding.pcmS16le => 2,
    AudioEncoding.pcmF32 => 4,
    AudioEncoding.aac || AudioEncoding.opus => 0,
  };

  /// Uncompressed PCM byte rate (`0` for compressed encodings).
  int get bytesPerSecond => bytesPerSample * sampleRate * channels;

  @override
  bool operator ==(Object other) =>
      other is AudioFormat &&
      other.encoding == encoding &&
      other.sampleRate == sampleRate &&
      other.channels == channels;

  @override
  int get hashCode => Object.hash(encoding, sampleRate, channels);

  @override
  String toString() => 'AudioFormat(${encoding.name}, ${sampleRate}Hz, ${channels}ch)';
}

/// Capabilities and valid media time window declared by an [AudioSource].
final class AudioSourceCapabilities {
  /// Creates audio source capabilities.
  const new({
    required this.kind,
    this.supportedFormats = const [AudioFormat.pcm16kMono],
    this.hasReliableMediaPts = true,
    this.requiresZeroExtraUpstream = true,
    this.supportsTimeshift = false,
    this.supportsSeparatedDashAudio = false,
    this.minMediaStartUs,
    this.maxMediaEndUs,
  });

  /// Sentinel capabilities for unavailable audio sources.
  static const unavailable = AudioSourceCapabilities(
    kind: AudioSourceKind.unavailable,
    supportedFormats: [],
    hasReliableMediaPts: false,
  );

  /// Backend source kind.
  final AudioSourceKind kind;

  /// Audio formats this source can genuinely output.
  final List<AudioFormat> supportedFormats;

  /// Whether emitted frames carry reliable normalized media PTS.
  final bool hasReliableMediaPts;

  /// Whether this source requires zero additional upstream network connections.
  final bool requiresZeroExtraUpstream;

  /// Whether this source supports off-live-edge seek/timeshift capture.
  final bool supportsTimeshift;

  /// Whether this source can read separated DASH audio renditions.
  final bool supportsSeparatedDashAudio;

  /// Optional earliest available media timestamp.
  final MediaTimeUs? minMediaStartUs;

  /// Optional latest available media timestamp.
  final MediaTimeUs? maxMediaEndUs;

  /// Whether this audio source is usable for capture.
  bool get isAvailable => kind != AudioSourceKind.unavailable;

  /// Whether [format] is listed in [supportedFormats].
  bool supportsFormat(AudioFormat format) => supportedFormats.contains(format);
}

/// Request passed when opening an [AudioSource].
final class AudioRequest {
  /// Creates an audio capture open request.
  const new({
    required this.epoch,
    this.preferredFormat = AudioFormat.pcm16kMono,
    this.frameDurationMs = 20,
    this.roomId = '',
    this.streamUrl,
  });

  /// Generation fence for all frames emitted by this capture.
  final TranslationEpoch epoch;

  /// Preferred audio format negotiated with the speech provider.
  final AudioFormat preferredFormat;

  /// Target frame chunk duration in milliseconds.
  final int frameDurationMs;

  /// Active room identifier.
  final String roomId;

  /// Optional stream URI hint.
  final Uri? streamUrl;
}

/// Timestamped audio chunk binding PCM/encoded payload to epoch, sequence, and media PTS.
final class TimedAudioFrame {
  /// Creates a timestamped audio frame.
  const new({
    required this.epoch,
    required this.sequence,
    required this.mediaStartUs,
    required this.durationUs,
    required this.format,
    required this.data,
    this.discontinuity = false,
    this.sampleIndex = 0,
    this.anchor,
    this.audioSpecificConfig,
    this.isRawAac = false,
    this.audioObjectType = 2,
  });

  /// Generation fence stamped when captured.
  final TranslationEpoch epoch;

  /// Monotonic frame sequence number.
  final int sequence;

  /// Normalized start timestamp in media microseconds.
  final MediaTimeUs mediaStartUs;

  /// Frame duration in microseconds.
  final int durationUs;

  /// Actual sample format of [data].
  final AudioFormat format;

  /// Raw PCM or encoded access unit bytes.
  final Uint8List data;

  /// Whether an upstream discontinuity occurred immediately before this frame.
  final bool discontinuity;

  /// Running PCM sample counter when applicable.
  final int sampleIndex;

  /// Timeline anchor active when this frame was produced.
  final TimelineAnchor? anchor;

  /// Optional raw AAC AudioSpecificConfig (`csd-0`) carrying full SBR/PS/HE-AAC metadata.
  final Uint8List? audioSpecificConfig;

  /// Whether [data] contains a raw AAC access unit without ADTS framing.
  final bool isRawAac;

  /// AAC Audio Object Type (e.g. `2` = LC, `5` = HE-AAC/SBR, `29` = HE-AACv2/PS).
  final int audioObjectType;

  /// Frame start as a [Duration].
  Duration get mediaStart => Duration(microseconds: mediaStartUs.us);

  /// Frame duration as a [Duration].
  Duration get duration => Duration(microseconds: durationUs);
}

/// Events emitted by an [AudioSource] stream.
sealed class AudioEvent {
  /// Base constructor for audio events.
  const new();
}

/// Audio frame payload event.
final class AudioFrameEvent extends AudioEvent {
  /// Wraps [frame].
  const new(this.frame);

  /// Emitted audio frame.
  final TimedAudioFrame frame;
}

/// Emitted when bounded queue drops oldest complete frames or upstream discontinuities occur.
final class AudioGap extends AudioEvent {
  /// Creates an audio discontinuity or overflow gap event.
  const new({
    required this.epoch,
    required this.missedFromUs,
    required this.missedToUs,
    this.droppedFrames = 0,
    this.reason = '',
  });

  /// Generation fence under which the gap occurred.
  final TranslationEpoch epoch;

  /// Start timestamp of the missed media span.
  final MediaTimeUs missedFromUs;

  /// End timestamp of the missed media span.
  final MediaTimeUs missedToUs;

  /// Number of dropped frames or segments.
  final int droppedFrames;

  /// Diagnostic reason code.
  final String reason;
}

/// Timeline anchor synchronization event from an [AudioSource].
final class AudioAnchorEvent extends AudioEvent {
  /// Wraps [anchor].
  const new(this.anchor);

  /// Emitted timeline anchor.
  final TimelineAnchor anchor;
}

/// End-of-stream notification from an [AudioSource].
final class AudioSourceEnded extends AudioEvent {
  /// Creates an end-of-source event.
  const new({required this.epoch, this.reason = '', this.unexpected = false});

  /// Generation fence active when the source ended.
  final TranslationEpoch epoch;

  /// Diagnostic close reason.
  final String reason;

  /// Whether closure was unexpected rather than normal EOF/stop.
  final bool unexpected;
}

/// Unified audio capture contract implemented by media backends.
abstract interface class AudioSource {
  /// Current advertised capabilities of this source.
  AudioSourceCapabilities get capabilities;

  /// Opens a demand-driven capture stream for [request].
  Stream<AudioEvent> open(AudioRequest request);

  /// Permanently closes this audio source and releases its resources.
  Future<void> close();
}
