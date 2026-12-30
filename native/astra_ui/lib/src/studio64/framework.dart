import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show LicenseEntry, LicenseRegistry;
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';

import '../live_caption_overlay.dart';
import '../translation_drawers.dart';
import '../translation_settings.dart';
import '../translation_tokens.dart';
import '../translation_tv_recording.dart';
import '../media_icons.dart';
import '../words.dart';
import '../locator.dart' show lookupDirectory;
import '../preferences.dart' show supportsSettingPlatform;
import '../room64/sheet.dart';
import '../room64/panel.dart';

import 'package:flutter/services.dart'
    show LogicalKeyboardKey, Clipboard, ClipboardData;

import '../room64/plan.dart';
import '../room64/surface.dart';
import '../live_room.dart';
import '../components/discussion.dart';
import '../themes/astra_theme.dart';
import '../tokens/surface_scale.dart';
import '../design64/feedback_island_64.dart';
import '../design64/interaction_64.dart';
import 'settings_semantics.dart';
import 'settings_inline_widgets.dart';
import 'settings_tier_catalog.dart';
import '../design64/liquid_glass_surface64.dart';
import '../design64/motion_64.dart';
import '../design64/number_flow64.dart';
import '../design64/tokens_64.dart';
import 'ext_dispatch.dart';
part 'dock.dart';
part 'migration.dart';
part 'connection_preview.dart';
part 'filter_editor.dart';
part 'platform_editor.dart';
part 'customize.dart';
part 'elements.dart';
part 'element_drag.dart';
part 'element_panel.dart';
part 'sections.dart';
part 'panels.dart';
part 'room_subtitle_designer.dart';
part 'multiview.dart';
part 'search.dart';
part 'library.dart';
part 'channels.dart';
part 'playback.dart';
part 'mini_player.dart';
part 'pip_scenarios_64.dart';
part 'captions.dart';
part 'caption_tasks.dart';
part 'caption_controls.dart';
part 'caption_queue.dart';
part 'caption_settings.dart';
part 'options.dart';
part 'settings_directory.dart';
part 'settings_categories.dart';
part 'settings_controls.dart';
part 'settings_lookup.dart';
part 'about.dart';
part 'journal.dart';
part 'history_actions.dart';
part 'watch_journal.dart';
part 'release_workspace.dart';
part 'release_preview.dart';
part 'recordings.dart';
part 'device_workspace.dart';
part 'workspaces.dart';
part 'task_pages.dart';
part 'task_surface.dart';
part 'utility_tasks.dart';
part 'utility_controls.dart';
part 'utility_preview.dart';
part 'utility_media.dart';
part 'browse_tasks.dart';
part 'samples.dart';
part 'television.dart';
part 'television_media.dart';
part 'television_detail.dart';
part 'television_overlays.dart';
part 'television_options.dart';
part 'details.dart';
part 'watch_sheet.dart';
part 'watch_states.dart';
part 'watch_chat.dart';
part 'wall_tools.dart';
part 'replay_tools.dart';

/// An app host provides service callbacks. Studio only provides a local event sink.
class SurfaceSpec64 {
  SurfaceSpec64(this.board, this.record);
  final List board;
  final Map record;
  late final SurfaceSpec64 previewRoute = routeSample;
  String get key => board[0];
  String get id => key.split('--').first;
  String get profile => key.split('--')[1];
  String get stage =>
      key.split('--').length == 2 ? 'main' : key.split('--').last;
  String get kind => board[4];
  String get label => board[5];
  String get scene => board[6];
  String get title => record['title'];
  String get group => record['group'];
  Map get meta =>
      record['modes']?[stage] ?? record['modes']?['main'] ?? const {};
  Map get config => record['config'] ?? const {};
  List<String> get items {
    final options = meta['options'] as List?;
    return List<String>.from(
      options != null && options.isNotEmpty ? options : record['fields'] ?? [],
    );
  }

