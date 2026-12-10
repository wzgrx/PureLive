import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/danmaku_color_palette.dart';
import 'package:pure_live/shared/rooms/playback_hud_config.dart';
import 'package:pure_live/tv/settings/tv_settings_section_page.dart';

/// Shared settings for the information layer in all playback layouts, rebuilt
/// on unified [SettingsGroup] cards with a live corner preview, Remix icons,
/// and confirmed destructive red reset (Wave 3 ST-081..ST-082).
class PlaybackHudPage extends ConsumerStatefulWidget {
  /// Creates the settings page, also usable in the desktop settings pane.
  const new({super.key});

  @override
  ConsumerState<PlaybackHudPage> createState() => _PlaybackHudPageState();
}

class _PlaybackHudPageState extends ConsumerState<PlaybackHudPage> {
  double? _size;
  String _editing = 'clock';

  Future<void> _appearance(PlaybackHudConfig config, Map<String, Object?> patch) async {
    if (!config.separate) {
      await _save(patch);
      return;
    }
    final style = config.styleFor(_editing);
    await _save({
      '${_editing}Style': PlaybackHudStyle.fromJson({...style.toJson(), ...patch}).toJson(),
    });
  }

  Future<void> _save(Map<String, Object?> patch) async {
    final settings = ref.read(storeProvider).settings;
    final next = PlaybackHudConfig.fromJson({...settings.get(Settings.playbackHud), ...patch});
    await settings.set(Settings.playbackHud, next.toJson());
  }

  Future<void> _pick(BuildContext context, String field, String title, Iterable<String> values, String selected) async {
    final value = await showChoiceDialog<String>(
      context: context,
      title: i18n(title),
      options: [for (final value in values) (value: value, label: i18n('playback_hud_$value'), description: null)],
      selected: selected,
    );
    if (value != null && mounted) {
      final config = PlaybackHudConfig.fromJson(ref.read(storeProvider).settings.get(Settings.playbackHud));
      if (field == 'mode') {
        await _save({field: value});
      } else if (field == 'edit') {
        setState(() {
          _editing = value;
          _size = null;
        });
      } else {
        await _appearance(config, {field: value});
      }
    }
  }

  Future<void> _confirmReset() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: i18n('restore_default'),
      message: i18n('settings_hud_reset_confirm'),
      confirmLabel: i18n('reset'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(storeProvider).settings.set(Settings.playbackHud, <String, Object?>{});
  }

