import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:path/path.dart' as p;

/// Only user-selected native mpv/VLC programs have a typed argument profile.
enum LocalPlayerKind {
  /// Native mpv executable.
  mpv,

  /// Native VLC executable.
  vlc,
}

/// A local program selection; it never contains media arguments or credentials.
final class LocalPlayerExecutable {
  const new _(this.path, this.kind);

  /// Parses only absolute local paths with the platform's exact player filename.
  static LocalPlayerExecutable? parse(String path, TargetPlatform platform) {
    if (!externalPlayerSupported(platform) || RegExp(r'[\x00-\x1f\x7f]').hasMatch(path)) return null;
    final windows = platform == TargetPlatform.windows;
    final context = p.Context(style: windows ? p.Style.windows : p.Style.posix);
    if (!context.isAbsolute(path) || windows && (path.startsWith(r'\\') || path.startsWith('//'))) return null;
    final name = windows ? context.basename(path).toLowerCase() : context.basename(path);
    final kind = switch (name) {
      'mpv.exe' when windows => LocalPlayerKind.mpv,
      'vlc.exe' when windows => LocalPlayerKind.vlc,
      'mpv' when !windows => LocalPlayerKind.mpv,
      'vlc' when !windows => LocalPlayerKind.vlc,
      _ => null,
    };
    return kind == null ? null : LocalPlayerExecutable._(path, kind);
  }

  /// Device-local path, not a command template.
  final String path;

  /// Determines the fixed option list.
  final LocalPlayerKind kind;
}

/// No mobile/macOS executable dispatch is offered.
bool externalPlayerSupported(TargetPlatform platform) =>
    platform == TargetPlatform.windows || platform == TargetPlatform.linux;

/// A conservative snapshot of the actual input already prepared for this engine.
/// It contains no original-line fallback and never prints its URI.
final class ExternalPlayerSource {
  const new _(this._input, this.generation, this._uri, this.ready);

  /// Captures current engine input, not PlaybackState.line or a newly resolved URL.
  factory fromSession(PlaybackSession session) => ExternalPlayerSource.inspect(
    input: session.input,
    generation: session.inputGeneration,
    status: session.state.status,
    source: session.state.source,
    recovering: session.state.recovering,
    hasExternalAudioConfiguration: session.hasExternalAudioConfiguration,
  );

  /// Also accepts deterministic fixture inputs without opening a real player.
  factory inspect({
    required MediaInput? input,
    required ({int session, int source}) generation,
    required PlaybackStatus status,
    required PlaybackSource? source,
    bool recovering = false,
    bool hasExternalAudioConfiguration = false,
  }) {
    final uri = input?.uri;
    final ready =
        input != null &&
        uri != null &&
        (status == PlaybackStatus.playing || status == PlaybackStatus.paused) &&
        !recovering &&
        identical(input.source, source) &&
        input.isUsable &&
        input.route == MediaRoute.direct &&
        !input.private &&
        input.headers.isEmpty &&
        input.proxyUrl.isEmpty &&
        input.line?.lease == null &&
        !hasExternalAudioConfiguration &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !RegExp(r'[\x00-\x1f\x7f]').hasMatch(uri.toString());
    return ExternalPlayerSource._(input, generation, ready ? uri : null, ready);
  }

  final MediaInput? _input;
  final Uri? _uri;

  /// Exact current session and source generation.
  final ({int session, int source}) generation;

  /// False means unsupported, never an assertion that a source has no audio.
  final bool ready;

  /// Requires exact input identity, current generation and actual URI.
  bool matches(ExternalPlayerSource other) =>
      ready && other.ready && generation == other.generation && identical(_input, other._input) && _uri == other._uri;

  @override
  String toString() => 'ExternalPlayerSource(ready: $ready)';
}

/// File-picker hook; choosing a path never starts a program.
typedef LocalPlayerSelector = Future<String?> Function();

/// Replaceable executable inspector, including native-format verification.
typedef LocalPlayerInspector = Future<bool> Function(LocalPlayerExecutable program, TargetPlatform platform);

