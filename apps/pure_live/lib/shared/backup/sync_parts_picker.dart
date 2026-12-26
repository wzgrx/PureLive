import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

/// Visual cluster of [SyncPart] items inside [SyncPartsPicker] (v6.0 `ST-245`).
enum SyncPartGroup {
  /// App settings, WebDAV servers, and platform accounts.
  system('sync_parts_group_system'),

  /// Core follows, areas, tags, history, and blocklists.
  core('sync_parts_group_core'),

  /// Room notes, associations, marked users, queue, schedules, and local events.
  roomTools('sync_parts_group_room_tools');

  new(this.labelKey);

  /// Translation key for the cluster heading.
  final String labelKey;
}

/// Maps each [SyncPart] into one of the three [SyncPartGroup] clusters.
SyncPartGroup syncPartGroupOf(SyncPart part) => switch (part) {
  SyncPart.follows ||
  SyncPart.areas ||
  SyncPart.tags ||
  SyncPart.history ||
  SyncPart.keywords ||
  SyncPart.users => SyncPartGroup.core,
  SyncPart.roomNotes ||
  SyncPart.roomAssociations ||
  SyncPart.markedUsers ||
  SyncPart.savedQueue ||
  SyncPart.roomSchedules ||
  SyncPart.roomLiveOpen ||
  SyncPart.localEvents => SyncPartGroup.roomTools,
  SyncPart.settings || SyncPart.webdav || SyncPart.accounts => SyncPartGroup.system,
};

/// One selectable entry displayed by [SyncPartsPicker].
typedef SyncPartOption = ({SyncPart part, String label});

/// Shared grouped 16-part [SyncPart] picker reused by both local/WebDAV
/// restore preview dialogs and LAN device sync (`ST-243`, `ST-245`, `ST-264`).
class SyncPartsPicker extends StatelessWidget {
  /// Creates the grouped picker.
  const new({
    required this.options,
    required this.selected,
    required this.onToggle,
    required this.onToggleAll,
    required this.allKey,
    required this.itemKey,
    this.locked = false,
    this.labelColor,
    this.dense = false,
    super.key,
  });

  /// Parts offered in this picker, each with its contextual display label.
  final List<SyncPartOption> options;

  /// Currently checked parts.
  final Set<SyncPart> selected;

  /// Toggles one part.
  final ValueChanged<SyncPart> onToggle;

  /// Toggles all parts on or off.
  final VoidCallback onToggleAll;

  /// Widget key for the "select all" checkbox row.
  final Key allKey;

  /// Builds the widget key for an individual [SyncPart] checkbox row.
  final Key Function(SyncPart part) itemKey;

  /// Whether every checkbox is locked (legacy 3.x device sync).
  final bool locked;

  /// Optional colour override for item labels (e.g. primary highlight in preview).
  final Color? labelColor;

  /// Compact 32 px row height (restore preview) vs 48 px interactive height.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final styles = context.textStyles;
    final colors = Theme.of(context).colorScheme;
    final allSelected = selected.length == options.length;
    final noneSelected = selected.isEmpty;

    final grouped = <SyncPartGroup, List<SyncPartOption>>{};
    for (final option in options) {
      grouped.putIfAbsent(syncPartGroupOf(option.part), () => []).add(option);
    }
    final showGroupHeaders = grouped.length > 1;
    final minHeight = dense ? 32.0 : kMinInteractiveDimension;

    Widget checkboxRow({
      required Key key,
      required String label,
      required bool? value,
      required VoidCallback? onTap,
      bool tristate = false,
      TextStyle? textStyle,
    }) => InkWell(
      key: key,
      borderRadius: AppRadii.sm,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Row(
          children: [
            SizedBox(
              width: dense ? 30 : 36,
              height: dense ? 32 : 40,
              child: Center(
                child: Checkbox(
                  value: value,
                  tristate: tristate,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: onTap == null ? null : (_) => onTap(),
                ),
              ),
            ),
            SizedBox(width: dense ? 2 : AppSpacing.xxs),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(label, style: textStyle),
              ),
            ),
          ],
        ),
      ),
    );

    final itemStyle = (dense ? styles.t13 : styles.t14).copyWith(color: labelColor);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (options.length > 1 && !locked)
          checkboxRow(
            key: allKey,
            label: i18n('remote_sync_parts_all'),
            value: allSelected ? true : (noneSelected ? false : null),
            tristate: true,
            textStyle: styles.t14SemiBold,
            onTap: onToggleAll,
          ),
        for (final group in SyncPartGroup.values)
          if (grouped[group] case final entries? when entries.isNotEmpty) ...[
            if (showGroupHeaders)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xs, AppSpacing.xs, AppSpacing.xs, 2),
                child: Text(
                  i18n(group.labelKey),
                  key: ValueKey('sync-part-group-${group.name}'),
                  style: styles.t12.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600),
                ),
              ),
            for (final entry in entries)
              checkboxRow(
                key: itemKey(entry.part),
                label: entry.label,
                value: selected.contains(entry.part),
                textStyle: itemStyle,
                onTap: locked ? null : () => onToggle(entry.part),
              ),
          ],
      ],
    );
  }
}
