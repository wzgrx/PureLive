import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/platform/public_guest.dart';
import 'package:pure_live/platform/xiaohongshu_guest.dart';
import 'package:pure_live/shared/rooms/archive/huya_archive_controller.dart';

/// Anonymous ordinary-video adapters, independent of account-only TV lists.
final Provider<Map<String, VideoCatalogSource>> videoCatalogSourcesProvider = Provider((ref) {
  final http = ref.watch(appServicesProvider).http;
  return {
    'bilibili': BilibiliVideoCatalog(http),
    'huya': HuyaVideoCatalog(http),
    'douyu': DouyuVideoCatalog(http),
    'youtube': YouTubeVideoCatalog(http),
    if (ref.watch(publicGuestOperationProvider) case final guest?)
      'tiktok': TikTokVideoCatalog(http: http, guest: guest),
    'kuaishou': KuaishouVideoCatalog(http, guest: ref.watch(publicGuestOperationProvider)),
    'kwai': KwaiVideoCatalog(http),
    if (ref.watch(publicGuestOperationProvider) case final guest?)
      'instagram': InstagramVideoCatalog(http: http, guest: guest),
    if (ref.watch(publicGuestOperationProvider) case final guest?)
      'douyin': DouyinVideoCatalog(guest: guest, http: http),
    if (ref.watch(publicGuestOperationProvider) case final guest?) 'xiaohongshu': XiaohongshuVideoCatalog(guest: guest),
  };
});

/// Uses only a supported platform browser; Linux keeps explicit HTTP capability.
final Provider<PublicGuestOperation?> publicGuestOperationProvider = Provider((ref) {
  if (!WebViewXiaohongshuGuest.isAvailable) return null;
  return PublicGuestBrowser(ref.watch(appServicesProvider).proxy).run;
});

/// Selected-video resolvers share their catalog's official contract.
final Provider<Map<String, PublicVideoSource>> publicVideoSourcesProvider = Provider(
  (ref) => {
    for (final entry in ref.watch(videoCatalogSourcesProvider).entries)
      if (entry.value is PublicVideoSource) entry.key: entry.value as PublicVideoSource,
  },
);

/// Per-platform opaque public identities, without page tokens or media sources.
final Provider<Map<String, HuyaArchiveProgress>> publicVideoProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return {
    for (final site in ref.watch(publicVideoSourcesProvider).keys)
      site: HuyaArchiveProgress(
        read: () => meta.get('public-video-progress-$site-v1'),
        write: (value) => meta.set('public-video-progress-$site-v1', value),
        idPattern: r'^[A-Za-z0-9_-]{1,128}:[1-9][0-9]{0,5}$',
      ),
  };
});
