import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Optional native editor over the same local filter state.
typedef RoomPickerInputBuilder = Widget Function(BuildContext context, String query, ValueChanged<String> changed);

/// Native list navigation over the shared visible rooms and selection owner.
typedef RoomPickerListBuilder = Widget Function(
  BuildContext context,
  List<LiveRoom> rooms,
  Set<String> selected,
  ValueChanged<LiveRoom> pick,
);

/// Native source controls over the shared current source.
typedef RoomPickerSourcesBuilder = Widget Function(
  BuildContext context,
  PickerSource current,
  List<PickerSource> sources,
  ValueChanged<PickerSource> select,
);

/// A compact native action row; the shared owner still commits selection.
typedef RoomPickerBatchActionsBuilder = Widget Function(
  BuildContext context,
  int count,
  int limit,
  bool limited,
  VoidCallback selectAll,
  VoidCallback? confirm,
  VoidCallback invert,
);

/// Where the picker takes rooms from.
enum PickerSource {
  /// Followed rooms.
  follows,

  /// Watch history.
  history,

  /// The explicit source list the invoking live room was opened from.
  source,
}

/// Orders picker rooms: playable first, then by audience (3.x
/// `comparePickerRooms`).
int comparePickerRooms(
  LiveRoom a,
  LiveRoom b, {
  bool preferRealOnline = false,
  bool Function(String platform)? platformEnabled,
}) {
  final result = (b.isPlayableNow ? 1 : 0).compareTo(a.isPlayableNow ? 1 : 0);
  if (result != 0) return result;
  return LiveRoom.compareAudienceRanking(
    a,
    b,
    preferRealOnline: preferRealOnline,
    platformEnabled: platformEnabled ?? (_) => false,
  );
}

/// The rooms of [rooms] the picker lists for [query]: platforms that still
/// exist, a room id, the words in the name or title; 3.x's order, and the
/// rooms already in a cell ([shown]) last (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 c9).
List<LiveRoom> pickerRooms(
  List<LiveRoom> rooms, {
  required String query,
  required bool Function(String platform) supported,
  bool Function(LiveRoom room)? shown,
  bool preferRealOnline = false,
  Set<String> realOnlinePlatforms = const {},
}) {
  final words = query.trim().toLowerCase();
  final seen = <String>{};
  final list =
      [
        for (final room in rooms)
          if (supported(room.platform) &&
              room.roomId.trim().isNotEmpty &&
              (words.isEmpty ||
                  room.nick.toLowerCase().contains(words) ||
                  room.title.toLowerCase().contains(words) ||
                  room.roomId.toLowerCase().contains(words)) &&
              seen.add(room.identityKey))
            room,
      ]..sort(
        (a, b) => comparePickerRooms(
          a,
          b,
          preferRealOnline: preferRealOnline,
          platformEnabled: (platform) => realOnlinePlatforms.contains(platform.trim().toLowerCase()),
        ),
      );
  if (shown == null) return list;
  return [...list.where((room) => !shown(room)), ...list.where(shown)];
}

/// The header of the picker: "为第 4 格选台 点直播间放进这一格" or "第 1 格换台
/// 点直播间换掉“晚风”", and ✕ where the picker closes.
class PickerHeader extends StatelessWidget {
  /// Creates the header.
  const new({required this.title, required this.hint, this.onClose, this.keyPrefix = 'multiview', super.key});

  /// "为第 N 格选台" or "第 N 格换台".
  final String title;

  /// What a tap on a room does.
  final String? hint;

  /// Closes the picker (the landscape phone's column).
  final VoidCallback? onClose;

  /// Keeps existing cell-picker keys while allowing independent dialogs.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, onClose == null ? 10 : 4, onClose == null ? 16 : 4, 6),
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              key: ValueKey('$keyPrefix-picker-title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.emphasis.copyWith(color: scheme.onSurface),
            ),
          ),
          if (hint case final text?) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.regular.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ] else
            const Spacer(),
          if (onClose case final close?)
            IconButton(
              key: ValueKey('$keyPrefix-picker-close'),
              tooltip: i18n('close'),
              onPressed: close,
              icon: const Icon(AppIcons.close, size: 22),
            ),
        ],
      ),
    );
  }
}

