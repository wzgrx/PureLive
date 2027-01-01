import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/archive_navigation.dart';
import 'package:pure_live/shared/rooms/related_rooms.dart';
import 'package:pure_live/shared/rooms/room_automation_manager.dart';
import 'package:pure_live/shared/rooms/room_notes.dart';
import 'package:pure_live/shared/rooms/room_schedule_dialog.dart';
import 'package:pure_live/shared/rooms/room_tags_dialog.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/rooms/saved_queue_add.dart';
import 'package:pure_live/shared/rooms/share_code.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';

/// A page's own entry in the room dialog (the history page's "remove").
@immutable
final class RoomMenuAction {
  /// Creates the entry.
  const new({
    required this.key,
    required this.icon,
    required this.label,
    required this.onSelected,
    this.danger = false,
  });

  /// The entry's widget key (tests find it by this).
  final Key key;

  /// Its icon.
  final IconData icon;

  /// Its words.
  final String label;

  /// Runs after the dialog has closed.
  final VoidCallback onSelected;

  /// Drawn in the error colour (removing something).
  final bool danger;
}

enum _Choice { automation, follow, unfollow, tags, share, schedule, note, related, archive, queue, journal }

/// The dialog of a room card, the same on every card page and client
/// (3.x `RoomCard.onLongPress`, also on right click; docs/A-界面设计/A09-浏览界面/A09.1-房间卡片,
/// choice A1: a dialog in the middle of the screen, like 3.x).
///
/// The platform's logo, the streamer and "platform · room id" ([detail]
/// under them: the history page's watch time), the whole title, "分享" and
/// "设置标签" with their words (c10), the page's own [actions], then "关闭"
/// and the follow pill of the live room's app bar (c11): following closes
/// the dialog and says so; unfollowing asks first (on top of the dialog)
/// and can be undone from the toast. Setting the tags of a room not
/// followed offers to follow it first (tags belong to follows).
///
/// [onOpen] is kept for callers that open rooms their own way; the dialog
/// has no "open" entry (3.x had none: a tap on the card opens the room).
Future<void> showRoomMenu(
  BuildContext context, {
  required LiveStore store,
  required LiveRoom room,
  VoidCallback? onOpen,
  String? detail,
  List<RoomMenuAction> actions = const [],
  List<LiveRoom> sourceRooms = const [],
}) async {
  final source = List<LiveRoom>.unmodifiable(sourceRooms.isEmpty ? [room] : sourceRooms);
  final picked = await showAppDialog<Object>(
    context: context,
    builder: (dialogContext) => _RoomMenu(follows: store.follows, room: room, detail: detail, actions: actions),
  );
  if (!context.mounted) return;
  switch (picked) {
    case _Choice.follow:
      await followRoom(store, room);
    case _Choice.unfollow:
      await unfollowRoom(context, store: store, room: room, confirmed: true);
    case _Choice.tags:
      await editRoomTags(context, store: store, room: room);
    case _Choice.share:
      await shareRoom(room, origin: shareOrigin(context));
    case _Choice.automation:
      await showRoomAutomationManager(context, sourceRooms: source, live: true);
    case _Choice.schedule:
      await showRoomAppointmentMenu(context, store.roomSchedules, room);
    case _Choice.note:
      await editRoomNote(context, store: store, room: room);
    case _Choice.journal:
      await showWatchJournal(context, store: store, room: room);
    case _Choice.queue:
      await addSavedQueueRooms(store, [room]);
    case _Choice.archive:
      await openReplayArchives(context, room: room);
    case _Choice.related:
      await showRelatedRooms(context, store: store, room: room);
    case final RoomMenuAction action:
      action.onSelected();
  }
}

class _RoomMenu extends StatefulWidget {
  const new({required this.follows, required this.room, required this.detail, required this.actions});

  final FollowStore follows;
  final LiveRoom room;
  final String? detail;
  final List<RoomMenuAction> actions;

  @override
  State<_RoomMenu> createState() => _RoomMenuState();
}

class _RoomMenuState extends State<_RoomMenu> {
  bool _moreOpen = false;

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final name = room.displayNick(platformName(room.platform));
    final title = room.title.trim();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final muted = styles.t14.regular.copyWith(color: tokens.inkSecondary, height: 1.4).tabular;
    final hasRef = RoomToolsStore.reference(room) != null;

