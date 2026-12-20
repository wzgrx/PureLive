import 'dart:math' as math;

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

  bool skipped=false;
  String? lastSearch;

  // The search API limits UTF-16 code units. Keep part of both fields and
  // never truncate inside a surrogate pair, even for long multi-artist titles.
  String get keyword {
    String cut(String text,int units) {
      if (text.length<=units) return text;
      final end=text.codeUnitAt(units-1);
      return text.substring(0,end>=0xd800 && end<=0xdbff?units-1:units).trimRight();
    }
    final artist=song.artist.trim(),name=song.name.trim();
    if (artist.isEmpty) return cut(name,200);
    final title=cut(name,197-math.min(artist.length,80));
    return title+' - '+cut(artist,197-title.length);
  }

  static final _words=RegExp(r'[\u3400-\u9fff]|(?:(?![\u3400-\u9fff])[\p{L}\p{N}])+',unicode:true);
  static String _phrase(String raw)=>_words.allMatches(raw.toLowerCase()).map((m)=>m[0]!).join(' ');
  static final _versions=RegExp(r'翻唱|现场|伴奏|演奏|混剪|伴唱|串烧|\b(?:cover|remix|live|karaoke)\b',caseSensitive:false);
  static const _excluded={'音mad','音乐现场','翻唱','学科科普','运动综合'};
  static const _preferred={'mv','音乐综合','电台'};

  static int _duration(String raw) {
    if (!RegExp(r'^\d{1,4}(:[0-5]\d){1,2}$').hasMatch(raw)) return 0;
    return raw.split(':').fold<int>(0,(t,v)=>60*t+int.parse(v));
  }

  void compare(List<ShelfEntry> results,{String? manual}) {
    final title=_phrase(song.name),artist=_phrase(song.artist);
    final words={...title.split(' '),...artist.split(' ')}..remove('');
    final compact=title.replaceAll(' ','');
    final runs=RegExp(r'(?=([\u3400-\u9fff]{4}))').allMatches(compact).map((m)=>m[1]!).toSet();
    final variants=_versions.allMatches(song.name.toLowerCase()).map((m)=>m[0]!).toSet();
    final ranked=<({Room room,int score,int order,bool certain})>[];
    final seen=<String>{};
    for (final card in results) {
      final room=card.room;
      if (TrackId.parse(room)==null || !seen.add(room.id.value)) continue;
      final category=card.categoryName.trim().toLowerCase();
      final text=_phrase(room.title);
      bool has(String token)=>token.isNotEmpty && (' '+text+' ').contains(' '+token+' ');
      final titleHit=has(title);
      final artistHit=has(artist) || artist.isNotEmpty && _phrase(room.name)==artist;
      final both=titleHit && artistHit;
      final duration=card.durationSeconds>0?card.durationSeconds:_duration(card.caption);
      final known=song.seconds>0 && duration>0;
      final diff=known?(duration-song.seconds).abs():0;
      final variant=_versions.allMatches(room.title.toLowerCase()).any((m)=>!variants.contains(m[0]));
      final excluded=_excluded.contains(category);
      final joined=text.replaceAll(' ','');
      final partial=text.split(' ').any((word)=>word.length>1 && words.contains(word));
      final base=both?100000:titleHit || artistHit?10:partial?5:runs.any((run)=>joined.contains(run))?0:-1;
      // A deliberate custom search may name a cover or a completely different
      // spelling. Keep server order there and require an explicit selection.
      if (manual==null && (excluded || base<0 || !both && diff>20)) continue;
      final popularity=card.views>0?(5*math.log(card.views)/math.ln10).round():0;
      final score=base+(_preferred.contains(category)?1000:0)+popularity-diff-(variant?2000:0);
      ranked.add((room:room,score:score,order:ranked.length,certain:both && !variant && !excluded &&
          (!known || diff<=12) && (compact.runes.length>1 || known && diff<=3)));
    }
    if (manual==null) {
      ranked.sort((a,b)=>a.score==b.score?a.order.compareTo(b.order):b.score.compareTo(a.score));
      automatic=ranked.isNotEmpty && ranked.first.certain &&
          (ranked.length==1 || ranked.first.score-ranked[1].score>=10);
      chosen=automatic?ranked.first.room:null;
    }
    options=ranked.take(8).map((e)=>e.room).toList();
    if (chosen case final previous?) {
      if (!options.any((item)=>item.id==previous.id)) options.add(previous);
    }
    lastSearch=manual;
    lookedUp=true;
  }
}

final class SongImportPlan {
  SongImportPlan(this.api,this.notify,{this.available}):_account=api.viewerGeneration;
  final bool Function()? available;
  final _clock=Stopwatch()..start();
  int _nextSearch=0;
  final OnDemandSource api;
  final int _account;
  final void Function() notify;
  final rows=<SongMatch>[];
  int _ticket=0;
  int cursor=0;
  bool running=false;
  String? message;
  bool get valid=>api.viewerGeneration==_account && (available?.call()??true);
  int get checked=>rows.where((row)=>row.lookedUp).length;
  void _advance() {
    while (cursor<rows.length && rows[cursor].lookedUp) { cursor++; }
  }

  void select(SongMatch row,Room? choice) {
    if (running || !valid || !rows.contains(row)) return;
    row.lookedUp=true;
    row.skipped=choice==null;
    row.automatic=false;
    row.chosen=choice;
    message=null;
    _advance();
    notify();
  }

  List<Room> get chosen=>[for(final row in rows) if (row.chosen case final item?) item];

  Future<void> load(PlaylistRef ref,Uri endpoint) async {
    if (running || !valid) return;
    final ticket=++_ticket;
    running=true;
    message=null;
    try {
      final result=await api.readPlaylist(ref,endpoint);
      if (ticket!=_ticket || !valid) return;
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

  /// False means the dialog lost ownership or was paused during lookup.
  /// A failed request leaves the row editable and the batch resumable.
  Future<bool> match({SongMatch? only,String? term}) async {
    if (running || !valid) return false;
    final ticket=++_ticket;
    bool active()=>ticket==_ticket && valid;
    running=true;
    message=null;
    notify();
    try {
      _advance();
      while (cursor<rows.length || only!=null) {
        if (!active()) return false;
        final row=only??rows[cursor];
        final word=term?.trim()??row.keyword;
        if (word.isEmpty || word.length>200) {
          message='关键词为空或过长，请手动调整';
          break;
        }
        final wait=_nextSearch-_clock.elapsedMilliseconds;
        if (wait>0) await Future<void>.delayed(Duration(milliseconds:wait));
        if (!active()) return false;
        _nextSearch=_clock.elapsedMilliseconds+1200;
        final result=await api.shelf(MediaSection.videos,argument:word);
        if (!active()) return false;
        row.compare(result.items,manual:term);
        _advance();
        if (only!=null) break;
        notify();
      }
    } catch (error) {
      if (active()) message=error is Failure?error.description:'歌曲匹配中断，已保留当前选择';
    } finally {
      if (ticket==_ticket) {
        running=false;
        notify();
      }
    }
    return active();
  }

  void cancel() {
    _ticket++;
    running=false;
  }
}
