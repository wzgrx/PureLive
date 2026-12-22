part of '../astra_contracts.dart';

enum PreferenceKind { flag, integer, decimal, text, strings, object, codec }
enum PreferenceScope { synced, local, internal }

/// Local-only generation of room playback edits. A restore has to advance
/// it in the same transaction as the imported playback selections.
abstract final class RoomPlaybackRevision {
  static const key='roomPlaybackPreferenceEpochs';
  static int next(Object? raw)=>raw is int && raw>=0 && raw<0x7fffffff?raw+1:1;
  static Json advance(Object? state)=><String,Object?>{
    'global':next(state is Map?state['global']:null),
  };
}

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
        for (final value in input.take(limit>16384?limit:16384)) {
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
  // Both empty lists mean all followed rooms. Never import an enabled flag
  // separately from the scope it was saved with.
  static const alertScopeKeys = {'liveAlertEnabled','liveAlertRoomKeys','liveAlertTagIds'};
  // Astra additions stay separate from the versioned Neon key catalogue.
  static const _pageNumber = PreferenceRule('page',PreferenceKind.integer,0,
      low:0,high:1000,resetOutside:true);
  static const _pageMode = PreferenceRule('page',PreferenceKind.text,'auto',
      choices:['auto','on','off']);
  static const _rules = <String,PreferenceRule>{
    ...preferenceRules,
    ..._tvDanmakuRules,
    'roomPagingEnabled':PreferenceRule('page',PreferenceKind.flag,true),
    'favoritePageCount':_pageNumber,
    'popularPageCount':_pageNumber,
    'popularPageSize':_pageNumber,
    'popularPagingMode':_pageMode,
    'categoryPageCount':_pageNumber,
    'categoryPageSize':_pageNumber,
    'categoryPagingMode':_pageMode,
    'historyPageCount':_pageNumber,
    'historyPageSize':_pageNumber,
    'historyPagingMode':_pageMode,
  };

  static final supportedKeys = <String>{
    'enableHighRefreshRate',
    for (final e in _rules.entries)
      if (e.value.canTransfer) ...{
        e.key, e.value.client ?? e.key, e.value.backup ?? e.key,
        if (e.value.legacy != null) e.value.legacy!,
      },
  };

  // An arbitrary nested object must never expand the public backup boundary.
  static final _private = RegExp(
      r'(cookie|password|header|authorization|session[_-]?id|credential|token|secret|bearer|signature|private[_-]?key|api[_-]?key|custom[_-]?endpoint|companion[_-]?(?:host|token|tls|fingerprint|pair)|offline[_-]?model|model[_-]?(?:dir|path)|transcript|asr[_-]?cache|webdav.*user)',
      caseSensitive:false);
  static bool _allowed(Object? value,[int level = 0]) {
    if (level > 8) return false;
    if (value is String) {
      return value.length <= 32768 && !value.contains('://') &&
          !RegExp(r'^(?:[A-Za-z]:[\\/]|/|\\\\)').hasMatch(value) &&
          !RegExp(r'(?:sk-[A-Za-z0-9_-]{12,}|bearer\s+\S+|\b(?:api[_-]?key|token|secret|cookie|auth|sessionid)\s*[:=])',
              caseSensitive:false).hasMatch(value);
    }
    if (value is List) return value.length <= 8192 && value.every((v) => _allowed(v, level+1));
    if (value is Json) return value.length <= 16384 && value.entries.every((e) =>
        e.key.length <= 512 && !_private.hasMatch(e.key) &&
        !TranslationSyncIsolation.isBlockedKey(e.key) &&
        _allowed(e.key,level+1) &&
        _allowed(e.value,level+1));
    return value == null || value is bool || value is num && value.isFinite;
  }

  /// These fields merge by room. A new room must not lose its preferences
  /// merely because the receiving device already has a value for another.
  static const roomMaps={
    'roomPlaybackPreferences','roomVolumeGains','roomVolumes','portraitRoomOverrides',
  };
  static int roomLimit(String key)=>key=='roomPlaybackPreferences'?10000:16384;

  /// Neon JsonSetting supports both an object and a string containing one.
  /// Decode for local use only. Keep the original for compare-and-swap and
  /// never filter device-only entries as a side effect of editing one room.
  static Json? localRoomMap(String field,Object? raw) {
    if (raw is String || field=='portraitRoomOverrides') {
      raw=preferenceRules[field]?.read(raw);
    }
    return raw is Json?raw:null;
  }

  static final _digest=RegExp(r'^[0-9a-f]{64}$');
  static bool hasPlaybackValue(Object? value)=>value is String && _digest.hasMatch(value);
  static final _volumeKey=RegExp(r'^room_vol_([a-z0-9.-]{1,48})_(.+)$');
  static final _roomKey=RegExp(r'^([a-z0-9_.-]{1,48}):(.+)$');
  static final _name=RegExp(r'^[a-zA-Z0-9_.@~:-]+$');
  static const _local={'direct','file','iptv'};

  /// Keep device-only sound settings across a replacement of public rooms.
  static bool deviceAudio(String field,String name) {
    if (field!='roomVolumes' && field!='roomVolumeGains') return false;
    return _local.any((site)=>name.startsWith(
        field=='roomVolumes'?'room_vol_'+site+'_':site+':'));
  }

  static Json? _rooms(String field,Json input,void Function()? incomplete) {
    final result=<String,Object?>{};
    final volume=field=='roomVolumes';
    final limit=roomLimit(field);
    for (final entry in input.entries) {
      final id=entry.key,raw=entry.value;
      if (result.length>=limit) { incomplete?.call();break; }
      if (field=='roomPlaybackPreferences') {
        if (!_digest.hasMatch(id) || raw is! Json) { incomplete?.call();continue; }
        final selection=<String,Object?>{};
        for (final key in const ['quality','line']) {
          final value=raw[key];
          if (hasPlaybackValue(value)) {
            selection[key]=value;
          } else if (value!=null) {
            incomplete?.call();
          }
        }
        if (selection.isEmpty) { incomplete?.call();continue; }
        result[id]=selection;
        continue;
      }
      // A file or playlist volume may legitimately be present in a local
      // profile. It must not make all ordinary rooms non-transferable.
      if (deviceAudio(field,id)) continue;
      final match=(volume?_volumeKey:_roomKey).firstMatch(id);
      if (match==null || id.length>(field=='portraitRoomOverrides'?256:512) ||
          _local.contains(match[1]) || _private.hasMatch(id) ||
          !(_name.hasMatch(match[2]!) || match[1]=='youtube' && YouTubeAddress.valid(match[2]!))) {
        incomplete?.call();
        continue;
      }
      // Volumes preserve the spelling of the provider request. Signed
      // gains and picture overrides use the canonical room identity.
      final key=volume?id:RoomId(match[1]!,match[2]!).key;
      final Object value;
      if (field=='portraitRoomOverrides') {
        if (raw!='portrait' && raw!='landscape' && raw!='automatic') {
          incomplete?.call();continue;
        }
        value=raw as String;
      } else {
        if (raw is! num || !raw.isFinite) { incomplete?.call();continue; }
        value=volume?raw.clamp(0,1).toDouble():raw.round().clamp(-12,12);
      }
      if (result.containsKey(key)) {
        if (result[key]!=value) incomplete?.call();
        continue;
      }
      result[key]=value;
    }
    // Explicitly empty and entirely unreadable have different meanings.
    return result.isEmpty && input.isNotEmpty?null:result;
  }

  static Json accept(Json raw,{void Function()? incomplete}) {
    final result = <String,Object?>{};
    // Migrate the retired switch from SQLite and sectioned archives just
    // as from Hive. A bad newer value is not evidence of the old choice.
    if (!raw.containsKey('refreshRateMode') && raw['enableHighRefreshRate'] is bool) {
      result['refreshRateMode']=raw['enableHighRefreshRate']==true?'balanced':'powerSaving';
    }
    var malformedAlerts=false;
    for (final entry in _rules.entries) {
      final rule = entry.value;
      if (!rule.canTransfer || TranslationSyncIsolation.isBlockedKey(entry.key)) continue;
      final key = entry.key, dest = rule.client ?? key;
      final aliases = {dest,key,if(rule.backup != null) rule.backup!,if(rule.legacy != null) rule.legacy!};
      for (final alias in aliases) {
        if (!raw.containsKey(alias)) continue;
        // Neon's retired switch is a migration source only when the new
        // codec key is absent, including after a malformed SQLite row.
        if (key=='preferredVideoCodec' && alias==rule.legacy && raw.containsKey(key)) continue;
        Object? value = raw[alias];
        if (key == 'page_size_options_raw' && value is List) value = value.join(',');
        if (key == 'page_size_options_raw' && value is String) {
          final parsed = value.split(',').map((s) => int.tryParse(s.trim())).whereType<int>()
              .where((n) => n > 0 && n <= 10000).toSet();
          if (parsed.isEmpty && value.isNotEmpty) continue;
          value = parsed.join(',');
        }
        final decoded=rule.read(value);
        if (key=='liveAlertEnabled' && decoded is! bool) {
          malformedAlerts=true;
          break;
        }
        if (key=='liveAlertRoomKeys' || key=='liveAlertTagIds') {
          // Alert lists are a union. Losing one list or truncating it may
          // invert an explicit subscription into notifications for everyone.
          final width=key=='liveAlertRoomKeys'?512:256;
          if (value is! List || decoded is! List<String> || value.length!=decoded.length ||
              decoded.any((v)=>v.trim().isEmpty || v.length>width || !_allowed(v))) {
            malformedAlerts=true;
          } else {
            result[dest]=decoded.toSet().toList();
          }
          break;
        }
        if (decoded==null) {
          if (roomMaps.contains(key) || key=='preferredVideoCodec' || key=='refreshRateMode') incomplete?.call();
          continue;
        }
        final normalized=roomMaps.contains(key) && decoded is Json
            ?_rooms(key,decoded,incomplete):decoded;
        if (normalized==null) continue;
        if (!_allowed(normalized)) {
          if (roomMaps.contains(key)) incomplete?.call();
          continue;
        }
        if (key == 'preferPlatform' && (normalized is! String ||
            !RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(normalized))) continue;
        result[dest] = normalized;
        break;
      }
    }
    if (malformedAlerts) {
      for (final key in alertScopeKeys) { result.remove(key); }
      incomplete?.call();
    }
    return result;
  }

  static Map<String,Json> sections(Json portable) {
    final out = <String,Json>{};
    for (final field in _rules.entries) {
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

/// Catalog metadata is bundled. Downloaded binaries and imported paths remain
/// local to the device. The two targets may pin different files in one family.
typedef FontListing=({String key,String label,String rights,int bytes,int count,Uri? official,Uri? license});
typedef FontFaceChoice=({String file,int weight});

abstract interface class LocalFonts {
  Iterable<FontListing> get catalogue;
  Future<List<FontFaceChoice>> faces(String key);
  String? pinned(String key,bool overlay);
  Future<String> preview(String key,{String? file});
  Future<void> install(String key,void Function(int bytes) progress);
  Future<bool> openFontLink(String key,{required bool license});
  Future<bool> revealFont(String key);
  void cancelInstall();
  Future<void> chooseFace(String key,bool overlay,String? file);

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
  final selected = saved is List ? saved.whereType<String>().map((v)=>v.trim().toLowerCase().replaceAll('-','_')).toSet()
      : const <String>{};
  return broadcastLanguages.keys.where(selected.contains).toList(growable:false);
}
