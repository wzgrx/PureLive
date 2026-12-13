import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_providers/guide.dart';

class ChannelGuide implements Guide,ScopedGuide {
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
  int _revision = 0;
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
  void map(Room room, String? name) => store.setMapping(room.id, name);

  void remove(String key) {
    if (key == builtin) {
      _generation++;
      _loading = null;
    }
    invalidate(key);
    _revision++;
    store.deletePlaylist(key);
  }

  final _syncing = <String, Future<void>>{};
  final _tokens = <String, int>{};
  void invalidate(String key) {
    _tokens[key] = (_tokens[key] ?? 0) + 1;
    _syncing.remove(key);
  }

  bool get canSync =>
      current == builtin || store.preference('feed.' + current) is String;
  bool get auto => store.preference('sync.' + current) == true;
  int get syncHours => preferenceRules['autoSyncHoursInterval']!.normalize(store.preference('autoSyncHoursInterval')) as int;
  void toggleSync() => store.setPreference('sync.' + current, !auto);
  bool _expired(String key) {
    final t = store.preference(key) as int?;
    return t == null ||
        DateTime.now().millisecondsSinceEpoch - t >=
            Duration(hours:syncHours).inMilliseconds;
  }

  @override
  Future<void> ensureChannels() async {
    if ((store.preference('builtinRemoved') ?? store.preference('iptvHotRemoved')) != true &&
        !store.playlists.containsKey(builtin)) {
      await reload(channels: true);
    }
    final key = current;
    if (key.isEmpty || !auto || !canSync) return;
    if (_expired('feedTime.' + key)) await sync(key);
    if (key == current &&
        auto &&
        store.preference('guideCount.' + key) == null &&
        _expired('guideTime.' + (store.selectedGuide(key) ?? 'shared'))) {
      await reload(channels:false);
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
      final raw = await web.read(uri, headers:headers,maxBytes: 16777216);
      if ((_tokens[key] ?? 0) != token) return;
      final title = playlists[key];
      if (title == null) return;
      final rooms = PlaylistSource.parse(raw, key, base: uri);
      store.savePlaylist(key, title, rooms, activate: false, subscription: uri);
      error = null;
    } catch (_) {
      if ((_tokens[key] ?? 0) == token) error = '同步失败，已保留原频道';
    }
  }

  Future<void> _builtIn(int request) async {
    try {
      final normalized = await web.read(directory, headers:headers,maxBytes: 16777216);
      if (request != _generation || store.preference('builtinRemoved') == true)
        return;
      final items = PlaylistSource.parse(normalized, builtin, base: directory);
      store.savePlaylist(builtin, '热门频道（内置）', items, activate: false);
      error = null;
    } catch (_) {
      if (request == _generation) error = '默认频道更新失败，请重试或导入自己的播放列表';
    }
  }

  Future<void> syncGuide(String scope) async {
    final url = store.guideFeed(scope);
    if (url == null) return;
    final revision = ++_revision;
    try {
      final bytes = await web.bytes(url,headers:headers,maxBytes:48 * 1024 * 1024);
      if (_revision != revision) return;
      final result = await Isolate.run(() => _decode(bytes));
      if (revision == _revision && store.guideFeed(scope) == url) {
        store.updateExternalGuide(scope,result.programmes,result.names,result.count);
        error = null;
      }
    } catch (_) {
      if (revision == _revision) error = '节目源更新失败，原有节目已保留';
    }
  }

  Future<void> loadGuide(Uint8List bytes, {required String scope}) async {
    final revision = ++_revision;
    final result = await Isolate.run(() => _decode(bytes));
    if (revision != _revision ||
        scope != 'shared' && !store.playlists.containsKey(scope))
      return;
    store.replaceGuide(scope, result.programmes, result.names, result.count);
    error = null;
  }

  static GuideSnapshot _decode(Uint8List bytes) =>
      parseGuide(utf8.decode(WebTransport.unpack(bytes)));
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
    final revision = ++_revision;
    final data = await web.bytes(feed,headers:headers,maxBytes:48 * 1024 * 1024);
    final result = await Isolate.run(() => _decode(data));
    if (revision != _revision) return;
    store.updateExternalGuide(scope,result.programmes,result.names,result.count,newLabel:label,feed:feed);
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
    final revision = _revision;
    try {
      final data = await web.bytes(xml, headers:headers,maxBytes: 16777216);
      if (revision == _revision) await loadGuide(data, scope: 'shared');
    } catch (_) {
      error = '节目单更新失败，已保留原数据';
    }
  }
}
