import 'dart:io';

/// Names used by the desktop store and the older settings and IPTV import.
/// The directory picker is the only source of a root. Never enumerate the
/// user's other installations, follow a link or retain a chosen directory.
final class LegacyDataFile {
  const LegacyDataFile._(this.root, this.relative, this.stamp, this._wal);
  final (int, DateTime, DateTime)? _wal;
  int get totalBytes => stamp.bytes + (_wal?.$1 ?? 0);
  DateTime get lastModified {
    final time = _wal?.$2;
    return time != null && time.isAfter(stamp.modified) ? time : stamp.modified;
  }
  final Directory root;
  final String relative;
  final ({int bytes, DateTime modified, DateTime changed}) stamp;
  File get file => File.fromUri(root.uri.resolve(relative));
  bool get settings => relative.endsWith('.hive');
  static Iterable<String> get _paths sync* {
    yield 'pure_live.db';
    yield 'UserData/pure_live.db';
    // Only fixed suffixes below the chosen root, even for a backup
    // copied from another OS. The current OS's support path is unrelated.
    const product = '纯粹直播 Pure Live/';
    const company = 'com.mystyle/' + product;
    const windows = [
      product,
      company,
      'Roaming/' + company,
      'AppData/Roaming/' + company,
    ];
    const mac = 'com.mystyle.pureLive/';
    for (final base in [
      ...windows,
      for (final prefix in const ['', 'share/', '.local/share/']) ...[
        prefix + 'com.mystyle.purelive/',
        prefix + 'pure_live/',
      ],
      mac,
      'Application Support/' + mac,
      'Library/Application Support/' + mac,
    ]) {
      yield base + 'pure_live.db';
    }
    for (final base in [
      '',
      'AppData/',
      'PURE_LIVE/',
      'pure_live/',
      'Documents/PURE_LIVE/',
      'Documents/pure_live/',
    ]) {
      yield* _hive(base);
      yield base + 'pure_live_tv.db';
      yield base + 'pure_live_tv/pure_live_tv.db';
      yield base + 'IPTV_CACHE/pure_live_tv/pure_live_tv.db';
    }
    for (final base in windows) {
      yield* _hive(base);
      yield* _hive(base + 'PURE_LIVE/');
      yield* _hive(base + 'pure_live/');
    }
  }

  static Iterable<String> _hive(String base) sync* {
    yield base + 'app_settings.hive';
    yield base + 'HIVE_DB/app_settings.hive';
  }

  static Future<LegacyDataFile?> _inspect(
    Directory root,
    String relative, {
    Set<Uri>? missing,
  }) async {
    var uri = root.uri;
    final segments = relative.split('/');
    for (final folder in segments.take(segments.length - 1)) {
      // A trailing separator can make lstat dereference a directory link.
      final component = uri.resolve(folder);
      if (missing?.contains(component) ?? false) return null;
      final path = Directory.fromUri(component).path;
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        missing?.add(component);
        return null;
      }
      uri = uri.resolve(folder + '/');
    }
    final candidate = File.fromUri(uri.resolve(segments.last));
    if (await FileSystemEntity.type(candidate.path, followLinks: false) !=
        FileSystemEntityType.file)
      return null;
    final stat = await candidate.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    (int, DateTime, DateTime)? wal;
    if (!relative.endsWith('.hive')) {
      final path = candidate.path + '-wal';
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        if (type != FileSystemEntityType.file) return null;
        final log = await FileStat.stat(path);
        if (log.type != FileSystemEntityType.file) return null;
        wal = (log.size, log.modified, log.changed);
      }
    }
    return LegacyDataFile._(root, relative, (
      bytes: stat.size,
      modified: stat.modified,
      changed: stat.changed,
    ), wal);
  }

  static Future<List<LegacyDataFile>> find(Directory root) async {
    final found = <LegacyDataFile>[];
    if (!root.isAbsolute ||
        await FileSystemEntity.type(root.path, followLinks: false) !=
            FileSystemEntityType.directory)
      return found;
    // Avoid probing absent parents repeatedly on a slow or removable disk.
    // Never cache a successful check or reuse this set at preview time.
    final missing = <Uri>{};
    for (final path in _paths) {
      try {
        final entry = await _inspect(root, path, missing: missing);
        if (entry == null) continue;
        var duplicate = false;
        for (final other in found) {
          if (await FileSystemEntity.identical(
            other.file.path,
            entry.file.path,
          )) {
            duplicate = true;
            break;
          }
        }
        if (!duplicate) found.add(entry);
      } on FileSystemException {
        // One unavailable subfolder must not hide other usable sources.
      }
    }
    return found;
  }

  // Guard the read on both sides. After that the preview and the import
  // share a detached plan and never reopen the original files.
  Future<bool> unchanged() async {
    try {
      if (await FileSystemEntity.type(root.path, followLinks: false) !=
          FileSystemEntityType.directory) return false;
      final now = await _inspect(root, relative);
      if (now == null || now.stamp != stamp || now._wal != _wal) return false;
      if (!settings) {
        for (final suffix in const ['-journal', '-shm']) {
          final sidecar = File(file.path + suffix);
          final type = await FileSystemEntity.type(
            sidecar.path,
            followLinks: false,
          );
          if (type == FileSystemEntityType.notFound) continue;
          if (type != FileSystemEntityType.file) return false;
          if (suffix != '-shm' && await sidecar.length() > 0) return false;
        }
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }
}
