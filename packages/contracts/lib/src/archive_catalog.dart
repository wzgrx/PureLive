part of '../astra_contracts.dart';

/// A playlist and a season may have identical numeric ids on the same channel.
final class ReplayCollection {
  const ReplayCollection(this.id,this.name,{required this.season,this.updated=0});
  final String id,name;
  final bool season;
  final int updated;
  String get key => (season?'season:':'series:')+id;
}

/// The creator and collection list stay fixed for one directory visit.
/// Resolving a new owner or changing accounts discards the entire snapshot.
final class ReplayShelf {
  ReplayShelf(this.creator,this.uid,{List<ReplayCollection> collections=const [],
      this.revision=0,this.preferred,this.remember}):collections=List.unmodifiable(collections);
  final Room creator;
  final String uid;
  final List<ReplayCollection> collections;
  final int revision;
  /// Only a key within this shelf. Never store media URLs or query text.
  final String? preferred;
  final void Function(String key)? remember;
  static const allKey='*';
  ReplayCollection? get initial => collections.firstOrNull;
}

typedef ReplayBatch = ({List<Room> items,bool more});

/// A blank query with no creator requests the public recommendations.
final class DouyuListing {
  const DouyuListing({this.query='',this.uploads=false,this.author}):shelf=null;
  DouyuListing.uploadsFor(ReplayShelf owner)
      :author=owner.creator,shelf=owner,query='',uploads=true;
  final ReplayShelf? shelf;
  final String query;
  final bool uploads;
  final Room? author;
}

abstract interface class DouyuVideos {
  Future<ReplayBatch> douyuVideos(DouyuListing request,int page);
}

abstract interface class DouyuWatchLog implements ReplayHistory {
  List<RecentVisit> douyuVisits();
  ({ReplayFootprint counts,String fingerprint}) douyuSnapshot();
  bool clearExpectedDouyu(String fingerprint);
}

/// Existing single-page callers can continue using ReplayDirectory.
abstract interface class PagedReplays implements ReplayDirectory {
  Room? replayCreator(String site,String address);
  Future<ReplayShelf> replayShelf(Room creator,{bool Function()? current});
  Future<ReplayBatch> replayBatch(ReplayShelf shelf,int page,{ReplayCollection? collection});
}

/// Providers which write shared catalogue metadata must check ownership
/// before committing a late page, even when its consumer ignores the result.
abstract interface class ScopedReplayBatches implements PagedReplays {
  @override
  Future<ReplayBatch> replayBatch(ReplayShelf shelf,int page,
      {ReplayCollection? collection,bool Function()? current});
}
