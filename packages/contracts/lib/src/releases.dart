part of '../astra_contracts.dart';

/// The store can republish a patch with the same marketing version.
final class ReleaseNumber implements Comparable<ReleaseNumber> {
  const ReleaseNumber(this.major,this.minor,this.patch,this.build,{this.preview=false});
  final int major,minor,patch,build;
  final bool preview;
  String get version => '$major.$minor.$patch';
  String get label => version + (preview ? ' 开发版' : '') + ' · $build';
  String get id => '$version+$build';

  static ReleaseNumber? read(String value,Object? number,{bool local=false}) {
    final m = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})(-[a-zA-Z0-9.-]+)?(?:[+.](\d{1,10}))?$')
        .firstMatch(value.trim());
    if (m == null || (!local && m[4] != null)) return null;
    final build = int.tryParse(number?.toString() ?? '') ?? int.tryParse(m[5] ?? '') ?? 0;
    if (build < 0 || build > 0x7fffffff) return null;
    return ReleaseNumber(int.parse(m[1]!),int.parse(m[2]!),int.parse(m[3]!),build,preview:m[4]!=null);
  }

  @override
  int compareTo(ReleaseNumber other) {
    for (final cmp in [major.compareTo(other.major),minor.compareTo(other.minor),
        patch.compareTo(other.patch),build.compareTo(other.build)]) {
      if (cmp != 0) return cmp;
    }
    return preview == other.preview ? 0 : preview ? -1 : 1;
  }
}

final class ReleaseAsset {
  const ReleaseAsset(this.name,this.uri,this.bytes,this.digest,this.action);
  final String name,digest;
  final Uri uri;
  final int bytes;
  final PackageAction action;
  String get size => (bytes/1048576).toStringAsFixed(2) + ' MiB';
}

enum PackageAction { android, setup, reveal, export }

final class PublishedRelease {
  const PublishedRelease(this.number,this.page,this.notes,{this.date='',this.assets=const []});
  final ReleaseNumber number;
  final Uri page;
  final String notes,date;
  final List<ReleaseAsset> assets;
}

final class ReleaseSnapshot {
  const ReleaseSnapshot(this.installed,this.remote);
  final ReleaseNumber installed;
  final PublishedRelease remote;
  bool get newer => remote.number.compareTo(installed)>0;
}

/// The destination for an optional copy. Partial downloads and the file
/// handed to the OS installer always stay inside the application's cache.
abstract interface class ReleaseStorage {
  String get label;
  bool get custom;
  bool get systemPicker;
  Future<bool> needsChoice();
  Future<bool> choose({required bool useDefault});
}

/// The host keeps downloaded files private until an explicit user action.
abstract interface class ReleaseChannel {
  ReleaseStorage get storage;
  Future<bool> externalDownload(ReleaseAsset asset);
  Future<String?> saveCopy(ReleaseAsset asset);
  Future<ReleaseNumber> installed();
  Future<ReleaseSnapshot> check();
  Future<List<PublishedRelease>> history({bool refresh=false});
  Future<void> download(ReleaseAsset asset,void Function(int bytes) progress);
  void cancel();
  Future<String?> open(ReleaseAsset asset);
  Future<bool> browse(Uri page);
}