    void pick(Object choice) => Navigator.pop(context, choice);

    Future<void> askUnfollow() async {
      if (await confirmUnfollowRoom(context, name: name) && context.mounted) pick(_Choice.unfollow);
    }

    Widget actionButton(CardDialogAction action) => OutlinedButton.icon(
      key: action.key,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        backgroundColor: tokens.surface2,
        foregroundColor: action.danger ? scheme.error : scheme.primary,
        side: BorderSide(color: action.danger ? scheme.error.withValues(alpha: 0.35) : tokens.borderSubtle),
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
        textStyle: styles.t14.emphasis,
      ),
      onPressed: action.onPressed,
      icon: Icon(action.icon, size: 18),
      label: Text(action.label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );

    final primaryRows = <List<CardDialogAction>>[
      [
        CardDialogAction(
          key: const ValueKey('room-menu-share'),
          icon: AppIcons.share,
          label: i18n('share'),
          onPressed: () => pick(_Choice.share),
        ),
        CardDialogAction(
          key: const ValueKey('room-menu-tags'),
          icon: AppIcons.tag,
          label: i18n('room_menu_set_tags'),
          onPressed: () => pick(_Choice.tags),
        ),
      ],
      if (hasRef)
        [
          CardDialogAction(
            key: const ValueKey('room-menu-queue'),
            icon: AppIcons.add,
            label: i18n('room_queue_add_confirm'),
            onPressed: () => pick(_Choice.queue),
          ),
        ],
      for (final action in widget.actions)
        [
          CardDialogAction(
            key: action.key,
            icon: action.icon,
            label: action.label,
            danger: action.danger,
            onPressed: () => pick(action),
          ),
        ],
    ];

    final secondaryRows = <List<CardDialogAction>>[
      [
        CardDialogAction(
          key: const ValueKey('room-menu-watch-journal'),
          icon: AppIcons.settingsLog,
          label: i18n('watch_journal_title'),
          onPressed: () => pick(_Choice.journal),
        ),
      ],
      if (hasRef)
        [
          CardDialogAction(
            key: const ValueKey('room-menu-note'),
            icon: AppIcons.edit,
            label: i18n('room_note_title'),
            onPressed: () => pick(_Choice.note),
          ),
          CardDialogAction(
            key: const ValueKey('room-menu-related'),
            icon: AppIcons.openLink,
            label: i18n('room_related_title'),
            onPressed: () => pick(_Choice.related),
          ),
        ],
      if (supportsRoomArchives(room))
        [
          CardDialogAction(
            key: const ValueKey('room-menu-replay'),
            icon: AppIcons.play,
            label: i18n('replay_load'),
            onPressed: () => pick(_Choice.archive),
          ),
        ],
      if (!SiteIds.isRetired(room.platform))
        [
          CardDialogAction(
            key: const ValueKey('room-menu-appointment'),
            icon: AppIcons.sleepTimer,
            label: i18n('room_schedule_title'),
            onPressed: () => pick(_Choice.schedule),
          ),
        ],
      if (hasRef)
        [
          CardDialogAction(
            key: const ValueKey('room-menu-automation'),
            icon: TvIcons.liveInterruption,
            label: i18n('room_live_open_title'),
            onPressed: () => pick(_Choice.automation),
          ),
        ],
    ];

