import 'package:astra_contracts/astra_contracts.dart';

/// Decodes public release records without networking or download side effects.
/// Only a current-repository release with a matching version and tag supplies
/// packages for the update prompt. Archive resources remain separate.
final class ReleaseFeed {
  const ReleaseFeed(this.platform, this.abi, {this.preferPortable = false});

  final String platform, abi;
  final bool preferPortable;
  static const repository = '/wzgrx/PureLive';
  static const malformed = Failure(Problem.malformed, '更新数据格式异常，请稍后重试');

  bool isReleasePage(Uri page) => _tag(page, historical: true) != null;

  static const _historyRepositories = {'wzgrx/PureLive', 'wzgrx/pure_live', 'liuchuancong/pure_live'};
  static final _filename = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,179}$');

  static bool _official(Uri? page) =>
      page != null &&
      page.scheme == 'https' &&
      page.host == 'github.com' &&
      page.port == 443 &&
      page.userInfo.isEmpty &&
      !page.hasQuery &&
      !page.hasFragment &&
      // Some archived asset names contain a literal '+' escaped by GitHub.
      // Compare decoded components below. Encoded slashes remain invalid.
      !page.path.replaceAll(RegExp('%2b', caseSensitive: false), '+').contains('%');

  static String? _tag(Uri? page, {bool historical = false}) {
    if (!_official(page)) return null;
    final parts = page!.pathSegments;
    if (parts.length != 5 ||
        parts[2] != 'releases' ||
        parts[3] != 'tag' ||
        !_historyRepositories.contains(parts.take(2).join('/')) ||
        !historical && '/' + parts.take(2).join('/') != repository)
      return null;
    return ReleaseNumber.read(parts.last, null) == null ? null : parts.last;
  }

  // The version/build prefix is validated before matching the entire target.
  // Earlier official APKs carry a debug-signed marker ahead of the platform.
  static final _androidPackage = RegExp(
    r'^(?:(?:debug-)?signed-)?android-(arm64-v8a|armeabi-v7a|x86_64|universal)(?:-release)?\.apk$',
  );

  static bool _universal(ReleaseAsset file) =>
      file.action == PackageAction.android && file.name.toLowerCase().contains('-android-universal');

  PackageAction? _action(String target) {
    if (platform == 'android') {
      final arch = _androidPackage.firstMatch(target)?.group(1);
      return arch == abi || arch == 'universal' ? PackageAction.android : null;
    }
    if (platform == 'ios') {
      return const {'ios-trollstore.ipa', 'ios-unsigned.ipa', 'ios-signed.ipa'}.contains(target)
          ? PackageAction.export
          : null;
    }
    if (platform == 'macos' && const {'macos-universal.dmg', 'macos-universal.zip'}.contains(target)) {
      return PackageAction.reveal;
    }
    if (abi != 'x64' && abi != 'arm64') return null;
    if (target == 'windows-$abi-setup.exe' && platform == 'windows') return PackageAction.setup;
    final formats = switch (platform) {
      'windows' => const ['-portable.zip', '.msix'],
      'macos' => const ['.dmg', '.zip'],
      'linux' => const ['.tar.gz', '.deb', '.appimage'],
      _ => const <String>[],
    };
    return formats.any((suffix) => target == '$platform-$abi$suffix') ? PackageAction.reveal : null;
  }

  // A history link stays attached to the repository and tag that originally
  // published it. Never turn an archived project URL into a current installer.
  Uri? _resourceUrl(Map item, Uri page) {
    final raw = item['url'], name = item['name'];
    if (raw is! String || name is! String || !_filename.hasMatch(name)) return null;
    final url = Uri.tryParse(raw);
    if (url == null || !_official(url)) return null;
    final release = page.pathSegments, parts = url.pathSegments;
    if (parts.length != 6 ||
        parts.take(3).join('/') != release.take(3).join('/') ||
        parts[3] != 'download' ||
        parts[4] != release.last ||
        !_filename.hasMatch(parts.last))
      return null;
    if (parts.last == name) return url;
    // Early pure_live feeds used display labels like "arm64-v8a" rather
    // than filenames. Never reinterpret a current or integrity-bound name.
    if (release[1] != 'pure_live' ||
        item.containsKey('size_bytes') ||
        item.containsKey('sha256') ||
        !parts.last.endsWith('.apk'))
      return null;
    final file = parts.last;
    if (file == '$name-release.apk' || file == 'app-$name-release.apk' || file == 'app-$name.apk') return url;
    // TV builds put the version before app- and the device class last.
    final tv = RegExp(r'^(\d+\.\d+\.\d+)-app-(arm64-v8a|armeabi-v7a|x86_64)-release-TV\.apk$')
        .firstMatch(file);
    return tv != null && name == '${tv[1]}-${tv[2]}-TV' ? url : null;
  }

  ReleaseAsset? _asset(Map item, Uri url, ReleaseNumber number) {
    final name = item['name'] as String;
    final bytes = item['size_bytes'], digest = item['sha256'];
    final prefix = 'PureLive-${number.version}-${number.build}-';
    if (!name.startsWith(prefix) ||
        bytes is! int ||
        bytes < 1 ||
        bytes > 2147483648 ||
        digest is! String ||
        !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(digest))
      return null;
    final action = _action(name.substring(prefix.length).toLowerCase());
    return action == null ? null : ReleaseAsset(name, url, bytes, digest.toLowerCase(), action);
  }

  bool _published(Map data) =>
      (!data.containsKey('prerelease') || data['prerelease'] == false) &&
      (!data.containsKey('draft') || data['draft'] == false);

  PublishedRelease? _parse(Object? data, {bool latest = false}) {
    if (data is! Map || !_published(data)) return null;
    final build = data['build_number'];
    if (data.containsKey('build_number') &&
        (build is! int && build is! String || !RegExp(r'^[1-9]\d{0,9}$').hasMatch(build.toString())))
      return null;
    final declared = ReleaseNumber.read(data['version'].toString(), build);
    if (declared == null || latest && (build == null || declared.build < 1)) return null;
    final page = Uri.tryParse(data[latest ? 'download_url' : 'github'].toString());
    final tag = _tag(page, historical: !latest);
    final named = tag == null ? null : ReleaseNumber.read(tag, null);
    if (named == null ||
        page == null ||
        named.version != declared.version ||
        named.build != 0 && declared.build != 0 && named.build != declared.build)
      return null;

    final items = data['files'];
    final Iterable<Map> records = !latest && items is List ? items.whereType<Map>().take(100) : const <Map>[];
    final links = <String, ({Map row, Uri url})>{};
    final repeated = <String>{};
    final builds = <int>{};
    final stamp = RegExp('^PureLive-' + RegExp.escape(declared.version) + r'-([1-9]\d{0,9})-');
    for (final item in records) {
      final url = _resourceUrl(item, page);
      if (url == null) continue;
      // The browser and the UI must refer to the same file, including
      // when two different legacy labels point at a single URL.
      final name = url.pathSegments.last;
      if (links.containsKey(name)) repeated.add(name);
      links[name] = (row: item, url: url);
      if (item['name'] != name) continue; // A display alias cannot declare a build.
      final n = int.tryParse(stamp.firstMatch(name)?.group(1) ?? '');
      if (n != null && n <= 0x7fffffff) builds.add(n);
    }
    final number = declared.build > 0
        ? declared
        : named.build > 0
        ? named
        : builds.length == 1
        ? ReleaseNumber(declared.major, declared.minor, declared.patch, builds.single)
        : declared;
    final files = <ReleaseAsset>[];
    final resources = <ReleaseResource>[];
    for (final entry in links.entries) {
      if (repeated.contains(entry.key)) continue;
      final item = entry.value;
      final file = number.build > 0 && _tag(page) != null ? _asset(item.row, item.url, number) : null;
      if (file != null) files.add(file);
      resources.add(ReleaseResource(entry.key, item.url, verified: file?.fromHistory));
    }
    files.sort((a, b) {
      if (platform == 'windows' && preferPortable) {
        final zipA = a.name.toLowerCase().endsWith('-portable.zip');
        final zipB = b.name.toLowerCase().endsWith('-portable.zip');
        if (zipA != zipB) return zipA ? -1 : 1;
      }
      final action = a.action.index.compareTo(b.action.index);
      if (action != 0) return action;
      if (platform == 'android') {
        final genericA = _universal(a), genericB = _universal(b);
        if (genericA != genericB) return genericA ? 1 : -1;
      }
      return a.name.compareTo(b.name);
    });
    resources.sort((a, b) {
      if ((a.verified == null) != (b.verified == null)) return a.verified == null ? 1 : -1;
      return a.name.compareTo(b.name);
    });
    final text = data[latest ? 'version_desc' : 'changelog'];
    return PublishedRelease(
      number,
      page,
      text is String ? text.trim() : '',
      date: data['date']?.toString() ?? '',
      assets: List.unmodifiable(files),
      resources: List.unmodifiable(resources),
    );
  }

  bool _offered(ReleaseAsset file, Map manifest) {
    if (platform == 'android') {
      final abis = manifest['android_abis'];
      if (abis != null && abis is! List) return false;
      final available = abis is List ? abis : const ['arm64-v8a'];
      if (_universal(file)) return true;
      return available.contains(abi);
    }
    if (file.name.toLowerCase().endsWith('.msix')) return manifest['windows_msix_available'] == true;
    return true;
  }

  List<PublishedRelease> history(Object? reply) {
    final data = reply is Map ? reply['releases'] : reply;
    if (data is! List || data.length > 10000) throw malformed;
    final rows = <String, PublishedRelease>{};
    for (final item in data) {
      final r = _parse(item);
      if (r == null) continue;
      final key = r.number.id, old = rows[key];
      if (old == null) {
        rows[key] = r;
      } else {
        // A repeated build identity is not evidence that either set of
        // packages is current. Preserve its notes and page, skip downloads.
        rows[key] = PublishedRelease(old.number, old.page, old.notes, date: old.date);
      }
    }
    if (rows.isEmpty) throw malformed;
    final sorted = rows.values.toList()..sort((a, b) => b.number.compareTo(a.number));
    return List.unmodifiable(sorted);
  }

  ReleasePointer pointer(Object? data) {
    if (data is! Map || !_published(data)) throw malformed;
    final platforms = data['platforms'];
    if (platforms != null && platforms is! Map) throw malformed;
    final own = platforms is Map ? platforms[platform] : null;
    if (platforms is Map && !platforms.containsKey(platform)) {
      throw const Failure(Problem.unsupported, '正式版尚未提供当前平台的更新');
    }
    if (platforms is Map && own is! Map) throw malformed;
    final manifest = {...data, if (own is Map) ...own};
    final current = _parse(manifest, latest: true);
    if (current == null) throw malformed;
    return ReleasePointer._(current, (file) => _offered(file, manifest));
  }
}

final class ReleasePointer {
  const ReleasePointer._(this.current, this._offered);
  final PublishedRelease current;
  final bool Function(ReleaseAsset) _offered;

  PublishedRelease? match(Iterable<PublishedRelease> history) {
    final release = history
        .where(
          (r) =>
              r.number.compareTo(current.number) == 0 &&
              ReleaseFeed._tag(r.page) == ReleaseFeed._tag(current.page),
        )
        .firstOrNull;
    if (release == null) return null;
    return PublishedRelease(
      current.number,
      current.page,
      current.notes.isEmpty ? release.notes : current.notes,
      date: release.date,
      assets: List.unmodifiable(release.assets.where(_offered)),
    );
  }
}
