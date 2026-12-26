import 'dart:async';
import 'dart:typed_data';

import 'package:live_media/live_media.dart';
import 'package:live_player/src/rewind_budget.dart';
import 'package:live_translate/live_translate.dart';
import 'package:meta/meta.dart';

/// What the session hands the engine for one open (3.x passed the URL,
/// headers and a private-input flag through separate adapter calls).
@immutable
final class EngineMedia {
  /// Creates the media.
  const new({
    required this.uri,
    this.headers = const {},
    this.proxyUrl = '',
    this.decoder = DecoderMode.hardware,
    this.audioOnly = false,
    this.onDemand = false,
    this.start,
    this.audio,
    this.volumeGainDb,
  });

  /// The media of [input] with the session's decoder and audio mode, and
  /// the external [audio] of a split stream.
  factory of(
    MediaInput input, {
    DecoderMode decoder = DecoderMode.hardware,
    bool audioOnly = false,
    ExternalAudio? audio,
    int? volumeGainDb,
  }) => EngineMedia(
    uri: input.uri,
    headers: input.headers,
    proxyUrl: input.proxyUrl,
    decoder: decoder,
    audioOnly: audioOnly,
    onDemand: input.onDemand,
    start: input.start,
    audio: audio,
    volumeGainDb: volumeGainDb,
  );

  /// The URL to open (a loopback URL for relayed inputs).
  final Uri uri;

  /// Request headers (User-Agent, Referer, Cookie).
  final Map<String, String> headers;

  /// mpv's `http-proxy` ('' for none; always '' for a loopback input).
  final String proxyUrl;

  /// Hardware or software decoding for this open.
  final DecoderMode decoder;

  /// Open without video output (the room's audio-only mode).
  final bool audioOnly;

  /// A recording: its end is normal and it seeks.
  final bool onDemand;

  /// Where to start an on-demand input.
  final Duration? start;

  /// The audio of a split stream (DASH video on demand, A17.6), played
  /// alongside [uri]; null when [uri] carries its own sound (live rooms).
  final ExternalAudio? audio;

  /// Per-room gain; null restores the engine's configured global default.
  final int? volumeGainDb;

  @override
  String toString() => 'EngineMedia(${uri.scheme}://${uri.host}, ${decoder.name}${audioOnly ? ', audio only' : ''})';
}

/// An external audio track: a DASH audio rendition played alongside the
/// video file (mpv `audio-files`, A17.6). It is fetched with the media's
/// headers and proxy, which the CDNs of split streams share with the video.
@immutable
final class ExternalAudio {
  /// Creates the track.
  const new(this.uri);

  /// The audio file.
  final Uri uri;

  @override
  bool operator ==(Object other) => other is ExternalAudio && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;

  @override
  String toString() => 'ExternalAudio(${uri.host})';
}

/// The external audio for a [source] of the plan (the audio rendition on
/// the same CDN as the video line); null for none.
typedef ExternalAudioFor = ExternalAudio? Function(PlaybackSource source);

/// An engine that supports live signed-gain updates without reopening media.
abstract interface class VolumeGainControl {
  /// Applies a room's gain or restores the configured default.
  Future<void> setVolumeGainDb(int? decibels);
}

/// Optional subtitle track & cue bridge implemented by subtitle-capable engines.
///
/// Existing fake/minimal [PlayerEngine] implementations remain valid without
/// implementing this interface.
abstract interface class EngineSubtitleControl implements SubtitleTrackSource;

/// Optional native-frame capture; existing engine implementations remain valid.
abstract interface class VideoFrameCapture {
  /// Returns Dart-owned PNG bytes of the current unscaled video, without UI/subtitles.
  /// Null means no native video frame is currently available.
  Future<Uint8List?> captureVideoFrame();
}

/// One bounded native PNG snapshot, independent of any Flutter texture lifetime.
@immutable
final class VideoFrame {
  const new _(this.pngBytes, this.width, this.height);

  /// Reject truncated/non-PNG replies before a platform picker sees them.
  static VideoFrame? fromPng(Uint8List bytes) {
    const signature = [137, 80, 78, 71, 13, 10, 26, 10];
    const end = [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130];
    if (bytes.length < 57 || bytes.length > 64 * 1024 * 1024) return null;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return null;
    }
    for (var i = 0; i < end.length; i++) {
      if (bytes[bytes.length - end.length + i] != end[i]) return null;
    }
    final header = ByteData.sublistView(bytes);
    if (header.getUint32(8) != 13 || header.getUint32(12) != 0x49484452) return null;
    final width = header.getUint32(16);
    final height = header.getUint32(20);
    if (width == 0 || height == 0 || width > 16384 || height > 16384 || width * height > 64 * 1024 * 1024) {
      return null;
    }
    return VideoFrame._(Uint8List.fromList(bytes).asUnmodifiableView(), width, height);
  }

  /// Complete encoded frame, never a pointer into mpv memory.
  final Uint8List pngBytes;

  /// Native PNG width, independent of the displayed player size/zoom.
  final int width;

  /// Native PNG height.
  final int height;
}

