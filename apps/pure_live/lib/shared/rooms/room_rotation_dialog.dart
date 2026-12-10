import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/timed_room_rotation.dart';

/// User choices shared by the ordinary room and TV viewing queue.
typedef RoomRotationOptions = ({Duration interval, RoomRotationOrder order});

/// Asks for a time and order without starting playback behind the dialog.
Future<RoomRotationOptions?> showRoomRotationOptions(BuildContext context, {SettingsStore? settings}) {
  var seconds = '${settings?.get(Settings.roomRotationSeconds) ?? 60}';
  var order = RoomRotationOrder.values.firstWhere(
    (v) => v.name == settings?.get(Settings.roomRotationOrder),
    orElse: () => RoomRotationOrder.ordered,
  );
  var invalid = false;
  return showAppDialog<RoomRotationOptions>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setLocal) {
        void submit() {
          final value = int.tryParse(seconds.trim());
          if (value == null || value < 5 || value > 86400) {
            setLocal(() => invalid = true);
            return;
          }
          Navigator.pop(context, (interval: Duration(seconds: value), order: order));
        }

        return AppModalDialog(
          title: i18n('room_rotation_start'),
          autofocus: false,
          onEnter: submit,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final mode in RoomRotationOrder.values)
                    AppChip(
                      label: i18n(mode == RoomRotationOrder.ordered ? 'room_rotation_ordered' : 'room_rotation_random'),
                      selected: order == mode,
                      onSelected: () => setLocal(() => order = mode),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                key: const ValueKey('room-rotation-seconds'),
                initialValue: seconds,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => submit(),
                decoration: dialogFieldDecoration(
                  context,
                  label: i18n('room_rotation_interval'),
                  error: invalid ? i18n('room_rotation_interval_invalid') : null,
                ),
                onChanged: (value) {
                  seconds = value;
                  if (invalid) setLocal(() => invalid = false);
                },
              ),
            ],
          ),
          actions: [
            const DialogCancelButton(),
            DialogActionButton(
              key: const ValueKey('room-rotation-confirm'),
              label: i18n('room_rotation_start'),
              onPressed: submit,
            ),
          ],
        );
      },
    ),
  );
}

/// Saves preferences only; reopening the app never restarts a rotation.
Future<void> saveRoomRotationOptions(SettingsStore settings, RoomRotationOptions options) async {
  try {
    await settings.setAll({
      Settings.roomRotationSeconds: options.interval.inSeconds,
      Settings.roomRotationOrder: options.order.name,
    });
  } on Object {
    AppNavigator.toast(i18n('room_rotation_save_failed'));
  }
}
