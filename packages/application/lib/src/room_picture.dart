import 'package:astra_contracts/astra_contracts.dart';

enum RoomAxis {
  automatic('自动识别'),portrait('按竖屏显示'),landscape('按横屏显示');
  const RoomAxis(this.title);
  final String title;
}

/// Each store owns its temporary choices. Direct media URLs, file names and
/// IPTV source data never become keys in portable preferences.
final class RoomPicture {
  RoomPicture(this.store,this.id) {
    final previous=_session[id.key];
    final value=previous==null && portable?readRoomSetting(store,'portraitRoomOverrides',id.key)?.value:null;
    choice=previous??RoomAxis.values.asNameMap()[value]??RoomAxis.automatic;
  }
  final Library store;
  final RoomId id;
  late RoomAxis choice;
  static final _temporary=Expando<Map<String,RoomAxis>>();
  Map<String,RoomAxis> get _session=>_temporary[store]??=<String,RoomAxis>{};
  bool get portable=>!const {'direct','file','iptv'}.contains(id.source) && id.key.length<=256 &&
      !id.key.contains('://') && !id.key.contains('?');
  bool get remember=>portable && store.preference('rememberPortraitRoomOverride')!=false;
  // A second window can change another room or disable remembering while
  // this dialog is open. Merge against the latest pair under the store lock.
  bool _save(RoomAxis next,bool? keep) {
    const field='portraitRoomOverrides',flag='rememberPortraitRoomOverride';
    for (var attempt=0;attempt<2;attempt++) {
      final before={field:store.preference(field),flag:store.preference(flag)};
      final save=keep??(before[flag]!=false);
      final raw=preferenceRules[field]!.read(before[field]);
      final stored=raw is Json?Map<String,Object?>.of(raw):<String,Object?>{};
      stored.remove(id.key);
      if (save && next!=RoomAxis.automatic) {
        if (stored.length>=PortablePreferences.roomLimit(field)) {
          throw const Failure(Problem.unavailable,'房间方向记录已满');
        }
        stored[id.key]=next.name;
      }
      if (replacePreferenceGroup(store,before,{field:stored,flag:save})) return save;
    }
    throw const Failure(Problem.unavailable,'房间方向设置已变化，请重新选择');
  }

  void choose(RoomAxis next,{bool? keep}) {
    final save=portable && _save(next,keep);
    _session.remove(id.key);
    if (!save && next!=RoomAxis.automatic) _session[id.key]=next;
    choice=next;
  }

  static void reset(Library store) {
    store.setPreference('portraitRoomOverrides',<String,Object?>{});
    _temporary[store]?.clear();
  }

  bool upright(int width,int height)=>switch(choice){
    RoomAxis.portrait=>true,
    RoomAxis.landscape=>false,
    RoomAxis.automatic=>height>width && width>0 && store.preference('enablePortraitStreamAdaptation')!=false,
  };

  int pipRatio(int width,int height) {
    final vertical=upright(width,height);
    if (vertical && store.preference('portraitPipFollowSource')==false) return 1778;
    if (width<=1 || height<=1 || vertical!=(height>width)) return vertical?563:1778;
    return (1000*width/height).round().clamp(430,2320).toInt();
  }
}
