import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_cards.dart';

/// Changes the current device's card density without leaving the follows page.
Future<void> showRoomCardSizeDialog(BuildContext context, SettingsStore settings) async {
  final mobile = isPhoneDevice;
  final setting = mobile ? Settings.roomCardMobileSize : Settings.roomCardSize;
  final selected = await showAppOptionDialog<RoomCardSize>(
    context: context,
    key: const ValueKey('room-card-density-dialog'),
    title: i18n('room_card_size'),
    selected: RoomCardSize.of(settings.get(setting)),
    options: [
      for (final size in mobile ? [RoomCardSize.standard, RoomCardSize.large] : RoomCardSize.values)
        AppDialogOption(
          value: size,
          key: ValueKey('room-card-density-${size.storageKey}'),
          label: i18n('room_card_size_${size.storageKey}'),
        ),
    ],
  );
  if (selected == null) return;
  try {
    await settings.set(setting, selected.storageKey);
  } on Object {
    AppNavigator.toast(i18n('room_card_size_save_failed'));
  }
}
