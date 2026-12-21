part of '../astra_contracts.dart';

/// The store can republish a patch with the same marketing version.
final class ReleaseNumber implements Comparable<ReleaseNumber> {
  const ReleaseNumber(this.major,this.minor,this.patch,this.build,{this.preview=false});
  final int major,minor,patch,build;
  final bool preview;
  String get version => '$major.$minor.$patch';
  String get label => displayLabel('开发版');
  String displayLabel(String previewLabel) =>
      version + (preview ? ' $previewLabel' : '') + (build == 0 ? '' : ' · $build');
  String get id => '$version+$build';

  static ReleaseNumber? read(String value,Object? number,{bool local=false}) {
    final m = RegExp(r'^[vV]?(\d{1,6})\.(\d{1,6})\.(\d{1,6})(-[a-zA-Z0-9.-]+)?(?:[+.](\d{1,10}))?$')
        .firstMatch(value.trim());
    if (m == null || (!local && m[4] != null)) return null;
    final embedded = m[5] == null ? null : int.tryParse(m[5]!);
    final text = number?.toString().trim() ?? '';
    if (text.isNotEmpty && !RegExp(r'^[0-9]{1,10}$').hasMatch(text)) return null;
    final build = int.tryParse(text) ?? embedded ?? 0;
    if (embedded != null && embedded != build) return null;
    if (build < 0 || build > 0x7fffffff) return null;
    return ReleaseNumber(int.parse(m[1]!),int.parse(m[2]!),int.parse(m[3]!),build,preview:m[4]!=null);
  }

  /// Earlier installations stored only the semantic version. A skip from
  /// a newer client applies to one specific rebuild of that version.
  bool skippedBy(Object? value) {
    if (value is! String || value.trim().isEmpty) return false;
    final skip = read(value,null);
    return skip != null && skip.version == version &&
        (skip.build == 0 && !value.contains('+') || skip.build == build);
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
  const ReleaseAsset(this.name,this.uri,this.bytes,this.digest,this.action,{this.historical=false});
  final bool historical;

  bool matches(ReleaseAsset other) => name == other.name && uri == other.uri &&
      digest == other.digest && bytes == other.bytes && action == other.action &&
      historical == other.historical;

  ReleaseAsset get fromHistory => ReleaseAsset(name,uri,bytes,digest,switch (action) {
    PackageAction.setup => PackageAction.reveal,
    PackageAction.android => PackageAction.export,
    _ => action,
  },historical:true);
  final String name,digest;
  final Uri uri;
  final int bytes;
  final PackageAction action;
  String get size => (bytes/1048576).toStringAsFixed(2) + ' MiB';
}

enum PackageAction { android, setup, reveal, export }

/// Older release pages can have files without an exact size and digest.
/// Those files are never passed to the in-app downloader or installer.
final class ReleaseResource {
  const ReleaseResource(this.name,this.uri,{this.verified});
  final String name;
  final Uri uri;
  final ReleaseAsset? verified;
}

final class PublishedRelease {
  const PublishedRelease(this.number,this.page,this.notes,{this.date='',this.assets=const [],this.resources=const []});
  final ReleaseNumber number;
  final Uri page;
  final String notes,date;
  final List<ReleaseAsset> assets;
  final List<ReleaseResource> resources;
}

final class ReleaseSnapshot {
  const ReleaseSnapshot(this.installed,this.remote,{this.listingUnavailable=false,this.lastKnown=false});
  final bool lastKnown;
  bool get canInstall => !lastKnown && newer && remote.number.build > installed.build;

  ReleaseSnapshot offline() => ReleaseSnapshot(installed,PublishedRelease(
      remote.number,remote.page,remote.notes,date:remote.date),lastKnown:true);
  final bool listingUnavailable;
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
  // Recheck the initiating view after asynchronous verification, immediately
  // before handing control to a picker, installer or file manager.
  Future<String?> saveCopy(ReleaseAsset asset,{required bool Function() stillRequested});
  Future<ReleaseNumber> installed();
  Future<ReleaseSnapshot> check();
  Future<List<PublishedRelease>> history({bool refresh=false});
  Future<void> download(ReleaseAsset asset,void Function(int bytes) progress);
  void cancel();
  Future<String?> open(ReleaseAsset asset,{required bool Function() stillRequested});
  Future<bool> browse(Uri page);
}
