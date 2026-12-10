import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/follow_batch.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';

/// System picker adapters are supplied by platform/plugins.dart and replaceable
/// in tests. A null result is cancellation, never a successful import/export.
typedef FollowBatchFilePicker = Future<({String name, Uint8List bytes})?> Function(int maxBytes);

/// Saves only the explicitly selected portable document. Null means canceled.
typedef FollowBatchSaver = Future<String?> Function(String name, Uint8List bytes);

/// Explicit user-driven document selection supplied by the platform layer.
final followBatchFilePickerProvider = Provider<FollowBatchFilePicker?>((ref) => null);

/// Explicit system Save As supplied by the platform layer.
final followBatchSaverProvider = Provider<FollowBatchSaver?>((ref) => null);

/// One entry over the caller's current loaded/filter-visible source snapshot.
class FollowBatchButton extends ConsumerWidget {
  /// Creates the shared bulk-follow entry.
  const new({required this.rooms, this.export = false, this.nativeTv = false, super.key});

  /// Returns the caller's current loaded or filtered room snapshot.
  final List<LiveRoom> Function() rooms;

  /// Whether followed-room export is offered alongside import.
  final bool export;

  /// Uses the native TV button and stored-room picker.
  final bool nativeTv;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() =>
        unawaited(showFollowBatchActions(context, ref: ref, rooms: rooms(), export: export, nativeTv: nativeTv));
    return nativeTv
        ? TvButton(small: true, label: i18n('follow_batch_title'), onTap: open)
        : Tooltip(
            message: i18n('follow_batch_title'),
            child: TextButton.icon(
              onPressed: open,
              icon: const Icon(AppIcons.exportFile, size: 18),
              label: Text(i18n('follow_batch_title')),
            ),
          );
  }
}

/// Offers current-source selection, import and optional followed-room export.
Future<void> showFollowBatchActions(
  BuildContext context, {
  required WidgetRef ref,
  required List<LiveRoom> rooms,
  bool export = false,
  bool nativeTv = false,
}) async {
  final snapshot = List<LiveRoom>.unmodifiable(rooms);
  final action = await showAppOptionDialog<String>(
    context: context,
    title: i18n('follow_batch_title'),
    options: [
      AppDialogOption(
        value: 'select',
        label: i18n('follow_batch_from_page'),
        description: i18n('follow_batch_current_only'),
      ),
      AppDialogOption(value: 'import', label: i18n('follow_batch_import')),
      if (export) AppDialogOption(value: 'export', label: i18n('follow_batch_export')),
    ],
  );
  if (!context.mounted || action == null) return;
  if (action == 'import') {
    if (!nativeTv && GoRouter.maybeOf(context) != null) {
      await AppNavigator.toNamed<void>(RoutePath.kFollowBatch);
      return;
    }
    final palette = TvTheme.of(context);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => nativeTv
            ? TvTheme(
                palette: palette,
                child: const TvSettingsStyle(child: FollowBatchPage()),
              )
            : const FollowBatchPage(),
      ),
    );
    return;
  }
  if (action == 'export') {
    await _openFollowExport(context, ref, snapshot);
    return;
  }
  const limits = FollowBatchLimits();
  final picked = nativeTv
      ? await pickTvStoredRooms(
          context,
          sourceRooms: snapshot,
          initialSource: PickerSource.source,
          maxSelected: limits.maxItems,
        )
      : await pickStoredRooms(
          context,
          sourceRooms: snapshot,
          initialSource: PickerSource.source,
          maxSelected: limits.maxItems,
          keyPrefix: 'follow-batch-source',
        );
  if (!context.mounted || picked == null || picked.isEmpty) return;
  final store = ref.read(storeProvider);
  try {
    final result = await mergeFollowBatch(store.follows, picked);
    if (context.mounted) {
      AppNavigator.toast(
        i18n(
          'follow_batch_result',
          args: {
            'added': '${result.added}',
            'existing': '${result.existing}',
            'duplicates': '0',
            'failed': '${result.invalid}',
          },
        ),
      );
    }
  } on Object {
    if (context.mounted) AppNavigator.toast(i18n('follow_batch_write_failed'));
  }
}

Future<void> _openFollowExport(BuildContext context, WidgetRef ref, List<LiveRoom> source) async {
  try {
    final current = {for (final room in await ref.read(storeProvider).follows.all()) room.identityKey: room};
    if (!context.mounted) return;
    final rooms = [for (final room in source) ?current[room.identityKey]];
    if (rooms.isEmpty) {
      AppNavigator.toast(i18n('follow_batch_unrecognized'));
      return;
    }
    await showAppDialog<void>(
      context: context,
      builder: (_) => _FollowExportDialog(rooms: rooms),
    );
  } on Object {
    if (context.mounted) AppNavigator.toast(i18n('follow_batch_export_failed'));
  }
}

