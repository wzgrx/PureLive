import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' show sha256;

import 'package:astra_contracts/astra_contracts.dart';

enum DataPart {
  settings('应用设置'),follows('关注直播间'),areas('关注分区'),history('观看历史'),
  tags('关注标签'),keywords('弹幕屏蔽词'),users('屏蔽用户'),roomNotes('房间备注'),
  roomAssociations('关联直播间'),markedUsers('标记用户'),savedQueue('轮播队列'),
  roomSchedules('定时打开'),roomLiveOpen('开播插播'),localEvents('本地互动记录');
  const DataPart(this.title);
  final String title;
}

/// A partial device transfer may retain a tag, alert or journal entry
/// without its room card. Carry only equality checks for those room keys.
/// These checks can veto a match, never verify a new broadcast or follow.
abstract final class RedTransferOwners {
  static const field='astraRedOwnersV1';
  static const _prefix='xiaohongshu:';
  static final _digest=RegExp(r'^[a-f0-9]{64}$');

  static String fingerprint(String key,String user) {
    final host=RedLiveLink.presenter(user);
    return host.isEmpty?'':sha256.convert(utf8.encode('$key/$host')).toString();
  }

  static void add(Map<String,String?> checks,Room room) {
    if (room.id.source!='xiaohongshu' || room.userId.isEmpty) return;
    final key=room.id.key;
    final mark=fingerprint(key,room.userId);
    if (mark.isEmpty) return;
    checks.update(key,(prior)=>prior==mark?prior:null,ifAbsent:()=>mark);
  }

  static Map<String,String?> read(Object? raw) {
    final checks=<String,String?>{};
    if (raw is! Json) return checks;
    for (final entry in raw.entries) {
      if (!_valid(entry.key)) continue;
      final mark=entry.value;
      checks[entry.key]=mark is String && _digest.hasMatch(mark)?mark:null;
    }
    return checks;
  }

  static bool _valid(String key)=>key.startsWith(_prefix) &&
      RedLiveLink.valid(key.substring(_prefix.length));

  static Object? _value(Json data,String section,String key) {
    final item=data[section];
    return item is Json?item[key]:null;
  }

  static Iterable<Json> _rows(Json data,String section,String key) {
    final items=_value(data,section,key);
    return items is List?items.whereType<Json>():const [];
  }

  static Iterable<Room> _cards(Json data,String section,String key) sync* {
    for (final row in _rows(data,section,key)) {
      if (row['platform'] case final String platform) {
        if (platform.trim().toLowerCase()!='xiaohongshu' ||
            !RedLiveLink.valid(row['roomId'].toString().trim())) continue;
        yield Room.read(row);
      }
    }
  }

  static Iterable<(DataPart,String)> _references(Json data) sync* {
    final links=_value(data,'tags','roomTagsMap');
    if (links is Json) {
      for (final key in links.keys.where(_valid)) { yield (DataPart.tags,key); }
    }
    for (final section in ['refresh','settings']) {
      final alerts=_value(data,section,'liveAlertRoomKeys');
      if (alerts is List) {
        for (final key in alerts.whereType<String>().where(_valid)) {
          yield (DataPart.settings,key);
        }
      }
    }
    for (final row in _rows(data,'astraVisits','items')) {
      final key=row['key'];
      if (key is String && _valid(key)) yield (DataPart.history,key);
    }
  }

  // Old receivers can independently uncheck follows after the sender's
  // selection. Only a history card travels inseparably with its own visits.
  static Set<DataPart> requiringChecks(Json data) {
    final result=<DataPart>{};
    final cards=<String,String?>{};
    for (final room in _cards(data,'history','historyRooms')) { add(cards,room); }
    for (final (part,key) in _references(data)) {
      if (part!=DataPart.history || cards[key]==null) result.add(part);
    }
    if (cards.isNotEmpty) {
      for (final room in _cards(data,'favorite','favoriteRooms')) {
        if (cards.containsKey(room.id.key)) add(cards,room);
      }
      final prior=read(data[field]);
      if (cards.entries.any((e)=>e.value==null ||
          prior.containsKey(e.key) && prior[e.key]!=e.value)) result.add(DataPart.history);
    }
    return result;
  }

  // Both the sender and the receiver may narrow a snapshot. Never forward
  // the entire incoming map, even if the original selection included it.
  static Map<String,String?> select(Json source,Json selected) {
    // A retained card is checked directly by the normal backup reader.
    final omitted=[
      for (final (section,key) in [('favorite','favoriteRooms'),('history','historyRooms')])
        if (_value(source,section,key) is List && _value(selected,section,key)==null)
          _cards(source,section,key),
    ];
    if (omitted.isEmpty && !source.containsKey(field)) return {};
    final wanted={
      for (final (_,key) in _references(selected)) key,
      for (final room in _cards(selected,'history','historyRooms')) room.id.key,
    };
    if (wanted.isEmpty) return {};
    final checks=read(source[field])..removeWhere((key,_)=>!wanted.contains(key));
    for (final room in omitted.expand((cards)=>cards)) {
      if (wanted.contains(room.id.key)) add(checks,room);
    }
    return checks;
  }
}

