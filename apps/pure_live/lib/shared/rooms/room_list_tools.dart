import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/follow_batch_unfollow.dart';
import 'package:pure_live/shared/rooms/room_card_size_dialog.dart';
import 'package:pure_live/shared/rooms/room_list_tags_dialog.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_tags_dialog.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/settings/value_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// A short body-toolbar entry; it never changes a room card or starts playback.
class RoomListSortButton extends StatelessWidget {
  /// The scope getter is evaluated only at the user's opening click.
  const new({
    required this.store,
    required this.surface,
    required this.rooms,
    this.scopeIdentity,
    this.nativeTv = false,
    this.iconOnly = false,
    this.icon,
    this.onBatchFollow,
    this.onRefreshTools,
    super.key,
  });

  /// Existing database owner.
  final LiveStore store;

  /// Presentation surface, shared with TV.
  final RoomListSurface surface;

  /// Complete currently filtered source, before pagination.
  final List<LiveRoom> Function() rooms;

  /// Rejects an old organizer after its platform/tag/query context changes.
  final Object Function()? scopeIdentity;

  /// Native remote frame and controls.
  final bool nativeTv;

  /// Compact icon-only trigger (used inside the 2-layer Favorites bar).
  final bool iconOnly;

  /// Optional custom icon for the trigger button.
  final IconData? icon;

  /// Optional bulk follow action surfaced under the View/Tools section.
  final Future<void> Function()? onBatchFollow;

  /// Optional Refresh Plans & Views action surfaced under the View/Tools section.
  final Future<void> Function()? onRefreshTools;

  @override
  Widget build(BuildContext context) {
    void open(BuildContext anchor) => unawaited(
      showRoomListSort(
        anchor,
        store: store,
        surface: surface,
        rooms: rooms,
        scopeIdentity: scopeIdentity,
        nativeTv: nativeTv,
        onBatchFollow: onBatchFollow,
        onRefreshTools: onRefreshTools,
      ),
    );
    if (nativeTv) return TvButton(label: i18n('room_list_sort'), onTap: () => open(context));
    final glyph = icon ?? AppIcons.sort;
    return Builder(
      builder: (anchor) => iconOnly
          ? IconButton(tooltip: i18n('room_list_sort'), onPressed: () => open(anchor), icon: Icon(glyph, size: 20))
          : TextButton.icon(
              onPressed: () => open(anchor),
              icon: Icon(glyph, size: 18),
              label: Text(i18n('room_list_sort')),
            ),
    );
  }
}

typedef _Option = ({String value, String label, String? description});
Future<String?> _choose(
  BuildContext context,
  bool tv,
  String title,
  List<_Option> options, {
  String? selected,
  String? message,
}) => tv
    ? showTvChoice<String>(
        context,
        title: title,
        current: selected,
        subtitle: message,
        options: [
          for (final option in options)
            TvChoice(value: option.value, label: option.label, description: option.description),
        ],
      )
    : showAppOptionDialog<String>(
        context: context,
        title: title,
        selected: selected,
        message: message,
        options: [
          for (final option in options)
            AppDialogOption(
              value: option.value,
              label: option.label,
              description: option.description,
              key: ValueKey('room-list-option-${option.value}'),
            ),
        ],
      );

/// Chooses order for an already loaded native model, including VideoEntry.
/// The caller provides only reliable fields and retains its own IDs/cursors.
Future<RoomListOrder?> chooseLoadedRoomListOrder(
  BuildContext context, {
  required LiveStore store,
  required RoomListSurface surface,
  List<RoomListOrder> orders = const [
    RoomListOrder.legacy,
    RoomListOrder.platform,
    RoomListOrder.nameAscending,
    RoomListOrder.nameDescending,
  ],
  Map<RoomListOrder, String> labels = const {},
  bool nativeTv = false,
}) async {
  try {
    final preferences = await store.roomListPreferences.read();
    if (!context.mounted) return null;
    final selected = await _choose(
      context,
      nativeTv,
      i18n('room_list_sort'),
      [
        for (final order in orders)
          (value: order.name, label: labels[order] ?? i18n('room_list_order_${order.name}'), description: null),
      ],
      selected: preferences.orderFor(surface).name,
      message: i18n('room_list_current_loaded'),
    );
    if (!context.mounted || selected == null) return null;
    final order = RoomListOrder.values.asNameMap()[selected];
    if (order == null || !orders.contains(order)) return null;
    await store.roomListPreferences.setOrder(surface, order);
    return order;
  } on Object {
    if (context.mounted) AppNavigator.toast(i18n('room_list_changed'));
    return null;
  }
}

