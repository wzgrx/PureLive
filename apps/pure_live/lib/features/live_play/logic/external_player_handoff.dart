import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:path/path.dart' as p;

/// Supported local desktop player programs with typed, shell-free argument profiles.
enum LocalPlayerKind {
  /// Native mpv executable.
  mpv('mpv'),

  /// Native mpv.net executable (Windows).
  mpvNet('mpv.net'),

  /// Native VLC executable.
  vlc('VLC'),

  /// Native PotPlayer executable (Windows).
  potPlayer('PotPlayer'),

  /// Native MPC-HC / MPC-BE executable (Windows).
  mpcHc('MPC-HC'),

  /// Native IINA executable (macOS).
  iina('IINA'),

  /// Native Celluloid executable (Linux).
  celluloid('Celluloid'),

  /// Native Haruna executable (Linux).
  haruna('Haruna'),

  /// Native SMPlayer executable (Windows/Linux).
  smplayer('SMPlayer');

  new(this.displayName);

  /// User-facing preset name.
  final String displayName;

  /// Whether this player accepts typed CLI flags for safe HTTP headers
  /// (`User-Agent`, `Referer`, and for mpv frontends `Origin`).
  bool get supportsSafeHeaders => switch (this) {
    LocalPlayerKind.mpv ||
    LocalPlayerKind.mpvNet ||
    LocalPlayerKind.vlc ||
    LocalPlayerKind.potPlayer ||
    LocalPlayerKind.iina ||
    LocalPlayerKind.celluloid => true,
    LocalPlayerKind.mpcHc || LocalPlayerKind.haruna || LocalPlayerKind.smplayer => false,
  };
}

/// A local program selection; it never contains media arguments or credentials.
@immutable
final class LocalPlayerExecutable {
  const new _(this.path, this.kind);

  /// Parses only absolute local paths matching a supported desktop player filename.
  static LocalPlayerExecutable? parse(String path, TargetPlatform platform) {
    if (!externalPlayerSupported(platform) || path.isEmpty || RegExp(r'[\x00-\x1f\x7f]').hasMatch(path)) {
      return null;
    }
    final windows = platform == TargetPlatform.windows;
    final macos = platform == TargetPlatform.macOS;
    final context = p.Context(style: windows ? p.Style.windows : p.Style.posix);
    if (!context.isAbsolute(path) || windows && (path.startsWith(r'\\') || path.startsWith('//'))) return null;
    final rawName = context.basename(path);
    final name = windows || macos ? rawName.toLowerCase() : rawName;
    final kind = switch (name) {
      'mpv.exe' when windows => LocalPlayerKind.mpv,
      'mpvnet.exe' when windows => LocalPlayerKind.mpvNet,
      'vlc.exe' when windows => LocalPlayerKind.vlc,
      'potplayermini64.exe' ||
      'potplayer64.exe' ||
      'potplayermini.exe' ||
      'potplayer.exe' when windows => LocalPlayerKind.potPlayer,
      'mpc-hc64.exe' || 'mpc-hc.exe' || 'mpc-be64.exe' || 'mpc-be.exe' when windows => LocalPlayerKind.mpcHc,
      'smplayer.exe' when windows => LocalPlayerKind.smplayer,
      'mpv' when !windows => LocalPlayerKind.mpv,
      'vlc' when !windows => LocalPlayerKind.vlc,
      'celluloid' when platform == TargetPlatform.linux => LocalPlayerKind.celluloid,
      'haruna' when platform == TargetPlatform.linux => LocalPlayerKind.haruna,
      'smplayer' when platform == TargetPlatform.linux => LocalPlayerKind.smplayer,
      'iina' || 'iina-cli' when macos && (rawName == 'iina' || rawName == 'iina-cli') => LocalPlayerKind.iina,
      _ => null,
    };
    return kind == null ? null : LocalPlayerExecutable._(path, kind);
  }

  /// Device-local path, not a command template.
  final String path;

  /// Determines the fixed option list.
  final LocalPlayerKind kind;

  @override
  bool operator ==(Object other) => other is LocalPlayerExecutable && path == other.path && kind == other.kind;

  @override
  int get hashCode => Object.hash(path, kind);
}

/// Desktop platforms support local executable dispatch; mobile platforms do not.
bool externalPlayerSupported(TargetPlatform platform) =>
    platform == TargetPlatform.windows || platform == TargetPlatform.linux || platform == TargetPlatform.macOS;

/// Explains why the current prepared input cannot be handed off directly.
enum ExternalPlayerUnavailableReason {
  /// Stream can be handed off.
  none,

  /// Playback is not ready/active or source identity mismatched.
  notPlaying,

  /// Stream uses a local loopback relay rather than a direct remote URL.
  localRelay,

  /// Stream is marked private and cannot be exposed externally.
  privateSource,

