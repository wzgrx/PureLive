part of 'recorder.dart';

/// One filtered subscription per recording attempt, independent of the player.
/// It is opened lazily by the archive after the first media block.
Stream<ChatEvent> _recordChat(LiveChat? source,RoomId room,Library store,bool paid,Room playback,
    {Stream<String>? profileChanges}) {
  // Pin subsequent retries to this file's first programme.
  final target=source?.addressFor(playback);
  late final StreamController<ChatEvent> out;
  StreamSubscription<ChatEvent>? incoming;
  StreamSubscription<String>? profileEvents;
  bool pendingOpen=false;
  Timer? retry;
  bool ended=false;
  int generation=0,misses=0;
  final joins=ChatJoinBudget();
  final receipts=ChatReceipts(capacity:4096,maxSeries:256);
  final cards=<ChatEvent>[];
  ChatFilter? filter;
  void deliver(ChatEvent e) {
    if (ended) return;
    if (e.kind==ChatKind.connected) {
      joins.reset();
      return;
    }
    if (e.kind==ChatKind.deletion) {
      receipts.withdraw(e);
      // Forward the control event even for a text-only recording. The
      // archive can still discard pending rows. Keep the separate recent
      // highlight window to reject a reconnect replay without an ID.
      if (e.clearRoom || e.id.isNotEmpty || e.senderId.isNotEmpty) out.add(e);
      return;
    }
    if (e.bulletin!=null || e.replayed || e.text.isEmpty) return;
    if (e.kind!=ChatKind.text && !(paid &&
        (e.kind==ChatKind.highlight || e.kind==ChatKind.gift))) return;
    final accepted=receipts.accept(e);
    if (accepted==null) return;
    e=accepted;
    if (e.kind==ChatKind.highlight) {
      if (cards.any(e.sameHighlight)) return;
      cards.add(e);
      if (cards.length>256) cards.removeAt(0);
    }
    if (filter?.recordable(e)!=true) {
      // A second copy can reveal an excluded sender after the first
      // delivery has entered the XML queue. Never rewrite committed bytes.
      final removal=e.rejectedGiftRun;
      if (removal!=null) out.add(removal);
      return;
    }
    if (e.gift?.detailsOnly==true) {
      out.add(e);
      return;
    }
    misses=0;
    out.add(e);
  }
  late void Function() connect;
  void lost(int ticket,[Object? reason]) {
    if (ended || out.isClosed || generation!=ticket) return;
    generation++;
    final old=incoming;
    incoming=null;
    old?.cancel().ignore();
    // A temporary refusal can be retried up to the provider's limit.
    // Unavailability with no retry policy remains terminal, except when
    // this same programme explicitly paused and can still resume.
    final fatal=reason is Failure && (
        const {Problem.login,Problem.unsupported,Problem.cancelled}.contains(reason.kind) ||
        reason.kind==Problem.unavailable && reason.joinRetryLimit==null &&
            reason.roomDetails?.facts?.paused!=true);
    // A provider can explicitly retire just the chat. Close only the
    // sidecar, preserving the reason and every already delivered row.
    if (reason is Failure && (joins.exhausted(reason) ||
        target!=null && reason.kind==Problem.offline)) {
      out.addError(reason);
      unawaited(out.close());
      return;
    }
    if (fatal || source==null) {
      out.addError(const Failure(Problem.unavailable,'当前来源没有可录制的弹幕'));
      unawaited(out.close());
      return;
    }
    out.addError(const Failure(Problem.transport,'弹幕连接中断，部分消息可能缺失'));
    final seconds=reason is Failure && reason.kind==Problem.throttled?60:
        [2,5,10,20,30][misses.clamp(0,4)];
    misses++;
    retry=Timer(Duration(seconds:seconds),connect);
  }
  connect=() {
    if (ended || out.isClosed) return;
    if (out.isPaused) {pendingOpen=true;return;}
    pendingOpen=false;
    final ticket=++generation;
    if (source==null) {lost(ticket);return;}
    try {
      filter??=ChatFilter(store);
      final sub=source.openChat(room,target).listen((e) {
        if (generation!=ticket || ended) return;
        try { deliver(e); } catch (_) {
          out.addError(const Failure(Problem.malformed,'部分弹幕未能保存'));
        }
      },onDone:()=>lost(ticket),onError:(Object error)=>lost(ticket,error),cancelOnError:true);
      if (ended || ticket!=generation) {
        sub.cancel().ignore();
      } else {
        incoming=sub;
        if (out.isPaused) sub.pause();
      }
    } catch (e) {
      lost(ticket,e);
    }
  };
  // An account change only replaces the chat reader. Keep the recording
  // clock, first programme target and receipt window for this file.
  void requestReader() {
    final ticket=++generation;
    retry?.cancel();
    final previous=incoming;
    incoming=null;
    previous?.cancel().ignore();
    pendingOpen=false;
    scheduleMicrotask(() {
      if (!ended && ticket==generation) connect();
    });
  }

  out=StreamController<ChatEvent>(
    onListen:() {
      profileEvents=profileChanges?.listen((site) {
        if (site!=room.source || ended || out.isClosed) return;
        misses=0;
        joins.reset();
        requestReader();
      });
      requestReader();
    },
    onPause:()=>incoming?.pause(),
    onResume:() {
      if (pendingOpen) {connect();} else {incoming?.resume();}
    },
    onCancel:() async {
      ended=true;
      generation++;
      retry?.cancel();
      final watch=profileEvents;
      profileEvents=null;
      final reader=incoming;
      incoming=null;
      receipts.clear();
      cards.clear();
      // Cancel both immediately. Waiting for the profile stream must
      // not keep the old reader alive past the XML writer's close budget.
      Future<void> cancel(StreamSubscription<dynamic> sub) async {
        try { await sub.cancel().timeout(const Duration(seconds:2)); } catch (_) {}
      }
      await Future.wait<void>([if (watch!=null) cancel(watch),if (reader!=null) cancel(reader)]);
    },
  );
  return out.stream;
}