/// One event of the engine, in arrival order.
@immutable
sealed class EngineEvent {
  const new();
}

/// The engine started or stopped advancing playback.
final class EnginePlaying extends EngineEvent {
  /// Creates the event.
  const new({required this.playing});

  /// Whether it plays.
  final bool playing;

  @override
  String toString() => 'EnginePlaying($playing)';
}

/// The engine waits for data (or stopped waiting).
final class EngineBuffering extends EngineEvent {
  /// Creates the event.
  const new({required this.buffering});

  /// Whether it waits.
  final bool buffering;

  @override
  String toString() => 'EngineBuffering($buffering)';
}

/// The source ended (mpv end-of-file).
final class EngineCompleted extends EngineEvent {
  /// Creates the event.
  const new();

  @override
  String toString() => 'EngineCompleted()';
}

/// The displayed video size changed (rotation applied).
final class EngineVideoSize extends EngineEvent {
  /// Creates the event.
  const new(this.width, this.height);

  /// Display width in pixels.
  final int width;

  /// Display height in pixels.
  final int height;

  @override
  String toString() => 'EngineVideoSize($width x $height)';
}

/// The frame rate of the video (mpv's `container-fps`, else a settled
/// `estimated-vf-fps`; U.2i matches the display's refresh rate to it).
final class EngineFrameRate extends EngineEvent {
  /// Creates the event.
  const new(this.fps);

  /// Frames a second.
  final double fps;

  @override
  String toString() => 'EngineFrameRate($fps)';
}

/// The playback position of an on-demand source.
final class EnginePosition extends EngineEvent {
  /// Creates the event.
  const new(this.position);

  /// The position.
  final Duration position;
}

/// The duration of an on-demand source.
final class EngineDuration extends EngineEvent {
  /// Creates the event.
  const new(this.duration);

  /// The duration.
  final Duration duration;
}

/// A presented video frame (Windows: the fork's `frameRevision`). Only a
/// heartbeat: it says nothing about the frame rate.
final class EngineFrame extends EngineEvent {
  /// Creates the event.
  const new();
}

/// A confirmed failure of the current source (the engine already gave
/// recoverable diagnostics their grace window).
final class EngineError extends EngineEvent {
  /// Creates the event.
  const new(this.error);

  /// The failure.
  final PlayerException error;

  @override
  String toString() => 'EngineError($error)';
}

/// The engine contract the session drives (3.x's `UnifiedPlayer`, reduced to
/// what the one mpv engine needs). Implementations: `MpvEngine`, and fakes in
/// tests.
abstract interface class PlayerEngine {
  /// Events of every source, in arrival order.
  Stream<EngineEvent> get events;

  /// Whether [EngineFrame]s are reported, so a frame watchdog applies.
  bool get reportsFrames;

  /// Opens [media] and starts playing. Throws when the open fails.
  Future<void> open(EngineMedia media);

  /// Resumes playback.
  Future<void> play();

  /// Pauses playback.
  Future<void> pause();

  /// Unloads the media but keeps the engine.
  Future<void> stop();

  /// Seeks an on-demand source.
  Future<void> seek(Duration position);

  /// Sets the volume, 0 to 1.
  Future<void> setVolume(double volume);

  /// Turns video output off or on without reopening the source.
  Future<void> setAudioOnly({required bool enabled});

  /// Releases the engine.
  Future<void> dispose();
}

/// An engine that can play an on-demand source faster or slower (V01.8:
/// recordings). Not every engine can; the session asks with `is`.
abstract interface class PlaybackRate {
  /// Sets the speed, 1 = normal.
  Future<void> setRate(double rate);
}

/// Creates an engine on first need.
typedef EngineFactory = Future<PlayerEngine> Function();

/// An interval that the current live demuxer has already buffered and can seek.
final class LiveRewindRange {
  /// Creates a verified interval for one native open.
  const new(this.start, this.end);

  /// Earliest available timestamp.
  final Duration start;

  /// Latest confirmed timestamp.
  final Duration end;

  /// Whether this interval contains [position].
  bool contains(Duration position) => position >= start && position <= end;
}

/// Optional native cache information; unsupported engines expose no range.
abstract interface class LiveRewindCache {
  /// Intervals owned by the current native open.
  Future<List<LiveRewindRange>> readLiveSeekRanges();
}

/// Optional disk resource diagnostics for the currently loaded live source.
abstract interface class LiveRewindStorage {
  /// Whether disk history is active, exhausted, or unavailable.
  RewindStorageMode get rewindStorageMode;

  /// Confirmed file-cache allocation, not the in-memory packet metadata.
  int get rewindStorageBytes;

  /// Configured sampled allocation target.
  int get rewindStorageLimitBytes;
}
