import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_providers/guide.dart';
import 'package:astra_providers/playlist_text.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart' show rootBundle;

Future<List<Room>> parsePlaylist(String text,String id,Uri? base)=>
    Isolate.run(()=>PlaylistSource.parse(text,id,base:base));

class ChannelGuide implements Guide,ScopedGuide,GuideRefreshPolicy,GuideSubscriptions,PlaylistNavigation,GuideEvents,PlaylistEvents,GuideSelection,GuideSchedules {
  final _changes=StreamController<RoomId?>.broadcast();
  @override Stream<RoomId?> get guideChanges=>_changes.stream;
  final _playlists=StreamController<void>.broadcast();
  @override Stream<void> get playlistChanges=>_playlists.stream;
  void _playlistChanged({bool changed=true}) {
    if (changed) _playlists.add(null);
    _changes.add(null);
  }
  final _sourceLoads=<String,Future<void>>{};
  int _selectionVersion=0;
  void _resetMessages() {
    _selectionVersion++;
    error=null;
    syncReport=null;
  }

  void prefer(String id) {
    if (store.defaultGuide==id && store.preference('selectedSourceId')==id) return;
    store.preferGuide(id);
    _resetMessages();
    _changes.add(null);
  }

  void forList(String id,String? source) {
    if (!playlists.containsKey(id)) return;
    if (source!=null && source.isNotEmpty && !store.importedGuides.containsKey(source)) return;
    if (store.preference('selectedGuide.'+id)==source) return;
    store.setPreference('selectedGuide.'+id,source);
    _resetMessages();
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
  void removeGuide(String scope,{bool Function()? current}) {
    if (store.importedGuides.containsKey(scope)) {
      store.removeGuide(scope,current:current);
    } else if (scope=='shared' || store.playlists.containsKey(scope)) {
      store.removeCachedGuide(scope,current:current);
    } else { return; }
    _resetMessages();
    _nextGuide(scope);
    if(scope=='shared')_schedule=null;
    _sourceLoads.remove(scope);
    _changes.add(null);
  }
  @override
  String? error;
  @override
  Map<String, String> get playlists => store.playlists;
  @override
  void select(String key) {
    if (playlists.containsKey(key) && store.preference('playlist')!=key) {
      store.setPreference('playlist', key);
      _resetMessages();
      _playlistChanged();
    }
  }

  @override
  String get current {
    final selected=store.preference('playlist');
    final known=playlists;
    return selected is String && known.containsKey(selected)?selected:known.keys.firstOrNull??'';
  }
  @override
  List<Room> get channels => store.channels(current);
  @override List<Room> listFor(String key)=>store.channels(key);
  @override
  String get popular {
    final saved=store.preference('iptvPopularPlaylist');
    final known=playlists;
    if (saved is String && known.containsKey(saved) && (saved!=builtin || !_removed)) return saved;
    if (!_removed && known.containsKey(builtin)) return builtin;
    return store.firstImportedPlaylist(known);
  }
  @override
  void showPopular(String key) {
    if (!playlists.containsKey(key) || key==builtin && _removed) return;
    final value=key==builtin?'':key;
    if (store.preference('iptvPopularPlaylist')==value) return;
    final previous=popular;
    store.setPreference('iptvPopularPlaylist',value);
    _resetMessages();
    _playlistChanged(changed:previous!=key);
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

  String? _sourceForList(String id) {
    final source=store.selectedGuide(id);
    if (source!=null) return source;
    // Without an external default, scopes() tries a list's own XMLTV
    // before the shared guide. The refresh action must follow that order.
    final local=store.preference('guideCount.'+id);
    return local is int && local>0?id:null;
  }
  String? _sourceFor(Room channel)=>store.boundGuide(channel.id)??_sourceForList(_scope(channel));

  @override
  Object selectionFor(Room channel)=>(_scope(channel),_sourceFor(channel)??'shared');

  @override
  GuideAvailability availabilityFor(Room channel) {
    final scope=_sourceFor(channel);
    if (scope==null || scope=='shared') {
      if(store.sharedGuideRemoved) {
        return (automatic:false,refresh:false,hint:'默认节目单已移除，可在网络电视设置中恢复。');
      }
      final explicit=store.preference('guideSync.shared');
      // Keep first-use setup separate from a recurring subscription. A
      // populated schedule with its switch off is refreshed only on demand.
      final initial=explicit==null && store.preference('guideTime.shared')==null;
      return (automatic:initial || explicit==true && _enabled && _guideDue('shared'),refresh:true,hint:null);
    }
    if (store.guideFeed(scope)==null) {
      return (automatic:false,refresh:false,hint:'此频道绑定了本地节目单，请重新导入 XMLTV 或 JSON 文件，或改用自动匹配。');
    }
    final pending=store.preference('guideCount.'+scope)==0;
    final paused=!guideEnabled(scope) || !_enabled;
    return (automatic:!paused && _guideDue(scope),refresh:true,hint:paused && pending?
        '节目源已恢复，同步已暂停。点击更新节目单获取节目。':null);
  }

  @override
  Future<void> refreshFor(Room channel) {
    final scope=_sourceFor(channel);
    if (scope==null || scope=='shared') {
      return store.sharedGuideRemoved?Future<void>.value():reloadDefault();
    }
    if (store.guideFeed(scope)!=null) return syncGuide(scope);
    return Future<void>.value();
  }

  void restored({Set<String> replaced=const {},bool channels=true}) {
    for (final key in replaced) {
      invalidate(key);
      _nextGuide(key);
    }
    store.syncGuideChoice();
    _resetMessages();
    _playlistChanged(changed:channels || replaced.isNotEmpty);
  }

  @override
  List<Programme> programmes(Room channel)=>scheduleFor(channel).entries;

  @override
  ChannelSchedule scheduleFor(Room requested) {
    final channel=store.currentChannel(requested);
    final entries=store.guideRows(_scope(channel),channel,[
      normalizedName(channel.programmeId),
      normalizedName(channel.name),
      channel.station.alias,
      normalizedName(channel.station.alias),
      ?cnStation(channel.programmeId),
    ]);
    return (channel:channel,entries:entries);
  }

  @override
  void map(Room room, String? name) {
    store.setMapping(room.id,name,playlist:_scope(room));
    _changes.add(room.id);
  }

  void remove(String key,{bool Function()? current}) {
    // During first use the built-in request can be in flight before its
    // playlist exists. Persist removal and invalidate that request together.
    final pendingBuiltin=key==builtin && _loading!=null;
    if (!pendingBuiltin && !playlists.containsKey(key)) return;
    store.deletePlaylist(key,current:current);
    if (key == builtin) {
      _generation++;
      _loading = null;
    }
    invalidate(key);
    _nextGuide(key);
    _resetMessages();
    _playlistChanged();
  }

  bool importPlaylist(String id,String name,List<Room> channels,
      {Uri? subscription,required PlaylistRevision? expected,String? fileName,String? format}) {
    bool current()=>playlistSlot(name,fileName:fileName)==(id:id,before:expected);
    if (!current()) return false;
    final remote=subscription!=null;
    final automatic=remote && (expected!=null && expected.remote?expected.automatic:master);
    final changed=store.savePlaylist(id,name,channels,subscription:subscription,inputFormat:format,
        automatic:automatic,current:current);
    invalidate(id);
    _nextGuide(id);
    _resetMessages();
    _playlistChanged(changed:changed);
    return true;
  }

  bool editStations(PlaylistRevision original,
      Map<String,({StationOptions before,StationOptions after})> edits,{required bool activeOnly}) {
    if (edits.isEmpty) return true;
    final saved=store.saveStationOptions(original,edits,
        current:()=>!activeOnly || current==original.id);
    if (saved) _playlistChanged();
    return saved;
  }

  final _syncing = <String, Future<void>>{};
  final _tokens = <String, int>{};
  void invalidate(String key) {
    _tokens[key] = (_tokens[key] ?? 0) + 1;
    _syncing.remove(key);
  }

  bool _available(String id) {
    if (id==builtin && _removed) return false;
    return store.playlistRevision(id)?.remote==true;
  }
  bool get _removed=>(store.preference('builtinRemoved')??store.preference('iptvHotRemoved'))==true;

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
  void setMaster(bool value) {
    if (store.preference('isAutoSyncEnabled')==value) return;
    store.setPreference('isAutoSyncEnabled',value);
    _changes.add(null);
  }
  void toggleSync()=>togglePlaylist(current);
  void togglePlaylist(String id) {
    if (!playlists.containsKey(id) || !_available(id)) return;
    store.setPreferences({
      if(store.preference('isAutoSyncEnabled')==null)'isAutoSyncEnabled':master,
      'sync.'+id:store.preference('sync.'+id)!=true,
    });
  }

  Uri? sourceAddress(TvSourceRow source) {
    if(!source.remote)return null;
    if(source.builtin)return source.guide?xml:directory;
    if(source.guide)return store.guideFeed(source.scope);
    if(!_available(source.scope))return null;
    return Uri.tryParse(store.preference('feed.'+source.scope) as String);
  }

  Future<void> refreshSource(TvSourceRow source) async {
    if(!source.remote || sourceAddress(source)==null)return;
    final selection=_selectionVersion;
    final stamp=(source.guide?'guideTime.':'feedTime.')+source.scope;
    final before=store.preference(stamp);
    if(!source.guide) {
      if(playlists.containsKey(source.scope))await sync(source.scope);
    } else if(source.builtin) {
      if(!store.sharedGuideRemoved)await reloadDefault();
    } else {
      await syncGuide(source.scope);
    }
    final after=store.preference(stamp);
    if (selection==_selectionVersion && after is int && after!=before) {
      syncReport='已更新 1 个网络来源';
    }
  }
  bool guideEnabled(String scope)=>store.preference('guideSync.'+scope)==true;
  void toggleGuide(String scope) {
    if(scope!='shared' && store.guideFeed(scope)==null) return;
    store.setPreference('guideSync.'+scope,!guideEnabled(scope));
    _changes.add(null);
  }
  // A missing match on one station does not invalidate an entire feed.
  // Automatic checks in the player and the background use the same clock.
  bool _guideDue(String scope)=>_expired('guideTime.'+scope);

  bool _expired(String key) {
    final t=store.preference(key);
    // Called only after the per-source opt-in check. A restored source
    // without a refresh stamp needs its first sync; do not wait forever.
    if(t is! int || t<=0 || t>DateTime.now().millisecondsSinceEpoch)return true;
    return DateTime.now().millisecondsSinceEpoch-t>=Duration(hours:syncHours).inMilliseconds;
  }

  Future<void>? _pass;
  bool _manual=false;
  final syncProgress=ValueNotifier<({int current,int total})?>(null);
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
      final lists=store.playlistRevisions().where((row)=>row.remote &&
          (row.id!=builtin || !_removed)).toList(growable:false);
      final external=store.importedGuides;
      final guides=[
        if (!store.sharedGuideRemoved && (guideEnabled('shared') || store.preference('guideTime.shared')!=null))
          'shared',
        for (final id in external.keys) if (store.guideFeed(id)!=null) id,
      ];
      final versions={for (final id in guides) id:_guideVersions[id]??0};
      final total=lists.length+guides.length;
      int index=0;
      void step() {
        if (manual) syncProgress.value=(current:++index,total:total);
      }
      for(final original in lists) {
        if(!manual && !_enabled) break;
        step();
        final id=original.id;
        if(store.playlistRevision(id)!=original || id==builtin && _removed) continue;
        if(!manual && (store.preference('sync.'+id)!=true || !_expired('feedTime.'+id))) continue;
        final version=_tokens[id]??0;
        try {
          await sync(id);
          final after=store.playlistRevision(id);
          if(after==null || version!=(_tokens[id]??0)) continue;
          if(after.updated!=original.updated) {done++;} else {fail(original.label);}
        } catch (_) {fail(original.label);}
      }
      for(final scope in guides) {
        if(!manual && !_enabled) break;
        step();
        if ((_guideVersions[scope]??0)!=versions[scope]) continue;
        if(scope=='shared'?store.sharedGuideRemoved:store.guideFeed(scope)==null)continue;
        if(!manual && (!guideEnabled(scope) || !_guideDue(scope))) continue;
        final before=store.preference('guideTime.'+scope);
        final label=scope=='shared'?'默认节目单':(external[scope]??'节目单');
        try {
          final pending=scope=='shared'?reloadDefault():syncGuide(scope);
          final version=_guideVersions[scope];
          await pending;
          if (_guideVersions[scope]!=version) continue;
          if(scope=='shared'?store.sharedGuideRemoved:store.guideFeed(scope)==null)continue;
          if(store.preference('guideTime.'+scope)!=before) {done++;} else {fail(label);}
        } catch (_) {fail(label);}
      }
      if(manual || failed+done>0) {
        if (manual) error=null;
        syncReport='已更新 '+done.toString()+' 个网络来源'+
            (failed==0?'':'，'+failed.toString()+' 个失败，保留原数据 · '+failures.join('、'));
      }
    } catch (_) {
      syncReport='部分来源尚未检查，请稍后重试';
    } finally {
      if (manual) syncProgress.value=null;
    }
  }

