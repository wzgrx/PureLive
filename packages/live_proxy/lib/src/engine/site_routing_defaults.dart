import 'package:live_core/live_core.dart';
import 'package:meta/meta.dart';

/// Logical routing bucket allowing concurrent multi-view streams to exit via
/// platform-appropriate regions simultaneously.
enum SiteRoutingBucket {
  /// Domestic Chinese live platforms and local IPTV sources (direct by default).
  domesticDirect,

  /// Global overseas platforms (Twitch, YouTube, Kick, TikTok, ...).
  overseasGlobal,

  /// Japan geo-affinity platforms (Niconico, TwitCasting, SHOWROOM, FC2).
  overseasJapan,

  /// Korea geo-affinity platforms (SOOP, CHZZK, PandaTV).
  overseasKorea,

  /// Taiwan / SEA affinity platforms (17LIVE).
  overseasTwSea,

  /// Live translation AI provider API (opt-in proxy).
  translationAi,
}

/// Default routing and probe configuration for one live platform.
@immutable
final class SiteRoutingProfile {
  /// Creates a routing profile.
  const new({
    required this.site,
    required this.bucket,
    required this.proxyByDefault,
    this.preferredRegions = const [],
    this.penalizedRegions = const [],
    this.probeUrl,
  });

  /// Platform id from [SiteIds].
  final String site;

  /// Concurrent loopback routing bucket.
  final SiteRoutingBucket bucket;

  /// Whether this platform automatically uses proxy nodes in smart mode.
  final bool proxyByDefault;

  /// Ordered ISO region preference (index 0 = primary affinity).
  final List<String> preferredRegions;

  /// Regions known to suffer frequent platform IP/geo restrictions.
  final List<String> penalizedRegions;

  /// Lightweight platform endpoint probed in Stage 2 to verify unlock + TTFB.
  final Uri? probeUrl;
}

/// Canonical 34-platform + IPTV + Live Translation split-routing defaults.
abstract final class SiteRoutingDefaults {
  /// Default generic connectivity check URL for Stage 1 parallel sweep.
  static final Uri defaultSweepProbeUrl = Uri.parse('https://www.gstatic.com/generate_204');

  /// Synthetic site id for optional Live Translation AI API proxying.
  static const String translationSiteId = 'live_translate';