/// The room picker of a cell (3.x `RoomPicker`): search, follows or
/// history, the rooms; one already in a cell is marked "第 N 格" and selects
/// that cell instead (W4).
class RoomPicker extends ConsumerStatefulWidget {
  /// Creates the picker.
  const new({
    required this.onPicked,
    this.shownIn,
    this.header,
    this.initialSource = PickerSource.follows,
    this.allowedSources,
    this.keyPrefix = 'room',
    this.excludedKeys = const {},
    this.sourceRooms = const [],
    this.onPickedMany,
    this.maxSelected = 100,
    this.inputBuilder,
    this.listBuilder,
    this.sourcesBuilder,
    this.batchActionsBuilder,
    this.nativeScrolling = false,
    this.showHiddenSelectionCount = false,
    this.shrinkWrap = false,
    this.onCancel,
    this.confirmManyLabel,
    super.key,
  });

  /// Called with the chosen room.
  final void Function(LiveRoom room) onPicked;

  /// The 1-based cell that already shows a room, or null (marks the row).
  final int? Function(LiveRoom room)? shownIn;

  /// Above the search field.
  final Widget? header;

  /// The requested source on first opening; later changes keep their editor.
  final PickerSource initialSource;

  /// Optional destination policy; null keeps every established source and initial choice.
  final Set<PickerSource>? allowedSources;

  /// Namespaces keys when a picker is opened over another picker.
  final String keyPrefix;

  /// Identities this action cannot choose, such as its own anchor or members.
  final Set<String> excludedKeys;

  /// Current explicit browsing list; no background discovery is performed.
  final List<LiveRoom> sourceRooms;

  /// Enables persistent selection across source tabs and filters.
  final ValueChanged<List<LiveRoom>>? onPickedMany;

  /// The destination's remaining capacity.
  final int maxSelected;

  /// Native input wrapper, without changing filtering semantics.
  final RoomPickerInputBuilder? inputBuilder;

  /// Native list navigation; selection and filtering stay in this owner.
  final RoomPickerListBuilder? listBuilder;

  /// Native platform source controls.
  final RoomPickerSourcesBuilder? sourcesBuilder;

  /// Native compact actions over the same selected identities.
  final RoomPickerBatchActionsBuilder? batchActionsBuilder;

  /// Native grids own their scrolling; ordinary pickers retain IME-safe wrapping.
  final bool nativeScrolling;

  /// Explicit organizers explain selections retained outside the literal filter.
  final bool showHiddenSelectionCount;

  /// Shrink-wraps short room lists up to the incoming max height (BR-122).
  final bool shrinkWrap;

  /// Optional cancel callback folded into the unified batch footer (eliminates
  /// double footers when hosted in an [AppModalDialog]).
  final VoidCallback? onCancel;

  /// Optional override for the batch-confirm primary button label.
  final String? confirmManyLabel;

  @override
  ConsumerState<RoomPicker> createState() => _RoomPickerState();
}

class _RoomPickerState extends ConsumerState<RoomPicker> {
  List<PickerSource> get _sources => widget.allowedSources == null
      ? [PickerSource.follows, PickerSource.history, if (widget.sourceRooms.isNotEmpty) PickerSource.source]
      : [
          for (final value in PickerSource.values)
            if (widget.allowedSources!.contains(value)) value,
        ];
  PickerSource _initialSource() =>
      widget.allowedSources == null || widget.allowedSources!.contains(widget.initialSource)
      ? widget.initialSource
      : (_sources.isEmpty ? PickerSource.source : _sources.first);
  late PickerSource _source = _initialSource();

