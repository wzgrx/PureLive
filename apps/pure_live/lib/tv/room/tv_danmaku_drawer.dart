import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/danmaku/block_manager.dart';
import 'package:pure_live/shared/danmaku/danmaku_templates.dart';
import 'package:pure_live/shared/record/record_actions.dart';
import 'package:pure_live/shared/record/record_state.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';

/// Sets canonical TV danmaku visibility and clears legacy `hideDanmaku`
/// override so remote/HUD toggles never desync (`TV-038`, `TV-064`).
Future<void> setTvDanmakuVisible(SettingsStore settings, {required bool visible}) async {
  await settings.set(Settings.enableDanmakuDisplay, visible);
  if (settings.get(Settings.hideDanmaku)) {
    await settings.set(Settings.hideDanmaku, false);
  }
}

/// 100% native Forced-Dark 10-foot TV Danmaku settings body (`TV-046`, `TV-063`,
/// `TV-090`) replacing leaked 66-control mobile `DanmakuSettingsContent` and
/// light-mode `DanmakuConnectionSettings`.
///
/// Surfaces the 8 remote-first core TV danmaku controls + dark connection card:
/// 1. Display Danmaku toggle (unified state)
/// 2. Viewing Template preset (`20% / 35% / 55% / Reset`)
/// 3. Display Area slider
/// 4. Font Size slider
/// 5. Opacity slider
/// 6. Speed slider
/// 7. Stroke width slider
/// 8. Hide Emojis / Show Gifts toggles + Dark Connection Status & Reconnect.
class TvDanmakuDrawerBody extends ConsumerWidget {
  /// Creates the native dark TV danmaku body.
  const new({this.controller, this.isVod = false, this.includeChatList = false, this.scrollable = true, super.key});

  /// Active live room controller (null in VOD player or global TV Settings).
  final LiveRoomController? controller;

  /// True inside VOD video playback so live-only connection rows are omitted.
  final bool isVod;

  /// True in global TV Settings to also expose basic chat-list rows.
  final bool includeChatList;

  /// Whether this body provides its own [ListView]; set false when embedded
  /// inside an outer scrollable settings column.
  final bool scrollable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(storeProvider).settings;
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final enabled = watchSetting(ref, Settings.enableDanmakuDisplay) && !watchSetting(ref, Settings.hideDanmaku);
    final area = watchSetting(ref, Settings.danmakuArea);
    final fontSize = watchSetting(ref, Settings.danmakuFontSize);
    final opacity = watchSetting(ref, Settings.danmakuOpacity);
    final speed = watchSetting(ref, Settings.danmakuSpeed);
    final stroke = watchSetting(ref, Settings.danmakuFontBorder);
    final strokeOn = watchSetting(ref, Settings.enableDanmakuStroke);
    final noEmoji = watchSetting(ref, Settings.noEmojiMode);
    final showGifts = watchSetting(ref, Settings.danmakuShowGifts);
    final roomController = controller;

    String activeTemplateKey() {
      for (final (key, tpl) in DanmakuTemplate.presets) {
        if ((tpl.area - area).abs() < 0.02 && (tpl.fontSize - fontSize).abs() < 0.5) return key;
      }
      return '';
    }

