part of 'astra_providers.dart';

/// One scan for file, paste and subscription imports. A malformed stanza
/// cannot supply a display name, headers or guide id to its neighbour.
final class _StationPlaylist {
  _StationPlaylist(this.playlist,this.base);

  final String playlist;
  final Uri? base;
  final _channels=<Room>[];
  final _content=<String>{},_keys=<String>{};
  final _options=<String,String>{};
  Map<String,String> _header=const {},_entry=const {};
  bool _waiting=false,_broken=false;
  int _skipped=0;
  bool _m3u=false,_txt=false;
  String get format=>_m3u?'m3u':_txt?'txt':'';
  String _label='',_group='',_genre='';

  static final _listTag=RegExp(r'^#EXTM3U(?:\s|$)',caseSensitive:false);
  static final _attribute=RegExp(r'(?:^|\s)([\w-]+)\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\s,"\x27]*))');
  static final _multi=RegExp(r'#(?=\s*(?:'+Station.mediaSchemes.join('|')+r')://)',caseSensitive:false);
  static final _srtId=RegExp(r'^\s*srt://[^#|]*[?&](?:srt_)?streamid=#!::',caseSensitive:false);
  static final _space=RegExp(r'[\x00-\x1f\x7f]');
  static final _percent=RegExp(r'%(?![A-Fa-f0-9]{2})');

  static Map<String,String> _fields(String raw) {
    final fields=<String,String>{};
    // Skip runs of unrelated text in one pass instead of backtracking at
    // every character of a long malformed header.
    for (final token in _attribute.allMatches(raw)) {
      fields[token[1]!.toLowerCase()]=(token[2]??token[3]??token[4]??'').trim();
    }
    return fields;
  }

  void _clear() {
    _waiting=_broken=false;
    _options.clear();
    _entry=const {};
    _label='';
  }

  void _metadata(String text) {
    if (_waiting) {
      _skipped++;
      _clear();
    }
    _waiting=true;
    // Stop at the first unquoted comma. The label can itself have commas,
    // apostrophes, or something that looks like a second tvg-id.
    int? quote;
    var split=-1;
    for (int i=0;i<text.length;i++) {
      final c=text.codeUnitAt(i);
      if (quote!=null) {
        if (quote==c) quote=null;
      } else if (c==34 || c==39) {
        quote=c;
      } else if (c==44) {
        split=i;
        break;
      }
    }
    if (quote!=null) {_broken=true;return;}
    _entry=_fields(split<0?text:text.substring(0,split));
    if (_entry.containsKey('group-title')) _group='';
    _label=split<0?'':text.substring(split+1).trim();
    if (_label.isEmpty) _label=_entry['tvg-name']??'';
    if (_label.isEmpty) _broken=true;
  }

  static Map<String,String> _queryFields(String value) {
    if (value.isEmpty || value.length>8192 || _percent.hasMatch(value)) {
      throw const FormatException('频道选项格式有误');
    }
    final result=<String,String>{};
    for (final pair in value.split('&')) {
      if (pair.isEmpty) continue;
      final pos=pair.indexOf('=');
      if (pos<=0) throw const FormatException('频道选项格式有误');
      final field=Uri.decodeQueryComponent(pair.substring(0,pos)).trim().toLowerCase();
      final key=field.startsWith('!')?field.substring(1):field;
      if (const {'user-agent','referer','referrer','origin','http-user-agent',
          'http-referer','http-referrer','http-origin'}.contains(key)) {
        result.addAll(Station.cleanHeaders({key:Uri.decodeQueryComponent(pair.substring(pos+1))}));
      }
    }
    return result;
  }

