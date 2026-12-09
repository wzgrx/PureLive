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
import 'package:pure_live/shared/rooms/related_rooms_controller.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_text_resolver.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// A selected destination with its explicit association group for room swipes.
typedef RelatedRoomOpen = ({LiveRoom room, List<LiveRoom> group});

/// Opens association management. A room page supplies its existing in-place
/// switch callback; cards use the established ordinary navigation path.
Future<void> showRelatedRooms(
  BuildContext context, {
  required LiveStore store,
  required LiveRoom room,
  void Function(LiveRoom room, List<LiveRoom> group)? onOpen,
  Future<LiveRoom?> Function(String text, CancelToken cancel)? resolve,
}) async {
  final picked = await showAppDialog<RelatedRoomOpen>(
    context: context,
    builder: (_) => RelatedRoomsDialog(store: store, room: room, resolve: resolve),
  );
  if (!context.mounted || picked == null) return;
  if (onOpen != null) {
    onOpen(picked.room, picked.group);
  } else {
    await AppNavigator.toLiveRoomDetail(liveRoom: picked.room, playlist: picked.group);
  }
}

/// Ordinary-client wrapper over the shared preview/confirmation/store owner.
class RelatedRoomsDialog extends ConsumerStatefulWidget {
  /// Creates management for a durable room identity.
  const new({required this.store, required this.room, this.resolve, super.key});

  /// Shared independent local storage.
  final LiveStore store;

  /// Current anchor, followed or not.
  final LiveRoom room;

  /// Optional integration boundary for offline validation and other inputs.
  final Future<LiveRoom?> Function(String text, CancelToken cancel)? resolve;
  @override
  ConsumerState<RelatedRoomsDialog> createState() => _RelatedRoomsDialogState();
}

class _RelatedRoomsDialogState extends ConsumerState<RelatedRoomsDialog> {
  final TextEditingController _input = TextEditingController();
  late final RelatedRoomsController _owner = RelatedRoomsController(
    room: widget.room,
    tools: widget.store.roomTools,
    resolve: widget.resolve ?? _resolve,
  );
  bool _opening = false;
  Future<LiveRoom?> _resolve(String text, CancelToken cancel) => resolveRoomReferenceText(
    text,
    links: LinkParser(ref.read(sitesProvider), ref.read(appServicesProvider).http),
    sites: ref.read(sitesProvider),
    follows: widget.store.follows,
    cancel: cancel,
  );
  @override
  void dispose() {
    _owner.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _confirm(RelatedRoomProposal? proposal) async {
    if (!mounted || proposal == null) return;
    final target = proposal.room;
    final message = i18n(
      'room_related_confirm_text',
      args: {
        'name': target.nick.isEmpty ? target.roomId : target.nick,
        'platform': platformName(target.platform),
        'id': target.roomId,
      },
    );
    final yes = await showAppConfirmDialog(
      context: context,
      key: const ValueKey('room-related-confirm'),
      title: i18n('room_related_confirm_title'),
      message: proposal.mergesGroups
          ? '$message\n${i18n('room_related_merge_hint', args: {'count': '${proposal.memberCount}'})}'
          : message,
      confirmLabel: i18n('room_related_add'),
      confirmKey: const ValueKey('room-related-commit'),
    );
    if (!mounted || !yes) return;
    if (await _owner.commit(proposal) && mounted) {
      _input.clear();
      AppNavigator.toast(i18n('room_related_added'));
    }
  }

  Future<void> _parse() async => await _confirm(await _owner.prepareText(_input.text));
  Future<void> _pick(PickerSource source) async {
    _owner.cancelPending();
    final chosen = await pickStoredRoom(
      context,
      initialSource: source,
      keyPrefix: 'related-room',
      excludedKeys: {widget.room.identityKey, for (final room in _owner.rooms) room.identityKey},
    );
    if (!mounted || chosen == null) return;
    await _confirm(await _owner.prepareRoom(chosen));
  }

  Future<void> _remove(LiveRoom target) async {
    final yes = await showAppConfirmDialog(
      context: context,
      title: i18n('room_related_remove'),
      message: i18n('room_related_remove_text', args: {'name': target.nick.isEmpty ? target.roomId : target.nick}),
      confirmLabel: i18n('room_related_remove'),
      danger: true,
      confirmKey: const ValueKey('room-related-remove-confirm'),
    );
    if (!mounted || !yes) return;
    if (await _owner.remove(target) && mounted) AppNavigator.toast(i18n('room_related_removed'));
  }

  void _open(LiveRoom target) {
    if (_opening || _owner.mutating || !_owner.rooms.any(target.hasSameIdentity)) return;
    _opening = true;
    _owner.cancelPending();
    Navigator.pop(context, (room: target, group: List<LiveRoom>.unmodifiable([widget.room, ..._owner.rooms])));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _owner,
    builder: (context, _) {
      final theme = Theme.of(context);
      final styles = context.textStyles;
      return AppDialog(
        key: const ValueKey('room-related-dialog'),
        title: i18n('room_related_title'),
        wide: true,
        busy: _owner.mutating,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${platformName(widget.room.platform)} · ${widget.room.nick.isEmpty ? widget.room.roomId : widget.room.nick}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: styles.t13Muted,
            ),
            const SizedBox(height: 12),
            if (_owner.loading)
              const LinearProgressIndicator()
            else if (_owner.rooms.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(i18n('room_related_empty'), style: styles.t14Muted),
              ),
            for (final target in _owner.rooms)
              ListTile(
                key: ValueKey('related-room-${target.identityKey}'),
                contentPadding: EdgeInsets.zero,
                leading: _RelatedAvatar(room: target, size: 40),
                title: Text(
                  target.nick.isEmpty ? target.roomId : target.nick,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${platformName(target.platform)} · ${target.roomId}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: SiteIds.isRetired(target.platform) || _owner.mutating ? null : () => _open(target),
                trailing: IconButton(
                  key: ValueKey('related-remove-${target.identityKey}'),
                  tooltip: i18n('room_related_remove'),
                  onPressed: _owner.mutating ? null : () => unawaited(_remove(target)),
                  icon: const Icon(AppIcons.close),
                ),
              ),
            if (_owner.error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(i18n(error), style: styles.t13.copyWith(color: theme.colorScheme.error)),
                    ),
                    if (error == 'room_related_read_failed')
                      TextButton(onPressed: _owner.retry, child: Text(i18n('retry'))),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('room-related-input'),
              controller: _input,
              enabled: !_owner.mutating,
              maxLength: 8192,
              onChanged: (_) => _owner.cancelPending(),
              onSubmitted: (_) => unawaited(_parse()),
              decoration: dialogFieldDecoration(
                context,
                label: i18n('room_related_link'),
                hint: i18n('room_related_link_hint'),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('room-related-follows'),
                  onPressed: _owner.mutating ? null : () => unawaited(_pick(PickerSource.follows)),
                  icon: const Icon(AppIcons.homeFavorites, size: 18),
                  label: Text(i18n('room_related_from_follows')),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('room-related-history'),
                  onPressed: _owner.mutating ? null : () => unawaited(_pick(PickerSource.history)),
                  icon: const Icon(AppIcons.watchHistory, size: 18),
                  label: Text(i18n('room_related_from_history')),
                ),
              ],
            ),
          ],
        ),
        actions: [
          DialogCancelButton(label: i18n('close'), enabled: !_owner.mutating),
          DialogActionButton(
            key: const ValueKey('room-related-parse'),
            label: i18n('room_related_parse'),
            busy: _owner.busy,
            onPressed: _owner.mutating || _input.text.trim().isEmpty ? null : () => unawaited(_parse()),
          ),
        ],
      );
    },
  );
}

