import 'package:astra_contracts/astra_contracts.dart';

/// Changes stay in memory until the listener explicitly accepts the review.
final class SongMatch {
  SongMatch(this.song);
  final ExternalSong song;
  List<Room> options=const [];
  Room? chosen;
  bool lookedUp=false;
  bool automatic=false;
  String get label=>song.name+(song.artist.isEmpty?'':' · '+song.artist);

  static String _key(String raw)=>raw.toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}]+',unicode:true),'');
  static int _duration(String raw) {
    if (!RegExp(r'^\d{1,4}(:[0-5]\d){1,2}$').hasMatch(raw)) return 0;
    return raw.split(':').fold<int>(0,(t,v)=>60*t+int.parse(v));
  }

  void compare(List<ShelfEntry> results) {
    final title=_key(song.name),artist=_key(song.artist);
    final versions=RegExp(r'翻唱|现场|伴奏|演奏|混剪|cover|remix|live版',caseSensitive:false);
    final ranked=<({Room room,int score,bool certain})>[];
    for (final card in results) {
      final room=card.room;
      if (TrackId.parse(room)==null || title.isEmpty) continue;
      final key=_key(room.title);
      final titleHit=key.contains(title);
      final artistHit=artist.isNotEmpty && (key.contains(artist) || artist==_key(room.name));
      final duration=_duration(card.caption);
      final known=song.seconds>0 && duration>0;
      final diff=known?(duration-song.seconds).abs():0;
      final version=versions.hasMatch(room.title) && !versions.hasMatch(song.name);
      final score=(titleHit?80:0)+(artistHit?50:0)+(key==title?12:0)+
          (known && diff<=5?20:0)-(version?70:0)-diff.clamp(0,100).toInt();
      ranked.add((room:room,score:score,certain:titleHit && artistHit && !version &&
          (!known || diff<=12) && (title.length>1 || known && diff<=3)));
    }
    ranked.sort((a,b)=>b.score.compareTo(a.score));
    options=ranked.take(8).map((e)=>e.room).toList();
    automatic=ranked.isNotEmpty && ranked.first.certain &&
        (ranked.length==1 || ranked.first.score-ranked[1].score>=10);
    chosen=automatic?options.first:null;
    lookedUp=true;
  }
}

final class SongImportPlan {
  SongImportPlan(this.api,this.notify):_account=api.viewerGeneration;
  final OnDemandSource api;
  final int _account;
  final void Function() notify;
  final rows=<SongMatch>[];
  int _ticket=0;
  int cursor=0;
  bool running=false;
  String? message;
  bool get valid=>api.viewerGeneration==_account;
  List<Room> get chosen=>[for(final row in rows) if (row.chosen case final item?) item];

  Future<void> load(PlaylistRef ref,Uri endpoint) async {
    final ticket=++_ticket;
    running=true;
    message=null;
    try {
      final result=await api.readPlaylist(ref,endpoint);
      if (ticket!=_ticket) return;
      rows..clear()..addAll(result.take(1000).map(SongMatch.new));
      cursor=0;
    } catch (error) {
      if (ticket==_ticket) message=error is Failure?error.description:'歌单读取失败，请检查服务地址';
    } finally {
      if (ticket==_ticket) {
        running=false;
        notify();
      }
    }
  }

  Future<void> match({SongMatch? only,String? term}) async {
    if (running || !valid) return;
    final ticket=++_ticket;
    running=true;
    message=null;
    notify();
    try {
      while (cursor<rows.length || only!=null) {
        if (ticket!=_ticket || !valid) return;
        final row=only??rows[cursor];
        if (only==null && row.lookedUp) { cursor++; continue; }
        final word=term??(row.song.name+' '+row.song.artist).trim();
        if (word.isEmpty || word.length>200) {
          message='关键词为空或过长，请手动调整';
          return;
        }
        final result=await api.shelf(MediaSection.videos,argument:word);
        if (ticket!=_ticket || !valid) return;
        row.compare(result.items);
        if (only!=null) return;
        cursor++;
        notify();
        if (cursor<rows.length) await Future<void>.delayed(const Duration(milliseconds:900));
      }
    } catch (error) {
      if (ticket==_ticket) message=error is Failure?error.description:'歌曲匹配中断，已保留当前选择';
    } finally {
      if (ticket==_ticket) {
        running=false;
        notify();
      }
    }
  }

  void cancel() {
    _ticket++;
    running=false;
  }
}
