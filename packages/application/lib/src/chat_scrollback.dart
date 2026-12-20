part of 'conversation.dart';

/// The user owns a bounded view of an earlier position, even after those
/// lines have left the live buffer. A missing slot is a real withdrawal,
/// not an eviction. No second copy of the message text is kept.
final class ChatScrollback {
  ChatScrollback._(this._session,Iterable<ChatEvent> rows,int limit)
      :_slots=List<ChatEvent?>.of(rows.take(limit),growable:false) {
    for (var i=0;i<_slots.length;i++) {
      final series=ChatSession._giftKey(_slots[i]!);
      if (series!=null) _giftSlots[series]=i;
    }
  }
  // A held view never reorders or inserts slots. Keep an index only for
  // visible combos, independent of the current transcript's evictions.
  final _giftSlots=<(String,Object),int>{};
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
    _giftSlots.clear();
    _slots.fillRange(0,_slots.length,null);
  }

  void _remove(bool Function(ChatEvent) remove) {
    for (var i=0;i<_slots.length;i++) {
      final value=_slots[i];
      if (value!=null && remove(value)) {
        final key=ChatSession._giftKey(value);
        if (key!=null) _giftSlots.remove(key);
        _slots[i]=null;
      }
    }
  }

  void _supplement((String,Object) series,ChatEvent Function(ChatEvent) fill) {
    final i=_giftSlots[series];
    if (i!=null) _slots[i]=fill(_slots[i]!);
  }

  void _incoming(ChatEvent event,(String,Object)? series) {
    if (series!=null) {
      final i=_giftSlots[series];
      if (i!=null) {
        _slots[i]=event;
        return;
      }
    } else if (event.kind==ChatKind.local && event.id.isNotEmpty) {
      for (var i=0;i<_slots.length;i++) {
        final old=_slots[i];
        if (old!=null && old.kind==ChatKind.local && old.id==event.id) {
          _slots[i]=event;
          return;
        }
      }
    }
    if (!event.replayed && event.kind!=ChatKind.system && event.kind!=ChatKind.local) _unseen++;
  }
}