  bool get protected => board[7] == '受保护';
  bool get tv => ['tv', 'tvwide', 'fire'].contains(profile);
  bool get desktop => ['windows', 'mac', 'linux', 'miniwin'].contains(profile);
  bool get wide => width >= 700 && !tv && height >= 500;
  bool get dark => board[3] || tv;
  double get width => (board[1] as num).toDouble();
  double get height => (board[2] as num).toDouble();
  double get scale => ['large', 'fire'].contains(profile) ? 1.25 : 1;
  String get family => switch (group) {
    'providers' => 'room',
    'find' => 'settings',
    'system' => 'system',
    _ => group,
  };
  bool get miniPlayer => id == 'route.LivePlay' && stage == 'pip';
  bool get portraitPlayer =>
      (id == 'route.LivePlay' || id.startsWith('site.')) &&
      width < height &&
      const {'full', 'clean', 'vertical', 'lock'}.contains(stage);
  String get studioSource {
    final extSource = studioSourceExt64(id);
    if (extSource != null) return extSource;
    if (miniPlayer) return 'studio64/mini_player.dart';
    if (group == 'translation') {
      return switch (id) {
        'translation.settings' ||
        'translation.glossary' ||
        'translation.companion' => 'studio64/caption_settings.dart',
        'translation.controls' ||
        'translation.chat' ||
        'translation.history' => 'studio64/caption_controls.dart',
        'translation.multi' ||
        'translation.audio' ||
        'translation.recovery' ||
        'translation.protection' ||
        'translation.service' => 'studio64/caption_tasks.dart',
        'translation.models' ||
        'translation.recording' => 'studio64/caption_queue.dart',
        _ => 'studio64/captions.dart',
      };
    }
    if (_recordingCentres.contains(id)) return 'studio64/workspaces.dart';
    if (const {
      'route.ArchivePlayer',
      'route.VideoCatalog',
      'route.HuyaArchives',
      'route.DouyuVod',
      'route.ReplayArchives',
      'ui.replay.seek',
      'ui.replay.controls',
      'ui.replay.creator',
      'ui.replay.douyu',
      'ui.media.platforms',
      'detail.videoBrowser',
      'detail.archiveFind',
      'detail.archiveEmpty',
      'detail.archiveMore',
      'detail.archiveEnd',
      'detail.seek',
    }.contains(id))
      return 'studio64/recordings.dart';
    if (id.startsWith('ui.replay.') || id.startsWith('ui.media.'))
      return 'studio64/replay_tools.dart';
    if (id == 'route.Multiview') return 'studio64/multiview.dart';
    if (id == 'route.Splash') return 'studio64/options.dart';
    if (id == 'route.Search') return 'studio64/search.dart';
    if (id.startsWith('search.')) return 'studio64/settings_lookup.dart';
    if (id.startsWith('category.')) return 'studio64/settings_categories.dart';
    if (id.startsWith('setting.')) return 'studio64/settings_controls.dart';
    if (id == 'route.About') return 'studio64/about.dart';
    if (id == 'route.History') return 'studio64/journal.dart';
    if (id == 'route.WatchJournal') return 'studio64/watch_journal.dart';
    if (id == 'route.VersionPage') return 'studio64/release_preview.dart';
    if (id == 'route.VersionHistory') return 'studio64/release_workspace.dart';
    if (const {
      'route.RemoteSync',
      'route.PlaybackRemote',
      'route.ScreenMirror',
      'route.WebDavPage',
      'route.Backup',
    }.contains(id))
      return 'studio64/device_workspace.dart';
    if (id == 'route.Settings') return 'studio64/settings_directory.dart';
    if (id.startsWith('detail.tv')) return 'studio64/television_detail.dart';
    if (id.startsWith('ui.tv.')) {
      if (record['backplate'] != null ||
          {
            'confirm',
            'form',
            'choice',
            'dialog',
            'state',
            'notice',
            'chat',
            'comments',
            'check',
            'help',
            'order',
            'qr',
            'drawer',
            'super',
          }.contains(meta['layout']))
        return 'studio64/television_overlays.dart';
      if (id.startsWith('ui.tv.music-') ||
          id.startsWith('ui.tv.video-') ||
          id == 'ui.tv.anime' ||
          id == 'ui.tv.series')
        return 'studio64/television_media.dart';
    }
    if (id.startsWith('site.')) return 'studio64/playback.dart';
    if (tv || group == 'tv') return 'studio64/television.dart';
    if (kind == 'live' || kind == 'room')
      return width < height ? 'room64/surface.dart' : 'studio64/playback.dart';
    if (watchSample) {
      if (group == 'multi') return 'studio64/wall_tools.dart';
      if (group == 'replay' || group == 'media')
        return 'studio64/replay_tools.dart';
      if (group == 'chat') return 'studio64/watch_chat.dart';
      if ({
        'stream',
        'streams',
        'roomPick',
        'switchRoom',
        'roomMany',
        'mode',
        'line',
        'quality',
        'direct',
        'external',
      }.contains(kind))
        return 'studio64/details.dart';
      if ({
        'volume',
        'gain',
        'rotAction',
        'prefer',
        'menu',
        'list',
        'timer',
        'rotation',
        'metrics',
        'detailRoom',
      }.contains(kind))
        return 'studio64/watch_sheet.dart';
      if ({'mini', 'floating'}.contains(kind))
        return 'studio64/utility_media.dart';
      return 'studio64/watch_states.dart';
    }
    if (isBrowseExample) return 'studio64/browse_tasks.dart';
    if (utility) return 'studio64/utility_tasks.dart';
    if (const {
      'route.Favorite',
      'route.Initial',
      'route.Areas',
      'route.Popular',
      'route.AreaRooms',
      'route.FavoriteAreas',
    }.contains(id))
      return 'studio64/channels.dart';
    if (id == 'route.SettingsAccount') return 'studio64/platform_editor.dart';
    if (id == 'route.Toolbox' || _loginScenes.containsKey(id))
      return 'studio64/connection_preview.dart';
    return 'studio64/framework.dart';
  }

