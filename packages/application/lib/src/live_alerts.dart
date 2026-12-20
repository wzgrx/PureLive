import 'package:astra_contracts/astra_contracts.dart';

abstract interface class LiveAlerts {
  Stream<String> get opened;
  Future<bool> permission({bool request=false});
  Future<void> sync();
  void observed(Room room,{required bool quiet,DateTime? requested});
}

/// Only locally observed transitions accepted by the Android notification policy.
abstract interface class ForegroundNotices {
  Stream<Room> get notices;
}

/// A single selection drives foreground checks, worker configuration and
/// response acceptance. Revision changes invalidate late room observations.
abstract interface class AlertScopeEvents {
  Stream<void> get changes;
  Set<RoomId> get selected;
  int get revision;
}

bool alertEligible(Room room) => !const {'iptv','direct','file','replay'}.contains(room.id.source)
    && room.id.value.isNotEmpty && room.id.value.length<=180 && room.link?.scheme!='file';

Set<String> alertNames(Library library,String key) {
  final raw=library.preference(key);
  return raw is List ? raw.whereType<String>().toSet():<String>{};
}

List<Room> alertSelection(Library library,{Set<String>? roomIds,Set<String>? tagIds}) {
  return AlertSelectionView(library).select(roomIds:roomIds,tagIds:tagIds);
}

/// One synchronous read for comparing scopes. After a user prompt, read a
/// fresh view so unfollows and tag edits cannot silently change the result.
final class AlertSelectionView {
  AlertSelectionView(this.library);
  final Library library;
  late final rooms=library.favorites.where(alertEligible).toList(growable:false);
  late final labels=RoomOrdering.labels(library);
  List<Room> select({Set<String>? roomIds,Set<String>? tagIds}) {
    final ids=roomIds??alertNames(library,'liveAlertRoomKeys');
    final tags=tagIds??alertNames(library,'liveAlertTagIds');
    if(ids.isEmpty && tags.isEmpty) return rooms;
    return [for(final room in rooms)
      if(ids.contains(room.id.key) || tags.isNotEmpty &&
          labels[room.id.key]?.any(tags.contains)==true) room];
  }
}

abstract interface class BackgroundAccess {
  Future<Json> backgroundStatus();
  Future<String> openBackgroundPage(String id);
}