  /// Stream uses a network proxy; proxy URLs/credentials are never passed to CLI args.
  proxyConfigured,

  /// Stream uses separate audio/video tracks that a single URL cannot play.
  separateAudio,

  /// Stream URL is not a clean `http`/`https` address without userInfo or lease.
  unsupportedScheme,
}

/// Safe, non-credential HTTP headers allowed for typed external player handoff.
///
/// Only `User-Agent`, `Referer`, and `Origin` are ever retained. Sensitive
/// headers such as `Cookie`, `Authorization`, and `Proxy-Authorization` are
/// strictly stripped and never forwarded to any child process.
@immutable
final class ExternalPlayerSafeHeaders {
  /// Creates a sanitized header bundle.
  const new({this.userAgent, this.referer, this.origin, this.strippedSensitiveHeaders = false});

  /// Extracts safe playback headers from [raw], strictly stripping credentials.
  factory extract(Map<String, String> raw) {
    String? userAgent;
    String? referer;
    String? origin;
    var strippedSensitive = false;
    for (final MapEntry(:key, :value) in raw.entries) {
      final lower = key.trim().toLowerCase();
      if (lower == 'cookie' || lower == 'authorization' || lower == 'proxy-authorization') {
        if (value.trim().isNotEmpty) strippedSensitive = true;
        continue;
      }
      final clean = _sanitizeHeaderValue(value);
      if (clean == null) continue;
      switch (lower) {
        case 'user-agent':
          userAgent ??= clean;
        case 'referer':
          final valid = _sanitizeHttpHeaderUri(clean);
          if (valid != null) referer ??= valid;
        case 'origin':
          final valid = _sanitizeHttpHeaderUri(clean, disallowCommas: true);
          if (valid != null) origin ??= valid;
      }
    }
    return ExternalPlayerSafeHeaders(
      userAgent: userAgent,
      referer: referer,
      origin: origin,
      strippedSensitiveHeaders: strippedSensitive,
    );
  }

  /// Sanitized `User-Agent` value, if provided.
  final String? userAgent;

  /// Sanitized `Referer` URL (without credentials), if provided.
  final String? referer;

  /// Sanitized `Origin` URL (without credentials or commas), if provided.
  final String? origin;

  /// True when credential headers (`Cookie`/`Authorization`) were stripped.
  final bool strippedSensitiveHeaders;

  /// Whether no safe headers need to be passed.
  bool get isEmpty => userAgent == null && referer == null && origin == null;

  /// Whether at least one safe header is present.
  bool get isNotEmpty => !isEmpty;

  static String? _sanitizeHeaderValue(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 1024 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(trimmed)) {
      return null;
    }
    return trimmed;
  }

  static String? _sanitizeHttpHeaderUri(String value, {bool disallowCommas = false}) {
    if (disallowCommas && value.contains(',')) return null;
    final parsed = Uri.tryParse(value);
    if (parsed == null) return null;
    if ((parsed.scheme != 'http' && parsed.scheme != 'https') || parsed.host.isEmpty || parsed.userInfo.isNotEmpty) {
      return null;
    }
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other is ExternalPlayerSafeHeaders &&
      userAgent == other.userAgent &&
      referer == other.referer &&
      origin == other.origin &&
      strippedSensitiveHeaders == other.strippedSensitiveHeaders;

  @override
  int get hashCode => Object.hash(userAgent, referer, origin, strippedSensitiveHeaders);
}

/// A conservative snapshot of the actual input already prepared for this engine.
/// It contains no original-line fallback and never prints its URI or headers.
final class ExternalPlayerSource {
  const new _(this._input, this.generation, this._uri, this.ready, this.unavailableReason, this.safeHeaders);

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
    final ExternalPlayerUnavailableReason reason;
    if (input == null ||
        uri == null ||
        (status != PlaybackStatus.playing && status != PlaybackStatus.paused) ||
        recovering ||
        !identical(input.source, source) ||
        !input.isUsable) {
      reason = ExternalPlayerUnavailableReason.notPlaying;
    } else if (input.route != MediaRoute.direct) {
      reason = ExternalPlayerUnavailableReason.localRelay;
    } else if (input.private) {
      reason = ExternalPlayerUnavailableReason.privateSource;
    } else if (input.proxyUrl.isNotEmpty) {
      reason = ExternalPlayerUnavailableReason.proxyConfigured;
    } else if (hasExternalAudioConfiguration) {
      reason = ExternalPlayerUnavailableReason.separateAudio;
    } else if (input.line?.lease != null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(uri.toString())) {
      reason = ExternalPlayerUnavailableReason.unsupportedScheme;
    } else {
      reason = ExternalPlayerUnavailableReason.none;
    }
    final ready = reason == ExternalPlayerUnavailableReason.none;
    final headers = ready ? ExternalPlayerSafeHeaders.extract(input!.headers) : const ExternalPlayerSafeHeaders();
    return ExternalPlayerSource._(input, generation, ready ? uri : null, ready, reason, headers);
  }

  final MediaInput? _input;
  final Uri? _uri;

  /// Exact current session and source generation.
  final ({int session, int source}) generation;

  /// False means unsupported, never an assertion that a source has no audio.
  final bool ready;

  /// Why [ready] is false, or [ExternalPlayerUnavailableReason.none].
  final ExternalPlayerUnavailableReason unavailableReason;

  /// Sanitized safe HTTP headers (`User-Agent`/`Referer`/`Origin`) to forward.
  final ExternalPlayerSafeHeaders safeHeaders;

  /// Requires exact input identity, current generation and actual URI.
  bool matches(ExternalPlayerSource other) =>
      ready && other.ready && generation == other.generation && identical(_input, other._input) && _uri == other._uri;

  @override
  String toString() => 'ExternalPlayerSource(ready: $ready, reason: ${unavailableReason.name})';
}

