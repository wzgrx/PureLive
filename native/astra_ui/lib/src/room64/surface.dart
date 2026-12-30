import 'package:purelive_astra_ui/stream_controls_64.dart';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../design64/feedback_island_64.dart';
import '../design64/interaction_64.dart';
import '../design64/motion_64.dart';
import '../design64/motion_policy64.dart';
import '../design64/tokens_64.dart';
import '../layout64/drag_session64.dart';
import '../layout64/drop_geometry64.dart';
import '../live_room.dart';
import '../tokens/surface_scale.dart';
import '../media_icons.dart';
import '../words.dart';
import 'plan.dart';
import 'sheet.dart';
import 'panel.dart';
part 'editor.dart';
part 'editor_preview.dart';
part 'lane.dart';

const _tools = <String, (String, IconData)>{
  'play': ('播放 / 暂停', AstraIcons.play),
  'full': ('全屏', AstraIcons.full),
  'follow': ('关注', AstraIcons.heart),
  'listen': ('听播', AstraIcons.listen),
  'pip': ('小窗', AstraIcons.pip),
  'cast': ('投屏', AstraIcons.cast),
  'vpn': ('代理节点', Icons.vpn_lock_rounded),
  'cap': ('字幕翻译', AstraIcons.captions),
  'record': ('录制', AstraIcons.rec),
  'snap': ('截图', AstraIcons.snapshot),
  'flip': ('切换直播间', AstraIcons.switchRoom),
  'reload': ('刷新', AstraIcons.refresh),
  'dan': ('弹幕开关', AstraIcons.dan),
  'tune': ('弹幕设置', AstraIcons.tune),
  'quality': ('画质', AstraIcons.quality),
  'line': ('线路', AstraIcons.line),
  'recent': ('本场历史', AstraIcons.recent),
  'filter': ('屏蔽管理', Icons.shield_outlined),
  'stats': ('本场统计', AstraIcons.rows),
  'style': ('本地互动', AstraIcons.localTools),
  'phrases': ('快捷语', AstraIcons.discussion),
  'translation': ('字幕记录', AstraIcons.captions),
};

(String, IconData) roomToolInfo64(String id) => _tools[id]!;

/// Both the installed route and Studio enter here. Only data, media and
/// callbacks are supplied by the host. No layout decisions depend on host type.
class PortraitRoom64 extends StatefulWidget {
  const PortraitRoom64({
    super.key,
    required this.title,
    required this.host,
    required this.video,
    required this.discussion,
    required this.onBack,
    required this.onMore,
    required this.actions,
    required this.quality,
    this.initial,
    this.onSave,
    this.onHold,
    this.avatar,
    this.audience,
    this.record,
    this.following = false,
    this.paused = false,
    this.dan = true,
    this.audio = false,
    this.visible = true,
    this.ready = true,
    this.adaptive = false,
    this.immersive = false,
    this.panelWidth,
    this.panelLeft = false,
    this.menuInVideo = false,
    this.tv = false,
    this.videoOnly = false,
    this.fullscreen = false,
    this.archiveFullscreen,
    this.providerVideo = false,
    this.splitDiscussion = false,
    this.historyAction,
    this.playbackReadout,
    this.onScreenLock,
    this.ruler,
    this.line = '',
    this.translate = false,
    this.active,
    this.vpnLabel,
    this.vpnActive = false,
  });
  final String title, host, quality, line;
  final String? vpnLabel;
  final bool vpnActive;
  final Widget? avatar, record, ruler, audience;
  final Widget video, discussion;
  final bool videoOnly, panelLeft, menuInVideo, tv, splitDiscussion;
  // Null keeps live-room chrome. Embedded replay owns a separate details
  // header and fullscreen replay moves those actions onto the video.
  final bool fullscreen;
  final bool? archiveFullscreen;
  final bool providerVideo;
  final Widget? historyAction;
  final Widget? playbackReadout;
  final VoidCallback? onScreenLock;
  final double? panelWidth;
  final bool following,
      paused,
      dan,
      audio,
      visible,
      ready,
      adaptive,
      immersive,
      translate;
  final String? active;
  final RoomPlan? initial;
  final Map<String, VoidCallback> actions;
  final VoidCallback onBack, onMore;
  final ValueChanged<RoomPlan>? onSave;
  final ValueChanged<bool>? onHold;
  @override
  State<PortraitRoom64> createState() => PortraitRoom64State();
}

class Room64Scope extends InheritedWidget {
  const Room64Scope._(
    this._owner,
    this.plan,
    this.drag, {
    required super.child,
  });
  final PortraitRoom64State _owner;
  final RoomPlan plan;
  final String? drag;
  static Room64Scope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Room64Scope>();
  @override
  bool updateShouldNotify(Room64Scope oldWidget) =>
      plan != oldWidget.plan || drag != oldWidget.drag;
  void edit(int area) => _owner.edit(area);
  Widget lane(int z, {required double width}) => _Lane(_owner, z, width: width);
  Widget field(String id, Widget child) => _owner.field(id, child);
  bool get isDragging => drag != null;
  Widget target(int z, Widget child) => _owner.target(z, null, child);
}

const _archiveTools = {
  'play',
  'full',
  'listen',
  'cap',
  'dan',
  'tune',
  'quality',
  'line',
  'cast',
};