/// Typed arguments only; production refuses any request to use a shell.
typedef LocalPlayerLauncher = Future<void> Function(
  String executable,
  List<String> arguments, {
  required bool runInShell,
});

/// Rejects batch files/scripts even if they were renamed to the player basename.
Future<bool> inspectLocalPlayer(LocalPlayerExecutable program, TargetPlatform platform) async {
  RandomAccessFile? opened;
  try {
    final file = File(program.path);
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.file || platform == TargetPlatform.linux && (stat.mode & 0x49) == 0) {
      return false;
    }
    opened = await file.open();
    final head = await opened.read(64);
    if (platform == TargetPlatform.linux) {
      return head.length >= 4 && head[0] == 0x7f && head[1] == 0x45 && head[2] == 0x4c && head[3] == 0x46;
    }
    if (head.length < 64 || head[0] != 0x4d || head[1] != 0x5a) return false;
    final offset = ByteData.sublistView(head).getUint32(0x3c, Endian.little);
    if (offset < 64 || offset > stat.size - 4) return false;
    await opened.setPosition(offset);
    final signature = await opened.read(4);
    return signature.length == 4 &&
        signature[0] == 0x50 &&
        signature[1] == 0x45 &&
        signature[2] == 0 &&
        signature[3] == 0;
  } on Object {
    return false;
  } finally {
    await opened?.close();
  }
}

/// Starts an independent GUI process; no stdout/stderr or media URL is retained.
Future<void> startLocalPlayer(String executable, List<String> arguments, {required bool runInShell}) async {
  if (runInShell) throw UnsupportedError('Shell dispatch is unavailable');
  await Process.start(executable, arguments, runInShell: runInShell, mode: ProcessStartMode.detached);
}

/// A process-start result, not a claim that the player decoded the media.
enum ExternalPlayerLaunchStatus {
  /// The process was started; decoding is not verified by this result.
  started,

  /// The current prepared source cannot be handed off completely.
  unavailable,

  /// The source retired while the user was making a selection.
  changed,

  /// The selected program is not a supported native executable.
  invalid,

  /// Process launch failed without exposing its arguments.
  failed,

  /// A confirmation is already being processed.
  busy,
}

/// One explicit confirmation; it does not pause or take ownership of App playback.
final class ExternalPlayerHandoff {
  /// Production hooks are replaceable; tests never run an external program.
  new({this.inspect = inspectLocalPlayer, this.launch = startLocalPlayer});

  /// Rechecked immediately before dispatch.
  final LocalPlayerInspector inspect;

  /// Receives an immutable typed argument list and runInShell false.
  final LocalPlayerLauncher launch;
  bool _busy = false;

  /// Async file checks may outlive a room/line change; check again after them.
  Future<ExternalPlayerLaunchStatus> start({
    required LocalPlayerExecutable program,
    required TargetPlatform platform,
    required ExternalPlayerSource selected,
    required ExternalPlayerSource Function() current,
  }) async {
    if (_busy) return ExternalPlayerLaunchStatus.busy;
    if (!externalPlayerSupported(platform) || !selected.ready) return ExternalPlayerLaunchStatus.unavailable;
    if (!selected.matches(current())) return ExternalPlayerLaunchStatus.changed;
    _busy = true;
    try {
      if (!await inspect(program, platform)) return ExternalPlayerLaunchStatus.invalid;
      if (!selected.matches(current())) return ExternalPlayerLaunchStatus.changed;
      final uri = selected._uri!.toString();
      final arguments = switch (program.kind) {
        LocalPlayerKind.mpv => ['--no-config', '--', uri],
        LocalPlayerKind.vlc => ['--no-one-instance', uri],
      };
      await launch(program.path, List.unmodifiable(arguments), runInShell: false);
      return ExternalPlayerLaunchStatus.started;
    } on Object {
      // Exception text can contain the media address or the user's local path.
      return ExternalPlayerLaunchStatus.failed;
    } finally {
      _busy = false;
    }
  }
}