    final children = [
      TvSettingsGroup(
        title: i18n('tv_room_danmaku_quick'),
        children: [
          TvSwitchRow(
            id: 'tv-danmaku-enable',
            icon: enabled ? TvIcons.danmakuOn : TvIcons.danmakuOff,
            title: i18n('danmaku_display_enable'),
            value: enabled,
            onChanged: (value) => unawaited(setTvDanmakuVisible(settings, visible: value)),
          ),
          TvChoiceRow<String>(
            id: 'tv-danmaku-template',
            icon: AppIcons.settingsAppearance,
            title: i18n('danmaku_group_templates'),
            value: activeTemplateKey(),
            options: [for (final (key, _) in DanmakuTemplate.presets) TvChoice(value: key, label: i18n(key))],
            onChanged: (key) async {
              for (final (presetKey, tpl) in DanmakuTemplate.presets) {
                if (presetKey == key) {
                  await tpl.apply(settings);
                  break;
                }
              }
            },
          ),
          TvSliderRow(
            id: 'tv-danmaku-area',
            title: i18n('danmaku_area'),
            value: area.clamp(0.1, 1),
            min: 0.1,
            max: 1,
            step: 0.05,
            label: '${(area * 100).round()}%',
            onChanged: (v) => unawaited(settings.set(Settings.danmakuArea, (v * 20).round() / 20)),
          ),
          TvSliderRow(
            id: 'tv-danmaku-size',
            title: i18n('danmaku_font_size'),
            value: fontSize.clamp(12, 48),
            min: 12,
            max: 48,
            step: 2,
            label: '${fontSize.round()}',
            onChanged: (v) => unawaited(settings.set(Settings.danmakuFontSize, v.roundToDouble())),
          ),
          TvSliderRow(
            id: 'tv-danmaku-opacity',
            title: i18n('danmaku_opacity'),
            value: opacity.clamp(0.1, 1),
            min: 0.1,
            max: 1,
            step: 0.05,
            label: '${(opacity * 100).round()}%',
            onChanged: (v) => unawaited(settings.set(Settings.danmakuOpacity, (v * 20).round() / 20)),
          ),
          TvSliderRow(
            id: 'tv-danmaku-speed',
            title: i18n('danmaku_speed'),
            value: speed.clamp(40, 240),
            min: 40,
            max: 240,
            step: 10,
            label: '${speed.round()}',
            onChanged: (v) => unawaited(settings.set(Settings.danmakuSpeed, v.roundToDouble())),
          ),
          TvSliderRow(
            id: 'tv-danmaku-stroke',
            title: i18n('danmaku_stroke_width'),
            value: strokeOn ? stroke.clamp(0, 4) : 0,
            min: 0,
            max: 4,
            step: 0.5,
            label: strokeOn ? stroke.toStringAsFixed(1) : i18n('tv_wallpaper_blur_off'),
            onChanged: (v) async {
              final rounded = (v * 2).round() / 2;
              await settings.set(Settings.enableDanmakuStroke, rounded > 0);
              if (rounded > 0) await settings.set(Settings.danmakuFontBorder, rounded);
            },
          ),
          TvSwitchRow(
            id: 'tv-danmaku-no-emoji',
            title: i18n('danmaku_no_emoji_mode'),
            value: noEmoji,
            onChanged: (v) => unawaited(settings.set(Settings.noEmojiMode, v)),
          ),
          if (!isVod)
            TvSwitchRow(
              id: 'tv-danmaku-gifts',
              title: i18n('danmaku_show_gifts'),
              value: showGifts,
              onChanged: (v) => unawaited(settings.set(Settings.danmakuShowGifts, v)),
            ),
        ],
      ),
      if (includeChatList)
        TvSettingsGroup(
          title: i18n('danmaku_list'),
          children: [
            TvSwitchRow(
              id: 'tv-danmaku-list-enabled',
              title: i18n('danmaku_list'),
              value: watchSetting(ref, Settings.danmakuListEnabled),
              onChanged: (v) => unawaited(settings.set(Settings.danmakuListEnabled, v)),
            ),
            TvChoiceRow<String>(
              id: 'tv-danmaku-list-style',
              title: i18n('danmaku_list_style'),
              value: watchSetting(ref, Settings.danmakuListStyle),
              options: [
                TvChoice(value: 'compact', label: i18n('danmaku_list_style_compact')),
                TvChoice(value: 'card', label: i18n('danmaku_list_style_card')),
              ],
              onChanged: (v) => settings.set(Settings.danmakuListStyle, v),
            ),
          ],
        ),
      if (roomController != null && !isVod)
        ListenableBuilder(
          listenable: roomController,
          builder: (context, _) {
            final managed = watchSetting(ref, Settings.danmakuConnectionManaged);
            return TvSettingsGroup(
              title: i18n('danmaku_connection_group'),
              children: [
                TvSettingsRow(
                  id: 'tv-danmaku-reconnect',
                  icon: AppIcons.refresh,
                  title: i18n('danmaku_connection_now'),
                  subtitle: i18n('danmaku_connected'),
                  trailing: (context, _) => Container(
                    width: scale.px(10),
                    height: scale.px(10),
                    decoration: BoxDecoration(color: palette.statusOk, shape: BoxShape.circle),
                  ),
                  onTap: () {
                    unawaited(roomController.reconnectDanmaku());
                    AppNavigator.toast(i18n('connect_danmaku_server'));
                  },
                ),
                TvSwitchRow(
                  id: 'tv-danmaku-conn-managed',
                  title: i18n('danmaku_connection_managed'),
                  subtitle: i18n('danmaku_connection_managed_desc'),
                  value: managed,
                  onChanged: (v) => unawaited(settings.set(Settings.danmakuConnectionManaged, v)),
                ),
              ],
            );
          },
        ),
    ];