/// File-picker hook; choosing a path never starts a program.
typedef LocalPlayerSelector = Future<String?> Function();

/// Replaceable executable inspector, including native-format verification.
typedef LocalPlayerInspector = Future<bool> Function(LocalPlayerExecutable program, TargetPlatform platform);

/// Auto-discovery hook for installed desktop players.
typedef LocalPlayerDetector = Future<List<LocalPlayerExecutable>> Function(TargetPlatform platform);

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
    if (stat.type != FileSystemEntityType.file ||
        (platform == TargetPlatform.linux || platform == TargetPlatform.macOS) && (stat.mode & 0x49) == 0) {
      return false;
    }
    opened = await file.open();
    final head = await opened.read(64);
    if (platform == TargetPlatform.linux) {
      return head.length >= 4 && head[0] == 0x7f && head[1] == 0x45 && head[2] == 0x4c && head[3] == 0x46;
    }
    if (platform == TargetPlatform.macOS) {
      if (head.length < 4) return false;
      final magic = ByteData.sublistView(head).getUint32(0);
      return const {
        0xfeedface, // MH_MAGIC
        0xcefaedfe, // MH_CIGAM
        0xfeedfacf, // MH_MAGIC_64
        0xcffaedfe, // MH_CIGAM_64
        0xcafebabe, // FAT_MAGIC
        0xbebafeca, // FAT_CIGAM
        0xcafebabf, // FAT_MAGIC_64
        0xbfbafeca, // FAT_CIGAM_64
      }.contains(magic);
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

/// Discovers installed supported desktop players on PATH and standard directories.
Future<List<LocalPlayerExecutable>> detectLocalPlayers(
  TargetPlatform platform, {
  LocalPlayerInspector inspect = inspectLocalPlayer,
  Map<String, String>? environment,
  bool Function(String path)? fileExists,
}) async {
  if (!externalPlayerSupported(platform)) return const [];
  final env = environment ?? Platform.environment;
  final exists = fileExists ?? (path) => File(path).existsSync();
  final windows = platform == TargetPlatform.windows;
  final style = windows ? p.Style.windows : p.Style.posix;
  final ctx = p.Context(style: style);
  final candidates = <String>[];

  void addCandidate(String candidate) {
    if (candidate.isNotEmpty) candidates.add(candidate);
  }

  final rawPath = env['PATH'] ?? env['Path'] ?? '';
  final pathDirs = [
    for (final entry in rawPath.split(windows ? ';' : ':'))
      if (entry.trim().isNotEmpty) entry.trim(),
  ];

  if (windows) {
    const names = [
      'mpv.exe',
      'mpvnet.exe',
      'PotPlayerMini64.exe',
      'PotPlayer64.exe',
      'PotPlayerMini.exe',
      'vlc.exe',
      'mpc-hc64.exe',
      'mpc-be64.exe',
      'smplayer.exe',
    ];
    for (final dir in pathDirs) {
      for (final name in names) {
        addCandidate(ctx.join(dir, name));
      }
    }
    final pf = env['ProgramFiles'] ?? r'C:\Program Files';
    final pf86 = env['ProgramFiles(x86)'] ?? r'C:\Program Files (x86)';
    final localAppData = env['LOCALAPPDATA'] ?? '';
    final userProfile = env['USERPROFILE'] ?? '';
    for (final dir in [
      ctx.join(pf, 'mpv'),
      if (localAppData.isNotEmpty) ctx.join(localAppData, 'Programs', 'mpv.net'),
      ctx.join(pf, 'mpv.net'),
      ctx.join(pf, 'DAUM', 'PotPlayer'),
      ctx.join(pf86, 'DAUM', 'PotPlayer'),
      ctx.join(pf, 'VideoLAN', 'VLC'),
      ctx.join(pf86, 'VideoLAN', 'VLC'),
      ctx.join(pf, 'MPC-HC'),
      ctx.join(pf, 'MPC-BE x64'),
      ctx.join(pf, 'SMPlayer'),
      if (userProfile.isNotEmpty) ctx.join(userProfile, 'scoop', 'shims'),
    ]) {
      if (dir.isEmpty) continue;
      for (final name in names) {
        addCandidate(ctx.join(dir, name));
      }
    }
  } else if (platform == TargetPlatform.macOS) {
    const [
      '/opt/homebrew/bin/mpv',
      '/usr/local/bin/mpv',
      '/Applications/IINA.app/Contents/MacOS/iina-cli',
      '/Applications/VLC.app/Contents/MacOS/VLC',
    ].forEach(addCandidate);
    for (final dir in pathDirs) {
      for (final name in const ['mpv', 'iina-cli', 'iina', 'vlc']) {
        addCandidate(ctx.join(dir, name));
      }
    }
  } else {
    const names = ['mpv', 'vlc', 'celluloid', 'haruna', 'smplayer'];
    for (final dir in {...pathDirs, '/usr/bin', '/usr/local/bin', '/snap/bin'}) {
      for (final name in names) {
        addCandidate(ctx.join(dir, name));
      }
    }
  }

  final found = <LocalPlayerExecutable>[];
  final seenPaths = <String>{};
  final seenKinds = <LocalPlayerKind>{};
  for (final candidate in candidates) {
    final normalized = windows ? candidate.toLowerCase() : candidate;
    if (!seenPaths.add(normalized)) continue;
    final parsed = LocalPlayerExecutable.parse(candidate, platform);
    if (parsed == null || seenKinds.contains(parsed.kind)) continue;
    try {
      if (!exists(parsed.path)) continue;
      if (!await inspect(parsed, platform)) continue;
      seenKinds.add(parsed.kind);
      found.add(parsed);
    } on Object {
      // Unreadable directories or executables are skipped safely.
    }
  }
  const priority = [
    LocalPlayerKind.mpv,
    LocalPlayerKind.mpvNet,
    LocalPlayerKind.iina,
    LocalPlayerKind.potPlayer,
    LocalPlayerKind.vlc,
    LocalPlayerKind.celluloid,
    LocalPlayerKind.haruna,
    LocalPlayerKind.smplayer,
    LocalPlayerKind.mpcHc,
  ];
  found.sort((a, b) => priority.indexOf(a.kind).compareTo(priority.indexOf(b.kind)));
  return List.unmodifiable(found);
}

/// Builds the typed, shell-free CLI argument list for [program] and [selected].
List<String> buildLocalPlayerArguments(LocalPlayerExecutable program, ExternalPlayerSource selected) {
  final uri = selected._uri!.toString();
  final headers = selected.safeHeaders;
  return List.unmodifiable(switch (program.kind) {
    LocalPlayerKind.mpv || LocalPlayerKind.mpvNet => [
      '--no-config',
      if (headers.userAgent case final ua?) '--user-agent=$ua',
      if (headers.referer case final referer?) '--referrer=$referer',
      if (headers.origin case final origin?) '--http-header-fields=Origin: $origin',
      '--',
      uri,
    ],
    LocalPlayerKind.celluloid => [
      if (headers.userAgent case final ua?) '--mpv-user-agent=$ua',
      if (headers.referer case final referer?) '--mpv-referrer=$referer',
      if (headers.origin case final origin?) '--mpv-http-header-fields=Origin: $origin',
      '--',
      uri,
    ],
    LocalPlayerKind.iina => [
      '--no-stdin',
      if (headers.userAgent case final ua?) '--mpv-user-agent=$ua',
      if (headers.referer case final referer?) '--mpv-referrer=$referer',
      if (headers.origin case final origin?) '--mpv-http-header-fields=Origin: $origin',
      uri,
    ],
    LocalPlayerKind.vlc => [
      '--no-one-instance',
      if (headers.userAgent case final ua?) '--http-user-agent=$ua',
      if (headers.referer case final referer?) '--http-referrer=$referer',
      uri,
    ],
    LocalPlayerKind.potPlayer => [
      '/new',
      if (headers.userAgent case final ua?) '/user_agent=$ua',
      if (headers.referer case final referer?) '/referer=$referer',
      uri,
    ],
    LocalPlayerKind.mpcHc => ['/new', uri],
    LocalPlayerKind.haruna || LocalPlayerKind.smplayer => [uri],
  });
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
      final arguments = buildLocalPlayerArguments(program, selected);
      await launch(program.path, arguments, runInShell: false);
      return ExternalPlayerLaunchStatus.started;
    } on Object {
      // Exception text can contain the media address or the user's local path.
      return ExternalPlayerLaunchStatus.failed;
    } finally {
      _busy = false;
    }
  }
}
