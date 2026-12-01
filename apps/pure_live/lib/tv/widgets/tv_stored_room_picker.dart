import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_room_row.dart';

/// Selects stored data with the native TV input and existing room-row focus.
Future<LiveRoom?> pickTvStoredRoom(
  BuildContext context, {
  required LiveStore store,
  PickerSource initialSource = PickerSource.follows,
  Set<String> excludedKeys = const {},
}) => showTvDialog<LiveRoom>(
  context,
  builder: (_) => _TvStoredRoomPicker(store: store, initialSource: initialSource, excludedKeys: excludedKeys),
);

class _TvStoredRoomPicker extends ConsumerStatefulWidget {
  const new({required this.store, required this.initialSource, required this.excludedKeys});
  final LiveStore store;
  final PickerSource initialSource;
  final Set<String> excludedKeys;
  @override
  ConsumerState<_TvStoredRoomPicker> createState() => _TvStoredRoomPickerState();
}

class _TvStoredRoomPickerState extends ConsumerState<_TvStoredRoomPicker> {
  late PickerSource _source = widget.initialSource;
  late Stream<List<LiveRoom>> _rooms = _stream();
  final GlobalKey<TvRoomRowsState> _rows = GlobalKey();
  final FocusNode _input = FocusNode(debugLabel: 'stored room filter');
  final FocusNode _follows = FocusNode(debugLabel: 'stored room follows');
  final FocusNode _history = FocusNode(debugLabel: 'stored room history');
  String _query = '';
  bool _picked = false;
  Stream<List<LiveRoom>> _stream() =>
      _source == PickerSource.follows ? widget.store.follows.watchAll() : widget.store.history.watchAll();
  void _select(PickerSource source) {
    if (source != _source) {
      setState(() {
        _source = source;
        _rooms = _stream();
      });
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _follows.dispose();
    _history.dispose();
    super.dispose();
  }

  KeyEventResult _sourceKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown && (_rows.currentState?.enter() ?? false)) {
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _input.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final sites = ref.watch(sitesProvider);
    return TvDialog(
      key: const ValueKey('tv-stored-room-picker'),
      title: i18n('room_picker_title'),
      width: 640,
      actions: [TvButton(label: i18n('cancel'), onTap: () => Navigator.pop(context))],
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: scale.px(12)),
            TvInputField(
              key: const ValueKey('tv-stored-query'),
              text: _query,
              hint: i18n('room_picker_filter_hint'),
              focusNode: _input,
              autofocus: true,
              onSubmitted: (value) => setState(() => _query = value),
            ),
            SizedBox(height: scale.px(8)),
            Wrap(
              spacing: scale.px(8),
              children: [
                TvButton(
                  key: const ValueKey('tv-stored-follows'),
                  label: i18n('favorites_title'),
                  focusNode: _follows,
                  selected: _source == PickerSource.follows,
                  onKey: _sourceKey,
                  onTap: () => _select(PickerSource.follows),
                ),
                TvButton(
                  key: const ValueKey('tv-stored-history'),
                  label: i18n('history'),
                  focusNode: _history,
                  selected: _source == PickerSource.history,
                  onKey: _sourceKey,
                  onTap: () => _select(PickerSource.history),
                ),
              ],
            ),
            Expanded(
              child: StreamBuilder<List<LiveRoom>>(
                stream: _rooms,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: TvButton(label: i18n('retry'), onTap: () => setState(() => _rooms = _stream())),
                    );
                  }
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                  final rooms = pickerRooms(
                    snapshot.requireData.where((room) => !widget.excludedKeys.contains(room.identityKey)).toList(),
                    query: _query,
                    supported: (site) => sites.maybeOf(site) != null,
                  );
                  if (rooms.isEmpty) {
                    return Center(
                      child: Text(
                        i18n('room_related_empty'),
                        style: scale.font(TvTextSize.body, color: TvTheme.of(context).textSecondary),
                      ),
                    );
                  }
                  return TvRoomRows(
                    key: _rows,
                    rooms: rooms,
                    columns: 1,
                    onLeaveUp: () => (_source == PickerSource.follows ? _follows : _history).requestFocus(),
                    onPicked: (room) {
                      if (_picked) return;
                      _picked = true;
                      Navigator.pop(context, room);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
