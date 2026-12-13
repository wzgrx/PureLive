part of '../astra_contracts.dart';

/// The two membership sets are kept separate. A concurrent edit may move
/// a room between groups even when the total number of identities is equal.
final class RelatedChange {
  RelatedChange._(this.anchor,this.other,this.left,this.right);
  final Room anchor,other;
  final Set<RoomId> left,right;
  static const limit=32;
  int get count=>left.length+right.length;
  bool get joiningGroup=>right.length>1;
  static bool supports(RoomId id)=>!const {'unknown','direct','file','iptv','replay'}.contains(id.source) &&
      RegExp(r'^[a-z0-9_-]{1,40}$').hasMatch(id.source) &&
      RegExp(r'^[a-zA-Z0-9_.@:-]{1,128}$').hasMatch(id.value) &&
      !const {'0','null','undefined','none','nan'}.contains(id.value.toLowerCase());

  static Set<RoomId> members(Library store,RoomId id) =>
      Set<RoomId>.unmodifiable([id,for(final room in store.related(id)) room.id]);

  static RelatedChange preview(Library store,Room anchor,Room other) {
    if(anchor.id==other.id) throw const FormatException('请选择另一个直播间');
    if(!supports(anchor.id) || !supports(other.id)) {
      throw const FormatException('请使用具有固定房间号的直播间');
    }
    final left=members(store,anchor.id);
    final right=members(store,other.id);
    if(left.any(right.contains)) throw const FormatException('该直播间已经关联');
    if(left.length+right.length>limit) {
      throw const FormatException('每组最多关联 32 个直播间，请先移出部分房间');
    }
    return RelatedChange._(anchor,other,left,right);
  }

  static bool same(Set<RoomId> a,Set<RoomId> b) => a.length==b.length && a.containsAll(b);

  /// Keep room keys and display metadata, never an input URL or a playback link.
  static Json record(Room room) {
    String clip(String value,int count)=>String.fromCharCodes(value.runes.take(count));
    String? image(Uri? url)=>url!=null && (url.scheme=='https'||url.scheme=='http') &&
        url.userInfo.isEmpty && url.host.isNotEmpty && !url.hasQuery && !url.hasFragment &&
        url.toString().length<=2048?url.toString():null;
    return {
      'platform':room.id.source,'roomId':room.id.value,
      'nick':clip(room.name,120),'title':clip(room.title,240),
      'avatar':?image(room.avatar),'cover':?image(room.cover),
    };
  }
}