  String get artwork =>
      meta['name']?.toString().isNotEmpty == true ? meta['name'] : title;
}

// Settings are shared within a preview session, independent of each page's
// scroll position and local controls. Nothing is written to the real client.
class _PreviewPreferences {
  int tvTrack = 0;
  int tvSegment = 0;
  int tvRepeat = 0;
  bool autoUpdate = true;
  final Map<String, dynamic> watch = {};
  final Map<String, dynamic> settings = <String, dynamic>{};
}

/// Local navigation state, kept only on Studio's back stack. Never exported
/// as layout preferences and deliberately limited to non-sensitive fields.
class StudioVisit64 {
  SurfaceSpec64? mediaOrigin;
  StudioVisit64({this.recording, this.recordingOrigin, StudioVisit64? parent})
    : mediaOrigin = parent?.mediaOrigin,
      _preferences = parent?._preferences ?? _PreviewPreferences(),
      _directoryDestination = parent?._openingFromDirectory,
      _callingBoard = parent?._activeBoard,
      _callingVisit = parent?._openingFromDirectory == null ? null : parent;
  final _PreviewPreferences _preferences;
  final StudioVisit64? recordingOrigin;
  final String? _directoryDestination;
  String? _openingFromDirectory;
  SurfaceSpec64? _activeBoard;
  final SurfaceSpec64? _callingBoard;
  final StudioVisit64? _callingVisit;
  SurfaceSpec64? shelf;
  Map shelfLayout = const {};
  double? shelfOffset;
  final int? recording;
  int? category;
  // Scroll scenes anchor in the middle, so earlier groups have negative offsets.
  double settingsOffset = 0;
  double? deviceOffset;
  String? query;
  String? recordTab;
  final Map<String, dynamic> tasks = {};
}

