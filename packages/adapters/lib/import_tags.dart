part of 'astra_adapters.dart';

/// Neon stores tag references as IDs. Some SQLite exports use integer IDs,
/// while JSON backups use strings. Never let a duplicate change what an
/// earlier room, sorting preference or live-open rule refers to.
final class _ImportTagIndex {
  _ImportTagIndex.read(Object? section) {
    if (section==null) return;
    if (section is! Json) throw const FormatException('标签结构无效');
    final rows=section['tags'];
    if (rows==null) return;
    if (rows is! List || rows.length>10000) throw const FormatException('标签结构无效');
    catalog=TagDirectory.read(rows);
    for (final row in rows.whereType<Json>()) {
      final id=_id(row['id']);
      if (id==null || _conflicts.contains(id)) continue;
      final raw=row['name'];
      final name=raw is String && raw.length<=80 ? raw.trim() : null;
      if (name==null || !catalog.containsKey(name) ||
          (_names.containsKey(id) && _names[id]!=name)) {
        _conflicts.add(id);
        _names.remove(id);
      } else {
        _names[id]=name;
      }
    }
  }

  Map<String,String> catalog=const {};
  final _names=<String,String>{};
  final _conflicts=<String>{};
  bool get hasConflicts=>_conflicts.isNotEmpty;

  static String? _id(Object? raw) {
    if (raw is int) return raw.toString();
    if (raw is! String || raw.length>256 || raw.contains('\u0000')) return null;
    final id=raw.trim();
    return id.isEmpty?null:id;
  }

  String? resolve(Object? raw)=>_names[_id(raw)];

  // Neon refresh settings refer to this file's tag IDs. The independent
  // Astra settings section stores names, including for settings-only sync.
  // Never interpret an unmapped numeric ID as a local tag of the same name.
  List<String>? alertLabels(List input,{required bool byName}) {
    final labels=<String>{};
    for(final entry in input) {
      final name=byName && entry is String?entry.trim():resolve(entry);
      if(name==null || name.isEmpty || name.length>80 || name.contains('\u0000')) return null;
      labels.add(name);
    }
    return labels.toList();
  }

  String? ruleName(Object? raw,Object? inline) {
    final id=_id(raw);
    if (id==null || _conflicts.contains(id)) return null;
    final label=_names[id];
    if (label!=null) {
      return inline==null || (inline is String && inline.trim()==label) ? label : null;
    }
    // Standalone Astra plans can carry the original name without a directory.
    if (inline is! String || inline.length>80 || inline.contains('\u0000')) return null;
    final name=inline.trim();
    if (name.isEmpty) return null;
    return id==sha256.convert(utf8.encode(name)).toString().substring(0,24)?name:null;
  }

  // Preferences form a single setting. Missing IDs must not silently replace
  // a user's ranking with default priorities, even on a partial import.
  RoomOrdering? ordering(Json prefs) {
    final normalized=<String,Object?>{...prefs};
    final special=prefs['specialTagId'];
    if (special!=null && special!='') {
      final tag=resolve(special);
      if (tag==null) return null;
      normalized['specialTagId']=tag;
    }
    for (final key in const ['primary','secondary']) {
      final rank=prefs[key];
      if (rank==null) continue;
      if (rank is! Json) return null;
      final ids=rank['tagIds'];
      if (ids==null) continue;
      if (ids is! List || ids.length>100) return null;
      final names=<String>[];
      for (final id in ids) {
        final label=resolve(id);
        if (label==null) return null;
        names.add(label);
      }
      normalized[key]={...rank,'tagIds':names};
    }
    return RoomOrdering.decode(normalized);
  }
}
