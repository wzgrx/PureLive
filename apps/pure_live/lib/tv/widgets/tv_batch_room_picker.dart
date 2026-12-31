import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_room_row.dart';

/// TV frame, native filtering and indexed grid over shared batch selection.
Future<List<LiveRoom>?> pickTvStoredRooms(
  BuildContext context, {
  String? title,
  String? confirmLabel,
  List<LiveRoom> sourceRooms = const [],
  PickerSource initialSource = PickerSource.follows,
  Set<String> excludedKeys = const {},
  int maxSelected = 100,
  Set<PickerSource>? allowedSources,
  bool showHiddenSelectionCount = false,
}) => showTvDialog<List<LiveRoom>>(
  context,
  builder: (_) => _TvBatchPicker(
    title: title,
    confirmLabel: confirmLabel,
    sourceRooms: sourceRooms,
    excludedKeys: excludedKeys,
    maxSelected: maxSelected,
    initialSource: initialSource,
    allowedSources: allowedSources,
    showHiddenSelectionCount: showHiddenSelectionCount,
  ),
);

/// Immediate single-room selection over the same native filter and indexed grid.
Future<LiveRoom?> pickTvStoredRoom(
  BuildContext context, {
  List<LiveRoom> sourceRooms = const [],
  PickerSource initialSource = PickerSource.follows,
  Set<String> excludedKeys = const {},
}) async {
  final result = await showTvDialog<List<LiveRoom>>(
    context,
    builder: (_) => _TvBatchPicker(
      sourceRooms: sourceRooms,
      excludedKeys: excludedKeys,
      maxSelected: 1,
      initialSource: initialSource,
      single: true,
    ),
  );
  return result == null || result.isEmpty ? null : result.first;
}

class _TvBatchPicker extends StatefulWidget {
  const new({
    required this.sourceRooms,
    required this.excludedKeys,
    required this.maxSelected,
    required this.initialSource,
    this.title,
    this.confirmLabel,
    this.single = false,
    this.allowedSources,
    this.showHiddenSelectionCount = false,
  });
  final String? title;
  final String? confirmLabel;
  final bool single;
  final Set<PickerSource>? allowedSources;
  final bool showHiddenSelectionCount;
  final PickerSource initialSource;
  final List<LiveRoom> sourceRooms;
  final Set<String> excludedKeys;
  final int maxSelected;
  @override
  State<_TvBatchPicker> createState() => _TvBatchPickerState();
}

