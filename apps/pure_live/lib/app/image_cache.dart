import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pure_live/app/image_downloads.dart';

/// The platform name image requests are routed under
/// ([ProxyPolicy.routeFor]); the app proxy does not tell platforms apart.
const String imageProxySite = 'image';

/// The disk cache of covers, avatars and emoticons (3.x
/// `CustomImageCacheManager.key`, `pureLiveImagesV2`): its database name and
/// its folder under the temporary directory. Not flutter_cache_manager's
/// default (`libCachedImageData`), whose client ignores the app proxy.
const String appImageCacheKey = 'pureLiveImages';

/// The folder of [appImageCacheKey] under [temporary] (flutter_cache_manager's
/// `IOFileSystem` layout).
Directory appImageCacheFolder(Directory temporary) => Directory(p.join(temporary.path, appImageCacheKey));

/// flutter_cache_manager's download service (3.x
/// `CustomImageCacheManager._createManager`): on an isolate of its own
/// (R01.3), through the app proxy of [proxy], read for each image so a
/// changed setting applies to the next one; idle connections close after
/// 30 s. The directive is [ProxyRoute.directive] as is: Android resolves
/// anything else in it as a host name.
FileService imageFileService(ProxyPolicy proxy) =>
    IsolateImageFileService(directiveFor: (url) => proxy.routeFor(imageProxySite, url).directive);

/// The image cache's rules (3.x): 30 minutes before a file is asked for
/// again, at most 320 files, downloads through [proxy]. [repo] and
/// [fileSystem] replace the on-disk ones in tests.
Config appImageCacheConfig(ProxyPolicy proxy, {CacheInfoRepository? repo, FileSystem? fileSystem}) {
  const stalePeriod = Duration(minutes: 30);
  const maxNrOfCacheObjects = 320;
  final fileService = imageFileService(proxy);
  if (repo == null || fileSystem == null) {
    return Config(
      appImageCacheKey,
      stalePeriod: stalePeriod,
      maxNrOfCacheObjects: maxNrOfCacheObjects,
      fileService: fileService,
    );
  }
  return Config(
    appImageCacheKey,
    stalePeriod: stalePeriod,
    maxNrOfCacheObjects: maxNrOfCacheObjects,
    repo: repo,
    fileSystem: fileSystem,
    fileService: fileService,
  );
}

/// The app's image cache manager (Q02.1): live_ui's covers and avatars
/// (`LiveUiConfig.imageCacheManager`), the flying danmaku's emoticons and
/// the data page's clearing all use it.
abstract final class AppImageCache {
  /// The manager; null until [install] (tests and widgets outside the app
  /// fall back to their defaults).
  static BaseCacheManager? manager;

  /// The meta key set once flutter_cache_manager's default cache, which
  /// earlier versions filled, was emptied.
  static const String legacyClearedKey = 'images.legacyCacheCleared';

  /// The manager, created from [config] the first time.
  static BaseCacheManager install(Config Function() config) => manager ??= _create(config());

  static BaseCacheManager _create(Config config) {
    final service = config.fileService;
    return service is IsolateImageFileService ? _OwnedImageCacheManager(config, service) : CacheManager(config);
  }

  /// The optional UI ownership bridge belongs to the currently installed
  /// manager, so tests or a replaced manager cannot retain a stale downloader.
  static LiveImageRequestFactory? get imageRequestFactory {
    final current = manager;
    return current is _OwnedImageCacheManager ? current.acquireImage : null;
  }

  /// Empties the old default cache with [clearLegacy] unless [meta] says it
  /// was done; a failure is tried again at the next start.
  static Future<void> clearLegacyOnce(MetaStore meta, Future<void> Function() clearLegacy) async {
    if (await meta.get(legacyClearedKey) != null) return;
    try {
      await clearLegacy();
      await meta.set(legacyClearedKey, '1');
    } on Object {
      // Left for the next start.
    }
  }
}

/// Managed widgets have their own Flutter memory key, while every disk/cache
/// operation still uses the established canonical key. An unmanaged consumer
/// explicitly pins that same key until its stream or download finishes, so
/// leaving a page cannot pause an independently visible shared image.
final class _OwnedImageCacheManager extends CacheManager {
  new(super.config, this._downloads);

  final IsolateImageFileService _downloads;

  String _canonical(String url, String? key) => IsolateImageFileService.canonicalManagedKey(key) ?? key ?? url;

  LiveImageRequestHandle acquireImage({required String url, required String cacheKey}) =>
      _ImageRequestHandle(_downloads.acquire(url: url, key: cacheKey));

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final canonical = _canonical(url, key);
    final managed = IsolateImageFileService.isManagedKey(key);
    final pin = managed ? null : _downloads.acquire(url: url, key: canonical);
    try {
      yield* super.getFileStream(
        url,
        key: canonical,
        headers: pin == null ? headers : {...?headers, ...pin.headers},
        withProgress: withProgress,
      );
    } finally {
      pin?.dispose();
    }
  }

  @override
  Future<FileInfo> downloadFile(String url, {String? key, Map<String, String>? authHeaders, bool force = false}) async {
    final canonical = _canonical(url, key);
    final pin = _downloads.acquire(url: url, key: canonical);
    try {
      return await super.downloadFile(
        url,
        key: canonical,
        authHeaders: {...?authHeaders, ...pin.headers},
        force: force,
      );
    } finally {
      pin.dispose();
    }
  }

  @override
  Future<FileInfo?> getFileFromCache(String key, {bool ignoreMemCache = false}) =>
      super.getFileFromCache(_canonical(key, key), ignoreMemCache: ignoreMemCache);

  @override
  Future<FileInfo?> getFileFromMemory(String key) => super.getFileFromMemory(_canonical(key, key));

  @override
  Future<void> removeFile(String key) => super.removeFile(_canonical(key, key));

  @override
  Future<void> dispose() async {
    await _downloads.dispose();
    await super.dispose();
  }
}

final class _ImageRequestHandle implements LiveImageRequestHandle {
  new(this._lease);

  final ImageDownloadLease _lease;

  @override
  String get cacheKey => _lease.cacheKey;

  @override
  Map<String, String> get headers => _lease.headers;

  @override
  bool canRetry(Object error) => _lease.canRetry(error);

  @override
  void dispose() => _lease.dispose();
}
