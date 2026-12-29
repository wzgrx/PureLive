import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/settings/appearance_pages.dart' show themeColorOf;
import 'package:pure_live/features/settings/font_manager_page.dart';
import 'package:pure_live/features/settings/playback_hud_page.dart';
import 'package:pure_live/features/settings/settings_catalog.dart' show resolutionKeys;
import 'package:pure_live/features/settings/settings_dialogs.dart' show colorHex;
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_section_view.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/video_fit.dart';
import 'package:pure_live/tv/room/tv_danmaku_drawer.dart';
import 'package:pure_live/tv/settings/tv_color_grid.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/wallpaper/tv_wallpaper_pages.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_page_header.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';

/// A page of the TV settings (`TV-087`): the title, then [child] inside the
/// true 5% overscan safe area (`px(48)` H / `px(28)` V on the 960 × 540
/// canvas); the first focusable of [child] takes focus when opened, and Back
/// returns to the caller.
class TvSettingsScaffold extends StatefulWidget {
  /// Creates the page.
  const new({required this.title, required this.child, this.pageKey, this.contentHasHeader = false, super.key});

  /// The title.
  final String title;

  /// The content.
  final Widget child;

  /// The scaffold's key (`tv-settings-page-<name>`).
  final Key? pageKey;

  /// The shared page supplies a header through [SettingsPageHeaderScope].
  final bool contentHasHeader;

  @override
  State<TvSettingsScaffold> createState() => _TvSettingsScaffoldState();
}