/// Picks a local projection or opens a display / organize tool.
///
/// On ordinary phone/desktop viewports (`nativeTv == false`), splits the old
/// 11-item unsectioned dialog (BR-117) into a clean 2-section [AppAnchoredMenu]:
/// Section 1 = Sort radio options, Section 2 = Display & Organize tools
/// (Card Size, Hide Empty Platforms switch, Filter & Organize, Special Tag,
/// plus optional Bulk Follow & Refresh Plans triggers).
Future<void> showRoomListSort(
  BuildContext context, {
  required LiveStore store,
  required RoomListSurface surface,
  required List<LiveRoom> Function() rooms,
  Object Function()? scopeIdentity,
  bool nativeTv = false,
  Future<void> Function()? onBatchFollow,
  Future<void> Function()? onRefreshTools,
}) async {
  final snapshot = List<LiveRoom>.unmodifiable(rooms());
  final stamp = scopeIdentity?.call();
  bool current() => context.mounted && (scopeIdentity == null || scopeIdentity() == stamp);
  try {
    final preferences = await store.roomListPreferences.read();
    if (!context.mounted || !current()) return;
    final stored = surface == RoomListSurface.favorites || surface == RoomListSurface.history;
    final orders = [
      for (final order in RoomListOrder.values)
        if ((stored ||
                {
                  RoomListOrder.legacy,
                  RoomListOrder.platform,
                  RoomListOrder.nameAscending,
                  RoomListOrder.nameDescending,
                }.contains(order)) &&
            (order != RoomListOrder.manual || surface == RoomListSurface.favorites))
          order,
    ];
    final currentOrder = preferences.orderFor(surface).name;
    final String? selected;
    if (nativeTv) {
      final choices = [
        for (final order in orders)
          (
            value: order.name,
            label: i18n('room_list_order_${order.name}'),
            description: switch (order) {
              RoomListOrder.watchedTime => i18n('room_list_watched_hint'),
              RoomListOrder.followedAt => i18n('room_list_followed_hint'),
              _ => null,
            },
          ),
        if (stored && snapshot.isNotEmpty) (value: '@organize', label: i18n('room_list_organize'), description: null),
        if (stored) (value: '@special', label: i18n('room_list_special_bind'), description: null),
        if (surface == RoomListSurface.favorites)
          (
            value: '@empty-platforms',
            label: preferences.hideEmptyFavoritePlatforms
                ? i18n('favorite_show_empty_platforms')
                : i18n('favorite_hide_empty_platforms'),
            description: i18n('favorite_empty_platforms_hint'),
          ),
      ];
      selected = await _choose(
        context,
        true,
        i18n('room_list_sort'),
        choices,
        selected: currentOrder,
        message: stored
            ? i18n('room_list_scope', args: {'count': '${snapshot.length}'})
            : i18n('room_list_current_loaded'),
      );
    } else {
      final viewTools = <AppMenuEntry<String>>[
        if (surface == RoomListSurface.favorites)
          AppMenuEntry<String>(
            key: const ValueKey('room-list-option-@card-size'),
            value: '@card-size',
            icon: AppIcons.roomCardSettings,
            label: i18n('room_card_size'),
          ),
        if (surface == RoomListSurface.favorites)
          AppMenuEntry<String>(
            key: const ValueKey('room-list-option-@empty-platforms'),
            value: '@empty-platforms',
            label: preferences.hideEmptyFavoritePlatforms
                ? i18n('favorite_show_empty_platforms')
                : i18n('favorite_hide_empty_platforms'),
            switchValue: preferences.hideEmptyFavoritePlatforms,
          ),
        if (stored && snapshot.isNotEmpty)
          AppMenuEntry<String>(
            key: const ValueKey('room-list-option-@organize'),
            value: '@organize',
            icon: AppIcons.filter,
            label: i18n('room_list_organize'),
          ),
        if (stored)
          AppMenuEntry<String>(
            key: const ValueKey('room-list-option-@special'),
            value: '@special',
            icon: AppIcons.tag,
            label: i18n('room_list_special_bind'),
          ),
        if (onBatchFollow != null)
          AppMenuEntry<String>(
            key: const ValueKey('room-list-option-@batch-follow'),
            value: '@batch-follow',
            icon: AppIcons.exportFile,
            label: i18n('follow_batch_title'),
          ),
        if (onRefreshTools != null)
          AppMenuEntry<String>(
            key: const ValueKey('room-list-option-@refresh-tools'),
            value: '@refresh-tools',
            icon: AppIcons.refresh,
            label: i18n('favorite_refresh_tools'),
          ),
      ];
      final entries = <AppMenuEntry<String>>[
        for (var i = 0; i < orders.length; i++)
          AppMenuEntry<String>(
            key: ValueKey('room-list-option-${orders[i].name}'),
            value: orders[i].name,
            sectionTitle: i == 0 ? i18n('room_list_sort') : null,
            label: i18n('room_list_order_${orders[i].name}'),
          ),
        for (var i = 0; i < viewTools.length; i++)
          AppMenuEntry<String>(
            key: viewTools[i].key,
            value: viewTools[i].value,
            divider: i == 0,
            sectionTitle: i == 0 ? i18n('settings_group_display') : null,
            icon: viewTools[i].icon,
            label: viewTools[i].label,
            switchValue: viewTools[i].switchValue,
          ),
      ];
      selected = await AppAnchoredMenu.show<String>(context, selected: currentOrder, entries: entries);
    }
    if (!context.mounted || !current() || selected == null) return;
    if (selected == '@card-size') {
      await showRoomCardSizeDialog(context, store.settings);
    } else if (selected == '@organize') {
      await _organize(context, store, surface, snapshot, current, nativeTv);
    } else if (selected == '@special') {
      await _specialTag(context, store, nativeTv, current);
    } else if (selected == '@empty-platforms') {
      await store.roomListPreferences.setHideEmptyFavoritePlatforms(!preferences.hideEmptyFavoritePlatforms);
    } else if (selected == '@batch-follow') {
      await onBatchFollow?.call();
    } else if (selected == '@refresh-tools') {
      await onRefreshTools?.call();
    } else if (RoomListOrder.values.asNameMap()[selected] case final order?) {
      await store.roomListPreferences.setOrder(surface, order);
    }
  } on Object {
    if (current()) AppNavigator.toast(i18n('room_list_changed'));
  }
}

