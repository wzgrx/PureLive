import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/links/input_intake.dart';

/// Native TV input can replace only the editor, retaining the same workflow.
typedef AreaInputBuilder = Widget Function(
  TextEditingController controller,
  String hint,
  VoidCallback submit,
  VoidCallback invalidate,
  bool enabled,
);

/// Platform frame adapter over shared content and action state.
typedef AreaDialogBuilder = Widget Function(
  BuildContext context,
  Widget content,
  VoidCallback? run,
  bool saving,
  String runLabel,
);

/// Opens explicit discovery/import; nothing is followed before confirmation.
Future<void> showDouyinAreaManager(BuildContext context, {AreaInputBuilder? inputBuilder}) => showAppDialog<void>(
  context: context,
  builder: (_) => DouyinAreaManager(inputBuilder: inputBuilder),
);

/// A local display-name edit never changes the platform partition or its order.
Future<void> editFollowedAreaName(BuildContext context, FollowAreaStore store, LiveArea area) => showAppInputDialog(
  context: context,
  title: i18n('custom_area_rename'),
  initial: area.areaName,
  maxLength: 120,
  confirmLabel: i18n('save'),
  save: (text) async {
    try {
      return await store.rename(area, text) ? null : i18n('custom_area_follow_failed');
    } on Object {
      return i18n('custom_area_follow_failed');
    }
  },
);

enum _Mode { search, link, manual }

/// One shared data and confirmation flow for phone, desktop and TV editors.
class DouyinAreaManager extends ConsumerStatefulWidget {
  /// Creates the manager with optional offline boundaries.
  const new({this.inputBuilder, this.dialogBuilder, this.search, this.resolve, this.validate, super.key});

  /// TV's native/phone-input editor adapter.
  final AreaInputBuilder? inputBuilder;

  /// A native TV frame; ordinary clients use the shared AppDialog.
  final AreaDialogBuilder? dialogBuilder;

  /// Optional source boundary used by offline integration checks.
  final Future<List<LiveArea>> Function(String)? search;

  /// Optional link/room identity boundary.
  final Future<LiveArea?> Function(String)? resolve;

  /// Optional category validation boundary.
  final Future<void> Function(LiveArea)? validate;
  @override
  ConsumerState<DouyinAreaManager> createState() => _DouyinAreaManagerState();
}

