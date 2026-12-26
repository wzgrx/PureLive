import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/commands.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/desktop/mac_menu_bar.dart';
import 'package:pure_live/app/desktop/mouse_back.dart';
import 'package:pure_live/app/desktop/title_bar.dart';
import 'package:pure_live/app/fonts.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/page_toasts.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/startup.dart';
import 'package:pure_live/app/system_bars.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/favorite_refresh_schedule_manager.dart';
import 'package:pure_live/features/live_play/mini/floating_window.dart';
import 'package:pure_live/features/live_play/switch_room/room_switch_panel.dart';
import 'package:pure_live/features/remote_receiver/screen_mirror_page.dart';
import 'package:pure_live/features/splash/splash_page.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/platform_services.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/app_router.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/routes/tv_router.dart';
import 'package:pure_live/shared/background/custom_background.dart';
import 'package:pure_live/shared/images.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/rooms/foreground_live_open.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';
import 'package:pure_live/shared/rooms/foreground_room_scheduler.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/rooms/room_navigation.dart';
import 'package:pure_live/tv/tv_app.dart';

/// The app (3.x `MyApp`): theme, language, text size and the shared
/// widgets' configuration from the settings, the route table (from the
/// splash page when it is on), Android's adaptive refresh rate, the
/// start-up work after the first frame ([AppStartup]), the links between
/// features that may not import each other (the room switcher's refresh of
/// the follows, F.1c) and the images given up when the system runs short of
/// memory ([releaseImageMemory], F.1d).
///
/// The interface follows `uiMode` (M14.1): on a television (or when chosen)
/// the TV routes and frame ([buildTvRouter], [TvAppFrame]), else the phone
/// and desktop ones. A change of the setting rebuilds the routes at once.
class PureLiveApp extends ConsumerStatefulWidget {
  /// Creates the app with the words loaded before the first frame.
  const new({required this.strings, this.router, this.bundle, super.key});

  /// The words of the starting language.
  final AppStrings strings;

  /// The router; null builds [buildAppRouter] (or [buildTvRouter] for the
  /// TV interface) from [splashInitialLocation].
  final GoRouter? router;

  /// Where translations load from (tests); null is the root bundle.
  final AssetBundle? bundle;

  @override
  ConsumerState<PureLiveApp> createState() => _PureLiveAppState();
}

class _PureLiveAppState extends ConsumerState<PureLiveApp> with WidgetsBindingObserver {
  late bool _tv = showsTvInterface(
    ref.read(appServicesProvider).store.settings,
    television: ref.read(televisionDeviceProvider),
  );
  late GoRouter _router = widget.router ?? _buildRouter(tv: _tv);
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _refreshRate = AdaptiveRefreshRateController(applyHighRefreshRate);
  late AppStrings _strings = widget.strings;
  // The one toast (docs/A-界面设计/A02-组件/A02.2-弹窗组件 c11–c13): the same words are not
  // repeated while they show (3.x `ToastUtil`; pure_live_TV the same).
  late final AppToaster _toaster = AppToaster(() => _messenger.currentState);
  // A02.4 c3: an undo toast closes with its page.
  VoidCallback? _stopPageToasts;
  late final FontLibrary _fonts;
  VoidCallback? _stopHomeWatch;
  ForegroundRoomScheduler? _roomScheduler;
  FavoriteRefreshScheduleManager? _followRefreshSchedules;
  ForegroundRoomOpener? _roomOpener;
  Future<void> Function(LiveRoom)? _roomOpenPort;
  ForegroundLiveOpen? _liveOpen;
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  void _roomConditionsChanged() {
    _roomOpener?.conditionsChanged();
    _liveOpen?.conditionsChanged();
  }

  bool _mayOpenRoom() {
    if (!mounted || liveRouteObserver.openPopups.value != 0) return false;
    return const {
      RoutePath.kInitial,
      RoutePath.kLivePlay,
      RoutePath.kMultiview,
      RoutePath.kFavorite,
      RoutePath.kFavoriteAreas,
      RoutePath.kPopular,
      RoutePath.kAreas,
      RoutePath.kAreaRooms,
      RoutePath.kSearch,
      RoutePath.kHistory,
      RoutePath.kToolbox,
    }.contains(_router.routeInformationProvider.value.uri.path);
  }

