import 'dart:developer';

import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';
import 'package:pure_live/shared/backup/sync_parts_picker.dart';

/// Where a backup file comes from, in words.
String backupSourceText(RestorePreview preview) {
  if (preview.followsOnlyFile) return i18n('backup_source_follows');
  return switch (preview.version) {
    null => i18n('backup_source_flat'),
    final version when version < 4 => i18n('backup_source_v3', args: {'version': '$version'}),
    _ => i18n('backup_source_v4'),
  };
}

/// One line of the preview: `关注的直播间：12 → 15（新增 4，移除 1）` for 合并
/// (a union: 12 → 13 with 新增 1), `12 → 15（新增 4，移除 1）` for 覆盖.
String restorePartText(RestorePart part, RestoreMode mode) {
  final effective = part.union ? mode : RestoreMode.replace;
  final after = effective == RestoreMode.merge ? part.merged : part.incoming;
  final counts = i18n('backup_preview_count', args: {'current': '${part.current}', 'incoming': '$after'});
  final added = i18n('backup_preview_added', args: {'added': '${part.added}'});
  final updated = effective == RestoreMode.merge ? part.updatesWhenMerged : part.updated;
  final detail = part.unchangedIn(mode)
      ? i18n('backup_preview_same')
      : switch (effective) {
          RestoreMode.merge => added,
          RestoreMode.replace => i18n(
            'backup_preview_diff',
            args: {'added': '${part.added}', 'removed': '${part.removed}'},
          ),
        };
  return i18n(
    'backup_preview_part',
    args: {
      'part': i18n(part.kind.labelKey),
      'counts': counts,
      'detail': updated > 0 ? '$detail · ${i18n('backup_preview_updated', args: {'count': '$updated'})}' : detail,
    },
  );
}

/// The preview's confirmed choice survives a cancelled replacement or failed
/// write. Before a choice, `parts` is empty. Only flat 3.x files use `null`.
typedef RestorePreviewOutcome = ({bool restored, RestorePreview? preview, RestoreMode? mode, Set<SyncPart>? parts});

