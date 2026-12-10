import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pure_live/app/downloads.dart';
import 'package:pure_live/app/fonts.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/features/settings/settings_tiles.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';

/// The document picked by the platform adapter; imports copy its bytes locally.
typedef LocalFontSelection = ({File file, String name});

/// The native document picker, replaceable by deterministic widget tests.
final localFontPickerProvider = Provider<Future<LocalFontSelection?> Function()>(
  (ref) =>
      () async => null,
);

/// Font Manager page (Wave 3 ST-044, Sheet 19): search/filter across local &
/// cloud fonts, live CJK specimen preview on every card, clean checkmark active
/// state (zero raw Radio/Chip), empty card for local fonts, and unified 12px
/// action buttons.
class FontManagerPage extends ConsumerStatefulWidget {
  /// Creates the page; [danmaku] manages the danmaku font.
  const new({this.danmaku = false, super.key});

  /// Whether the danmaku font is managed.
  final bool danmaku;

  @override
  ConsumerState<FontManagerPage> createState() => _FontManagerPageState();
}

class _FontManagerPageState extends ConsumerState<FontManagerPage> {
  late final FontLibrary _library = ref.read(fontLibraryProvider);
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';
  List<FontFamily>? _families;
  String? _busy;
  (int, int)? _progress;
  CancelToken? _cancel;

  StringSetting get _name => widget.danmaku ? Settings.danmakuFontFamilyName : Settings.fontFamilyName;

  StringSetting get _file => widget.danmaku ? Settings.danmakuFontFamilyFileName : Settings.fontFamilyFileName;

  SettingsStore get _settings => ref.read(storeProvider).settings;

  @override
  void initState() {
    super.initState();
    _library.addListener(_changed);
    _search.addListener(() {
      final next = _search.text.trim().toLowerCase();
      if (next != _query && mounted) setState(() => _query = next);
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _library.removeListener(_changed);
    _cancel?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) unawaited(_load());
  }

  bool _matches(FontFamily family) {
    if (_query.isEmpty) return true;
    return family.name.toLowerCase().contains(_query) ||
        family.id.toLowerCase().contains(_query) ||
        family.description.toLowerCase().contains(_query) ||
        family.license.toLowerCase().contains(_query);
  }

  Future<void> _import() async {
    if (_busy != null) return;
    setState(() {
      _busy = '@import';
      _progress = null;
    });
    try {
      final selected = await ref.read(localFontPickerProvider)();
      if (selected == null || !mounted) return;
      final result = await _library.importLocal(selected.file, fileName: selected.name);
      await _load();
      if (mounted) {
        AppNavigator.toast(
          i18n(result.duplicate ? 'font_import_existing' : 'font_import_done', args: {'name': result.family.name}),
        );
      }
    } on FontImportException catch (error) {
      if (mounted) {
        AppNavigator.toast(
          i18n(switch (error.failure) {
            FontImportFailure.unsupported => 'font_import_unsupported',
            FontImportFailure.tooLarge => 'font_import_too_large',
            FontImportFailure.invalid => 'font_import_invalid',
            FontImportFailure.damagedExisting => 'font_import_damaged',
            FontImportFailure.tooMany => 'font_import_limit',
            FontImportFailure.io => 'font_import_failed',
          }),
        );
      }
    } on Object {
      if (mounted) AppNavigator.toast(i18n('font_import_failed'));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _load() async {
    final families = await _library.families();
    if (mounted) setState(() => _families = families);
  }

  Future<void> _useSystem() async {
    await _settings.reset(_name);
    await _settings.reset(_file);
    AppNavigator.toast(i18n('font_reset_default'));
  }

  Future<void> _apply(FontFamily family) async {
    var fileName = '';
    final files = _library.filesOf(family.id);
    if (files.length > 1) {
      final picked = await _pickWeight(family, files);
      if (picked == null) return;
      fileName = picked;
    }
    if (!await _library.load(family.id, fileName: fileName)) {
      AppNavigator.toast(i18n('font_not_downloaded_or_corrupted'));
      return;
    }
    await _settings.set(_name, family.id);
    await _settings.set(_file, fileName);
    AppNavigator.toast(
      fileName.isEmpty
          ? i18n('font_toast_global', args: {'name': family.name})
          : i18n(
              'font_toast_exclusive',
              args: {'name': family.name, 'subName': p.basenameWithoutExtension(fileName).split('-').last},
            ),
    );
  }

  Future<void> _download(FontFamily family) async {
    if (_busy != null) return;
    final cancel = CancelToken();
    setState(() {
      _busy = family.id;
      _progress = (0, family.files.length);
      _cancel = cancel;
    });
    try {
      await _library.download(
        family,
        cancel: cancel,
        onProgress: (done, total) {
          if (mounted) setState(() => _progress = (done, total));
        },
      );
      if (mounted) await _apply(family);
    } on DownloadException catch (error) {
      if (error.reason != DownloadFailure.cancelled) AppNavigator.toast(i18n('font_load_failed'));
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _progress = null;
          _cancel = null;
        });
      }
    }
  }

