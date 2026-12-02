import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_text_resolver.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Same source selection with a native frame/input adapter when needed.
typedef QueueRoomPicker = Future<List<LiveRoom>?> Function(
  BuildContext context, {
  List<LiveRoom> sourceRooms,
  Set<String> excludedKeys,
  int maxSelected,
});

/// Native text entry edits the shared draft and cancels stale work first.
typedef QueueTextEditor = Widget Function(
  TextEditingController draft,
  VoidCallback invalidate,
  bool enabled,
  VoidCallback submit,
);

/// Native frame over the shared editing state.
typedef QueueAddFrame = Widget Function(BuildContext context, Widget content, bool saving, VoidCallback? pick);

/// A single summary for card actions and batch/link intake.
String savedQueueAddSummary(({int added, int duplicates, int invalid, int full}) result) => i18n(
  'room_queue_add_result',
  args: {
    'count': '${result.added}',
    'duplicate': '${result.duplicates}',
    'invalid': '${result.invalid}',
    'full': '${result.full}',
  },
);

/// Explicitly adds public room references without touching follows or playback.
Future<void> addSavedQueueRooms(LiveStore store, List<LiveRoom> rooms) async {
  try {
    AppNavigator.toast(savedQueueAddSummary(await store.savedRoomQueue.addMany(rooms)));
  } on Object {
    AppNavigator.toast(i18n('room_switch_saved_edit_failed'));
  }
}

/// Opens an additive editor; the existing saved-list editor keeps reorder/remove.
Future<void> showSavedQueueAdd(BuildContext context, {List<LiveRoom> sourceRooms = const []}) => showAppDialog<void>(
  context: context,
  builder: (_) => SavedQueueAddDialog(sourceRooms: List.unmodifiable(sourceRooms)),
);

/// One owner for phone/desktop/TV selection, preview and transactional append.
class SavedQueueAddDialog extends ConsumerStatefulWidget {
  /// Optional source boundaries make native wrappers and offline checks share logic.
  const new({
    this.sourceRooms = const [],
    this.picker,
    this.editor,
    this.frame,
    this.resolve,
    this.existingRooms,
    this.append,
    this.maxRooms = SavedRoomQueueStore.maxRooms,
    this.titleKey = 'room_queue_add_title',
    this.hintKey = 'room_queue_add_hint',
    super.key,
  });

  /// Optional additive destination over the same preview/cancellation owner.
  final Future<List<LiveRoom>> Function()? existingRooms;

  /// Commits references only after selection/preview and returns localized status.
  final Future<String> Function(List<LiveRoom>)? append;

  /// Total destination capacity, independent of playback or follows.
  final int maxRooms;

  /// Destination-specific visible title.
  final String titleKey;

  /// Destination-specific brief instruction.
  final String hintKey;

  /// Explicit original popular/category/search list.
  final List<LiveRoom> sourceRooms;

  /// Native batch selection, defaulting to the shared ordinary picker.
  final QueueRoomPicker? picker;

  /// Native editor over the existing draft.
  final QueueTextEditor? editor;

  /// Native dialog frame.
  final QueueAddFrame? frame;

  /// A preview-only resolver; navigation is never performed here.
  final Future<LiveRoom?> Function(String, CancelToken)? resolve;
  @override
  ConsumerState<SavedQueueAddDialog> createState() => _SavedQueueAddDialogState();
}

class _SavedQueueAddDialogState extends ConsumerState<SavedQueueAddDialog> {
  final TextEditingController _draft = TextEditingController();
  bool _busy = false;
  bool _saving = false;
  bool _failed = false;
  bool _disposed = false;
  bool _picking = false;
  String? _message;
  int _epoch = 0;
  CancelToken? _cancel;
  LiveStore get _store => ref.read(storeProvider);
  @override
  void initState() {
    super.initState();
    _draft.addListener(_invalidate);
  }

  void _invalidate() {
    _epoch++;
    _cancel?.cancel();
    _cancel = null;
    if (!_disposed && mounted && _busy) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _disposed = true;
    _invalidate();
    _draft.dispose();
    super.dispose();
  }