    if (!scrollable) {
      return Column(
        key: const ValueKey('tv-danmaku-native-body'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return ListView(
      key: const ValueKey('tv-danmaku-native-body'),
      padding: EdgeInsets.only(bottom: scale.px(24)),
      children: children,
    );
  }
}

/// 100% native dark TV Danmaku Blocklist body (`TV-046`) replacing leaked
/// touch-first `DanmakuBlockManager` inside the TV room settings drawer.
class TvDanmakuBlockBody extends ConsumerStatefulWidget {
  /// Creates the native dark TV blocklist body.
  const new({super.key});

  @override
  ConsumerState<TvDanmakuBlockBody> createState() => _TvDanmakuBlockBodyState();
}

class _TvDanmakuBlockBodyState extends ConsumerState<TvDanmakuBlockBody> {
  List<String> _keywords = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final words = await ref.read(storeProvider).blockLists.list(BlockKind.keyword);
    if (mounted) {
      setState(() {
        _keywords = words;
        _loading = false;
      });
    }
  }

  Future<void> _addKeyword() async {
    final text = await TvTextInput.prompt(
      context,
      title: i18n('block_danmaku_keyword'),
      hint: i18n('block_danmaku_keyword'),
      maxLength: blockKeywordMaxLength,
    );
    if (text == null || !mounted) return;
    final word = text.trim();
    if (word.isEmpty) return;
    final problem = blockKeywordProblem(word);
    if (problem != null) {
      AppNavigator.toast(problem);
      return;
    }
    await ref.read(storeProvider).blockLists.add(BlockKind.keyword, word);
    AppNavigator.toast(i18n('danmaku_keyword_blocked'));
    await _load();
  }

  Future<void> _removeKeyword(String word) async {
    final ok = await showTvConfirm(
      context,
      title: i18n('delete'),
      message: word,
      confirmLabel: i18n('delete'),
      danger: true,
    );
    if (!ok || !mounted) return;
    await ref.read(storeProvider).blockLists.remove(BlockKind.keyword, word);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.read(storeProvider).settings;
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    final blockEmoteOnly = watchSetting(ref, Settings.blockEmoteOnlyDanmaku);
    final blockLong = watchSetting(ref, Settings.blockLongDanmaku);
    final coloredOnly = watchSetting(ref, Settings.danmakuColoredOnly);

    return ListView(
      key: const ValueKey('tv-room-shield'),
      padding: EdgeInsets.only(bottom: scale.px(24)),
      children: [
        TvSettingsGroup(
          title: i18n('danmaku_keyword_block'),
          children: [
            TvSettingsRow(
              id: 'tv-shield-add-keyword',
              icon: AppIcons.follow,
              title: i18n('block_danmaku_keyword'),
              trailing: (context, _) => Icon(TvIcons.chevron, size: scale.px(22), color: palette.textSecondary),
              onTap: () => unawaited(_addKeyword()),
            ),
            if (_loading)
              Padding(
                padding: EdgeInsets.all(scale.px(16)),
                child: const Center(child: CircularProgressIndicator()),
              )
            else if (_keywords.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: scale.px(16), vertical: scale.px(12)),
                child: Text(
                  i18n('tv_empty_follow_group'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scale.font(TvTextSize.small, color: palette.textSecondary),
                ),
              )
            else
              for (final (index, word) in _keywords.indexed)
                TvSettingsRow(
                  id: 'tv-shield-word-$index',
                  icon: TvIcons.delete,
                  title: word,
                  onTap: () => unawaited(_removeKeyword(word)),
                ),
          ],
        ),
        TvSettingsGroup(
          title: i18n('danmaku_content_block'),
          children: [
            TvSwitchRow(
              id: 'tv-shield-emote-only',
              title: i18n('danmaku_block_emote_only'),
              value: blockEmoteOnly,
              onChanged: (v) => unawaited(settings.set(Settings.blockEmoteOnlyDanmaku, v)),
            ),
            TvSwitchRow(
              id: 'tv-shield-long',
              title: i18n('danmaku_block_long'),
              value: blockLong,
              onChanged: (v) => unawaited(settings.set(Settings.blockLongDanmaku, v)),
            ),
            TvSwitchRow(
              id: 'tv-shield-colored',
              title: i18n('danmaku_colored_only'),
              value: coloredOnly,
              onChanged: (v) => unawaited(settings.set(Settings.danmakuColoredOnly, v)),
            ),
          ],
        ),
      ],
    );
  }
}

/// 100% native dark TV Recording drawer body (`TV-046`, `TV-050`) replacing
/// leaked mobile `RecordPanelBody` inside TV Room & MultiView.
class TvRecordDrawerBody extends ConsumerWidget {
  /// Creates the native dark TV recording controls for [room].
  const new({required this.room, super.key});