/// Older replay layouts could put usable actions in a hidden live-only row.
/// Project a copy into the two video lanes without editing the live preset.
RoomPlan archiveTools64([RoomPlan? previous]) {
  if (previous == null || !previous.valid) {
    final p = RoomPlan.standard();
    p.rows[1].clear();
    p.rows[2] = ['listen', 'cap'];
    p.rows[3] = ['play', 'dan', 'tune', 'quality', 'full'];
    p.rows[6].clear();
    return p;
  }
  final p = previous.clone();
  for (final row in p.rows) {
    row.removeWhere((id) => !_archiveTools.contains(id));
  }
  for (final z in [1, 4, 6]) {
    for (final id in p.rows[z]) {
      p.rows[id == 'listen' || id == 'cast' || id == 'cap' ? 2 : 3].add(id);
    }
    p.rows[z].clear();
  }
  p.pins.retainAll(_archiveTools);
  p.groups.removeWhere((id, _) => !_archiveTools.contains(id));
  p.options.removeWhere(
    (id, _) => !const {'upper', 'lower', 'quality', 'extra'}.contains(id),
  );
  return p.valid ? p : archiveTools64();
}

class PortraitRoom64State extends State<PortraitRoom64> {
  late RoomPlan plan = widget.initial?.clone() ?? RoomPlan.standard();
  final _past = <RoomPlan>[], _future = <RoomPlan>[];
  String? drag;
  bool _sheet = false;
  bool _collapsed = false;

  Widget _sidebarButton() => SizedBox.square(
    dimension: 48,
    child: IconButton(
      tooltip: _collapsed ? '展开侧栏' : '折叠侧栏',
      color: Colors.white,
      icon: Icon(_collapsed ? Icons.view_sidebar_outlined : Icons.view_sidebar),
      onPressed: () => setState(() => _collapsed = !_collapsed),
    ),
  );
  double? share;
  int revision = 0;

  final DragSession64 _dragSession = DragSession64();
  final ValueNotifier<DropResolution64?> _previewNotifier =
      ValueNotifier<DropResolution64?>(null);
  RoomDropSnapshot64? _dropSnapshot;
  int? _activeSessionId;
  final Set<_LaneBoxEntry64> _laneEntries = <_LaneBoxEntry64>{};
  final Set<_SlotBoxEntry64> _slotEntries = <_SlotBoxEntry64>{};

  DragSession64 get dragSession => _dragSession;
  DropResolution64? get previewResolution => _previewNotifier.value;
  double siblingOffsetFor(String id) =>
      _previewNotifier.value?.siblingOffsets[id] ?? 0.0;

  @override
  void dispose() {
    _dragSession.cancel(_activeSessionId);
    _previewNotifier.dispose();
    _laneEntries.clear();
    _slotEntries.clear();
    super.dispose();
  }
  void apply(RoomPlan? next, {bool remember = true, bool save = true}) {
    if (next == null ||
        !next.valid ||
        jsonEncode(next.toMap()) == jsonEncode(plan.toMap()))
      return;
    if (save && widget.onSave != null) {
      try {
        widget.onSave!(next.clone());
      } catch (_) {
        message('未能保存布局，已保留原位置');
        return;
      }
    }
    if (remember) {
      _past.add(plan);
      if (_past.length > 60) _past.removeAt(0);
      _future.clear();
    }
    setState(() {
      plan = next;
      revision++;
    });
  }

  void undo(bool redo) {
    final a = redo ? _future : _past, b = redo ? _past : _future;
    if (a.isEmpty) return;
    final old = plan;
    apply(a.last, remember: false, save: !_sheet);
    if (old != plan) {
      a.removeLast();
      b.add(old);
    }
  }

