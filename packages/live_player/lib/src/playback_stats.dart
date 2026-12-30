import 'dart:convert';

import 'package:meta/meta.dart';

/// How long one native playback property may take to read.
const Duration playbackStatsTimeout = Duration(milliseconds: 500);

/// An engine capable of reporting the active demuxer's container PTS origin
/// (`demuxer-start-time`) in seconds for live caption clock alignment.
abstract interface class PlaybackClockOriginSource {
  /// Returns `demuxer-start-time` in seconds for the currently open stream,
  /// or `null` when unavailable, disposed, or timed out.
  Future<double?> readDemuxerStartTimeSeconds();
}

/// Classification of active mpv hardware decoding relative to the request.
enum HardwareDecodeStatus {
  /// `hwdec-current` is unavailable or not yet reported.
  unknown,

  /// Active direct/zero-copy hardware decoding (e.g. `vaapi`, `d3d11va`, `mediacodec`).
  zeroCopy,

  /// Active hardware decoding with frame copy-back to system RAM (`*-copy`).
  copy,

  /// Software decoding was explicitly requested (`hwdec=no` or no hardware request).
  software,

  /// Hardware decoding was requested (`hwdec != no`) but mpv fell back to software (`hwdec-current=no`).
  fallbackToSoftware,
}

/// An engine that can report decoding mode without a full stats snapshot.
abstract interface class HardwareDecodeStatusSource {
  /// Returns the current stream's decoding mode, or unknown when unavailable.
  Future<HardwareDecodeStatus> readHardwareDecodeStatus();
}

/// Reads the requested decoder only when mpv reports software decoding.
Future<HardwareDecodeStatus> readHardwareDecodeStatus(
  Future<String> Function(String property) read, {
  Duration timeout = playbackStatsTimeout,
}) async {
  final actual = _decoderName(await _readValue(read, 'hwdec-current', timeout));
  final requested = _isSoftware(actual) ? _interopNames(await _readValue(read, 'hwdec', timeout)) : null;
  return _decodeStatus(actual, requested);
}

bool _isSoftware(String? actual) => actual == 'no' || actual == 'none';

HardwareDecodeStatus _decodeStatus(String? actual, String? requested) {
  if (actual == null) return HardwareDecodeStatus.unknown;
  if (_isSoftware(actual)) {
    return requested != null && requested != 'no'
        ? HardwareDecodeStatus.fallbackToSoftware
        : HardwareDecodeStatus.software;
  }
  return actual.endsWith('-copy') ? HardwareDecodeStatus.copy : HardwareDecodeStatus.zeroCopy;
}

/// One read-only snapshot of what mpv plays, for the live room's playback
/// information panel. Every value is optional: a property the platform or
/// the mpv build does not provide is null, and the panel shows “—”.
@immutable
final class PlaybackStats {
  /// Creates a snapshot.
  const new({
    this.width,
    this.height,
    this.videoFormat,
    this.videoCodec,
    this.encoder,
    this.sampleRate,
    this.channels,
    this.audioBitrate,
    this.audioCodec,
    this.droppedFrames,
    this.decodedFrames,
    this.bufferSeconds,
    this.downloadBytesPerSecond,
    this.mpvVersion,
    this.ffmpegVersion,
    this.hardwareDecoder,
    this.requestedHardwareDecoder,
    this.hardwareInterop,
    this.videoOutput,
    this.gpuContext,
  });

  /// Coded video width (`video-params/w`), pixels.
  final int? width;

  /// Coded video height (`video-params/h`), pixels.
  final int? height;

  /// Short video format (`video-format`: `h264`, `hevc`, `av1`, …).
  final String? videoFormat;

  /// The video description (`video-codec`), falling back to its short format.
  final String? videoCodec;

  /// The encoder the streamer wrote into the stream's metadata
  /// (`metadata/by-key/encoder`; OBS sends `obs-output module …`).
  final String? encoder;