  @override
  void didUpdateWidget(RoomPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!setEquals(oldWidget.allowedSources, widget.allowedSources)) {
      _source = _initialSource();
      _rooms = _streamFor(_source);
      _visibleRooms = const [];
      _selected.clear();
    }
  }

  String _query = '';
  final Map<String, LiveRoom> _selected = {};
  bool _committing = false;
  bool _limitReached = false;
  List<LiveRoom> _visibleRooms = const [];
  bool get _batch => widget.onPickedMany != null;
  void _toggle(LiveRoom room) {
    if (!_batch) {
      widget.onPicked(room);
      return;
    }
    setState(() {
      _limitReached = false;
      if (_selected.remove(room.identityKey) != null) return;
      if (_selected.length >= widget.maxSelected) {
        _limitReached = true;
        return;
      }
      _selected[room.identityKey] = room;
    });
  }

  void _toggleAll(List<LiveRoom> rooms) => setState(() {
    _limitReached = false;
    if (rooms.every((room) => _selected.containsKey(room.identityKey))) {
      for (final room in rooms) {
        _selected.remove(room.identityKey);
      }
    } else {
      for (final room in rooms) {
        if (_selected.containsKey(room.identityKey)) continue;
        if (_selected.length >= widget.maxSelected) {
          _limitReached = true;
          break;
        }
        _selected[room.identityKey] = room;
      }
    }
  });
  void _invert(List<LiveRoom> rooms) => setState(() {
    _limitReached = false;
    final previous = _selected.keys.toSet();
    for (final room in rooms) {
      _selected.remove(room.identityKey);
    }
    for (final room in rooms) {
      if (previous.contains(room.identityKey)) continue;
      if (_selected.length >= widget.maxSelected) {
        _limitReached = true;
        break;
      }
      _selected[room.identityKey] = room;
    }
  });
  late Stream<List<LiveRoom>> _rooms = _streamFor(_source);

  Stream<List<LiveRoom>> _streamFor(PickerSource source) {
    if (widget.allowedSources != null && !widget.allowedSources!.contains(source)) {
      return Stream.value(const <LiveRoom>[]);
    }
    final store = ref.read(storeProvider);
    return switch (source) {
      PickerSource.follows => store.follows.watchAll(),
      PickerSource.history => store.history.watchAll(),
      PickerSource.source => Stream.value(widget.sourceRooms),
    };
  }

  void _select(PickerSource source) {
    if (source == _source || !_sources.contains(source)) return;
    setState(() {
      _source = source;
      _visibleRooms = const [];
      _rooms = _streamFor(source);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sites = ref.watch(sitesProvider);
    final preferRealOnline = watchSetting(ref, Settings.preferRealOnlineCounts);
    final realOnline = watchSetting(ref, Settings.realOnlinePlatforms).toSet();
    Widget tab(PickerSource source, String label) => ChoiceChip(
      key: ValueKey('${widget.keyPrefix}-picker-${source.name}'),
      label: Text(label),
      showCheckmark: false,
      selected: _source == source,
      onSelected: (_) => _select(source),
    );
    final picker = Column(
      mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?widget.header,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child:
              widget.inputBuilder?.call(context, _query, (value) => setState(() => _query = value)) ??
              TextField(
                key: ValueKey('${widget.keyPrefix}-picker-search'),
                onChanged: (value) => setState(() => _query = value),
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: theme.textTheme.bodyLarge?.fontSize),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(AppIcons.search, size: 20),
                  hintText: i18n('room_picker_filter_hint'),
                  filled: true,
                  fillColor: scheme.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: AppRadii.input,
                    borderSide: BorderSide(color: scheme.outlineVariant),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: AppRadii.input,
                    borderSide: BorderSide(color: scheme.outlineVariant),
                  ),
                ),
              ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child:
              widget.sourcesBuilder?.call(context, _source, _sources, _select) ??
              Wrap(
                spacing: 8,
                children: [
                  for (final source in _sources)
                    tab(
                      source,
                      i18n(switch (source) {
                        PickerSource.follows => 'favorites_title',
                        PickerSource.history => 'history',
                        PickerSource.source => 'room_picker_source',
                      }),
                    ),
                ],
              ),
        ),
        Flexible(
          fit: widget.shrinkWrap ? FlexFit.loose : FlexFit.tight,
          child: StreamBuilder<List<LiveRoom>>(
            key: ValueKey(_source),
            stream: _rooms,
            builder: (context, snapshot) {
              _visibleRooms = const [];
              if (snapshot.hasError) {
                return AppStatusView(
                  type: AppStatusType.error,
                  isMini: true,
                  title: i18n('room_picker_read_failed'),
                  buttonText: i18n('retry'),
                  onButtonPressed: () => setState(() => _rooms = _streamFor(_source)),
                );
              }
              if (!snapshot.hasData) return const AppStatusView(type: AppStatusType.loading, isMini: true);
              final shownIn = widget.shownIn;
              final rooms = pickerRooms(
                snapshot.requireData.where((room) => !widget.excludedKeys.contains(room.identityKey)).toList(),
                query: _query,
                supported: (platform) => sites.maybeOf(platform) != null,
                shown: shownIn == null ? null : (room) => shownIn(room) != null,
                preferRealOnline: preferRealOnline,
                realOnlinePlatforms: realOnline,
              );
              _visibleRooms = rooms;
              final visibleKeys = {for (final room in rooms) room.identityKey};
              final hidden = _selected.keys.where((key) => !visibleKeys.contains(key)).length;
              Widget withHidden(Widget child) => !widget.showHiddenSelectionCount || hidden == 0
                  ? child
                  : Column(
                      mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              i18n('room_list_selected_hidden', args: {'count': '$hidden'}),
                              key: ValueKey('${widget.keyPrefix}-hidden-selected'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                        Flexible(fit: widget.shrinkWrap ? FlexFit.loose : FlexFit.tight, child: child),
                      ],
                    );
              if (rooms.isEmpty) {
                return withHidden(
                  AppStatusView(
                    type: AppStatusType.empty,
                    icon: AppIcons.changeRoom,
                    isMini: true,
                    title: i18n('multiview_no_rooms_title'),
                    subtitle: i18n('multiview_no_rooms_subtitle'),
                  ),
                );
              }
              final list =
                  widget.listBuilder?.call(context, rooms, Set.unmodifiable(_selected.keys), _toggle) ??
                  ListView.builder(
                    key: ValueKey('${widget.keyPrefix}-picker-list'),
                    shrinkWrap: widget.shrinkWrap,
                    padding: EdgeInsets.only(bottom: widget.shrinkWrap ? AppSpacing.xs : 16),
                    itemExtent: _RoomTile.extent(context),
                    itemCount: rooms.length,
                    itemBuilder: (context, index) {
                      final room = rooms[index];
                      return _RoomTile(
                        room: room,
                        keyPrefix: widget.keyPrefix,
                        shownIn: shownIn?.call(room),
                        selected: _batch ? _selected.containsKey(room.identityKey) : null,
                        onTap: () => _toggle(room),
                      );
                    },
                  );
              return withHidden(
                Column(
                  mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
                  children: [
                    Flexible(fit: widget.shrinkWrap ? FlexFit.loose : FlexFit.tight, child: list),
                    if (_batch && widget.batchActionsBuilder == null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                key: ValueKey('${widget.keyPrefix}-select-all'),
                                onPressed: () => _toggleAll(rooms),
                                child: Text(i18n('favorite_select_shown')),
                              ),
                              TextButton(
                                key: ValueKey('${widget.keyPrefix}-invert'),
                                onPressed: () => _invert(rooms),
                                child: Text(i18n('room_picker_invert')),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        if (_batch && widget.batchActionsBuilder != null)
          widget.batchActionsBuilder!(
            context,
            _selected.length,
            widget.maxSelected,
            _limitReached,
            () => _toggleAll(_visibleRooms),
            _committing || _selected.isEmpty
                ? null
                : () {
                    setState(() => _committing = true);
                    widget.onPickedMany!(List.unmodifiable(_selected.values));
                  },
            () => _invert(_visibleRooms),
          ),
        if (_batch && widget.batchActionsBuilder == null)
          Container(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: LiveColorTokens.of(context).borderSubtle)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                Text(
                  i18n(
                    _limitReached ? 'room_picker_limit' : 'favorite_selected_count',
                    args: {'count': '${_limitReached ? widget.maxSelected : _selected.length}'},
                  ),
                ),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (widget.onCancel case final cancel?) DialogCancelButton(onPressed: cancel),
                    DialogActionButton(
                      key: ValueKey('${widget.keyPrefix}-confirm-many'),
                      label: widget.confirmManyLabel ?? i18n('room_picker_confirm_many'),
                      onPressed: _committing || _selected.isEmpty
                          ? null
                          : () {
                              setState(() => _committing = true);
                              widget.onPickedMany!(List.unmodifiable(_selected.values));
                            },
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
    if (widget.nativeScrolling) return picker;
    // Too short for the search, the sources and a few rooms (a phone's
    // split screen, large text; A04.1): the whole picker scrolls instead of
    // squeezing the list away.
    final least =
        MediaQuery.textScalerOf(context).scale(_batch ? 220 : 140) +
        3 * (_RoomTile.extent(context)) +
        (_batch ? 48 : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.hasBoundedHeight ? math.max(constraints.maxHeight, least) : least;
        // Keep the editor at the same element path when the IME reduces the
        // available height. Inserting this wrapper only when short disposed
        // the focused editor, hiding the keyboard immediately (issue #255).
        return SingleChildScrollView(
          key: ValueKey('${widget.keyPrefix}-picker-scroll'),
          physics: height > constraints.maxHeight
              ? const PureLiveScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          child: widget.shrinkWrap
              ? ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: height),
                  child: picker,
                )
              : SizedBox(height: height, child: picker),
        );
      },
    );
  }
}

class _RoomTile extends StatelessWidget {
  const new({required this.room, required this.keyPrefix, required this.shownIn, required this.onTap, this.selected});

  /// 56 high, or as high as its two lines and padding when larger font
  /// settings or system text make them taller (A01.2).
  static double extent(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style) {
      final size = style?.fontSize ?? 14;
      return scaler.scale(size) * (style?.height ?? 1.2);
    }

    return math.max(56, (12 + line(text.bodyLarge) + line(text.bodySmall)).ceilToDouble());
  }

  final LiveRoom room;
  final String keyPrefix;
  final int? shownIn;
  final bool? selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final platform = platformName(room.platform);
    return InkWell(
      key: ValueKey('$keyPrefix-pick-${room.identityKey}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          spacing: 12,
          children: [
            SizedBox.square(
              dimension: 36,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  CommonAvatar(avatarUrl: room.avatar, fallbackName: room.nick, radius: 18),
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(color: scheme.surface, shape: BoxShape.circle),
                      child: PlatformLogo(room.platform, size: 12),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    room.displayNick(platform),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.emphasis.copyWith(color: scheme.onSurface),
                  ),
                  Text(
                    room.title.trim().isEmpty ? platform : room.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.regular.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (selected case final checked?)
              Semantics(
                checked: checked,
                child: Icon(
                  checked ? AppIcons.choiceOn : AppIcons.choiceOff,
                  color: checked ? scheme.primary : scheme.onSurfaceVariant,
                ),
              )
            else if (shownIn case final index?)
              Container(
                key: ValueKey('$keyPrefix-shown-${room.identityKey}'),
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(11)),
                child: Text(
                  i18n('multiview_shown_in', args: {'index': '$index'}),
                  style: theme.textTheme.bodySmall?.emphasis.copyWith(color: scheme.onPrimaryContainer),
                ),
              )
            else
              _LiveStatus(room: room),
          ],
        ),
      ),
    );
  }
}

/// Live dot and words (3.x `_LiveStatusBadge`; green while live).
class _LiveStatus extends StatelessWidget {
  const new({required this.room});

  final LiveRoom room;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (color, key) = switch (room.effectiveLiveStatus) {
      LiveStatus.live => (LiveSemanticColors.success(theme.brightness), 'live_now'),
      LiveStatus.replay => (scheme.tertiary, 'replay'),
      LiveStatus.unknown => (scheme.onSurfaceVariant, 'favorite_status_unknown'),
      _ => (scheme.onSurfaceVariant.withValues(alpha: 0.6), 'offline'),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          child: const SizedBox.square(dimension: 7),
        ),
        Text(i18n(key), style: theme.textTheme.bodySmall?.emphasis.copyWith(color: color)),
      ],
    );
  }
}

