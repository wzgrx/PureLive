part of 'main.dart';

/// A headless job has no activity and never opens the account store, video
/// decoders, or the user's application database. It receives only selected
/// identities. Sources which cannot confirm a state stay unknown.
@pragma('vm:entry-point')
Future<void> astraLiveAlerts() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel=MethodChannel('astra/alerts-worker');
  try {
    final rows=await channel.invokeListMethod<String>('rooms') ?? [];
    final net=WebTransport();
    final registry=SourceRegistry(net,WebSockets(),LocalHls(),HttpDate.parse,
        channels:()=>const <Room>[],visitors:PublicRedPages(),
        unzip:(bytes)=>WebTransport.unpack(bytes,limit:4194304));
    final sites={for(final item in registry.all) item.id:item};
    final queue=<Room>[];
    for(final text in rows.take(20)) {
      try {
        final room=Room.read(jsonDecode(text) as Json);
        if (alertEligible(room)) queue.add(room);
      } catch (_) {}
    }
    final deadline=DateTime.now().add(const Duration(seconds:65));
    final blocked=<String>{};
    final results=<Json>[];
    Future<void> poll() async {
      while(queue.isNotEmpty && DateTime.now().isBefore(deadline)) {
        final item=queue.removeAt(0);
        if (blocked.contains(item.id.source)) continue;
        final provider=sites[item.id.source];
        if(provider is! StatusSource) continue;
        try {
          final result=await (provider as StatusSource).status(item).timeout(const Duration(seconds:8));
          if(result.id==item.id && result.status!=Broadcast.unknown) {
            results.add(_AndroidAlerts.sample(result,quiet:false));
          }
        } on Failure catch(e) {
          if(e.kind==Problem.throttled || e.kind==Problem.login) blocked.add(item.id.source);
        } catch (_) { /* A missing response is not an offline event. */ }
      }
    }
    await Future.wait([poll(),poll(),poll()]);
    await channel.invokeMethod<void>('done',results);
  } catch (_) {
    try { await channel.invokeMethod<void>('failed'); } catch (_) {}
  }
}

class _AndroidAlerts implements LiveAlerts,BackgroundAccess {
  _AndroidAlerts(this.store) {
    store.selectionChanged=() {
      if (store.preference('liveAlertEnabled')==true || _members.isNotEmpty) {
        unawaited(sync().catchError((Object _) {}));
      }
    };
  }
  final RoomStore store;
  static const _port=MethodChannel('astra/alerts');
  @override
  Future<Json> backgroundStatus() async {
    final values=await _port.invokeMapMethod<String,Object?>('backgroundStatus');
    if(values==null) throw const FormatException('未获得后台状态');
    return values;
  }
  @override
  Future<String> openBackgroundPage(String id) async =>
      await _port.invokeMethod<String>('backgroundPage',id)??'unavailable';
  final _taps=StreamController<String>();
  final _members=<String>{};
  bool _started=false;
  int stamp=0;
  static Json sample(Room room,{required bool quiet}) => {
    'key':room.id.key,'nick':room.name,'title':room.title,'state':room.status.name,
    if(room.started!=null) 'start':room.started!.millisecondsSinceEpoch,
    if(room.id.source=='xiaohongshu') 'session':room.chatRoom.value,
    'quiet':quiet,
  };

  static String identity(Room r) => jsonEncode({
    'platform':r.id.source,'roomId':r.id.value,
    if(r.userId.isNotEmpty && r.userId.length<=120)'userId':r.userId,
    if(r.id.source=='xiaohongshu') ...{'broadcastId':r.broadcastId,'nick':r.name},
  });

  @override
  Stream<String> get opened=>_taps.stream;

  @override
  Future<bool> permission({bool request=false}) async {
    try { return await _port.invokeMethod<bool>(request?'request':'permission')==true; }
    catch (_) { return false; }
  }

  @override
  Future<void> sync() async {
    final ticket=++stamp;
    if(!_started) {
      _started=true;
      _port.setMethodCallHandler((call) async {
        if (call.method=='open' && call.arguments is String) _taps.add(call.arguments as String);
      });
      try {
        final initial=await _port.invokeMethod<String>('ready');
        if(initial!=null) _taps.add(initial);
      } catch (_) {}
    }
    if(ticket!=stamp) return;
    final enabled=store.preference('liveAlertEnabled')==true;
    final filtered=enabled ? alertSelection(store):const <Room>[];
    _members..clear()..addAll(filtered.map((r)=>r.id.key));
    try {
      final scheduled=await _port.invokeMethod<bool>('configure',{
        'enabled':enabled,
        'background':store.preference('liveAlertBackground')!=false,
        'rooms':[for(final room in filtered) identity(room)],
        'baseline':[for(final room in filtered)
          if(room.status!=Broadcast.unknown) sample(room,quiet:true)],
      });
      if(scheduled==false && ticket==stamp) {
        throw const Failure(Problem.unavailable,'系统暂未安排后台检查，请检查通知权限和电池策略');
      }
    } on Failure { rethrow; }
      catch (_) { throw const Failure(Problem.unavailable,'暂未连接通知服务'); }
  }

  @override
  void observed(Room room,{required bool quiet}) {
    if(room.status==Broadcast.unknown || !_members.contains(room.id.key) ||
        store.preference('liveAlertEnabled')!=true || !store.follows(room.id)) return;
    unawaited(_post(room,quiet));
  }

  Future<void> _post(Room room,bool quiet) async {
    try { await _port.invokeMethod<void>('observe',sample(room,quiet:quiet)); }
    catch (_) { /* An unavailable notification service cannot cancel refresh. */ }
  }
}
