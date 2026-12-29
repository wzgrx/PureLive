part of 'framework.dart';

const _bands = ['独立', 'A', 'B', 'C', 'D'];
const _spacing = [0, 4, 8, 12, 16, 24];
const _lockedStages = {'lock', 'clean', 'splash'};
const _fixedKinds = {
  'confirm',
  'wipe',
  'quit',
  'pair',
  'check',
  'splash',
  'auth',
  'permission',
  'pin',
  'password',
  'qr',
  'login',
};
bool _fixedTvSurface(SurfaceSpec64 b) {
  if (!b.tv) return false;
  if (b.id == 'tv.route.LivePlay')
    return b.stage == 'error' || b.stage == 'loading';
  if (b.id.startsWith('detail.tv'))
    return const {
      'Empty',
      'Line',
      'Pair',
      'Motion',
      'Restore',
      'Logs',
      'Update',
    }.contains(b.id.substring(9));
  if (!b.id.startsWith('ui.tv.')) return false;
  return const {
        'notice',
        'state',
        'choice',
        'help',
        'super',
        'order',
        'platform',
        'icons',
      }.contains(b.kind) ||
      const {'ui.tv.screenshot', 'ui.tv.channel'}.contains(b.id) ||
      b.kind == 'form' &&
          b.items.every(
            (s) =>
                s.contains('=') ||
                const {
                  '添加',
                  '保存',
                  '确认',
                  '跳转',
                  '创建',
                  '取消',
                  '清空备注',
                  '筛选',
                }.contains(s),
          );
}

bool supportsIndividual64(SurfaceSpec64 b) =>
    !b.protected &&
    !_fixedTvSurface(b) &&
    (!b.watchSample || b.watchCanMove) &&
    (!b.utility || b.movableUtility) &&
    !(b.isBrowseExample &&
        ({
              'choice',
              'platforms',
              'order',
              'limit',
              'clock',
              'calendar',
              'schedule',
              'filter',
              'move',
              'fallbackOrder',
              'size',
              'import',
              'export',
              'areaForm',
            }.contains(b.kind) ||
            (b.kind == 'form' &&
                b.items.every(
                  (item) => item.contains('=') || item == '清空备注',
                )))) &&
    (b.group != 'translation' || b.captionMovable) &&
    b.id != 'route.Splash' &&
    !_fixedKinds.contains(b.kind) &&
    !_lockedStages.contains(b.stage) &&
    b.scene != '0.locked';

/// Keys are qualified before persistence. Missing entries always use the original layout.
class _Placement {
  const _Placement({
    this.edge = -1,
    this.align = 1,
    this.gap = 1,
    this.group = 0,
    this.lock = false,
    this.order = 0,
  });
  final int edge, align, gap, group, order;
  final bool lock;
  _Placement withChanges({
    int? edge,
    int? align,
    int? gap,
    int? group,
    bool? lock,
    int? order,
  }) => _Placement(
    edge: edge ?? this.edge,
    align: align ?? this.align,
    gap: gap ?? this.gap,
    group: group ?? this.group,
    lock: lock ?? this.lock,
    order: order ?? this.order,
  );
  List<int> encode() => [edge, align, gap, group, lock ? 1 : 0, order];
  static _Placement? decode(dynamic raw) {
    if (raw is! List || raw.length != 6 || raw.any((v) => v is! int))
      return null;
    const limits = [3, 2, 5, 4, 1, 1000000];
    for (var i = 0; i < 6; i++)
      if (raw[i] < (i == 0 ? -1 : 0) || raw[i] > limits[i]) return null;
    return _Placement(
      edge: raw[0],
      align: raw[1],
      gap: raw[2],
      group: raw[3],
      lock: raw[4] == 1,
      order: raw[5],
    );
  }
}

Map<String, dynamic> _validatePieces(dynamic raw) {
  final out = <String, dynamic>{};
  if (raw is Map) {
    for (final entry in raw.entries.take(400)) {
      final k = entry.key;
      if (k is! String || k.isEmpty || k.length > 180) continue;
      final p = _Placement.decode(entry.value);
      if (p != null) out[k] = p.encode();
    }
  }
  return out;
}

class _Bit {
  const _Bit(
    this.id,
    this.label,
    this.icon,
    this.run, {
    this.active = false,
    this.words = false,
    this.fixed = false,
  });
  final String id, label;
  final IconData icon;
  final VoidCallback run;
  final bool active, words, fixed;
}

typedef _Changes = ({Map<String, dynamic> page, Map<String, dynamic> device});

