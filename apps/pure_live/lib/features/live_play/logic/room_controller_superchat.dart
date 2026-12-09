part of 'room_controller.dart';

extension _RoomSuperChatAndBlocking on LiveRoomController {
  static bool _isMembership(LiveGift? gift) =>
      gift != null && (gift.kind == LiveGiftKind.membership || gift.kind == LiveGiftKind.subscription);

  void _markSuperChatsRead() {
    if (_disposed || unreadSuperChatCount == 0) return;
    _readSuperChats.addAll(_superChats);
    _notify();
  }

  /// D07.2: [message]'s card among the super chats ([membershipCard]) while
  /// "上舰和开会员进醒目留言" is on; nothing for other messages.
  void _addMembershipCard(LiveMessage message) {
    if (!membershipCards) return;
    final card = membershipCard(message, platform: _room.platform, now: _now());
    if (card == null) return;
    _addSuperChats([card]);
    _notify();
  }

  Future<void> _loadSuperChats(int epoch) async {
    try {
      final list = await site.getSuperChatMessage(roomId: _room.roomId);
      if (!_current(epoch)) return;
      _addSuperChats(list);
      _notify();
    } on Object catch (error) {
      developer.log('Super chats failed', name: 'LivePlay', error: error);
    }
  }

  void _addSuperChats(Iterable<LiveSuperChatMessage> incoming) {
    final now = _now();
    final next = _superChatHistory.toList();
    for (final card in incoming) {
      if (!next.any(card.isSameEventAs)) next.add(card);
    }
    next.sort((a, b) => a.startTime.compareTo(b.startTime));
    _superChatHistory = List.unmodifiable(
      next.skip(
        next.length > LiveRoomController.superChatHistoryLimit
            ? next.length - LiveRoomController.superChatHistoryLimit
            : 0,
      ),
    );
    _superChats = List.unmodifiable(_superChatHistory.where((sc) => sc.endTime.isAfter(now)));
    final retained = HashSet<LiveSuperChatMessage>.identity()..addAll(_superChatHistory);
    _readSuperChats.removeWhere((card) => !retained.contains(card));
    _scheduleSuperChatExpiry();
  }

  void _scheduleSuperChatExpiry() {
    _superChatTimer?.cancel();
    _superChatTimer = null;
    if (_superChats.isEmpty || _disposed) return;
    final next = _superChats.map((sc) => sc.endTime).reduce((a, b) => a.isBefore(b) ? a : b);
    final delay = next.difference(_now());
    _superChatTimer = Timer(delay.isNegative ? Duration.zero : delay + const Duration(milliseconds: 1), () {
      _superChatTimer = null;
      _addSuperChats(const []);
      _notify();
    });
  }

  void _clearSuperChats() {
    _superChatTimer?.cancel();
    _superChatTimer = null;
    _superChats = const [];
  }

  // ---- blocking ----

  Future<void> _blockUser(String userName) async {
    final name = userName.trim();
    if (name.isEmpty) return;
    await store.blockLists.add(BlockKind.user, name);
    chat.removeWhere((line) => line.message?.userName.trim().toLowerCase() == name.toLowerCase());
    _notify();
  }

  Future<bool> _blockKeyword(String keyword) async {
    final word = keyword.trim();
    if (word.isEmpty) return false;
    final added = await store.blockLists.add(BlockKind.keyword, word);
    final matcher = DanmakuBlockList(keywords: [word]);
    // D07.1: blocked words block the platform's gifts too.
    bool blockable(ChatLine line) =>
        line.kind == ChatLineKind.chat || (line.kind == ChatLineKind.gift && !(line.message?.isLocal ?? true));
    chat.removeWhere((line) => blockable(line) && matcher.matchesText(line.text));
    _notify();
    return added;
  }
}
