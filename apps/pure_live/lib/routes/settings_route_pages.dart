import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/about/about_page.dart';
import 'package:pure_live/features/account/account_page.dart';
import 'package:pure_live/features/auth/auth_page.dart';
import 'package:pure_live/features/backup/backup_page.dart';
import 'package:pure_live/features/backup/log_page.dart';
import 'package:pure_live/features/hot_areas/hot_areas_page.dart';
import 'package:pure_live/features/iptv/iptv_page.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_settings_page.dart';
import 'package:pure_live/features/proxy/proxy_subscription_page.dart';
import 'package:pure_live/features/record_settings/record_settings_page.dart';
import 'package:pure_live/features/remote_receiver/playback_remote_page.dart';
import 'package:pure_live/features/remote_receiver/remote_receiver_page.dart';
import 'package:pure_live/features/shield/shield_page.dart';
import 'package:pure_live/features/tags/tags_page.dart';
import 'package:pure_live/features/translate/translate_page.dart';
import 'package:pure_live/features/version/version_page.dart';
import 'package:pure_live/features/web_dav/web_dav_page.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';

/// The application composition factory for standalone and embedded settings
/// pages inside the two-pane `SettingsPane` right column (Wave 3 ST-011).
Widget? buildSettingsRoutePage(RouteArgs route, {VoidCallback? onBack}) => switch (route.path) {
  RoutePath.kSettingsAccount ||
  RoutePath.kBiliBiliQRLogin ||
  RoutePath.kBiliBiliWebLogin ||
  RoutePath.kHuyaCookie ||
  RoutePath.kDouyuAccountCookie ||
  RoutePath.kDouyinCookie ||
  RoutePath.kDouyuCookie ||
  RoutePath.kTwitchCookie ||
  RoutePath.kYyCookie ||
  RoutePath.kSoop ||
  RoutePath.kKuaishouCookie => AccountPage(route: route, onBack: onBack),
  RoutePath.kSettingsHotAreas => HotAreasPage(route: route),
  RoutePath.kSettingsTags => TagsPage(route: route),
  RoutePath.kSettingsDanmuShield => ShieldPage(route: route),
  RoutePath.kIptv => IptvPage(route: route, onBack: onBack),
  RoutePath.kRecordSettings => RecordSettingsPage(route: route, onBack: onBack),
  RoutePath.kLocalInteraction => LocalInteractionSettingsPage(route: route, onBack: onBack),
  RoutePath.kLiveTranslation => TranslationSettingsPage(route: route, onBack: onBack),
  RoutePath.kProxySubscriptions => ProxySubscriptionPage(route: route, onBack: onBack),
  RoutePath.kBackup => BackupPage(route: route, onBack: onBack),
  RoutePath.kLogs => LogPage(onBack: onBack),
  RoutePath.kMine || RoutePath.kSignIn || RoutePath.kUserManage => AuthPage(route: route, onBack: onBack),
  RoutePath.kWebDavPage => WebDavPage(route: route, onBack: onBack),
  RoutePath.kRemoteSync => RemoteReceiverPage(route: route, onBack: onBack),
  RoutePath.kPlaybackRemote => PlaybackRemotePage(route: route, onBack: onBack),
  RoutePath.kAbout => AboutPage(route: route, onBack: onBack),
  RoutePath.kVersionPage || RoutePath.kVersionHistory => VersionPage(route: route, onBack: onBack),
  _ => null,
};