class DeviceData {
  DeviceData(Json source):this._project(source,null);

  DeviceData._project(Json source,Json? original):data=Map.unmodifiable(
      _transferable(_sanitizeTopLevel(source,forExport:false),original));

  // Both the serving and sending paths can take an unselected packet.
  // Filter the attachment before its section list or body leaves the device.
  static Json _transferable(Json source,Json? original) {
    final result=<String,Object?>{};
    for (final row in source.entries) {
      if (forbidden.contains(row.key)) continue;
      final key=row.key, section=row.value;
      if (key==RedTransferOwners.field) continue;
      if (_meta.contains(key)) {
        result[key]=key=='sensitiveDataIncluded'?false:section;
        continue;
      }
      // Legacy backups also carry typed scalar preferences at the top level.
      if (TranslationSyncIsolation.portableKeys.contains(key)) {
        if (source['backupScope']!='favorites' && source['settingsIncluded']!=false) {
          result.addAll(TranslationSyncIsolation.sanitizeTranslationSection({key:section}));
        }
        continue;
      }
      if (section is! Json) continue;
      final only=source['backupScope']=='favorites';
      if (only && key!='favorite' && key!='roomListPreferences') continue;
      if (key=='roomListPreferences') {
        if (section['version']!=1) continue;
        final parts=<String,Object?>{
          'version':1,
          if (section['followAddedAt'] is Json) 'followAddedAt':section['followAddedAt'],
          if (!only && source['settingsIncluded']!=false && section['preferences'] is Json)
            for (final field in _orderKeys)
              if (section.containsKey(field)) field:section[field],
        };
        if (parts.length>1) result[key]=parts;
        continue;
      }
      final filtered=<String,Object?>{};
      for (final item in section.entries) {
        final field=item.key;
        if ((key=='search' && field=='history') || (key=='multiview' && field=='session') ||
            _duplicates.contains(field)) continue;
        final part=_part(key,field);
        if (only && part!=DataPart.follows && part!=DataPart.areas) continue;
        if (part==DataPart.settings && source['settingsIncluded']==false) continue;
        if (key=='localInteraction' && part==DataPart.localEvents &&
            (source['localEvents']!=null || (field=='history' && section['localInteraction.history']!=null))) continue;
        filtered[field]=item.value;
      }
      if (filtered.isNotEmpty) result[key]=filtered;
    }
    // Scope owner checks once, after all section and field exclusions.
    if ((original!=null || source.containsKey(RedTransferOwners.field)) &&
        source['backupScope']!='favorites') {
      final checks=RedTransferOwners.select(original??source,result);
      if (checks.isNotEmpty) result[RedTransferOwners.field]=checks;
    }
    return result;
  }
  final Json data;
  Set<DataPart> get needsPresenterChecks=>RedTransferOwners.requiringChecks(data);
  static const _meta = {'backupVersion','settingsIncluded','sensitiveDataIncluded','backupScope',RedTransferOwners.field};
  static const _special = {
    'tags':DataPart.tags,'roomNotes':DataPart.roomNotes,'roomAssociations':DataPart.roomAssociations,
    'markedChatUsers':DataPart.markedUsers,'savedRoomQueue':DataPart.savedQueue,
    'roomSchedules':DataPart.roomSchedules,'roomLiveOpen':DataPart.roomLiveOpen,
    'localEvents':DataPart.localEvents,'astraVisits':DataPart.history,
  };
  static const _collections = {
    'favoriteRooms':DataPart.follows,'favoriteAreas':DataPart.areas,'historyRooms':DataPart.history,
    'shieldList':DataPart.keywords,'blockedDanmakuUsers':DataPart.users,
  };
  static const forbidden = {'cookie','webdav','accounts','iptvPlaylists','iptvLibrary','secrets','multiView',WallLayoutBackup.section,
    'translationSecrets',
    'translationCredentials',
    'translationModels',
    'translationTranscripts',
    'translationCache',
    'translationCompanion',
    'translationLocal',
  };

  /// Returns `true` when [key] belongs to any forbidden sync section or any
  /// blocked translation isolation class (R7: API keys, endpoints, Companion
  /// credentials/fingerprints, offline models, transcripts/caches/partials).
  static bool isBlockedKey(String key) =>
      forbidden.contains(key) || TranslationSyncIsolation.isBlockedKey(key);

  static const int _maxSanitizeDepth = 8;

