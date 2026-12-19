part of 'astra_providers.dart';

/// Douyu uses an absolute millisecond cursor, independent of quality and CDN.
/// Only the public video identifier is carried over from the playback page.
final class _DouyuComments implements CursorComments {
  const _DouyuComments(this.archive,this.video);
  final ReplayArchive archive;
  final String video;

  static int? _integer(Object? value) {
    if (value is int) return value;
    if (value is String && value.length<=18) return int.tryParse(value.trim(),radix:10);
    return null;
  }

  @override
  Future<CommentWindow> readFrom(int startMs) async {
    if (startMs<0 || !archive._valid('douyu',video)) {
      throw const Failure(Problem.malformed,'回放标识有误');
    }
    final raw=await archive.http.read(
      Uri.https('v.douyu.com','/wgapi/vod/center/getBarrageList',{
        'vid':video,'start_time':startMs.toString(),'end_time':'-1',
      }),
      headers:archive.headers('douyu'),maxBytes:4194304,
    );
    // Hashing a dense page competes with video rendering. Keep the
    // transport on its owner and send only public text and clock values.
    return _decodePage(raw,startMs,video);
  }

  static Future<CommentWindow> _decodePage(String raw,int startMs,String video) =>
      raw.length<16384?Future.sync(()=>_parsePage(raw,startMs,video)):
          Isolate.run(()=>_parsePage(raw,startMs,video));

  static CommentWindow _parsePage(String raw,int startMs,String video) {
    final body=jsonDecode(raw);
    if (body is! Json) throw const Failure(Problem.malformed,'当前时段弹幕读取失败');
    final code=_integer(body['error']??body['code']);
    if (const {-101,-401,401,403}.contains(code)) {
      throw const Failure(Problem.login,'平台要求登录后再查看');
    }
    if (const {-412,-352,412,429}.contains(code)) {
      throw const Failure(Problem.throttled,'请求受限，请稍后再试');
    }
    final data=body['data'];
    if (code!=0 || data is! Json) {
      throw const Failure(Problem.malformed,'当前时段弹幕读取失败');
    }
    if (_integer(data['forbidden_type']??0)!=0) {
      throw const Failure(Problem.unavailable,'平台暂未开放视频弹幕');
    }
    final list=data['list'];
    if (list is! List) throw const Failure(Problem.malformed,'当前时段弹幕读取失败');
    final rows=<VideoComment>[];
    final seen=<(int,String,String)>{};
    for (final item in list) {
      if (item is! Json) continue;
      final at=_integer(item['tl']);
      final content=item['ctt'];
      // The server cursor advances the request, not the playback clock.
      // A prefetched page may overlap the last window before it is shown.
      if (at==null || at<0 || content is! String) continue;
      final text=content.trim();
      if (text.isEmpty || text.length>8192) continue;
      final rgb=switch (_integer(item['ct'])) {
        1=>0xff0000, 2=>0x1e87f0, 3=>0x7ac84b,
        4=>0xff7f00, 5=>0x9b39f4, 6=>0xff69b4, _=>0xffffff,
      };
      // Some pages omit mid or reuse it for distinct messages.
      final rawId=item['mid'];
      final mid=rawId is String || rawId is int ? _str(rawId) : '';
      if (!seen.add((at,mid,text))) continue;
      final key=sha256.convert(utf8.encode(jsonEncode([video,at,mid,text]))).toString();
      rows.add((atMs:at,text:text,color:rgb,key:'dy.'+key));
      // Invalid and duplicate entries must not spend the queue's page budget.
      if (rows.length==1000) break;
    }
    final next=_integer(data['end_time']);
    final ordered=rows.indexed.toList()..sort((a,b) {
      final diff=a.$2.atMs.compareTo(b.$2.atMs);
      return diff==0?a.$1.compareTo(b.$1):diff;
    });
    return (rows:List<VideoComment>.unmodifiable(ordered.map((pair)=>pair.$2)),
        nextMs:next!=null && next>startMs?next:null);
  }
}
