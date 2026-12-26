import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/phone_bridge.dart';
import 'package:pure_live/shared/rooms/follow_batch.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';
import 'package:pure_live/tv/settings/tv_order_editor.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';

/// 100% TV-native dark bulk follow button (`TV-135`) replacing mobile
/// `FollowBatchButton(nativeTv: true)` leaks (`showAppOptionDialog`,
/// `_FollowExportDialog`, and touch-only `FollowBatchPage`).
class TvFollowBatchButton extends ConsumerWidget {
  /// Creates the TV-native bulk follow button.
  const new({required this.rooms, this.export = false, this.small = true, this.focusNode, this.onKey, super.key});

  /// Returns the caller's current loaded or filtered room snapshot.
  final List<LiveRoom> Function() rooms;

  /// Whether followed-room QR export is offered alongside selection/import.
  final bool export;

  /// Compact button style.
  final bool small;

  /// Optional focus node.
  final FocusNode? focusNode;

  /// Optional key handler.
  final TvKeyHandler? onKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TvButton(
    focusNode: focusNode,
    onKey: onKey,
    small: small,
    icon: AppIcons.exportFile,
    label: i18n('follow_batch_title'),
    onTap: () => unawaited(showTvFollowBatchActions(context, ref: ref, rooms: rooms(), export: export)),
  );
}