  Future<void> _append(List<LiveRoom> rooms) async {
    if (_saving || !mounted) return;
    setState(() => _saving = true);
    try {
      final message = widget.append != null
          ? await widget.append!(rooms)
          : savedQueueAddSummary(await _store.savedRoomQueue.addMany(rooms));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = message;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = i18n('room_switch_saved_edit_failed');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pick() async {
    if (_busy || _saving || _picking) return;
    _invalidate();
    setState(() => _picking = true);
    try {
      final current = await (widget.existingRooms?.call() ?? _store.savedRoomQueue.all());
      if (!mounted) return;
      final capacity = widget.maxRooms - current.length;
      if (capacity <= 0) {
        setState(() {
          _failed = true;
          _message = i18n('room_queue_full');
        });
        return;
      }
      final choose = widget.picker ?? pickStoredRooms;
      final rooms = await choose(
        context,
        sourceRooms: widget.sourceRooms,
        excludedKeys: {for (final room in current) room.identityKey},
        maxSelected: capacity,
      );
      if (mounted && rooms != null) await _append(rooms);
    } on Object {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = i18n('room_switch_saved_edit_failed');
        });
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _parse() async {
    if (_busy || _saving || _picking || _draft.text.trim().isEmpty) return;
    _invalidate();
    final epoch = _epoch;
    final cancel = _cancel = CancelToken();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final resolve =
          widget.resolve ??
          (String text, CancelToken token) => resolveRoomReferenceText(
            text,
            links: LinkParser(ref.read(sitesProvider), ref.read(appServicesProvider).http),
            sites: ref.read(sitesProvider),
            follows: _store.follows,
            cancel: token,
          );
      final room = await resolve(_draft.text.trim(), cancel).timeout(const Duration(seconds: 12));
      if (!mounted || epoch != _epoch || cancel.isCancelled) return;
      if (room == null || RoomToolsStore.reference(room) == null) {
        setState(() {
          _failed = true;
          _message = i18n('room_queue_link_invalid');
        });
        return;
      }
      setState(() => _busy = false);
      final yes = await showAppConfirmDialog(
        context: context,
        title: i18n(widget.titleKey),
        message: i18n(
          'room_queue_preview',
          args: {
            'name': room.nick.isEmpty ? room.roomId : room.nick,
            'platform': platformName(room.platform),
            'id': room.roomId,
          },
        ),
        confirmLabel: i18n('confirm'),
        confirmKey: const ValueKey('queue-link-confirm'),
      );
      if (mounted && epoch == _epoch && !cancel.isCancelled && yes) await _append([room]);
    } on Object {
      if (mounted && epoch == _epoch) {
        setState(() {
          _failed = true;
          _message = i18n('room_queue_link_invalid');
        });
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
      height: (MediaQuery.sizeOf(context).height * 0.4).clamp(120.0, 320.0),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(i18n(widget.hintKey)),
            const SizedBox(height: 12),
            widget.editor?.call(_draft, _invalidate, !_saving, () => unawaited(_parse())) ??
                TextField(
                  key: const ValueKey('queue-link-input'),
                  controller: _draft,
                  enabled: !_saving,
                  maxLength: 4096,
                  onSubmitted: (_) => unawaited(_parse()),
                  decoration: InputDecoration(labelText: i18n('room_related_link'), counterText: ''),
                ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const ValueKey('queue-link-parse'),
                onPressed: _busy || _saving ? null : () => unawaited(_parse()),
                icon: const Icon(AppIcons.openLink),
                label: Text(i18n('room_related_parse')),
              ),
            ),
            if (_busy || _saving) const LinearProgressIndicator(),
            if (_message case final message?)
              Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: _failed ? Theme.of(context).colorScheme.error : null),
              ),
          ],
        ),
      ),
    );
    final pick = _busy || _saving || _picking ? null : () => unawaited(_pick());
    return PopScope(
      canPop: !_saving,
      child:
          widget.frame?.call(context, content, _saving, pick) ??
          AppDialog(
            title: i18n(widget.titleKey),
            wide: true,
            scrollable: false,
            content: content,
            actions: [
              DialogCancelButton(label: i18n('close'), enabled: !_saving),
              DialogActionButton(
                key: const ValueKey('queue-add-pick'),
                label: i18n('room_queue_pick_many'),
                onPressed: pick,
              ),
            ],
          ),
    );
  }
}