Future<String?> _specialTag(BuildContext context, LiveStore store, bool tv, bool Function() current) async {
  final tags = await store.tags.all();
  final preference = await store.roomListPreferences.read();
  if (!context.mounted || !current()) return null;
  final picked = await _choose(context, tv, i18n('room_list_special_bind'), [
    for (final tag in tags) (value: tag.id, label: tag.name, description: null),
    (value: '@new', label: i18n('room_list_special_create'), description: null),
  ], selected: preference.specialTagId);
  if (!context.mounted || !current() || picked == null) return null;
  if (picked != '@new') {
    await store.roomListPreferences.bindSpecialTag(picked);
    return picked;
  }
  return await editRoomListText(
    context,
    title: i18n('room_list_special_create'),
    nativeTv: tv,
    maxLength: TagStore.maxNameLength,
    errorKey: 'tag_changes_save_failed',
    onSave: (text) async {
      if (!context.mounted || !current() || text.trim().isEmpty) throw StateError('Unavailable role edit');
      return (await store.roomListPreferences.createSpecialTag(text.trim())).id;
    },
  );
}

Future<void> _organize(
  BuildContext context,
  LiveStore store,
  RoomListSurface surface,
  List<LiveRoom> source,
  bool Function() current,
  bool tv,
) async {
  if (source.isEmpty) return;
  final picked = tv
      ? await pickTvStoredRooms(
          context,
          sourceRooms: source,
          initialSource: PickerSource.source,
          allowedSources: const {PickerSource.source},
          maxSelected: source.length,
          showHiddenSelectionCount: true,
        )
      : await pickStoredRooms(
          context,
          sourceRooms: source,
          initialSource: PickerSource.source,
          allowedSources: const {PickerSource.source},
          maxSelected: source.length,
          keyPrefix: 'room-list-organize',
          showHiddenSelectionCount: true,
        );
  if (!context.mounted || !current() || picked == null || picked.isEmpty) return;
  String? error;
  while (current()) {
    if (!context.mounted) return;
    final action = await _choose(context, tv, i18n('room_list_organize'), [
      for (final key in [
        'room_list_tag_add',
        'room_list_tag_remove',
        'room_list_special_add',
        'room_list_special_remove',
      ])
        (value: key, label: i18n(key), description: null),
      if (surface == RoomListSurface.favorites) ...[
        (value: 'room_list_manual_save', label: i18n('room_list_manual_save'), description: null),
        (value: 'favorite_bulk_unfollow', label: i18n('favorite_bulk_unfollow'), description: null),
      ],
    ], message: error ?? i18n('favorite_selected_count', args: {'count': '${picked.length}'}));
    if (!context.mounted || !current() || action == null) return;
    try {
      String? appliedNotice;
      if (action == 'room_list_manual_save') {
        if (await _showManualOrder(context, store, picked, current, tv)) {
          appliedNotice = i18n('save_success');
        }
      } else if (action == 'favorite_bulk_unfollow') {
        final removed = await confirmAndUnfollowBatch(context, store: store, rooms: picked, nativeTv: tv);
        if (!context.mounted || !current() || removed == null) continue;
        appliedNotice = i18n('favorite_bulk_unfollow_done', args: {'count': '$removed'});
      } else {
        final remove = action == 'room_list_tag_remove' || action == 'room_list_special_remove';
        final followed = {for (final room in await store.follows.all()) room.identityKey};
        final missing = picked.where((room) => !followed.contains(room.identityKey)).length;
        var followMissing = false;
        if (missing > 0 && !remove) {
          if (!context.mounted || !current()) return;
          followMissing = tv
              ? await showTvConfirm(
                  context,
                  title: i18n('room_list_follow_tag_action'),
                  message: i18n('room_list_follow_tag_confirm', args: {'count': '$missing'}),
                  confirmLabel: i18n('room_list_follow_tag_action'),
                )
              : await showAppConfirmDialog(
                  context: context,
                  title: i18n('room_list_follow_tag_action'),
                  message: i18n('room_list_follow_tag_confirm', args: {'count': '$missing'}),
                  confirmLabel: i18n('room_list_follow_tag_action'),
                );
          if (!context.mounted || !current() || !followMissing) continue;
        }
        Future<void> apply(List<String> ids) async {
          if (!context.mounted || !current()) throw StateError('Organizer context changed');
          final changed = await store.roomListPreferences.tagSelection(
            picked,
            ids,
            history: surface == RoomListSurface.history,
            followMissing: followMissing,
            remove: remove,
          );
          appliedNotice = i18n('favorite_bulk_tags_done', args: {'count': '$changed'});
        }

        if (action.startsWith('room_list_special_')) {
          var role = (await store.roomListPreferences.read()).specialTagId;
          final known = {for (final tag in await store.tags.all()) tag.id};
          if (role == null || !known.contains(role)) {
            if (remove) throw StateError('Special tag unavailable');
            if (!context.mounted || !current()) return;
            role = await _specialTag(context, store, tv, current);
          }
          if (!context.mounted || !current() || role == null) continue;
          await apply([role]);
        } else {
          final tags = await store.tags.all();
          if (!context.mounted || !current()) return;
          if (tv) {
            await pickRoomListTags(
              context,
              tags: tags,
              selected: const [],
              title: i18n(action),
              nativeTv: true,
              allowEmpty: false,
              onSave: apply,
              onCreate: remove
                  ? null
                  : (dialog) async {
                      StoreTag? created;
                      await editRoomListText(
                        dialog,
                        title: i18n('room_tags_new'),
                        nativeTv: true,
                        maxLength: TagStore.maxNameLength,
                        errorKey: 'tag_changes_save_failed',
                        onSave: (name) async {
                          if (!context.mounted || !current()) throw StateError('Organizer context changed');
                          created = await store.tags.add(name.trim());
                          if (created == null) throw StateError('Tag name unavailable');
                          return created!.id;
                        },
                      );
                      return created;
                    },
            );
          } else {
            await showAppDialog<void>(
              context: context,
              builder: (_) => RoomTagPicker(
                store: store,
                room: picked.first,
                tags: tags,
                selected: const {},
                title: i18n(action),
                subtitle: i18n('favorite_selected_count', args: {'count': '${picked.length}'}),
                confirmLabel: i18n('save'),
                allowCreate: !remove,
                onSave: apply,
              ),
            );
          }
        }
      }
      if (!context.mounted || !current()) return;
      error = null;
      // Close cleanly once an organize action commits (BR-118: ends infinite reopen loop).
      if (appliedNotice != null) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger != null) {
          showAppToastOn(messenger, AppToast(appliedNotice!));
        } else {
          AppNavigator.toast(appliedNotice!);
        }
        return;
      }
    } on Object {
      if (!context.mounted || !current()) return;
      error = i18n('room_list_changed');
    }
  }
}