class _DouyinAreaManagerState extends ConsumerState<DouyinAreaManager> {
  final TextEditingController _text = TextEditingController();
  final TextEditingController _name = TextEditingController();
  _Mode _mode = _Mode.search;
  List<LiveArea> _results = const [];
  String? _error;
  bool _busy = false;
  bool _saving = false;
  int _epoch = 0;
  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    _name.addListener(_changed);
  }

  void _changed() {
    _epoch++;
    if (mounted && (_busy || _results.isNotEmpty || _error != null)) {
      setState(() {
        _busy = false;
        _results = const [];
        _error = null;
      });
    }
  }

  @override
  void dispose() {
    _epoch++;
    _text.dispose();
    _name.dispose();
    super.dispose();
  }

  DouyinSite? get _site {
    final site = ref.read(sitesProvider).maybeOf(SiteIds.douyin);
    return site is DouyinSite ? site : null;
  }

  void _select(_Mode mode) {
    if (_saving || mode == _mode) return;
    _epoch++;
    setState(() {
      _mode = mode;
      _results = const [];
      _error = null;
      _busy = false;
    });
  }

  Future<LiveArea?> _resolve(String value) async {
    final category = DouyinApi.categoryFromLink(value, name: _name.text);
    if (category != null) return category;
    final room = RegExp(r'^[1-9][0-9]{0,23}$').hasMatch(value)
        ? LiveRoom(platform: SiteIds.douyin, roomId: value)
        : await resolveRoomText(LinkParser(ref.read(sitesProvider), ref.read(appServicesProvider).http), value);
    if (room == null || room.platform != SiteIds.douyin) return null;
    final detail = await _site?.getRoomDetailForRefresh(roomId: room.roomId);
    return detail?.data is DouyinRoomData ? (detail!.data! as DouyinRoomData).area : null;
  }

  Future<void> _run() async {
    if (_busy || _saving) return;
    final value = _text.text.trim();
    if (value.isEmpty || value.length > 4096) {
      setState(() => _error = i18n('custom_area_invalid'));
      return;
    }
    FocusScope.of(context).unfocus();
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _results = const [];
      _error = null;
    });
    try {
      final List<LiveArea> found;
      switch (_mode) {
        case _Mode.search:
          final source = widget.search ?? _site?.searchAreas;
          if (source == null) throw StateError('source unavailable');
          found = await source(value).timeout(const Duration(seconds: 12));
        case _Mode.link:
          final area = await (widget.resolve ?? _resolve)(value).timeout(const Duration(seconds: 12));
          found = area == null ? const [] : [area];
        case _Mode.manual:
          final identity = DouyinApi.normalizePartitionId(value);
          final name = _name.text.trim();
          if (identity == null || name.isEmpty || name.runes.length > 120) throw const FormatException();
          found = [LiveArea(platform: SiteIds.douyin, areaId: identity, areaName: name)];
      }
      if (!mounted || epoch != _epoch) return;
      final seen = <String>{};
      setState(
        () => _results = [
          for (final area in found.take(100))
            if (area.platform == SiteIds.douyin &&
                area.identityKey != null &&
                DouyinApi.normalizePartitionId(area.areaId) != null &&
                seen.add(area.identityKey!))
              area,
        ],
      );
    } on FormatException {
      if (mounted && epoch == _epoch) setState(() => _error = i18n('custom_area_invalid'));
    } on Object {
      if (mounted && epoch == _epoch) setState(() => _error = i18n('custom_area_load_failed'));
    } finally {
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  Future<void> _follow(LiveArea area) async {
    if (_busy || _saving) return;
    final epoch = ++_epoch;
    final yes = await showAppConfirmDialog(
      context: context,
      title: i18n('custom_area_follow_title'),
      message: i18n('custom_area_follow_preview', args: {'name': area.areaName, 'id': area.areaId}),
      confirmLabel: i18n('area_follow'),
      confirmKey: const ValueKey('custom-area-follow-confirm'),
    );
    if (!mounted || !yes || epoch != _epoch) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final check = widget.validate;
      if (check != null) {
        await check(area).timeout(const Duration(seconds: 12));
      } else {
        final site = _site;
        if (site == null) throw StateError('source unavailable');
        await site.getCategoryRooms(area, pageSize: 1).timeout(const Duration(seconds: 12));
      }
      if (!mounted || epoch != _epoch) return;
      await ref.read(storeProvider).followAreas.add(area);
    } on Object {
      if (mounted && epoch == _epoch) setState(() => _error = i18n('custom_area_follow_failed'));
    } finally {
      if (mounted && epoch == _epoch) setState(() => _saving = false);
    }
  }

  Widget _editor(TextEditingController controller, String hint, {required String id}) =>
      widget.inputBuilder?.call(controller, hint, () => unawaited(_run()), _changed, !_saving) ??
      TextField(
        key: ValueKey(id),
        controller: controller,
        maxLength: id.endsWith('name') ? 120 : 4096,
        onSubmitted: (_) => unawaited(_run()),
        enabled: !_saving,
        decoration: InputDecoration(labelText: hint, counterText: ''),
      );
  @override
  Widget build(BuildContext context) {
    final savedState = ref.watch(_followed);
    final saved = savedState.value ?? const <LiveArea>[];
    final keys = {for (final area in saved) area.identityKey};
    final height = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    final compact = height < 600;
    final preview = compact && _results.isNotEmpty && !_busy && _error == null;
    final content = SizedBox(
      height: (height * 0.65).clamp(140.0, 560.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (preview)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _text.text.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  key: const ValueKey('custom-area-edit'),
                  onPressed: _saving
                      ? null
                      : () {
                          _epoch++;
                          setState(() => _results = const []);
                        },
                  child: Text(i18n('custom_area_edit')),
                ),
              ],
            ),
          if (!preview)
            Flexible(
              flex: compact ? 4 : 2,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (savedState.hasError)
                      TextButton(
                        onPressed: () => ref.invalidate(_followed),
                        child: Text(i18n('custom_area_saved_failed')),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final mode in _Mode.values)
                          AppChip(
                            key: ValueKey('custom-area-mode-${mode.name}'),
                            label: i18n('custom_area_${mode.name}'),
                            selected: _mode == mode,
                            onSelected: () => _select(mode),
                          ),
                      ],
                    ),
                    _editor(_text, i18n('custom_area_${_mode.name}_hint'), id: 'custom-area-text'),
                    if (_mode != _Mode.search) _editor(_name, i18n('custom_area_name_hint'), id: 'custom-area-name'),
                    if (_error case final error?)
                      Text(
                        error,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: Theme.of(context).colorScheme.error),
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          if (!compact || _busy || _results.isNotEmpty)
            Expanded(
              flex: 3,
              child: _busy
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                  ? Center(child: Text(i18n('custom_area_empty'), textAlign: TextAlign.center))
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final area = _results[index];
                        final followed = keys.contains(area.identityKey);
                        return ListTile(
                          key: ValueKey('custom-area-result-${area.areaId}'),
                          title: Text(area.areaName, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(area.areaId),
                          trailing: Icon(followed ? AppIcons.followed : AppIcons.follow),
                          enabled: !_saving && savedState.hasValue && !followed,
                          onTap: () => unawaited(_follow(area)),
                        );
                      },
                    ),
            ),
        ],
      ),
    );
    final runLabel = i18n(_mode == _Mode.search ? 'custom_area_run_search' : 'custom_area_run_preview');
    final run = _busy || _saving ? null : () => unawaited(_run());
    return PopScope(
      canPop: !_saving,
      child:
          widget.dialogBuilder?.call(context, content, run, _saving, runLabel) ??
          AppDialog(
            key: const ValueKey('custom-area-manager'),
            title: i18n('custom_area_title'),
            wide: true,
            scrollable: false,
            content: content,
            actions: [
              DialogCancelButton(label: i18n('close'), enabled: !_saving),
              DialogActionButton(
                key: const ValueKey('custom-area-run'),
                label: i18n(_mode == _Mode.search ? 'custom_area_run_search' : 'custom_area_run_preview'),
                onPressed: _busy || _saving ? null : () => unawaited(_run()),
              ),
            ],
          ),
    );
  }
}

final StreamProvider<List<LiveArea>> _followed = StreamProvider.autoDispose(
  (ref) => ref.watch(storeProvider).followAreas.watchAll(),
);