/// Compact quick switches in the existing room-details panel, using its player.
class RelatedRoomSummary extends StatefulWidget {
  /// Creates the same summary for all ordinary layouts.
  const new({required this.store, required this.room, this.onOpen, super.key});

  /// Shared storage.
  final LiveStore store;

  /// Current anchor.
  final LiveRoom room;

  /// Existing in-place room switch callback, if this is a player page.
  final void Function(LiveRoom room, List<LiveRoom> group)? onOpen;
  @override
  State<RelatedRoomSummary> createState() => _RelatedRoomSummaryState();
}

class _RelatedRoomSummaryState extends State<RelatedRoomSummary> {
  late Stream<List<LiveRoom>> _rooms = widget.store.roomTools.watchRelated(widget.room);
  @override
  void didUpdateWidget(RelatedRoomSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.store, widget.store) || !widget.room.hasSameIdentity(oldWidget.room)) {
      _rooms = widget.store.roomTools.watchRelated(widget.room);
    }
  }

  void _open(LiveRoom target, List<LiveRoom> rooms) {
    final group = [widget.room, ...rooms];
    final action = widget.onOpen;
    if (action != null) {
      action(target, group);
    } else {
      unawaited(AppNavigator.toLiveRoomDetail(liveRoom: target, playlist: group));
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<LiveRoom>>(
    stream: _rooms,
    builder: (context, snapshot) {
      final rooms = snapshot.data ?? const <LiveRoom>[];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(i18n('room_related_title'), style: Theme.of(context).textTheme.titleSmall)),
              TextButton(
                key: const ValueKey('room-related-manage'),
                onPressed: () =>
                    unawaited(showRelatedRooms(context, store: widget.store, room: widget.room, onOpen: widget.onOpen)),
                child: Text(i18n('room_related_manage')),
              ),
            ],
          ),
          if (rooms.isEmpty)
            Text(
              i18n(snapshot.hasError ? 'room_related_read_failed' : 'room_related_empty'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final target in rooms.take(3))
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: ActionChip(
                    key: ValueKey('related-quick-${target.identityKey}'),
                    avatar: _RelatedAvatar(room: target, size: 28),
                    avatarBoxConstraints: const BoxConstraints.tightFor(width: 28, height: 28),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 28),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: 1,
                        child: Text(
                          target.nick.isEmpty ? target.roomId : target.nick,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    onPressed: SiteIds.isRetired(target.platform) ? null : () => _open(target, rooms),
                  ),
                ),
              if (rooms.length > 3)
                ActionChip(
                  label: Text(i18n('room_related_more', args: {'count': '${rooms.length}'})),
                  onPressed: () => unawaited(
                    showRelatedRooms(context, store: widget.store, room: widget.room, onOpen: widget.onOpen),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// The stored avatar and source identity, with the same cached image/fallback
/// policy as ordinary room cards. This does not resolve or refresh a room.
class _RelatedAvatar extends StatelessWidget {
  const new({required this.room, required this.size});
  final LiveRoom room;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final badge = size <= 28 ? 12.0 : 16.0;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          CommonAvatar(
            avatarUrl: room.avatar,
            fallbackName: room.nick.isEmpty ? room.roomId : room.nick,
            radius: size / 2,
          ),
          PositionedDirectional(
            end: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.surface, width: 1.5),
              ),
              child: Padding(
                padding: const EdgeInsets.all(1.5),
                child: PlatformLogo(room.platform, size: badge),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
