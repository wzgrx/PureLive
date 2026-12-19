part of '../astra_contracts.dart';

/// Language-independent ordering of user-facing names. This never changes
/// the label, a search token, the saved manual order or a provider ID.
abstract final class DisplayOrder {
  static final _wide=RegExp(r'[！-～]');
  static final _han=RegExp(r'[\u3400-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]',unicode:true);
  static final _decorations=RegExp(r'^[\s\p{P}\p{S}\p{Cf}\uFE0F]+',unicode:true);
  // The compact dictionary uses a single default reading. Resolve common
  // place and channel words without loading the large phrase dictionary
  // on the frame that opens a list. Never infer a reading from a surname.
  static const _phrases={
    '重庆':'chongqing','重慶':'chongqing','重新':'chongxin','重复':'chongfu','重複':'chongfu',
    '重播':'chongbo','重逢':'chongfeng','厦门':'xiamen','廈門':'xiamen',
    '长沙':'changsha','長沙':'changsha','长安':'changan','長安':'changan',
    '长春':'changchun','長春':'changchun','长江':'changjiang','長江':'changjiang',
    '长城':'changcheng','長城':'changcheng','长歌':'changge','長歌':'changge',
    '队长':'duizhang','隊長':'duizhang','团长':'tuanzhang','團長':'tuanzhang',
    '音乐':'yinyue','音樂':'yinyue','乐队':'yuedui','樂隊':'yuedui',
    '乐器':'yueqi','樂器':'yueqi','乐团':'yuetuan','樂團':'yuetuan',
    '银行':'yinhang','銀行':'yinhang','行业':'hangye','行業':'hangye',
    '旅行':'lvxing','行走':'xingzou','直播':'zhibo',
  };
  static final _words=RegExp(_phrases.keys.join('|'));

  static String? key(String? label) {
    if (label==null) return null;
    var text=label.trim().toLowerCase();
    if (text.isEmpty) return null;
    if (_wide.hasMatch(text)) {
      text=text.replaceAllMapped(_wide,(m)=>String.fromCharCode(m[0]!.codeUnitAt(0)-0xfee0)).toLowerCase();
    }
    // Retain symbol-only names as valid labels. Leading badges on a name
    // should not pull all emoji-prefixed streamers into a separate group.
    final bare=text.replaceFirst(_decorations,'');
    if (bare.isNotEmpty) text=bare;
    if (!_han.hasMatch(text)) return text;
    final words=text.replaceAllMapped(_words,(m)=>_phrases[m[0]]!);
    return getPinyin(words,withTone:false,separator:'').replaceAll('ü','v').toLowerCase();
  }

  static int compare(String? a,String? b,{bool descending=false}) {
    if (a==null) return b==null?0:1;
    if (b==null) return -1;
    return descending?b.compareTo(a):a.compareTo(b);
  }

  /// Compute one key per item, not per comparison. Equal readings keep
  /// their input order in both directions, including on appended pages.
  static List<T> sorted<T>(Iterable<T> input,String? Function(T) name,{bool descending=false}) {
    final rows=[for (final (index,item) in input.indexed) (index,item,key(name(item)))];
    rows.sort((left,right) {
      final order=compare(left.$3,right.$3,descending:descending);
      return order==0?left.$1.compareTo(right.$1):order;
    });
    return [for (final row in rows) row.$2];
  }

  static List<String> labels(Iterable<String> input)=>sorted<String>(input,(label)=>label);
}
