part of '../astra_contracts.dart';

enum PreferenceKind { flag, integer, decimal, text, strings, object, codec }
enum PreferenceScope { synced, local, internal }

/// The application decides which features have UI. The schema only owns
/// storage types, aliases, supported choices and portable representations.
final class PreferenceRule {
  const PreferenceRule(this.section,this.kind,this.fallback,{
    this.scope = PreferenceScope.synced, this.client, this.backup, this.legacy,
    this.low, this.high, this.step = 1, this.limit = 8192, this.choices,
    this.distinct = false, this.resetOutside = false, this.portable = true,
  });

  final String section;
  final PreferenceKind kind;
  final Object fallback;
  final PreferenceScope scope;
  final String? client, backup, legacy;
  final num? low, high;
  final int step, limit;
  final List<String>? choices;
  final bool resetOutside, distinct, portable;
  bool get canTransfer => scope == PreferenceScope.synced && portable;

  num _range(num value) {
    if (low != null && value < low!) return low!;
    if (high != null && value > high!) return high!;
    return value;
  }

  Object? read(Object? input) {
    switch (kind) {
      case PreferenceKind.flag:
        return switch (input) { true || 'true' => true, false || 'false' => false, _ => null };
      case PreferenceKind.integer:
        final value = input is num && input.isFinite
            ? input.round() : input is String ? int.tryParse(input.trim()) : null;
        if (value == null) return null;
        final clamped = _range(value).toInt();
        if (resetOutside && clamped != value) return fallback;
        return step > 1 ? _range((clamped / step).round() * step).toInt() : clamped;
      case PreferenceKind.decimal:
        final value = input is num ? input.toDouble() : input is String ? double.tryParse(input) : null;
        return value == null || !value.isFinite ? null : _range(value).toDouble();
      case PreferenceKind.text:
      case PreferenceKind.codec:
        if (kind == PreferenceKind.codec) {
          if (input == true || input == 'true') return 'h264';
          if (input == false || input == 'false') return 'auto';
        }
        if (input is! String || input.length > 32768 || input.contains('\u0000')) return null;
        return choices == null || choices!.contains(input) ? input : null;
      case PreferenceKind.strings:
        if (input is! List) return null;
        final seen = <String>{};
        final items = <String>[];
        for (final value in input.take(16384)) {
          if (value is! String && value is! num) continue;
          final item = distinct ? value.toString().trim() : value.toString();
          if (item.length > 4096 || item.contains('\u0000')) continue;
          if (distinct && (item.isEmpty || !seen.add(item))) continue;
          items.add(item);
          if (items.length >= limit) break;
        }
        return items;
      case PreferenceKind.object:
        Object? raw = input;
        if (raw is String && raw.length <= 1048576) {
          try { raw = jsonDecode(raw); } on FormatException { return null; }
        }
        if (raw is! Json || raw.length > 16384) return null;
        return raw;
    }
  }

  Object normalize(Object? value) => read(value) ?? fallback;
}

final class PortablePreferences {
  static final supportedKeys = <String>{
    for (final e in preferenceRules.entries)
      if (e.value.canTransfer) ...{
        e.key, e.value.client ?? e.key, e.value.backup ?? e.key,
        if (e.value.legacy != null) e.value.legacy!,
      },
  };

  // An arbitrary nested object must never expand the public backup boundary.
  static final _private = RegExp(
      r'(cookie|password|header|authorization|session[_-]?id|credential|token|secret|bearer|signature|private[_-]?key|webdav.*user)',
      caseSensitive:false);
  static bool _allowed(Object? value,[int level = 0]) {
    if (level > 8) return false;
    if (value is String) {
      return value.length <= 32768 && !value.contains('://') &&
          !RegExp(r'^(?:[A-Za-z]:[\\/]|/|\\\\)').hasMatch(value) &&
          !RegExp(r'(?:bearer\s+\S+|\b(?:token|secret|cookie|auth|sessionid)\s*[:=])',
              caseSensitive:false).hasMatch(value);
    }
    if (value is List) return value.length <= 8192 && value.every((v) => _allowed(v, level+1));
    if (value is Json) return value.length <= 16384 && value.entries.every((e) =>
        e.key.length <= 512 && !_private.hasMatch(e.key) && _allowed(e.key,level+1) &&
        _allowed(e.value,level+1));
    return value == null || value is bool || value is num && value.isFinite;
  }