  static final RegExp _nestedSecretValue = RegExp(
    r'(?:sk-[A-Za-z0-9_-]{12,}|bearer\s+\S+|\b(?:api[_-]?key|token|secret|authorization|password|pair[_-]?code|tls[_-]?fingerprint)\s*[:=]\s*\S+|\.partial$|\.onnx$|\.jsonl$)',
    caseSensitive: false,
  );

  /// Strips all forbidden sections and blocked translation classes before export
  /// across the full nested Map + List object graph (P0-5 / R7).
  /// Permanently excluded even if [includeSensitiveBackup] is true.
  DeviceData sanitizedForExport({bool includeSensitiveBackup = false}) =>
      DeviceData(
        _sanitizeTopLevel(
          data,
          forExport: true,
          includeSensitiveBackup: includeSensitiveBackup,
        ),
      );

  /// Strips all forbidden sections and blocked translation classes on import
  /// across the full nested Map + List object graph (P0-5 / R7).
  DeviceData sanitizedForImport() =>
      DeviceData(_sanitizeTopLevel(data, forExport: false));

  static Json _sanitizeTopLevel(
    Json source, {
    required bool forExport,
    bool includeSensitiveBackup = false,
  }) {
    final cleaned = <String, Object?>{};
    for (final entry in source.entries) {
      final key = entry.key;
      if (isBlockedKey(key)) continue;
      if (key == 'sensitiveDataIncluded') {
        cleaned[key] = false;
        continue;
      }
      final value = entry.value;
      if (key == 'translation') {
        if (value is Json) {
          // Dedicated typed allowlist reconstruction for the `translation` section (P0-5 / R7).
          final reconstructed =
              TranslationSyncIsolation.sanitizeTranslationSection(value);
          if (reconstructed.isNotEmpty) {
            cleaned[key] = reconstructed;
          }
        }
        continue;
      }
      if (key.startsWith('translation')) {
        // Route EVERY top-level `translation*` preference (scalar and structured)
        // through the single typed allowlist reconstructor (P0-5 / R7).
        final reconstructed =
            TranslationSyncIsolation.sanitizeTranslationSection({key: value});
        if (reconstructed.containsKey(key)) {
          cleaned[key] = reconstructed[key];
        }
        continue;
      }
      if (value is Json) {
        final sanitizedSection = _sanitizeMapRecursive(
          value,
          forExport: forExport,
          includeSensitiveBackup: includeSensitiveBackup,
          depth: 1,
        );
        if (sanitizedSection.isNotEmpty || _meta.contains(key)) {
          cleaned[key] = sanitizedSection;
        }
      } else {
        final sanitized = _sanitizeValueRecursive(
          value,
          forExport: forExport,
          includeSensitiveBackup: includeSensitiveBackup,
          depth: 1,
          strictTranslationValue: false,
        );
        if (sanitized != _droppedSentinel) {
          cleaned[key] = sanitized;
        }
      }
    }
    return cleaned;
  }

  static const Object _droppedSentinel = Object();

  static Json _sanitizeMapRecursive(
    Map<Object?, Object?> map, {
    required bool forExport,
    required bool includeSensitiveBackup,
    required int depth,
  }) {
    if (depth > _maxSanitizeDepth) return const {};
    final out = <String, Object?>{};
    for (final entry in map.entries) {
      final rawKey = entry.key;
      if (rawKey is! String) continue;
      if (isBlockedKey(rawKey)) continue;
      if (rawKey == 'translation') {
        if (entry.value is Map) {
          final asJson = <String, Object?>{
            for (final e in (entry.value as Map).entries)
              e.key.toString(): e.value,
          };
          final reconstructed =
              TranslationSyncIsolation.sanitizeTranslationSection(asJson);
          if (reconstructed.isNotEmpty) out[rawKey] = reconstructed;
        }
        continue;
      }
      if (rawKey.startsWith('translation')) {
        final reconstructed =
            TranslationSyncIsolation.sanitizeTranslationSection({
              rawKey: entry.value,
            });
        if (reconstructed.containsKey(rawKey)) {
          out[rawKey] = reconstructed[rawKey];
        }
        continue;
      }
      final sanitized = _sanitizeValueRecursive(
        entry.value,
        forExport: forExport,
        includeSensitiveBackup: includeSensitiveBackup,
        depth: depth + 1,
        strictTranslationValue: rawKey.startsWith('translation'),
      );
      if (sanitized != _droppedSentinel) {
        out[rawKey] = sanitized;
      }
    }
    return forExport
        ? TranslationSyncIsolation.sanitizeForExport(
            out,
            includeSensitiveBackup: includeSensitiveBackup,
          )
        : TranslationSyncIsolation.sanitizeForImport(out);
  }