    return AppModalDialog(
      key: const ValueKey('room-menu'),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: AppSpacing.sm,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.surface2,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: ClipRRect(borderRadius: AppRadii.xs, child: PlatformLogo(room.platform)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      key: const ValueKey('card-dialog-title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: styles.t16.emphasis.copyWith(color: tokens.ink),
                    ),
                    SelectableText(
                      i18n('room_menu_subtitle', args: {'platform': platformName(room.platform), 'id': room.roomId}),
                      key: const ValueKey('card-dialog-subtitle'),
                      maxLines: 1,
                      style: muted,
                    ),
                    if (widget.detail case final text? when text.isNotEmpty)
                      Text(text, key: const ValueKey('card-dialog-detail'), style: muted),
                  ],
                ),
              ),
            ],
          ),
          Container(
            key: const ValueKey('card-dialog-body'),
            margin: const EdgeInsets.only(top: AppSpacing.md),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            decoration: BoxDecoration(
              color: tokens.surface2,
              borderRadius: AppRadii.md,
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Text(
              title.isEmpty ? i18n('untitled_room') : title,
              style: styles.t14.regular.copyWith(color: tokens.ink, height: 1.45),
            ),
          ),
          for (final (index, row) in primaryRows.indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? AppSpacing.md : AppSpacing.xs),
              child: Row(
                spacing: AppSpacing.xs,
                children: [for (final action in row) Expanded(child: actionButton(action))],
              ),
            ),
          if (secondaryRows.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: InkWell(
                key: const ValueKey('room-menu-more-toggle'),
                borderRadius: AppRadii.sm,
                onTap: () => setState(() => _moreOpen = !_moreOpen),
                child: Container(
                  constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: tokens.borderSubtle)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          i18n('webdav_more_actions'),
                          style: styles.t14.emphasis.copyWith(color: tokens.inkSecondary),
                        ),
                      ),
                      Icon(_moreOpen ? AppIcons.foldUp : AppIcons.dropDown, size: 20, color: tokens.inkSecondary),
                    ],
                  ),
                ),
              ),
            ),
            if (_moreOpen)
              for (final row in secondaryRows)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Row(
                    spacing: AppSpacing.xs,
                    children: [for (final action in row) Expanded(child: actionButton(action))],
                  ),
                ),
          ],
        ],
      ),
      actions: [
        DialogCancelButton(key: const ValueKey('card-dialog-close'), label: i18n('close')),
        StreamBuilder<bool>(
          stream: widget.follows.watchContains(room),
          builder: (context, snapshot) {
            final followed = snapshot.data ?? false;
            return FollowPill(
              key: const ValueKey('room-menu-follow'),
              followed: followed,
              followLabel: i18n('follow'),
              followedLabel: i18n('followed'),
              onPressed: snapshot.hasData ? () => followed ? unawaited(askUnfollow()) : pick(_Choice.follow) : null,
            );
          },
        ),
      ],
    );
  }
}

/// Asks whether to unfollow [name] (U.4a c12: one kind of confirmation for
/// follow and unfollow, the main button saying what it does, in red).
Future<bool> confirmUnfollowRoom(BuildContext context, {required String name}) => showAppConfirmDialog(
  context: context,
  key: const ValueKey('unfollow-dialog'),
  title: i18n('unfollow'),
  message: i18n('unfollow_message', args: {'name': name}),
  confirmLabel: i18n('unfollow'),
  danger: true,
  confirmKey: const ValueKey('unfollow-confirm'),
);

/// Follows [room] and says so; false when it could not be stored.
Future<bool> followRoom(LiveStore store, LiveRoom room) async {
  final name = room.displayNick(platformName(room.platform));
  try {
    if (!await store.follows.add(room) && !await store.follows.contains(room)) {
      AppNavigator.toast(i18n('get_room_info_failed_retry'));
      return false;
    }
    AppNavigator.toast(i18n('room_followed', args: {'name': name}));
    return true;
  } on Object catch (error, stack) {
    log('Follow failed', name: 'RoomMenu', error: error, stackTrace: stack);
    AppNavigator.toast(i18n('favorite_changes_save_failed'));
    return false;
  }
}

