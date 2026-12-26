import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/about/about_page.dart';
import 'package:pure_live/features/account/account_page.dart';
import 'package:pure_live/features/area_rooms/area_rooms_page.dart';
import 'package:pure_live/features/areas/areas_page.dart';
import 'package:pure_live/features/auth/auth_page.dart';
import 'package:pure_live/features/douyu_vod/vod_page.dart';
import 'package:pure_live/features/favorite/favorite_page.dart';
import 'package:pure_live/features/history/history_page.dart';
import 'package:pure_live/features/home/home_page.dart';
import 'package:pure_live/features/hot_areas/hot_areas_page.dart';
import 'package:pure_live/features/huya_replay/huya_archive_page.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/multiview/multiview_page.dart';
import 'package:pure_live/features/popular/popular_page.dart';
import 'package:pure_live/features/recorder/recorder_page.dart';
import 'package:pure_live/features/remote_receiver/remote_receiver_page.dart';
import 'package:pure_live/features/remote_receiver/screen_mirror_page.dart';
import 'package:pure_live/features/replay/replay_catalog_page.dart';
import 'package:pure_live/features/search/search_page.dart';
import 'package:pure_live/features/settings/danmaku_page.dart';
import 'package:pure_live/features/settings/settings_page.dart';
import 'package:pure_live/features/shield/shield_page.dart';
import 'package:pure_live/features/splash/splash_page.dart';
import 'package:pure_live/features/tags/tags_page.dart';
import 'package:pure_live/features/toolbox/toolbox_page.dart';
import 'package:pure_live/features/version/version_page.dart';
import 'package:pure_live/features/video_catalog/video_catalog_page.dart';
import 'package:pure_live/features/web_dav/web_dav_page.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/routes/settings_route_pages.dart';
import 'package:pure_live/shared/qr_scan.dart';
import 'package:pure_live/shared/rooms/archive/archive_player_page.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive_navigation.dart';
import 'package:pure_live/shared/rooms/follow_batch_page.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';

/// Typed arguments for [RoutePath.kWatchJournal].
@immutable
final class WatchJournalRouteArgs {
  /// Creates arguments for [WatchJournalPage].
  const new({this.store, this.room});

  /// Optional injected store.
  final LiveStore? store;

  /// Optional room filter.
  final LiveRoom? room;
}

/// Typed arguments for [RoutePath.kArchivePlayer].
@immutable
final class ArchivePlayerRouteArgs {
  /// Creates arguments for [ArchivePlayerPage].
  const new({
    required this.videoId,
    this.archiveVideo,
    this.recording,
    this.bilibiliVideo,
    this.recordings = const [],
    this.room,
    this.onProgress,
    this.onRetire,
  });

  /// Official recording id.
  final String videoId;

  /// Explicit selection for ordinary public-video types.
  final ArchiveRecording? recording;

  /// Huya metadata, when selected.
  final HuyaArchiveVideo? archiveVideo;

  /// Bilibili archive, when selected.
  final VodArchive? bilibiliVideo;

  /// Loaded creator recordings.
  final List<ArchiveRecording> recordings;

  /// Invoking live room, when verified.
  final LiveRoom? room;

  /// Known part position for the catalog.
  final void Function(String id, int? part, Duration position)? onProgress;

  /// Actual runtime resource retirement.
  final ValueChanged<Future<void>>? onRetire;
}

/// Typed arguments for [RoutePath.kQrScan].
@immutable
final class QrScanRouteArgs {
  /// Creates arguments for [QrScanPage].
  const new({required this.hint, required this.onCode, this.onManual, this.result, this.unavailableHint});

  /// Hint text shown below the viewfinder.
  final String hint;

  /// Called when a QR code is detected.
  final ValueChanged<String> onCode;

  /// Optional manual address fallback.
  final VoidCallback? onManual;

  /// Optional status overlay replacing the camera preview.
  final QrScanStatus? result;

  /// Optional hint shown when the camera cannot start.
  final String? unavailableHint;
}

/// Builds a page from how it was opened.
typedef PageBuilder = Widget Function(RouteArgs route);