  static Json accept(Json raw) {
    final result = <String,Object?>{};
    for (final entry in preferenceRules.entries) {
      final rule = entry.value;
      if (!rule.canTransfer) continue;
      final key = entry.key, dest = rule.client ?? key;
      final aliases = {dest,key,if(rule.backup != null) rule.backup!,if(rule.legacy != null) rule.legacy!};
      for (final alias in aliases) {
        if (!raw.containsKey(alias)) continue;
        Object? value = raw[alias];
        if (key == 'page_size_options_raw' && value is List) value = value.join(',');
        if (key == 'page_size_options_raw' && value is String) {
          final parsed = value.split(',').map((s) => int.tryParse(s.trim())).whereType<int>()
              .where((n) => n > 0 && n <= 10000).toSet();
          if (parsed.isEmpty && value.isNotEmpty) continue;
          value = parsed.join(',');
        }
        if(key=='roomPlaybackPreferences' && value is Map) {
          final token=RegExp(r'^[0-9a-f]{64}$');
          final items=<String,Object?>{};
          for(final row in value.entries.take(10000)) {
            final id=row.key;
            final saved=row.value;
            if(id is! String || !token.hasMatch(id) || saved is! Map) continue;
            final fields=<String,Object?>{};
            for(final field in const ['quality','line']) {
              final v=saved[field];
              if(v is String && token.hasMatch(v)) fields[field]=v;
            }
            if(fields.isNotEmpty) items[id]=fields;
          }
          value=items;
        }
        final normalized = rule.read(value);
        if (normalized == null || !_allowed(normalized)) continue;
        if (key == 'preferPlatform' && (normalized is! String ||
            !RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(normalized))) continue;
        result[dest] = normalized;
        break;
      }
    }
    return result;
  }

  static Map<String,Json> sections(Json portable) {
    final out = <String,Json>{};
    for (final field in preferenceRules.entries) {
      final spec = field.value;
      if (!spec.canTransfer) continue;
      final value = portable[spec.client ?? field.key];
      if (value == null) continue;
      (out[spec.section] ??= {})[spec.backup ?? field.key] =
          field.key == 'page_size_options_raw' && value is String
              ? value.split(',').map(int.tryParse).whereType<int>().toList() : value;
    }
    return out;
  }
}

/// The shell layout is a per-device choice. Neon used tvMode for the
/// content library, while the initial Astra preview used it for a bool.
extension ClientLayout on Library {
  String get interfaceChoice {
    final value = preference('uiMode');
    if (value == 'tv' || value == 'phone' || value == 'auto') return value as String;
    final old = preference('tvMode');
    return old is bool ? (old ? 'tv' : 'phone') : 'auto';
  }
  bool useTelevision(bool detected) => switch (interfaceChoice) {
    'tv' => true, 'phone' => false, _ => detected,
  };
}

abstract interface class LocalFonts {
  Map<String,String> get choices;
  String? selected(bool overlay);
  Future<({String key,bool existing})?> importFile();
  Future<void> apply(String? key,bool overlay);
  Future<void> remove(String key);
}

const broadcastLanguages = <String,String>{
  'zh':'中文','en':'英语','ko':'韩语','ja':'日语','es':'西班牙语','pt':'葡萄牙语',
  'de':'德语','fr':'法语','ru':'俄语','it':'意大利语','th':'泰语','vi':'越南语',
  'id':'印尼语','tr':'土耳其语','pl':'波兰语','zh_hk':'粤语','asl':'美国手语','other':'其他',
};

List<String> selectedBroadcastLanguages(Library store) {
  final saved = store.preference('twitchLanguages');
  final selected = saved is List ? saved.whereType<String>().map((v)=>v.trim().toLowerCase()).toSet()
      : const <String>{};
  return broadcastLanguages.keys.where(selected.contains).toList(growable:false);
}
