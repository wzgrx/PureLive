part of 'update_feed.dart';

/// Builds a stable release snapshot only when GitHub identifies one unambiguous build.
UpdateSnapshot? parseGitHubLatestRelease(Map<String, Object?> json, {required String platform}) {
  if (json['draft'] == true || json['prerelease'] == true) return null;
  final tag = (json['tag_name'] ?? json['tagName'])?.toString().trim() ?? '';
  final version = tag.replaceFirst(RegExp('^[vV]'), '');
  final assets = json['assets'];
  if (versionParts(version) == null || assets is! List) return null;
  final rawFiles = [for (final asset in assets.whereType<Map<Object?, Object?>>()) ReleaseFile.fromJson(asset.cast())];
  final prefix = RegExp('^PureLive-${RegExp.escape(version)}-(\\d+)-');
  final builds = <int>{};
  for (final file in rawFiles) {
    if (file.hasInvalidIntegrity || updateDownloadUri(file.url)?.host.toLowerCase() != 'github.com') continue;
    final match = prefix.firstMatch(file.name);
    if (match == null) continue;
    final build = int.tryParse(match.group(1)!);
    if (build != null && build > 0) builds.add(build);
  }
  if (builds.length != 1) return null;

  final abis = {
    if (PackageKind.androidArm64.pick(rawFiles) != null) 'arm64-v8a',
    if (PackageKind.androidArm32.pick(rawFiles) != null) 'armeabi-v7a',
    if (PackageKind.androidX64.pick(rawFiles) != null) 'x86_64',
  };
  final info = UpdateInfo(
    version: version,
    buildNumber: builds.single,
    log: json['body']?.toString() ?? '',
    releaseUrl: json['html_url']?.toString() ?? '',
    androidAbis: abis.isEmpty ? const {'arm64-v8a'} : abis,
    windowsMsixAvailable: PackageKind.windowsMsix.pick(rawFiles) != null,
  );
  final matched = [
    for (final file in rawFiles)
      if (fileMatchesUpdate(info, file)) file,
  ];
  if (!_platformHasPackages(platform, info, matched)) return null;
  return UpdateSnapshot(info: info, files: matched);
}

bool _platformHasPackages(String platform, UpdateInfo info, List<ReleaseFile> files) => switch (platform) {
  'android' =>
    info.androidAbis.isNotEmpty &&
        info.androidAbis.every(
          (abi) => switch (abi) {
            'arm64-v8a' => PackageKind.androidArm64.pick(files) != null,
            'armeabi-v7a' => PackageKind.androidArm32.pick(files) != null,
            'x86_64' => PackageKind.androidX64.pick(files) != null,
            _ => false,
          },
        ),
  'windows' => PackageKind.windowsSetup.pick(files) != null || PackageKind.windowsPortable.pick(files) != null,
  'linux' => PackageKind.linuxTarball.pick(files) != null,
  'macos' => PackageKind.macosDmg.pick(files) != null || PackageKind.macosZip.pick(files) != null,
  'ios' => files.any((file) => file.name.endsWith('.ipa')),
  _ => files.isNotEmpty,
};

/// The update platform key of this device (3.x `_currentPlatformKey`).
String currentUpdatePlatform() {
  if (Platform.isWindows) return 'windows';
  if (Platform.isAndroid) return 'android';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isIOS) return 'ios';
  if (Platform.isLinux) return 'linux';
  return 'default';
}

/// Reads update files from official GitHub raw URLs and verified mirrors.
class UpdateFeed {
  /// When [githubOrigin] is true, only official GitHub raw URLs are queried.
  /// When false, live-verified mirrors are raced alongside the official origin.
  /// `sourceUrls` injects deterministic offline source races in tests. [now]
  /// bypasses stale CDN caches.
  new(
    this.http, {
    required this.githubOrigin,
    String? platform,
    DateTime Function()? now,
    this.originGrace = const Duration(seconds: 2),
    this._sourceUrls,
  }) : platform = platform ?? currentUpdatePlatform(),
       _now = now ?? DateTime.now;

  /// Transport.
  final LiveHttp http;

  /// Whether to bypass mirrors and query only official GitHub raw URLs.
  final bool githubOrigin;

  /// The `platforms` key of `version.json`.
  final String platform;

  /// Bounded grace window given to GitHub origins after the first
  /// valid fallback CDN mirror responds.
  final Duration originGrace;