/// 3.x's route table (`AppPages.routes`) besides home, in its order: every
/// path points at the page class of its folder under `lib/pages/` (M13
/// replaces the folders, never this table).
final Map<String, PageBuilder> pageRoutes = {
  RoutePath.kScreenMirror: (_) => const ScreenMirrorPage(),
  RoutePath.kSignIn: (route) => AuthPage(route: route),
  RoutePath.kMine: (route) => AuthPage(route: route),
  RoutePath.kUserManage: (route) => AuthPage(route: route),
  RoutePath.kFavorite: (route) => FavoritePage(route: route),
  RoutePath.kPopular: (route) => PopularPage(route: route),
  RoutePath.kAreas: (route) => AreasPage(route: route),
  RoutePath.kSettings: (route) => SettingsPage(route: route),
  RoutePath.kHistory: (route) => HistoryPage(route: route),
  RoutePath.kWatchJournal: (route) => switch (route.arguments) {
    final WatchJournalRouteArgs args => WatchJournalPage(store: args.store, room: args.room),
    final LiveRoom room => WatchJournalPage(room: room),
    _ => const WatchJournalPage(),
  },
  RoutePath.kFollowBatch: (_) => const FollowBatchPage(),
  RoutePath.kSearch: (route) => SearchPage(route: route),
  RoutePath.kBackup: (route) => buildSettingsRoutePage(route)!,
  RoutePath.kIptv: (route) => buildSettingsRoutePage(route)!,
  RoutePath.kAbout: (route) => AboutPage(route: route),
  RoutePath.kAreaRooms: (route) => AreaRoomsPage(route: route),
  RoutePath.kLivePlay: (route) => LivePlayPage(route: route),
  RoutePath.kMultiview: (route) => MultiviewPage(route: route),
  RoutePath.kSettingsAccount: (route) => AccountPage(route: route),
  RoutePath.kBiliBiliWebLogin: (route) => AccountPage(route: route),
  RoutePath.kBiliBiliQRLogin: (route) => AccountPage(route: route),
  RoutePath.kSettingsDanmuShield: (route) => ShieldPage(route: route),
  RoutePath.kDanmakuSettings: (route) => DanmakuSettingsPage(route: route),
  RoutePath.kSettingsHotAreas: (route) => HotAreasPage(route: route),
  RoutePath.kVersionHistory: (route) => AboutPage(route: route),
  RoutePath.kToolbox: (route) => ToolboxPage(route: route),
  RoutePath.kVideoCatalog: (_) => const PublicVideoCatalogPage(),
  RoutePath.kReplayArchives: (route) {
    final args = route.arguments;
    return args is HuyaArchiveArguments
        ? ReplayCatalogPage(
            room: args.room,
            beforePlay: args.beforePlay,
            onRetire: args.onRetire,
            pickOnly: args.pickOnly,
          )
        : const ReplayCatalogPage();
  },
  RoutePath.kArchivePlayer: (route) => switch (route.arguments) {
    final ArchivePlayerRouteArgs args => ArchivePlayerPage(
      videoId: args.videoId,
      archiveVideo: args.archiveVideo,
      recording: args.recording,
      bilibiliVideo: args.bilibiliVideo,
      recordings: args.recordings,
      room: args.room,
      onProgress: args.onProgress,
      onRetire: args.onRetire,
    ),
    final String videoId => ArchivePlayerPage(videoId: videoId),
    _ => const ArchivePlayerPage(videoId: ''),
  },
  RoutePath.kQrScan: (route) => switch (route.arguments) {
    final QrScanRouteArgs args => QrScanPage(
      hint: args.hint,
      onCode: args.onCode,
      onManual: args.onManual,
      result: args.result,
      unavailableHint: args.unavailableHint,
    ),
    _ => Builder(
      builder: (context) => QrScanPage(hint: i18n('qr_scan_hint'), onCode: (text) => Navigator.of(context).pop(text)),
    ),
  },
  RoutePath.kDouyuVod: (route) => DouyuVodCatalogPage(route: route),
  RoutePath.kHuyaArchives: (route) {
    final args = route.arguments;
    return args is HuyaArchiveArguments
        ? HuyaArchivePage(room: args.room, beforePlay: args.beforePlay, onRetire: args.onRetire)
        : const HuyaArchivePage();
  },
  RoutePath.kFavoriteAreas: (route) => AreasPage(route: route),
  RoutePath.kHuyaCookie: (route) => AccountPage(route: route),
  RoutePath.kDouyuAccountCookie: (route) => AccountPage(route: route),
  RoutePath.kDouyinCookie: (route) => AccountPage(route: route),
  RoutePath.kDouyuCookie: (route) => AccountPage(route: route),
  RoutePath.kTwitchCookie: (route) => AccountPage(route: route),
  RoutePath.kYyCookie: (route) => AccountPage(route: route),
  RoutePath.kSoop: (route) => AccountPage(route: route),
  RoutePath.kKuaishouCookie: (route) => AccountPage(route: route),
  RoutePath.kWebDavPage: (route) => WebDavPage(route: route),
  RoutePath.kSplash: (route) => SplashPage(route: route),
  RoutePath.kVersionPage: (route) => VersionPage(route: route),
  RoutePath.kRecordPage: (route) => RecorderPage(route: route),
  RoutePath.kRecorder: (route) => RecorderPage(route: route),
  RoutePath.kRecordSettings: (route) => buildSettingsRoutePage(route)!,
  RoutePath.kWebSearch: (route) => SearchPage(route: route),
  RoutePath.kSettingsTags: (route) => TagsPage(route: route),
  RoutePath.kRemoteSync: (route) => RemoteReceiverPage(route: route),
  RoutePath.kPlaybackRemote: (route) => buildSettingsRoutePage(route)!,
  RoutePath.kLocalInteraction: (route) => buildSettingsRoutePage(route)!,
  RoutePath.kLiveTranslation: (route) => buildSettingsRoutePage(route)!,
  RoutePath.kProxySubscriptions: (route) => buildSettingsRoutePage(route)!,
  RoutePath.kLogs: (route) => buildSettingsRoutePage(route)!,
};

