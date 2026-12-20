part of 'astra_providers.dart';

/// Metadata and chat have separate lifetimes. The initial response is allowed
/// to update the introduction and schedule, never to replay old messages.
abstract final class _DouyinUpdates {
  static const intro='WebcastRoomIntroMessage';
  static const highlights='WebcastRoomDataSyncMessage';
  static const viewers='WebcastRoomUserSeqMessage';

  static Iterable<ChatEvent> read(_Packet envelope,String room,{bool initial=false}) sync* {
    final kind=envelope.text(1);
    if (kind!=intro && kind!=highlights && (initial || kind!=viewers)) return;
    final bytes=envelope.bytes(2);
    if (bytes==null || bytes.isEmpty) return;
    final event=_Packet(bytes,limit:262144);
    final common=event.field(1);
    final from=common.id(3);
    if (from.isNotEmpty && from!=room) return;
    final revision=common.integer(4)??0;
    ChatEvent patch(BulletinField field,String value,int version) => ChatEvent(
      ChatKind.system,'',bulletin:RoomBulletin(field,value,room,version,initial:initial));

    if (kind==viewers) {
      final n=event.integer(3)??0;
      final count=n>0 ? Room.count(n) : Room.count(event.text(10));
      if (count!=null) yield ChatEvent(ChatKind.audience,'在线观众',amount:count);
      return;
    }
    if (kind==intro) {
      final text=event.text(4).trim();
      if (text.length<=8192 && !text.contains('\uFFFD')) {
        yield patch(BulletinField.introduction,text,revision);
      }
      final part=event.bytes(22);
      if (part==null || part.isEmpty) return;
      final slot=_Packet(part);
      final visible=slot.integer(1)==1;
      final time=slot.text(3).trim();
      if (visible && (slot.text(2).trim().isEmpty || time.isEmpty || time.length>240 ||
          time.contains('\uFFFD'))) return;
      yield patch(BulletinField.schedule,visible?time:'',revision);
      return;
    }

    final scope=event.id(2);
    if (scope.isNotEmpty && scope!=room) return;
    if (!const {'HighlightContainerSyncData','webcast.im.HighlightContainerSyncData'}
        .contains(event.text(3))) return;
    final container=event.bytes(5);
    if (container==null) return;
    final group=_Packet(container);
    final rows=group.all(1);
    if (rows.length>32) return;
    String next='';
    for (final bytes in rows) {
      final raw=_Packet(bytes).bytes(102);
      if (raw==null) continue;
      final slot=_Packet(raw),day=slot.text(11).trim(),time=slot.text(12).trim();
      if (slot.id(6).isEmpty || day.isEmpty || day.length>120 || time.isEmpty || time.length>120 ||
          day.contains('\uFFFD') || time.contains('\uFFFD')) return;
      next=day+' '+time;
      break;
    }
    yield patch(BulletinField.schedule,next,event.integer(4)??group.integer(2)??revision);
  }

  static Stream<ChatEvent> initial(Transport transport,String room) async* {
    final web=transport is AccountContext?transport.anonymous:transport;
    if (web is! PublicStreams) return;
    final uri=Uri.https('live.douyin.com','/webcast/im/fetch/',{
      'aid':'6383','app_name':'douyin_web','device_platform':'web','live_id':'1',
      'room_id':room,'identity':'audience','cursor':'','resp_content_type':'protobuf',
      'fetch_rule':'1','last_rtt':'-1',
    });
    final response=BytesBuilder(copy:false);
    final clock=Stopwatch()..start();
    await for (final chunk in web.chunks(uri,headers:const {'Referer':'https://live.douyin.com/'},
        silence:const Duration(seconds:5)).timeout(const Duration(seconds:7))) {
      if (clock.elapsed.inSeconds>=8 || response.length+chunk.length>2097152) return;
      response.add(chunk);
    }
    final raw=response.takeBytes();
    if (raw.isEmpty) return;
    final initial=_Packet(raw,limit:2097152);
    for (final entry in initial.all(1).take(256)) {
      try {
        for (final event in read(_Packet(entry),room,initial:true)) {
          yield event;
        }
      } on FormatException {
        continue;
      }
    }
  }
}
