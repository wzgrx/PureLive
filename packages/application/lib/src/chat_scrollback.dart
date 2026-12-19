part of 'conversation.dart';

/// The user owns a bounded view of an earlier position, even after those
/// lines have left the live buffer. A missing slot is a real withdrawal,
/// not an eviction. No second copy of the message text is kept.
final class ChatScrollback {
  ChatScrollback._(this._session,Iterable<ChatEvent> rows,int limit)
      :_slots=List<ChatEvent?>.of(rows.take(limit),growable:false);
  ChatSession? _session;
  final List<ChatEvent?> _slots;
  bool belongsTo(ChatSession session)=>identical(session,_session);
  int get length=>_slots.length;
  ChatEvent? operator [](int index)=>_slots[index];
  int _unseen=0;
  int get unseen=>_unseen;
  Iterable<ChatEvent> get remaining=>_slots.whereType<ChatEvent>();

  void release() {
    _session?._readers.remove(this);
    _session=null;
    _slots.fillRange(0,_slots.length,null);
  }

  void _remove(bool Function(ChatEvent) remove) {
    for (var i=0;i<_slots.length;i++) {
      final value=_slots[i];
      if (value!=null && remove(value)) {
        _slots[i]=null;
      }
    }
  }

  void _supplement(ChatEvent Function(ChatEvent) fill) {
    for (var i=0;i<_slots.length;i++) {
      final before=_slots[i];
      if (before==null || before.gift==null) continue;
      final after=fill(before);
      if (!identical(before,after)) {
        _slots[i]=after;
      }
    }
  }

  void _incoming(ChatEvent event,(String,Object)? series) {
    final local=event.kind==ChatKind.local && event.id.isNotEmpty;
    if (series!=null || local) {
      for (var i=0;i<_slots.length;i++) {
        final old=_slots[i];
        if (old==null) continue;
        if (series!=null ? ChatSession._giftKey(old)==series :
            old.kind==ChatKind.local && old.id==event.id) {
          _slots[i]=event;
          return;
        }
      }
    }
    if (!event.replayed && event.kind!=ChatKind.system && event.kind!=ChatKind.local) _unseen++;
  }
}
