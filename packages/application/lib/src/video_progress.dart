import 'dart:convert';
import 'package:astra_contracts/astra_contracts.dart';

/// Keep the reset generation and the last successful write across decoder
/// replacements. A new playback request gets its own visit, including a
/// deliberate reopen of the same episode after clearing local progress.
final class VideoProgressVisit {
  VideoProgressVisit(this._store) {
    try {
      _epoch=_store.preference(VideoBookmark.epoch);
    } catch (_) {
      _retired=true;
    }
  }

  final Library _store;
  Object? _epoch;
  bool _retired=false;
  VideoProgress? _last;

  bool get current {
    if (_retired) return false;
    try {
      if (_store.preference(VideoBookmark.epoch)==_epoch) return true;
    } catch (_) {
      // A failed read cannot authorize a later write by this visit.
    }
    _retired=true;
    return false;
  }

  void _bind(VideoProgress next) {
    final last=_last;
    if (!identical(_store,next.library) || _epoch!=next._epoch || !current ||
        last!=null && (last._retired || last.chapter.series!=next.chapter.series ||
          last.chapter.episode!=next.chapter.episode || last.chapter.cid!=next.chapter.cid ||
          last._expected!=next._expected || last._partValue!=next._partValue ||
          last._latest!=next._latest)) {
      _retired=true;
      next._retired=true;
    }
    if (last!=null) last._retired=true;
    _last=next;
  }
}

/// Last-writer protection also applies when another window cleared the mark.
final class VideoProgress {
  VideoProgress(this.library,this.chapter,{bool fromArchive=false,VideoProgressVisit? visit}) {
    _epoch=library.preference(VideoBookmark.epoch);
    if (chapter.episode.isEmpty) {
      final parts=ReplayParts.of(RoomId('replay','bilibili:'+chapter.series));
      if (parts!=null && parts.valid(chapter.cid)) {
        final key=parts.positionKey(chapter.cid);
        _partValue=library.preference(key);
        _latest=library.preference(parts.recentKey);
        if (fromArchive || _partValue!=null || _latest!=null) _address=parts;
      }
    }
    final raw=library.preference(VideoBookmark.key);
    if (raw!=null && raw is! Json) {
      _retired=true;
    } else {
      final value=(raw as Json?)?[chapter.series];
      _expected=jsonEncode(value);
      initial=VideoBookmark.parse(chapter.series,value);
    }
    visit?._bind(this);
  }
  final Library library;
  final VideoChapter chapter;
  VideoBookmark? initial;
  Object? _epoch,_partValue,_latest;
  ReplayParts? _address;
  bool _retired=false;
  String _expected='null';

  int? get localStart {
    final mark=initial;
    // Only a library with no catalog record may fall back to a legacy
    // page number. Pages can change order, and segments can be re-cut.
    if (_retired) return 0;
    if (mark==null || mark.cid!=chapter.cid || mark.episode!=chapter.episode) {
      final pos=ReplayParts.milliseconds(_partValue);
      if (pos!=null && _address!=null) {
        if (pos<=chapter.offsetMs || chapter.durationMs>0 && pos>=chapter.durationMs) return 0;
        return pos-chapter.offsetMs;
      }
      // Once this recording has CID-based history, an old page number
      // can point to a different part after the uploader reorders it.
      return _expected=='null' && _latest==null?null:0;
    }
    if (!mark.resumable || mark.positionMs<=chapter.offsetMs) return 0;
    return mark.positionMs-chapter.offsetMs;
  }

  void save(int position,int length,String fileKey) {
    if (_retired || length<=0 || position<0 || position>length) return;
    final duration=chapter.fileCount==1?length:chapter.durationMs;
    if (duration<1 || duration>604800000) return;
    final absolute=(chapter.offsetMs+position).clamp(0,duration);
    final value=VideoBookmark(series:chapter.series,cid:chapter.cid,
      page:chapter.page,episode:chapter.episode,positionMs:absolute,durationMs:duration,
      updated:DateTime.now().millisecondsSinceEpoch);
    final clear=value.finished || absolute==0;
    for (var attempt=0;attempt<2;attempt++) {
      final raw=library.preference(VideoBookmark.key);
      if (raw!=null && raw is! Json) return;
      final records=raw==null?<String,Object?>{}:Map<String,Object?>.of(raw as Json);
      final previous=records[chapter.series];
      if (jsonEncode(previous)!=_expected) {
        _retired=true;
        return;
      }
      final old=VideoBookmark.parse(chapter.series,previous);
      // Retire pre-catalog positions once consumed. A second copy under the
      // page number would resurrect finished or re-ordered episodes.
      final legacy=library.preference(fileKey);
      final retire=legacy is int && legacy>0;
      final address=_address;
      final partKey=address?.positionKey(chapter.cid);
      final partPosition=clear?0:absolute;
      final writePart=address!=null && (_partValue!=partPosition || _latest!=chapter.cid);
      // A season bookmark belongs to the episode as well as the media
      // file. Finishing a different entry that points at the same CID
      // must not erase it, and equal timestamps still need the new ID.
      final sameEntry=old!=null && old.cid==chapter.cid && old.episode==chapter.episode;
      final updateSeries=clear ? sameEntry :
          old==null || !sameEntry || old.positionMs!=absolute ||
          old.durationMs!=duration || old.page!=chapter.page;
      if (!retire && !updateSeries && !writePart) return;
      if (updateSeries) {
        records.remove(chapter.series);
        if (!clear) records[chapter.series]=value.encode();
        while(records.length>VideoBookmark.limit) {records.remove(records.keys.first);}
      }
      final expected=<String,Object?>{VideoBookmark.key:raw,VideoBookmark.epoch:_epoch,
        if (retire) fileKey:legacy,
        if (address!=null && partKey!=null) ...{partKey:_partValue,address.recentKey:_latest},
      };
      final changes=<String,Object?>{
        if (updateSeries) VideoBookmark.key:records,
        if (retire) fileKey:0,
        if (writePart && partKey!=null) ...{partKey:partPosition,address.recentKey:chapter.cid},
      };
      if (replacePreferenceGroup(library,expected,changes)) {
        _expected=jsonEncode(records[chapter.series]);
        if (writePart) {
          _latest=chapter.cid;
          _partValue=partPosition;
        }
        return;
      }
      if (library.preference(VideoBookmark.epoch)!=_epoch) {
        _retired=true;
        return;
      }
    }
  }
}