/// Selects one stored identity without opening a player. Shrink-wraps short
/// lists up to 65 % of viewport height while remaining independently scrollable
/// in short windows and while the IME is up (BR-122).
Future<LiveRoom?> pickStoredRoom(
  BuildContext context, {
  PickerSource initialSource = PickerSource.follows,
  Set<String> excludedKeys = const {},
  String keyPrefix = 'room-select',
}) async {
  var picked = false;
  return await showAppDialog<LiveRoom>(
    context: context,
    builder: (dialog) => AppModalDialog(
      key: ValueKey('$keyPrefix-dialog'),
      title: i18n('room_picker_title'),
      wide: true,
      scrollable: false,
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialog).height * 0.65),
        child: RoomPicker(
          initialSource: initialSource,
          keyPrefix: keyPrefix,
          excludedKeys: excludedKeys,
          shrinkWrap: true,
          onPicked: (room) {
            if (picked) return;
            picked = true;
            Navigator.pop(dialog, room);
          },
        ),
      ),
      actions: const [DialogCancelButton()],
    ),
  );
}

/// Picks a batch from follows, history or the caller's current source list
/// with a single unified footer (Cancel + Confirm) and shrink-wrapped height
/// capped at 70 % of viewport height (BR-122).
Future<List<LiveRoom>?> pickStoredRooms(
  BuildContext context, {
  String? title,
  String? confirmLabel,
  List<LiveRoom> sourceRooms = const [],
  PickerSource initialSource = PickerSource.follows,
  Set<String> excludedKeys = const {},
  int maxSelected = 100,
  String keyPrefix = 'room-batch',
  Set<PickerSource>? allowedSources,
  bool showHiddenSelectionCount = false,
}) => showAppDialog<List<LiveRoom>>(
  context: context,
  builder: (dialog) => AppModalDialog(
    title: title ?? i18n('room_picker_batch_title'),
    wide: true,
    scrollable: false,
    contentPadding: EdgeInsets.zero,
    content: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialog).height * 0.7),
      child: RoomPicker(
        keyPrefix: keyPrefix,
        confirmManyLabel: confirmLabel,
        initialSource: initialSource,
        allowedSources: allowedSources,
        sourceRooms: sourceRooms,
        excludedKeys: excludedKeys,
        maxSelected: maxSelected,
        showHiddenSelectionCount: showHiddenSelectionCount,
        shrinkWrap: true,
        onCancel: () => Navigator.pop(dialog),
        onPicked: (_) {},
        onPickedMany: (rooms) => Navigator.pop(dialog, rooms),
      ),
    ),
  ),
);