  void _directive(String key,String text) {
    // Retain only the same public display and media fields as Station.read.
    // Options can precede EXTINF or appear between it and the media line.
    if (text.length>8192) throw const FormatException();
    if (key=='#EXTHTTP') {
      final fields=jsonDecode(text);
      if (fields is! Map || fields.values.any((v)=>v is! String)) throw const FormatException();
      _options.addAll(Station.cleanHeaders(fields));
      return;
    }
    final pos=text.indexOf('=');
    if (pos<1) return;
    final field=text.substring(0,pos).trim().toLowerCase(),value=text.substring(pos+1).trim();
    if (key=='#KODIPROP') {
      if (field=='inputstream.adaptive.stream_headers' || field=='inputstream.adaptive.manifest_headers') {
        _options.addAll(_queryFields(value));
      }
    } else {
      _options.addAll(Station.cleanHeaders({field:value}));
    }
  }

  static final _vodGroup = RegExp(r'\b(?:vod|movies?)\b', caseSensitive: false);
  static final _seriesGroup = RegExp(r'\bseries\b', caseSensitive: false);

  // A nested address in a live URL's query is not the channel's media path.
  static String _streamType(String group, Uri uri) {
    final path = uri.path.toLowerCase();
    if (path.contains('/movie/')) return 'vod';
    if (path.contains('/series/')) return 'series';
    if (_vodGroup.hasMatch(group)) return 'vod';
    if (_seriesGroup.hasMatch(group)) return 'series';
    return 'live';
  }

  // Resolve aliases at each level before falling back to the playlist.
  // Empty placeholders and invalid numbers inherit defaults. Zero is explicit.
  Json _replayOptions() {
    String? text(Map<String, String> fields, String key) {
      final value = fields[key];
      return value == null || value.isEmpty ? null : value;
    }
    double? number(Map<String, String> fields, String key) {
      final value = fields[key];
      if (value == null || value.isEmpty) return null;
      final n = double.tryParse(value);
      return n != null && n.isFinite ? n : null;
    }
    String? mode(Map<String, String> fields) =>
        text(fields, 'catchup') ?? text(fields, 'catchup-type');
    double? window(Map<String, String> fields) =>
        number(fields, 'timeshift') ?? number(fields, 'tvg-rec');

    final legacy = window(_entry) ?? window(_header);
    final days = number(_entry, 'catchup-days') ?? number(_header, 'catchup-days') ?? legacy;
    final source = text(_entry, 'catchup-source') ?? text(_header, 'catchup-source');
    final fallback = (legacy ?? 0) > 0 ? 'shift' : source != null ? 'default' : '';
    return {
      'mode': days == 0 ? 'disabled' : mode(_entry) ?? mode(_header) ?? fallback,
      'template': source,
      'days': days,
      'adjust': number(_entry, 'catchup-correction') ?? number(_header, 'catchup-correction'),
    };
  }

  bool _line(String url,String label,String category,{String alias='',bool absolute=false}) {
    final cut=url.indexOf('|');
    final raw=(cut<0?url:url.substring(0,cut)).trim();
    if (raw.isEmpty || raw.length>16384 || _space.hasMatch(raw) || label.length>512 ||
        _space.hasMatch(label)) return false;
    final ref=Uri.tryParse(raw);
    if (ref==null || absolute && !ref.hasScheme) return false;
    final origin=base;
    final link=origin==null?ref:origin.resolveUri(ref);
    if (!PlaylistSource._validChannel(link)) return false;
    final name=label.isEmpty?link.host:label;
    final epg=_entry['tvg-id']??'';
    final headers={
      ...Station.cleanHeaders(_header),...Station.cleanHeaders(_entry),..._options,
      if (cut>=0) ..._queryFields(url.substring(cut+1)),
    };
    final station=Station.read({
      ..._replayOptions(),
      if (_waiting) 'type':_streamType(category,link),
      'number':_entry['tvg-chno'],'alias':_entry['tvg-name']??alias,
      'headers':{for(final key in const ['Referer','Origin','User-Agent']) if (headers.containsKey(key)) key:headers[key]},
    });
    final icon=(_entry['tvg-logo']??'').trim();
    Uri? logo=icon.isEmpty || icon.length>4096?null:Uri.tryParse(icon);
    if (logo!=null && !logo.hasScheme) logo=origin?.resolveUri(logo);
    if (logo!=null && (logo.host.isEmpty || logo.userInfo.isNotEmpty ||
        !const {'http','https'}.contains(logo.scheme))) logo=null;
    final address=_identity(jsonEncode([playlist,epg,name,link.toString()]));
    final signature=_identity(jsonEncode([address,category,logo?.toString(),station.data]));
    if (!_content.add(signature)) return true;
    // Older imports used the address key. Distinct groups/options at the same
    // URL get their own identity instead of overwriting the first station.
    final id=_keys.add(address)?address:signature;
    _channels.add(Room(RoomId('iptv',id),name:name,title:category,group:category,
        programmeId:epg,station:station,playlist:playlist,link:link,avatar:logo,status:Broadcast.live));
    return true;
  }