extension _Independent64 on _Frame {
  bool get itemEnabled => supportsIndividual64(b);
  bool get pageFrozen => personal['frozen'] == 1;
  bool fixedHere(String id) =>
      pageFrozen || placeOf(id).lock || bits[id]?.fixed == true;
  bool separated(String key) =>
      itemEnabled &&
      !nativeRoom &&
      placeOf(key).edge >= 0 &&
      placeOf(key).edge != 2;
  Map<String, dynamic> itemStore(String key) =>
      key.startsWith('nav:') || key.startsWith('tv:') ? shared : personal;
  Map<String, dynamic> entries64(String key) =>
      itemStore(key)['zoneItems'] ?? const <String, dynamic>{};
  _Placement placeOf(String key) =>
      _Placement.decode(entries64(key)[key]) ?? const _Placement();
  void writeItem(String id, _Placement? p) {
    final map = itemStore(id);
    final entries = <String, dynamic>{...entries64(id)};
    if (p == null) {
      entries.remove(id);
    } else {
      entries[id] = p.encode();
    }
    if (entries.isEmpty) {
      map.remove('zoneItems');
    } else {
      map['zoneItems'] = entries;
    }
  }

  _Changes captureItems() =>
      (page: readLayout64(personal), device: readLayout64(shared));
  void applyItems(_Changes change) {
    personal
      ..clear()
      ..addAll(readLayout64(change.page));
    shared
      ..clear()
      ..addAll(readLayout64(change.device));
    _tabDocks.clear();
  }

  void flushItems() {
    persist();
    widget.onChrome?.call(readLayout64(shared));
  }

  void mutateItem(VoidCallback apply, {bool save = true}) {
    if (!mounted) return;
    previousItems.add(captureItems());
    if (previousItems.length > 48) previousItems.removeAt(0);
    nextItems.clear();
    update(apply);
    if (save) flushItems();
  }

  void rewindItem(bool redo) {
    final from = redo ? nextItems : previousItems;
    if (from.isEmpty) return;
    (redo ? previousItems : nextItems).add(captureItems());
    update(() => applyItems(from.removeLast()));
  }

  int get lastOrder =>
      bits.keys.fold(0, (v, key) => math.max(v, placeOf(key).order)) % 999999 +
      1;
  void moveOne(
    String id,
    int edge,
    int align, {
    bool group = false,
    bool save = true,
  }) {
    if (!bits.containsKey(id) || fixedHere(id)) return;
    final band = placeOf(id).group;
    mutateItem(() {
      final others = group && band > 0
          ? bits.keys.where((k) => placeOf(k).group == band).toList()
          : [id];
      for (final key in others) {
        if (!fixedHere(key))
          writeItem(
            key,
            placeOf(key)
                .withChanges(edge: edge, align: align, order: lastOrder),
          );
      }
    }, save: save);
  }

  String toolKey(String id) =>
      'tool:' + (perSection ? currentId + ':' : '') + id;
  void addBit(
    String id,
    String label,
    IconData icon,
    VoidCallback run, {
    bool active = false,
    bool words = false,
    bool fixed = false,
  }) {
    if (!itemEnabled) return;
    bits[id] = _Bit(
      id,
      label,
      icon,
      run,
      active: active,
      words: words,
      fixed: fixed,
    );
  }

  Widget looseSegments(
    List<String> names,
    int selected,
    ValueChanged<int> onPick, {
    List<IconData> leading = const [],
    String? keyPrefix,
  }) {
    if (!itemEnabled)
      return RoomSegments(
        names,
        selected,
        onPick,
        leading: leading,
        keyPrefix: keyPrefix,
      );
    final ids = <String>[];
    for (final (i, name) in names.indexed) {
      final tag = 'choice:' + names.first + ':' + i.toString();
      ids.add(tag);
      addBit(
        tag,
        name,
        leading.length > i ? leading[i] : Icons.view_week_outlined,
        () => onPick(i),
        active: i == selected,
        words: true,
      );
    }
    final left = [
      for (int i = 0; i < ids.length; i++)
        if (!separated(ids[i])) i,
    ];
    if (left.isEmpty) return const SizedBox.shrink();
    return RoomSegments(
      [for (final i in left) names[i]],
      left.indexOf(selected),
      (i) => onPick(left[i]),
      leading: leading.isEmpty ? const [] : [for (final i in left) leading[i]],
      keyPrefix: keyPrefix,
      decorate: (i, child) => inlineBit(ids[left[i]], child),
    );
  }