  static final Map<String, SiteRoutingProfile> _profiles = {
    SiteIds.douyin: SiteRoutingProfile(
      site: SiteIds.douyin,
      bucket: SiteRoutingBucket.domesticDirect,
      proxyByDefault: false,
      probeUrl: Uri.parse('https://live.douyin.com/favicon.ico'),
    ),
    // Overseas Global (8)
    SiteIds.twitch: SiteRoutingProfile(
      site: SiteIds.twitch,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['SG', 'JP', 'TW', 'US'],
      penalizedRegions: const ['HK'],
      probeUrl: Uri.parse('https://static-cdn.jtvnw.net/emoticons/v2/25/default/dark/1.0'),
    ),
    SiteIds.youtube: SiteRoutingProfile(
      site: SiteIds.youtube,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['SG', 'JP', 'TW', 'US'],
      probeUrl: Uri.parse('https://www.youtube.com/generate_204'),
    ),
    SiteIds.kick: SiteRoutingProfile(
      site: SiteIds.kick,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['SG', 'JP', 'US', 'TW'],
      penalizedRegions: const ['HK'],
      probeUrl: Uri.parse('https://kick.com/'),
    ),
    SiteIds.tiktok: SiteRoutingProfile(
      site: SiteIds.tiktok,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['SG', 'JP', 'TW', 'US'],
      penalizedRegions: const ['HK'],
      probeUrl: Uri.parse('https://www.tiktok.com/'),
    ),
    SiteIds.picarto: SiteRoutingProfile(
      site: SiteIds.picarto,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['US', 'SG', 'JP', 'DE'],
      probeUrl: Uri.parse('https://api.picarto.tv/api/v1/online'),
    ),
    SiteIds.liveMe: SiteRoutingProfile(
      site: SiteIds.liveMe,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['US', 'SG', 'TW', 'JP'],
      probeUrl: Uri.parse('https://www.liveme.com/'),
    ),
    SiteIds.bigo: SiteRoutingProfile(
      site: SiteIds.bigo,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['SG', 'TW', 'JP', 'US'],
      probeUrl: Uri.parse('https://www.bigo.tv/'),
    ),
    SiteIds.steamBroadcast: SiteRoutingProfile(
      site: SiteIds.steamBroadcast,
      bucket: SiteRoutingBucket.overseasGlobal,
      proxyByDefault: true,
      preferredRegions: const ['SG', 'JP', 'HK', 'US'],
      probeUrl: Uri.parse('https://steamcommunity.com/'),
    ),

    // Overseas Japan-Affinity (4)
    SiteIds.niconico: SiteRoutingProfile(
      site: SiteIds.niconico,
      bucket: SiteRoutingBucket.overseasJapan,
      proxyByDefault: true,
      preferredRegions: const ['JP', 'SG', 'TW'],
      probeUrl: Uri.parse('https://live.nicovideo.jp/'),
    ),
    SiteIds.twitcasting: SiteRoutingProfile(
      site: SiteIds.twitcasting,
      bucket: SiteRoutingBucket.overseasJapan,
      proxyByDefault: true,
      preferredRegions: const ['JP', 'SG', 'TW'],
      probeUrl: Uri.parse('https://twitcasting.tv/'),
    ),
    SiteIds.showroom: SiteRoutingProfile(
      site: SiteIds.showroom,
      bucket: SiteRoutingBucket.overseasJapan,
      proxyByDefault: true,
      preferredRegions: const ['JP', 'SG', 'TW'],
      probeUrl: Uri.parse('https://www.showroom-live.com/'),
    ),
    SiteIds.fc2Live: SiteRoutingProfile(
      site: SiteIds.fc2Live,
      bucket: SiteRoutingBucket.overseasJapan,
      proxyByDefault: true,
      preferredRegions: const ['JP', 'US', 'SG'],
      probeUrl: Uri.parse('https://live.fc2.com/'),
    ),

    // Overseas Korea-Affinity (3)
    SiteIds.soop: SiteRoutingProfile(
      site: SiteIds.soop,
      bucket: SiteRoutingBucket.overseasKorea,
      proxyByDefault: true,
      preferredRegions: const ['KR', 'JP', 'SG'],
      probeUrl: Uri.parse('https://www.sooplive.co.kr/'),
    ),
    SiteIds.chzzk: SiteRoutingProfile(
      site: SiteIds.chzzk,
      bucket: SiteRoutingBucket.overseasKorea,
      proxyByDefault: true,
      preferredRegions: const ['KR', 'JP', 'SG'],
      probeUrl: Uri.parse('https://chzzk.naver.com/'),
    ),
    SiteIds.pandaLive: SiteRoutingProfile(
      site: SiteIds.pandaLive,
      bucket: SiteRoutingBucket.overseasKorea,
      proxyByDefault: true,
      preferredRegions: const ['KR', 'JP', 'SG'],
      probeUrl: Uri.parse('https://www.pandalive.co.kr/'),
    ),

    // Overseas Taiwan / SEA (1)
    SiteIds.seventeenLive: SiteRoutingProfile(
      site: SiteIds.seventeenLive,
      bucket: SiteRoutingBucket.overseasTwSea,
      proxyByDefault: true,
      preferredRegions: const ['TW', 'SG', 'JP'],
      probeUrl: Uri.parse('https://17.live/'),
    ),

    // Live Translation AI (opt-in proxy, direct by default)
    translationSiteId: SiteRoutingProfile(
      site: translationSiteId,
      bucket: SiteRoutingBucket.translationAi,
      proxyByDefault: false,
      preferredRegions: const ['SG', 'JP', 'US', 'TW'],
      probeUrl: defaultSweepProbeUrl,
    ),
  };

  /// Ordered list of the 16 overseas platforms requiring proxy by default.
  static final List<String> overseasSites = [
    for (final site in SiteIds.supported)
      if (_profiles[site]?.proxyByDefault ?? false) site,
  ];

  /// Ordered list of domestic platforms + IPTV that stay direct by default.
  static final List<String> domesticSites = [
    for (final site in SiteIds.supported)
      if (!(_profiles[site]?.proxyByDefault ?? false)) site,
  ];

  /// Returns the routing profile for [site] (defaults to domestic direct for unknown ids).
  static SiteRoutingProfile profileFor(String site) {
    final key = site.trim().toLowerCase();
    return _profiles[key] ??
        SiteRoutingProfile(site: key, bucket: SiteRoutingBucket.domesticDirect, proxyByDefault: false);
  }

  /// Whether [site] defaults to proxy routing in subscription / local-bridge mode.
  static bool requiresProxyByDefault(String site) => profileFor(site).proxyByDefault;
}