class _TvBatchPickerState extends State<_TvBatchPicker> {
  final _input = FocusNode(debugLabel: 'batch filter');
  final _confirm = FocusNode(debugLabel: 'batch confirm');
  final _selectAll = FocusNode(debugLabel: 'batch select all');
  final _invert = FocusNode(debugLabel: 'batch invert');
  final _close = FocusNode(debugLabel: 'batch close');
  final Map<PickerSource, FocusNode> _sources = {
    for (final source in PickerSource.values) source: FocusNode(debugLabel: 'batch ${source.name}'),
  };
  final _rows = GlobalKey<TvRoomRowsState>();
  late PickerSource _source = widget.initialSource;
  List<PickerSource> _activeSources = PickerSource.values;
  String _query = '';
  ValueChanged<String>? _queryChanged;
  @override
  void dispose() {
    _input.dispose();
    _confirm.dispose();
    _selectAll.dispose();
    _invert.dispose();
    _close.dispose();
    for (final node in _sources.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _filter() async {
    final changed = _queryChanged;
    final value = await TvTextInput.prompt(context, title: i18n('room_picker_filter_hint'), text: _query);
    if (mounted && value != null) changed?.call(value);
  }

  KeyEventResult _sourceKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _input.requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown && (_rows.currentState?.enter() ?? false)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _footerKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final current = FocusManager.instance.primaryFocus;
    if ((current == _selectAll || current == _invert) && event.logicalKey == LogicalKeyboardKey.arrowDown) {
      (_confirm.canRequestFocus ? _confirm : _close).requestFocus();
      return KeyEventResult.handled;
    }
    if ((current == _confirm || current == _selectAll || current == _invert || current == _close) &&
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _rows.currentState?.enter();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // Standard 1080p TVs @ 2.0x density are 960x540dp: check available width and large text scale, not height < 600.
  bool get _compact => MediaQuery.sizeOf(context).width < 620 || MediaQuery.textScalerOf(context).scale(16) > 20;
  Future<void> _chooseSource(List<PickerSource> sources, ValueChanged<PickerSource> select) async {
    final source = await showTvChoice<PickerSource>(
      context,
      title: i18n('room_picker_source'),
      current: _source,
      options: [
        for (final source in sources)
          TvChoice(
            value: source,
            label: i18n(switch (source) {
              PickerSource.follows => 'favorites_title',
              PickerSource.history => 'room_picker_history_short',
              PickerSource.source => 'room_picker_source_short',
            }),
          ),
      ],
    );
    if (!mounted || source == null) return;
    select(source);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sources[source]!.requestFocus();
    });
  }

  Future<void> _chooseSelection(VoidCallback all, VoidCallback invert) async {
    final action = await showTvChoice<bool>(
      context,
      title: i18n('room_picker_select_actions'),
      options: [
        TvChoice(value: true, label: i18n('room_picker_select_all')),
        TvChoice(value: false, label: i18n('room_picker_invert')),
      ],
    );
    if (!mounted || action == null) return;
    (action ? all : invert)();
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    return TvDialog(
      key: ValueKey(widget.single ? 'tv-stored-room-picker' : 'tv-batch-room-dialog'),
      title: widget.title ?? i18n(widget.single ? 'tv_room_pick_single' : 'room_picker_batch_title'),
      size: TvDialogSize.lg,
      actions: widget.single
          ? [TvButton(focusNode: _close, label: i18n('cancel'), onTap: () => Navigator.pop(context))]
          : const [],
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.65,
        child: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(TraversalDirection.down),
            SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(TraversalDirection.up),
            SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(TraversalDirection.left),
            SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(TraversalDirection.right),
          },
          child: Focus(
            onKeyEvent: _footerKey,
            child: RoomPicker(
              keyPrefix: 'tv-batch',
              initialSource: widget.initialSource,
              allowedSources: widget.allowedSources,
              sourceRooms: widget.sourceRooms,
              excludedKeys: widget.excludedKeys,
              maxSelected: widget.maxSelected,
              nativeScrolling: true,
              showHiddenSelectionCount: widget.showHiddenSelectionCount,
              onPicked: (room) {
                if (widget.single) Navigator.pop(context, [room]);
              },
              onPickedMany: widget.single ? null : (rooms) => Navigator.pop(context, rooms),
              inputBuilder: (context, text, changed) {
                _query = text;
                _queryChanged = changed;
                return const SizedBox.shrink();
              },
              sourcesBuilder: (context, current, sources, select) {
                _source = current;
                _activeSources = sources;
                return Wrap(
                  spacing: scale.px(8),
                  runSpacing: scale.px(8),
                  children: [
                    if (sources.length > 1)
                      if (_compact)
                        TvButton(
                          focusNode: _sources[current],
                          small: true,
                          onKey: _sourceKey,
                          label:
                              '${i18n(switch (current) {
                                PickerSource.follows => 'favorites_title',
                                PickerSource.history => 'room_picker_history_short',
                                PickerSource.source => 'room_picker_source_short',
                              })} ▾',
                          onTap: () => unawaited(_chooseSource(sources, select)),
                        )
                      else
                        for (final source in sources)
                          TvButton(
                            focusNode: _sources[source],
                            small: true,
                            selected: current == source,
                            onKey: _sourceKey,
                            label: i18n(switch (source) {
                              PickerSource.follows => 'favorites_title',
                              PickerSource.history => 'room_picker_history_short',
                              PickerSource.source => 'room_picker_source_short',
                            }),
                            onTap: () => select(source),
                          ),
                    TvButton(
                      focusNode: _input,
                      small: true,
                      autofocus: true,
                      selected: _query.isNotEmpty,
                      label: i18n('room_picker_filter_short'),
                      onTap: () => unawaited(_filter()),
                      onKey: (node, event) {
                        if (event is! KeyUpEvent && event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          _rows.currentState?.enter();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                    ),
                  ],
                );
              },
              batchActionsBuilder: (context, count, limit, limited, selectAll, confirm, invert) => Padding(
                padding: EdgeInsets.only(top: scale.px(8)),
                child: Wrap(
                  spacing: scale.px(8),
                  runSpacing: scale.px(8),
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_compact) ...[
                      if (limited) Text('$count/$limit', style: scale.font(16)),
                      TvButton(
                        key: const ValueKey('tv-batch-select-all'),
                        focusNode: _selectAll,
                        label: '${i18n('room_picker_select_actions')} ▾',
                        small: true,
                        onTap: () => unawaited(_chooseSelection(selectAll, invert)),
                      ),
                      TvButton(
                        key: const ValueKey('tv-batch-confirm-many'),
                        focusNode: _confirm,
                        label: '${widget.confirmLabel ?? i18n('room_picker_confirm_short')} $count',
                        small: true,
                        kind: TvButtonKind.primary,
                        onTap: confirm,
                      ),
                    ] else ...[
                      Text(
                        i18n('room_picker_selected_short', args: {'count': limited ? '$count/$limit' : '$count'}),
                        style: scale.font(16),
                      ),
                      TvButton(
                        focusNode: _close,
                        label: i18n('cancel'),
                        small: true,
                        onTap: () => Navigator.pop(context),
                      ),
                      TvButton(
                        key: const ValueKey('tv-batch-select-all'),
                        focusNode: _selectAll,
                        label: i18n('room_picker_select_all'),
                        small: true,
                        onTap: selectAll,
                      ),
                      TvButton(
                        key: const ValueKey('tv-batch-invert'),
                        focusNode: _invert,
                        label: i18n('room_picker_invert'),
                        small: true,
                        onTap: invert,
                      ),
                      TvButton(
                        key: const ValueKey('tv-batch-confirm-many'),
                        focusNode: _confirm,
                        label: widget.confirmLabel ?? i18n('room_picker_confirm_short'),
                        small: true,
                        kind: TvButtonKind.primary,
                        onTap: confirm,
                      ),
                    ],
                  ],
                ),
              ),
              listBuilder: (context, rooms, selected, pick) => TvRoomRows(
                key: _rows,
                rooms: rooms,
                columns: 1,
                onPicked: pick,
                keyPrefix: widget.single ? 'tv-room-row' : 'tv-batch-pick',
                subtitleOf: (room) => '${platformName(room.platform)} · ${room.roomId}',
                selectedKeys: selected,
                onLeaveUp: () => (_activeSources.length > 1 ? _sources[_source]! : _input).requestFocus(),
                onLeaveDown: widget.single ? _close.requestFocus : _selectAll.requestFocus,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