  final Completer<void> _startupCancelled = Completer();

  @override
  void initState() {
    super.initState();
    LiveFrameTelemetry.ensureAttached();
    currentStrings = _strings;
    AppNavigator.router = _router;
    _stopPageToasts = closeToastsOnNewPage(_router, () => _messenger.currentState);
    AppNavigator.toast = (message) => _toaster.show(AppToast(message));
    AppNavigator.showToast = _toaster.show;
    imageCacheEpoch.addListener(_imagesCleared);
    _fonts = ref.read(fontLibraryProvider)..addListener(_imagesCleared);
    WidgetsBinding.instance.addObserver(this);
    liveRouteObserver.topPage.addListener(_roomConditionsChanged);
    liveRouteObserver.openPopups.addListener(_roomConditionsChanged);
    // F.1c: the room switcher's refresh is the follows' silent full refresh
    // (3.x `refresh_favorite_rooms`).
    // B05: its last refresh time and failures show on the button.
    // O01.1: the user pressed it and sees the result, so "开播提醒" only
    // records what is live (V01.1 L10).
    RoomSwitchPanel.follows = FollowsRefresher(
      refresh: () async {
        final follows = ref.read(favoriteControllerProvider);
        await follows.refreshAll(visible: false, alert: false);
        return follows.lastFailed;
      },
      lastRefreshedAt: () => ref.read(favoriteControllerProvider).lastFullRefreshAt,
      changes: ref.read(favoriteControllerProvider),
    );
    // 3.x started the follow check, the login check and the exit timer with
    // its services; here once the first frame is up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(appStartupProvider).start();
      _startRoomSchedules();
      _startFollowRefreshSchedules();
      unawaited(TvDevice.detect());
    });
    _stopHomeWatch = _watchHome(_router);
  }

  /// R04.1: marks home's first frame and, when its first tab's page does not
  /// report its own first content (every tab but popular, and the TV
  /// interface), reports it ([StartupTiming] has the rule). Returns the
  /// function that stops waiting for home; null without a timing.
  VoidCallback? _watchHome(GoRouter router) {
    final timing = StartupTiming.current;
    if (timing == null || timing.reported) return null;
    final delegate = router.routerDelegate;
    var done = false;
    void changed({bool drawn = false}) {
      if (done || delegate.currentConfiguration.uri.path != RoutePath.kInitial) return;
      done = true;
      delegate.removeListener(changed);
      unawaited(_homeShown(timing, drawn: drawn));
    }

    delegate.addListener(changed);
    // Without the splash page home is the first route, drawn by now.
    WidgetsBinding.instance.addPostFrameCallback((_) => changed(drawn: true));
    return () {
      done = true;
      delegate.removeListener(changed);
    };
  }

  Future<void> _homeShown(StartupTiming timing, {required bool drawn}) async {
    if (!mounted) return;
    final first = _tv
        ? null
        : visibleHomeMenus(ref.read(appServicesProvider).store.settings.get(Settings.savedMenuIds)).first;
    bool active() => mounted && _router.routerDelegate.currentConfiguration.uri.path == RoutePath.kInitial;
    if (first == HomeMenu.favorites) {
      if (drawn) timing.mark('home');
      await followsFirstContent(
        ref.read(favoriteControllerProvider),
        timing,
        waitForFrame: !drawn,
        cancelled: _startupCancelled.future,
        isActive: active,
        onDrawn: () => timing.mark('home'),
      );
      return;
    }
    if (first == HomeMenu.popular) {
      // The feed announces data readiness without waiting for this frame.
      if (!drawn) {
        await Future.any([WidgetsBinding.instance.endOfFrame, _startupCancelled.future]);
      }
      if (active()) timing.mark('home');
      return;
    }
    await timing.contentAvailable();
    if (!drawn && !await timing.contentFrame(cancelled: _startupCancelled.future)) return;
    if (!active()) return;
    timing.mark('home');
    await timing.firstContent(tab: first?.id ?? 'tv', content: 'home');
  }

  void _startFollowRefreshSchedules() {
    _followRefreshSchedules?.dispose();
    _followRefreshSchedules =
        FavoriteRefreshScheduleManager(
            store: ref.read(storeProvider),
            refresh: (rooms, {cancelled, whenCancelled, admit, canStart}) => ref
                .read(favoriteControllerProvider)
                .refreshExact(
                  rooms,
                  bypassCooldown: false,
                  cancelled: cancelled,
                  whenCancelled: whenCancelled,
                  admit: admit,
                  canStart: canStart,
                ),
          )
          ..start()
          ..setLifecycleState(WidgetsBinding.instance.lifecycleState);
  }

  void _startRoomSchedules() {
    unawaited(_liveOpen?.dispose());
    _roomScheduler?.dispose();
    unawaited(_roomOpener?.dispose());
    final store = ref.read(storeProvider).roomSchedules;
    final opener = _roomOpener = ForegroundRoomOpener(
      registry: PlaybackInterruptionRegistry.instance,
      currentPage: () => liveRouteObserver.topPageRoute,
      foreground: () => mounted && _foreground,
      canOpen: _mayOpenRoom,
      navigate: (room, {required replace, required appointment}) {
        if (!mounted || ref.read(sitesProvider).maybeOf(room.platform) == null) {
          throw StateError('Scheduled destination unavailable');
        }
        return navigateRoomWithRetirement(room, replace: replace, appointment: appointment);
      },
    );
    AppNavigator.foregroundRoomOpen = _roomOpenPort = (room) => opener.open(room, appointment: false);
    _roomScheduler =
        ForegroundRoomScheduler(
            schedules: store.watch(),
            claim: store.claimDue,
            releaseClaim: store.releaseClaim,
            failClaim: store.failClaim,
            completeClaim: store.completeClaim,
            canOpen: _mayOpenRoom,
            openRoom: opener.open,
            openClaimed: (task, at) =>
                opener.open(task.room, stillExpected: () => store.isCurrentClaim(task, at, DateTime.now())),
          )
          ..setForeground(value: _foreground)
          ..start();
    _liveOpen = ForegroundLiveOpen(
      store: ref.read(storeProvider),
      foreground: () => mounted && _foreground,
      canOpen: _mayOpenRoom,
      openRoom: (room, stillExpected) => opener.open(room, stillExpected: stillExpected),
    )..start();
  }

  @override
  void dispose() {
    _startupCancelled.complete();
    if (identical(AppNavigator.foregroundRoomOpen, _roomOpenPort)) AppNavigator.foregroundRoomOpen = null;
    unawaited(_liveOpen?.dispose());
    _roomScheduler?.dispose();
    _followRefreshSchedules?.dispose();
    unawaited(_roomOpener?.dispose());
    liveRouteObserver.topPage.removeListener(_roomConditionsChanged);
    liveRouteObserver.openPopups.removeListener(_roomConditionsChanged);
    WidgetsBinding.instance.removeObserver(this);
    _stopPageToasts?.call();
    _stopHomeWatch?.call();
    RoomSwitchPanel.follows = null;
    imageCacheEpoch.removeListener(_imagesCleared);
    _fonts.removeListener(_imagesCleared);
    AppNavigator.router = null;
    super.dispose();
  }

  void _imagesCleared() {
    if (mounted) setState(() {});
  }

  @override
  void didHaveMemoryPressure() => releaseImageMemory();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _followRefreshSchedules?.setLifecycleState(state);
    _roomScheduler?.setForeground(value: state == AppLifecycleState.resumed);
    _roomConditionsChanged();
    if (state == AppLifecycleState.resumed) unawaited(TvDevice.detect());
  }

  GoRouter _buildRouter({required bool tv}) {
    final location = splashInitialLocation(ref.read(appServicesProvider).store.settings);
    return tv ? buildTvRouter(initialLocation: location) : buildAppRouter(initialLocation: location);
  }

  /// Switches the interface (the `uiMode` setting changed): new routes from
  /// home, the old router released once the new one is in.
  void _switchInterface({required bool tv}) {
    _tv = tv;
    if (widget.router != null) return;
    final old = _router;
    _stopPageToasts?.call();
    _stopHomeWatch?.call();
    _stopHomeWatch = null;
    _router = tv ? buildTvRouter() : buildAppRouter();
    AppNavigator.router = _router;
    _stopPageToasts = closeToastsOnNewPage(_router, () => _messenger.currentState);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      old.dispose();
      if (mounted) _startRoomSchedules();
    });
  }

  /// Loads the words when the language changes (3.x `context.setLocale`).
  Future<void> _follow(AppLanguage language) async {
    if (language == _strings.language) return;
    final strings = await AppStrings.load(language, widget.bundle ?? rootBundle);
    if (!mounted) return;
    setState(() => _strings = currentStrings = strings);
    DesktopShell.current?.relabel();
    // i18n() reads a global, not an inherited widget: pages that keep their
    // state (the home under the settings page) would show the old words
    // until something else rebuilt them, so every element builds once more.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void rebuild(Element element) {
        element
          ..markNeedsBuild()
          ..visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.read(appServicesProvider).store.settings;
    final stored = watchSetting(ref, Settings.language);
    final language = AppLanguage.resolve(
      stored: settings.isSet(Settings.language) ? stored : null,
      preferred: PlatformDispatcher.instance.locales,
    );
    if (language != _strings.language) unawaited(_follow(language));

    final themeMode = switch (watchSetting(ref, Settings.themeMode)) {
      'Dark' => ThemeMode.dark,
      'Light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
    final dynamicTheme = watchSetting(ref, Settings.enableDynamicTheme);
    final seed = parseThemeColor(watchSetting(ref, Settings.themeColorSwitch));
    final pureBlack = watchSetting(ref, Settings.pureBlackTheme);
    final sizes = LiveFontSizes(
      bodySmall: watchSetting(ref, Settings.fontSizeBodySmall),
      bodyMedium: watchSetting(ref, Settings.fontSizeBodyMedium),
      bodyLarge: watchSetting(ref, Settings.fontSizeBodyLarge),
      titleMedium: watchSetting(ref, Settings.fontSizeTitleMedium),
      titleLarge: watchSetting(ref, Settings.fontSizeTitleLarge),
    );
    final fontFamily = resolveAppFontFamily(
      selectedName: watchSetting(ref, Settings.fontFamilyName),
      // Fonts downloaded on the font page and registered with Flutter.
      customFonts: _fonts.registered,
      isWindows: Platform.isWindows,
    );
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode))
        .showsTv(television: ref.watch(televisionDeviceProvider));
    if (tv != _tv) _switchInterface(tv: tv);
    final textScale = watchSetting(ref, Settings.textScaleFactor);
    final refreshMode = RefreshRateMode.values.asNameMap()[watchSetting(ref, Settings.refreshRateMode)];
    final uiConfig = LiveUiConfig(
      strings: _strings.ui,
      loadingStyle: watchSetting(ref, Settings.loadingStyle),
      loadingColor: parseThemeColorOrNull(watchSetting(ref, Settings.loadingStyleColorSwitch)),
      imageCacheManager: AppImageCache.manager,
      imageRequestFactory: AppImageCache.imageRequestFactory,
      imageHeaders: networkImageHeaders,
      imageCacheEpoch: imageCacheEpoch.value,
    );

    return LiveDynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final useDynamic = dynamicTheme && lightDynamic != null && darkDynamic != null;
        // The chosen colour stays the primary colour (fidelity, U.6b C-3;
        // 3.x's tonal spot turned its blue into a grey blue).
        final light = useDynamic
            ? LiveTheme(colorScheme: lightDynamic, fontSizes: sizes, fontFamily: fontFamily)
            : LiveTheme(
                primaryColor: seed,
                schemeVariant: DynamicSchemeVariant.fidelity,
                fontSizes: sizes,
                fontFamily: fontFamily,
              );
        final dark = useDynamic
            ? LiveTheme(colorScheme: darkDynamic, fontSizes: sizes, fontFamily: fontFamily, pureBlack: pureBlack)
            : LiveTheme(
                primaryColor: seed,
                schemeVariant: DynamicSchemeVariant.fidelity,
                fontSizes: sizes,
                fontFamily: fontFamily,
                pureBlack: pureBlack,
              );
        return MaterialApp.router(
          title: 'PureLive',
          onGenerateTitle: (_) => i18n('app_name'),
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: _messenger,
          routerConfig: _router,
          scrollBehavior: const AppScrollBehavior(),
          theme: light.light,
          darkTheme: dark.dark,
          // The TV is dark only (docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件 A2, U.6b → U.15i).
          themeMode: tv ? ThemeMode.dark : themeMode,
          locale: language.locale,
          supportedLocales: [for (final value in AppLanguage.values) value.locale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) {
            // The room's in-app floating window over every page (U.2j); not
            // on the television, whose room is always full screen. The pages
            // read their size classes from the area they get (A04.1), not
            // from the whole screen.
            Widget result = MaterialUiThemeBridge(
              child: LivePillarConfig(
                child: LiveIslandHost(
                  child: WindowClassScope(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        child ?? const SizedBox.shrink(),
                        if (!tv) const Positioned.fill(child: FloatingRoomLayer()),
                        const Positioned.fill(child: ScreenCaptureIndicator()),
                      ],
                    ),
                  ),
                ),
              ),
            );
            if (Platform.isAndroid && refreshMode != null) {
              result = AdaptiveRefreshRateScope(controller: _refreshRate, mode: refreshMode, child: result);
            }
            Widget framed = DesktopFrame(enabled: DesktopShell.current != null, child: result);
            // The Mac's menu bar with the ⌘ keys (A18.2 c4), the iPad's ⌘
            // keys (A18.1 c10).
            if (DesktopShell.current != null) framed = MacMenuBar(child: framed);
            framed = AppCommandShortcuts(child: framed);
            framed = DesktopMouseBack(
              enabled: const {
                TargetPlatform.windows,
                TargetPlatform.linux,
                TargetPlatform.macOS,
              }.contains(defaultTargetPlatform),
              onBack: AppNavigator.mouseBack,
              child: framed,
            );
            if (tv) {
              framed = TvAppFrame(child: framed);
            } else {
              framed = CustomBackgroundFrame(child: framed);
            }
            return LiveUiScope(
              config: uiConfig,
              child: MediaQuery(
                // On top of the system's text size (3.x replaced it, U.6b
                // C-5); both together at most 2× (A04.1, appTextScaleLimit).
                data: MediaQuery.of(context)
                    .copyWith(textScaler: AppTextScaler(MediaQuery.textScalerOf(context), textScale)),
                // See-through system bars, icons for the theme (A06.5).
                child: SystemBarsScope(child: framed),
              ),
            );
          },
        );
      },
    );
  }
}

