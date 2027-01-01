import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_gain.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';

/// Opens the TV per-room audio gain slider dialog for [room].
Future<void> showTvRoomGainDialog(BuildContext context, {required SettingsStore settings, required LiveRoom room}) {
  final initialOverride = RoomGain.overrideOf(settings, room);
  final fallbackDb = settings.get(Settings.volumeBoostDb);
  return showTvDialog<void>(
    context,
    builder: (dialogContext) {
      var currentOverride = initialOverride;
      var currentDb = (initialOverride ?? fallbackDb).clamp(-12, 12);
      return StatefulBuilder(
        builder: (context, setDialogState) {
          final label = currentOverride == null
              ? '${i18n('room_gain_default')} (${currentDb > 0 ? '+' : ''}$currentDb dB)'
              : '${currentDb > 0 ? '+' : ''}$currentDb dB';
          return TvDialog(
            key: const ValueKey('tv-room-gain-dialog'),
            title: i18n('room_gain'),
            subtitle: label,
            size: TvDialogSize.sm,
            actions: [
              TvButton(
                key: const ValueKey('tv-room-gain-reset'),
                label: i18n('room_gain_default'),
                onTap: () {
                  setDialogState(() {
                    currentOverride = null;
                    currentDb = fallbackDb.clamp(-12, 12);
                  });
                  unawaited(RoomGain.save(settings, room, null));
                },
              ),
              TvButton(
                key: const ValueKey('tv-room-gain-close'),
                label: i18n('close'),
                onTap: () => Navigator.pop(dialogContext),
              ),
            ],
            child: Padding(
              padding: EdgeInsets.only(top: TvScale.of(context).px(12)),
              child: TvSliderRow(
                key: const ValueKey('tv-room-gain-slider'),
                id: 'room-gain',
                title: i18n('room_gain'),
                value: currentDb.toDouble(),
                min: -12,
                max: 12,
                step: 1,
                autofocus: true,
                label: '${currentDb > 0 ? '+' : ''}$currentDb dB',
                onChanged: (value) {
                  final db = value.round().clamp(-12, 12);
                  setDialogState(() {
                    currentOverride = db;
                    currentDb = db;
                  });
                  unawaited(RoomGain.save(settings, room, db));
                },
              ),
            ),
          );
        },
      );
    },
  );
}