class SurfaceFrame64 extends StatefulWidget {
  const SurfaceFrame64({
    super.key,
    required this.spec,
    required this.onAction,
    required this.image,
    this.initial = const {},
    this.chrome = const {},
    this.onChrome,
    this.captionLayout = const {},
    this.onCaptionLayout,
    this.onSave,
    this.onRoomSave,
    this.roomPlan,
    this.roomKey,
    this.theme = 0,
    this.fontScale = 1,
    this.fontFamily,
    this.density = 1,
    this.hand = false,
    this.reduce = false,
    this.media,
    this.areaName,
    this.visit,
    this.recordingSelection,
    this.onRecordingSelected,
    this.channelPosition,
    this.onChannelPosition,
    this.followedAreas,
    this.onFollowedAreas,
    this.previewTool,
    this.entrySection,
    this.onInventory,
    this.onFunctionalAreas,
    this.editRequest,
    this.passive = false,
    this.accent,
    this.highContrast = false,
    this.materiality = MaterialityTier64.liquidGlass,
    this.motionProfile = MotionProfile64.spring,
    this.viewInsets = EdgeInsets.zero,
  });
  final SurfaceSpec64 spec;
  final ValueChanged<String> onAction;
  final ImageProvider Function(String) image;
  final Map initial, chrome;
  final ValueChanged<Map>? onChrome;
  final Map captionLayout;
  final ValueChanged<Map>? onCaptionLayout;
  final ValueChanged<Map>? onSave;
  final ValueChanged<RoomPlan>? onRoomSave;
  final RoomPlan? roomPlan;
  final GlobalKey<PortraitRoom64State>? roomKey;
  final int theme, density;
  final String? fontFamily;
  final bool hand, reduce;
  final double fontScale;
  final Widget? media;
  final String? areaName, previewTool, entrySection;
  final Set<String>? followedAreas;
  final StudioVisit64? visit;
  final int? recordingSelection;
  final ValueChanged<int>? onRecordingSelected;
  final ChannelPosition64? channelPosition;
  final ValueChanged<ChannelPosition64>? onChannelPosition;
  final ValueChanged<Set<String>>? onFollowedAreas;
  final ValueChanged<Map<String, String>>? onInventory;
  final ValueChanged<List<String>>? onFunctionalAreas;
  final ValueNotifier<int>? editRequest;
  final bool passive;
  final Color? accent;
  final bool highContrast;
  final MaterialityTier64 materiality;
  final MotionProfile64 motionProfile;
  final EdgeInsets viewInsets;
  @override
  State<SurfaceFrame64> createState() => _Frame();
}

class _Frame extends State<SurfaceFrame64> {
  SurfaceSpec64 get b => widget.spec.previewRoute;
  final bits = <String, _Bit>{};
  final previousItems = <_Changes>[], nextItems = <_Changes>[];
  final relocating = ValueNotifier<String?>(null);
  late final personal = readLayout64(widget.initial['workspace']);
  late final shared = readLayout64(widget.chrome);
  late final savedAreas = Set<String>.of(
    widget.followedAreas ??
        {for (final record in _channelData.skip(2).take(6)) record.$5},
  );
  bool get dark => widget.theme == 0 ? b.dark : widget.theme >= 2;
  bool get oled => widget.theme == 3;
  late int tab = initialTab;
  late bool featured = b.stage == 'super' || b.kind == 'paid';
  late bool paused = b.stage == 'paused',
      dan = true,
      followed = false,
      show = true;
  _DockState defaultDock() {
    final result = _DockState.from(const {}, widget.hand);
    final top = result.items;
    if (['feed', 'areas', 'home', 'search'].contains(b.kind)) {
      top
        ..clear()
        ..addAll(widget.hand ? ['sort', 'reload'] : ['reload', 'sort']);
    } else if (b.id == 'route.Settings' ||
        b.kind == 'lookup' ||
        b.kind == 'kit' ||
        b.record.containsKey('members') ||
        b.id.startsWith('route.') ||
        b.kind == 'preference' ||
        b.utility) {
      top.clear();
    }
    return result;
  }

  late final baseLayout = validStudioRails64(widget.initial)
      ? _DockState.from(widget.initial, widget.hand)
      : defaultDock();
  final _tabDocks = <String, _DockState>{};
  _DockState get layout {
    if (!perSection) return baseLayout;
    return _tabDocks.putIfAbsent(currentId, () {
      final state = personal['rails@' + currentId];
      return _DockState.from(
        validStudioRails64(state) ? state : baseLayout.save(),
        widget.hand,
      );
    });
  }

