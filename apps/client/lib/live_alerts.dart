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
    final net=WebTransport(siteRequest:PublicSiteClient.available);
    final registry=SourceRegistry(net,WebSockets(),LocalHls(),HttpDate.parse,
        channels:()=>const <Room>[],visitors:PublicRedPages(),
        unzip:(bytes)=>WebTransport.unpack(bytes,limit:4194304));
    final checks=RoomStatusChecks(registry.all);
    final queue=<String,Room>{};
    for(final text in rows.take(20)) {
      try {
        final identity=jsonDecode(text) as Json;
        final site=identity['platform'];
        // A saved watch key can follow its channel after that video ends.
        // This is a selection snapshot, never a newly pasted watch link.
        final room=Room.read(identity,localSnapshot:site=='twitch' || site=='tiktok',
            libraryTimeMs:site=='youtube'?0:null);
        if (alertEligible(room) && checks.supports(room)) queue.putIfAbsent(room.id.key,()=>room);
      } catch (_) {}
    }
    final elapsed=Stopwatch()..start();
    const budget=Duration(seconds:65);
    final waiting=queue.keys.toSet();
    final results=<Json>[];
    // This isolate has its own short-lived coordinator. Only public status
    // from this job may be sent to the notification service.
    await checks.refresh(queue.values,parallel:3,monitor:true,
      current:()=>elapsed.elapsed<budget,
      wanted:alertEligible,
      result:(input,fresh,_,requested) {
        waiting.remove(input.id.key);
        if(fresh!=null && fresh.status!=Broadcast.unknown && !fresh.lookupHint) {
          if (input.id!=fresh.id) return;
          final owner=_AndroidAlerts.presenter(input);
          if (owner!=null && owner!=_AndroidAlerts.presenter(fresh)) return;
          results.add({..._AndroidAlerts.sample(fresh,quiet:false),
            if(requested!=null) 'requestedUs':requested.microsecondsSinceEpoch});
        }
      },
    );
    // A five-second batch followed by seven rounds of nine-second single
    // checks can exhaust the budget. Rotate to the first unfinished room.
    if (elapsed.elapsed>=budget && waiting.isNotEmpty) {
      await channel.invokeMethod<void>('done',{'results':results,'resumeKey':waiting.first});
    } else {
      await channel.invokeMethod<void>('done',results);
    }
  } catch (_) {
    try { await channel.invokeMethod<void>('failed'); } catch (_) {}
  }
}

class _AndroidAlerts implements LiveAlerts,BackgroundAccess,ForegroundNotices,AlertScopeEvents {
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
  final _notices=StreamController<Room>.broadcast();
  @override
  Stream<Room> get notices=>_notices.stream;
  final _members=<String>{};
  // An edit to another room must not cancel a pending observation. Removal
  // and re-addition of this room, however, start a new observation window.
  final _joined=<String,DateTime>{};
  final _owners=<String,String>{};
  final _latest=<String,DateTime>{};
  final _changes=StreamController<void>.broadcast();
  @override Stream<void> get changes=>_changes.stream;
  Set<RoomId> _selected=const {};
  @override Set<RoomId> get selected=>_selected;
  int _revision=0;
  @override int get revision=>_revision;
  bool _enabled=false;
  static final _uid=RegExp(r'^[1-9][0-9]{0,17}$');
  bool _started=false;
  int stamp=0;
  static String? presenter(Room room) {
    if (room.id.source=='twitch') return room.localObservation['_observedOwner'] as String?;
    if (room.id.source!='youtube') return null;
    for (final value in [room.id.value,room.userId,room.facts?.channel,YouTubeAddress.parse(room.link)]) {
      if (value!=null && YouTubeAddress.channel.hasMatch(value)) return value;
    }
    return null;
  }

  static Json sample(Room room,{required bool quiet}) => {
    'key':room.id.key,
    if (!quiet && room.status==Broadcast.live && room.listingNotice!=ListingNotice.carousel) ...{
      'nick':String.fromCharCodes(room.name.runes.take(80)),
      'title':String.fromCharCodes(room.title.runes.take(180)),
    },
    'state':room.listingNotice==ListingNotice.carousel?'replay':room.status.name,
    if(room.id.source=='bilibili' && _uid.hasMatch(room.userId)) 'uid':room.userId,
    if(presenter(room) case final owner?) 'owner':owner,
    if(room.started!=null && room.listingNotice!=ListingNotice.carousel)
      'start':room.started!.millisecondsSinceEpoch,
    if(room.liveOccurrence.isNotEmpty && room.listingNotice!=ListingNotice.carousel)
      'session':room.liveOccurrence,
    'quiet':quiet,
  };

