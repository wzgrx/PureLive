// Offline check for the public update feed. Does not download or publish files.
import 'dart:convert';
import 'dart:io';

import 'package:astra_adapters/release_feed.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

List _history(String path) {
  final data = jsonDecode(File(path).readAsStringSync());
  return (data is Map ? data['releases'] : data) as List;
}

void _check(bool condition, String message) {
  if (!condition) throw FormatException(message);
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 3) {
    stderr.writeln('release_probe.dart <assets-dir> [previous-releases.json [packages-dir]]');
    exitCode = 64;
    return;
  }
  final manifest = jsonDecode(File('${args.first}/version.json').readAsStringSync());
  final rows = _history('${args.first}/releases.json');
  if (args.length >= 2) {
    final previous = _history(args[1]);
    _check(
      previous.isNotEmpty &&
          rows.length > previous.length &&
          jsonEncode(rows.skip(rows.length - previous.length).toList()) == jsonEncode(previous),
      'Previous releases must remain intact and in order',
    );
  }

  // A coordinated release must agree with what clients reading only the
  // top-level pointer see, even when every platform overrides it.
  final root = Map.of(manifest as Map)..remove('platforms');
  final target = const ReleaseFeed('android', 'arm64-v8a').pointer(root).current;
  final selected = <String, ReleaseAsset>{};
  for (final (platform, abi, portable) in const [
    ('android', 'arm64-v8a', false),
    ('android', 'armeabi-v7a', false),
    ('android', 'x86_64', false),
    ('windows', 'x64', false),
    ('windows', 'x64', true),
    ('linux', 'x64', false),
    ('macos', 'x64', false),
    ('macos', 'arm64', false),
    ('ios', 'unknown', false),
  ]) {
    final feed = ReleaseFeed(platform, abi, preferPortable: portable);
    final history = feed.history(rows);
    if (selected.isEmpty) {
      _check(
        rows.isNotEmpty && feed.history([rows.first]).single.number.id == target.number.id,
        'First history entry must be the release being distributed',
      );
      final count = rows.fold<int>(0, (sum, row) => sum + ((row['files'] as List?)?.length ?? 0));
      _check(
        history.length == rows.length && history.expand((r) => r.resources).length == count,
        'Unrecognized or duplicate releases or files',
      );
      // The client requires a higher build even across marketing versions.
      // Include same-version rebuilds and feeds checked without a prior file.
      for (final older in history.skip(1)) {
        _check(
          ReleaseSnapshot(older.number, target).canInstall,
          '${target.number.id} cannot upgrade ${older.number.id}',
        );
      }
      stdout.writeln('${history.length} versions, $count files');
    }
    final current = feed.pointer(manifest).match(history);
    if (current == null || current.assets.isEmpty) {
      throw FormatException('No matching packages for $platform $abi');
    }
    _check(
      current.number.id == target.number.id &&
          current.page.pathSegments.last == target.page.pathSegments.last &&
          history.first.number.id == target.number.id,
      'Platform, top-level pointer or newest release disagree for $platform $abi',
    );
    final first = current.assets.first;
    if (platform == 'android') {
      // Neon cannot use the universal fallback.
      _check(first.name.toLowerCase().contains('-android-$abi'), 'Missing dedicated $abi APK');
    } else if (platform == 'windows') {
      _check(
        portable ? first.name.toLowerCase().endsWith('-portable.zip') : first.action == PackageAction.setup,
        'Wrong Windows default (portable=$portable)',
      );
    }
    for (final asset in current.assets) {
      selected[asset.name] = asset;
    }
    stdout.writeln('$platform $abi ${current.number.id} -> ${first.name}');
  }
  // Catch misnamed, unsigned staging or missing-integrity files that every
  // client would skip. The checksums sidecar is not an installable package.
  final declared = (rows.first['files'] as List)
      .map((f) => f['name'] as String)
      .where((name) => name != 'SHA256SUMS.txt')
      .toSet();
  _check(
    declared.length == selected.length && declared.containsAll(selected.keys),
    'Latest files and packages offered to clients differ: '
    '${declared.difference(selected.keys.toSet())} / ${selected.keys.toSet().difference(declared)}',
  );
  if (args.length == 3) {
    for (final asset in selected.values) {
      final file = File('${args.last}/${asset.name}');
      _check(
        await file.length() == asset.bytes &&
            (await sha256.bind(file.openRead()).first).toString() == asset.digest,
        'Unexpected size or digest: ${asset.name}',
      );
    }
  }
  stdout.writeln(
    '${selected.length} selected packages, '
    '${args.length == 3 ? "local bytes verified" : "metadata only"}',
  );
}
