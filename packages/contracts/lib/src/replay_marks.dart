part of '../astra_contracts.dart';

/// Local progress uses public recording and part numbers only. SOOP
/// identifies a file by file_order and Bilibili identifies a part by CID.
final class ReplayParts {
  const ReplayParts._(this.root,this.number);
  final String root,number;
  static const maxPosition=31536000000;
  static const douyuEpoch='media.replay.douyu.reset';
  static final _soop=RegExp(r'^soop:([1-9][0-9]{0,18})(?:~f([1-9][0-9]{0,5}))?$');
  static final _bili=RegExp(r'^bilibili:(BV[0-9A-Za-z]{10})(?:~p[1-9][0-9]{0,4})?(?:~s[1-9][0-9]{0,3})?$');
  static final _number=RegExp(r'^[1-9][0-9]{0,19}$');

  static ReplayParts? of(RoomId id) {
    if (id.source!='replay') return null;
    final file=_soop.firstMatch(id.value);
    if (file!=null) {
      final part=file[2]??'';
      if (part.isNotEmpty && int.parse(part)>100000) return null;
      return ReplayParts._('soop:'+file[1]!,part);
    }
    final video=_bili.firstMatch(id.value);
    return video==null?null:ReplayParts._('bilibili:'+video[1]!,'');
  }

  bool get soop=>root.startsWith('soop:');
  String get recording=>root.substring(root.indexOf(':')+1);
  String get recentKey=>'resume.replay:'+root+'~last';
  bool valid(String part)=>_number.hasMatch(part) &&
      (!soop || part.length<=6 && int.parse(part)<=100000);
  String positionKey(String part) {
    if (!valid(part)) throw const FormatException('回放分段编号无效');
    return 'resume.replay:'+root+(soop?'~f':'~c')+part;
  }

  static int? milliseconds(Object? raw)=>
      raw is int && raw>=0 && raw<=maxPosition?raw:null;
  int? at(Library store,String part)=>valid(part)?
      milliseconds(store.preference(positionKey(part))):null;
  ({String part,int ms})? recentPosition(Library store) {
    final key=store.preference(recentKey);
    if (key is! String || !valid(key)) return null;
    final position=at(store,key);
    return position==null?null:(part:key,ms:position);
  }
  String? recent(Library store)=>recentPosition(store)?.part;
}