  // A Studio scroll scene aligns once, before any user interaction.
  bool recordingPreviewAligned = false;
  late final _preferences = widget.visit?._preferences ?? _PreviewPreferences();
  bool get autoUpdatePreview => _preferences.autoUpdate;
  void toggleUpdatePreview() =>
      update(() => _preferences.autoUpdate = !_preferences.autoUpdate);
  late final subpageScroll = ScrollController(
    initialScrollOffset: isRecordingShelf && widget.visit?.shelfOffset != null
        ? widget.visit!.shelfOffset!
        : devicePanel
        ? widget.visit?.deviceOffset ?? 0.0
        : isCategoryDirectory && widget.visit?.query != null
        ? widget.visit!.settingsOffset
        : b.id == 'route.Settings' || b.id == 'route.About'
        ? widget.visit?.settingsOffset ?? 0.0
        : isChannelPage && widget.channelPosition != null
        ? widget.channelPosition!.offset
        : b.id == 'ui.settings.hud'
        ? 0
        : isRecordingShelf
        ? (int.tryParse(b.stage.replaceFirst('scroll', '')) ?? 0) *
              (b.height < 470 ? 182.0 : 350.0)
        : b.id == 'route.SettingsAccount'
        ? 0.0
        : b.stage == 'scroll2'
        ? 560.0
        : b.stage.startsWith('scroll')
        ? (b.id == 'route.SettingsHotAreas'
              ? (b.height < 460 ? 280.0 : 490.0)
              : (b.height < 460 ? 163.0 : 354.0))
        : 0.0,
  );
  final importField = TextEditingController();
  final importPrefix = TextEditingController();
  late final historySearch = TextEditingController(
    text: switch (widget.spec.id) {
      'detail.archiveEmpty' => '极地探险 2077',
      'detail.archiveFind' || 'detail.switchIme' =>
        widget.spec.items.isEmpty
            ? '雪山'
            : widget.spec.id == 'detail.switchIme'
            ? '雪'
            : widget.spec.items.first,
      'detail.switchEmpty' => '未匹配的房间',
      _ => '',
    },
  );
  final settingsFocus = FocusNode(debugLabel: '设置搜索');
  late final settingsSearch = TextEditingController(
    text: b.kind == 'lookup' || b.id.startsWith('setting.')
        ? b.title
        : widget.spec.id == 'ui.settings.search'
        ? '画质'
        : b.stage == 'results'
        ? '弹幕'
        : '',
  );
  final viewport = GlobalKey();
  final localComposer = GlobalKey<LocalMessageBarState>();
  late final finder = TextEditingController(
    text: switch (b.stage) {
      'empty' => '深海电台',
      'loading' || 'error' => '雪山',
      'people'
          when widget.spec.id == 'ui.search.anchors' ||
              widget.spec.id == 'ui.search.coverage' =>
        '小',
      'results'
          when widget.spec.id == 'ui.search.rooms' ||
              widget.spec.id.startsWith('detail.search') ||
              widget.spec.id == 'ui.search.coverage' =>
        '海',
      'people' => '阿',
      _ => '',
    },
  );
  void openCustomize() {
    final ctx = viewport.currentContext;
    if (mounted && ctx != null && !opened) {
      if (isWall && multiFull) {
        update(() => values['immersive'] = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !opened) openItems();
        });
        return;
      }
      if (b.id == 'route.ArchivePlayer' &&
          (widget.roomKey ?? _roomKey).currentState != null) {
        (widget.roomKey ?? _roomKey).currentState?.edit(3);
        return;
      }
      if (itemEnabled) {
        openItems();
      } else {
        customize(ctx);
      }
    }
  }

  @override
  void didUpdateWidget(covariant SurfaceFrame64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editRequest != widget.editRequest) {
      oldWidget.editRequest?.removeListener(openCustomize);
      widget.editRequest?.addListener(openCustomize);
    }
  }

  @override
  void dispose() {
    if (b.id == 'route.Settings' ||
        isCategoryDirectory ||
        b.kind == 'settings' ||
        b.kind == 'lookup' ||
        b.record.containsKey('members') ||
        b.id.startsWith('setting.'))
      settingsSearch.dispose();
    settingsFocus.dispose();
    subpageScroll.dispose();
    importField.dispose();
    importPrefix.dispose();
    historySearch.dispose();
    if (b.id == 'route.Search' ||
        b.id == 'tv.route.Search' ||
        b.id == 'ui.tv.search')
      finder.dispose();
    widget.editRequest?.removeListener(openCustomize);
    relocating.dispose();
    super.dispose();
  }

  Offset? origin;
  bool opened = false;
  @override
  void initState() {
    super.initState();
    if (b.id == 'route.SettingsAccount' && b.stage.startsWith('scroll')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !subpageScroll.hasClients) return;
        final last = subpageScroll.position.maxScrollExtent;
        final fraction = b.profile == 'land'
            ? (int.tryParse(b.stage.substring(6)) ?? 3) / 3
            : 1.0;
        if (last > 0) subpageScroll.jumpTo(last * fraction.clamp(0, 1));
      });
    }
    final trail = widget.visit;
    if (trail != null) {
      trail._activeBoard = widget.spec;
      if (b.kind == 'pip') {
        for (final key in _pipSettings64) {
          if (_sessionSettings.containsKey(key)) {
            values[key] = readSetting64(key);
          }
        }
      }
      if (b.id == 'route.Settings' || isCategoryDirectory) {
        if (trail.category != null) values['settingsCategory'] = trail.category;
        if (trail.query != null) {
          settingsSearch.text = trail.query!;
          if (isCategoryDirectory) values['rowAligned'] = true;
        }
      }
      if (devicePanel) values.addAll(trail.tasks);
      if (isRecordingShelf) {
        values.addAll(trail.tasks);
        recordingPreviewAligned = trail.shelfOffset != null;
      }
    }
    final visit = widget.channelPosition;
    if (visit != null && isChannelPage) {
      values['source'] = visit.source;
      values['sort'] = visit.sort;
      values['recovered'] = visit.recovered;
    }
    widget.editRequest?.addListener(openCustomize);
    if (widget.previewTool != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final here = viewport.currentContext;
        if (mounted && here != null) launchTool(here, widget.previewTool!);
      });
  }

  late final values = <String, dynamic>{};
  Map<String, dynamic> get _sessionSettings =>
      widget.visit?._preferences.settings ?? values;

  dynamic readSetting64(String id, [dynamic fallback]) {
    final store = _sessionSettings;
    if (store.containsKey(id)) return store[id];
    if (values.containsKey(id)) return values[id];
    return fallback;
  }

  void writeSetting64(String id, dynamic value) {
    _sessionSettings[id] = value;
    values[id] = value;
  }

  void removeSetting64(String id) {
    _sessionSettings.remove(id);
    values.remove(id);
  }

  late final _roomKey = GlobalKey<PortraitRoom64State>();
  ColorScheme get colors => theme.colorScheme;
  PureLiveTokens64 get tokens64 =>
      theme.extension<PureLiveTokens64>() ??
      PureLiveTokens64.resolve(
        brightness: theme.brightness,
        accent: colors.primary,
        oled: oled,
        materiality: widget.materiality,
        highContrast: widget.highContrast,
        television: b.tv,
      );
  late ThemeData theme;
  final local = <String>[];
  double get inset => pref('margin') == 1
      ? 8
      : pref('margin') == 2
      ? 24
      : b.tv
      ? 38
      : b.wide
      ? 24
      : 14;
  ImageProvider img(String key) => widget.image(key);
  Widget photo(int i, {BoxFit fit = BoxFit.cover}) => Image(
    image: img(_stories[i % _stories.length].$1 + '.jpg'),
    fit: fit,
    gaplessPlayback: true,
  );
  Widget face(int i, {double radius = 14}) => CircleAvatar(
    backgroundImage: img('avatar_${i % 11}.jpg'),
    radius: radius,
  );
  void fire(String op) {
    final trail = widget.visit;
    if (trail != null) {
      if (b.id.startsWith('ui.tv.') &&
          (tvScene.startsWith('music-') ||
              tvScene.startsWith('video-') ||
              tvScene == 'anime' ||
              tvScene == 'series')) {
        trail.mediaOrigin = b.record['backplate'] == null
            ? b
            : trail.mediaOrigin;
      }
      if (b.id == 'route.Settings' || isCategoryDirectory) {
        trail._openingFromDirectory = isCategoryDirectory ? op : null;
        trail.category = values['settingsCategory'];
        trail.query = settingsSearch.text;
        if (subpageScroll.hasClients)
          trail.settingsOffset = subpageScroll.offset;
      } else if (devicePanel) {
        if (subpageScroll.hasClients) trail.deviceOffset = subpageScroll.offset;
        // Keep display choices when visiting a child. Never carry form inputs.
        for (final id in [
          'channel',
          'playing',
          'joined',
          '适应屏幕+',
          '显示连接状态+',
          '关注与分组+',
          '偏好与布局+',
          '观看历史-',
        ]) {
          if (values.containsKey(id)) trail.tasks[id] = values[id];
        }
      } else if (b.id == 'route.About') {
        if (subpageScroll.hasClients)
          trail.settingsOffset = subpageScroll.offset;
      } else if (isRecordingShelf) {
        trail.recordTab = currentId;
        trail.shelf = widget.spec;
        trail.shelfLayout = {
          ...baseLayout.save(),
          'workspace': readLayout64(personal),
        };
        if (subpageScroll.hasClients) trail.shelfOffset = subpageScroll.offset;
        trail.tasks
          ..clear()
          ..addEntries(
            values.entries.where(
              (e) =>
                  e.key == 'captureFilter' ||
                  e.key == 'recordPolling' ||
                  e.key == 'recordTakes' ||
                  e.key.startsWith('pause:') ||
                  e.key.startsWith('started:'),
            ),
          );
      }
    }
    if (widget.onChannelPosition != null) rememberChannel();
    widget.onAction(op);
  }

  Widget txt(
    String s, {
    double size = 14,
    bool bold = false,
    Color? color,
    int lines = 1,
  }) => Text(
    s,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      color: color ?? colors.onSurface,
      height: 1.4,
    ),
  );
  Widget capsule(String s, {bool active = true, IconData? icon}) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: active ? colors.primaryContainer : colors.surfaceContainer,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: colors.primary),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: txt(
                  s,
                  size: 12,
                  bold: active,
                  color: active ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
  Widget note(String t) => Padding(
    padding: const EdgeInsets.only(top: 15, bottom: 8),
    child: txt(t, bold: true, size: 13, color: colors.primary, lines: 2),
  );
  Widget scroll(List<Widget> children, {double? padding}) => ListView(
    key: ValueKey(b.key + '-surface'),
    primary: false,
    padding: EdgeInsets.fromLTRB(padding ?? inset, 6, padding ?? inset, 22),
    children: children,
  );
  void update(VoidCallback action) {
    if (mounted) setState(action);
  }

  void persist() {
    widget.onSave?.call({
      ...baseLayout.save(),
      'workspace': readLayout64(personal),
    });
  }

  Widget compose(BuildContext context) {
    final ext = buildStudioExtension64(
      context,
      b,
      onBack: () => fire('back'),
      onNavigate: fire,
      onToast: (msg) {
        if (!mounted) return;
        if (!FeedbackIslandHost64.show(context, msg)) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
          );
        }
      },
    );
    if (ext != null) return ext;
    final k = b.kind, g = b.group;
    if (b.tv && widget.previewTool == 'dock') return television(context);
    if (b.id == 'route.Splash' || b.stage == 'splash') return splash();
    if (g == 'translation') return subtitlePage(context);
    if (b.id == 'route.ArchivePlayer') return recordingPlayer(context);
    if (b.id == 'tv.route.LivePlay' && widget.previewTool == null)
      return tvLive(context);
    if (b.id.startsWith('detail.tv')) return tvBoundary(context);
    if (b.id.startsWith('ui.tv.')) return tvScenePage(context);
    if (k == 'live' || b.id == 'tv.route.LivePlay' || k == 'replayPlayer')
      return live(context);
    if (b.id == 'route.Multiview') return roomWall(context);
    if (b.watchSample) return watchExample(context);
    if (b.id.startsWith('setting.')) return preferences(context);
    if (k == 'kit') return kit(context);
    if (b.tv || g == 'tv') return television(context);
    if (b.isBrowseExample) return taskBody(context);
    if (b.utility) return utilityScene(context);
    if (b.id == 'route.QrScan') return qrExample(context);
    if (b.id == 'route.VersionPage') return releaseCheck(context);
    if (b.id == 'route.SettingsTags') return groupEditor(context);
    if (b.id == 'route.WebSearch') return onlineRooms(context);
    if (const {'route.Mine', 'route.SignIn', 'route.UserManage'}.contains(b.id))
      return migration(context);
    if (_loginScenes.containsKey(b.id)) return connectionPreview(context);
    if (b.protected) return guard(context);
    if (b.id == 'route.Toolbox') return linkWorkbench(context);
    if (const {
      'route.ReplayArchives',
      'route.VideoCatalog',
      'route.HuyaArchives',
      'route.DouyuVod',
    }.contains(b.id))
      return recordings(context);
    if (b.id == 'route.SettingsHotAreas') return sortPlatforms(context);
    if (b.id == 'route.SettingsAccount') return platformAccounts(context);
    if (b.id == 'route.SettingsDanmuShield' || b.id == 'route.DanmakuSettings')
      return filters(context);
    if (b.id == 'route.FollowBatch') return followBatch(context);
    if (b.id == 'route.Search') return searchPage(context);
    if (isChannelPage) return channels(context);
    if (b.id == 'route.About' || b.id == 'route.VersionHistory')
      return aboutView(context);
    if (b.id == 'route.History' || b.id == 'route.WatchJournal')
      return journal(context);
    if (b.record.containsKey('members')) return categoryView(context);
    if (b.id.startsWith('route.') && _workspaces.contains(b.id.substring(6)))
      return workspace(context);

    if (b.id == 'route.Settings' || b.kind == 'lookup')
      return preferences(context);
    if ([
      'feed',
      'areas',
      'search',
      'history',
      'replay',
      'record',
      'channels',
      'home',
    ].contains(k))
      return browse(context);

    return options(context);
  }

  @override
  Widget build(BuildContext context) {
    final spec = b;
    final effectiveDensity = switch (density) {
      0 => DensityMode64.gallery,
      2 => DensityMode64.hunter,
      _ => DensityMode64.balanced,
    };
    final effectiveMotion = widget.reduce
        ? MotionProfile64.ink
        : widget.motionProfile;
    final interactionData = InteractionConfigData64(
      leftHandArc: widget.hand,
      densityMode: effectiveDensity,
      motionProfile: effectiveMotion,
      materiality: widget.materiality,
      reducedMotion: widget.reduce || effectiveMotion == MotionProfile64.ink,
      hapticsEnabled: false,
      television: b.tv,
    );
    theme = AstraTheme.build(
      brightness: dark ? Brightness.dark : Brightness.light,
      oled: oled,
      television: b.tv,
      highContrast: widget.highContrast,
      materiality: widget.materiality,
      accent:
          widget.accent ??
          (dark ? const Color(0xff93baff) : const Color(0xff235bc6)),
      fontFamily: widget.fontFamily,
      platform: switch (b.profile) {
        'ios' || 'iosland' || 'ipad' => TargetPlatform.iOS,
        'windows' || 'miniwin' => TargetPlatform.windows,
        'mac' => TargetPlatform.macOS,
        'linux' => TargetPlatform.linux,
        _ => TargetPlatform.android,
      },
    );
    if (b.group == 'translation' && widget.fontFamily == 'StudioSans') {
      const backup = ['StudioHangul'];
      theme = theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamilyFallback: backup),
        primaryTextTheme: theme.primaryTextTheme.apply(
          fontFamilyFallback: backup,
        ),
      );
    }
    if (density != 1)
      theme = theme.copyWith(
        visualDensity: VisualDensity(
          horizontal: 0,
          vertical: density == 2 ? -1.6 : 1.6,
        ),
        listTileTheme: theme.listTileTheme.copyWith(
          minTileHeight: density == 2 ? 48 : 62,
        ),
      );
    final size = Size(spec.width, spec.height);
    final mq = MediaQueryData(
      size: size,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      viewInsets: widget.viewInsets,
      textScaler: TextScaler.linear(widget.fontScale * spec.scale),
      highContrast: widget.highContrast,
      disableAnimations:
          widget.reduce ||
          effectiveMotion == MotionProfile64.ink ||
          MediaQuery.disableAnimationsOf(context),
    );
    return Theme(
      data: theme,
      child: MediaQuery(
        data: mq,
        // A decorative TV backplate must never push a second focus scope
        // over the active dialog, even while the nested route is mounting.
        child: widget.passive
            ? ExcludeSemantics(
                child: ExcludeFocus(
                  child: IgnorePointer(
                    child: Material(
                      color: colors.surface,
                      child: Builder(builder: compose),
                    ),
                  ),
                ),
              )
            : InteractionConfig64(
                data: interactionData,
                child: FeedbackIslandHost64(
                  child: ScaffoldMessenger(
                    child: Navigator(
                      pages: [
                        MaterialPage<void>(
                          key: ValueKey(b.key),
                          child: Builder(
                            builder: (ctx) => Listener(
                              key: viewport,
                              behavior: HitTestBehavior.translucent,
                              onPointerDown: (event) =>
                                  origin = event.localPosition,
                              child: Material(
                                color: colors.surface,
                                child: arrangeSurface(ctx),
                              ),
                            ),
                          ),
                        ),
                      ],
                      onDidRemovePage: (_) {},
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
