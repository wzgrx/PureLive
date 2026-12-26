import 'package:live_translate/src/audio/flv_audio_tag_tap.dart';
import 'package:live_translate/src/audio/hls_audio_subscriber.dart';
import 'package:live_translate/src/audio/timed_pcm_bridge.dart';
import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/runtime_models.dart';

/// Context passed into [AudioSourceResolver.resolve] describing available backends.
final class AudioSourceContext {
  /// Creates an audio resolution context.
  const new({
    this.streamUri,
    this.streamLabel = '',
    this.isStandaloneWindow = false,
    this.isDlnaCast = false,
    this.isTimeshiftOrRewind = false,
    this.playerPcmSource,
    this.flvTap,
    this.hlsSubscriber,
    this.localMediaSource,
  });

  /// Active media URI.
  final Uri? streamUri;

  /// Stream format/protocol label (e.g., `flv`, `hls`, `ts`).
  final String streamLabel;

  /// Whether playback runs in a standalone external window.
  final bool isStandaloneWindow;

  /// Whether playback is cast via DLNA.
  final bool isDlnaCast;

  /// Whether playback is currently behind the live edge in timeshift/rewind.
  final bool isTimeshiftOrRewind;

  /// Direct player PCM source, when available.
  final AudioSource? playerPcmSource;

  /// Passive FLV audio tag tap, when available.
  final FlvAudioTagTap? flvTap;

  /// Non-destructive HLS segment subscriber, when available.
  final HlsAudioSubscriber? hlsSubscriber;

  /// Local recording/VOD PCM source, when available.
  final AudioSource? localMediaSource;
}

/// Result of capability-driven audio source selection.
final class AudioSourceResolution {
  /// Creates a resolution result.
  const new({required this.source, required this.kind, this.unavailableReason});

  /// Selected [AudioSource] (may be [UnavailableAudioSource]).
  final AudioSource source;

  /// Selected [AudioSourceKind].
  final AudioSourceKind kind;

  /// Structured unavailability reason when [isAvailable] is false.
  final TranslationStateReason? unavailableReason;

  /// Whether a usable synchronized audio source was resolved.
  bool get isAvailable => kind != AudioSourceKind.unavailable;
}

/// Capability-driven audio source resolver enforcing zero-extra-connection priority:
/// `PlayerPcm > FlvAudioTagTap > HlsAudioSubscriber > LocalMedia > Unavailable`.
final class AudioSourceResolver {
  /// Creates an audio source resolver.
  const new();

  /// Resolves the highest-priority available [AudioSource] for [context].
  AudioSourceResolution resolve(AudioSourceContext context) {
    final playerPcm = context.playerPcmSource;
    if (playerPcm != null && playerPcm.capabilities.isAvailable) {
      return AudioSourceResolution(source: playerPcm, kind: AudioSourceKind.playerPcm);
    }

    if (context.isDlnaCast || context.isStandaloneWindow) {
      return const AudioSourceResolution(
        source: UnavailableAudioSource(reason: 'standalone_or_cast_no_audio'),
        kind: AudioSourceKind.unavailable,
        unavailableReason: TranslationStateReason.standaloneOrCastNoAudio,
      );
    }

    final lowerPath = context.streamUri?.path.toLowerCase() ?? '';
    final lowerLabel = context.streamLabel.toLowerCase();
    final isLocalFile = context.streamUri?.scheme == 'file';
    final isFlv = lowerLabel.contains('flv') || lowerPath.endsWith('.flv');
    final isHls =
        lowerLabel.contains('hls') || lowerLabel == 'ts' || lowerLabel == 'fmp4' || lowerPath.endsWith('.m3u8');

    if (isLocalFile && context.localMediaSource != null && context.localMediaSource!.capabilities.isAvailable) {
      return AudioSourceResolution(source: context.localMediaSource!, kind: AudioSourceKind.localMedia);
    }

    if (context.isTimeshiftOrRewind) {
      if (context.localMediaSource != null && context.localMediaSource!.capabilities.supportsTimeshift) {
        return AudioSourceResolution(
          source: context.localMediaSource!,
          kind: context.localMediaSource!.capabilities.kind,
        );
      }
      return const AudioSourceResolution(
        source: UnavailableAudioSource(reason: 'timeshift_requires_player_pcm'),
        kind: AudioSourceKind.unavailable,
        unavailableReason: TranslationStateReason.noAudioSource,
      );
    }

    if (context.flvTap != null &&
        context.flvTap!.capabilities.isAvailable &&
        (isFlv || context.hlsSubscriber == null)) {
      return AudioSourceResolution(source: context.flvTap!, kind: AudioSourceKind.flvAudioTap);
    }

    if (context.hlsSubscriber != null &&
        context.hlsSubscriber!.capabilities.isAvailable &&
        (isHls || context.flvTap == null)) {
      return AudioSourceResolution(source: context.hlsSubscriber!, kind: AudioSourceKind.hlsSegment);
    }

    if (context.localMediaSource != null && context.localMediaSource!.capabilities.isAvailable) {
      return AudioSourceResolution(
        source: context.localMediaSource!,
        kind: context.localMediaSource!.capabilities.kind,
      );
    }

    return const AudioSourceResolution(
      source: UnavailableAudioSource(),
      kind: AudioSourceKind.unavailable,
      unavailableReason: TranslationStateReason.noAudioSource,
    );
  }
}
