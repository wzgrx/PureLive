import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/auto_room_fallback.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Short visible summary; endpoint data and implementation details stay private.
String autoRoomFallbackLabel(AutoRoomFallback source) => switch (source.mode) {
  AutoRoomFallbackMode.stop => i18n('auto_switch_fallback_stop'),
  AutoRoomFallbackMode.queue => i18n('room_switch_saved'),
  AutoRoomFallbackMode.popular => '${platformName(source.platform)} · ${i18n('auto_switch_fallback_popular_short')}',
  AutoRoomFallbackMode.category => '${platformName(source.platform)} · ${source.area!.areaName}',
};

/// Phone/desktop options automatically use the native TV presenter when wrapped
/// by the existing settings style. No write happens until every step confirms.
Future<AutoRoomFallback?> chooseAutoRoomFallback(
  BuildContext context, {
  required LiveStore store,
  required SiteRegistry sites,
  ValueChanged<bool>? loadingChanged,
}) async {
  final owner = ModalRoute.of(context);
  bool active() => context.mounted && (owner?.isCurrent ?? true);
  final current = AutoRoomFallback.fromJson(store.settings.get(Settings.autoSwitchFallback));
  final mode = await showAppOptionDialog<AutoRoomFallbackMode>(
    context: context,
    title: i18n('auto_switch_fallback_title'),
    message: i18n('auto_switch_fallback_hint'),
    selected: current.mode,
    options: [
      for (final mode in AutoRoomFallbackMode.values)
        AppDialogOption(
          value: mode,
          label: i18n(switch (mode) {
            AutoRoomFallbackMode.stop => 'auto_switch_fallback_stop',
            AutoRoomFallbackMode.queue => 'room_switch_saved',
            AutoRoomFallbackMode.popular => 'auto_switch_fallback_popular',
            AutoRoomFallbackMode.category => 'auto_switch_fallback_category',
          }),
        ),
    ],
  );
  if (!context.mounted || !active() || mode == null) return null;
  if (mode == AutoRoomFallbackMode.stop || mode == AutoRoomFallbackMode.queue) return AutoRoomFallback(mode: mode);
  try {
    if (mode == AutoRoomFallbackMode.category) {
      final saved = [
        for (final area in await store.followAreas.all())
          if (sites.maybeOf(area.platform) != null) area,
      ];
      if (!context.mounted || !active()) return null;
      if (saved.isNotEmpty) {
        final source = await showAppOptionDialog<bool>(
          context: context,
          title: i18n('auto_switch_fallback_category'),
          options: [
            AppDialogOption(value: true, label: i18n('favorite_areas')),
            AppDialogOption(value: false, label: i18n('auto_switch_fallback_browse_categories')),
          ],
        );
        if (!context.mounted || !active() || source == null) return null;
        if (source) {
          final area = await showAppOptionDialog<LiveArea>(
            context: context,
            title: i18n('auto_switch_fallback_category'),
            options: [
              for (final area in saved)
                AppDialogOption(value: area, label: '${platformName(area.platform)} · ${area.areaName}'),
            ],
          );
          return area == null ? null : AutoRoomFallback(mode: mode, platform: area.platform, area: area);
        }
      }
    }
    final ids = sites.availableIds(store.settings.get(Settings.hotAreasList));
    final platform = await showAppOptionDialog<String>(
      context: context,
      title: i18n('auto_switch_fallback_platform'),
      selected: current.platform,
      options: [
        for (final id in (ids.isEmpty ? sites.ids : ids))
          if (id != SiteIds.iptv) AppDialogOption(value: id, label: platformName(id)),
      ],
    );
    if (!context.mounted || !active() || platform == null) return null;
    if (mode == AutoRoomFallbackMode.popular) return AutoRoomFallback(mode: mode, platform: platform);
    final List<LiveCategory> categories;
    loadingChanged?.call(true);
    try {
      categories = (await sites.of(platform).getCategories(1, 100).timeout(const Duration(seconds: 10)))
          .where((c) => c.children.isNotEmpty)
          .toList();
    } finally {
      loadingChanged?.call(false);
    }

    if (!context.mounted || !active()) return null;
    if (categories.isEmpty) {
      AppNavigator.toast(i18n('auto_switch_fallback_no_categories'));
      return null;
    }
    final category = await showAppOptionDialog<LiveCategory>(
      context: context,
      title: i18n('auto_switch_fallback_category'),
      options: [for (final category in categories) AppDialogOption(value: category, label: category.name)],
    );
    if (!context.mounted || !active() || category == null) return null;
    final area = await showAppOptionDialog<LiveArea>(
      context: context,
      title: category.name,
      options: [for (final area in category.children) AppDialogOption(value: area, label: area.areaName)],
    );
    return area == null
        ? null
        : AutoRoomFallback(
            mode: mode,
            platform: platform,
            area: LiveArea.fromJson({...area.toJson(), 'platform': platform}),
          );
  } on Object {
    if (active()) AppNavigator.toast(i18n('auto_switch_fallback_load_failed'));
    return null;
  }
}
