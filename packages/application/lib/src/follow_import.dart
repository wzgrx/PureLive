import 'dart:convert';
import 'dart:isolate';

import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show Catalog;

typedef _Candidate=({String site,String room,String text,String user,String broadcast,String name,String title});
typedef SkippedFollow=({int position,String reason,RoomId? id});
typedef ImportProgress=({int seen,int total,int failed,int existing,int duplicate});

String _portableLabel(String value,int limit) {
  if (RegExp(r'(?:[a-z][a-z0-9+.-]*://|(?:cookie|authorization|password|token)\s*[:=])',
      caseSensitive:false).hasMatch(value)) return '';
  return String.fromCharCodes(value.runes.take(limit))
      .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),' ').trim();
}

bool _portableId(RoomId id)=>RelatedChange.supports(id) &&
    !RegExp(r'^(?:token|access_token|refresh_token|cookie|authorization|password):',
        caseSensitive:false).hasMatch(id.value) &&
    (id.source!='xiaohongshu' || RedLiveLink.valid(id.value));

/// Extract only channel references. Never treat a backup's arbitrary fields,
/// paths, tokens or nested headers as a playback instruction.
List<_Candidate> _extract(String input) {
  if (input.length>4194304 || utf8.encode(input).length>4194304) throw const FormatException('文件过大');
  final rows=<_Candidate>[];
  int objects=0;
  void add(String text,{String site='',String room='',String user='',String broadcast='',
      String name='',String title=''}) {
    if (rows.length>=5000) throw const FormatException('一次最多导入 5000 项');
    // Retain an invalid row's position instead of shifting all later errors.
    if (site.length>60 || room.length>256) { site='';room='';text=''; }
    rows.add((site:site,room:room,text:text.length>8192?'':text,user:RedLiveLink.presenter(user),
        name:_portableLabel(name,96),title:_portableLabel(title,160),
        broadcast:RedLiveLink.valid(broadcast)?broadcast:''));
  }
  void read(Object? node,int depth) {
    if (++objects>40000 || depth>24) throw const FormatException('记录过多或嵌套过深');
    if (node is List) {
      for (final item in node) {read(item,depth+1);}
    } else if (node is Map) {
      final normalized=<String,Object?>{for(final entry in node.entries)
        entry.key.toString().toLowerCase().replaceAll('_',''):entry.value};
      if (depth==0 && normalized.containsKey('backupversion')) {
        final version=normalized['backupversion'];
        if (version is! int || version<1 || version>4) throw const FormatException('备份版本不支持');
      }
      // Native backups can contain other lists and arbitrary URLs. Only
      // descend into the declared follow list, even if it is empty.
      for (final field in const ['followusers','favorite','favoriterooms']) {
        if (!normalized.containsKey(field)) continue;
        Object? value=normalized[field];
        if (value is String && (value.trimLeft().startsWith('[') ||
            value.trimLeft().startsWith('{'))) value=jsonDecode(value);
        if (field=='favorite' && value is! Map && value is! List) continue;
        // Older collection exports wrapped the serialized rows in {list: ...}.
        if (field!='favorite' && value is Map) value=value['list'];
        if (value is! List && !(field=='favorite' && value is Map)) {
          throw const FormatException('关注列表格式错误');
        }
        read(value,depth+1);
        return;
      }
      if (normalized.containsKey('backupversion')) throw const FormatException('关注列表格式错误');
      String take(List<String> keys) {
        for(final key in keys) {
          final value=normalized[key];
          if ((value is String || value is int) && value.toString().trim().isNotEmpty) {
            return value.toString().trim();
          }
        }
        return '';
      }
      var site=take(['platform','site','siteid','platformid','platformname','source','liveplatform']);
      final url=take(['livepage','roomurl','shareurl','link','weburl',if (depth>0 || site.isNotEmpty)'url']);
      var room=take(['roomid','rid','roomnumber','roomno','channelid']);
      if (room.isEmpty) {
        final key=take(['roomkey']);
        final colon=key.indexOf(':');
        if (colon>0 && (site.isEmpty || site.toLowerCase()==key.substring(0,colon).toLowerCase())) {
          site=key.substring(0,colon);
          room=key.substring(colon+1);
        } else {
          room=key.isNotEmpty?key:site.isNotEmpty && url.isEmpty &&
              !normalized.containsKey('livetype')?take(['id']):'';
        }
      }
      if (url.isNotEmpty || room.isNotEmpty) {
        // Keep typed references separate from arbitrary pasted links.
        add(url,site:site,room:room,user:take(['userid','uid']),broadcast:take(['broadcastid']),
            name:take(['nick','username','nicheng']),title:take(['title','roomtitle','livecontent']));
      } else {
        final before=rows.length;
        const collections=['data','rooms','favorites','favourites','follow','follows',
            'following','list','sites','items','channels','subscriptions','collection','anchors','roomlist'];
        for (final key in collections) {
          if (normalized.containsKey(key)) read(normalized[key],depth+1);
        }
        if (depth==0 && !collections.any(normalized.containsKey)) {
          throw const FormatException('关注列表格式错误');
        }
        if (depth>0 && rows.length==before) add('');
      }
    } else if (node is String) {
      final text=node.trim();
      if (text.startsWith('{') && text.endsWith('}')) {
        Object? row;
        try {row=jsonDecode(text);} on FormatException {add('');return;}
        read(row,depth+1);
      } else {add(text);}
    } else if (depth>0) { add(''); }
  }

  final text=input.replaceFirst('\ufeff','').trim();
  if (text.startsWith('[') || text.startsWith('{')) {
    Object? document;
    try {
      document=jsonDecode(text);
    } on FormatException {
      // A platform share can start with [直播分享] or {推荐}. Never
      // reinterpret malformed backup fields as free-form links.
      if (!RegExp(r'^(?:\[[^\[\]{}":,\\\r\n]{1,80}\]|\{[^\[\]{}":,\\\r\n]{1,80}\})\s*https?://',
          caseSensitive:false).hasMatch(text)) rethrow;
    }
    if (document!=null) {
      read(document,0);
      return rows;
    }
  }
  for (final row in const LineSplitter().convert(text)) {
    if (row.trim().isEmpty) continue;
    if (!row.contains('/')) {
      for(final item in row.split(RegExp(r'[,，;\s；]+'))) {
        if (item.isNotEmpty) add(item);
      }
    } else {
      // Split adjacent share URLs without cutting punctuation stored
      // inside a single link or a prose caption.
      add(row.replaceAll(RegExp(r'[,;](?=https?://)',caseSensitive:false),' '));
    }
  }
  return rows;
}