/// Native dark TV bulk-follow menu using [showTvChoice], unified
/// [pickTvStoredRooms], and [PhoneBridge] QR import/export (zero phone modals).
Future<void> showTvFollowBatchActions(
  BuildContext context, {
  required WidgetRef ref,
  required List<LiveRoom> rooms,
  bool export = false,
}) async {
  final snapshot = List<LiveRoom>.unmodifiable(rooms);
  final bridge = PhoneBridge.maybeOf(context);
  final action = await showTvChoice<String>(
    context,
    title: i18n('follow_batch_title'),
    options: [
      TvChoice(
        value: 'select',
        icon: TvIcons.followedMark,
        label: i18n('follow_batch_from_page'),
        description: i18n('follow_batch_current_only'),
      ),
      if (bridge != null) TvChoice(value: 'import', icon: TvIcons.phoneInput, label: i18n('follow_batch_import')),
      if (export && bridge != null)
        TvChoice(value: 'export', icon: AppIcons.exportFile, label: i18n('follow_batch_export')),
    ],
  );
  if (!context.mounted || action == null) return;
  final store = ref.read(storeProvider);
  if (action == 'import' && bridge != null) {
    final values = await bridge.input(
      context,
      PhoneInputRequest(
        title: i18n('follow_batch_import'),
        fields: [
          PhoneInputField(key: 'text', label: i18n('follow_batch_import'), hint: i18n('tv_link_hint'), multiline: true),
        ],
      ),
    );
    final raw = values?['text']?.trim() ?? '';
    if (!context.mounted || raw.isEmpty) return;
    final seeds = parseFollowImport(utf8.encode(raw));
    final imported = <LiveRoom>[
      for (final seed in seeds)
        if (seed.platform.isNotEmpty && seed.roomId.isNotEmpty)
          LiveRoom(platform: seed.platform, roomId: seed.roomId, nick: seed.nick, title: seed.title),
    ];
    if (imported.isEmpty) {
      AppNavigator.toast(i18n('follow_batch_unrecognized'));
      return;
    }
    try {
      final result = await mergeFollowBatch(store.follows, imported);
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
    return;
  }
  if (action == 'export' && bridge != null) {
    final current = {for (final room in await store.follows.all()) room.identityKey: room};
    if (!context.mounted) return;
    final matched = [for (final room in snapshot) ?current[room.identityKey]];
    if (matched.isEmpty) {
      AppNavigator.toast(i18n('follow_batch_unrecognized'));
      return;
    }
    final payload = const JsonEncoder.withIndent('  ').convert(exportFollowBatch(matched));
    await bridge.view(context, title: i18n('follow_batch_export'), text: payload);
    return;
  }
  const limits = FollowBatchLimits();
  final picked = await pickTvStoredRooms(
    context,
    sourceRooms: snapshot,
    initialSource: PickerSource.source,
    maxSelected: limits.maxItems,
  );
  if (!context.mounted || picked == null || picked.isEmpty) return;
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

/// 100% TV-native dark room list sort & organize button (`TV-136`) replacing
/// `RoomListSortButton(nativeTv: true)` and delegating manual room ordering to
/// [TvOrderEditor] instead of raw `Text`+`Wrap`.
class TvRoomSortButton extends StatelessWidget {
  /// Creates the TV-native sort trigger.
  const new({
    required this.store,
    required this.surface,
    required this.rooms,
    this.scopeIdentity,
    this.small = true,
    this.focusNode,
    this.onKey,
    super.key,
  });

  /// Existing database owner.
  final LiveStore store;

  /// Target list surface.
  final RoomListSurface surface;

  /// Current filtered rooms.
  final List<LiveRoom> Function() rooms;

  /// Scope identity guard.
  final Object Function()? scopeIdentity;

  /// Compact button sizing.
  final bool small;

  /// Optional focus node.
  final FocusNode? focusNode;

  /// Optional key handler.
  final TvKeyHandler? onKey;

  @override
  Widget build(BuildContext context) => TvButton(
    focusNode: focusNode,
    onKey: onKey,
    small: small,
    icon: TvIcons.sort,
    label: i18n('room_list_sort'),
    onTap: () => unawaited(
      showTvRoomListSort(context, store: store, surface: surface, rooms: rooms, scopeIdentity: scopeIdentity),
    ),
  );
}

/// Native dark TV sort picker + [TvOrderEditor] manual order dialog (`TV-094`,
/// `TV-136`).
Future<void> showTvRoomListSort(
  BuildContext context, {
  required LiveStore store,
  required RoomListSurface surface,
  required List<LiveRoom> Function() rooms,
  Object Function()? scopeIdentity,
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
    final selected = await showTvChoice<String>(
      context,
      title: i18n('room_list_sort'),
      current: preferences.orderFor(surface).name,
      subtitle: stored
          ? i18n('room_list_scope', args: {'count': '${snapshot.length}'})
          : i18n('room_list_current_loaded'),
      options: [
        for (final order in orders)
          TvChoice(
            value: order.name,
            label: i18n('room_list_order_${order.name}'),
            description: switch (order) {
              RoomListOrder.watchedTime => i18n('room_list_watched_hint'),
              RoomListOrder.followedAt => i18n('room_list_followed_hint'),
              _ => null,
            },
          ),
        if (surface == RoomListSurface.favorites)
          TvChoice(
            value: '@empty-platforms',
            label: preferences.hideEmptyFavoritePlatforms
                ? i18n('favorite_show_empty_platforms')
                : i18n('favorite_hide_empty_platforms'),
            description: i18n('favorite_empty_platforms_hint'),
          ),
      ],
    );
    if (!context.mounted || selected == null || !current()) return;
    if (selected == '@empty-platforms') {
      await store.roomListPreferences.setHideEmptyFavoritePlatforms(!preferences.hideEmptyFavoritePlatforms);
      return;
    }
    final order = RoomListOrder.values.asNameMap()[selected];
    if (order == null) return;
    await store.roomListPreferences.setOrder(surface, order);
    if (order == RoomListOrder.manual && context.mounted && current()) {
      await showTvManualRoomOrder(context, store: store);
    }
  } on Object {
    if (context.mounted) AppNavigator.toast(i18n('room_list_changed'));
  }
}

/// Native TV manual room order editor built directly on [TvOrderEditor]
/// (`TV-094`, `TV-136`).
Future<void> showTvManualRoomOrder(BuildContext context, {required LiveStore store}) async {
  final ordered = await store.follows.all();
  if (!context.mounted) return;
  await showTvDialog<void>(
    context,
    builder: (dialog) => TvDialog(
      key: const ValueKey('tv-manual-room-order'),
      title: i18n('room_list_order_manual'),
      size: TvDialogSize.md,
      actions: [TvButton(label: i18n('close'), onTap: () => Navigator.pop(dialog))],
      child: ordered.isEmpty
          ? TvDialogText(i18n('empty_live_title'))
          : Padding(
              padding: EdgeInsets.only(top: TvScale.of(dialog).px(12)),
              child: SingleChildScrollView(
                child: TvOrderEditor(
                  items: [
                    for (final room in ordered)
                      TvOrderItem(
                        id: room.identityKey,
                        label: '${room.displayNick(platformName(room.platform))} · ${platformName(room.platform)}',
                        leading: PlatformLogo(room.platform, size: TvScale.of(dialog).px(22)),
                      ),
                  ],
                  hidden: const {},
                  canHide: false,
                  lastShownMessage: i18n('tv_menu_keep_one'),
                  onChanged: (ids, _) => unawaited(store.roomListPreferences.saveManualOrder(ids)),
                ),
              ),
            ),
    ),
  );
}

/// TV-native dark Search Scope dialog (`TV-034`) replacing leaked touch-first
/// mobile `showSearchScopePanel`. Returns the updated set of excluded site IDs.
Future<Set<String>> showTvSearchScopeDialog(
  BuildContext context, {
  required List<LiveSite> sites,
  required Set<String> excluded,
}) async {
  final result = await showTvDialog<Set<String>>(
    context,
    builder: (_) => _TvSearchScopeDialog(sites: sites, excluded: excluded),
  );
  return result ?? excluded;
}

class _TvSearchScopeDialog extends StatefulWidget {
  const new({required this.sites, required this.excluded});
  final List<LiveSite> sites;
  final Set<String> excluded;
  @override
  State<_TvSearchScopeDialog> createState() => _TvSearchScopeDialogState();
}

class _TvSearchScopeDialogState extends State<_TvSearchScopeDialog> {
  late Set<String> _excluded = {
    for (final site in widget.sites)
      if (widget.excluded.contains(site.id)) site.id,
  };

  void _toggle(String id) {
    final next = Set<String>.of(_excluded);
    if (!next.remove(id)) {
      if (next.length + 1 >= widget.sites.length) {
        AppNavigator.toast(i18n('at_least_one_platform_required'));
        return;
      }
      next.add(id);
    }
    setState(() => _excluded = next);
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    return PopScope<Set<String>>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _excluded);
      },
      child: TvDialog(
        key: const ValueKey('tv-search-scope-dialog'),
        title: i18n('search_scope_title'),
        size: TvDialogSize.md,
        actions: [
          TvButton(
            key: const ValueKey('tv-search-scope-all'),
            label: i18n('tv_all_platforms'),
            onTap: () => setState(() => _excluded = {}),
          ),
          TvButton(
            key: const ValueKey('tv-search-scope-close'),
            label: i18n('confirm'),
            kind: TvButtonKind.primary,
            onTap: () => Navigator.pop(context, _excluded),
          ),
        ],
        child: Padding(
          padding: EdgeInsets.only(top: scale.px(12)),
          child: Scrollbar(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, site) in widget.sites.indexed)
                    TvOptionRow(
                      key: ValueKey('tv-scope-site-${site.id}'),
                      label: platformName(site.id, fallback: site.name),
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TvTick(ticked: !_excluded.contains(site.id)),
                          SizedBox(width: scale.px(10)),
                          PlatformLogo(site.id, size: scale.px(20)),
                        ],
                      ),
                      autofocus: index == 0,
                      onTap: () => _toggle(site.id),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Native dark TV WatchJournal detail viewer (`TV-118`) replacing leaked mobile
/// `showWatchJournal` sheet inside `TvRoomDialog`.
Future<void> showTvWatchJournalDialog(BuildContext context, {required LiveStore store, required LiveRoom room}) async {
  final entries = await store.watchJournal.watch(roomKey: WatchJournalStore.keyOf(room), count: 50).first;
  if (!context.mounted) return;
  await showTvDialog<void>(
    context,
    builder: (dialog) {
      final scale = TvScale.of(dialog);
      final palette = TvTheme.of(dialog);
      return TvDialog(
        key: const ValueKey('tv-watch-journal-dialog'),
        title: i18n('watch_journal_title'),
        subtitle: '${room.displayNick(platformName(room.platform))} · ${platformName(room.platform)}',
        size: TvDialogSize.md,
        actions: [
          TvButton(
            label: i18n('close'),
            kind: TvButtonKind.primary,
            autofocus: true,
            onTap: () => Navigator.pop(dialog),
          ),
        ],
        child: Padding(
          padding: EdgeInsets.only(top: scale.px(14)),
          child: entries.isEmpty
              ? TvDialogText(i18n('empty_live_title'))
              : Scrollbar(
                  child: SingleChildScrollView(
                    child: TvSettingsGroup(
                      children: [
                        for (final (index, entry) in entries.indexed)
                          TvSettingsRow(
                            id: 'journal-$index',
                            icon: AppIcons.watchHistory,
                            title: entry.label.isEmpty ? room.displayNick(platformName(room.platform)) : entry.label,
                            subtitle: watchJournalTime(entry.at),
                            trailing: (context, _) =>
                                Text(entry.kind.name, style: scale.font(TvTextSize.small, color: palette.accent)),
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
}
