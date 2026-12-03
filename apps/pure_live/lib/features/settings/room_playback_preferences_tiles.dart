import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';

/// Explicitly clears room overrides, retaining global defaults and other data.
class RoomPlaybackPreferencesClearTile extends ConsumerStatefulWidget {
  /// Creates the settings row for the catalog entry.
  const new({required this.entry, super.key});

  /// The catalog's translated title and description.
  final SettingsEntry entry;

  @override
  ConsumerState<RoomPlaybackPreferencesClearTile> createState() => _RoomPlaybackPreferencesClearTileState();
}

class _RoomPlaybackPreferencesClearTileState extends ConsumerState<RoomPlaybackPreferencesClearTile> {
  bool _busy = false;

  Future<void> _clear() async {
    if (_busy) return;
    final store = ref.read(storeProvider);
    setState(() => _busy = true);
    try {
      final confirmed = await showConfirmDialog(
        context: context,
        title: i18n('playback_reset_all_rooms'),
        message: i18n('playback_reset_all_rooms_hint'),
        confirmLabel: i18n('clear'),
        destructive: true,
      );
      if (!confirmed || !mounted) return;
      await store.playbackPreferences.clear();
      if (mounted) AppNavigator.toast(i18n('playback_room_preferences_cleared'));
    } on Object {
      if (mounted) AppNavigator.toast(i18n('playback_room_preferences_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = watchSetting(ref, Settings.roomPlaybackPreferences);
    return SettingActionTile(
      entry: widget.entry,
      icon: AppIcons.clearHistory,
      destructive: true,
      busy: _busy,
      onTap: _busy || values.isEmpty ? null : () => unawaited(_clear()),
    );
  }
}