  static String identity(Room r) {
    final site=r.id.source;
    final owner=presenter(r);
    final user=switch (site) {
      'twitch'=>null,
      'youtube'=>owner,
      'bilibili'=>_uid.hasMatch(r.userId)?r.userId:null,
      _=>r.userId.isNotEmpty && r.userId.length<=120?r.userId:null,
    };
    final shortHint=site=='tiktok' && TikTokLiveLink.owner(r.userId).isNotEmpty &&
        TikTokLiveLink.number(r.userId).isEmpty;
    final occurrence=shortHint?r.localObservation['_observedStream']:null;
    return jsonEncode({
      'platform':site,'roomId':r.id.value,'key':r.id.key,
      if (site=='twitch' && owner!=null) '_observedOwner':owner,
      if (user!=null) 'userId':user,
      if (occurrence is String) ...{'broadcast':'live','_observedStream':occurrence},
      if (site=='xiaohongshu') ...{'broadcastId':r.broadcastId,'nick':r.name},
    });
  }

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
      // Do not yield before publishing the current selection. The first
      // foreground refresh captures this revision synchronously.
      unawaited(_takeInitialTap());
    }
    if(ticket!=stamp) return;
    final enabled=store.preference('liveAlertEnabled')==true;
    final filtered=enabled ? alertSelection(store):const <Room>[];
    final next={for (final room in filtered) room.id};
    final owners={for (final room in filtered) if (presenter(room) case final owner?) room.id.key:owner};
    final changed={for (final entry in owners.entries)
      if (_owners.containsKey(entry.key) && _owners[entry.key]!=entry.value) entry.key};
    if (_enabled!=enabled || changed.isNotEmpty || next.length!=_selected.length || !_selected.containsAll(next)) {
      _revision++;
    }
    _enabled=enabled;
    _selected=Set<RoomId>.unmodifiable(next);
    _members..clear()..addAll(filtered.map((r)=>r.id.key));
    _owners.removeWhere((key,_)=>!_members.contains(key));
    _owners.addAll(owners);
    _joined.removeWhere((key,_)=>!_members.contains(key) || changed.contains(key));
    _latest.removeWhere((key,_)=>!_members.contains(key) || changed.contains(key));
    final selectedAt=DateTime.now();
    for (final key in _members) { _joined.putIfAbsent(key,()=>selectedAt); }
    _changes.add(null);
    try {
      final scheduled=await _port.invokeMethod<bool>('configure',{
        'enabled':enabled,
        'selectedUs':selectedAt.microsecondsSinceEpoch,
        'background':store.preference('liveAlertBackground')!=false,
        'rooms':[for(final room in filtered) identity(room)],
        'baseline':[for(final room in filtered)
          if(room.status!=Broadcast.unknown && !room.lookupHint) sample(room,quiet:true)],
      });
      if(scheduled==false && ticket==stamp) {
        throw const Failure(Problem.unavailable,'系统暂未安排后台检查，请检查通知权限和电池策略');
      }
    } on Failure { rethrow; }
      catch (_) { throw const Failure(Problem.unavailable,'暂未连接通知服务'); }
  }

  Future<void> _takeInitialTap() async {
    try {
      final initial=await _port.invokeMethod<String>('ready');
      if(initial!=null) _taps.add(initial);
    } catch (_) {}
  }

  @override
  void observed(Room room,{required bool quiet,DateTime? requested}) {
    if(room.status==Broadcast.unknown || room.lookupHint || !_members.contains(room.id.key)) return;
    // Notification storage and delivery are optional. They must never
    // interrupt a writer starting from a live check or cancel a card update.
    try {
      if(store.preference('liveAlertEnabled')==true && store.follows(room.id)) {
        unawaited(_post(room,quiet,requested??DateTime.now()));
      }
    } catch (_) { /* The current check has no valid delivery target. */ }
  }

  Future<void> _post(Room room,bool quiet,DateTime requested) async {
    try {
      final selectedAt=_joined[room.id.key];
      final now=DateTime.now();
      if (selectedAt==null || requested.isBefore(selectedAt) && !selectedAt.isAfter(now)) return;
      final owner=_owners[room.id.key];
      if (owner!=null && presenter(room)!=owner) return;
      final latest=_latest[room.id.key];
      if (latest!=null && !requested.isAfter(latest) && !latest.isAfter(now)) return;
      _latest[room.id.key]=requested;
      final posted=await _port.invokeMethod<bool>('observe',{
        ...sample(room,quiet:quiet),'requestedUs':requested.microsecondsSinceEpoch,
      });
      if (identical(selectedAt,_joined[room.id.key]) && identical(requested,_latest[room.id.key]) &&
          posted==true && !quiet && _members.contains(room.id.key) &&
          store.preference('liveAlertEnabled')==true && store.follows(room.id)) {
        _notices.add(room);
      }
    }
    catch (_) { /* An unavailable notification service cannot cancel refresh. */ }
  }
}
