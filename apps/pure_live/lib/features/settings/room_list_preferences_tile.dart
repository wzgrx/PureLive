import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_list_projection.dart';
import 'package:pure_live/shared/rooms/room_switch_preferences_dialog.dart';
import 'package:pure_live/tv/tv_theme.dart';

/// The same local preference editor in ordinary and TV settings.
class RoomSwitchPreferencesTile extends ConsumerStatefulWidget {
  /// Builds the existing catalogue row.
  const new({required this.entry, super.key});

  /// Search and settings-row metadata.
  final SettingsEntry entry;
  @override
  ConsumerState<RoomSwitchPreferencesTile> createState() => _RoomSwitchPreferencesTileState();
}

class _RoomSwitchPreferencesTileState extends ConsumerState<RoomSwitchPreferencesTile> {
  bool _busy = false;
  Future<void> _open() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await showRoomSwitchPreferences(
        context,
        store: ref.read(storeProvider),
        nativeTv: context.dependOnInheritedWidgetOfExactType<TvTheme>() != null,
      );
    } on Object {
      if (mounted) AppNavigator.toast(i18n('room_list_changed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _summary(RoomSwitchPreference value) => value.isEmpty
      ? i18n('room_switch_preference_none')
      : '${i18n('room_switch_preference_keywords')} ${value.keywords.length}, '
            '${i18n('room_switch_preference_tags')} ${value.tagIds.length}'
            '${value.specialFirst ? ', ${i18n('room_list_special')}' : ''}';
  @override
  Widget build(BuildContext context) {
    final value = ref.watch(roomListPreferencesProvider).value ?? const RoomListPreferencesSnapshot();
    return SettingActionTile(
      entry: widget.entry,
      icon: AppIcons.switchRoom,
      subtitle:
          '${i18n('room_switch_preference_primary')} ${_summary(value.primary)}\n'
          '${i18n('room_switch_preference_secondary')} ${_summary(value.secondary)}',
      onTap: _busy ? null : () => unawaited(_open()),
    );
  }
}