  /// Audio sample rate (`audio-params/samplerate`), Hz.
  final int? sampleRate;

  /// Audio channel count (`audio-params/channel-count`).
  final int? channels;

  /// Estimated audio bitrate (`audio-bitrate`), bits a second.
  final int? audioBitrate;

  /// The audio description (`audio-codec`), falling back to its short name.
  final String? audioCodec;

  /// Frames dropped by the renderer (`frame-drop-count`, else the decoder's
  /// `decoder-frame-drop-count`).
  final int? droppedFrames;

  /// Frames decoded so far (`estimated-frame-number`, else
  /// `estimated-frame-count`).
  final int? decodedFrames;

  /// Seconds of media in the demuxer cache (`demuxer-cache-duration`).
  final double? bufferSeconds;

  /// Bytes a second mpv reads from the stream (`cache-speed`).
  final double? downloadBytesPerSecond;

  /// The mpv build (`mpv-version`).
  final String? mpvVersion;

  /// Actual native decoder (`hwdec-current`); `no` is software. A missing
  /// value is unknown, never inferred from a requested recovery policy.
  final String? hardwareDecoder;

  /// Current requested option (`hwdec`), for comparing a native fallback.
  final String? requestedHardwareDecoder;

  /// Comma-separated output interop drivers (`hwdec-interop`); unavailable
  /// when the active output does not expose an interop driver.
  final String? hardwareInterop;

  /// Active mpv video output driver (`current-vo`, falling back to `vo`).
  final String? videoOutput;

  /// Active mpv GPU context (`gpu-context`, e.g. `wayland`, `waylandvk`, `x11egl`).
  final String? gpuContext;

  /// The FFmpeg build (`ffmpeg-version`).
  final String? ffmpegVersion;

  /// Compares [hardwareDecoder] against [requestedHardwareDecoder] so callers
  /// can distinguish zero-copy hardware, copy-back hardware, deliberate software,
  /// and an unexpected fallback from requested hardware to software.
  HardwareDecodeStatus get hardwareDecodeStatus => _decodeStatus(hardwareDecoder, requestedHardwareDecoder);