/// Shows what restoring [fileName] changes and asks to go on. The parts the
/// file holds go in a ticked box each (as Obtainium's import sheet ticks its
/// settings and apps), so a restore can leave a part out; [partsInFile] is
/// [restorePartsIn] of the file (empty for a flat 3.x file, which goes whole
/// and gets no boxes). Null when the user cancelled, otherwise the parts to
/// restore.
Future<({Set<SyncPart> parts, RestoreMode mode})?> confirmRestore(
  BuildContext context, {
  required String fileName,
  required RestorePreview preview,
  required List<SyncPart> partsInFile,
}) {
  final flat = preview.version == null;
  final ticked = {...partsInFile};
  var mode = RestoreMode.merge;
  return showAppDialog<({Set<SyncPart> parts, RestoreMode mode})>(
    context: context,
    builder: (dialogContext) {
      final styles = dialogContext.textStyles;
      final colors = Theme.of(dialogContext).colorScheme;
      final follows = preview.scope == BackupScope.follows;
      Widget line(String text, {Color? color, IconData icon = AppIcons.bullet, double iconSize = 6}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 18,
              height: 20,
              child: Center(
                child: Icon(icon, size: iconSize, color: color ?? colors.primary),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(text, style: styles.t13.copyWith(color: color)),
            ),
          ],
        ),
      );
      // The text of a box: the preview's own line for a part that has one,
      // the count lines for settings and the accounts.
      String textOf(SyncPart part) => switch (part) {
        SyncPart.settings when preview.settingsInFile > 0 => i18n(
          'backup_preview_settings',
          args: {'count': '${preview.settingsInFile}', 'changed': '${preview.settingsChanged}'},
        ),
        // A data-only file keeps this section for the search words, the
        // IPTV playlists and the multi-view: name it plainly.
        SyncPart.settings => i18n('remote_sync_part_settings'),
        SyncPart.accounts => i18n('backup_preview_accounts', args: {'count': '${preview.accounts}'}),
        final part => switch (preview.parts.where((line) => line.kind == part.kind).firstOrNull) {
          final line? => restorePartText(line, mode),
          null => i18n(part.labelKey),
        },
      };
      return StatefulBuilder(
        builder: (dialogContext, setState) {
          final none = !flat && ticked.isEmpty;
          final all = ticked.length == partsInFile.length;
          final settings = !follows && (flat || ticked.contains(SyncPart.settings));
          final warnings = mode == RestoreMode.replace
              ? _alertWarnings(preview, flat ? null : ticked)
              : const <String>[];
          void confirm() => Navigator.pop(dialogContext, (parts: Set<SyncPart>.unmodifiable(ticked), mode: mode));
          void toggle(SyncPart part) => setState(() => ticked.contains(part) ? ticked.remove(part) : ticked.add(part));
          void toggleAll() => setState(() {
            if (all) {
              ticked.clear();
            } else {
              ticked.addAll(partsInFile);
            }
          });
          return AppDialog(
            title: i18n(follows ? 'recover_favorite_backup' : 'recover_backup'),
            onEnter: none ? null : confirm,
            content: Column(
              key: const ValueKey('backup-preview'),
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(fileName, style: styles.t14SemiBold, maxLines: 3, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(backupSourceText(preview), style: styles.t12Muted),
                if (preview.followsOnlyFile)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(i18n('backup_preview_follows_file'), style: styles.t13Primary),
                  ),
                const SizedBox(height: 12),
                Text(i18n('backup_restore_mode'), style: styles.t13SemiBold),
                const SizedBox(height: 4),
                SegmentedButton<RestoreMode>(
                  key: const ValueKey('backup-restore-mode'),
                  segments: [
                    for (final choice in RestoreMode.values)
                      ButtonSegment(value: choice, label: Text(i18n(choice.labelKey))),
                  ],
                  selected: {mode},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) => setState(() => mode = selection.single),
                ),
                const SizedBox(height: 4),
                Text(
                  i18n(mode.descriptionKey),
                  key: const ValueKey('backup-restore-mode-desc'),
                  style: styles.t12Muted,
                ),
                if (mode == RestoreMode.replace)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      i18n('backup_restore_mode_replace_warning'),
                      key: const ValueKey('backup-restore-mode-warning'),
                      style: styles.t12.copyWith(color: colors.error),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(i18n('backup_preview_title'), style: styles.t13SemiBold),
                const SizedBox(height: 4),
                if (flat && preview.settingsInFile > 0)
                  line(
                    i18n(
                      'backup_preview_settings',
                      args: {'count': '${preview.settingsInFile}', 'changed': '${preview.settingsChanged}'},
                    ),
                  )
                else if (flat && preview.contents == BackupContents.data)
                  line(
                    i18n('backup_preview_no_settings'),
                    color: colors.onSurfaceVariant,
                    icon: AppIcons.selected,
                    iconSize: 14,
                  ),
                if (partsInFile.isNotEmpty)
                  SyncPartsPicker(
                    options: [for (final part in partsInFile) (part: part, label: textOf(part))],
                    selected: ticked,
                    onToggle: toggle,
                    onToggleAll: toggleAll,
                    allKey: const ValueKey('backup-part-all'),
                    itemKey: (part) => ValueKey('backup-part-${part.name}'),
                    labelColor: colors.primary,
                    dense: true,
                  ),
                for (final part in preview.parts)
                  if (flat || (settings && SyncPart.of(part.kind) == null)) line(restorePartText(part, mode)),
                if (flat && preview.accounts > 0)
                  line(i18n('backup_preview_accounts', args: {'count': '${preview.accounts}'})),
                if (preview.kept.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  line(
                    i18n(
                      'backup_preview_kept',
                      args: {
                        'parts': [for (final kind in preview.kept) i18n(kind.labelKey)].join('、'),
                      },
                    ),
                    color: colors.onSurfaceVariant,
                    icon: AppIcons.selected,
                    iconSize: 14,
                  ),
                ],
                if (follows)
                  line(
                    i18n('webdav_favorites_unchanged_hint'),
                    color: colors.onSurfaceVariant,
                    icon: AppIcons.selected,
                    iconSize: 14,
                  ),
                if (mode == RestoreMode.merge && settings && preview.preservesLiveAlertsOnMerge)
                  line(
                    i18n('backup_preview_live_alert_preserved'),
                    color: colors.onSurfaceVariant,
                    icon: AppIcons.selected,
                    iconSize: 14,
                  ),
                for (final warning in warnings)
                  line(warning, color: colors.error, icon: AppIcons.warning, iconSize: 14),
                if (preview.skipped > 0)
                  line(
                    i18n('backup_preview_skipped', args: {'count': '${preview.skipped}'}),
                    color: colors.error,
                    icon: AppIcons.warning,
                    iconSize: 14,
                  ),
                if (warnings.isEmpty && !none && !preview.changesIn(mode, selected: flat ? null : ticked))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(i18n('backup_preview_nothing'), style: styles.t13Muted),
                  ),
                const SizedBox(height: 8),
                if (mode == RestoreMode.replace) Text(i18n('backup_preview_warning'), style: styles.t12Muted),
              ],
            ),
            actions: [
              DialogCancelButton(onPressed: () => Navigator.pop(dialogContext)),
              DialogActionButton(
                key: const ValueKey('backup-restore-confirm'),
                label: i18n('backup_restore_now'),
                onPressed: none ? null : confirm,
              ),
            ],
          );
        },
      );
    },
  );
}