/// Unfollows [room] after asking (3.x `FollowButton`; [confirmed] when the
/// caller asked already); the toast's "撤销" can put it back in its place.
/// [stillCurrent] lets a room-scoped caller withdraw consent during the read.
/// Completes with whether it was unfollowed.
Future<bool> unfollowRoom(
  BuildContext context, {
  required LiveStore store,
  required LiveRoom room,
  bool confirmed = false,
  bool Function()? stillCurrent,
}) async {
  final name = room.displayNick(platformName(room.platform));
  if (!confirmed && !await confirmUnfollowRoom(context, name: name)) return false;
  if (!context.mounted) return false;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final before = await store.follows.all();
    final index = before.indexWhere(room.hasSameIdentity);
    if (index < 0 || !context.mounted || !(stillCurrent?.call() ?? true)) return false;
    final stored = before[index];
    if (!await store.follows.remove(room)) return false;
    final message = i18n('room_unfollowed', args: {'name': name});
    final undoLabel = i18n('room_undo');
    void restore() => unawaited(_restore(store, stored, index));
    if (context.mounted && LiveIslandScope.maybeOf(context) != null) {
      LiveIsland.showUndo(context, message: message, undoLabel: undoLabel, onUndo: restore);
    } else if (messenger != null && messenger.mounted) {
      showAppToastOn(messenger, AppToast(message, actionLabel: undoLabel, onAction: restore));
    } else {
      AppNavigator.showToast(AppToast(message, actionLabel: undoLabel, onAction: restore));
    }
    return true;
  } on Object catch (error, stack) {
    log('Unfollow failed', name: 'RoomMenu', error: error, stackTrace: stack);
    AppNavigator.toast(i18n('favorite_changes_save_failed'));
    return false;
  }
}

Future<void> _restore(LiveStore store, LiveRoom room, int index) async {
  try {
    await store.follows.mutate((rooms) {
      if (rooms.any(room.hasSameIdentity)) return rooms;
      return rooms..insert(index < 0 ? rooms.length : index.clamp(0, rooms.length), room);
    });
  } on Object catch (error, stack) {
    log('Undo unfollow failed', name: 'RoomMenu', error: error, stackTrace: stack);
    AppNavigator.toast(i18n('favorite_changes_save_failed'));
  }
}

/// Shares [room]'s share code (3.x `ShareCommandHandler.onShareRoomPressed`):
/// the system share sheet on phones once the app has one
/// ([SystemShare.sheet]), else the code is copied. An iPad's sheet points
/// at [origin] (what was tapped, [shareOrigin]).
Future<bool> shareRoom(LiveRoom room, {Rect? origin}) async {
  final code = encodeRoomShareCode(room);
  if (code.isEmpty) {
    AppNavigator.toast(i18n('share_failed'));
    return false;
  }
  // The clipboard check does not offer the user's own code back (3.x
  // `ShareCommandHandler._rememberText`).
  OwnClipboardTexts.remember(code);
  try {
    final sheet = SystemShare.sheet;
    if (sheet != null && (Platform.isAndroid || Platform.isIOS)) return await sheet(code, origin: origin);
    await Clipboard.setData(ClipboardData(text: code));
    AppNavigator.toast(i18n('copied_to_clipboard'));
    return true;
  } on Object catch (error, stack) {
    log('Room share failed', name: 'RoomMenu', error: error, stackTrace: stack);
    AppNavigator.toast(i18n('share_failed'));
    return false;
  }
}

/// Chooses the tags of [room] (3.x `_showTagSelectionGridModal`,
/// U.4a c13). A room not followed is offered to be followed first in one
/// dialog whose button says so ("关注并设置标签", c10, c12).
Future<void> editRoomTags(BuildContext context, {required LiveStore store, required LiveRoom room}) async {
  if (!await store.follows.contains(room)) {
    if (!context.mounted) return;
    final name = room.displayNick(platformName(room.platform));
    final follow = await showAppConfirmDialog(
      context: context,
      key: const ValueKey('room-tags-ask'),
      title: i18n('room_tags_follow_title'),
      message: i18n('room_tags_follow_message', args: {'name': name}),
      confirmLabel: i18n('room_tags_follow_confirm'),
      confirmKey: const ValueKey('room-tags-follow'),
    );
    if (!follow || !await followRoom(store, room)) return;
  }
  final List<StoreTag> tags;
  final Set<String> selected;
  try {
    tags = await store.tags.all();
    selected = (await store.tags.tagsOf(room)).toSet();
  } on Object catch (error, stack) {
    log('Reading tags failed', name: 'RoomMenu', error: error, stackTrace: stack);
    AppNavigator.toast(i18n('tag_changes_save_failed'));
    return;
  }
  if (!context.mounted) return;
  await showAppDialog<void>(
    context: context,
    builder: (_) => RoomTagPicker(store: store, room: room, tags: tags, selected: selected),
  );
}
