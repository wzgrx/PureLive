import 'package:astra_contracts/astra_contracts.dart';

/// A catalogue position is distinct from the underlying media. Two pages
/// can legitimately use the same CID, while a page can span several files.
final class EpisodeQueue {
  const EpisodeQueue._(this.items,this.index);
  static const empty=EpisodeQueue._([],-1);
  final List<Room> items;
  final int index;
  Room? get current=>index<0?null:items[index];

  static Object _key(Room item) {
    if (item.id.value.startsWith('bilibili:')) {
      final page=TrackId.parse(item);
      if (page!=null) return page;
    }
    return item.id;
  }

  static EpisodeQueue resolve(Room playing,Iterable<Room> rows) {
    final positions=<Object,Room>{};
    final selected=_key(playing);
    var exact=-1,unique=-1;
    for (final row in rows) {
      final key=_key(row);
      final previous=positions[key];
      if (previous!=null) {
        // Overlapping pages may repeat rows. A conflicting binding needs
        // a fresh catalogue, never a guess based on response order.
        if (previous.episodeCid!=row.episodeCid) return empty;
        continue;
      }
      final i=positions.length;
      positions[key]=row;
      if (key==selected && (playing.episodeCid.isEmpty ||
          row.episodeCid.isEmpty || playing.episodeCid==row.episodeCid)) {
        exact=i;
      } else if (playing.sameEpisode(row)) {
        // A moved CID is usable only if it has one possible destination.
        unique=unique==-1?i:-2;
      }
    }
    final index=exact>=0?exact:unique;
    return index<0?empty:EpisodeQueue._(List.unmodifiable(positions.values),index);
  }
}

/// Only a catalogue item may follow the most recent part. Opening a specific
/// episode or pasting a page link always respects the explicit destination.
final class ArchiveStart {
  const ArchiveStart(this.part,this.ms,{this.page});
  final String part;
  final int ms;
  final int? page;

  static bool playing(RoomId row,RoomId? active) {
    if (row==active) return true;
    if (active==null) return false;
    final origin=ReplayParts.of(row);
    return origin!=null && origin.root==row.value && origin.root==ReplayParts.of(active)?.root;
  }

  static ArchiveStart? read(Library store,Room item) {
    if (item.hasVideoPosition || item.episodeCid.isNotEmpty || item.archivePart.isNotEmpty) return null;
    try {
      final source=ReplayParts.of(item.id);
      if (source!=null && item.id.value==source.root) {
        if (!source.soop) {
          final book=store.preference(VideoBookmark.key);
          if (book is Json && book.containsKey(source.recording)) {
            final mark=VideoBookmark.parse(source.recording,book[source.recording]);
            if (mark==null || !mark.resumable) return null;
            return ArchiveStart(mark.cid,mark.positionMs,page:mark.page);
          }
        }
        final latest=source.recentPosition(store);
        if (latest!=null) return ArchiveStart(latest.part,latest.ms,
            page:source.soop?int.tryParse(latest.part):null);
      }
      final ms=ReplayParts.milliseconds(store.preference('resume.'+item.id.key));
      if (ms!=null && ms>0) return ArchiveStart('',ms);
    } catch (_) {
      // A damaged bookmark should not hide a recording or prevent opening it.
    }
    return null;
  }

  Room apply(Room item) {
    final source=ReplayParts.of(item.id);
    if (item.hasVideoPosition || item.episodeCid.isNotEmpty || item.archivePart.isNotEmpty ||
        source==null || source.root!=item.id.value || !source.valid(part)) return item;
    return Room(item.id,name:item.name,title:item.title,group:item.group,areaId:item.areaId,
        userId:item.userId,cover:item.cover,avatar:item.avatar,started:item.started,
        link:item.link,status:item.status,fromArchive:item.fromArchive,archivePart:part);
  }
}

/// Compare the local value read at open with each subsequent write. Older
/// windows cannot resurrect cleared progress or change a newer part choice.
final class ReplayMarkWriter {
  ReplayMarkWriter(this.store,this.id,this.key) {
    try {
      _expected=store.preference(key);
      final address=ReplayParts.of(id);
      if (address!=null && address.soop && address.number.isNotEmpty) {
        _part=address;
        _recent=store.preference(address.recentKey);
      }
      if (id.source=='replay' && id.value.startsWith('douyu:')) {
        _epochKey=ReplayParts.douyuEpoch;
      } else if (id.source=='replay' &&
          (id.value.startsWith('bilibili:') || id.value.startsWith('episode:'))) {
        _epochKey=VideoBookmark.epoch;
      }
      if (_epochKey!=null) _epoch=store.preference(_epochKey!);
    } catch (_) {
      _retired=true;
    }
  }

  final Library store;
  final RoomId id;
  final String key;
  Object? _expected,_recent,_epoch;
  String? _epochKey;
  ReplayParts? _part;
  bool _retired=false;

  int? get initial=>ReplayParts.milliseconds(_expected);

  void write(int position) {
    if (_retired || ReplayParts.milliseconds(position)==null) return;
    final part=_part,epoch=_epochKey;
    if (position==_expected && (part==null || part.number==_recent)) return;
    final ok=replacePreferenceGroup(store,{
      key:_expected,
      if (epoch!=null) epoch:_epoch,
      if (part!=null) part.recentKey:_recent,
    },{
      key:position,
      if (part!=null) part.recentKey:part.number,
    });
    if (!ok) { _retired=true;return; }
    _expected=position;
    _recent=part?.number;
  }
}