  final DateTime Function() _now;
  final List<Uri> Function(String path)? _sourceUrls;
  UpdateSnapshot? _lastSnapshot;
  UpdateSnapshot? _latestApiSnapshot;
  int _generation = 0;
  bool _active = true;
  final Set<CancelToken> _requests = {};

  /// Whether this feed still owns the selected source policy.
  bool get isActive => _active;

  /// Retires a replaced feed without closing the app's shared transport.
  void deactivate() {
    _active = false;
    _generation++;
    for (final cancel in _requests.toList()) {
      cancel.cancel();
    }
  }

  static const Map<String, String> _headers = {
    'user-agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/151.0.0.0 Safari/537.36',
    'accept': 'application/json,text/plain,*/*',
  };

  List<Uri> _sources(String path) {
    final stamp = '${_now().millisecondsSinceEpoch}';
    final urls =
        _sourceUrls?.call(path) ?? (githubOrigin ? [updateRepository.raw(path)] : updateRepository.cdnMirrors(path));
    return [
      for (final url in urls) url.replace(queryParameters: {...url.queryParameters, 'ts': stamp}),
    ];
  }

  /// GitHub takes precedence over mirrors, even when it reports an older release.
  /// A valid mirror starts [originGrace] so unreachable origins cannot stall the check.
  Future<UpdateInfo?> latest({Duration timeout = const Duration(seconds: 10)}) async {
    if (!isActive) return null;
    _latestApiSnapshot = null;
    final sources = [
      ..._sources('assets/version.json'),
      if (!githubOrigin && _sourceUrls == null)
        Uri.https('api.github.com', '/repos/${updateRepository.owner}/${updateRepository.repo}/releases/latest'),
    ];
    if (sources.isEmpty) return null;
    final tokens = [for (final _ in sources) CancelToken()];
    _requests.addAll(tokens);
    final finished = Completer<void>();
    var pending = sources.length;
    bool isOrigin(Uri url) => url.host == 'raw.githubusercontent.com' || url.host == 'api.github.com';
    var pendingOrigins = sources.where(isOrigin).length;
    final hasOrigin = pendingOrigins > 0;
    UpdateInfo? originEligible;
    UpdateInfo? originOlder;
    UpdateInfo? mirrorEligible;
    UpdateInfo? mirrorOlder;
    var accepting = true;
    Timer? graceTimer;
    late final Timer timer;

    void finish() {
      accepting = false;
      timer.cancel();
      graceTimer?.cancel();
      graceTimer = null;
      if (!finished.isCompleted) finished.complete();
    }

    timer = Timer(timeout, finish);

    void armOriginGraceIfNeeded() {
      if (!accepting || !hasOrigin || graceTimer != null) return;
      final clamped = originGrace < Duration.zero ? Duration.zero : originGrace;
      graceTimer = Timer(clamped, finish);
    }

    for (final (index, source) in sources.indexed) {
      final origin = isOrigin(source);
      unawaited(() async {
        try {
          final response = await http.send(
            LiveRequest(site: 'update', url: source, headers: _headers, timeout: timeout, cancel: tokens[index]),
          );
          if (!isActive || !accepting || response.status != 200) return;
          final json = response.json;
          if (json is! Map<String, Object?>) return;
          final UpdateInfo info;
          if (source.host == 'api.github.com') {
            final apiSnapshot = parseGitHubLatestRelease(json, platform: platform);
            if (apiSnapshot == null) return;
            _latestApiSnapshot = apiSnapshot;
            info = apiSnapshot.info;
          } else {
            info = UpdateInfo.fromJson(json, platform: platform);
          }
          if (info.isNewer && !info.isInstallableUpdate) return;
          if (info.olderThan(appVersion, appBuild)) {
            if (origin) {
              if (originOlder == null || info.newerThan(originOlder!.version, originOlder!.buildNumber)) {
                originOlder = info;
              }
            } else {
              if (mirrorOlder == null || info.newerThan(mirrorOlder!.version, mirrorOlder!.buildNumber)) {
                mirrorOlder = info;
              }
              armOriginGraceIfNeeded();
            }
            return;
          }
          if (origin) {
            if (originEligible == null || info.newerThan(originEligible!.version, originEligible!.buildNumber)) {
              originEligible = info;
            }
            if (info.isInstallableUpdate) finish();
          } else {
            if (mirrorEligible == null || info.newerThan(mirrorEligible!.version, mirrorEligible!.buildNumber)) {
              mirrorEligible = info;
            }
            armOriginGraceIfNeeded();
          }
        } on Object {
          // Another mirror may still supply valid metadata.
        } finally {
          if (origin) pendingOrigins--;
          // A cached raw response may lag behind the GitHub release.
          if (--pending == 0 || (pendingOrigins == 0 && (originEligible != null || originOlder != null))) finish();
        }
      }());
    }
    await finished.future;
    finish();
    for (final token in tokens) {
      token.cancel();
    }
    _requests.removeAll(tokens);
    if (!isActive) return null;
    if (originEligible != null || originOlder != null) return originEligible ?? originOlder;
    return mirrorEligible ?? mirrorOlder;
  }