  static Object? _sanitizeValueRecursive(
    Object? value, {
    required bool forExport,
    required bool includeSensitiveBackup,
    required int depth,
    required bool strictTranslationValue,
  }) {
    if (depth > _maxSanitizeDepth) return _droppedSentinel;
    if (value == null || value is bool) return value;
    if (value is num) return value.isFinite ? value : _droppedSentinel;
    if (value is String) {
      if (strictTranslationValue &&
          TranslationSyncIsolation.isBlockedValue(value)) {
        return _droppedSentinel;
      }
      if (_nestedSecretValue.hasMatch(value)) {
        return _droppedSentinel;
      }
      return value;
    }
    if (value is List) {
      final cleanedList = <Object?>[];
      for (final item in value) {
        final cleanedItem = _sanitizeValueRecursive(
          item,
          forExport: forExport,
          includeSensitiveBackup: includeSensitiveBackup,
          depth: depth + 1,
          strictTranslationValue: strictTranslationValue,
        );
        if (cleanedItem != _droppedSentinel) {
          cleanedList.add(cleanedItem);
        }
      }
      return cleanedList;
    }
    if (value is Map) {
      return _sanitizeMapRecursive(
        value,
        forExport: forExport,
        includeSensitiveBackup: includeSensitiveBackup,
        depth: depth + 1,
      );
    }
    return _droppedSentinel;
  }

  List<String> get sections => data.keys.where((e) => !_meta.contains(e)).toList();
  static const _duplicates={'savedAreas','savedRoomQueue','watchAgenda','markedChatUsers'};
  static const _orderKeys=['preferences','astraOrders','astraVideoOrder'];
  static DataPart _part(String section,String key) {
    if ((section=='localInteraction' && key=='history') || key=='localInteraction.history') {
      return DataPart.localEvents;
    }
    return _special[section] ?? _collections[key] ?? DataPart.settings;
  }

  Map<DataPart,int> get counts {
    final out = <DataPart,int>{};
    int visits=0;
    for (final pair in data.entries) {
      if (_meta.contains(pair.key) || forbidden.contains(pair.key)) continue;
      final section = pair.value;
      if (section is! Json) continue;
      if (pair.key=='roomListPreferences') {
        if (section['preferences'] is Json) out[DataPart.settings]=1;
        continue;
      }
      if (_special.containsKey(pair.key)) {
        final field = section['items'] ?? section['events'] ?? section['tags'];
        if (field is List && field.isNotEmpty) {
          if (pair.key=='astraVisits') {
            visits=field.length;
          } else {
            out[_special[pair.key]!]=field.length;
          }
        }
        continue;
      }
      for (final entry in section.entries) {
        final part = _part(pair.key,entry.key);
        final list = entry.value;
        if (part == DataPart.settings) {
          out[part] = 1;
        } else if (list is List && list.isNotEmpty) {
          out[part] = list.length;
        }
      }
    }
    if (visits>0) out.putIfAbsent(DataPart.history,()=>visits);
    return out;
  }

  DeviceData select(Set<DataPart> chosen) {
    final available=counts;
    chosen=chosen.intersection(available.keys.toSet());
    final selected = <String,Object?>{
      if (data['backupScope']=='favorites') 'backupScope':'favorites',
      'backupVersion':data['backupVersion'] ?? 4,'settingsIncluded':chosen.contains(DataPart.settings),
      'sensitiveDataIncluded':false,
    };
    for (final pair in data.entries) {
      final section = pair.value;
      if (section is! Json || _meta.contains(pair.key) || forbidden.contains(pair.key)) continue;
      if (pair.key=='roomListPreferences') {
        final dates=section['followAddedAt'];
        if (section['version']==1 && (chosen.contains(DataPart.settings) ||
            (chosen.contains(DataPart.follows) && dates is Json))) {
          selected[pair.key]=<String,Object?>{
            'version':1,
            if (chosen.contains(DataPart.settings))
              for (final key in _orderKeys)
                if (section.containsKey(key)) key:section[key],
            if (chosen.contains(DataPart.follows) && dates is Json) 'followAddedAt':dates,
          };
        }
        continue;
      }
      final kept = <String,Object?>{
        for (final item in section.entries)
          if (chosen.contains(_part(pair.key,item.key)))
            item.key:item.value,
      };
      if (kept.isNotEmpty) selected[pair.key] = kept;
    }
    return DeviceData._project(selected,data);
  }
}

typedef LocalPeer = ({String name,Uri origin});
/// Only advertise an already-open receiver. Discovery does not confer pairing.
enum LocalService {
  exchange('_purelive-sync._tcp'),
  remote('_purelive-remote._tcp'),
  companion('_purelive-tr._tcp');

  const LocalService(this.type);
  final String type;
}

abstract interface class LocalDirectory {
  Stream<List<LocalPeer>> browse(LocalService service, {String? ignoreId});
  void Function() publish(LocalService service, {
    required String id, required String name, required InternetAddress address, required int port,
  });
}

typedef Pairing = ({Uri origin,String code});
typedef SyncAccept = Future<bool> Function(String peer,DeviceData incoming);
typedef SyncGive = Future<DeviceData?> Function(String peer);

