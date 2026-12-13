import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_providers/guide.dart';
import 'package:astra_providers/playlist_text.dart';
import 'package:flutter/services.dart' show rootBundle;

Future<List<Room>> parsePlaylist(String text,String id,Uri? base)=>
    Isolate.run(()=>PlaylistSource.parse(text,id,base:base));

class ChannelGuide implements Guide,ScopedGuide,GuideSubscriptions,PlaylistNavigation,GuideEvents {
  final _changes=StreamController<RoomId?>.broadcast();
  @override Stream<RoomId?> get guideChanges=>_changes.stream;
  final _sourceLoads=<String,Future<void>>{};

  void prefer(String id) {
    store.preferGuide(id);
    _changes.add(null);
  }

  void forList(String id,String? source) {
    if (!playlists.containsKey(id)) return;
    if (source!=null && source.isNotEmpty && !store.importedGuides.containsKey(source)) return;
    store.setPreference('selectedGuide.'+id,source);
    _changes.add(null);
  }
  ChannelGuide(this.store, this.web);
  final RoomStore store;
  final WebTransport web;
  Map<String,String> get headers => Station.cleanHeaders({'User-Agent':store.preference('customIptvUserAgent')});
  static const builtin = 'builtin-cn';
  static final directory = Uri.parse(
    'https://iptv-org.github.io/iptv/countries/cn.m3u',
  );
  static final xml = Uri.parse('https://epg.zsdc.eu.org/t.xml.gz');
  Future<void>? _loading;
  Future<void> _loadBuiltIn() {
    final generation = ++_generation;
    return _builtIn(generation).whenComplete(() {
      if (generation == _generation) _loading = null;
    });
  }

  Future<void>? _schedule;
  int _generation = 0;
  final _guideVersions=<String,int>{};
  int _nextGuide(String id)=>_guideVersions[id]=(_guideVersions[id]??0)+1;
  void removeGuide(String scope) {
    _nextGuide(scope);
    store.removeGuide(scope);
    _sourceLoads.remove(scope);
    _changes.add(null);
  }
  @override
  String? error;
  @override
  Map<String, String> get playlists => store.playlists;
  @override
  void select(String key) {
    if (playlists.containsKey(key) && current != key) {
      store.setPreference('playlist', key);
      error = null;
    }
  }

  @override
  String get current => store.preference('playlist') as String? ?? '';
  @override
  List<Room> get channels => store.channels(current);
  @override List<Room> listFor(String key)=>store.channels(key);
  @override
  String get popular {
    final saved=store.preference('iptvPopularPlaylist');
    final known=playlists;
    if (saved is String && known.containsKey(saved)) return saved;
    if (known.containsKey(builtin)) return builtin;
    if (known.containsKey(current)) return current;
    return known.keys.firstOrNull??'';
  }
  @override
  void showPopular(String key) {
    if (playlists.containsKey(key)) store.setPreference('iptvPopularPlaylist',key==builtin?'':key);
  }
  List<Room> get popularChannels=>listFor(popular);
  @override
  int get count => current.isEmpty
      ? 0
      : store.scopes(current).fold<int>(0,(n,key) =>
          n + (store.preference('guideCount.' + key) as int? ?? 0));
  @override
  List<String> get guideIds =>
      {for(final scope in store.scopes(current)) ...store.guideIds(scope)}.toList()
        ..sort();
  String _scope(Room channel) => channel.playlist.isEmpty ? current : channel.playlist;

  @override
  List<String> namesFor(Room channel) =>
      {for(final scope in store.scopes(_scope(channel))) ...store.guideIds(scope)}.toList()..sort();

  @override
  Future<void> refreshFor(Room channel) => _reloadGuide(_scope(channel));

  @override
  List<Programme> programmes(Room channel) => store.guideRows(
    channel.playlist.isEmpty ? current : channel.playlist,
    channel,
    [
      normalizedName(channel.programmeId),
      normalizedName(channel.name),
      channel.station.alias,
      normalizedName(channel.station.alias),
      ?cnStation(channel.programmeId),
    ],
  );
  @override
  void map(Room room, String? name) {
    store.setMapping(room.id,name);
    _changes.add(room.id);
  }

  void remove(String key) {
    if (key == builtin) {
      _generation++;
      _loading = null;
    }
    invalidate(key);
    _nextGuide(key);
    store.deletePlaylist(key);
  }

  final _syncing = <String, Future<void>>{};
  final _tokens = <String, int>{};
  void invalidate(String key) {
    _tokens[key] = (_tokens[key] ?? 0) + 1;
    _syncing.remove(key);
  }