  @override
  Future<void> ensureChannels() async {
    if (!_removed && !store.playlists.containsKey(builtin)) {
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
    if (!_available(key)) return Future<void>.value();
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
    final selection=_selectionVersion;
    final snapshot=store.playlistRevision(key);
    if (snapshot==null || !snapshot.remote) return;
    final rawAddress=store.preference('feed.'+key);
    bool current()=>token==(_tokens[key]??0) && store.playlistRevision(key)==snapshot &&
        store.preference('feed.'+key)==rawAddress;
    try {
      final raw=await playlistText(uri);
      if (!current()) return;
      final decoded=await PlaylistSource.inspectImport(raw,key,base:uri);
      if (!current()) return;
      final changed=store.savePlaylist(key,snapshot.label,decoded.rooms,activate:false,subscription:uri,
          inputFormat:decoded.format.isEmpty?null:decoded.format,current:current);
      _playlistChanged(changed:changed);
      if (selection==_selectionVersion) error=null;
    } catch (_) {
      if (selection==_selectionVersion && current()) error='同步失败，已保留原频道';
    }
  }

  Future<void> _builtIn(int request) async {
    final selection=_selectionVersion;
    final before=store.playlistRevision(builtin);
    final removed=_removed;
    bool current()=>request==_generation && removed==_removed && before==store.playlistRevision(builtin);
    try {
      final normalized=await playlistText(directory);
      if (!current()) return;
      final items=await parsePlaylist(normalized,builtin,directory);
      if (!current()) return;
      final changed=store.savePlaylist(builtin,before?.label??'热门频道（内置）',items,activate:false,current:current);
      _playlistChanged(changed:changed || removed);
      if (selection==_selectionVersion) error=null;
    } catch (_) {
      if (selection==_selectionVersion && current()) error='默认频道更新失败，请重试或导入自己的播放列表';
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
    final selection=_selectionVersion;
    final original=store.guideRevision(scope);
    final url=original?.feed;
    if (url==null) return;
    final cache=store.guideCacheRevision(scope);
    final revision=_nextGuide(scope);
    bool current()=>revision==_guideVersions[scope] && store.guideRevision(scope)==original &&
        store.guideCacheRevision(scope)==cache;
    try {
      final bytes = await web.bytes(url,headers:headers,maxBytes:48 * 1024 * 1024);
      if (!current()) return;
      final result = await _decode(bytes);
      if (current()) {
        store.updateExternalGuide(scope,result.programmes,result.names,result.count,current:current);
        _changes.add(null);
        if (selection==_selectionVersion) error=null;
      }
    } catch (_) {
      if (selection==_selectionVersion && current()) error='节目源更新失败，原有节目已保留';
    }
  }

  Future<void> loadGuide(Uint8List bytes, {required String scope,bool Function()? active}) async {
    final before=store.playlistRevision(scope);
    final cache=store.guideCacheRevision(scope);
    if (active?.call()==false) throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
    final revision=_nextGuide(scope);
    final selection=_selectionVersion;
    bool valid()=>revision==_guideVersions[scope] && active?.call()!=false &&
        (scope=='shared' || before!=null && before==store.playlistRevision(scope)) &&
        cache==store.guideCacheRevision(scope);
    final result=await _decode(bytes);
    store.replaceGuide(scope,result.programmes,result.names,result.count,current:valid);
    _changes.add(null);
    if (selection==_selectionVersion) error=null;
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
      return _loading ??= _loadBuiltIn();
    }
    return _reloadGuide(current);
  }

  static String _fold(String label)=>label.trim().toLowerCase();

  /// Names are unique within each kind, ignoring case. The legacy ID
  /// survives replacement so favorites and manual guide bindings survive.
  ({String id,PlaylistRevision? before}) playlistSlot(String name,{String? fileName}) {
    final saved=store.playlistRevisions();
    final names={_fold(name),if(fileName!=null && name==SharedDocument.suggestedName(fileName)) _fold(fileName)};
    final hits=saved.where((r)=>r.id!=builtin && names.contains(_fold(r.label))).toList();
    if (hits.length>1) throw const Failure(Problem.malformed,'存在多个同名来源，请换一个名称');
    final old=hits.singleOrNull;
    final id=old?.id??PlaylistSource.identifier(name);
    if (old==null && saved.any((r)=>r.id==id)) {
      throw const Failure(Problem.malformed,'存在多个同名来源，请换一个名称');
    }
    return (id:id,before:old);
  }

  String feedKey(Uri feed)=>'tv-' + PlaylistSource.identifier(feed.toString());

  ({String id,GuideRevision? before}) guideSlot(String label,{Uri? feed,String? fileName}) {
    final saved=store.guideRevisions();
    final names={_fold(label),if(fileName!=null && label==SharedDocument.suggestedName(fileName)) _fold(fileName)};
    // Restored guides can share a URL. A unique name can disambiguate
    // them, but a name and address pointing at different guides cannot.
    final named=saved.where((r)=>names.contains(_fold(r.label))).toList();
    final linked=feed==null?const <GuideRevision>[]:saved.where((r)=>r.feed==feed).toList();
    final match=named.singleOrNull;
    if (named.length>1) throw const Failure(Problem.malformed,'存在多个同名来源，请换一个名称');
    if (linked.isNotEmpty && (match==null?linked.length>1:match.feed!=feed)) {
      throw const Failure(Problem.malformed,'节目源名称与订阅地址匹配到多个来源，请填写要更新的节目源原名');
    }
    final old=match??linked.singleOrNull;
    final id=old?.id??(feed!=null?feedKey(feed):'tv-'+PlaylistSource.identifier('local:'+_fold(label)));
    if (old==null && saved.any((r)=>r.id==id)) {
      throw const Failure(Problem.malformed,'存在多个同名来源，请换一个名称');
    }
    return (id:id,before:old);
  }

  Future<bool> addGuide(String label,{required ({String id,GuideRevision? before}) slot,
      required bool Function() current,Uri? feed,Uint8List? local,String? fileName}) async {
    if ((feed==null)==(local==null) || !current()) return false;
    final scope=slot.id;
    bool unchanged()=>guideSlot(label,feed:feed,fileName:fileName)==slot;
    if (!unchanged()) return false;
    final revision=_nextGuide(scope);
    _sourceLoads.remove(scope);
    bool active()=>revision==_guideVersions[scope] && current() && unchanged();
    final data=local??await web.bytes(feed!,headers:headers,maxBytes:48 * 1024 * 1024);
    if (!active()) return false;
    final result=await _decode(data);
    if (!active()) return false;
    store.updateExternalGuide(scope,result.programmes,result.names,result.count,
        newLabel:label,feed:feed,local:local!=null,current:unchanged);
    _changes.add(null);
    error=null;
    return true;
  }

  Future<void> _reloadGuide(String playlist) {
    final chosen=_sourceForList(playlist);
    if (chosen!=null) return store.guideFeed(chosen)==null?Future<void>.value():syncGuide(chosen);
    return store.sharedGuideRemoved?Future<void>.value():reloadDefault();
  }

  Future<void> reloadDefault() {
    final active=_schedule;
    if(active!=null)return active;
    final job=_fetch();
    _schedule=job;
    return job.whenComplete((){
      if(identical(_schedule,job))_schedule=null;
    });
  }

  Future<void> _fetch() async {
    final selection=_selectionVersion;
    final revision=_nextGuide('shared');
    final before=store.guideCacheRevision('shared');
    bool current()=>revision==_guideVersions['shared'] && before==store.guideCacheRevision('shared');
    try {
      final data=await web.bytes(xml,headers:headers,maxBytes:16777216);
      if (!current()) return;
      final result=await _decode(data);
      if (!current()) return;
      store.replaceGuide('shared',result.programmes,result.names,result.count,current:current);
      _changes.add(null);
      if (selection==_selectionVersion) error=null;
    } catch (_) {
      if(selection==_selectionVersion && current())error='节目单更新失败，已保留原数据';
    }
  }
}