List<String> _alertWarnings(RestorePreview preview, Set<SyncPart>? parts) {
  final impact = preview.liveAlertImpactFor(parts);
  return [
    if (impact.removed > 0) i18n('backup_replace_live_alert_pruned', args: {'count': '${impact.removed}'}),
    if (impact.pauses) i18n('backup_replace_live_alert_paused'),
  ];
}

Future<bool> _confirmReplaceRestore(
  BuildContext context, {
  required RestorePreview preview,
  required Set<SyncPart>? parts,
}) {
  final lines = <String>[
    if (preview.scope == BackupScope.follows) ...[
      i18n(RestoreMode.replace.descriptionKey),
      i18n('webdav_favorites_unchanged_hint'),
    ] else
      i18n('backup_replace_confirm_message'),
    ..._alertWarnings(preview, parts),
  ];
  return showAppConfirmDialog(
    context: context,
    title: i18n('backup_replace_confirm_title'),
    message: lines.join('\n'),
    confirmLabel: i18n('backup_restore_mode_replace'),
    cancelLabel: i18n('cancel'),
    danger: true,
    confirmKey: const ValueKey('backup-replace-confirm'),
  );
}

/// The restore flow of both pages: [read] the file, show what it changes,
/// restore after the user agrees, say how it went. [readFailedKey] is the
/// message when the file cannot be read (a local file, a download). True
/// when something was restored.
Future<bool> restoreWithPreview(
  BuildContext context, {
  required BackupService service,
  required LiveStore store,
  required String fileName,
  required BackupScope scope,
  required Future<Map<String, Object?>> Function() read,
  required String readFailedKey,
}) async => (await restoreWithPreviewResult(
  context,
  service: service,
  store: store,
  fileName: fileName,
  scope: scope,
  read: read,
  readFailedKey: readFailedKey,
)).restored;

/// Same as [restoreWithPreview], also returning the captured preview, chosen
/// mode, and exact selected [SyncPart] set (`null` for flat legacy files).
Future<RestorePreviewOutcome> restoreWithPreviewResult(
  BuildContext context, {
  required BackupService service,
  required LiveStore store,
  required String fileName,
  required BackupScope scope,
  required Future<Map<String, Object?>> Function() read,
  required String readFailedKey,
  bool showSuccessToast = true,
}) async {
  const empty = (restored: false, preview: null, mode: null, parts: <SyncPart>{});
  final Map<String, Object?> json;
  final RestorePreview preview;
  try {
    json = await read();
  } on FormatException {
    AppNavigator.toast(i18n('backup_not_backup'));
    return empty;
  } on Object catch (error, stack) {
    log('Reading the backup failed', name: 'Backup', error: error, stackTrace: stack);
    AppNavigator.toast(i18n(readFailedKey));
    return empty;
  }
  try {
    BackupService.checkVersion(json);
  } on FormatException {
    AppNavigator.toast(i18n('backup_newer_version', args: {'version': '${json['backupVersion']}'}));
    return empty;
  }
  try {
    preview = await previewRestore(store, json, scope);
  } on FormatException {
    AppNavigator.toast(i18n(scope == BackupScope.follows ? 'backup_no_follows' : 'backup_not_backup'));
    return empty;
  }
  if (!context.mounted) return empty;
  final parts = restorePartsIn(json)
      .where((part) => preview.scope != BackupScope.follows || part == SyncPart.follows || part == SyncPart.areas)
      .toList();
  final choice = await confirmRestore(context, fileName: fileName, preview: preview, partsInFile: parts);
  if (choice == null) return empty;
  final selectedParts = syncPartsSplittable(json) ? choice.parts : null;
  final skipped = (restored: false, preview: preview, mode: choice.mode, parts: selectedParts);
  if (!context.mounted) return skipped;
  if (choice.mode == RestoreMode.replace) {
    final sure = await _confirmReplaceRestore(context, preview: preview, parts: selectedParts);
    if (!sure || !context.mounted) return skipped;
  }
  final follows = preview.scope == BackupScope.follows;
  try {
    await restoreBackup(
      service,
      store,
      json,
      preview.scope,
      parts: selectedParts,
      mode: choice.mode,
      expectedFingerprint: preview.fingerprint,
    );
  } on RestoreStaleException {
    AppNavigator.toast(i18n('backup_restore_stale'));
    return skipped;
    // BackupService signals a restore already running with a StateError.
    // ignore: avoid_catching_errors
  } on StateError {
    AppNavigator.toast(i18n('backup_restore_busy'));
    return skipped;
  } on Object catch (error, stack) {
    log('Restoring the backup failed', name: 'Backup', error: error, stackTrace: stack);
    AppNavigator.toast(i18n(follows ? 'recover_favorite_backup_failed' : 'recover_backup_failed'));
    return skipped;
  }
  if (showSuccessToast) {
    AppNavigator.toast(i18n(follows ? 'recover_favorite_backup_success' : 'recover_backup_success'));
  }
  return (restored: true, preview: preview, mode: choice.mode, parts: selectedParts);
}