/// Routes that own their own Escape handling (fullscreen, panels, splash).
const Set<String> _ownEscapeRoutes = {
  RoutePath.kLivePlay,
  RoutePath.kMultiview,
  RoutePath.kSplash,
  RoutePath.kScreenMirror,
  RoutePath.kArchivePlayer,
};

/// Router-level Escape back handling (DS-067): pops the current secondary
/// route only when it is topmost so open dialogs, popups and drawers consume
/// Escape first.
class _RouteEscapeScope extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () {
        final route = ModalRoute.of(context);
        if (route == null || !route.isCurrent) return;
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.maybePop();
      },
    },
    child: FocusScope(autofocus: true, child: child),
  );
}

/// The router of home and [pageRoutes], starting at [initialLocation] (the
/// app passes `splashInitialLocation`: the splash page when `showSplashPage`
/// is on, as 3.x).
GoRouter buildAppRouter({
  String initialLocation = RoutePath.kInitial,
  List<NavigatorObserver> observers = const [],
  GlobalKey<NavigatorState>? navigatorKey,
}) => GoRouter(
  navigatorKey: navigatorKey,
  initialLocation: initialLocation,
  observers: [liveRouteObserver, ...observers],
  routes: [
    GoRoute(
      path: RoutePath.kInitial,
      pageBuilder: (context, state) =>
          MaterialPage<Object?>(key: state.pageKey, name: RoutePath.kInitial, child: const HomePage()),
    ),
    for (final MapEntry(key: path, value: builder) in pageRoutes.entries)
      GoRoute(
        path: path,
        // The page name is the path, as with GetX's named routes, so route
        // observers keep matching on RoutePath values.
        pageBuilder: (context, state) {
          // 3.x wrapped every secondary page in its smooth-scroll scope.
          final page = PureLiveRouteScrollScope(child: builder(RouteArgs(path, arguments: state.extra)));
          final child = _ownEscapeRoutes.contains(path) ? page : _RouteEscapeScope(child: page);
          return path == RoutePath.kLivePlay
              // The page's settings carry the room itself (the window title
              // reads it), not the list it came with (U.2b2).
              ? liveRoomPage(
                  key: state.pageKey,
                  arguments: switch (state.extra) {
                    LiveRoomArgs(appointment: true) => state.extra,
                    _ => LiveRoomArgs.roomOf(state.extra) ?? state.extra,
                  },
                  child: child,
                )
              : MaterialPage<Object?>(
                  key: state.pageKey,
                  name: path,
                  arguments: state.extra,
                  fullscreenDialog: path == RoutePath.kQrScan,
                  child: child,
                );
        },
      ),
  ],
);

/// The live room's page: the app's spring slide for the room itself
/// (A03.5), while the page under it stays where it is (M13.16).
///
/// With a `MaterialPage` the page under the room slides in from a quarter
/// of the screen to the left when the room closes, so a tab tapped where it
/// rests right after leaving a room hit whatever was there instead (often
/// the tab already chosen: "the tap did nothing"). A page route that is not
/// a Material one is not followed by the page under it
/// (`MaterialRouteTransitionMixin.canTransitionTo`).
Page<Object?> liveRoomPage({required LocalKey key, required Widget child, Object? arguments}) =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? CupertinoPage<Object?>(key: key, name: RoutePath.kLivePlay, arguments: arguments, child: child)
    : CustomTransitionPage<Object?>(
        key: key,
        name: RoutePath.kLivePlay,
        arguments: arguments,
        transitionDuration: SpringPageTransitionsBuilder.duration,
        reverseTransitionDuration: SpringPageTransitionsBuilder.reverseDuration,
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            SpringPageTransition(animation: animation, secondaryAnimation: secondaryAnimation, child: child),
        child: child,
      );
