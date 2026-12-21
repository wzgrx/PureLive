import 'dart:convert';

/// Compare the media time of shared HLS segments across playlist reloads.
/// A tag often appears on the first segment only. Carry its timestamp through
/// the remaining EXTINF durations, independently of the device clock.
final class LiveProgramClock {
  final _starts=<int,int>{};
  int? _next;
  int? _after;
  int? _pending;

  bool stamp(String raw) {
    if (_pending!=null || raw.isEmpty || raw.length>64) return false;
    final date=DateTime.tryParse(raw);
    if (date==null) return false;
    _pending=date.microsecondsSinceEpoch;
    return true;
  }

  bool get incomplete=>_pending!=null;

  void append(int number,int microseconds) {
    final at=advance(number,microseconds);
    if (at!=null) _starts[number]=at;
  }

  // A recorder only needs the current timestamp. The relay additionally
  // retains the window in append() to compare all overlapping segments.
  int? advance(int number,int microseconds) {
    final at=_pending??(number==_after?_next:null);
    _pending=null;
    _next=at!=null && microseconds>0 ? at+microseconds : null;
    _after=number+1;
    return at;
  }

  bool agrees(LiveProgramClock previous) {
    for (final entry in _starts.entries) {
      final before=previous._starts[entry.key]??
          (entry.key==previous._after ? previous._next:null);
      if (before!=null && (entry.value-before).abs()>Duration.microsecondsPerMillisecond) {
        return false;
      }
    }
    return true;
  }
}

/// Only single-track, contiguous media playlists with a matching overlap
/// qualify. ABR masters and separate audio need a new player selection.
final class LiveSequence {
  LiveSequence(this.first,this.duration,this.continuity,this.parts,[LiveProgramClock? clock])
      : _clock=clock??LiveProgramClock();
  final LiveProgramClock _clock;
  final int first, duration, continuity;
  final List<({Uri url, int ms})> parts;
  // The seed is used only to keep an already-issued local alias stable.
  // All actual reads use the latest address. Bound the map to this window.
  final seeds = <Uri,Uri>{};

  static LiveSequence? read(String raw, Uri base, bool Function(Uri) allowed) {
    if (raw.length > 262144 || !raw.trimLeft().startsWith('#EXTM3U')) return null;
    int? start, target;
    int sequence = 0;
    int? pending;
    final clock=LiveProgramClock();
    final parts = <({Uri url, int ms})>[];
    final paths = <String>{};
    for (final original in const LineSplitter().convert(raw)) {
      final line = original.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        if (start != null || parts.isNotEmpty) return null;
        start = int.tryParse(line.substring(line.indexOf(':')+1));
        if (start == null || start < 0 || start > 9007199254740991) return null;
      } else if (line.startsWith('#EXT-X-TARGETDURATION:')) {
        if (target!=null || pending!=null || parts.isNotEmpty) return null;
        target = int.tryParse(line.substring(line.indexOf(':')+1));
      } else if (line.startsWith('#EXT-X-DISCONTINUITY-SEQUENCE:')) {
        sequence = int.tryParse(line.substring(line.indexOf(':')+1)) ?? -1;
      } else if (line.startsWith('#EXTINF:')) {
        if (pending != null) return null;
        final seconds = double.tryParse(line.substring(8).split(',').first);
        if (seconds == null || !seconds.isFinite || seconds <= 0 || seconds > 120) return null;
        pending = (seconds * Duration.microsecondsPerSecond).round();
        if (pending<Duration.microsecondsPerMillisecond) return null;
      } else if (line.startsWith('#EXT-X-PROGRAM-DATE-TIME:')) {
        if (!clock.stamp(line.substring(line.indexOf(':')+1).trim())) return null;
      } else if (line.startsWith('#')) {
        if (line.startsWith('#EXT-X-') && !line.startsWith('#EXT-X-VERSION:') &&
            line != '#EXT-X-INDEPENDENT-SEGMENTS') return null;
      } else {
        if (pending == null || parts.length >= 1024) return null;
        final uri = Uri.tryParse(line);
        if (uri == null || uri.path.isEmpty || uri.path.toLowerCase().endsWith('.m3u8')) return null;
        final link = base.resolveUri(uri);
        if (!allowed(link) || !paths.add(link.path)) return null;
        if (start==null) return null;
        clock.append(start+parts.length,pending);
        parts.add((ms:(pending+500)~/1000,url:link));
        pending = null;
      }
    }
    if (clock.incomplete || pending != null || start == null || target == null || target < 1 || sequence < 0 ||
        parts.isEmpty) return null;
    return LiveSequence(start,target,sequence,parts,clock);
  }

  bool continues(LiveSequence old) {
    final shift = first - old.first;
    if (shift < 0 || shift >= old.parts.length || shift + parts.length < old.parts.length ||
        old.duration != duration || old.continuity != continuity || !_clock.agrees(old._clock)) return false;
    for (int i = shift; i < old.parts.length; i++) {
      final prior = old.parts[i], next = parts[i-shift];
      if (prior.ms != next.ms || prior.url.origin != next.url.origin ||
          prior.url.path != next.url.path) return false;
    }
    // Reuse a segment identity only within a confirmed overlapping sequence.
    // A different number, path, duration or discontinuity gets a new alias.
    for (int i = shift; i < old.parts.length; i++) {
      final prior = old.parts[i].url, next = parts[i-shift].url;
      seeds[next] = old.seeds[prior] ?? prior;
    }
    return true;
  }
}