  /// Sanitized single-line diagnostic summary of active VO/hwdec/interop, or
  /// null when none of those properties are populated. Contains no URLs, paths,
  /// or credentials.
  String? get hardwareDiagnosticSummary {
    final parts = <String>[
      if (videoOutput != null) 'vo=$videoOutput',
      if (gpuContext != null) 'gpu-context=$gpuContext',
      if (hardwareDecoder != null) 'hwdec=$hardwareDecoder',
      if (requestedHardwareDecoder != null) 'requested=$requestedHardwareDecoder',
      if (hardwareInterop != null) 'interop=$hardwareInterop',
      if (hardwareDecodeStatus == HardwareDecodeStatus.fallbackToSoftware) 'fallback=software',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }
}

/// An engine that can take a [PlaybackStats] snapshot on demand. The live
/// room's panel polls it while open; nothing reads it otherwise.
abstract interface class PlaybackStatsSource {
  /// Reads one snapshot. Never throws: unavailable properties are null.
  Future<PlaybackStats> readStats();
}

Future<String?> _readValue(Future<String> Function(String) read, String property, Duration timeout) async {
  try {
    final text = (await read(property).timeout(timeout)).trim();
    return text.isEmpty ? null : text;
  } on Object {
    return null;
  }
}

/// Reads one [PlaybackStats] through [read] (a native property reader).
///
/// Each property is read with [timeout]; a missing, blank, malformed or
/// failed one is null. The frame rate is not read here: the session already
/// exposes it as `PlaybackState.frameRate`.
Future<PlaybackStats> readPlaybackStats(
  Future<String> Function(String property) read, {
  Duration timeout = playbackStatsTimeout,
}) async {
  Future<String?> value(String property) => _readValue(read, property, timeout);

  final values = await Future.wait<String?>([
    value('video-params/w'),
    value('video-params/h'),
    value('video-format'),
    value('video-codec'),
    value('audio-params/samplerate'),
    value('audio-params/channel-count'),
    value('audio-bitrate'),
    value('audio-codec'),
    value('frame-drop-count'),
    value('decoder-frame-drop-count'),
    value('estimated-frame-number'),
    value('estimated-frame-count'),
    value('demuxer-cache-duration'),
    value('cache-speed'),
    value('mpv-version'),
    value('ffmpeg-version'),
    value('audio-codec-name'),
    value('hwdec-current'),
    value('hwdec'),
    value('hwdec-interop'),
    value('current-vo'),
    value('vo'),
    value('gpu-context'),
  ]);
  String? at(int index) => values[index];
  return PlaybackStats(
    width: _positiveInt(at(0)),
    height: _positiveInt(at(1)),
    videoFormat: at(2),
    videoCodec: at(3) ?? at(2),
    encoder: await _encoder(value),
    sampleRate: _positiveInt(at(4)),
    channels: _positiveInt(at(5)),
    audioBitrate: _positiveInt(at(6)),
    audioCodec: at(7) ?? at(16),
    droppedFrames: _nonNegativeInt(at(8)) ?? _nonNegativeInt(at(9)),
    decodedFrames: _nonNegativeInt(at(10)) ?? _positiveInt(at(11)),
    bufferSeconds: _nonNegativeDouble(at(12)),
    downloadBytesPerSecond: _nonNegativeDouble(at(13)),
    mpvVersion: at(14),
    ffmpegVersion: at(15),
    hardwareDecoder: _decoderName(at(17)),
    requestedHardwareDecoder: _interopNames(at(18)),
    hardwareInterop: _interopNames(at(19)),
    videoOutput: _decoderName(at(20)) ?? _decoderName(at(21)),
    gpuContext: _decoderName(at(22)),
  );
}

/// The streamer's encoder: `metadata/by-key/encoder` first, else the same
/// key read out of the whole `metadata` list (names are case-insensitive).
Future<String?> _encoder(Future<String?> Function(String property) value) async {
  final direct = await value('metadata/by-key/encoder');
  if (direct != null) return direct;
  final metadata = await value('metadata');
  if (metadata == null) return null;
  for (final line in const LineSplitter().convert(metadata)) {
    final match = RegExp(r'^\s*([^=:]+?)\s*[=:]\s*(.*)$').firstMatch(line);
    if (match == null || match.group(1)!.trim().toLowerCase() != 'encoder') continue;
    final encoder = match.group(2)!.trim();
    if (encoder.isNotEmpty) return encoder;
  }
  return null;
}

int? _positiveInt(String? text) {
  final value = _number(text);
  if (value == null || value <= 0) return null;
  return value.isFinite ? value.round() : null;
}

int? _nonNegativeInt(String? text) {
  final value = _number(text);
  if (value == null || value < 0) return null;
  return value.isFinite ? value.round() : null;
}

double? _nonNegativeDouble(String? text) {
  final value = _number(text);
  if (value == null || value < 0 || !value.isFinite) return null;
  return value;
}

double? _number(String? text) {
  if (text == null) return null;
  final value = num.tryParse(text.trim());
  return value == null || !value.isFinite ? null : value.toDouble();
}

String? _decoderName(String? value) {
  final text = value?.trim().toLowerCase();
  return text != null && RegExp(r'^[a-z0-9_-]{1,64}$').hasMatch(text) ? text : null;
}

String? _interopNames(String? value) {
  final text = value?.trim().toLowerCase();
  if (text == null || text.isEmpty || text.length > 512 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) {
    return null;
  }
  final tokens = text.split(',');
  if (tokens.length > 8) return null;
  final names = <String>[];
  for (final token in tokens) {
    final name = _decoderName(token);
    if (name == null) return null;
    names.add(name);
  }
  return names.join(',');
}
