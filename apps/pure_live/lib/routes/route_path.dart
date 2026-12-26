/// Route paths, unchanged from 3.x (`lib/routes/route_path.dart`), so links
/// and the pages' calls keep working.
abstract final class RoutePath {
  /// Splash page.
  static const kSplash = '/splash';

  /// Home.
  static const kInitial = '/home';

  /// Follows.
  static const kFavorite = '/favorite';

  /// Followed areas.
  static const kFavoriteAreas = '/favoriteAreas';

  /// Popular.
  static const kPopular = '/popular';

  /// Areas.
  static const kAreas = '/areas';

  /// The rooms of an area (arguments: site, area).
  static const kAreaRooms = '/area_rooms';

  /// The live room (argument: the room).
  static const kLivePlay = '/live_play';

  /// Multi-view.
  static const kMultiview = '/multiview';

  /// Search.
  static const kSearch = '/search';

  /// Settings.
  static const kSettings = '/settings';

  /// Backup and restore.
  static const kBackup = '/backup';

  /// LAN sync.
  static const kRemoteSync = '/remote_sync';

  /// Paired LAN playback remote and live-room link pushes.
  static const kPlaybackRemote = '/playback_remote';

  /// A paired visual mirror; it retains the original route underneath.
  static const kScreenMirror = '/screen_mirror';

  /// About.
  static const kAbout = '/about';

  /// Version history.
  static const kVersionHistory = '/version_history';

  /// Watch history.
  static const kHistory = '/history';

  /// Local watch journal and session statistics.
  static const kWatchJournal = '/watch_journal';

  /// Bulk follow import and preview.
  static const kFollowBatch = '/follow_batch';

  /// Mine.
  static const kMine = '/mine';

  /// Sign in.
  static const kSignIn = '/sign_in';

  /// User management.
  static const kUserManage = '/user_manage';

  /// Danmaku block list.
  static const kSettingsDanmuShield = '/shield';

  /// 设置 → 弹幕: the live room's danmaku settings on a page of their own
  /// (new in v4, F02 c1; 3.x changed them only in a room).
  static const kDanmakuSettings = '/danmaku_settings';

  /// Platform list.
  static const kSettingsHotAreas = '/hot_areas';

  /// Accounts.
  static const kSettingsAccount = '/settings_account';

  /// Bilibili QR login.
  static const kBiliBiliQRLogin = '/bilibili_qr_login';

  /// Bilibili web login.
  static const kBiliBiliWebLogin = '/bilibili_web_login';

  /// Toolbox (open a link).
  static const kToolbox = '/tool_box';

  /// Anonymous ordinary-video discovery across supported platforms.
  static const kVideoCatalog = '/video_catalog';

  /// Official Douyu videos and replay sessions (compatibility alias).
  static const kDouyuVod = '/douyu_vod';

  /// Official Huya broadcast recordings (compatibility alias).
  static const kHuyaArchives = '/huya_archives';

  /// Unified official broadcast archives.
  static const kReplayArchives = '/replay_archives';

  /// Shared archive / replay playback page.
  static const kArchivePlayer = '/archive_player';

  /// Camera QR scanner page.
  static const kQrScan = '/qr_scan';

  /// Huya cookie.
  static const kHuyaCookie = '/huya_cookie';

  /// Douyu cookie.
  static const kDouyuAccountCookie = '/douyu_account_cookie';

  /// Douyin cookie.
  static const kDouyinCookie = '/douyin_cookie';

  /// Twitch cookie.
  static const kTwitchCookie = '/twitch_cookie';

  /// YY cookie.
  static const kYyCookie = '/yy_cookie';

  /// SOOP cookie.
  static const kSoop = '/soop';

  /// WebDAV.
  static const kWebDavPage = '/web_dav_page';

  /// Historical alias that opened the Douyin cookie page in older releases.
  static const kDouyuCookie = '/douyu_cookie';

  /// Kuaishou cookie.
  static const kKuaishouCookie = '/kuaishou_cookie';

  /// Version (update) page.
  static const kVersionPage = '/version_page';

  /// Recording centre (3.x spelling kept for compatibility).
  static const kRecordPage = '/record_mannager';

  /// Recording centre canonical path alias.
  static const kRecorder = '/recorder';

  /// Recording settings.
  static const kRecordSettings = '/record_settings';

  /// Web search.
  static const kWebSearch = '/web_search';

  /// IPTV.
  static const kIptv = '/iptv';

  /// Follow groups.
  static const kSettingsTags = '/settingTags';

  /// 设置 → 本地用户与互动 (U.2k; 3.x pushed the page without a route).
  static const kLocalInteraction = '/local_interaction';

  /// 设置 → 弹幕 → 实时字幕与翻译（二级设置页，保持一级 4 组 12 入口不变）。
  static const kLiveTranslation = '/live_translation';

  /// 设置 → 网络与代理 → 代理订阅与智能选优（二级设置页，保持一级 4 组 12 入口不变）。
  static const kProxySubscriptions = '/proxy_subscriptions';

  /// 设置 → 日志管理 (3.x's log group of the backup page, U.11a Q1; the page
  /// lives with the backup feature, the settings row opens it by path).
  static const kLogs = '/logs';
}