  /// The room to record.
  final LiveRoom Function() room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recording = ref.watch(recordingProvider);
    final recorder = recording?.recorder;
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    final target = room();
    if (recording == null || recorder == null) {
      return Center(
        child: Text(i18n('live_play_record_failed'), style: scale.font(TvTextSize.body, color: palette.textSecondary)),
      );
    }
    return StreamBuilder<List<RecordTask>>(
      stream: recorder.changes,
      initialData: recorder.tasks,
      builder: (context, _) {
        final task = recording.taskFor(target);
        final busy = task != null && recordBusy(task);
        final auto = task != null && autoRecordOn(task);
        final savedPath = task?.lastOutputPath;
        return ListView(
          key: const ValueKey('tv-room-record-body'),
          padding: EdgeInsets.only(bottom: scale.px(24)),
          children: [
            TvSettingsGroup(
              title: i18n('record'),
              children: [
                TvSettingsRow(
                  id: 'tv-record-toggle',
                  icon: busy ? AppIcons.pause : AppIcons.homeRecord,
                  title: i18n(busy ? 'record_stop' : 'record_start'),
                  subtitle: task?.status.name,
                  trailing: (context, _) => Container(
                    width: scale.px(10),
                    height: scale.px(10),
                    decoration: BoxDecoration(color: busy ? palette.danger : palette.outline, shape: BoxShape.circle),
                  ),
                  onTap: () => unawaited(() async {
                    if (busy) {
                      await recorder.stopTask(task);
                    } else if (task != null) {
                      if (!await recording.ensureStorageAccess()) return;
                      await recordTaskAgain(recording, recorder, task);
                    } else {
                      if (!await recording.ensureStorageAccess()) return;
                      recording.keepAlive?.allowUserRetry();
                      await recorder.addTask(target, autoRecord: false);
                    }
                  }()),
                ),
                TvSwitchRow(
                  id: 'tv-record-auto',
                  icon: TvIcons.scheduledOpen,
                  title: i18n('record_auto'),
                  value: auto,
                  onChanged: (on) => unawaited(setAutoRecord(recording, recorder, on: on, task: task, room: target)),
                ),
                TvLinkRow(
                  id: 'tv-record-settings',
                  icon: AppIcons.settingsRecording,
                  title: i18n('settings_section_recording'),
                  onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kRecordSettings)),
                ),
              ],
            ),
            if (savedPath != null && savedPath.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: scale.px(8)),
                child: TvButton(
                  icon: AppIcons.play,
                  label: i18n('tv_video_play'),
                  onTap: () => unawaited(playRecording(savedPath)),
                ),
              ),
          ],
        );
      },
    );
  }
}