  void _readMedia(String text) {
    if (_broken) {_skipped++;return;}
    if (_waiting) {
      if (!_line(text,_label,_entry['group-title']??(_group.isNotEmpty?_group:_header['group-title']??''))) _skipped++;
      return;
    }
    final comma=text.indexOf(',');
    if (comma<1 || text.substring(0,comma).contains('://') || text.startsWith('/')) {
      if (!_line(text,'',_group,absolute:true)) _skipped++;
      return;
    }
    final name=text.substring(0,comma).trim();
    if (name.isEmpty || name.startsWith('—') || name.startsWith('[')) return;
    _txt=true;
    final value=text.substring(comma+1).trim();
    if (value.toLowerCase()=='#genre#') {
      if (!name.contains('更新日期') && !name.contains('更新时间') && !name.contains('提示')) _genre=name;
      return;
    }
    final urls=value.split(_multi);
    final multi=urls.length>1;
    var number=1;
    for (final item in urls) {
      // The literal #!:: in an SRT stream id belongs to this route. A
      // subsequent #bad still cannot become a fragment on the player URL.
      final cut=multi?item.indexOf('#',_srtId.firstMatch(item)?.end??0):-1;
      final address=cut<0?item:item.substring(0,cut);
      try {
        if (_line(address,multi?'$name (线路$number)':name,_genre,
            alias:multi?name:'',absolute:multi)) {
          number++;
        } else {
          _skipped++;
        }
      } on FormatException {
        _skipped++;
      } on ArgumentError {
        _skipped++;
      }
    }
  }

  ({List<Room> rooms,int skipped}) read(String raw) {
    if (raw.length>16*1024*1024) throw const FormatException('播放列表超过 16 MB');
    for (final row in LineSplitter.split(raw,raw.startsWith('\ufeff')?1:0)) {
      final line=row.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        final separator=line.indexOf(':');
        final tag=(separator<0?line:line.substring(0,separator)).toUpperCase();
        if (_listTag.hasMatch(line)) {
          _m3u=true;
          _header=_fields(line);
        } else if (tag=='#EXT-X-TARGETDURATION' || tag=='#EXT-X-STREAM-INF') {
          throw const FormatException('这是单个节目的播放地址，请在搜索栏中打开');
        } else if (separator>0 && tag=='#EXTINF') {
          _m3u=true;
          _metadata(line.substring(separator+1));
        } else if (separator>0 && tag=='#EXTGRP') {
          _group=line.substring(separator+1).trim();
        } else if (separator>0 && const {'#EXTVLCOPT','#EXTHTTP','#KODIPROP'}.contains(tag)) {
          try {
            _directive(tag,line.substring(separator+1).trim());
          } on FormatException {
            _broken=true;
          } on ArgumentError {
            _broken=true;
          }
        }
        continue;
      }
      try {
        _readMedia(line);
      } on FormatException {
        _skipped++;
      } on ArgumentError {
        _skipped++;
      } finally {
        _clear();
      }
      if (_channels.length>50000) throw const FormatException('频道数量过多');
    }
    if (_waiting) throw const FormatException('播放列表末尾缺少频道地址，原列表已保留');
    if (_channels.isEmpty) throw const FormatException('没有找到可播放频道');
    return (rooms:_channels,skipped:_skipped);
  }
}