  void message(String text, {bool revert = false}) {
    final token = revision;
    final shown = FeedbackIslandHost64.show(
      context,
      text,
      actionLabel: revert ? ClientWords.of(context, '撤销') : null,
      onAction: revert
          ? () {
              if (mounted && revision == token) undo(false);
            }
          : null,
      duration: Duration(seconds: revert ? 4 : 2),
    );
    if (shown) return;
    final host = ScaffoldMessenger.maybeOf(context);
    host?.hideCurrentSnackBar();
    host?.showSnackBar(
      SnackBar(
        content: AstraText(text),
        persist: false,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 88),
        showCloseIcon: true,
        duration: Duration(seconds: revert ? 4 : 2),
        action: revert
            ? SnackBarAction(
                label: ClientWords.of(context, '撤销'),
                onPressed: () {
                  if (mounted && revision == token) undo(false);
                },
              )
            : null,
      ),
    );
  }

  RenderBox? _roomRenderBox() {
    final obj = context.findRenderObject();
    if (obj is! RenderBox || !obj.attached || !obj.hasSize || obj.size.isEmpty) {
      return null;
    }
    return obj;
  }

  Offset _toRoomLocal(Offset globalPointer) {
    final roomBox = _roomRenderBox();
    if (roomBox == null) return globalPointer;
    return roomBox.globalToLocal(globalPointer);
  }

  Rect? _roomRectOf(BuildContext targetContext, RenderBox? roomBox) {
    final obj = targetContext.findRenderObject();
    if (obj is! RenderBox || !obj.attached || !obj.hasSize || obj.size.isEmpty) {
      return null;
    }
    return MatrixUtils.transformRect(
      obj.getTransformTo(roomBox),
      Offset.zero & obj.size,
    );
  }

  RoomDropSnapshot64 _captureDropSnapshot() {
    final roomBox = _roomRenderBox();
    final laneBounds = <int, Rect>{};
    final laneMeta = <int, _LaneBoxEntry64>{};
    for (final entry in _laneEntries) {
      if (!entry.context.mounted) continue;
      final rect = _roomRectOf(entry.context, roomBox);
      if (rect == null) continue;
      final prev = laneBounds[entry.zone];
      laneBounds[entry.zone] = prev == null ? rect : prev.expandToInclude(rect);
      final existing = laneMeta[entry.zone];
      if (existing == null || entry.isLaneWidget) {
        laneMeta[entry.zone] = entry;
      }
    }

    final slotsByZone = <int, List<SlotSnapshot64>>{};
    final seenSlots = <String>{};
    for (final entry in _slotEntries) {
      if (!entry.context.mounted) continue;
      final rect = _roomRectOf(entry.context, roomBox);
      if (rect == null) continue;
      final dedupeKey = '${entry.zone}:${entry.id}:${entry.rowIndex}';
      if (!seenSlots.add(dedupeKey)) continue;
      slotsByZone
          .putIfAbsent(entry.zone, () => <SlotSnapshot64>[])
          .add(
            SlotSnapshot64(
              id: entry.id,
              zone: entry.zone,
              rect: rect,
              rowIndex: entry.rowIndex,
              anchorGroup: entry.anchorGroup,
              isOverflow: entry.isOverflow,
              pinned: plan.pins.contains(entry.id),
            ),
          );
      final prev = laneBounds[entry.zone];
      laneBounds[entry.zone] = prev == null ? rect : prev.expandToInclude(rect);
    }

    final zones = laneBounds.keys.toList()..sort();
    final lanes = <LaneSnapshot64>[
      for (final z in zones)
        LaneSnapshot64(
          zone: z,
          bounds: laneBounds[z]!,
          align:
              laneMeta[z]?.align ??
              ((z == 2 || z == 3) ? plan.getValue(plan.alignKey(z)) : 0),
          dualRow: laneMeta[z]?.dualRow ?? false,
          safeGap: laneMeta[z]?.safeGap ?? 0.0,
          slots: List.unmodifiable(slotsByZone[z] ?? const <SlotSnapshot64>[]),
        ),
    ];

    final viewportWidth =
        roomBox?.size.width ?? MediaQuery.maybeSizeOf(context)?.width ?? 0.0;
    return RoomDropSnapshot64(
      lanes: List.unmodifiable(lanes),
      viewportWidth: viewportWidth,
      archiveRestricted: widget.archiveFullscreen != null,
      revision: revision,
    );
  }

  void _mergeMissingLanesIntoSnapshot() {
    final current = _dropSnapshot;
    if (current == null || !mounted) return;
    final existingZones = {for (final l in current.lanes) l.zone};
    final fresh = _captureDropSnapshot();
    final added = <LaneSnapshot64>[
      for (final lane in fresh.lanes)
        if (!existingZones.contains(lane.zone)) lane,
    ];
    if (added.isEmpty) return;
    final merged = [...current.lanes, ...added]
      ..sort((a, b) => a.zone.compareTo(b.zone));
    _dropSnapshot = RoomDropSnapshot64(
      lanes: List.unmodifiable(merged),
      viewportWidth: current.viewportWidth > 0
          ? current.viewportWidth
          : fresh.viewportWidth,
      archiveRestricted: current.archiveRestricted,
      revision: current.revision,
    );
  }

  bool _samePreview(DropResolution64? a, DropResolution64? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.target != b.target ||
        a.canCommit != b.canCommit ||
        a.changed != b.changed) {
      return false;
    }
    if (a.siblingOffsets.length != b.siblingOffsets.length) return false;
    for (final entry in a.siblingOffsets.entries) {
      final other = b.siblingOffsets[entry.key];
      if (other == null || (other - entry.value).abs() > 0.05) return false;
    }
    return true;
  }

  int? start(String id) {
    if (!mounted) return null;
    final session = _dragSession.begin(
      dragId: id,
      revision: revision,
      pins: plan.pins,
    );
    if (session == null) return null;
    _activeSessionId = session.sessionId;
    _dropSnapshot = _captureDropSnapshot();
    _previewNotifier.value = null;
    widget.onHold?.call(true);
    setState(() => drag = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _activeSessionId == session.sessionId) {
        _mergeMissingLanesIntoSnapshot();
      }
    });
    return session.sessionId;
  }

  void _updateDrag(int sessionId, String id, Offset globalPointer) {
    if (!mounted || _activeSessionId != sessionId) return;
    final pointer = _toRoomLocal(globalPointer);
    if (!_dragSession.recordMove(sessionId, pointer)) return;
    _mergeMissingLanesIntoSnapshot();
    final snapshot = _dropSnapshot;
    if (snapshot == null) return;
    final resolved = DropGeometry64.resolve(
      plan: plan,
      snapshot: snapshot,
      dragId: id,
      pointer: pointer,
      previous: _previewNotifier.value,
      hysteresisPx: 8.0,
    );
    if (!_samePreview(_previewNotifier.value, resolved)) {
      _previewNotifier.value = resolved;
    }
  }

  void _commitDrag(int sessionId, String dragId, Offset pointer) {
    if (!mounted || _activeSessionId != sessionId) return;
    _mergeMissingLanesIntoSnapshot();
    final snapshot = _dropSnapshot ?? _captureDropSnapshot();
    final priorPreview = _previewNotifier.value;
    final resolved = DropGeometry64.resolve(
      plan: plan,
      snapshot: snapshot,
      dragId: dragId,
      pointer: pointer,
      previous: priorPreview,
      hysteresisPx: 8.0,
    );
    final dropTarget = resolved.target;
    if (dropTarget == null || !resolved.canCommit) return;

    var saveFailed = false;
    final result = _dragSession.commit(
      sessionId: sessionId,
      currentRevision: revision,
      currentPlan: plan,
      swapTargetId: dropTarget.intent == DropIntent64.swap
          ? dropTarget.dest
          : null,
      resolveNextPlan: (current) => DropGeometry64.resolve(
        plan: current,
        snapshot: snapshot,
        dragId: dragId,
        pointer: pointer,
        previous: priorPreview,
        hysteresisPx: 8.0,
      ).nextPlan,
      onPersist: widget.onSave == null
          ? null
          : (next) {
              try {
                widget.onSave!(next.clone());
                return true;
              } catch (_) {
                saveFailed = true;
                return false;
              }
            },
    );
    if (saveFailed) {
      message('未能保存布局，已保留原位置');
      return;
    }
    if (result.applied && result.nextPlan != null) {
      apply(result.nextPlan, remember: true, save: false);
      final text = _tools[dragId]?.$1 ?? '位置';
      message(
        dropTarget.zone == 0
            ? '已移除$text'
            : '$text · ${RoomPlan.zones[dropTarget.zone]}',
        revert: true,
      );
    }
  }

  void cancelDrag() {
    final sid = _activeSessionId;
    _dragSession.cancel(sid);
    _activeSessionId = null;
    _dropSnapshot = null;
    _previewNotifier.value = null;
    if (drag != null) {
      if (mounted) {
        setState(() => drag = null);
      } else {
        drag = null;
      }
      widget.onHold?.call(false);
    }
  }

  void end() {
    if (!mounted) return;
    _activeSessionId = null;
    _dropSnapshot = null;
    _previewNotifier.value = null;
    setState(() => drag = null);
    widget.onHold?.call(false);
  }

  double? _portraitVideoEnd(BuildContext context) {
    if (widget.tv || widget.videoOnly) return null;
    final size = _roomRenderBox()?.size ?? MediaQuery.maybeSizeOf(context);
    if (size == null || PanelGeometry64.side(size)) return null;
    final headH = LiveRoomHeading.toolbarHeight(context) +
        (plan.flag('audience') && widget.audience != null ? 26.0 : 0.0) +
        (plan.rows[1].any((t) => t != 'follow') ? 48.0 : 0.0);
    return headH +
        math.min(math.max(0.0, size.height - headH - 144.0), size.width * 9 / 16);
  }

  void edit(int z) async {
    if (!mounted || _sheet || drag != null) return;
    if (widget.archiveFullscreen != null && z != 2 && z != 3) z = 3;
    final baseline = plan, previous = [..._past], future = [..._future];
    setState(() => _sheet = true);
    widget.onHold?.call(true);
    try {
      final ok = await PanelHost64.open<bool>(
        context,
        mode: PanelMode64.conversation,
        videoEnd: _portraitVideoEnd(context),
        left: widget.panelLeft || InteractionConfig64.of(context).leftHandArc,
        tv: widget.tv,
        width: widget.panelWidth,
        label: '关闭布局编辑器',
        builder: (_) => _Editor(owner: this, zone: z),
      );
      if (!mounted) return;
      if (ok != true) {
        _past
          ..clear()
          ..addAll(previous);
        _future
          ..clear()
          ..addAll(future);
        setState(() => plan = baseline);
      }
    } finally {
      if (mounted) {
        setState(() => _sheet = false);
        widget.onHold?.call(false);
      }
    }
  }

  Widget field(String id, Widget child) {
    final z = switch (id) {
      'send' => 6,
      'tabs' => 4,
      'heading' => 1,
      _ => 5,
    };
    return target(
      z,
      id,
      draggable(id, child, label: ['', '', '', '', '标签位置', '消息字段', '发送位置'][z]),
    );
  }

  void place(String id, int z, String? dest, int side) {
    if (!mounted) return;
    final before = revision;
    final intent = z == 0
        ? DropIntent64.remove
        : DropGeometry64.fieldZones.containsKey(id)
        ? DropIntent64.fieldOption
        : dest == null
        ? DropIntent64.emptyLane
        : side < 0
        ? DropIntent64.insertBefore
        : side > 0
        ? DropIntent64.insertAfter
        : DropIntent64.swap;
    final next = DropGeometry64.applyTarget(
      plan,
      id,
      DropTarget64(zone: z, dest: dest, side: side, intent: intent),
    );
    apply(next);
    if (before != revision) {
      final text = _tools[id]?.$1 ?? '位置';
      message(
        z == 0 ? '已移除$text' : '$text · ${RoomPlan.zones[z]}',
        revert: true,
      );
    }
  }

  Widget target(
    int z,
    String? dest,
    Widget child, {
    int rowIndex = 0,
    int? anchorGroup,
    int? align,
    bool dualRow = false,
    double safeGap = 0.0,
    bool isLaneWidget = false,
  }) {
    final bin = z == 0;
    final field = DropGeometry64.fieldZones;
    final isToolSlot = dest != null && !field.containsKey(dest);

    Widget inner = DragTarget<_Pick>(
      onWillAcceptWithDetails: (e) {
        final snapshot = _dropSnapshot ?? _captureDropSnapshot();
        return DropGeometry64.canAccept(
          plan,
          snapshot,
          e.data.id,
          z,
          dest: dest,
        );
      },
      onAcceptWithDetails: (e) {
        final session = _dragSession.current;
        if (session == null ||
            session.sessionId != _activeSessionId ||
            session.dragId != e.data.id) {
          return;
        }
        final pointer = session.lastPointer;
        if (pointer == null) return;
        _commitDrag(session.sessionId, e.data.id, pointer);
      },
      builder: (ctx, active, invalid) => ValueListenableBuilder<DropResolution64?>(
        valueListenable: _previewNotifier,
        child: child,
        builder: (context, preview, content) {
          final previewTarget = preview?.target;
          final hover = dest == null
              ? (active.isNotEmpty ||
                    (previewTarget?.zone == z && previewTarget?.dest == null))
              : (previewTarget?.zone == z && previewTarget?.dest == dest) ||
                    (previewTarget == null && active.isNotEmpty);
          final movable =
              drag != null &&
              (widget.archiveFullscreen == null || z == 2 || z == 3) &&
              (field[drag] == z || plan.accepts(drag!, z));
          return DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: hover ? const Color(0x303b9dff) : null,
              border: hover || dest == null && movable
                  ? Border.all(
                      color: bin ? Colors.redAccent : const Color(0xff75c4ff),
                      width: hover ? 2 : 1,
                    )
                  : null,
            ),
            child: content,
          );
        },
      ),
    );

    if (isToolSlot) {
      inner = _SlotSlide64(
        slotId: dest,
        planRevision: revision,
        previewListenable: _previewNotifier,
        child: inner,
      );
    }

    if (dest == null) {
      return _LaneAnchor64(
        owner: this,
        zone: z,
        align: align ?? ((z == 2 || z == 3) ? plan.getValue(plan.alignKey(z)) : 0),
        dualRow: dualRow,
        safeGap: safeGap,
        isLaneWidget: isLaneWidget,
        child: inner,
      );
    }
    return _SlotAnchor64(
      owner: this,
      id: dest,
      zone: z,
      rowIndex: rowIndex,
      anchorGroup: anchorGroup,
      child: inner,
    );
  }

  Widget draggable(String id, Widget child, {String? label}) {
    if (plan.pins.contains(id)) return child;
    final item = _Pick(id);
    return LongPressDraggable<_Pick>(
      key: ValueKey('room64-drag-$id'),
      data: item,
      hitTestBehavior: HitTestBehavior.opaque,
      delay: const Duration(milliseconds: 240),
      maxSimultaneousDrags: 1,
      rootOverlay: true,
      onDragStarted: () => start(id),
      onDragUpdate: (e) {
        final sid = _activeSessionId;
        if (sid != null && drag == id) {
          _updateDrag(sid, id, e.globalPosition);
        }
      },
      onDragEnd: (details) {
        if (!mounted) return;
        final sid = _activeSessionId;
        final matching = sid != null && drag == id;
        final result = matching ? _dragSession.finish(sid) : null;
        if (matching) end();
        if (result != null && result.shouldOpenEditor) {
          edit(
            const {'send': 6, 'tabs': 4, 'fields': 5}[id] ??
                math.max(1, plan.zone(id)),
          );
        }
      },
      childWhenDragging: Opacity(opacity: 0.28, child: child),
      feedback: Transform.translate(
        offset: const Offset(0, -38),
        child: Material(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: BorderRadius.circular(24),
          elevation: 6,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(
              label ?? _tools[id]!.$1,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
      child: child,
    );
  }

  Widget _archiveTop(double width, double height) {
    if (height < 96) return const SizedBox.shrink();
    final full = widget.archiveFullscreen == true;
    final tools = _Lane(
      this,
      2,
      width: full ? width : math.max(0.0, width - 48),
      canExpand: height >= 340,
    );
    return DecoratedBox(
      decoration: _videoScrim(true),
      child: full
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [_videoTitle(width), tools],
            )
          : Row(
              children: [
                SizedBox.square(
                  dimension: 48,
                  child: IconButton(
                    tooltip: '返回',
                    onPressed: widget.onBack,
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                      shadows: [Shadow(blurRadius: 5)],
                    ),
                  ),
                ),
                Expanded(child: tools),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showing = (widget.visible && widget.ready) || drag != null || _sheet;
    if (widget.videoOnly) {
      final split = widget.splitDiscussion;
      final player = Material(
        color: Colors.black,
        child: LayoutBuilder(
          builder: (ctx, bounds) {
            final w = bounds.maxWidth, h = bounds.maxHeight;
            return Stack(
              fit: StackFit.expand,
              children: [
                widget.video,
                if (showing)
                  Align(
                    alignment: Alignment.topCenter,
                    child: widget.archiveFullscreen != null
                        ? _archiveTop(w, h)
                        : Container(
                            decoration: widget.providerVideo
                                ? _videoScrim(true)
                                : null,
                            padding: widget.tv && widget.providerVideo
                                ? const EdgeInsets.fromLTRB(20, 14, 20, 0)
                                : null,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!split)
                                  if (h > 210)
                                    _videoTitle(w)
                                  else
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: BackButton(
                                        color: Colors.white,
                                        onPressed: widget.onBack,
                                      ),
                                    ),
                                if (h >= (split ? 96 : 144))
                                  _Lane(
                                    this,
                                    2,
                                    width: widget.tv && widget.providerVideo
                                        ? w - 40
                                        : w,
                                    canExpand: h >= 340,
                                  ),
                              ],
                            ),
                          ),
                  ),
                if (showing &&
                    !split &&
                    widget.onScreenLock != null &&
                    h >= 290)
                  Align(
                    alignment: widget.panelLeft
                        ? const Alignment(-.91, 0)
                        : const Alignment(.91, 0),
                    child: IconButton.filled(
                      tooltip: '锁定画面',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white30),
                        minimumSize: const Size.square(44),
                      ),
                      onPressed: widget.onScreenLock,
                      icon: const Icon(AstraIcons.lock, size: 21),
                    ),
                  ),
                if (showing && h >= (split ? 48 : 96))
                  Align(
                    alignment: Alignment.bottomCenter,
                    child:
                        widget.archiveFullscreen == true && widget.ruler != null
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (h >= 208) widget.ruler!,
                              _Lane(this, 3, width: w, canExpand: h >= 400),
                            ],
                          )
                        : widget.tv && widget.providerVideo
                        ? DecoratedBox(
                            decoration: _videoScrim(false),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                24,
                                16,
                                24,
                                24,
                              ),
                              child: _Lane(
                                this,
                                3,
                                width: w - 48,
                                canExpand: h >= 380,
                              ),
                            ),
                          )
                        : _Lane(this, 3, width: w, canExpand: h >= 340),
                  ),
              ],
            );
          },
        ),
      );
      if (!split) return Room64Scope._(this, plan, drag, child: player);
      final rail = SizedBox(
        width: widget.panelWidth,
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: widget.discussion,
        ),
      );
      return Room64Scope._(
        this,
        plan,
        drag,
        child: SafeArea(
          child: Column(
            children: [
              _heading(),
              Expanded(
                child: Row(
                  children: [
                    if (widget.panelLeft && !_collapsed) rail,
                    Expanded(child: player),
                    if (!widget.panelLeft && !_collapsed) rail,
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Room64Scope._(
      this,
      plan,
      drag,
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
        body: SafeArea(
          child: Column(
            children: [
              _heading(),
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, b) {
                    final h = b.maxHeight, w = b.maxWidth;
                    final adjust = widget.adaptive && h > 400 && h > w;
                    final maxH = math.max(0.0, h - 144);
                    final videoH = adjust
                        ? (h * (share ?? (widget.immersive ? .65 : .51)))
                              .clamp(126.0, maxH - 22)
                              .toDouble()
                        : math.min(maxH, w * 9 / 16);
                    void resize(double value) => setState(
                      () => share = (value / h).clamp(.3, .72).toDouble(),
                    );
                    return Stack(
                      children: [
                        Column(
                          children: [
                            SizedBox(
                              height: videoH,
                              child: ClipRect(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    const ColoredBox(color: Colors.black),
                                    widget.video,
                                    if (showing && videoH >= 96)
                                      Align(
                                        alignment: Alignment.topCenter,
                                        child: _Lane(
                                          this,
                                          2,
                                          width: w,
                                          canExpand: videoH >= 244,
                                        ),
                                      ),
                                    if (showing && videoH >= 48)
                                      Align(
                                        alignment: Alignment.bottomCenter,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (widget.ruler != null &&
                                                videoH >= 156)
                                              SizedBox(
                                                height: 44,
                                                child: widget.ruler,
                                              ),
                                            _Lane(
                                              this,
                                              3,
                                              width: w,
                                              canExpand:
                                                  videoH >= 244 &&
                                                  widget.ruler == null,
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (adjust)
                              Semantics(
                                label: '聊天区高度',
                                slider: true,
                                onIncrease: () => resize(videoH - 48),
                                onDecrease: () => resize(videoH + 48),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onVerticalDragUpdate: (e) => resize(
                                    (share ?? videoH / h) * h + e.delta.dy,
                                  ),
                                  onTap: () => resize(
                                    h * (videoH / h > .56 ? .44 : .65),
                                  ),
                                  child: SizedBox(
                                    height: 22,
                                    child: Center(
                                      child: Container(
                                        height: 4,
                                        width: 40,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                          color: Theme.of(ctx)
                                              .colorScheme
                                              .outlineVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Expanded(child: widget.discussion),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The same header lane stays editable in fullscreen. Never duplicate
  // the audio or PiP actions if either was moved to the title.
  Widget _videoTitle(double width) {
    final immersive = widget.fullscreen;
    final providerSplit =
        widget.providerVideo && !widget.tv && !immersive && width >= 452;
    final items = immersive || providerSplit ? plan.rows[1] : const <String>[];
    final roomForCompose = width >= 212 + items.length * 48;
    final vpnTag = items.contains('vpn') &&
            width >= 420 &&
            widget.vpnLabel != null &&
            widget.vpnLabel!.trim().isNotEmpty
        ? widget.vpnLabel!.trim()
        : null;
    final vpnWidth = vpnTag == null
        ? 48.0
        : (_measureVpnPillWidth(context, vpnTag) ?? 48.0);
    final tools = <Widget>[
      for (final id in items)
        tool(
          id,
          1,
          width: id == 'vpn' && vpnTag != null ? vpnWidth : 48.0,
          caption: id == 'vpn' ? vpnTag : null,
        ),
    ];
    return target(
      1,
      null,
      Container(
        height: 48,
        color: widget.archiveFullscreen == true || widget.providerVideo
            ? null
            : Colors.black45,
        child: Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
            if (widget.archiveFullscreen == null &&
                widget.playbackReadout != null &&
                width >= 640 &&
                MediaQuery.textScalerOf(context).scale(12) <= 18)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: widget.playbackReadout,
              ),
            if (plan.flag('followLeft')) ...tools,
            Expanded(
              child: GestureDetector(
                onLongPress: () =>
                    edit(widget.archiveFullscreen != null ? 2 : 1),
                child: Text(
                  providerSplit
                      ? (plan.flag('hostFirst')
                            ? widget.host + ' · ' + widget.title
                            : widget.title + ' · ' + widget.host)
                      : plan.flag('hostFirst') && widget.host.isNotEmpty
                      ? widget.host
                      : widget.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (widget.archiveFullscreen == true &&
                widget.playbackReadout != null)
              widget.playbackReadout!,
            if (immersive &&
                roomForCompose &&
                widget.actions['phrases'] != null)
              IconButton(
                tooltip: '发送本地弹幕',
                onPressed: widget.actions['phrases'],
                icon: const Icon(
                  AstraIcons.discussion,
                  color: Colors.white,
                  size: 21,
                ),
              ),
            if (!plan.flag('followLeft')) ...tools,
            IconButton(
              tooltip: widget.menuInVideo ? '更多操作' : '布局与操作',
              onLongPress: () => edit(1),
              onPressed: widget.menuInVideo ? widget.onMore : () => edit(2),
              icon: const Icon(AstraIcons.roomMenu, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heading() {
    final has = plan.rows[1].contains('follow');
    final extras = plan.rows[1].where((t) => t != 'follow').toList();
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: target(
        1,
        null,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: LiveRoomHeading.toolbarHeight(context),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: BackButton(onPressed: widget.onBack),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onLongPress: () => edit(1),
                      child: LiveRoomHeading(
                        title: plan.flag('hostFirst') && widget.host.isNotEmpty
                            ? widget.host
                            : widget.title,
                        host: plan.flag('hostFirst') && widget.host.isNotEmpty
                            ? widget.title
                            : widget.host,
                        avatar: plan.flag('avatar') ? widget.avatar : null,
                        following: widget.following,
                        showFollow: has,
                        trailing: widget.historyAction,
                        leftFollow: plan.flag('followLeft'),
                        compact: plan.flag('compactFollow'),
                        wrapFollow: (child) =>
                            target(1, 'follow', draggable('follow', child)),
                        onFollow: widget.actions['follow'] ?? () {},
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('room64-menu'),
                    tooltip: ClientWords.of(context, '播放设置'),
                    onLongPress: () => edit(1),
                    onPressed: widget.onMore,
                    icon: const Icon(AstraIcons.roomMenu),
                  ),
                ],
              ),
            ),
            if (plan.flag('audience') && widget.audience != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: widget.audience,
                  ),
                ),
              ),
            if (extras.isNotEmpty)
              LayoutBuilder(
                builder: (context, bounds) {
                  final free = math.max(
                    0.0,
                    bounds.maxWidth - extras.length * 48.0,
                  );
                  String? vpnTag;
                  double vpnWidth = 48.0;
                  if (extras.contains('vpn') &&
                      widget.vpnLabel != null &&
                      widget.vpnLabel!.trim().isNotEmpty) {
                    final candidate = widget.vpnLabel!.trim();
                    final req = _measureVpnPillWidth(context, candidate);
                    if (req != null && req - 48.0 <= free) {
                      vpnTag = candidate;
                      vpnWidth = req;
                    }
                  }
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: PureLiveTokens64.of(context).hairline,
                          width: PureLiveTokens64.of(context).borderWidth,
                        ),
                      ),
                    ),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          for (final t in extras)
                            tool(
                              t,
                              1,
                              width: t == 'vpn' ? vpnWidth : 48.0,
                              caption: t == 'vpn' ? vpnTag : null,
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _Pick {
  _Pick(this.id);
  final String id;
}

class _LaneBoxEntry64 {
  _LaneBoxEntry64({
    required this.context,
    required this.zone,
    required this.align,
    required this.dualRow,
    required this.safeGap,
    required this.isLaneWidget,
  });

  final BuildContext context;
  int zone;
  int align;
  bool dualRow;
  double safeGap;
  bool isLaneWidget;
}

class _SlotBoxEntry64 {
  _SlotBoxEntry64({
    required this.context,
    required this.id,
    required this.zone,
    required this.rowIndex,
    required this.anchorGroup,
    required this.isOverflow,
  });

  final BuildContext context;
  String id;
  int zone;
  int rowIndex;
  int? anchorGroup;
  bool isOverflow;
}

class _LaneAnchor64 extends StatefulWidget {
  const _LaneAnchor64({
    required this.owner,
    required this.zone,
    required this.align,
    required this.dualRow,
    required this.safeGap,
    required this.isLaneWidget,
    required this.child,
  });

  final PortraitRoom64State owner;
  final int zone;
  final int align;
  final bool dualRow;
  final double safeGap;
  final bool isLaneWidget;
  final Widget child;

  @override
  State<_LaneAnchor64> createState() => _LaneAnchor64State();
}

class _LaneAnchor64State extends State<_LaneAnchor64> {
  late _LaneBoxEntry64 _entry;

  @override
  void initState() {
    super.initState();
    _entry = _LaneBoxEntry64(
      context: context,
      zone: widget.zone,
      align: widget.align,
      dualRow: widget.dualRow,
      safeGap: widget.safeGap,
      isLaneWidget: widget.isLaneWidget,
    );
    widget.owner._laneEntries.add(_entry);
  }

  @override
  void didUpdateWidget(covariant _LaneAnchor64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.owner != widget.owner) {
      oldWidget.owner._laneEntries.remove(_entry);
      widget.owner._laneEntries.add(_entry);
    }
    _entry
      ..zone = widget.zone
      ..align = widget.align
      ..dualRow = widget.dualRow
      ..safeGap = widget.safeGap
      ..isLaneWidget = widget.isLaneWidget;
  }

  @override
  void dispose() {
    widget.owner._laneEntries.remove(_entry);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _SlotAnchor64 extends StatefulWidget {
  const _SlotAnchor64({
    required this.owner,
    required this.id,
    required this.zone,
    required this.rowIndex,
    this.anchorGroup,
    this.isOverflow = false,
    required this.child,
  });

  final PortraitRoom64State owner;
  final String id;
  final int zone;
  final int rowIndex;
  final int? anchorGroup;
  final bool isOverflow;
  final Widget child;

  @override
  State<_SlotAnchor64> createState() => _SlotAnchor64State();
}

class _SlotAnchor64State extends State<_SlotAnchor64> {
  late _SlotBoxEntry64 _entry;

  @override
  void initState() {
    super.initState();
    _entry = _SlotBoxEntry64(
      context: context,
      id: widget.id,
      zone: widget.zone,
      rowIndex: widget.rowIndex,
      anchorGroup: widget.anchorGroup,
      isOverflow: widget.isOverflow,
    );
    widget.owner._slotEntries.add(_entry);
  }

  @override
  void didUpdateWidget(covariant _SlotAnchor64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.owner != widget.owner) {
      oldWidget.owner._slotEntries.remove(_entry);
      widget.owner._slotEntries.add(_entry);
    }
    _entry
      ..id = widget.id
      ..zone = widget.zone
      ..rowIndex = widget.rowIndex
      ..anchorGroup = widget.anchorGroup
      ..isOverflow = widget.isOverflow;
  }

  @override
  void dispose() {
    widget.owner._slotEntries.remove(_entry);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// GPU-only horizontal sibling displacement animated via [MotionPolicy64]-gated
/// Hooke spring (snaps cleanly on plan commit or ink/reducedMotion).
class _SlotSlide64 extends StatefulWidget {
  const _SlotSlide64({
    required this.slotId,
    required this.planRevision,
    required this.previewListenable,
    required this.child,
  });

  final String slotId;
  final int planRevision;
  final ValueListenable<DropResolution64?> previewListenable;
  final Widget child;

  @override
  State<_SlotSlide64> createState() => _SlotSlide64State();
}

class _SlotSlide64State extends State<_SlotSlide64>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  double _targetDx = 0.0;

  @override
  void initState() {
    super.initState();
    final initial =
        widget.previewListenable.value?.siblingOffsets[widget.slotId] ?? 0.0;
    _targetDx = initial;
    _ctrl = AnimationController.unbounded(vsync: this, value: initial);
    widget.previewListenable.addListener(_onPreviewChanged);
  }

  @override
  void didUpdateWidget(covariant _SlotSlide64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.previewListenable != widget.previewListenable) {
      oldWidget.previewListenable.removeListener(_onPreviewChanged);
      widget.previewListenable.addListener(_onPreviewChanged);
    }
    if (oldWidget.planRevision != widget.planRevision ||
        oldWidget.slotId != widget.slotId) {
      final nextDx =
          widget.previewListenable.value?.siblingOffsets[widget.slotId] ?? 0.0;
      _targetDx = nextDx;
      _ctrl.stop();
      _ctrl.value = nextDx;
      return;
    }
    _onPreviewChanged();
  }

  void _onPreviewChanged() {
    if (!mounted) return;
    final nextDx =
        widget.previewListenable.value?.siblingOffsets[widget.slotId] ?? 0.0;
    if ((nextDx - _targetDx).abs() < 0.01) return;
    _targetDx = nextDx;

    final cfg = InteractionConfig64.of(context);
    final policy = MotionPolicy64(
      profile: cfg.motionProfile,
      reducedMotion: cfg.reducedMotion,
      tickerEnabled: TickerMode.valuesOf(context).enabled,
    );
    final spring = policy.resolveSpring(
      spatial: MotionTokens64.spatial,
      snappy: MotionTokens64.snappy,
    );
    if (spring == null) {
      _ctrl.stop();
      _ctrl.value = nextDx;
      return;
    }
    _ctrl.animateWith(
      SpringSimulation(spring, _ctrl.value, nextDx, _ctrl.velocity),
    );
  }

  @override
  void dispose() {
    widget.previewListenable.removeListener(_onPreviewChanged);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        key: ValueKey('room64-slide-${widget.slotId}'),
        offset: Offset(_ctrl.value, 0),
        child: child,
      ),
    );
  }
}

List<InlineSpan> room64Metadata(
  RoomPlan? plan, {
  required List<InlineSpan> badges,
  required List<InlineSpan> author,
}) => plan?.flag('nameFirst') == true
    ? [...author, ...badges]
    : [...badges, ...author];

Color room64NameColor(ColorScheme c, RoomPlan? plan, String name) {
  if (plan?.flag('tint') != true) return c.primary;
  final tones = c.brightness == Brightness.dark
      ? const [
          Color(0xff9abfff),
          Color(0xff83d8bc),
          Color(0xffd4aeff),
          Color(0xffefba8e),
        ]
      : const [
          Color(0xff315f9a),
          Color(0xff126d60),
          Color(0xff824b98),
          Color(0xff95531d),
        ];
  return tones[name.runes.fold<int>(0, (a, b) => a + b) % tones.length];
}
