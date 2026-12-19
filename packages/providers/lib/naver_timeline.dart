part of 'astra_providers.dart';

/// The CHZZK player can offer both a whole MP4 and a finite, muxed TS
/// rendition. Keep timing in integer ticks until actual playback so rounding
/// a 29.97 fps segment does not accumulate drift through an entire show.
final class _NaverTimeline implements VodSequence {
  _NaverTimeline(this._prefix,this._suffix,this._width,this._scale,this.number,
      this.count,this._runs,int ticks):durationUs=_micros(ticks,_scale);

  final String _prefix,_suffix;
  final int _width,_scale;
  final List<({int ticks,int copies})> _runs;
  @override final int number;
  @override final int count;
  @override final int durationUs;

  static int _micros(int ticks,int scale)=>(ticks*1000000+scale~/2)~/scale;
  static final _sequence=RegExp(r'\$Number(?:%0([1-9])d)?\$');
  static final _code=RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _bad=RegExp(r'[\x00-\x20\x7f\\]');
  static const _slot='__astra_vod_number__';

  Uri _piece(int value)=>Uri.parse(_prefix+value.toString().padLeft(_width,'0')+_suffix);
  @override late final Uri first=_piece(number);

  @override
  Iterable<({Uri source,int endUs})> get pieces sync* {
    var ticks=0,index=number;
    for (final run in _runs) {
      for (var i=0;i<run.copies;i++) {
        ticks+=run.ticks;
        yield (source:_piece(index++),endUs:_micros(ticks,_scale));
      }
    }
  }

  static bool cdn(Uri uri)=>uri.scheme=='https' && !uri.hasPort && !uri.hasFragment &&
      uri.userInfo.isEmpty && uri.host.endsWith('.akamaized.net');

  static _NaverTimeline? read(Json track,Json rep,int seconds) {
    if (seconds<=0 || seconds>604800) return null;
    final id=_str(rep['id']);
    final bases=rep['baseURL']??track['baseURL'];
    final entry=rep['segmentTemplate']??track['segmentTemplate'];
    if (!_code.hasMatch(id) || bases is! List || bases.length!=1 || entry is! Json ||
        entry['initialization']!=null || entry['initializationAttr']!=null ||
        entry['presentationTimeOffset']!=null && _str(entry['presentationTimeOffset'])!='0') return null;
    final baseText=_map(bases.first)['value'],media=entry['media'];
    if (baseText is! String || baseText.length>4096 || _bad.hasMatch(baseText) ||
        media is! String || media.length>2048 || media.startsWith('/') || _bad.hasMatch(media)) return null;
    final base=Uri.tryParse(baseText);
    if (base==null || !cdn(base) || base.hasQuery || baseText.contains(_slot)) return null;
    final source=media.replaceAll(r'$RepresentationID$',id);
    final match=_sequence.allMatches(source).singleOrNull;
    if (match==null || source.contains(_slot) || source.replaceFirst(_sequence,'').contains(r'$')) return null;
    final relative=Uri.tryParse(source.replaceFirst(_sequence,_slot));
    if (relative==null || relative.hasScheme || relative.hasAuthority || relative.hasFragment ||
        !relative.path.endsWith('.ts') || !relative.path.contains(_slot)) return null;
    final full=base.resolveUri(relative);
    if (!cdn(full) || full.host!=base.host || !full.path.contains(_slot)) return null;
    final pieces=full.toString().split(_slot);
    if (pieces.length!=2) return null;
    final padding=int.tryParse(match[1]??'')??0;

    final scale=_number(entry['timescale']);
    final start=int.tryParse(_str(entry['startNumber']));
    final rows=_map(entry['segmentTimeline'])['s'];
    if (scale<1 || scale>1000000 || start==null || start<0 || start>99999999 ||
        rows is! List || rows.isEmpty || rows.length>VodSequence.limit) return null;
    final runs=<({int ticks,int copies})>[];
    int ticks=0,count=0;
    for (final row in rows) {
      if (row is! Json) return null;
      final duration=_number(row['d']);
      final repeat=row['r']==null?0:int.tryParse(_str(row['r']));
      if (duration<=0 || duration>30*scale || repeat==null || repeat<0 ||
          repeat>=VodSequence.limit || count+repeat+1>VodSequence.limit ||
          row['t']!=null && int.tryParse(_str(row['t']))!=ticks) return null;
      ticks+=duration*(repeat+1);
      count+=repeat+1;
      runs.add((ticks:duration,copies:repeat+1));
    }
    // Bound both the timeline and the expanded URL set. Format changes may
    // still leave a perfectly usable whole-file representation in the MPD.
    if ((ticks-seconds*scale).abs()>10*scale ||
        (pieces.first.length+pieces.last.length+42)*count>VodSequence.byteLimit) return null;
    return _NaverTimeline(pieces.first,pieces.last,padding,scale,start,count,List.unmodifiable(runs),ticks);
  }
}
