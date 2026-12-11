import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/background/custom_background.dart';
import 'package:pure_live/tv/wallpaper/tv_wallpaper_pages.dart';

/// Shared phone/desktop static background controls under D1 (`外观与导航`),
/// rebuilt with live preview banner, unified [SettingsGroup] cards, Remix
/// icons, and confirmed destructive red clear (Wave 3 ST-041..ST-043, Sheet 19).
class CustomBackgroundPage extends ConsumerStatefulWidget {
  /// Creates the settings page.
  const new({super.key});

  @override
  ConsumerState<CustomBackgroundPage> createState() => _CustomBackgroundPageState();
}

class _CustomBackgroundPageState extends ConsumerState<CustomBackgroundPage> {
  bool _busy = false;
  double? _mask;

  Future<void> _save(Map<String, Object?> patch) async {
    final settings = ref.read(storeProvider).settings;
    final config = CustomBackgroundConfig.fromJson({...settings.get(Settings.customBackground), ...patch});
    await settings.set(Settings.customBackground, config.toJson());
  }

  Future<void> _image() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = await ref.read(customBackgroundPickerProvider)();
      if (source == null || !mounted) return;
      final files = ref.read(customBackgroundFilesProvider);
      final settings = ref.read(storeProvider).settings;
      final name = await files.importImage(source);
      if (!mounted) {
        await files.keepOnly(CustomBackgroundConfig.fromJson(settings.get(Settings.customBackground)).file);
        return;
      }
      await _save({'kind': 'image', 'file': name});
      await files.keepOnly(name);
    } on Object {
      if (mounted) AppNavigator.toast(i18n('custom_background_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: i18n('custom_background_clear'),
      message: i18n('settings_custom_bg_clear_confirm'),
      confirmLabel: i18n('clear'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(storeProvider).settings.set(Settings.customBackground, <String, Object?>{});
    await ref.read(customBackgroundFilesProvider).keepOnly('');
  }

  @override
  Widget build(BuildContext context) {
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode))
        .showsTv(television: ref.watch(televisionDeviceProvider));
    if (tv) return const TvWallpaperSettingsPage();
    final config = CustomBackgroundConfig.fromJson(watchSetting(ref, Settings.customBackground));
    final files = ref.watch(customBackgroundFilesProvider);
    final mask = _mask ?? config.mask;
    final hasCustom = config.kind == 'image' || config.kind == 'color';
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      key: const ValueKey('settings-custom-background'),
      appBar: settingsAppBar(context, title: i18n('custom_background_title'), embedded: SettingsPane.of(context)),
      body: SettingsPageBody(
        children: [
          _BackgroundPreviewCard(config: config, mask: mask, files: files),
          SettingsGroup(
            title: i18n('settings_custom_bg_source'),
            note: i18n('custom_background_desc'),
            children: [
              SettingsLinkRow(
                key: const ValueKey('background-pick-image'),
                icon: AppIcons.settingsAutoCovers,
                title: i18n('custom_background_image'),
                subtitle: _busy ? i18n('refresh_loading') : i18n('custom_background_image_desc'),
                busy: _busy,
                onTap: _busy ? null : () => unawaited(_image()),
              ),
              SettingsLinkRow(
                key: const ValueKey('background-pick-color'),
                icon: AppIcons.themeColor,
                title: i18n('custom_background_color'),
                valueWidget: config.kind == 'color' ? SettingsSwatch(Color(config.color)) : null,
                onTap: _busy
                    ? null
                    : () async {
                        final value = await showColorDialog(
                          context: context,
                          title: i18n('custom_background_color'),
                          current: Color(config.color),
                        );
                        if (value != null && mounted) await _save({'kind': 'color', 'color': value.toARGB32()});
                      },
              ),
            ],
          ),
          SettingsGroup(
            title: i18n('settings_custom_bg_style'),
            children: [
              SettingsLinkRow(
                key: const ValueKey('background-fit'),
                icon: AppIcons.settingsVideoFit,
                title: i18n('custom_background_fit'),
                choice: true,
                value: i18n('custom_background_${config.fit}'),
                onTap: () async {
                  final value = await showChoiceDialog<String>(
                    context: context,
                    title: i18n('custom_background_fit'),
                    options: [
                      for (final v in CustomBackgroundConfig.fits)
                        (value: v, label: i18n('custom_background_$v'), description: null),
                    ],
                    selected: config.fit,
                  );
                  if (value != null && mounted) await _save({'fit': value});
                },
              ),
              SettingsSliderRow(
                key: const ValueKey('background-mask'),
                icon: AppIcons.liquidGlassFrost,
                title: i18n('custom_background_mask'),
                value: mask,
                min: 0,
                max: 1,
                divisions: 20,
                label: '${(mask * 100).round()}%',
                onChanged: (value) => setState(() => _mask = value),
                onChangeEnd: (value) => unawaited(
                  _save({'mask': value}).then((_) {
                    if (mounted) setState(() => _mask = null);
                  }),
                ),
              ),
            ],
          ),
          SettingsGroup(
            children: [
              SettingsRow(
                key: const ValueKey('background-clear'),
                icon: AppIcons.delete,
                title: i18n('custom_background_clear'),
                titleColor: hasCustom ? colors.error : null,
                enabled: !_busy && hasCustom,
                onTap: _busy || !hasCustom ? null : () => unawaited(_confirmClear()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BackgroundPreviewCard extends StatelessWidget {
  const new({required this.config, required this.mask, required this.files});

  final CustomBackgroundConfig config;
  final double mask;
  final CustomBackgroundFiles files;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final colors = Theme.of(context).colorScheme;
    final fit = switch (config.fit) {
      'contain' => BoxFit.contain,
      'fill' => BoxFit.fill,
      _ => BoxFit.cover,
    };
    final imageFuture = config.kind == 'image' && config.file.isNotEmpty ? files.resolve(config.file) : null;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.xs),
      child: ClipRRect(
        key: const ValueKey('background-preview'),
        borderRadius: AppRadii.card,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: config.kind == 'color' ? Color(config.color) : tokens.surface2,
            borderRadius: AppRadii.card,
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 112),
            child: FutureBuilder<File?>(
              future: imageFuture,
              builder: (context, snapshot) {
                final imageFile = snapshot.data;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (imageFile != null)
                            Image.file(imageFile, fit: fit, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                          ColoredBox(color: colors.surface.withValues(alpha: mask)),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppSpacing.lg,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: tokens.surface.withValues(alpha: 0.88),
                                      borderRadius: AppRadii.chip,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(AppIcons.settingsAutoCovers, size: AppIconSizes.sm, color: tokens.brand),
                                          const SizedBox(width: AppSpacing.xs),
                                          Flexible(
                                            child: Text(
                                              i18n('settings_custom_bg_preview'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: context.textStyles.t14.emphasis.copyWith(color: tokens.ink),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: tokens.surface.withValues(alpha: 0.88),
                                  borderRadius: AppRadii.chip,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
                                  child: Text(
                                    '${(mask * 100).round()}%',
                                    style: context.textStyles.t12.tabular.emphasis.copyWith(color: tokens.ink),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: tokens.surface.withValues(alpha: 0.88),
                              borderRadius: AppRadii.chip,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
                              child: Text(
                                i18n('custom_background_${config.fit}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.t12.copyWith(color: tokens.inkSecondary),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