/// Visible, temporary pairing with the v4 LAN protocol. It has no file
/// access or command endpoint. An accepted request consumes the code.
class LocalExchange {
  static const _status = '/api/remote-sync/status';
  static const _ownerHeader='x-purelive-red-owners';
  static const _ownerCapability='redOwnerChecks';
  bool _requestChecksOwners=false;
  bool get requesterChecksOwners=>reviewing && _requestChecksOwners;
  static const _settings = '/api/remote-sync/settings';
  static const _pair = 'x-purelive-pairing';
  static const _kind = 'pure_live_sync';
  static const _discovery = 'pure_live_discovery';
  static const _limit = 32 * 1024 * 1024;
  static const _port = 39888;
  static const _udp = 39889;
  static final _random = Random.secure();
  static String _newCode() => _random.nextInt(1000000).toString().padLeft(6,'0');
  static bool private(InternetAddress ip) {
    if (ip.type != InternetAddressType.IPv4) return false;
    final b = ip.rawAddress;
    return b[0] == 10 || b[0] == 192 && b[1] == 168 ||
        b[0] == 172 && b[1] >= 16 && b[1] <= 31 || b[0] == 169 && b[1] == 254;
  }

  static Pairing parse(String value) {
    final text = value.trim();
    final url = Uri.tryParse(text.contains('://') ? text : 'http://' + text);
    final address = url == null ? null : InternetAddress.tryParse(url.host);
    if (url == null || !{'purelive','http'}.contains(url.scheme) || address == null || !private(address) ||
        url.userInfo.isNotEmpty || url.hasFragment || !{'','/','/sync'}.contains(url.path) ||
        url.queryParameters.keys.any((k) => k != 'code') || url.port > 65535 || url.hasPort && url.port < 1) {
      throw const FormatException('请输入同一局域网内的地址和端口');
    }
    final code = url.queryParameters['code'] ?? '';
    final explicit = RegExp(r':80(?:/|$)').hasMatch(text);
    return (origin:Uri(scheme:'http',host:address.address,port:url.hasPort ? url.port : explicit ? 80 : _port),
      code:RegExp(r'^\d{6}$').hasMatch(code) ? code : '');
  }