Future<bool> _showManualOrder(
  BuildContext context,
  LiveStore store,
  List<LiveRoom> selected,
  bool Function() current,
  bool tv,
) async {
  if (!context.mounted) return false;
  if (tv) {
    return await showTvDialog<bool>(context, builder: (_) => _ManualOrder(store, selected, current, tv)) ?? false;
  }
  return await showAppDialog<bool>(context: context, builder: (_) => _ManualOrder(store, selected, current, tv)) ??
      false;
}

class _ManualOrder extends StatefulWidget {
  const new(this.store, this.rooms, this.current, this.tv);
  final LiveStore store;
  final List<LiveRoom> rooms;
  final bool Function() current;
  final bool tv;
  @override
  State<_ManualOrder> createState() => _ManualOrderState();
}

class _ManualOrderState extends State<_ManualOrder> {
  late final _rooms = List<LiveRoom>.of(widget.rooms);
  String? _error;
  bool _busy = false;
  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!widget.current()) throw StateError('Stale manual order');
      await widget.store.roomListPreferences.saveManualOrder(_rooms.map((room) => room.identityKey).toList());
      if (mounted) Navigator.pop(context, true);
    } on Object {
      if (mounted) setState(() => _error = i18n('room_list_changed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _move(int index, int delta) => setState(() {
    final room = _rooms.removeAt(index);
    _rooms.insert(index + delta, room);
  });

  void _reorder(int oldIndex, int newIndex) => setState(() {
    final room = _rooms.removeAt(oldIndex);
    _rooms.insert(newIndex, room);
  });

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final child = SizedBox(
      height: MediaQuery.sizeOf(context).height * .4,
      child: Column(
        children: [
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Expanded(
            child: widget.tv
                ? ListView.builder(
                    itemCount: _rooms.length,
                    itemBuilder: (context, index) => Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(roomLabel(_rooms[index])),
                        _action(true, i18n('room_list_move_up'), _busy || index == 0 ? null : () => _move(index, -1)),
                        _action(
                          true,
                          i18n('room_list_move_down'),
                          _busy || index == _rooms.length - 1 ? null : () => _move(index, 1),
                        ),
                      ],
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    itemCount: _rooms.length,
                    onReorderItem: _busy ? (_, _) {} : _reorder,
                    itemBuilder: (context, index) {
                      final room = _rooms[index];
                      return Container(
                        key: ValueKey('manual-order-${room.identityKey}'),
                        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
                        ),
                        child: Row(
                          children: [
                            ReorderableDragStartListener(
                              index: index,
                              enabled: !_busy,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xs),
                                child: Icon(AppIcons.dragHandle, size: 20, color: tokens.inkMuted),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                roomLabel(room),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: tokens.ink),
                              ),
                            ),
                            IconButton(
                              tooltip: i18n('room_list_move_up'),
                              onPressed: _busy || index == 0 ? null : () => _move(index, -1),
                              icon: const Icon(AppIcons.foldUp, size: 18),
                            ),
                            IconButton(
                              tooltip: i18n('room_list_move_down'),
                              onPressed: _busy || index == _rooms.length - 1 ? null : () => _move(index, 1),
                              icon: const Icon(AppIcons.dropDown, size: 18),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
    final actions = [
      if (widget.tv)
        _action(true, i18n('cancel'), _busy ? null : () => Navigator.pop(context))
      else
        DialogCancelButton(enabled: !_busy),
      _action(widget.tv, i18n('save'), _busy ? null : () => unawaited(_save())),
    ];
    return PopScope(
      canPop: !_busy,
      child: widget.tv
          ? TvDialog(title: i18n('room_list_manual_save'), actions: actions, child: child)
          : AppModalDialog(title: i18n('room_list_manual_save'), scrollable: false, content: child, actions: actions),
    );
  }
}

Widget _action(bool tv, String label, VoidCallback? callback) =>
    tv ? TvButton(label: label, onTap: callback) : DialogActionButton(label: label, onPressed: callback);

/// A shared draft text editor; saving calls only the supplied explicit action.
Future<String?> editRoomListText(
  BuildContext context, {
  required String title,
  required Future<String> Function(String) onSave,
  bool nativeTv = false,
  String text = '',
  String hint = '',
  String errorKey = 'room_list_changed',
  int? maxLength,
  bool multiline = false,
}) => nativeTv
    ? showTvDialog<String>(
        context,
        builder: (_) => _TextEditor(title, onSave, text, hint, errorKey, maxLength, tv: nativeTv, multiline: multiline),
      )
    : showAppDialog<String>(
        context: context,
        builder: (_) => _TextEditor(title, onSave, text, hint, errorKey, maxLength, tv: nativeTv, multiline: multiline),
      );

class _TextEditor extends StatefulWidget {
  const new(
    this.title,
    this.save,
    this.text,
    this.hint,
    this.errorKey,
    this.maxLength, {
    required this.tv,
    required this.multiline,
  });
  final String title;
  final String text;
  final String hint;
  final String errorKey;
  final bool tv;
  final bool multiline;
  final int? maxLength;
  final Future<String> Function(String) save;
  @override
  State<_TextEditor> createState() => _TextEditorState();
}

class _TextEditorState extends State<_TextEditor> {
  late final _text = TextEditingController(text: widget.text);
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final value = await widget.save(_text.text);
      if (mounted) Navigator.pop(context, value);
    } on Object {
      if (mounted) setState(() => _error = i18n(widget.errorKey));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editTv() async {
    final value = await TvTextInput.prompt(
      context,
      title: widget.title,
      text: _text.text,
      hint: widget.hint,
      maxLength: widget.maxLength,
    );
    if (mounted && value != null) {
      setState(() {
        _text.text = value;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.tv)
          TvButton(
            label: _text.text.isEmpty ? widget.title : _text.text,
            onTap: _busy ? null : () => unawaited(_editTv()),
          )
        else
          TextField(
            key: const ValueKey('room-list-text-input'),
            controller: _text,
            autofocus: true,
            enabled: !_busy,
            maxLength: widget.maxLength,
            maxLines: widget.multiline ? 5 : 1,
            textInputAction: widget.multiline ? TextInputAction.newline : TextInputAction.done,
            onSubmitted: widget.multiline ? null : (_) => unawaited(_save()),
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(hintText: widget.hint),
          ),
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: widget.tv
                ? TvDialogText(_error!)
                : Text(
                    _error!,
                    key: const ValueKey('room-list-text-error'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
          ),
      ],
    );
    final actions = [
      _action(widget.tv, i18n('cancel'), _busy ? null : () => Navigator.pop(context)),
      _action(widget.tv, i18n('save'), _busy ? null : () => unawaited(_save())),
    ];
    return PopScope(
      canPop: !_busy,
      child: widget.tv
          ? TvDialog(
              title: widget.title,
              actions: actions,
              child: SingleChildScrollView(child: child),
            )
          : SettingsDialogFrame(title: widget.title, autofocus: false, actions: actions, child: child),
    );
  }
}
