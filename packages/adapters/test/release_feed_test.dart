import 'package:astra_adapters/release_feed.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const feed = ReleaseFeed('android', 'arm64-v8a');
  const legacy = 'https://github.com/liuchuancong/pure_live/releases';
  const live = 'https://github.com/wzgrx/PureLive/releases';
  const page = '$live/tag/v6.3.0+16300';
  const pointer = {
    'version': '6.3.0',
    'build_number': 16300,
    'download_url': page,
    'android_abis': ['arm64-v8a', 'armeabi-v7a', 'x86_64'],
  };
  final identity = {'size_bytes': 100, 'sha256': 'a' * 64};

  test('old APK labels are canonical browser links, never installable', () {
    const url = '$legacy/download/v2.0.3';
    final entry = feed.history([
      {
        'version': '2.0.3',
        'github': '$legacy/tag/v2.0.3',
        'files': [
          {'name': 'arm64-v8a', 'url': '$url/app-arm64-v8a-release.apk'},
          {'name': '2.0.3-armeabi-v7a-TV', 'url': '$url/2.0.3-app-armeabi-v7a-release-TV.apk'},
          {'name': 'x86_64', 'url': '$url/app-x86_64-release.apk', ...identity},
          {'name': 'release', 'url': '$legacy/download/v2.0.2/app-release.apk'},
          {'name': 'release', 'url': '$live/download/v2.0.3/app-release.apk'},
          {'name': 'release', 'url': '$url/unrelated.apk'},
        ],
      },
    ]).single;
    expect(entry.resources.map((r) => r.name), [
      '2.0.3-app-armeabi-v7a-release-TV.apk',
      'app-arm64-v8a-release.apk',
    ]);
    expect(entry.resources.every((r) => r.verified == null && r.uri.pathSegments.last == r.name), isTrue);
    expect(entry.assets, isEmpty);
  });

  test('current releases require exact names, build and tag', () {
    const apk = 'PureLive-6.3.0-16300-android-arm64-v8a-release.apk';
    final entry = {
      'version': '6.3.0',
      'github': page,
      'build_number': 16300,
      'files': [
        {'name': 'arm64-v8a', 'url': '$live/download/v6.3.0+16300/app-arm64-v8a-release.apk'},
        {'name': apk, 'url': '$live/download/v6.3.0+16300/other.apk', ...identity},
        {'name': apk, 'url': '$live/download/v6.3.0+16301/$apk', ...identity},
      ],
    };
    final history = feed.history([entry]);
    expect(history.single.resources, isEmpty);
    expect(feed.pointer({...pointer, 'download_url': '$live/tag/v6.3.0'}).match(history), isNull);
  });

  test('ambiguous targets stay visible in history but are never recommended', () {
    for (final (platform, abi, valid, ambiguous) in const [
      (
        'android',
        'x86_64',
        'debug-signed-android-x86_64-release.apk',
        'android-arm64-v8a-android-x86_64.apk',
      ),
      ('windows', 'x64', 'windows-x64-setup.exe', 'unsigned-windows-x64-setup.exe'),
      ('macos', 'arm64', 'macos-universal.zip', 'macos-universal.linux-x64.zip'),
      ('linux', 'x64', 'linux-x64.tar.gz', 'linux-x64.arm64.tar.gz'),
      ('ios', 'unknown', 'ios-unsigned.ipa', 'ios-unsigned-simulator.ipa'),
    ]) {
      final client = ReleaseFeed(platform, abi);
      final names = [
        for (final target in [valid, ambiguous]) 'PureLive-6.3.0-16300-$target',
      ];
      final rows = client.history([
        {
          'version': '6.3.0',
          'github': page,
          'files': [
            for (final name in names) {'name': name, 'url': '$live/download/v6.3.0+16300/$name', ...identity},
          ],
        },
      ]);
      expect(client.pointer(pointer).match(rows)!.assets.map((f) => f.name), [names.first], reason: platform);
      expect(rows.single.resources.singleWhere((f) => f.name == names.last).verified, isNull);
    }
  });

  test('specific APK takes precedence over universal and history is export-only', () {
    final files = [
      for (final abi in ['universal', 'arm64-v8a', 'x86_64']) 'PureLive-6.3.0-16300-android-$abi-release.apk',
      'PureLive-6.3.0-16300-android-arm64-v8a-unsigned.apk',
      'PureLive-6.3.0-16300-android-arm64-v8a-android-x86_64.apk',
    ];
    final history = feed.history([
      {
        'version': '6.3.0',
        'github': page,
        'build_number': 16300,
        'files': [
          for (final name in files) {'name': name, 'url': '$live/download/v6.3.0%2B16300/$name', ...identity},
        ],
      },
    ]);
    final update = feed.pointer(pointer).match(history)!;
    expect(update.assets.map((f) => f.name), [files[1], files[0]]);
    expect(update.assets.every((f) => f.action == PackageAction.android), isTrue);
    final archive = history.single.resources.map((r) => r.verified).whereType<ReleaseAsset>();
    expect(archive.length, 2);
    expect(archive.every((f) => f.historical && f.action == PackageAction.export), isTrue);
    final fallback = feed
        .pointer({
          ...pointer,
          'android_abis': ['x86_64'],
        })
        .match(history)!;
    expect(fallback.assets.single.name, files.first);
  });
}