Future<List<_Candidate>> _candidates(String input)=>Isolate.run(()=>_extract(input));

final class FollowImport {
  /// Export portable, explicit values only. Don't include area subscriptions,
  /// login state, playback URLs, labels, notes or other backup sections.
  static Future<String> exportSelection(Iterable<Room> selected) async {
    final identities=<RoomId>{};
    final rows=<Json>[];
    for(final room in selected) {
      if (!_portableId(room.id)) throw const FormatException('所选房间没有可导出的标识');
      if (!identities.add(room.id)) continue;
      rows.add({
        'platform':room.id.source,'roomId':room.id.value,
        'nick':_portableLabel(room.name,96),'title':_portableLabel(room.title,160),
        ...RedLiveLink.reference(room),
      });
    }
    if(rows.isEmpty) throw const FormatException('所选房间没有可导出的标识');
    if(rows.length>5000) throw const FormatException('每次最多导出 5,000 间，请分批导出');
    return Isolate.run(()=>_followDocument(rows));
  }

  FollowImport(this.catalog,this.library,this.links);
  final Catalog catalog;
  final Library library;
  final Iterable<Uri> Function(String) links;
  static const positionStride=5000;
  static bool exportable(RoomId id)=>_portableId(id);
  int _serial=0,_total=0;
  List<SkippedFollow> skippedRows=const [];
  ImportProgress? progress;
  Map<int,Room> _resolved=const {};
  Map<int,_Candidate> _unassigned=const {};
  List<SkippedFollow> _errors=const [];
  String? needsPlatform(int position)=>_unassigned[position]?.room;
  void cancel()=>_serial++;

  // Re-evaluate a completed preview locally. A newly selected platform can
  // turn an earlier unassigned item into the first occurrence of a room.
  List<Room> review() {
    final rows=<Room>[];
    final skipped=<SkippedFollow>[..._errors,for(final entry in _unassigned.entries)
      if (!_resolved.containsKey(entry.key))
        (position:entry.key,reason:'请检查房号或指定正确平台',id:null)];
    final saved=library.favorites;
    final existing=saved.map((r)=>r.id).toSet();
    final red=RedFollowIndex(saved),chosen=RedFollowIndex(const []);
    final seen=<RoomId>{};
    var duplicates=0,known=0;
    for (final pos in _resolved.keys.toList()..sort()) {
      final room=_resolved[pos]!;
      final id=FollowIdentity.followKey(library,room);
      if (!seen.add(id) || chosen.contains(room)) {
        skipped.add((position:pos,reason:'重复房间',id:id));
        duplicates++;
      } else if (existing.contains(id) || red.contains(room)) {
        skipped.add((position:pos,reason:'已关注',id:id));
        known++;
      } else {
        final target=FollowIdentity.target(library,room,id);
        if (target==null) {
          skipped.add((position:pos,reason:'来源不匹配',id:id));
          continue;
        }
        rows.add(target);
        chosen.add(target);
      }
    }
    skipped.sort((a,b)=>a.position.compareTo(b.position));
    skippedRows=List.unmodifiable(skipped);
    progress=(seen:_total,total:_total,failed:skipped.length-known-duplicates,existing:known,duplicate:duplicates);
    return rows;
  }