  /// Every release, newest first; null when no source answered. A targeted
  /// [matching] check ignores empty/stale histories until matching assets
  /// arrive; the unfiltered history browser retains its original behavior.
  Future<List<ReleaseInfo>?> releases({Duration timeout = const Duration(seconds: 15), UpdateInfo? matching}) async {
    if (!isActive) return null;
    final result = await raceFirst<List<ReleaseInfo>>(_sources('assets/releases.json'), (url, cancel) async {
      if (!isActive) return null;
      _requests.add(cancel);
      try {
        final response = await http.send(
          LiveRequest(site: 'update', url: url, headers: _headers, timeout: timeout, cancel: cancel),
        );
        if (!isActive || response.status != 200) return null;
        final releases = parseReleases(response.json);
        if (matching != null && !_hasPlatformPackages(matching, filesForUpdate(matching, releases))) return null;
        return releases;
      } finally {
        _requests.remove(cancel);
      }
    }, timeout: timeout);
    return isActive ? result : null;
  }

  bool _hasPlatformPackages(UpdateInfo info, List<ReleaseFile> files) => _platformHasPackages(platform, info, files);

  /// Resolves a version and its exact assets as one immutable result.
  /// At most the existing 10-second version and 15-second history budgets
  /// are used. The last valid in-memory result survives offline/stale checks,
  /// but is explicitly marked last-known rather than newly confirmed.
  Future<UpdateSnapshot?> check() async {
    if (!isActive) return null;
    final generation = ++_generation;
    UpdateInfo? info;
    try {
      info = await latest();
    } on Object {
      info = null;
    }
    if (!isActive) return null;
    final previous = _lastSnapshot;
    if (info == null ||
        (info.isNewer && !info.isInstallableUpdate) ||
        (previous != null && previous.info.newerThan(info.version, info.buildNumber))) {
      return previous?.asLastKnown();
    }
    var files = const <ReleaseFile>[];
    if (info.isNewer) {
      final api = _latestApiSnapshot;
      try {
        files = filesForUpdate(info, await releases(matching: info) ?? const []);
      } on Object {
        // The release page remains usable when matching packages are absent.
      }
      if (files.isEmpty &&
          api != null &&
          api.info.sameVersion(info.version) &&
          api.info.buildNumber == info.buildNumber &&
          _hasPlatformPackages(info, api.files)) {
        files = api.files;
      }
    }
    if (!isActive) return null;
    final current = _lastSnapshot;
    if (current != null && current.info.newerThan(info.version, info.buildNumber)) return current.asLastKnown();
    if (files.isEmpty &&
        current != null &&
        current.info.sameVersion(info.version) &&
        current.info.buildNumber == info.buildNumber &&
        current.files.isNotEmpty) {
      return current.asLastKnown();
    }
    final snapshot = UpdateSnapshot(info: info, files: files);
    if (generation == _generation ||
        current == null ||
        info.newerThan(current.info.version, current.info.buildNumber)) {
      _lastSnapshot = snapshot;
    }
    return snapshot;
  }
}

/// The update feed of the pages (tests replace it).
final Provider<UpdateFeed> updateFeedProvider = Provider<UpdateFeed>((ref) {
  final services = ref.watch(appServicesProvider);
  final origin = ref.watch(
    settingProvider(Settings.useGitHubOriginForUpdates).select((value) {
      final selected = value.value;
      return selected is bool ? selected : services.store.settings.get(Settings.useGitHubOriginForUpdates);
    }),
  );
  final feed = UpdateFeed(services.http, githubOrigin: origin);
  ref.onDispose(feed.deactivate);
  return feed;
});
