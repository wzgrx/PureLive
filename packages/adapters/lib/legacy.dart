part of 'astra_adapters.dart';

final class TransferPlan {
  const TransferPlan._(
    this.signature,
    this.favorites,
    this.history,
    this.settings,
    this.untouched,
  );
  final String signature;
  final List<Room> favorites, history;
  final Json settings;
  final List<String> untouched;
}

extension Transfer on RoomStore {
  // No cookies, secrets, request headers, arbitrary file names or authenticated URLs.
  static const _publicKeys = {
    'language',
    'preferredVideoCodec',
    'videoFitIndex',
    'page_size_options_raw',
    'showElapsed',
    'scrollHost',
    'useDark',
    'tvMode',
  };
  static Json _preferences(Json settings) {
    final result = <String, Object?>{};
    final lang = settings['language'] ?? settings['languageName'];
    if (lang is String && lang.isNotEmpty) result['language'] = lang;
    final old = settings['preferH264']?.toString().toLowerCase();
    final codec = settings['preferredVideoCodec'];
    if (codec is String && codec.isNotEmpty) {
      result['preferredVideoCodec'] = codec;
    } else if (old == 'true' || old == 'false') {
      result['preferredVideoCodec'] = old == 'true' ? 'h264' : 'auto';
    }
    if (settings.containsKey('videoFitIndex')) {
      final value = int.tryParse(settings['videoFitIndex'].toString());
      result['videoFitIndex'] = value != null && value >= 0 && value < 6
          ? value
          : 0;
    }
    final page =
        settings['page_size_options_raw'] ?? settings['pageSizeOptions'];
    if (page != null) {
      final values = (page is List ? page : page.toString().split(','))
          .map((e) => int.tryParse(e.toString().trim()))
          .whereType<int>()
          .where((i) => i > 0)
          .toSet();
      if (values.isNotEmpty) result['page_size_options_raw'] = values.join(',');
    }
    for (final k in ['showElapsed', 'scrollHost', 'useDark', 'tvMode']) {
      if (settings[k] is bool) result[k] = settings[k];
    }
    return result;
  }

  TransferPlan previewBackup(String raw) {
    final obj = jsonDecode(raw);
    if (obj is! Json) throw const FormatException('备份格式错误');
    final v = obj['backupVersion'];
    if (v != null && (v is! int || v > 4 || v < 1))
      throw const FormatException('备份版本不支持');
    List<Room> section(String name, String key) {
      final nested = obj[name];
      if (nested != null && nested is! Json)
        throw FormatException('备份分组错误 $name');
      final items = (nested as Json?)?[key] ?? obj[key];
      if (items == null) return [];
      if (items is! List || items.length > 100000)
        throw const FormatException('列表无效');
      final result = <RoomId, Room>{};
      for (final data in items) {
        if (data is! Json) throw const FormatException('房间数据无效');
        final room = Room.read(data);
        result.putIfAbsent(room.id, () => room);
      }
      return List.unmodifiable(result.values);
    }

    final only = obj['backupScope'] == 'favorites';
    final favorites = section('favorite', 'favoriteRooms');
    final history = only ? <Room>[] : section('history', 'historyRooms');
    final settings = only || obj['settingsIncluded'] == false
        ? <String, Object?>{}
        : _preferences({
            ...obj,
            for (final e in obj.values.whereType<Json>()) ...e,
          });
    if (favorites.isEmpty && history.isEmpty && settings.isEmpty)
      throw const FormatException('没有可合并的房间或设置');
    return TransferPlan._(
      sha256.convert(utf8.encode(raw)).toString(),
      favorites,
      history,
      Map.unmodifiable(settings),
      const [],
    );
  }

  TransferPlan previewLegacy(File source) {
    final old = sqlite3.open(source.absolute.path, mode: OpenMode.readOnly);
    try {
      old.execute('PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; BEGIN');
      if (old.userVersion < 1 || old.userVersion > 4)
        throw const FormatException('旧库版本不支持');
      if (old.select('PRAGMA quick_check').first.values.first != 'ok')
        throw const FormatException('旧库校验未通过');
      final tables = old
          .select(
            "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
          )
          .map((r) => r['name'] as String)
          .toSet();
      const consumed = {'follows', 'history', 'settings'};
      if (!tables.containsAll(consumed))
        throw const FormatException('缺少历史、关注或设置表');
      List<Object?> rows(String sql) =>
          old.select(sql).map((r) => jsonDecode(r['room'] as String)).toList();
      final plan = previewBackup(
        jsonEncode({
          'favoriteRooms': rows(
            'SELECT room FROM follows ORDER BY position ASC',
          ),
          'historyRooms': rows('SELECT room FROM history ORDER BY seq DESC'),
          'settings': {
            for (final r in old.select(
              'SELECT key,value FROM settings ORDER BY key',
            ))
              if (_publicKeys.contains(r['key']) ||
                  ['languageName', 'preferH264'].contains(r['key']))
                r['key'] as String: jsonDecode(r['value'] as String),
          },
        }),
      );
      return TransferPlan._(
        plan.signature,
        plan.favorites,
        plan.history,
        plan.settings,
        tables.difference(consumed).toList()..sort(),
      );
    } finally {
      old.close();
    }
  }

  bool merge(TransferPlan plan) {
    bool applied = false;
    _write(() {
      if (_db.select('SELECT 1 FROM imports WHERE hash=?', [
        plan.signature,
      ]).isNotEmpty)
        return;
      for (final room in plan.favorites.reversed) {
        _save('follow', room, keep: true);
      }
      for (final room in plan.history.reversed) {
        _save('history', room, keep: true);
      }
      for (final entry in plan.settings.entries) {
        _db.execute('INSERT OR IGNORE INTO preferences VALUES (?,?)', [
          entry.key,
          jsonEncode(entry.value),
        ]);
      }
      _db.execute('INSERT INTO imports VALUES(?,?)', [
        plan.signature,
        DateTime.now().millisecondsSinceEpoch,
      ]);
      applied = true;
    });
    return applied;
  }

  String exportFavorites() {
    final allowed = favorites.where(
      (r) => !{'direct', 'iptv', 'file'}.contains(r.id.source),
    );
    return jsonEncode({
      'backupVersion': 4,
      'backupScope': 'favorites',
      'favorite': {
        'favoriteRooms': [
          for (final room in allowed)
            {
              'roomId': room.id.value,
              'platform': room.id.source,
              'title': room.title,
              'nick': room.name,
            },
        ],
      },
    });
  }
}