class _FollowExportDialog extends ConsumerStatefulWidget {
  const new({required this.rooms});
  final List<LiveRoom> rooms;
  @override
  ConsumerState<_FollowExportDialog> createState() => _FollowExportDialogState();
}

class _FollowExportDialogState extends ConsumerState<_FollowExportDialog> {
  late final Set<int> _selected = {for (var i = 0; i < widget.rooms.length; i++) i};
  final _exportScroll = ScrollController();
  bool _saving = false;
  String? _error;
  String _label(LiveRoom room, int index) {
    try {
      final safe = portableFollowRoom(room);
      return '${platformName(safe.platform)} · ${safe.nick.isEmpty ? safe.roomId : safe.nick}';
    } on FollowBatchException {
      return '${platformName(room.platform)} · #${index + 1}';
    }
  }

  void _toggleAll({bool invert = false}) => setState(() {
    _error = null;
    final all = _selected.length == widget.rooms.length;
    for (var i = 0; i < widget.rooms.length; i++) {
      if (invert) {
        if (!_selected.remove(i)) _selected.add(i);
      } else if (all) {
        _selected.remove(i);
      } else {
        _selected.add(i);
      }
    }
  });
  void _reportError(String key) {
    if (!mounted) return;
    setState(() => _error = key);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _exportScroll.hasClients) _exportScroll.jumpTo(_exportScroll.position.minScrollExtent);
    });
  }

  @override
  void dispose() {
    _exportScroll.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _selected.isEmpty) return;
    try {
      // Validate every selection before the system picker. Failure leaves this
      // dialog and its exact selection intact; no partial export is written.
      final data = exportFollowBatch([for (final i in _selected) widget.rooms[i]]);
      final save = ref.read(followBatchSaverProvider);
      if (save == null) throw const FollowBatchException('follow_batch_export_failed');
      setState(() {
        _saving = true;
        _error = null;
      });
      final bytes = await encodePortableFollowDocument(data);
      if (bytes.length > const FollowBatchLimits().maxBytes) throw const FollowBatchException('follow_batch_too_large');
      if (!mounted) return;
      final destination = await save('purelive-follows-${DateTime.now().microsecondsSinceEpoch}.json', bytes);
      if (!mounted) return;
      if (destination != null) {
        AppNavigator.toast(i18n('follow_batch_export_done'));
        Navigator.pop(context);
      }
    } on FollowBatchException catch (error) {
      _reportError(error.key);
    } on Object {
      _reportError('follow_batch_export_failed');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AppDialog(
      title: i18n('follow_batch_export_title'),
      wide: true,
      scrollable: false,
      content: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.55,
        child: CustomScrollView(
          key: const ValueKey('follow-batch-export-scroll'),
          controller: _exportScroll,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error case final error?) Text(i18n(error), key: const ValueKey('follow-batch-export-error')),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      TextButton(onPressed: _saving ? null : _toggleAll, child: Text(i18n('room_picker_select_all'))),
                      TextButton(
                        onPressed: _saving ? null : () => _toggleAll(invert: true),
                        child: Text(i18n('room_picker_invert')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SliverList.builder(
              itemCount: widget.rooms.length,
              itemBuilder: (_, index) => CheckboxListTile(
                key: ValueKey('follow-batch-export-row-$index'),
                value: _selected.contains(index),
                onChanged: _saving
                    ? null
                    : (_) => setState(() {
                        _error = null;
                        if (!_selected.remove(index)) _selected.add(index);
                      }),
                title: Text(_label(widget.rooms[index], index), maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(i18n('follow_batch_no_credentials')),
                    Text(
                      i18n(
                        'follow_batch_limits',
                        args: {
                          'count': '${const FollowBatchLimits().maxItems}',
                          'size': '${const FollowBatchLimits().maxBytes ~/ (1024 * 1024)}',
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(i18n('cancel'))),
        FilledButton(
          key: const ValueKey('follow-batch-export-save'),
          onPressed: _saving || _selected.isEmpty ? null : _save,
          child: Text(i18n('export')),
        ),
      ],
    ),
  );
}

/// Explicit input -> local extraction -> bounded recognition -> selected merge.
/// No playback action is present in this page or its controller.
class FollowBatchPage extends ConsumerStatefulWidget {
  /// Creates the shared bulk-follow preview page.
  const new({super.key});
  @override
  ConsumerState<FollowBatchPage> createState() => _FollowBatchPageState();
}

class _FollowBatchPageState extends ConsumerState<FollowBatchPage> {
  final _text = TextEditingController();
  final _prefix = TextEditingController();
  final _filter = TextEditingController();
  late final FollowImportController _controller;
  String _platform = '';
  Uint8List? _file;
  String? _fileName;
  final _previewScroll = ScrollController();
  bool _editing = true;
  bool _picking = false;
  int _inputEpoch = 0;
  @override
  void initState() {
    super.initState();
    final services = ref.read(appServicesProvider);
    final sites = ref.read(sitesProvider);
    _controller = FollowImportController(
      store: services.store.follows,
      links: LinkParser(sites, services.http),
      platforms: sites.ids.toSet(),
    )..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _edited() {
    _inputEpoch++;
    _file = null;
    _fileName = null;
    _controller.cancel();
  }

  @override
  void dispose() {
    _inputEpoch++;
    _controller.removeListener(_changed);
    _controller.dispose();
    _previewScroll.dispose();
    _text.dispose();
    _prefix.dispose();
    _filter.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final pick = ref.read(followBatchFilePickerProvider);
    if (pick == null || _picking || _controller.committing) return;
    final epoch = ++_inputEpoch;
    _controller.cancel();
    setState(() => _picking = true);
    try {
      final chosen = await pick(_controller.limits.maxBytes);
      if (!mounted || chosen == null || epoch != _inputEpoch) return;
      _file = chosen.bytes;
      _fileName = chosen.name;
      await _recognize();
    } on FollowBatchException catch (error) {
      if (mounted) AppNavigator.toast(i18n(error.key));
    } on Object {
      if (mounted) AppNavigator.toast(i18n('follow_batch_invalid_file'));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _previewTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _previewScroll.hasClients) _previewScroll.jumpTo(_previewScroll.position.minScrollExtent);
    });
  }

  Future<void> _recognize() async {
    final epoch = _inputEpoch;
    await _controller.load(_file ?? utf8.encode(_text.text), platform: _platform, prefix: _prefix.text);
    if (!mounted || epoch != _inputEpoch) return;
    if (_controller.rows.isNotEmpty) {
      FocusScope.of(context).unfocus();
      setState(() => _editing = false);
      _previewTop();
    }
  }

  Future<void> _commit() async {
    final existing = _controller.rows.where((r) => r.state == FollowImportState.existing).length;
    final duplicate = _controller.rows.where((r) => r.state == FollowImportState.duplicate).length;
    final failed = _controller.rows
        .where((r) => r.state == FollowImportState.failed || r.state == FollowImportState.needsPlatform)
        .length;
    final result = await _controller.commit();
    if (!mounted) return;
    if (result == null) {
      if (_controller.errorKey != null) _previewTop();
      return;
    }
    AppNavigator.toast(
      i18n(
        'follow_batch_result',
        args: {
          'added': '${result.added}',
          'existing': '${existing + result.existing}',
          'duplicates': '$duplicate',
          'failed': '${failed + result.invalid}',
        },
      ),
    );
    Navigator.pop(context);
  }

  List<FollowImportRow> get _visible {
    final query = _filter.text.trim().toLowerCase();
    return _controller.rows
        .where(
          (r) =>
              query.isEmpty ||
              r.label.toLowerCase().contains(query) ||
              (r.room?.platform.toLowerCase().contains(query) ?? false),
        )
        .toList();
  }

  Widget _platformField() => DropdownButtonFormField<String>(
    key: const ValueKey('follow-batch-platform'),
    initialValue: _platform,
    isExpanded: true,
    decoration: InputDecoration(labelText: i18n('follow_batch_platform')),
    items: [
      DropdownMenuItem(value: '', child: Text(i18n('follow_batch_platform_auto'))),
      for (final id in _controller.platforms) DropdownMenuItem(value: id, child: Text(platformName(id))),
    ],
    onChanged: _controller.committing
        ? null
        : (value) {
            _inputEpoch++;
            setState(() => _platform = value ?? '');
            _controller.cancel();
          },
  );
  Widget _hiddenSelectionHint() {
    final visible = _visible.map((row) => row.index).toSet();
    final count = _controller.selected.where((index) => !visible.contains(index)).length;
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        i18n('follow_batch_hidden_selected', args: {'count': '$count'}),
        key: const ValueKey('follow-batch-hidden-selected'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }

  Widget _input() => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_editing) ...[
          Text(i18n('follow_batch_no_credentials')),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('follow-batch-input'),
            controller: _text,
            minLines: 3,
            maxLines: 6,
            enabled: !_controller.committing,
            decoration: InputDecoration(
              labelText: i18n('follow_batch_input'),
              hintText: i18n('follow_batch_input_hint'),
            ),
            onChanged: (_) => _edited(),
          ),
          const SizedBox(height: 12),
          _platformField(),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('follow-batch-prefix'),
            controller: _prefix,
            enabled: !_controller.committing,
            decoration: InputDecoration(labelText: i18n('follow_batch_prefix')),
            onChanged: (_) {
              _inputEpoch++;
              _controller.cancel();
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const ValueKey('follow-batch-file'),
                onPressed: _picking || _controller.committing ? null : _pick,
                child: Text(i18n('follow_batch_file')),
              ),
              FilledButton(
                key: const ValueKey('follow-batch-recognize'),
                onPressed: _controller.busy || _controller.committing ? null : _recognize,
                child: Text(i18n('follow_batch_preview')),
              ),
            ],
          ),
          if (_fileName != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_fileName!, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          const SizedBox(height: 8),
          Text(
            i18n(
              'follow_batch_limits',
              args: {
                'count': '${_controller.limits.maxItems}',
                'size': '${_controller.limits.maxBytes ~/ (1024 * 1024)}',
              },
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else ...[
          Text(
            i18n(
              'follow_batch_source_summary',
              args: {'source': _fileName ?? i18n('follow_batch_input'), 'count': '${_controller.rows.length}'},
            ),
            key: const ValueKey('follow-batch-source-summary'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('follow-batch-edit-source'),
              onPressed: _controller.committing
                  ? null
                  : () {
                      setState(() => _editing = true);
                      _previewTop();
                    },
              child: Text(i18n('follow_batch_edit_source')),
            ),
          ),
        ],
        if (_controller.busy) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          Text(
            i18n(
              'follow_batch_resolving',
              args: {'done': '${_controller.done}', 'total': '${_controller.rows.length}'},
            ),
          ),
          TextButton(
            onPressed: () {
              _controller.cancel();
              AppNavigator.toast(i18n('follow_batch_cancelled'));
            },
            child: Text(i18n('cancel')),
          ),
        ],
        if (_controller.errorKey case final key?)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(i18n(key))),
        if (_controller.rows.isNotEmpty && !_controller.busy) ...[
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('follow-batch-filter'),
            controller: _filter,
            decoration: InputDecoration(labelText: i18n('room_picker_filter_hint')),
            onChanged: (_) => setState(() {}),
          ),
          _hiddenSelectionHint(),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              TextButton(
                key: const ValueKey('follow-batch-all'),
                onPressed: _controller.committing ? null : () => _controller.all(indices: _visible.map((r) => r.index)),
                child: Text(i18n('favorite_select_shown')),
              ),
              TextButton(
                key: const ValueKey('follow-batch-invert'),
                onPressed: _controller.committing
                    ? null
                    : () => _controller.all(invert: true, indices: _visible.map((r) => r.index)),
                child: Text(i18n('room_picker_invert')),
              ),
            ],
          ),
        ],
      ],
    ),
  );
  Widget _row(FollowImportRow row) {
    final stateKey = switch (row.state) {
      FollowImportState.ready => 'follow_batch_ready',
      FollowImportState.existing => 'follow_batch_existing',
      FollowImportState.duplicate => 'follow_batch_duplicate',
      FollowImportState.needsPlatform => 'follow_batch_platform_required',
      FollowImportState.failed => 'follow_batch_failed_item',
    };
    return Column(
      children: [
        CheckboxListTile(
          key: ValueKey('follow-batch-row-${row.index}'),
          value: _controller.selected.contains(row.index),
          onChanged: row.state == FollowImportState.ready && !_controller.committing
              ? (_) => _controller.toggle(row.index)
              : null,
          title: Text(
            row.label.isEmpty ? '#${row.index + 1}' : row.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text('${row.room == null ? '' : '${platformName(row.room!.platform)} · '}${i18n(stateKey)}'),
        ),
        if (row.state == FollowImportState.needsPlatform)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButtonFormField<String>(
              key: ValueKey('follow-batch-row-platform-${row.index}'),
              isExpanded: true,
              decoration: InputDecoration(labelText: i18n('follow_batch_platform')),
              items: [
                for (final id in _controller.platforms) DropdownMenuItem(value: id, child: Text(platformName(id))),
              ],
              onChanged: _controller.committing
                  ? null
                  : (value) {
                      if (value != null) _controller.confirmPlatform(row.index, value);
                    },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _controller.busy ? <FollowImportRow>[] : _visible;
    return PopScope(
      canPop: !_controller.committing,
      child: Scaffold(
        appBar: AppBar(title: Text(i18n('follow_batch_title'))),
        body: SafeArea(
          child: CustomScrollView(
            key: const ValueKey('follow-batch-preview-scroll'),
            controller: _previewScroll,
            slivers: [
              SliverToBoxAdapter(child: _input()),
              SliverList.builder(itemCount: visible.length, itemBuilder: (_, index) => _row(visible[index])),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(i18n('follow_batch_selected', args: {'count': '${_controller.selected.length}'})),
                FilledButton(
                  key: const ValueKey('follow-batch-commit'),
                  onPressed: _controller.busy || _controller.committing || _controller.selected.isEmpty
                      ? null
                      : _commit,
                  child: Text(i18n('follow_batch_confirm')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
