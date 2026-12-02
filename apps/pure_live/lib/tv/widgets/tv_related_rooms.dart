import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/related_rooms.dart';
import 'package:pure_live/shared/rooms/related_rooms_controller.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_text_resolver.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_room_row.dart';
import 'package:pure_live/tv/widgets/tv_stored_room_picker.dart';

/// Returns a destination to the caller's existing TV playback owner.
Future<RelatedRoomOpen?> showTvRelatedRooms(
  BuildContext context, {
  required LiveStore store,
  required LiveRoom room,
  Future<LiveRoom?> Function(String, CancelToken)? resolve,
}) => showTvDialog<RelatedRoomOpen>(
  context,
  builder: (_) => TvRelatedRoomsDialog(store: store, room: room, resolve: resolve),
);

/// TV input/focus wrapper over the same association controller and transactions.
class TvRelatedRoomsDialog extends ConsumerStatefulWidget {
  /// Creates management for the current anchor.
  const new({required this.store, required this.room, this.resolve, super.key});

  /// Shared local data.
  final LiveStore store;

  /// Current room.
  final LiveRoom room;

  /// Optional bounded resolver boundary.
  final Future<LiveRoom?> Function(String, CancelToken)? resolve;
  @override
  ConsumerState<TvRelatedRoomsDialog> createState() => _TvRelatedRoomsDialogState();
}

class _TvRelatedRoomsDialogState extends ConsumerState<TvRelatedRoomsDialog> {
  late final RelatedRoomsController _owner = RelatedRoomsController(
    room: widget.room,
    tools: widget.store.roomTools,
    resolve: widget.resolve ?? _resolve,
  );
  String _text = '';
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
    super.dispose();
  }

  Future<void> _confirm(RelatedRoomProposal? proposal) async {
    if (!mounted || proposal == null) return;
    final target = proposal.room;
    final text = i18n(
      'room_related_confirm_text',
      args: {
        'name': target.nick.isEmpty ? target.roomId : target.nick,
        'platform': platformName(target.platform),
        'id': target.roomId,
      },
    );
    final yes = await showTvConfirm(
      context,
      title: i18n('room_related_confirm_title'),
      message: proposal.mergesGroups
          ? '$text\n${i18n('room_related_merge_hint', args: {'count': '${proposal.memberCount}'})}'
          : text,
      confirmLabel: i18n('room_related_add'),
    );
    if (!mounted || !yes) return;
    if (await _owner.commit(proposal) && mounted) setState(() => _text = '');
  }

  Future<void> _parse() async => await _confirm(await _owner.prepareText(_text));
  Future<void> _pick(PickerSource source) async {
    _owner.cancelPending();
    final chosen = await pickTvStoredRoom(
      context,
      store: widget.store,
      initialSource: source,
      excludedKeys: {widget.room.identityKey, for (final room in _owner.rooms) room.identityKey},
    );
    if (!mounted || chosen == null) return;
    await _confirm(await _owner.prepareRoom(chosen));
  }

  Future<void> _remove(LiveRoom target) async {
    final yes = await showTvConfirm(
      context,
      title: i18n('room_related_remove'),
      message: i18n('room_related_remove_text', args: {'name': target.nick.isEmpty ? target.roomId : target.nick}),
      confirmLabel: i18n('room_related_remove'),
      danger: true,
    );
    if (mounted && yes) await _owner.remove(target);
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
      final scale = TvScale.of(context);
      final palette = TvTheme.of(context);
      return PopScope(
        canPop: !_owner.mutating,
        child: TvDialog(
          key: const ValueKey('tv-related-dialog'),
          title: i18n('room_related_title'),
          subtitle:
              '${platformName(widget.room.platform)} · ${widget.room.nick.isEmpty ? widget.room.roomId : widget.room.nick}',
          subtitleMaxLines: 1,
          width: 640,
          actions: [
            TvButton(
              key: const ValueKey('tv-related-close'),
              label: i18n('close'),
              onTap: _owner.mutating ? null : () => Navigator.pop(context),
            ),
            TvButton(
              key: const ValueKey('tv-related-parse'),
              label: i18n('room_related_parse'),
              kind: TvButtonKind.primary,
              onTap: _owner.busy || _text.trim().isEmpty ? null : () => unawaited(_parse()),
            ),
          ],
          child: SingleChildScrollView(
            padding: EdgeInsets.all(scale.px(8)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: scale.px(12)),
                if (_owner.loading || _owner.busy) const LinearProgressIndicator(),
                if (!_owner.loading && _owner.rooms.isEmpty)
                  Text(i18n('room_related_empty'), style: scale.font(TvTextSize.body, color: palette.textSecondary)),
                for (final target in _owner.rooms)
                  Padding(
                    padding: EdgeInsets.only(bottom: scale.px(8)),
                    child: TvRoomRow(
                      key: ValueKey('tv-related-${target.identityKey}'),
                      room: target,
                      subtitle: '${platformName(target.platform)} · ${target.roomId}',
                      onTap: _owner.mutating || SiteIds.isRetired(target.platform) ? null : () => _open(target),
                      onLongPress: _owner.mutating ? null : () => unawaited(_remove(target)),
                    ),
                  ),
                if (_owner.rooms.isNotEmpty)
                  Text(i18n('room_related_tv_hint'), style: scale.font(TvTextSize.small, color: palette.textSecondary)),
                if (_owner.error case final error?) ...[
                  Text(i18n(error), style: scale.font(TvTextSize.small, color: palette.danger)),
                  if (error == 'room_related_read_failed') TvButton(label: i18n('retry'), onTap: _owner.retry),
                ],
                SizedBox(height: scale.px(12)),
                TvInputField(
                  key: const ValueKey('tv-related-input'),
                  text: _text,
                  hint: i18n('room_related_link'),
                  autofocus: true,
                  onEditingStarted: _owner.cancelPending,
                  onSubmitted: (value) {
                    _owner.cancelPending();
                    setState(() => _text = value);
                  },
                ),
                SizedBox(height: scale.px(12)),
                Wrap(
                  spacing: scale.px(8),
                  runSpacing: scale.px(8),
                  children: [
                    TvButton(
                      key: const ValueKey('tv-related-follows'),
                      label: i18n('room_related_from_follows'),
                      onTap: _owner.mutating ? null : () => unawaited(_pick(PickerSource.follows)),
                    ),
                    TvButton(
                      key: const ValueKey('tv-related-history'),
                      label: i18n('room_related_from_history'),
                      onTap: _owner.mutating ? null : () => unawaited(_pick(PickerSource.history)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