  Future<void> _delete(FontFamily family) async {
    final size = _library.sizeOf(family.id);
    final confirmed = await showConfirmDialog(
      context: context,
      title: i18n('settings_font_delete_title'),
      message: i18n(
        family.local ? 'font_local_delete_message' : 'settings_font_delete_message',
        args: {
          'name': family.name,
          'count': '${_library.filesOf(family.id).length}',
          'size': size == null ? '' : formatBytes(size),
        },
      ),
      confirmLabel: i18n('delete'),
      destructive: true,
    );
    if (!confirmed) return;
    if (!await _library.delete(family.id, _settings)) {
      AppNavigator.toast(i18n('font_delete_failed'));
    } else {
      await _load();
    }
  }

  Future<void> _openFolder([String? id]) async {
    final folder = id == null ? _library.root : _library.folderOf(id);
    var opened = false;
    try {
      await folder.create(recursive: true);
      opened = await AppNavigator.openFile(folder.path);
    } on Object {
      opened = false;
    }
    if (!opened) AppNavigator.toast(i18n('open_font_dir_failed'));
  }

  Future<String?> _pickWeight(FontFamily family, List<File> files) {
    final active = _settings.get(_name) == family.id;
    return showChoiceDialog<String>(
      context: context,
      title: i18n('font_selector_title', args: {'name': family.name}),
      hint: i18n('font_selector_subtitle'),
      selected: active ? _settings.get(_file) : '',
      options: [
        (value: '', label: i18n('font_auto_weight'), description: i18n('font_auto_weight_desc')),
        for (final file in files)
          (
            value: p.basename(file.path),
            label: i18n('font_lock_weight', args: {'label': p.basenameWithoutExtension(file.path).split('-').last}),
            description: i18n('font_lock_weight_desc'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = watchSetting(ref, _name);
    final isSystem = current.isEmpty || current == _name.defaultValue;
    final families = _families;
    final allLocal = families?.where((family) => family.local).toList();
    final allCloud = families?.where((family) => !family.local).toList();
    final local = allLocal?.where(_matches).toList();
    final cloud = allCloud?.where(_matches).toList();
    final importing = _busy == '@import';
    final importIcon = importing
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(AppIcons.add);
    final systemName = !kIsWeb && Platform.isWindows ? 'Microsoft YaHei' : i18n('font_system_default');
    final colors = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);

    return Scaffold(
      appBar: settingsAppBar(
        context,
        title: i18n(widget.danmaku ? 'change_danmaku_font_family' : 'settings_font'),
        embedded: SettingsPane.of(context),
        actions: [
          if (MediaQuery.textScalerOf(context).scale(14) > 21)
            IconButton(
              key: const ValueKey('font-import'),
              tooltip: i18n('font_import'),
              onPressed: _busy == null ? () => unawaited(_import()) : null,
              icon: importIcon,
            )
          else
            TextButton.icon(
              key: const ValueKey('font-import'),
              onPressed: _busy == null ? () => unawaited(_import()) : null,
              icon: importIcon,
              label: Text(i18n(importing ? 'font_importing' : 'font_import_short')),
            ),
          IconButton(
            key: const ValueKey('font-open-folder-action'),
            tooltip: i18n('recorder_open_folder'),
            onPressed: () => unawaited(_openFolder()),
            icon: const Icon(AppIcons.openFolder),
          ),
        ],
      ),
      body: SettingsPageBody(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.xs),
            child: SettingsSearchField(
              controller: _search,
              focusNode: _searchFocus,
              hint: i18n('settings_font_search_hint'),
              clearTooltip: i18n('clear'),
              fieldKey: const ValueKey('font-search'),
              clearKey: const ValueKey('font-search-clear'),
            ),
          ),
          SettingsGroup(
            first: true,
            title: i18n('settings_font_group_system'),
            children: [
              SettingsRow(
                key: const ValueKey('font-system'),
                icon: AppIcons.systemFont,
                title: systemName,
                subtitle: '${i18n('factory_default_desc')}\n${i18n('settings_font_specimen')}',
                subtitleMaxLines: 2,
                stackTrailing: false,
                enabled: _busy == null,
                trailing: isSystem
                    ? const _ActiveFontBadge(key: ValueKey('font-system-active'))
                    : Icon(AppIcons.choiceOff, size: AppIconSizes.md, color: tokens.inkMuted),
                onTap: isSystem ? null : () => unawaited(_useSystem()),
              ),
            ],
          ),
          SettingsGroup(
            card: false,
            title: i18n('font_local_group', args: {'count': '${allLocal?.length ?? 0}'}),
            children: [
              if (allLocal != null && allLocal.isEmpty)
                SettingsGroup(
                  first: true,
                  children: [
                    SettingsRow(
                      key: const ValueKey('font-local-empty'),
                      icon: AppIcons.openFolder,
                      title: i18n('settings_font_local_empty'),
                      subtitle: i18n('font_import_hint'),
                      subtitleMaxLines: null,
                      onTap: _busy == null ? () => unawaited(_import()) : null,
                    ),
                  ],
                )
              else if (local != null) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    i18n('font_import_hint'),
                    style: context.textStyles.t13.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
                for (final family in local) _FontCard(state: this, family: family, active: family.id == current),
              ],
            ],
          ),
          SettingsGroup(
            card: false,
            title: i18n('settings_font_group_cloud', args: {'count': '${cloud?.length ?? 0}'}),
            children: [
              if (families == null)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator(color: colors.primary)),
                )
              else if (cloud!.isEmpty)
                AppStatusView(
                  type: AppStatusType.empty,
                  icon: AppIcons.search,
                  title: i18n('settings_search_empty'),
                  subtitle: i18n('settings_search_empty_hint'),
                )
              else
                for (final family in cloud) _FontCard(state: this, family: family, active: family.id == current),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveFontBadge extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: AppRadii.chip),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.xxs,
          children: [
            Icon(AppIcons.selected, size: AppIconSizes.sm, color: tokens.brand),
            Text(i18n('settings_font_in_use'), style: context.textStyles.t12.emphasis.copyWith(color: tokens.brand)),
          ],
        ),
      ),
    );
  }
}