  Widget bitIcon(String key, String text, IconButton button) {
    if (button.onPressed == null) return button;
    final glyph = button.icon;
    return individual(
      'button:' + key,
      text,
      glyph is Icon ? glyph.icon ?? Icons.bolt_rounded : Icons.bolt_rounded,
      button.onPressed!,
      button,
    );
  }

  Widget individual(
    String id,
    String name,
    IconData glyph,
    VoidCallback tap,
    Widget child, {
    bool active = false,
    bool words = false,
  }) {
    if (!itemEnabled) return child;
    addBit(id, name, glyph, tap, active: active, words: words);
    return inlineBit(id, child);
  }

  Widget inlineBit(String key, Widget child) {
    if (!itemEnabled || !bits.containsKey(key)) return child;
    if (separated(key)) return const SizedBox.shrink();
    return grabBit(key, child);
  }

  void offerTopic(String id) {
    addBit(
      'tab:' + id,
      sections[id]!,
      Icons.view_day_outlined,
      () => switchSection(id),
      active: currentId == id,
      words: true,
    );
  }

  void offerButton(BuildContext context, String id) {
    final a = _actions[id]!;
    addBit(toolKey(id), a.$1, a.$2, () => invokeToolbar(context, id));
  }

  void offerRoom(BuildContext context) {
    final plan =
        (widget.roomKey ?? _roomKey).currentState?.plan ?? _layoutExample();
    for (final key in plan.rows.expand((row) => row)) {
      final info = roomToolInfo64(key);
      addBit(
        'room:' + key,
        key == 'play' ? (paused ? '继续播放' : '暂停') : info.$1,
        key == 'play'
            ? (paused ? AstraIcons.play : Icons.pause_rounded)
            : info.$2,
        () => action(context, key),
        fixed: plan.pins.contains(key),
        active: key == 'follow' && followed || key == 'dan' && dan,
      );
    }
  }

  void collectBits(BuildContext context) {
    bits.clear();
    values.remove('hasFrame');
    if (!itemEnabled) return;
    if (hasSections) for (final k in ordered) offerTopic(k);
  }

  void registerNavigation(BuildContext ctx, bool nav, bool dock) {
    if (!itemEnabled) return;
    if (nav) {
      for (final k in barItems.take(sidePreferred ? 7 : 5)) {
        final dest = _dest[k]!;
        final pinned = activePin != null && barItems.contains(activePin);
        addBit(
          'nav:' + k,
          dest.$1,
          dest.$2,
          () => goDestination(k),
          active: pinned ? k == activePin : k == sectionFamily,
        );
      }
    }
    if (dock) for (final k in layout.items) offerButton(ctx, k);
  }

  String inventoryLabel(_Bit bit) {
    if (bit.id.startsWith('room:')) {
      final key = bit.id.substring(5);
      final zone = _layoutExample().zone(key);
      if (zone > 0) return RoomPlan.zones[zone] + ' · ' + bit.label;
    }
    if (bit.id.startsWith('menu:')) return '主菜单 · ' + bit.label;
    if (bit.id.startsWith('chat:'))
      return (bit.id == 'chat:send' ? '本地输入' : '聊天标签') + ' · ' + bit.label;
    return zoneTitle(zoneOf(bit.id)) + ' · ' + bit.label;
  }

  Widget arrangeSurface(BuildContext ctx) {
    collectBits(ctx);
    final screen = compose(ctx);
    if (bits.containsKey('button:menu')) {
      for (final key in menuDestinations) {
        final data = _dest[key]!;
        addBit('menu:' + key, data.$1, data.$2, () => goDestination(key));
      }
    }
    widget.onFunctionalAreas?.call(functionalAreas());
    widget.onInventory?.call({
      for (final e in bits.entries) e.key: inventoryLabel(e.value),
    });
    if (!itemEnabled || nativeRoom) return screen;
    if (!values.containsKey('hasFrame')) {
      final top = rowKeys(0).where(separated).toList();
      final tools = rowKeys(1).where(separated).toList();
      final bar = rowKeys(3).where(separated).toList();
      if (top.isNotEmpty || tools.isNotEmpty || bar.isNotEmpty) {
        return Column(
          children: [
            if (top.isNotEmpty) zoneRow(0, top),
            if (tools.isNotEmpty) zoneRow(1, tools),
            Expanded(child: screen),
            if (bar.isNotEmpty) zoneRow(3, bar),
          ],
        );
      }
    }
    return screen;
  }
}