class _TvSettingsScaffoldState extends State<TvSettingsScaffold> {
  final FocusScopeNode _body = FocusScopeNode(debugLabel: 'tv settings page', skipTraversal: true);
  bool _focusedInitially = false;
  bool _focusPending = false;
  bool _currentRoute = true;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_followFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribe to route visibility, so loading under a dialog does not
    // permanently abandon initial focus when the dialog is dismissed.
    _currentRoute = ModalRoute.isCurrentOf(context) ?? true;
    _focusFirst();
  }

  void _focusFirst() {
    if (!mounted || _focusedInitially || _focusPending || !_currentRoute) return;
    _focusPending = true;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        _focusPending = false;
        if (!mounted || _focusedInitially || !_currentRoute) return;
        final primary = FocusManager.instance.primaryFocus;
        if (_body.hasFocus && primary is! FocusScopeNode) {
          _focusedInitially = true;
          return;
        }
        for (final node in _body.traversalDescendants) {
          if (node is! FocusScopeNode &&
              node.context != null &&
              node.context!.findAncestorWidgetOfExactType<TvPageHeader>() == null) {
            _focusedInitially = true;
            node.requestFocus();
            return;
          }
        }
        // A shared page may load for many frames before attaching targets.
        // Wait on its next actual frame; never request frames while idle.
        _focusFirst();
      }),
    );
  }

  void _followFocus() {
    final primary = FocusManager.instance.primaryFocus;
    if (_currentRoute &&
        _focusedInitially &&
        primary is FocusScopeNode &&
        (_body.hasFocus || _body.ancestors.contains(primary))) {
      // Loading can replace a previously focused row (IPTV inserts its
      // overview above the settings). A scope is not a usable target.
      // Recover only after that target disappeared, never from another
      // control, a header action, or a dialog covering this route.
      _focusedInitially = false;
      _focusFirst();
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    if (!_body.hasFocus) return;
    final focused = primary?.context;
    if (focused == null || Scrollable.maybeOf(focused) == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !focused.mounted || !_currentRoute || FocusManager.instance.primaryFocus != primary) return;
      final scrollable = Scrollable.maybeOf(focused);
      if (scrollable == null) return;
      var target = focused;
      focused.visitAncestorElements((element) {
        if (element.widget is! SettingsRow) return true;
        final box = element.findRenderObject();
        if (box is RenderBox && box.hasSize) {
          final extent = scrollable.position.axis == Axis.vertical ? box.size.height : box.size.width;
          // Reveal the row's label and full focus frame as well as the
          // slider/counter inside it. An oversized row keeps its focused part.
          if (extent <= scrollable.position.viewportDimension) target = element;
        }
        return false;
      });
      final object = target.findRenderObject();
      if (object == null || !object.attached) return;
      final viewport = RenderAbstractViewport.maybeOf(object);
      if (viewport == null) return;
      // A loading page can retain an offset below its new first row. The
      // end-only policy never scrolls back to a focused row above the clip.
      final start = viewport.getOffsetToReveal(object, 0, axis: scrollable.position.axis).offset;
      final policy = start < scrollable.position.pixels
          ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
          : ScrollPositionAlignmentPolicy.keepVisibleAtEnd;
      Scrollable.ensureVisible(target, alignmentPolicy: policy).ignore();
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_followFocus);
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    return Scaffold(
      key: widget.pageKey,
      backgroundColor: TvTheme.pageOf(context),
      body: Padding(
        padding: TvOverscan.padding(scale),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.contentHasHeader) ...[
              TvPageHeader(title: widget.title, subtitle: i18n('tv_menu_settings')),
              SizedBox(height: scale.px(14)),
            ],
            Expanded(
              child: FocusScope(
                node: _body,
                child: Theme(
                  data: Theme.of(context).copyWith(scaffoldBackgroundColor: OnVideoColors.clear),
                  child: TvSettingsStyle(
                    child: SettingsPageHeaderScope(builder: _header, child: widget.child),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _header(
    BuildContext context, {
    required String title,
    String? subtitle,
    List<Widget> actions = const [],
    PreferredSizeWidget? bottom,
  }) {
    final scale = TvScale.of(context);
    return PreferredSize(
      preferredSize: Size.fromHeight(scale.pxText(76) + (bottom?.preferredSize.height ?? 0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TvPageHeader(title: title, subtitle: subtitle ?? i18n('tv_menu_settings'), actions: actions),
          SizedBox(height: scale.px(14)),
          ?bottom,
        ],
      ),
    );
  }
}

/// One page of the TV settings (`TV-087`..`TV-090`).
///
/// Appearance and Video sections render curated TV-native groups free of
/// mobile-only rows (`主题模式`, `自定义背景`, `液体玻璃`, `手机竖屏…`, `手机端默认音量`).
class TvSettingsSectionPage extends StatelessWidget {
  /// Creates the page.
  const new({required this.section, super.key});

  /// The page shown.
  final SettingsSection section;

  @override
  Widget build(BuildContext context) {
    final body = switch (section) {
      SettingsSection.appearance => const TvSettingsColumn(children: [TvAppearanceSettingsBody()]),
      SettingsSection.video => const TvSettingsColumn(children: [TvPlaybackSettingsBody()]),
      SettingsSection.danmaku => const TvDanmakuSettingsBody(),
      _ => SettingsSectionView(section: section),
    };
    return TvSettingsScaffold(
      pageKey: ValueKey('tv-settings-page-${section.name}'),
      title: i18n(section.titleKey),
      child: body,
    );
  }
}

/// A TV settings column bounded to `scale.px(720)` and centered horizontally
/// inside the 5% overscan safe area (`TV-087`, `TV-088`, issue #362).
class TvSettingsColumn extends StatelessWidget {
  /// Creates the column.
  const new({required this.children, this.controller, super.key});

  /// The rows and groups.
  final List<Widget> children;

  /// Optional external scroll controller.
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: TvScale.of(context).px(720)),
      child: ListView(controller: controller, children: children),
    ),
  );
}

/// Native TV Appearance & Interface controls (`TV-088`, Sheet 12).
///
/// Strips mobile-only `主题模式`, `自定义背景`, `液体玻璃`, and `玻璃质感`.
class TvAppearanceSettingsBody extends ConsumerWidget {
  /// Creates the appearance groups.
  const new({this.firstRowFocus, super.key});

  /// Optional wrapper focus node on the first row (e.g., for header scroll-reveal).
  final FocusNode? firstRowFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(storeProvider).settings;
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final storedColor = watchSetting(ref, Settings.themeColorSwitch);
    final color = themeColorOf(storedColor);
    final storedLang = watchSetting(ref, Settings.language);
    final currentLang = settings.isSet(Settings.language) && AppLanguage.fromName(storedLang) != null
        ? AppLanguage.fromName(storedLang)!
        : (currentStrings?.language ?? AppLanguage.zh);
    final textScale = watchSetting(ref, Settings.textScaleFactor);
    final fontName = watchSetting(ref, Settings.fontFamilyName);

    Widget firstRow = TvChoiceRow<String>(
      id: 'ui_mode',
      icon: TvIcons.uiMode,
      title: i18n('ui_mode'),
      subtitle: i18n('tv_ui_mode_desc'),
      value: watchSetting(ref, Settings.uiMode),
      options: [
        TvChoice(value: 'auto', label: i18n('ui_mode_auto'), description: i18n('ui_mode_auto_desc')),
        TvChoice(value: 'phone', label: i18n('ui_mode_phone')),
        TvChoice(value: 'tv', label: i18n('ui_mode_tv')),
      ],
      onChanged: (value) => settings.set(Settings.uiMode, value),
    );
    if (firstRowFocus != null) {
      firstRow = Focus(focusNode: firstRowFocus, canRequestFocus: false, skipTraversal: true, child: firstRow);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TvSettingsGroup(
          title: i18n('tv_settings_group_tv'),
          children: [
            firstRow,
            TvSwitchRow(
              id: 'focus_zoom',
              icon: TvIcons.focusZoom,
              title: i18n('tv_focus_zoom'),
              subtitle: i18n('tv_focus_zoom_desc'),
              value: watchSetting(ref, Settings.tvFocusZoom),
              onChanged: (value) => unawaited(settings.set(Settings.tvFocusZoom, value)),
            ),
            TvSwitchRow(
              id: 'menu_expanded',
              icon: TvIcons.menuExpand,
              title: i18n('tv_menu_always_expanded'),
              subtitle: i18n('tv_menu_always_expanded_desc'),
              value: watchSetting(ref, Settings.tvMenuAlwaysExpanded),
              onChanged: (value) => unawaited(settings.set(Settings.tvMenuAlwaysExpanded, value)),
            ),
            TvLinkRow(
              id: 'wallpaper',
              icon: TvIcons.wallpaperSolid,
              title: i18n('tv_wallpaper'),
              subtitle: i18n('tv_wallpaper_desc'),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  settings: const RouteSettings(name: 'tv-settings-wallpaper'),
                  builder: (context) => const TvWallpaperSettingsPage(),
                ),
              ),
            ),
          ],
        ),
        TvSettingsGroup(
          title: i18n('settings_group_theme'),
          children: [
            TvSettingsRow(
              id: 'theme_color',
              icon: AppIcons.themeColor,
              title: i18n('change_theme_color'),
              subtitle: i18n('change_theme_color_subtitle'),
              trailing: (context, _) => Container(
                width: scale.px(24),
                height: scale.px(24),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(scale.px(TvRadius.pill)),
                  border: Border.all(color: palette.outline),
                ),
              ),
              onTap: () async {
                final picked = await showTvColorGrid(context, title: i18n('theme_color'), current: color);
                if (picked != null) {
                  await settings.set(Settings.themeColorSwitch, colorHex(picked));
                }
              },
            ),
            TvChoiceRow<String>(
              id: 'language',
              icon: AppIcons.settingsLanguage,
              title: i18n('change_language'),
              subtitle: i18n('change_language_subtitle'),
              value: currentLang.displayName,
              options: [
                for (final language in AppLanguage.values)
                  TvChoice(value: language.displayName, label: language.displayName),
              ],
              onChanged: (picked) => settings.set(Settings.language, picked),
            ),
            TvSliderRow(
              id: 'text_scale',
              icon: AppIcons.textSize,
              title: i18n('settings_text_size'),
              subtitle: i18n('settings_text_size_desc'),
              value: textScale.clamp(0.75, 1.5),
              min: 0.75,
              max: 1.5,
              step: 0.05,
              label: '${(textScale * 100).round()}%',
              onChanged: (value) => unawaited(settings.set(Settings.textScaleFactor, (value * 20).round() / 20)),
            ),
            TvLinkRow(
              id: 'app_font',
              icon: AppIcons.appFont,
              title: i18n('settings_font'),
              subtitle: fontName.isEmpty ? i18n('settings_font_desc') : fontName,
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  settings: const RouteSettings(name: 'tv-settings-font'),
                  builder: (context) => TvSettingsScaffold(
                    pageKey: const ValueKey('tv-settings-page-font'),
                    title: i18n('settings_font'),
                    contentHasHeader: true,
                    child: const FontManagerPage(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Native TV Video & Playback controls (`TV-089`, Sheet 12).
///
/// Strips mobile-only `手机竖屏…`, `手机端默认音量`, cellular data warnings,
/// background audio, touch gestures, and PiP mini-window rows.
class TvPlaybackSettingsBody extends ConsumerWidget {
  /// Creates the playback groups.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(storeProvider).settings;
    final resolution = watchSetting(ref, Settings.preferResolution);
    final codec = watchSetting(ref, Settings.preferredVideoCodec);
    final fitIndex = watchSetting(ref, Settings.videoFitIndex).clamp(0, videoFitKeys.length - 1);
    final boostDb = watchSetting(ref, Settings.volumeBoostDb);
    final rewindOn = watchSetting(ref, Settings.livePlayRewind);
    final rewindMiB = watchSetting(ref, Settings.livePlayRewindMiB);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TvSettingsGroup(
          title: i18n('video_quality_settings'),
          children: [
            TvChoiceRow<String>(
              id: 'prefer_resolution',
              icon: AppIcons.settingsQuality,
              title: i18n('prefer_resolution'),
              subtitle: i18n('prefer_resolution_subtitle'),
              value: resolution,
              options: [
                for (final MapEntry(:key, :value) in resolutionKeys.entries) TvChoice(value: key, label: i18n(value)),
              ],
              onChanged: (value) => settings.set(Settings.preferResolution, value),
            ),
            TvChoiceRow<String>(
              id: 'preferred_codec',
              icon: AppIcons.settingsH264,
              title: i18n('settings_preferred_codec'),
              subtitle: i18n('settings_preferred_codec_desc'),
              value: codec,
              options: [
                TvChoice(value: 'auto', label: i18n('codec_auto'), description: i18n('codec_auto_desc')),
                TvChoice(value: 'h264', label: i18n('codec_h264')),
                TvChoice(value: 'h265', label: i18n('codec_h265')),
                TvChoice(value: 'av1', label: i18n('codec_av1')),
                TvChoice(value: 'vp9', label: i18n('codec_vp9')),
                TvChoice(value: 'vp8', label: i18n('codec_vp8')),
              ],
              onChanged: (value) => settings.set(Settings.preferredVideoCodec, value),
            ),
            TvChoiceRow<int>(
              id: 'video_fit',
              icon: AppIcons.settingsVideoFit,
              title: i18n('settings_video_fit'),
              subtitle: i18n('settings_video_fit_desc'),
              value: fitIndex,
              options: [for (var i = 0; i < videoFitKeys.length; i++) TvChoice(value: i, label: i18n(videoFitKeys[i]))],
              onChanged: (value) => settings.set(Settings.videoFitIndex, value),
            ),
            TvSwitchRow(
              id: 'bilibili_raw',
              icon: AppIcons.recordQuality,
              title: i18n('bilibili_raw_title'),
              subtitle: i18n('bilibili_raw_desc'),
              value: watchSetting(ref, Settings.bilibiliPreferRaw),
              onChanged: (value) => unawaited(settings.set(Settings.bilibiliPreferRaw, value)),
            ),
            TvSwitchRow(
              id: 'video_mirror',
              icon: AppIcons.portraitDisplay,
              title: i18n('video_mirror'),
              subtitle: i18n('video_mirror_subtitle'),
              value: watchSetting(ref, Settings.videoMirror),
              onChanged: (value) => unawaited(settings.set(Settings.videoMirror, value)),
            ),
          ],
        ),
        TvSettingsGroup(
          title: i18n('audio_settings'),
          children: [
            TvSwitchRow(
              id: 'global_mute',
              icon: AppIcons.settingsMuted,
              title: i18n('global_mute'),
              subtitle: i18n('global_mute_subtitle'),
              value: watchSetting(ref, Settings.globalVolumeMute),
              onChanged: (value) => unawaited(settings.set(Settings.globalVolumeMute, value)),
            ),
            TvChoiceRow<int>(
              id: 'volume_boost',
              icon: AppIcons.settingsVolumeBoost,
              title: i18n('volume_boost'),
              subtitle: i18n('volume_boost_desc'),
              value: boostDb,
              options: [
                for (final db in Settings.volumeBoostSteps)
                  TvChoice(value: db, label: db == 0 ? i18n('volume_boost_off') : '+$db dB'),
              ],
              onChanged: (value) => settings.set(Settings.volumeBoostDb, value),
            ),
          ],
        ),
        TvSettingsGroup(
          title: i18n('playback_behavior_settings'),
          children: [
            if (defaultTargetPlatform == TargetPlatform.android)
              TvSwitchRow(
                id: 'screen_keep_on',
                icon: AppIcons.settingsScreenKeepOn,
                title: i18n('enable_screen_keep_on'),
                subtitle: i18n('enable_screen_keep_on_subtitle'),
                value: watchSetting(ref, Settings.enableScreenKeepOn),
                onChanged: (value) => unawaited(settings.set(Settings.enableScreenKeepOn, value)),
              ),
            TvSwitchRow(
              id: 'remember_room_playback',
              icon: AppIcons.portraitRemember,
              title: i18n('playback_remember_room'),
              subtitle: i18n('playback_remember_room_hint'),
              value: watchSetting(ref, Settings.rememberRoomPlaybackSelection),
              onChanged: (value) => unawaited(settings.set(Settings.rememberRoomPlaybackSelection, value)),
            ),
            TvSwitchRow(
              id: 'playback_line_details',
              icon: AppIcons.streamLink,
              title: i18n('playback_line_details'),
              subtitle: i18n('playback_line_details_desc'),
              value: watchSetting(ref, Settings.playbackLineDetails),
              onChanged: (value) => unawaited(settings.set(Settings.playbackLineDetails, value)),
            ),
            TvSwitchRow(
              id: 'auto_switch_live_follows',
              icon: AppIcons.switchRoom,
              title: i18n('auto_switch_live_follows'),
              subtitle: i18n('auto_switch_live_follows_desc'),
              value: watchSetting(ref, Settings.autoSwitchLiveFollows),
              onChanged: (value) => unawaited(settings.set(Settings.autoSwitchLiveFollows, value)),
            ),
            TvSwitchRow(
              id: 'live_play_rewind',
              icon: AppIcons.catchup,
              title: i18n('enable_live_play_rewind'),
              subtitle: i18n('enable_live_play_rewind_subtitle'),
              value: rewindOn,
              onChanged: (value) => unawaited(settings.set(Settings.livePlayRewind, value)),
            ),
            if (rewindOn)
              TvChoiceRow<int>(
                id: 'live_play_rewind_storage',
                icon: AppIcons.settingsCacheSize,
                title: i18n('live_rewind_storage_target'),
                subtitle: i18n('live_rewind_storage_desc'),
                value: rewindMiB,
                options: [
                  for (final mib in const [256, 512, 1024, 2048, 4096, 8192])
                    TvChoice(value: mib, label: mib < 1024 ? '$mib MiB' : '${mib ~/ 1024} GiB'),
                ],
                onChanged: (value) => settings.set(Settings.livePlayRewindMiB, value),
              ),
            TvLinkRow(
              id: 'playback_hud',
              icon: AppIcons.playbackInfo,
              title: i18n('playback_hud_title'),
              subtitle: i18n('playback_hud_desc'),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  settings: const RouteSettings(name: 'tv-settings-playback-hud'),
                  builder: (context) => const PlaybackHudPage(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Native TV Danmaku & Blocklist body (`TV-090`, Sheet 12).
///
/// Replaces the raw 66-control mobile `DanmakuSettingsContent` with native
/// `TvSettingsRow`/`TvSwitchRow`/`TvSliderRow` controls + blocklist manager.
class TvDanmakuSettingsBody extends StatelessWidget {
  /// Creates the body.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: scale.px(720)),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TvDanmakuDrawerBody(includeChatList: true, scrollable: false),
              SizedBox(height: scale.px(8)),
              TvSettingsGroup(
                title: i18n('shield_title'),
                children: [
                  TvLinkRow(
                    id: 'danmaku-blocklist',
                    icon: AppIcons.settingsDanmakuBlock,
                    title: i18n('shield_title'),
                    subtitle: i18n('shield_input_hint'),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        settings: const RouteSettings(name: 'tv-settings-danmaku-block'),
                        builder: (context) => TvSettingsScaffold(
                          pageKey: const ValueKey('tv-settings-page-danmaku-block'),
                          title: i18n('shield_title'),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: scale.px(720)),
                              child: const TvDanmakuBlockBody(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "弹幕" standalone page of TV settings (`TV-090`).
class TvDanmakuSettingsPage extends StatelessWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context) => TvSettingsScaffold(
    pageKey: const ValueKey('tv-settings-page-danmaku'),
    title: i18n(SettingsSection.danmaku.titleKey),
    child: const TvDanmakuSettingsBody(),
  );
}
