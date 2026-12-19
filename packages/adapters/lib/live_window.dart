part of 'playlist_relay.dart';

/// Only complete, independently addressable objects can be read ahead.
/// The ordinary relay still handles all other HLS features on demand.
typedef _AheadItem=({Uri uri,int ms,String date});

final class _AheadPage {
  const _AheadPage(this.first,this.duration,this.continuity,this.init,this.items,this.plain,this.clock);
  final LiveProgramClock clock;
  final int first,duration,continuity;
  final Uri? init;
  final List<_AheadItem> items;
  final bool plain;
  int get last=>first+items.length-1;

  static _AheadPage? parse(String text,Uri base,bool Function(Uri) allowed) {
    if (text.length>262144 || !text.trimLeft().startsWith('#EXTM3U')) return null;
    try {
      int? first,target,continuity,ms;
      Uri? init;
      var plain=true,date='';
      final clock=LiveProgramClock();
      int micros=0;
      final items=<_AheadItem>[];
      final seen=<Uri>{};
      for (final line in const LineSplitter().convert(text).map((s)=>s.trim())) {
        if (line.isEmpty || line=='#EXTM3U') continue;
        if (!line.startsWith('#')) {
          if (ms==null || items.length>=512) return null;
          final uri=base.resolve(line);
          if (!allowed(uri) || !seen.add(uri) || uri.path.toLowerCase().endsWith('.m3u8')) return null;
          if (first==null) return null;
          clock.append(first+items.length,micros);
          items.add((uri:uri,ms:ms,date:date));
          ms=null;
          date='';
          continue;
        }
        final colon=line.indexOf(':');
        final tag=colon<0?line:line.substring(0,colon);
        final value=colon<0?'':line.substring(colon+1).trim();
        switch (tag) {
          case '#EXT-X-MEDIA-SEQUENCE':
            if (first!=null || items.isNotEmpty || ms!=null) return null;
            first=int.tryParse(value);
            if (first==null || first<0 || first>9007199254740991) return null;
          case '#EXT-X-TARGETDURATION':
            if (target!=null || items.isNotEmpty) return null;
            target=int.tryParse(value);
            if (target==null || target<1 || target>120) return null;
          case '#EXT-X-DISCONTINUITY-SEQUENCE':
            if (continuity!=null || items.isNotEmpty) return null;
            continuity=int.tryParse(value);
            if (continuity==null || continuity<0) return null;
          case '#EXT-X-MAP':
            if (init!=null || items.isNotEmpty || ms!=null || date.isNotEmpty) return null;
            final fields=HlsReferences.attributes(value);
            final reference=fields['URI'];
            if (reference==null || reference.isEmpty || fields.containsKey('BYTERANGE')) return null;
            init=base.resolve(reference);
            if (!allowed(init)) return null;
          case '#EXTINF':
            if (ms!=null || first==null || target==null) return null;
            final seconds=double.tryParse(value.split(',').first);
            if (seconds==null || !seconds.isFinite || seconds<.001 || seconds>120) return null;
            ms=(seconds*1000).round();
            micros=(seconds*Duration.microsecondsPerSecond).round();
          case '#EXT-X-PROGRAM-DATE-TIME':
            if (!clock.stamp(value)) return null;
            date=value;
          case '#EXT-X-INDEPENDENT-SEGMENTS':
          case '#EXT-X-VERSION':
          case '#EXT-X-ALLOW-CACHE':
            if (items.isNotEmpty || ms!=null) plain=false;
          case '#EXT-X-ENDLIST':
          case '#EXT-X-PLAYLIST-TYPE':
          case '#EXT-X-BYTERANGE':
          case '#EXT-X-KEY':
          case '#EXT-X-SESSION-KEY':
          case '#EXT-X-STREAM-INF':
          case '#EXT-X-I-FRAMES-ONLY':
          case '#EXT-X-DEFINE':
          case '#EXT-X-GAP':
          case '#EXT-X-SKIP':
            return null;
          case '#EXT-X-DISCONTINUITY':
            // Only follow complete objects after the final boundary.
            if (first==null || ms!=null) return null;
            first+=items.length;
            continuity=(continuity??0)+1;
            date='';
            plain=false;
            items.clear();
          case '#EXT-X-PART':
          case '#EXT-X-PRELOAD-HINT':
          case '#EXT-X-RENDITION-REPORT':
            // Partial objects remain ordinary player requests.
            plain=false;
          default:
            // Preserve provider-specific tags verbatim. Never splice an
            // older segment into an unrecognised timeline or ad boundary.
            if (line.startsWith('#EXT')) plain=false;
        }
      }
      if (first==null || target==null || ms!=null || items.isEmpty || date.isNotEmpty) return null;
      return _AheadPage(first,target,continuity??0,init,items,plain,clock);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  /// The local aliases can be stable while the provider rotates its query.
  /// Validate a real overlap instead of relying on a coincidentally equal
  /// sequence number, and never reuse a response at a changed URI.
  bool joins(_AheadPage prior) {
    if (duration!=prior.duration || continuity!=prior.continuity || init!=prior.init ||
        first<prior.first || first>prior.last || last<prior.last || !clock.agrees(prior.clock)) return false;
    var matched=false;
    for (int seq=first;seq<=prior.last;seq++) {
      final a=items[seq-first],b=prior.items[seq-prior.first];
      if (a.ms!=b.ms || a.uri.origin!=b.uri.origin || a.uri.path!=b.uri.path ||
          a.date.isNotEmpty && b.date.isNotEmpty && a.date!=b.date) return false;
      if (a.uri==b.uri || a.date.isNotEmpty && a.date==b.date) matched=true;
    }
    return matched;
  }
}
