import 'dart:convert';
import 'dart:isolate';

import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show Catalog;

typedef _Candidate=({String site,String room,String text});
typedef SkippedFollow=({int position,String reason,RoomId? id});
typedef ImportProgress=({int seen,int total,int failed,int existing,int duplicate});

/// Extract only channel references. Never treat a backup's arbitrary fields,
/// paths, tokens or nested headers as a playback instruction.
List<_Candidate> _extract(String input) {
  if (input.length>4194304) throw const FormatException('文件过大');
  final rows=<_Candidate>[];
  int objects=0;
  void add(String text,{String site='',String room=''}) {
    if (rows.length>=5000) throw const FormatException('一次最多导入 5000 项');
    if (text.length>8192 || site.length>60 || room.length>256) return;
    rows.add((site:site,room:room,text:text));
  }
  void read(Object? node,int depth) {
    if (++objects>40000 || depth>24) throw const FormatException('记录过多或嵌套过深');
    if (node is List) {
      for (final item in node) {read(item,depth+1);}
    } else if (node is Map) {
      final normalized=<String,Object?>{for(final entry in node.entries)
        entry.key.toString().toLowerCase().replaceAll('_',''):entry.value};
      String take(List<String> keys) {
        for(final key in keys) {
          final value=normalized[key];
          if ((value is String || value is int) && value.toString().trim().isNotEmpty) {
            return value.toString().trim();
          }
        }
        return '';
      }
      final site=take(['platform','site','siteid','platformid','platformname','source','liveplatform']);
      final room=take(['roomid','rid','roomnumber','roomno','channelid','roomkey',if(site.isNotEmpty)'id']);
      final url=take(['roomurl','shareurl','link','url','weburl']);
      if (url.isNotEmpty || room.isNotEmpty) {
        add(url,site:site,room:room);
      } else {
        for (final key in ['data','rooms','favorite','favorites','favourites','follow','follows','favoriterooms',
            'following','list','sites','items','channels','subscriptions','collection','anchors','roomlist']) {
          if (normalized.containsKey(key)) read(normalized[key],depth+1);
        }
      }
    } else if (node is String) {
      add(node.trim());
    }
  }

  final text=input.replaceFirst('\ufeff','').trim();
  if (text.startsWith('[') || text.startsWith('{')) {
    read(jsonDecode(text),0);
  } else {
    for (final row in const LineSplitter().convert(text)) {
      if (row.trim().isEmpty) continue;
      if (!row.contains('/') && !row.contains('.')) {
        for(final item in row.split(RegExp(r'[,，;\s；]+'))) {
          if (item.isNotEmpty) add(item);
        }
      } else {
        add(row);
      }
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
      if(!RelatedChange.supports(room.id) || !identities.add(room.id)) continue;
      final value=RelatedChange.record(room);
      rows.add({for(final key in ['platform','roomId','nick','title']) key:value[key]});
    }
    if(rows.isEmpty) throw const FormatException('所选房间没有可导出的标识');
    if(rows.length>5000) throw const FormatException('每次最多导出 5,000 间，请分批导出');
    return Isolate.run(()=>_followDocument(rows));
  }

  FollowImport(this.catalog,this.library,this.links);
  final Catalog catalog;
  final Library library;
  final Iterable<Uri> Function(String) links;
  int _serial=0;
  List<SkippedFollow> skippedRows=const [];
  void cancel()=>_serial++;

  Future<List<Room>> preview(String input,{String? site,required void Function(ImportProgress) update}) async {
    final serial=++_serial;
    skippedRows=const [];
    final ignored=<SkippedFollow>[];
    void skip(int pos,String reason,[RoomId? id]) {
      ignored.add((position:pos,reason:reason,id:id));
    }
    final rows=await _candidates(input);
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
    final seen=<RoomId>{},result=<RoomId,Room>{};
    final order=<RoomId,int>{};
    final existing=library.favorites.map((room)=>room.id).toSet();
    int done=0,failed=0,skipped=0,duplicates=0;
    final denied=<String>{};
    void check() {
      if (serial!=_serial) throw const Failure(Problem.cancelled,'已取消，本次未写入关注');
    }
    void notify()=>update((seen:done,total:rows.length,failed:failed,existing:skipped,duplicate:duplicates));
    notify();
    Future<void> accept(Room? room,int pos) async {
      check();
      if(room==null || !names.containsKey(room.id.source)) {
        skip(pos,'未识别或暂不支持的平台');failed++;return;
      }
      if(!seen.add(room.id)) {skip(pos,'重复房间',room.id);duplicates++;return;}
      if(existing.contains(room.id)) {skip(pos,'已关注',room.id);skipped++;return;}
      if(denied.contains(room.id.source)) {skip(pos,'平台限制访问，稍后再试',room.id);failed++;return;}
      final provider=names[room.id.source]! as StatusSource;
      try {
        final fresh=await provider.status(room).timeout(const Duration(seconds:8));
        check();
        if(fresh.id.source!=room.id.source) {skip(pos,'来源不匹配',room.id);failed++;return;}
        if(existing.contains(fresh.id)) {skip(pos,'已关注',fresh.id);skipped++;return;}
        if(result.containsKey(fresh.id)) {
          final first=order[fresh.id]!;
          skip(pos>first?pos:first,'解析后为同一房间',fresh.id);
          duplicates++;
          if(pos>=first) return;
        }
        order[fresh.id]=pos;
        result[fresh.id]=fresh;
      } on Failure catch(e) {
        check();
        if(e.kind==Problem.throttled) denied.add(room.id.source);
        skip(pos,switch(e.kind) {
          Problem.login=>'需要登录',Problem.throttled=>'平台限制访问',Problem.transport=>'网络连接失败',
          Problem.offline=>'直播间未开播',Problem.unsupported=>'来源暂不支持',
          _=>'平台未返回有效房间信息',
        },room.id);
        failed++;
      } catch (_) { check();skip(pos,'房间信息读取失败或超时',room.id);failed++; }
    }

    final entries=rows.indexed.iterator;
    Future<void> process() async {
      while(entries.moveNext()) {
        check();
        final row=entries.current.$2;
        var pos=entries.current.$1*16;
        try {
          final codes=RoomShare.parse(row.text).take(16).toList();
          final urls=links(row.text).take(16-codes.length).toList();
          if(codes.isNotEmpty || urls.isNotEmpty) {
            for(final pair in codes) {
              check();
              await accept(pair.$2,pos++);
            }
            for(final url in urls) {
              check();
              final current=pos++;
              try {
                final match=await catalog.locate(url.toString()).timeout(const Duration(seconds:8));
                await accept(match,current);
              } catch (_) { check(); skip(current,'直播链接解析失败');failed++; }
            }
          } else {
            String raw=row.room.isEmpty?row.text:row.room;
            final token=RegExp(r'^([^:：]{1,60})[:：]([a-zA-Z0-9_@.-]+)$').firstMatch(raw);
            final label=row.site.isNotEmpty?row.site:token?[1]??site??'';
            final provider=byName(label);
            raw=token?[2]??raw;
            if (provider==null || !RegExp(r'^[a-zA-Z0-9_@-][a-zA-Z0-9_@.-]{0,159}$').hasMatch(raw) ||
                token!=null && byName(token[1]!)!=provider) {
              skip(pos,'请检查房号或指定正确平台');
              failed++;
            } else {
              await accept(Room(RoomId(provider.id,raw),name:raw,title:provider.title),pos);
            }
          }
        } catch (_) { check();skip(pos,'内容格式有误');failed++; }
        check();
        done++;
        if (done%8==0 || done==rows.length || done<4) {
          notify();
          await Future<void>.delayed(Duration.zero);
        }
      }
    }
    await Future.wait([process(),process(),process()]);
    check();
    ignored.sort((a,b)=>a.position.compareTo(b.position));
    skippedRows=List.unmodifiable(ignored);
    return result.values.toList()..sort((a,b)=>order[a.id]!.compareTo(order[b.id]!));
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