  bool _available(String id) {
    final value=store.preference('feed.'+id);
    if(id==builtin) return playlists.containsKey(id);
    final uri=value is String?Uri.tryParse(value):null;
    return uri!=null && const {'http','https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }

  bool get canSync=>_available(current);
  bool get auto=>store.preference('sync.'+current)==true;
  int get syncHours=>preferenceRules['autoSyncHoursInterval']!
      .normalize(store.preference('autoSyncHoursInterval')) as int;
  bool get master {
    final pref=store.preference('isAutoSyncEnabled');
    if(pref!=null) return pref==true;
    // Before the master switch, a local subscription could already opt in.
    return playlists.keys.any((key)=>store.preference('sync.'+key)==true);
  }
  void setMaster(bool value)=>store.setPreference('isAutoSyncEnabled',value);
  void toggleSync() {
    if(!canSync) return;
    final enabled=auto;
    // Freeze the previous default before changing the first source.
    if(store.preference('isAutoSyncEnabled')==null) setMaster(master);
    store.setPreference('sync.'+current,!enabled);
  }
  bool guideEnabled(String scope)=>store.preference('guideSync.'+scope)==true;
  void toggleGuide(String scope) {
    if(scope!='shared' && store.guideFeed(scope)==null) return;
    store.setPreference('guideSync.'+scope,!guideEnabled(scope));
  }
  bool _expired(String key) {
    final t=store.preference(key);
    if(t is! int || t<=0) return false;
    return DateTime.now().millisecondsSinceEpoch-t>=Duration(hours:syncHours).inMilliseconds;
  }

  Future<void>? _pass;
  bool _manual=false;
  @override
  String? syncReport;
  bool get _enabled {
    final sites=preferenceRules['hotAreasList']!.normalize(store.preference('hotAreasList')) as List;
    return sites.contains('iptv') && master;
  }

  /// A foreground request may arrive while startup is checking a subscription.
  /// Wait for that sweep before running a manual pass. Never update the active
  /// playlist selection when refreshing a different list.
  @override
  Future<void> syncSources({bool manual=false}) async {
    final active=_pass;
    if(active!=null) {
      final repeat=manual && !_manual;
      await active;
      if(repeat) await syncSources(manual:true);
      return;
    }
    if(!manual && !_enabled) return;
    _manual=manual;
    final pending=_pass=_sweep(manual);
    try { await pending; }
    finally { if(identical(pending,_pass)) _pass=null; }
  }

  Future<void> _sweep(bool manual) async {
    var done=0,failed=0;
    final failures=<String>[];
    void fail(String label) {
      failed++;
      if(failures.length<2) failures.add(label);
    }
    try {
      final lists=playlists.keys.toList();
      final guides=['shared',...store.importedGuides.keys];
      for(final id in lists) {
        if(!manual && !_enabled) break;
        if(!playlists.containsKey(id) || !_available(id)) continue;
        if(!manual && (store.preference('sync.'+id)!=true || !_expired('feedTime.'+id))) continue;
        final before=store.preference('feedTime.'+id);
        final label=playlists[id]??'播放列表';
        try {
          await sync(id);
          if(!playlists.containsKey(id)) continue;
          if(store.preference('feedTime.'+id)!=before) {done++;} else {fail(label);}
        } catch (_) {fail(label);}
      }
      for(final scope in guides) {
        if(!manual && !_enabled) break;
        if(scope!='shared' && store.guideFeed(scope)==null) continue;
        if(!manual && (!guideEnabled(scope) || !_expired('guideTime.'+scope))) continue;
        final before=store.preference('guideTime.'+scope);
        final label=scope=='shared'?'默认节目单':(store.importedGuides[scope]??'节目单');
        try {
          if(scope=='shared') {await reloadDefault();} else {await syncGuide(scope);}
          if(scope!='shared' && store.guideFeed(scope)==null) continue;
          if(store.preference('guideTime.'+scope)!=before) {done++;} else {fail(label);}
        } catch (_) {fail(label);}
      }
      if(manual || failed+done>0) {
        syncReport='已更新 '+done.toString()+' 个网络来源'+
            (failed==0?'':'，'+failed.toString()+' 个失败，保留原数据 · '+failures.join('、'));
      }
    } catch (_) {
      syncReport='部分来源尚未检查，请稍后重试';
    }
  }

  @override
  Future<void> ensureChannels() async {
    if ((store.preference('builtinRemoved') ?? store.preference('iptvHotRemoved')) != true &&
        !store.playlists.containsKey(builtin)) {
      await reload(channels: true);
    }
    store.syncGuideChoice();
    // A slow guide server must not hold the channel grid or player hostage.
    if(current.isNotEmpty && canSync && auto && _enabled && _expired('feedTime.'+current)) {
      await sync(current);
    }
    final shown=popular;
    if (shown!=current && _enabled && _available(shown) &&
        store.preference('sync.'+shown)==true && _expired('feedTime.'+shown)) {
      await sync(shown);
    }
  }

  @override
  Future<void> sync(String key) {
    if (key == builtin) return reload(channels: true);
    final raw = store.preference('feed.' + key);
    if (raw is! String) return Future.value();
    final token = _tokens[key] ?? 0;
    return _syncing[key] ??= _refresh(key, Uri.parse(raw), token).whenComplete(
      () {
        if ((_tokens[key] ?? 0) == token) _syncing.remove(key);
      },
    );
  }

  Future<void> _refresh(String key, Uri uri, int token) async {
    try {
      final raw=await playlistText(uri);
      if ((_tokens[key] ?? 0) != token) return;
      final title = playlists[key];
      if (title == null) return;
      final rooms=await parsePlaylist(raw,key,uri);
      if ((_tokens[key]??0)!=token || !playlists.containsKey(key)) return;
      store.savePlaylist(key, title, rooms, activate: false, subscription: uri);
      error = null;
    } catch (_) {
      if ((_tokens[key] ?? 0) == token) error = '同步失败，已保留原频道';
    }
  }

  Future<void> _builtIn(int request) async {
    try {
      final normalized=await playlistText(directory);
      if (request != _generation || store.preference('builtinRemoved') == true)
        return;
      final items=await parsePlaylist(normalized,builtin,directory);
      if (request!=_generation || store.preference('builtinRemoved')==true) return;
      store.savePlaylist(builtin, '热门频道（内置）', items, activate: false);
      error = null;
    } catch (_) {
      if (request == _generation) error = '默认频道更新失败，请重试或导入自己的播放列表';
    }
  }

  Future<void> syncGuide(String scope) {
    final active=_sourceLoads[scope];
    if (active!=null) return active;
    final job=_refreshGuide(scope);
    _sourceLoads[scope]=job;
    return job.whenComplete((){
      if (identical(job,_sourceLoads[scope])) _sourceLoads.remove(scope);
    });
  }

  Future<void> _refreshGuide(String scope) async {
    final url = store.guideFeed(scope);
    if (url == null) return;
    final revision = _nextGuide(scope);
    try {
      final bytes = await web.bytes(url,headers:headers,maxBytes:48 * 1024 * 1024);
      if (_guideVersions[scope] != revision) return;
      final result = await _decode(bytes);
      if (revision == _guideVersions[scope] && store.guideFeed(scope) == url) {
        store.updateExternalGuide(scope,result.programmes,result.names,result.count);
        _changes.add(null);
        error = null;
      }
    } catch (_) {
      if (revision == _guideVersions[scope]) error = '节目源更新失败，原有节目已保留';
    }
  }

  Future<void> loadGuide(Uint8List bytes, {required String scope}) async {
    final revision = _nextGuide(scope);
    final result = await _decode(bytes);
    if (revision != _guideVersions[scope] ||
        scope != 'shared' && !store.playlists.containsKey(scope))
      return;
    store.replaceGuide(scope, result.programmes, result.names, result.count);
    _changes.add(null);
    error = null;
  }

  static Future<ByteData>? _charset;
  static Future<ByteData> _mapping() async {
    try {
      return await (_charset??=rootBundle.load('assets/text/gbk.bin'));
    } catch (_) {
      _charset=null;
      return ByteData(0); // UTF-8 and BOM-marked UTF-16 still work.
    }
  }
  Future<String> playlistText(Uri link) async {
    if (!{'http','https'}.contains(link.scheme) || link.userInfo.isNotEmpty || link.host.isEmpty) {
      throw const FormatException('请填写完整的 HTTP 或 HTTPS 播放列表地址');
    }
    return decodePlaylist(await web.bytes(link,headers:headers,maxBytes:16777216));
  }

  Future<String> decodePlaylist(Uint8List data) async {
    final table=await _mapping();
    return Isolate.run(()=>decodePlaylistText(WebTransport.unpack(data,limit:16777216),table));
  }

  static Future<GuideSnapshot> _decode(Uint8List data) async {
    final table=await _mapping();
    return Isolate.run(()=>parseGuide(decodePlaylistText(WebTransport.unpack(data),table)));
  }
  @override
  Future<void> reload({required bool channels}) {
    if (channels) {
      store.setPreference('builtinRemoved', false);
      return _loading ??= _loadBuiltIn();
    }
    return _reloadGuide(current);
  }

  Future<void> addGuide(Uri feed,String label) async {
    final scope = 'tv-' + PlaylistSource.identifier(feed.toString());
    final revision = _nextGuide(scope);
    final data = await web.bytes(feed,headers:headers,maxBytes:48 * 1024 * 1024);
    final result = await _decode(data);
    if (revision != _guideVersions[scope]) return;
    store.updateExternalGuide(scope,result.programmes,result.names,result.count,newLabel:label,feed:feed);
    _changes.add(null);
    error = null;
  }

  Future<void> _reloadGuide(String playlist) {
    final chosen = store.selectedGuide(playlist);
    if (chosen != null && store.guideFeed(chosen) != null) return syncGuide(chosen);
    return reloadDefault();
  }

  Future<void> reloadDefault() {
    return _schedule ??= _fetch().whenComplete(() => _schedule = null);
  }

  Future<void> _fetch() async {
    final revision = _guideVersions['shared'];
    try {
      final data = await web.bytes(xml, headers:headers,maxBytes: 16777216);
      if (revision == _guideVersions['shared']) await loadGuide(data, scope: 'shared');
    } catch (_) {
      error = '节目单更新失败，已保留原数据';
    }
  }
}