class _FontCard extends StatelessWidget {
  const new({required this.state, required this.family, required this.active});

  final _FontManagerPageState state;
  final FontFamily family;
  final bool active;

  Widget _menu(BuildContext context, {required bool locked}) => AppMenuButton<String>(
    buttonKey: ValueKey('font-more-${family.id}'),
    enabled: !locked,
    tooltip: i18n('more'),
    icon: const Icon(AppIcons.moreVertical),
    onSelected: (action) => unawaited(action == 'delete' ? state._delete(family) : state._openFolder(family.id)),
    entries: () => [
      AppMenuEntry(
        key: ValueKey('font-folder-${family.id}'),
        value: 'folder',
        icon: AppIcons.openFolder,
        label: i18n('settings_font_open_folder'),
      ),
      AppMenuEntry(
        key: ValueKey('font-delete-${family.id}'),
        value: 'delete',
        icon: AppIcons.delete,
        label: i18n('delete'),
        danger: true,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final library = state._library;
    final size = library.sizeOf(family.id);
    final downloaded = size != null;
    final busy = state._busy == family.id;
    final locked = state._busy != null;
    final progress = state._progress;
    final weights = downloaded ? library.filesOf(family.id).length : family.files.length;
    final meta = [
      if (family.local)
        i18n(downloaded ? 'font_local_file' : 'font_local_missing')
      else
        i18n('settings_font_weights', args: {'count': '$weights'}),
      if (family.license.isNotEmpty) family.license,
      if (size != null) formatBytes(size),
    ].join('  ·  ');
    final ownFont = library.registered.contains(family.id) ? family.id : null;

    final Widget actions;
    if (busy && progress != null) {
      actions = Row(
        key: ValueKey('font-progress-${family.id}'),
        children: [
          Expanded(
            child: LinearProgressIndicator(
              value: progress.$2 == 0 ? null : progress.$1 / progress.$2,
              borderRadius: AppRadii.xs,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            i18n('settings_font_downloading_short', args: {'done': '${progress.$1}', 'total': '${progress.$2}'}),
            style: context.textStyles.t12.tabular.copyWith(color: colors.onSurfaceVariant),
          ),
          TextButton(
            key: ValueKey('font-cancel-${family.id}'),
            onPressed: () => state._cancel?.cancel(),
            child: Text(i18n('cancel')),
          ),
        ],
      );
    } else {
      actions = Row(
        children: [
          Expanded(
            child: Text(meta, style: context.textStyles.t12.copyWith(color: colors.onSurfaceVariant)),
          ),
          if (!downloaded && !family.local)
            FilledButton.tonalIcon(
              key: ValueKey('font-download-${family.id}'),
              onPressed: locked ? null : () => unawaited(state._download(family)),
              icon: const Icon(AppIcons.download, size: 18),
              label: Text(i18n(active ? 'settings_font_download_chosen' : 'settings_font_download')),
            )
          else ...[
            if (!active && downloaded)
              FilledButton.tonal(
                key: ValueKey('font-apply-${family.id}'),
                onPressed: locked ? null : () => unawaited(state._apply(family)),
                child: Text(i18n('apply')),
              )
            else if (weights > 1)
              TextButton(
                key: ValueKey('font-weight-${family.id}'),
                onPressed: locked ? null : () => unawaited(state._apply(family)),
                child: Text(i18n('settings_font_change_weight')),
              ),
            _menu(context, locked: locked),
          ],
        ],
      );
    }

    return Padding(
      key: ValueKey('font-family-${family.id}'),
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: AppRadii.card,
          border: Border.all(color: active ? colors.primary : tokens.borderSubtle, width: active ? 2 : 1),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.xs, AppSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      family.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.t16.emphasis.copyWith(fontFamily: ownFont),
                    ),
                  ),
                  if (active)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: _ActiveFontBadge(key: ValueKey('font-active-${family.id}')),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xs),
                child: Text(
                  i18n('settings_font_specimen'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.t14.copyWith(fontFamily: ownFont, color: tokens.ink),
                ),
              ),
              if (family.description.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Text(
                    family.description,
                    style: context.textStyles.t13.copyWith(color: colors.onSurfaceVariant, height: 1.45),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xs),
              actions,
            ],
          ),
        ),
      ),
    );
  }
}