  @override
  Widget build(BuildContext context) {
    final config = PlaybackHudConfig.fromJson(watchSetting(ref, Settings.playbackHud));
    final appearance = config.styleFor(_editing);
    final colors = Theme.of(context).colorScheme;

    final page = Builder(
      builder: (context) => Scaffold(
        key: const ValueKey('settings-playback-hud'),
        appBar: settingsAppBar(context, title: i18n('playback_hud_title'), embedded: SettingsPane.of(context)),
        body: SettingsPageBody(
          children: [
            _HudCornerPreview(config: config, appearance: appearance, previewSize: _size ?? appearance.size),
            SettingsGroup(
              title: i18n('settings_hud_group_content'),
              note: i18n('playback_hud_desc'),
              children: [
                SettingsLinkRow(
                  key: const ValueKey('playback-hud-mode'),
                  icon: AppIcons.playbackInfo,
                  title: i18n('playback_hud_mode'),
                  choice: true,
                  value: i18n('playback_hud_${config.mode}'),
                  onTap: () =>
                      unawaited(_pick(context, 'mode', 'playback_hud_mode', PlaybackHudConfig.modes, config.mode)),
                ),
                SettingsSwitchRow(
                  key: const ValueKey('playback-hud-clock-toggle'),
                  icon: AppIcons.liveDuration,
                  title: i18n('playback_hud_clock'),
                  value: config.clock,
                  onChanged: (value) => unawaited(_save({'clock': value})),
                ),
                SettingsSwitchRow(
                  key: const ValueKey('playback-hud-speed-toggle'),
                  icon: AppIcons.recordQueue,
                  title: i18n('playback_hud_speed'),
                  subtitle: i18n('playback_hud_speed_desc'),
                  value: config.speed,
                  onChanged: (value) => unawaited(_save({'speed': value})),
                ),
                SettingsSwitchRow(
                  key: const ValueKey('playback-hud-separate'),
                  icon: AppIcons.cardLayout,
                  title: i18n('playback_hud_separate'),
                  subtitle: i18n('playback_hud_separate_desc'),
                  value: config.separate,
                  onChanged: (value) => unawaited(_save({'separate': value})),
                ),
              ],
            ),
            SettingsGroup(
              title: i18n('settings_hud_group_style'),
              children: [
                if (config.separate)
                  SettingsLinkRow(
                    key: const ValueKey('playback-hud-edit'),
                    icon: AppIcons.settings,
                    title: i18n('playback_hud_edit'),
                    choice: true,
                    value: i18n('playback_hud_$_editing'),
                    onTap: () =>
                        unawaited(_pick(context, 'edit', 'playback_hud_edit', const ['clock', 'speed'], _editing)),
                  ),
                SettingsLinkRow(
                  key: const ValueKey('playback-hud-corner'),
                  icon: AppIcons.cornerRadius,
                  title: i18n('playback_hud_position'),
                  choice: true,
                  value: i18n('playback_hud_${appearance.corner}'),
                  onTap: () => unawaited(
                    _pick(
                      context,
                      'corner',
                      'playback_hud_position',
                      PlaybackHudConfig.corners.keys,
                      appearance.corner,
                    ),
                  ),
                ),
                SettingsLinkRow(
                  key: const ValueKey('playback-hud-font'),
                  icon: AppIcons.appFont,
                  title: i18n('playback_hud_font'),
                  choice: true,
                  value: i18n('playback_hud_${appearance.font}'),
                  onTap: () =>
                      unawaited(_pick(context, 'font', 'playback_hud_font', PlaybackHudConfig.fonts, appearance.font)),
                ),
                SettingsSliderRow(
                  key: const ValueKey('playback-hud-size'),
                  icon: AppIcons.textSize,
                  title: i18n('playback_hud_size'),
                  value: _size ?? appearance.size,
                  min: 11,
                  max: 48,
                  divisions: 37,
                  label: '${(_size ?? appearance.size).round()}',
                  onChanged: (value) => setState(() => _size = value),
                  onChangeEnd: (value) => unawaited(
                    _appearance(config, {'size': value}).then((_) {
                      if (mounted) setState(() => _size = null);
                    }),
                  ),
                ),
                DanmakuColorPickerRow(
                  settingKey: 'playback-hud-color',
                  title: i18n('playback_hud_color'),
                  color: Color(appearance.color),
                  onChanged: (color) => unawaited(_appearance(config, {'color': color.toARGB32()})),
                ),
              ],
            ),
            SettingsGroup(
              children: [
                SettingsRow(
                  key: const ValueKey('playback-hud-reset'),
                  icon: AppIcons.settingsRestoreDefaults,
                  title: i18n('restore_default'),
                  titleColor: colors.error,
                  onTap: () => unawaited(_confirmReset()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode))
        .showsTv(television: ref.watch(televisionDeviceProvider));
    return tv
        ? TvSettingsScaffold(
            title: i18n('playback_hud_title'),
            pageKey: const ValueKey('tv-settings-playback-hud'),
            contentHasHeader: true,
            child: page,
          )
        : page;
  }
}

class _HudCornerPreview extends StatelessWidget {
  const new({required this.config, required this.appearance, required this.previewSize});

  final PlaybackHudConfig config;
  final PlaybackHudStyle appearance;
  final double previewSize;

  @override
  Widget build(BuildContext context) {
    final darkTheme = LiveTheme(primaryColor: Theme.of(context).colorScheme.primary).dark;
    final darkTokens = darkTheme.extension<LiveColorTokens>()!;
    final alignment = PlaybackHudConfig.corners[appearance.corner] ?? Alignment.topRight;
    final textParts = [if (config.clock) '21:45', if (config.speed) '8.4 MB/s'];
    final clampedSize = previewSize.clamp(11.0, 24.0);
    return Theme(
      data: darkTheme,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.xs),
        child: DecoratedBox(
          key: const ValueKey('playback-hud-preview'),
          decoration: BoxDecoration(
            color: darkTokens.canvas,
            borderRadius: AppRadii.card,
            border: Border.all(color: darkTokens.borderSubtle),
          ),
          child: SizedBox(
            height: 88,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Align(
                alignment: alignment,
                child: DecoratedBox(
                  decoration: const BoxDecoration(color: OnVideoColors.scrimStrong, borderRadius: AppRadii.xs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
                    child: Text(
                      textParts.isEmpty ? i18n('disabled') : textParts.join(' · '),
                      style: TextStyle(
                        fontSize: clampedSize,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: Color(appearance.color),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
