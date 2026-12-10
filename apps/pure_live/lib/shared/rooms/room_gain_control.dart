import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_gain.dart';

/// Shared signed-gain controls for a room and a multi-view cell.
class RoomGainControl extends StatefulWidget {
  /// Creates the persistent controls.
  const new({required this.settings, required this.room, this.showTitle = true, this.showReset = true, super.key});

  /// Settings of this installation.
  final SettingsStore settings;

  /// Stable platform and room identity.
  final LiveRoom room;

  /// Whether to draw the section title above the description (disabled inside
  /// [showRoomGainDialog], whose [AppDialog] already owns the title).
  final bool showTitle;

  /// Whether to draw the inline reset button below the slider (disabled when
  /// the hosting dialog puts reset in its footer).
  final bool showReset;

  @override
  State<RoomGainControl> createState() => _RoomGainControlState();
}

class _RoomGainControlState extends State<RoomGainControl> {
  double? _dragging;

  @override
  Widget build(BuildContext context) => StreamBuilder<Object?>(
    stream: widget.settings.watch(Settings.roomVolumeGains),
    builder: (context, _) => StreamBuilder<int>(
      stream: widget.settings.watch(Settings.volumeBoostDb),
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final gain = _dragging ?? RoomGain.effective(widget.settings, widget.room).toDouble();
        final rounded = gain.round();
        final label = '${rounded > 0 ? '+' : ''}$rounded dB';
        final pill = DecoratedBox(
          decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.14), borderRadius: AppRadii.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              label,
              key: const ValueKey('room-gain-value'),
              style: theme.textTheme.bodyMedium?.emphasis.tabular.copyWith(color: scheme.primary),
            ),
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.showTitle) ...[
                        Text(i18n('room_gain'), style: theme.textTheme.titleMedium?.emphasis),
                        const SizedBox(height: AppSpacing.xxs),
                      ],
                      Text(
                        i18n('room_gain_desc'),
                        style: (widget.showTitle ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)?.regular
                            .copyWith(color: scheme.onSurfaceVariant, height: 1.45),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                pill,
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: scheme.primary,
                inactiveTrackColor: scheme.primary.withValues(alpha: 0.2),
                thumbColor: scheme.primary,
                overlayColor: scheme.primary.withValues(alpha: 0.12),
                thumbShape: const RoundSliderThumbShape(elevation: 0, pressedElevation: 0),
                tickMarkShape: SliderTickMarkShape.noTickMark,
                showValueIndicator: ShowValueIndicator.never,
              ),
              child: Slider(
                key: const ValueKey('room-gain-slider'),
                value: gain.clamp(-12.0, 12.0),
                min: -12,
                max: 12,
                divisions: 24,
                semanticFormatterCallback: (_) => label,
                onChanged: (value) => setState(() => _dragging = value),
                onChangeEnd: (value) async {
                  await RoomGain.save(widget.settings, widget.room, value.round());
                  if (mounted) setState(() => _dragging = null);
                },
              ),
            ),
            if (widget.showReset)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('room-gain-reset'),
                  onPressed: () => unawaited(RoomGain.save(widget.settings, widget.room, null)),
                  child: Text(i18n('room_gain_default')),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// Opens the same controls without rebuilding a player or another cell.
///
/// Inherits Dark Theater automatically when launched from fullscreen video or
/// multi-view bare mode, or forces Dark Theater when [forcedDark] is true.
Future<void> showRoomGainDialog(
  BuildContext context, {
  required SettingsStore settings,
  required LiveRoom room,
  bool forcedDark = false,
}) => showAppDialog<void>(
  context: context,
  forcedDark: forcedDark,
  builder: (_) => AppDialog(
    title: i18n('room_gain'),
    content: RoomGainControl(settings: settings, room: room, showTitle: false, showReset: false),
    leading: TextButton(
      key: const ValueKey('room-gain-reset'),
      onPressed: () => unawaited(RoomGain.save(settings, room, null)),
      child: Text(i18n('room_gain_default')),
    ),
    actions: [DialogCancelButton(label: i18n('close'))],
  ),
);
