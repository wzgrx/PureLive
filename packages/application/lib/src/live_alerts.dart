import 'package:astra_contracts/astra_contracts.dart';

abstract interface class LiveAlerts {
  Stream<String> get opened;
  Future<bool> permission({bool request=false});
  Future<void> sync();
  void observed(Room room,{required bool quiet});
}

bool alertEligible(Room room) => !const {'iptv','direct','file','replay'}.contains(room.id.source)
    && room.id.value.length<=180 && room.link?.scheme!='file';

Set<String> alertNames(Library library,String key) {
  final raw=library.preference(key);
  return raw is List ? raw.whereType<String>().toSet():<String>{};
}

List<Room> alertSelection(Library library) {
  final rooms=library.favorites.where(alertEligible).toList();
  final ids=alertNames(library,'liveAlertRoomKeys');
  final tags=alertNames(library,'liveAlertTagIds');
  if(ids.isEmpty && tags.isEmpty) return rooms;
  final groups=tags.isNotEmpty && library is FollowNotes?
      (library as FollowNotes).loadFollowNotes().labels:null;
  return [for(final room in rooms)
    if(ids.contains(room.id.key) || tags.isNotEmpty &&
        (groups==null?library.tagsFor(room.id):groups[room.id.key]??const <String>[]).any(tags.contains)) room];
}

abstract interface class BackgroundAccess {
  Future<Json> backgroundStatus();
  Future<String> openBackgroundPage(String id);
}
