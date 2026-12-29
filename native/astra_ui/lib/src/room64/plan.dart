import 'dart:convert';

/// Persistent intent only. Never persist what temporarily fit a particular frame.
class RoomPlan {
  RoomPlan._(this.rows, this.options, this.pins, this.groups);
  static const key = 'portraitRoomLayout64';
  static const zones = ['', '主播与房间', '画面上沿', '画面下沿', '聊天标签', '消息列表', '本地输入'];
  static const allowed = <String, String>{
    'play': '23',
    'full': '23',
    'follow': '1',
    'listen': '123',
    'pip': '123',
    'cast': '123',
    'vpn': '123',
    'cap': '234',
    'record': '123',
    'snap': '23',
    'flip': '123',
    'reload': '23',
    'dan': '234',
    'tune': '234',
    'quality': '23',
    'line': '23',
    'recent': '46',
    'filter': '46',
    'stats': '124',
    'style': '6',
    'phrases': '6',
    'translation': '46',
  };
  static const required = {'play', 'full'};
  static const limits = [0, 3, 14, 14, 3, 0, 3];
  static const defaults = <String, int>{
    'avatar': 1,
    'audience': 0,
    'hostFirst': 0,
    'followLeft': 0,
    'upper': 1,
    'lower': 3,
    'extra': 0,
    'quality': 0,
    'reverse': 0,
    'highlights': 1,
    'scTicker': 1,
    'filterBar': 0,
    'giftMerge': 1,
    'centerTabs': 0,
    'stamp': 0,
    'badge': 1,
    'nameFirst': 0,
    'breakLine': 0,
    'density': 1,
    'tint': 0,
    'left': 0,
    'toolsRight': 0,
    'sendCompact': 0,
    'gifts': 1,
    'compactFollow': 0,
  };
  static const alignments = ['靠左', '靠右', '居中', '均分', '分组'];
  final List<List<String>> rows;
  final Map<String, int> options;
  final Set<String> pins;
  final Map<String, int> groups;
  int getValue(String k) => options[k] ?? defaults[k]!;
  bool flag(String k) => getValue(k) == 1;
  String alignKey(int z) => z == 2 ? 'upper' : 'lower';
  int anchor(String a) => groups[a] ?? (a == 'play' || a == 'reload' ? 0 : 2);
  int zone(String id) => rows.indexWhere((r) => r.contains(id));
  bool accepts(String id, int z) =>
      z > 0 && z < 7 && (allowed[id]?.contains('$z') ?? false);
  RoomPlan clone() => RoomPlan._(
    [
      for (final r in rows) [...r],
    ],
    {...options},
    {...pins},
    {...groups},
  );
  factory RoomPlan.standard() => RoomPlan._(
    [
      [],
      ['follow'],
      ['listen', 'pip'],
      ['play', 'reload', 'dan', 'tune', 'quality', 'full'],
      [],
      [],
      ['style'],
    ],
    {},
    {},
    {},
  );
  Map<String, Object> toMap() => {
    'version': 1,
    'rows': rows,
    'options': options,
    'pins': pins.toList(),
    'groups': groups,
  };
  bool get valid {
    if (rows.length != 7 || rows[0].isNotEmpty || rows[5].isNotEmpty)
      return false;
    final seen = <String>{};
    for (int z = 1; z <= 6; z++) {
      if (rows[z].length > limits[z]) return false;
      for (final a in rows[z]) {
        if (!accepts(a, z) || !seen.add(a)) return false;
      }
    }
    if (!seen.containsAll(required) || !seen.containsAll(pins)) return false;
    for (final o in options.entries) {
      final max = switch (o.key) {
        'upper' || 'lower' => 4,
        'density' || 'quality' => 2,
        _ => 1,
      };
      if (!defaults.containsKey(o.key) || o.value < 0 || o.value > max)
        return false;
    }
    return groups.entries.every(
      (e) => allowed.containsKey(e.key) && e.value >= 0 && e.value <= 2,
    );
  }

  static RoomPlan? decode(Object? raw) {
    try {
      final x = (raw is String ? jsonDecode(raw) : raw) as Map;
      if (x['version'] != 1) return null;
      final plan = RoomPlan._(
        [for (final r in x['rows'] as List) List<String>.from(r as List)],
        Map<String, int>.from(x['options'] as Map),
        Set<String>.from(x['pins'] as List),
        Map<String, int>.from(x['groups'] as Map),
      );
      return plan.valid ? plan : null;
    } catch (_) {
      return null;
    }
  }

  // A move is atomic. Invalid reciprocal destinations never eject a tool.
  RoomPlan? move(
    String id,
    int to, {
    String? target,
    int side = 0,
    int? group,
  }) {
    final from = zone(id);
    if (pins.contains(id) || target == id || !allowed.containsKey(id))
      return null;
    final next = clone();
    if (to == 0) {
      if (from < 0 || required.contains(id)) return null;
      next.rows[from].remove(id);
      next.groups.remove(id);
      return next;
    }
    if (!accepts(id, to) || target != null && zone(target) != to) return null;
    final dest = next.rows[to];
    if (target != null && side == 0 && from > 0) {
      if (pins.contains(target) || !accepts(target, from)) return null;
      final i = dest.indexOf(target);
      next.rows[from][rows[from].indexOf(id)] = target;
      dest[i] = id;
      next.groups[id] = anchor(target);
      next.groups[target] = anchor(id);
    } else {
      if (from > 0) next.rows[from].remove(id);
      final at = target == null
          ? (side < 0 ? 0 : dest.length)
          : dest.indexOf(target) + (side > 0 ? 1 : 0);
      dest.insert(at, id);
      if (target != null) next.groups[id] = anchor(target);
      if (group != null) next.groups[id] = group;
    }
    if (!next.valid) return null;
    return next;
  }

  RoomPlan? exchange() {
    if ([...rows[2], ...rows[3]].any(pins.contains)) return null;
    final n = clone();
    n.rows[2] = [...rows[3]];
    n.rows[3] = [...rows[2]];
    n.options['upper'] = getValue('lower');
    n.options['lower'] = getValue('upper');
    return n.valid ? n : null;
  }

  bool dual(int z, double width, bool canExpand) =>
      canExpand &&
      flag('extra') &&
      width >= 390 &&
      rows[z].length > (width - 16) ~/ 48;
  double laneHeight(int z, double width, double height, {bool ruler = false}) {
    if (height < (z == 2 ? 96 : 48)) return 0;
    final seek = ruler && z == 3 && height >= 156;
    final count = rows[z].isEmpty
        ? 0
        : dual(z, width, height >= 244 && !seek)
        ? 2
        : 1;
    return 48.0 * count + (seek ? 44 : 0);
  }

  RoomPlan preset(int i) {
    final p = RoomPlan.standard();
    if (i == 1) {
      p.rows[2] = ['pip', 'cast'];
      p.rows[3] = ['play', 'dan', 'quality', 'full'];
      p.options.addAll({'density': 2, 'badge': 0});
    } else if (i == 2) {
      p.rows[4] = ['recent'];
      p.rows[6] = ['style', 'phrases'];
      p.options.addAll({'density': 0, 'stamp': 1, 'breakLine': 1});
    } else if (i == 3) {
      p.rows[2] = ['pip', 'listen'];
      p.rows[3] = ['full', 'quality', 'tune', 'dan', 'reload', 'play'];
      p.options.addAll({
        'upper': 0,
        'left': 1,
        'toolsRight': 1,
        'followLeft': 1,
      });
    }
    return p;
  }
}