  LocalExchange({required this.changed,required this.onReceive,required this.onSend,
      required this.store,this.onStopped,this.onReviewExpired,this.directory});
  final LocalDirectory? directory;
  StreamSubscription<List<LocalPeer>>? _nearby;
  List<LocalPeer> _bonjour = const [];
  void Function()? _withdraw;
  final void Function()? onStopped,onReviewExpired;
  // The peer waits three minutes for a response. Leave time for serialization
  // and delivery, and include upload time in the recipient's decision window.
  static const _peerWait=Duration(minutes:3);
  static const reviewWindow=Duration(seconds:150);
  Stopwatch? _review;
  bool get reviewing {
    final review=_review;
    return review!=null && accepting && review.elapsed<reviewWindow;
  }
  final Library store;
  final void Function() changed;
  final SyncAccept onReceive;
  final SyncGive onSend;
  // The installation key stays on this device. Daily aliases let our own
  // windows ignore each other without advertising a permanent identifier.
  String _alias() {
    const key='remote_sync_device_id';
    final saved=store.preference(key);
    String seed;
    if (saved is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(saved)) {
      seed=saved;
    } else {
      seed=List.generate(16,(_) => _random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
      try {store.setPreference(key,seed);} catch (_) { /* Use a session alias. */ }
    }
    final day=DateTime.now().toUtc().toIso8601String().substring(0,10);
    return sha256.convert(utf8.encode('purelive-local/'+day+'/'+seed)).toString().substring(0,32);
  }
  late final String _identity=_alias();
  String get name => 'PureLive · ' + Platform.operatingSystem + ' · ' + _identity.substring(0,4).toUpperCase();
  String code = '';
  int _invalid = 0,_generation = 0;
  bool _busy = false;
  HttpServer? _server;
  RawDatagramSocket? _discoverySocket;
  Timer? _beacon,_expiration;
  final _seen = <String,(DateTime,LocalPeer)>{};
  List<LocalPeer> get peers => <Uri,LocalPeer>{
    for (final peer in _bonjour) peer.origin:peer,
    for (final row in _seen.values) row.$2.origin:row.$2,
  }.values.take(48).toList();
  bool get accepting => _server != null;
  String get address => accepting ? _server!.address.address + ':' + _server!.port.toString() : '';
  String get qr => 'purelive://' + address + '/sync?code=' + code;
  void rotate() {
    code = _newCode();
    _invalid = 0;
    changed();
  }

  // A read notification can outlive its network interface. Datagram receive
  // may itself throw even if the stream also has an onError handler.
  static Datagram? receivePacket(RawDatagramSocket socket) {
    try {
      return socket.receive();
    } on SocketException {
      return null;
    } on StateError {
      return null;
    }
  }

  static Future<List<InternetAddress>> interfaces() async => [
    for (final item in await NetworkInterface.list(type:InternetAddressType.IPv4))
      for (final ip in item.addresses) if (private(ip)) ip,
  ];

  Future<void> listen(InternetAddress address) async {
    if (!private(address)) throw const FormatException('请选择本机局域网接口');
    stop();
    final ticket = _generation;
    HttpServer server;
    try {
      server = await HttpServer.bind(address,_port);
    } on SocketException {
      server = await HttpServer.bind(address,0);
    }
    if (ticket != _generation) { await server.close(force:true); return; }
    _server = server;
    server.idleTimeout = const Duration(seconds:15);
    void ended() {
      if (ticket!=_generation || !identical(_server,server)) return;
      stop();
      onStopped?.call();
      changed();
    }
    server.listen((r) => unawaited(_serve(r,ticket)),onError:(Object _) => ended(),onDone:ended);
    _withdraw = directory?.publish(LocalService.exchange,
        id:_identity,name:name,address:server.address,port:server.port);
    rotate();
    _expiration = Timer(const Duration(minutes:10),ended);
    try {
      await discover();
      if (ticket == _generation) _announce();
    } on SocketException { /* Manual addresses still work without broadcast. */ }
  }

  Future<void> discover() async {
    final ticket = _generation;
    final directoryService = directory;
    if (directoryService != null && _nearby == null) {
      _nearby = directoryService.browse(LocalService.exchange,ignoreId:_identity).listen((peers) {
        if (ticket != _generation) return;
        _bonjour = peers;
        changed();
      },onDone:() {
        if (ticket != _generation) return;
        _nearby = null;
        _bonjour = const [];
        changed();
      });
    }
    if (_discoverySocket != null) { _announce(); return; }
    final RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4,_udp,reuseAddress:true);
    } on SocketException {
      if (_nearby != null) return;
      rethrow;
    }
    if (ticket != _generation || _discoverySocket != null) { socket.close(); return; }
    try {
      socket.broadcastEnabled = true;
    } on SocketException {
      socket.close();
      if (_nearby != null) return;
      rethrow;
    }
    _discoverySocket = socket;
    socket.listen((event) {
      if (event != RawSocketEvent.read || ticket != _generation) return;
      final packet = receivePacket(socket);
      if (packet == null || packet.data.length > 1536 || !private(packet.address)) return;
      try {
        final raw = jsonDecode(utf8.decode(packet.data));
        if (raw is! Json || raw['type'] != _discovery || raw['id'] == _identity ||
            raw['ip'] != packet.address.address) return;
        final title = raw['name'],port = raw['port'];
        if (port is! int || port <= 0 || port > 65535 || title is! String || title.length > 64 ||
            RegExp(r'[\x00-\x1f]').hasMatch(title)) return;
        final uri = Uri(scheme:'http',host:packet.address.address,port:port);
        if (_seen.length >= 48 && !_seen.containsKey(uri.origin)) return;
        _seen[uri.origin] = (DateTime.now(),(name:title,origin:uri));
        changed();
      } catch (_) { return; }
    },onError:(Object _) {},onDone:() {
      if (_discoverySocket == socket) {
        _discoverySocket = null;
        _beacon?.cancel();
      }
    });
    _beacon = Timer.periodic(const Duration(seconds:4),(_) => _announce());
  }

  void _announce() {
    final before = _seen.length;
    _seen.removeWhere((_,v) => DateTime.now().difference(v.$1).inSeconds > 20);
    if (before != _seen.length) changed();
    final server = _server;
    if (server == null) return;
    try {
      _discoverySocket?.send(utf8.encode(jsonEncode({
        'type':_discovery,'id':_identity,'name':name,'ip':server.address.address,
        'port':server.port,'platform':Platform.operatingSystem,'version':'6.3.0',
      })),InternetAddress('255.255.255.255'),_udp);
    } on SocketException { /* Local network permissions differ by host. */ }
  }

  bool _matches(String? value) {
    if (value == null || value.length != 6 || code.length != 6) return false;
    int result = 0;
    for (int i=0;i<6;i++) { result |= value.codeUnitAt(i) ^ code.codeUnitAt(i); }
    return result == 0;
  }

  static Future<Json> _json(Stream<List<int>> stream,{Stopwatch? upload}) async {
    final body = BytesBuilder(copy:false);
    await for (final b in stream.timeout(const Duration(seconds:12))) {
      if (upload!=null && upload.elapsed>=reviewWindow) throw TimeoutException('同步请求已过期');
      if (body.length + b.length > _limit) throw const FormatException('资料超出 32 MB');
      body.add(b);
    }
    final bytes=body.takeBytes();
    if (bytes.length<65536) return _decode(bytes);
    return _decodeLarge(TransferableTypedData.fromList([bytes]));
  }

  static Future<Json> _decodeLarge(TransferableTypedData data) =>
      Isolate.run(()=>_decode(data.materialize().asUint8List()));

  static Future<List<int>> _encode(Json document) =>
      Isolate.run(()=>JsonUtf8Encoder().convert(document));

  static Json _decode(Uint8List bytes) {
    final obj = jsonDecode(utf8.decode(bytes));
    if (obj is! Json) throw const FormatException('资料格式有误');
    return obj;
  }

  Future<void> _serve(HttpRequest request,int ticket) async {
    final response = request.response;
    final elapsed=Stopwatch()..start();
    // The page can stay open for ten minutes and handle several requests.
    // Only the owner of this exact prompt can withdraw it on disconnect.
    Future<T?> review<T>(Future<T?> Function() open) async {
      final left=reviewWindow-elapsed.elapsed;
      if (ticket!=_generation || left<=Duration.zero) return null;
      _review=elapsed;
      void expire() {
        if (!identical(_review,elapsed) || ticket!=_generation) return;
        _review=null;
        onReviewExpired?.call();
      }
      final timer=Timer(left,expire);
      unawaited(response.done.then<void>((_)=>expire(),onError:(Object _)=>expire()));
      try {
        final choice=await open();
        if (!identical(_review,elapsed) || !reviewing) return null;
        return choice;
      } finally {
        timer.cancel();
        if (identical(_review,elapsed)) _review=null;
      }
    }
    void reply(int status,[Object value = false]) {
      response.statusCode = status;
      response.headers.contentType = ContentType.json;
      response.headers.set('Cache-Control','no-store');
      response.write(jsonEncode({'code':status,'data':value,'msg':status == 200 ? 'ok' : 'not accepted'}));
    }
    final peer = request.connectionInfo?.remoteAddress;
    bool reserved = false;
    try {
      if (ticket != _generation || peer == null || !private(peer) || request.headers['origin'] != null) {
        reply(403);
      } else if (request.uri.path == _status && request.method == 'GET') {
        reply(200,{'id':_identity,'name':name,'platform':Platform.operatingSystem,'version':'6.3.0',
          _ownerCapability:1,'ip':_server!.address.address,'port':_server!.port,'syncParts':DataPart.values.map((p) => p.name).toList()});
      } else if (request.uri.path != _settings || !{'GET','POST'}.contains(request.method)) {
        reply(404);
      } else if (_busy) {
        reply(409);
      } else if (!_matches(request.headers.value(_pair))) {
        if (++_invalid >= 5) rotate();
        reply(403);
      } else {
        reserved = _busy = true;
        rotate();
        if (request.method == 'GET') {
          final supportsOwners=request.headers.value(_ownerHeader)=='1';
          _requestChecksOwners=supportsOwners;
          final outgoing = await review<DeviceData>(()=>onSend(peer.address));
          if (ticket != _generation || outgoing == null) {
            reply(403);
          } else if (!supportsOwners && outgoing.needsPresenterChecks.isNotEmpty) {
            reply(409);
          } else {
            final body=await _encode({'code':200,'data':outgoing.data,'msg':'ok'});
            if (ticket!=_generation) return;
            if (body.length>_limit) {
              reply(413);
            } else {
              response.headers.contentType=ContentType.json;
              response.headers.set('Cache-Control','no-store');
              response.contentLength=body.length;
              response.add(body);
            }
          }
        } else {
          final packet = await _json(request,upload:elapsed);
          final data = packet['settings'],keys = packet['sections'];
          if (ticket != _generation || packet['type'] != _kind || data is! Json ||
              keys != null && (keys is! List || keys.length > 128 || keys.any((k) => k is! String))) {
            reply(400);
          } else {
            final selected = <String,Object?>{
              for (final row in data.entries)
                if ((keys == null || DeviceData._meta.contains(row.key) || (keys as List).contains(row.key)) &&
                    !DeviceData.forbidden.contains(row.key)) row.key:row.value,
            };
            final incoming=DeviceData(selected);
            final ok = (await review<bool>(()=>onReceive(peer.address,incoming))) ?? false;
            reply(ok && ticket == _generation ? 200 : 403,ok);
          }
        }
      }
    } catch (_) {
      try { reply(400); } catch (_) {}
    } finally {
      if (reserved && ticket == _generation) {
        _busy=false;
        _requestChecksOwners=false;
      }
      try { await response.close(); } catch (_) {}
    }
  }

  Future<Json> _call(Uri endpoint,String route,{String? pin,Json? document}) async {
    final epoch=_generation;
    final parsed = endpoint;
    final ip = InternetAddress.tryParse(endpoint.host);
    if (ip == null || !private(ip) || endpoint.userInfo.isNotEmpty || endpoint.scheme != 'http' ||
        endpoint.hasQuery || endpoint.hasFragment || endpoint.port <= 0 || endpoint.port > 65535) throw const FormatException('请核对设备地址');
    final client = HttpClient()..connectionTimeout = const Duration(seconds:8);
    _clients.add(client);
    try {
      final bytes=document==null ? null : await _encode(document);
      if (epoch!=_generation) throw const Failure(Problem.cancelled,'已取消');
      if (bytes!=null && bytes.length>_limit) throw const Failure(Problem.unavailable,'同步内容超过 32 MB，请减少选择项');
      final request = await client.openUrl(document == null ? 'GET' : 'POST',parsed.replace(path:route));
      request.followRedirects = false;
      if (route==_settings && document==null) request.headers.set(_ownerHeader,'1');
      if (pin != null) {
        if (!RegExp(r'^\d{6}$').hasMatch(pin)) throw const Failure(Problem.malformed,'请输入六位配对码');
        request.headers.set(_pair,pin);
      }
      if (epoch!=_generation) throw const Failure(Problem.cancelled,'已取消');
      if (bytes != null) {
        request.headers.contentType = ContentType.json;
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final res = await request.close().timeout(_peerWait);
      if (res.statusCode == 413) throw const Failure(Problem.unavailable,'同步内容超过 32 MB，请减少选择项');
      if (res.statusCode == 403) throw const Failure(Problem.login,'配对码已变化或对方取消了本次同步');
      if (res.statusCode != 200) throw const Failure(Problem.transport,'对方尚未准备好，请在两端打开设备同步');
      final payload=await _json(res);
      if (epoch!=_generation) throw const Failure(Problem.cancelled,'已取消');
      return payload;
    } on Failure {
      rethrow;
    } catch (_) {
      throw const Failure(Problem.transport,'未能完成传输，请确认局域网权限、设备地址和网络连接');
    } finally {
      client.close(force:true);
      _clients.remove(client);
    }
  }
  final _clients = <HttpClient>{};

  Future<DeviceData> get(Uri endpoint,String pin) async {
    final response = await _call(endpoint,_settings,pin:pin);
    final snapshot = response['data'];
    if (snapshot is! Json) throw const Failure(Problem.malformed,'对方没有返回备份资料');
    return DeviceData(snapshot);
  }

  Future<void> send(Uri endpoint,String pin,DeviceData snapshot) async {
    await sendSelected(endpoint,pin,(_) async=>snapshot);
  }

  Future<bool> sendSelected(Uri endpoint,String pin,
      Future<DeviceData?> Function(bool checksOwners) choose) async {
    final epoch = _generation;
    final remote = (await _call(endpoint,_status))['data'];
    if (epoch != _generation) throw const Failure(Problem.cancelled,'已取消');
    if (remote is! Json || remote['syncParts'] is! List) {
      throw const Failure(Problem.unsupported,'此设备缺少分项合并能力，请使用完整备份文件');
    }
    final checksOwners=remote[_ownerCapability]==1;
    final snapshot=await choose(checksOwners);
    if (snapshot==null || epoch!=_generation) return false;
    if (!checksOwners && snapshot.needsPresenterChecks.isNotEmpty) {
      throw const Failure(Problem.unsupported,'请先更新接收端，再同步涉及小红书主播的资料');
    }
    final accepts = remote['syncParts'] as List;
    if (snapshot.counts.keys.any((v) => !accepts.contains(v.name))) {
      throw const Failure(Problem.unsupported,'接收方不支持其中部分资料，请调整勾选项');
    }
    final reply = await _call(endpoint,_settings,pin:pin,document:{
      'type':_kind,'version':1,'settings':snapshot.data,'sections':snapshot.sections,
    });
    if (reply['data'] != true) throw const Failure(Problem.transport,'对方未确认导入');
    return true;
  }

  Future<void> sendLegacyTv(Uri endpoint,DeviceData all) async {
    final flat = <String,Object?>{};
    for (final key in ['danmaku','favorite','history']) {
      final section = all.data[key];
      if (section is Json) flat.addAll(section);
    }
    final reply = await _call(endpoint,'/api/setSettings',document:{'settings':flat});
    if (reply['data'] != true) throw const Failure(Problem.transport,'电视未确认导入');
  }

  void stop() {
    _generation++;
    _withdraw?.call();
    _withdraw = null;
    unawaited(_nearby?.cancel());
    _nearby = null;
    _bonjour = const [];
    _review=null;
    _beacon?.cancel();
    _expiration?.cancel();
    _discoverySocket?.close();
    _discoverySocket = null;
    final old = _server;
    _server = null;
    if (old != null) unawaited(old.close(force:true));
    for (final client in _clients.toList()) { client.close(force:true); }
    _clients.clear();
    _busy = false;
    _requestChecksOwners=false;
    _invalid = 0;
    code = '';
    _seen.clear();
  }
}