/// The system runs short of memory (3.x `DesktopManager.didHaveMemoryPressure`,
/// F.1d): Flutter already empties [cache] (default: the app's); the record of
/// the images on screen goes too. Pictures on screen stay; they are decoded
/// again when shown anew.
void releaseImageMemory([ImageCache? cache]) {
  (cache ?? PaintingBinding.instance.imageCache)
    ..clear()
    ..clearLiveImages();
}

/// `AARRGGBB` or `#RRGGBB` as stored by the theme settings (3.x `HexColor`);
/// the brand blue when unreadable.
Color parseThemeColor(String hex) => parseThemeColorOrNull(hex) ?? LiveTheme.brandBlue;

/// [parseThemeColor], or null for an empty or unreadable value.
Color? parseThemeColorOrNull(String hex) {
  var digits = hex.trim().replaceFirst('#', '');
  if (digits.length == 6) digits = 'FF$digits';
  if (digits.length != 8) return null;
  final value = int.tryParse(digits, radix: 16);
  return value == null ? null : Color(value);
}

/// The scroll behaviour of 3.x (`MyCustomScrollBehavior`): Pure Live's
/// physics, the keyboard closes on drag, and the mouse does not drag lists
/// (it fights the bounce at the ends; the wheel still scrolls).
class AppScrollBehavior extends MaterialScrollBehavior {
  /// Creates the behaviour.
  const new();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const PureLiveScrollPhysics();

  // A03.5: the lists' rubber band is the edge; no stretch or glow on top.
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  ScrollViewKeyboardDismissBehavior getKeyboardDismissBehavior(BuildContext context) =>
      ScrollViewKeyboardDismissBehavior.onDrag;

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.unknown,
  };
}
