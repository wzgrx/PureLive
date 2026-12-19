import 'package:astra_contracts/astra_contracts.dart';

/// Local catalogue hints, owned by one library. A card from its current
/// response always wins. Short-lived URLs never enter the name index or disk.
final class AreaArtwork {
  AreaArtwork._(this.store) {
    try {
      final entries=store.preference(_storage);
      if (entries is! Json) return;
      for (final row in entries.entries.take(_limit)) {
        final value=row.value;
        if (value is! List || value.length!=2 || row.key.length>256 ||
            value.first is! String || value.last is! String) continue;
        final name=value.first as String, raw=value.last as String;
        if (name.length>150 || raw.length>1024) continue;
        final address=Uri.tryParse(raw);
        if (address!=null && _durable(address)) _items[row.key]=(name,address);
      }
      _reindex();
    } on Object {
      // A damaged optional image cache must not prevent opening a folder.
    }
  }

  final Library store;
  static final _stores=Expando<AreaArtwork>();
  static AreaArtwork of(Library store)=>_stores[store]??=AreaArtwork._(store);
  static const _storage='local.areaArtwork.v1';
  static const _limit=768;
  final _items=<String,(String,Uri)>{};
  final _names=<String,Uri>{};
  final _session=<String,Uri>{};
  final _resolved=<String,Uri?>{};

  static const _sprites={
    '/live/catalog/icon/104','/live/catalog/icon/105','/live/catalog/icon/115',
    '/live/catalog/icon/116','/live/catalog/icon/122','/live/tags/icon/001_20210322112121',
  };

  /// -1 = top state, +1 = bottom state, 0 = standalone picture.
  static int sprite(Uri uri) {
    if (uri.host!='static.maoercdn.com' || uri.userInfo.isNotEmpty ||
        uri.port!=(uri.scheme=='https'?443:80)) return 0;
    final web=uri.path.endsWith('-web.png');
    final suffix=web?'-web.png':'.png';
    if (!uri.path.endsWith(suffix) ||
        !_sprites.contains(uri.path.substring(0,uri.path.length-suffix.length))) return 0;
    return web?-1:1;
  }

  static bool _durable(Uri uri)=>uri.scheme=='https' && uri.port==443 && uri.host.contains('.') &&
      uri.userInfo.isEmpty && !uri.hasQuery && !uri.hasFragment && uri.toString().length<=1024;

  void _reindex() {
    _names.clear();
    _resolved.clear();
    for (final (name,image) in _items.values) {
      if (name.length>=2 && sprite(image)==0) _names[name]=image;
    }
  }

  void learn(String source,Map<String,String> labels) {
    if (labels is! AreaLabels || labels.artwork.isEmpty) return;
    var changed=false;
    for (final row in labels.artwork.entries) {
      final label=labels[row.key];
      if (label==null || label.isEmpty || label.length>150) continue;
      final address=DirectoryArea(source,row.key,labels.types[row.key]??'');
      if (!address.valid) continue;
      // S01 CC game covers are public HTTP. Keep those exact-key matches
      // while the app is running, without seeding persisted or shared names.
      _session.remove(address.key);
      if (!_durable(row.value)) {
        if (!row.value.hasQuery && !row.value.hasFragment) {
          _session[address.key]=row.value;
          if (_session.length>_limit) _session.remove(_session.keys.first);
        }
        continue;
      }
      final name=label.split(' · ').last.trim().toLowerCase();
      final next=(name,row.value);
      if (name.isEmpty || next==_items[address.key]) continue;
      _items.remove(address.key);
      _items[address.key]=next;
      if (_items.length>_limit) _items.remove(_items.keys.first);
      changed=true;
    }
    if (!changed) return;
    _reindex();
    try {
      store.setPreference(_storage,{
        for (final entry in _items.entries) entry.key:[entry.value.$1,entry.value.$2.toString()],
      });
    } on Object {
      // Rendering can continue with the in-memory catalogue.
    }
  }

  static const _themes=<String,List<String>>{
    '穿越火线':['射击游戏','fps','cs2','csgo','cf'],
    '英雄联盟':['网游竞技','竞技游戏','moba','dota2'],
    '互动组队':['休闲益智'],'成年教育':['文化'],'户外':['娱乐生活','交友娱乐','吃喝玩乐'],
    '原神':['角色扮演','rpg','mmo'],'金铲铲之战':['策略卡牌','棋牌策略'],
  };

  Uri? lookup(DirectoryArea area,String label) {
    if (_session[area.key] case final current?) return current;
    final own=_items[area.key];
    if (own!=null) return own.$2;
    if (area.officialPage!=null) return null;
    final name=label.trim().toLowerCase();
    if (name.length<2 || name.length>150 || _names.isEmpty) return null;
    if (_resolved.length>=_limit) _resolved.clear();
    return _resolved.putIfAbsent(name,()=>_borrow(name));
  }

  Uri? _borrow(String name) {
    if (_names[name] case final direct?) return direct;
    for (final entry in _themes.entries) {
      if (entry.value.contains(name) && _names.containsKey(entry.key)) return _names[entry.key];
    }
    // Prefer a unique nearest match. Ambiguous generic categories should
    // keep their initials rather than inherit a random illustration.
    var distance=151;
    Uri? best;
    for (final entry in _names.entries) {
      if (!name.contains(entry.key) && !entry.key.contains(name)) continue;
      final gap=(entry.key.length-name.length).abs();
      if (gap<distance) {
        best=entry.value;
        distance=gap;
      } else if (gap==distance && best!=entry.value) {
        best=null;
      }
    }
    if (distance<151) return best;
    for (final entry in _themes.entries) {
      if (_names.containsKey(entry.key) && entry.value.any(name.contains)) return _names[entry.key];
    }
    return null;
  }
}