  static Room? _reference(Source platform,String raw,_Candidate row) {
    if (raw.isEmpty) return null;
    final id=RoomId(platform.id,raw);
    if (!_portableId(id)) return null;
    final user=platform.id=='xiaohongshu' && row.room==raw?row.user:'';
    return Room(id,name:row.name.isEmpty?raw:row.name,title:row.title,userId:user,
        broadcastId:RedLiveLink.candidate(id,user,row.broadcast));
  }

  List<Room>? confirmPlatform(int position,String source) {
    final row=_unassigned[position];
    final provider=catalog.all.where((p)=>p.id==source && p is StatusSource).firstOrNull;
    if (row==null || provider==null) return null;
    final room=_reference(provider,row.room,row);
    if (room==null) return null;
    // Keep the original ID so a duplicate after confirmation can be
    // assigned to a different platform without reparsing the entire file.
    _resolved[position]=room;
    return review();
  }

  Future<List<Room>> preview(String input,{String? site,String prefix='',
      required void Function(ImportProgress) update}) async {
    final serial=++_serial;
    void check() {
      if (serial!=_serial) throw const Failure(Problem.cancelled,'已取消，本次未写入关注');
    }
    final rows=await _candidates(input);
    check();
    final names=<String,Source>{};
    for(final provider in catalog.all) {
      if (provider is! StatusSource || const ['replay','iptv','direct'].contains(provider.id)) continue;
      names[provider.id.toLowerCase()]=provider;
      names[provider.title.toLowerCase()]=provider;
    }
    const aliases={'b站':'bilibili','bili':'bilibili','哔哩哔哩直播':'bilibili',
      '斗鱼直播':'douyu','虎牙直播':'huya','抖音直播':'douyin','快手直播':'kuaishou','小红书直播':'xiaohongshu'};
    Source? byName(String label) {
      final key=label.trim().toLowerCase();
      return names[aliases[key]??key];
    }
    var base=prefix.trim();
    if (base.isNotEmpty) {
      final uri=Uri.tryParse(base);
      if (uri==null || !const {'http','https'}.contains(uri.scheme) || uri.host.isEmpty ||
          uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment || base.length>2048 ||
          base.contains('\\') || RegExp(r'\s').hasMatch(base)) {
        throw const Failure(Problem.malformed,'请检查直播间链接前缀');
      }
      if (uri.path.isEmpty) base+='/';
    }

    // Count expanded links before any platform request. A line containing
    // several shares must neither silently lose its tail nor bypass the cap.
    final work=<({int position,_Candidate row,Room? code,Uri? url})>[];
    for(final (index,row) in rows.indexed) {
      var n=0;
      void add({Room? code,Uri? url}) {
        if (work.length>=5000) throw const FormatException('一次最多导入 5000 项');
        work.add((position:index*positionStride+n++,row:row,code:code,url:url));
      }
      // A typed room key in a backup wins over incidental page URLs.
      final typed=byName(row.site.isEmpty?site??'':row.site);
      if (row.room.isEmpty || typed==null) {
        for (final (_,room) in RoomShare.parse(row.text)) {add(code:room);}
        for (final url in links(row.text)) {add(url:url);}
      }
      if (n==0) add();
      if (index%128==127) {await Future<void>.delayed(Duration.zero);check();}
    }

    final resolved=<int,Room>{},unassigned=<int,_Candidate>{};
    final errors=<SkippedFollow>[];
    final denied=<String>{};
    final verified=<(RoomId,String,String),Future<Room>>{};
    final existing=library.favorites.map((r)=>r.id).toSet();
    int done=0;
    void skip(int pos,String reason,[RoomId? id]) {
      errors.add((position:pos,reason:reason,id:id));
    }
    void notify()=>update((seen:done,total:work.length,failed:errors.length+unassigned.length,
        existing:0,duplicate:0));
    notify();

    Future<void> locate(Uri url,int pos,Source? expected,{bool fromPrefix=false}) async {
      if (!const {'https','http'}.contains(url.scheme) || url.userInfo.isNotEmpty ||
          url.host.isEmpty || url.toString().length>8192) {
        skip(pos,'直播链接解析失败');return;
      }
      final input=url.toString();
      // Prefixes apply to real IDs only. An unsupported prefix cannot be
      // handed to the redirect service as though it were a pasted share.
      final direct=catalog.identify(input);
      if (fromPrefix && (direct==null || !names.containsKey(direct.id.source))) {
        skip(pos,'请检查直播间链接前缀');return;
      }
      if (expected!=null && direct!=null && direct.id.source!=expected.id) {
        skip(pos,'来源不匹配');return;
      }
      var active=true;
      Room? match;
      try {
        match=await catalog.locate(input,current:()=>active && serial==_serial)
            .timeout(const Duration(seconds:8));
        check();
      } catch (_) {
        check();skip(pos,'直播链接解析失败');return;
      } finally {active=false;}
      if (match==null || !names.containsKey(match.id.source)) {
        skip(pos,'未识别或暂不支持的平台');return;
      }
      if (expected!=null && match.id.source!=expected.id) {skip(pos,'来源不匹配');return;}
      final room=match;
      if (existing.contains(room.id)) {resolved[pos]=room;return;}
      if (denied.contains(room.id.source)) {skip(pos,'平台限制访问，稍后再试',room.id);return;}
      final provider=names[room.id.source]! as StatusSource;
      try {
        final key=(room.id,room.userId,room.broadcastId);
        final request=verified[key]??=provider.status(room).timeout(const Duration(seconds:8));
        final fresh=await request;
        check();
        if (fresh.id.source!=room.id.source) {skip(pos,'来源不匹配',room.id);return;}
        resolved[pos]=fresh;
      } on Failure catch(e) {
        check();
        if(e.kind==Problem.throttled) denied.add(room.id.source);
        skip(pos,switch(e.kind) {
          Problem.login=>'需要登录',Problem.throttled=>'平台限制访问',Problem.transport=>'网络连接失败',
          Problem.offline=>'直播间未开播',Problem.unsupported=>'来源暂不支持',
          _=>'平台未返回有效房间信息',
        },room.id);
      } catch (_) {check();skip(pos,'房间信息读取失败或超时',room.id);}
    }

    final entries=work.iterator;
    Future<void> process() async {
      while(entries.moveNext()) {
        check();
        final entry=entries.current;
        final pos=entry.position,row=entry.row,code=entry.code,url=entry.url;
        try {
          final declared=byName(row.site);
          if (code!=null) {
            if (!names.containsKey(code.id.source) || !_portableId(code.id)) {
              skip(pos,'未识别或暂不支持的平台');
            } else if (declared!=null && code.id.source!=declared.id) {
              skip(pos,'来源不匹配');
            } else {
              resolved[pos]=Room(code.id,name:_portableLabel(code.name,96),title:_portableLabel(code.title,160));
            }
          } else if (url!=null) {
            await locate(url,pos,declared);
          } else if (declared!=null && row.room.isNotEmpty) {
            // A native roomId is already scoped. A colon inside it belongs
            // to the ID, not to a second platform prefix.
            final room=_reference(declared,row.room,row);
            if (room==null) {skip(pos,'房间号无效');}
            else {resolved[pos]=room;}
          } else {
            final text=row.room.isEmpty?row.text:row.room;
            final token=RegExp(r'^([^:：]{1,60})[:：]([a-zA-Z0-9_@.-]+)$').firstMatch(text);
            final label=token==null?null:byName(token[1]!);
            final raw=token?[2]??text;
            final provider=declared??label??(row.site.isEmpty?byName(site??''):null);
            if (token!=null && (label==null || declared!=null && label.id!=declared.id) ||
                !RegExp(r'^[a-zA-Z0-9_@-][a-zA-Z0-9_@.-]{0,127}$').hasMatch(raw) ||
                const {'0','null','undefined','none','nan'}.contains(raw.toLowerCase())) {
              skip(pos,'请检查房号或指定正确平台');
            } else if (base.isNotEmpty && row.room.isEmpty && token==null) {
              await locate(Uri.parse(base+Uri.encodeComponent(raw)),pos,provider,fromPrefix:true);
            } else if (provider==null) {
              unassigned[pos]=(site:'',room:raw,text:'',user:'',broadcast:'',name:row.name,title:row.title);
            } else {
              final room=_reference(provider,raw,row);
              if (room==null) {skip(pos,'请检查房号或指定正确平台');}
              else {resolved[pos]=room;}
            }
          }
        } catch (_) {check();skip(pos,'内容格式有误');}
        check();
        done++;
        if (done%32==0 || done<4) {
          notify();
          await Future<void>.delayed(Duration.zero);
        }
      }
    }
    await Future.wait([process(),process(),process()]);
    check();
    _resolved=resolved;
    _unassigned=unassigned;
    _errors=errors;
    _total=work.length;
    final result=review();
    update(progress!);
    check();
    return result;
  }
}

String _followDocument(List<Json> rows) {
  final text=jsonEncode({
    'backupVersion':4,'backupScope':'favorites',
    'settingsIncluded':false,'sensitiveDataIncluded':false,
    'favorite':{'favoriteRooms':rows},
  });
  if(utf8.encode(text).length>4194304) throw const FormatException('导出文件超过 4 MiB，请分批选择');
  return text;
}
