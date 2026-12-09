part of 'room_controller.dart';

extension _RoomDanmakuOps on LiveRoomController {
  void _setChat(ChatConnection value) {
    if (_chatConnection == value) return;
    _chatConnection = value;
    _notify();
  }

  void _dismissNameHint() {
    if (_disposed || _nameHintDismissed) return;
    _nameHintDismissed = true;
    _nameHintTimer?.cancel();
    _nameHintTimer = null;
    _notify();
  }

  bool get _signedIn => store.secrets.cookieFor(SiteIds.bilibili)?.trim().isNotEmpty ?? false;

  /// The Bilibili login changed (signed in from the hint, signed out, or
  /// renewed): fresh danmaku credentials for the new login, then the
  /// danmaku again, so the names come as the new login sees them (B06 c1).
  Future<void> _onLoginChanged(String platform) async {
    if (_disposed || platform != SiteIds.bilibili || _room.platform != SiteIds.bilibili) return;
    _notify();
    await _renewDanmaku('a login change');
  }

  /// Fresh danmaku arguments from the room entry (`getRoomDetail`; most
  /// platforms' light refresh has none), then the danmaku again: after a
  /// login change (B06 c1), a new broadcast, or a connection that ended
  /// (C01.6). A failed fetch reconnects with the arguments the room has.
  Future<void> _renewDanmaku(String why) async {
    final renewable = _stage == RoomStage.playing || (_stage == RoomStage.unplayable && _room.isLiveNow);
    // A retired broadcast deliberately has no arguments yet. Fetch before
    // applying the stricter connection guard that requires those arguments.
    if (!renewable || !_wantsDanmaku || _disposed) return;
    final epoch = _epoch;
    final revision = ++_danmakuRenewRevision;
    final broadcast = _room.broadcastId;
    bool current() => _current(epoch) && revision == _danmakuRenewRevision && _room.broadcastId == broadcast;
    if (danmakuSupported && site.id != SiteIds.iptv) {
      try {
        final fetched = site is LiveSiteSelectedRoomResolver
            ? await (site as LiveSiteSelectedRoomResolver).getSelectedRoomDetail(_room)
            : await site.getRoomDetail(roomId: _room.roomId);
        if (!current()) return;
        if (broadcast != null && fetched.broadcastId != null && fetched.broadcastId != broadcast) return;
        if (fetched.danmakuData case final Object data) _room = _room.copyWith(danmakuData: data);
      } on Object catch (error) {
        developer.log('Danmaku arguments after $why failed', name: 'LivePlay', error: error);
        if (!current()) return;
      }
    }
    if (current()) await _syncDanmaku(force: true);
  }

  /// Explains a platform-confirmed cookie refusal after guest recovery.
  /// Kuaishou keeps the stored cookie; it does not prove the login expired.
  void _onCookieRefused() {
    if (!_disposed) {
      toast?.call(cookieRecoveryMessage(site.id));
    }
  }

  Future<void> _setShowGifts({required bool show}) async {
    if (showGifts == show) return;
    await _guard(() => store.settings.set(Settings.showChatGifts, show), 'gift switch');
    // At once for this room; the others hear it from the setting.
    _onShowGifts(show);
  }

  void _onShowGifts(bool show) {
    if (_disposed) return;
    if (!show) {
      chat.removeWhere((line) => line.kind == ChatLineKind.gift);
      _gifts.clear();
    }
    _notify();
  }

  /// A08.12: on, the platform's gift lines below "值钱" go (local gifts
  /// stay); off, the next gifts show whatever they are worth.
  void _onGiftTier(bool valuableOnly) {
    if (_disposed || !valuableOnly) return;
    chat.removeWhere(
      (line) =>
          line.kind == ChatLineKind.gift &&
          !(line.message?.isLocal ?? true) &&
          (line.message?.gift?.tier ?? LiveGiftTier.normal) == LiveGiftTier.normal,
    );
  }

  /// D07.2: off, the membership cards leave the super chats at once (the
  /// lines in the chat list stay); on, the next memberships get one.
  void _onMembershipCards(bool on) {
    if (_disposed || on || !_superChatHistory.any(isMembershipCard)) return;
    _superChatHistory = List.unmodifiable(_superChatHistory.where((superChat) => !isMembershipCard(superChat)));
    _superChats = List.unmodifiable(_superChats.where((superChat) => !isMembershipCard(superChat)));
    _readSuperChats.removeWhere(isMembershipCard);
    _scheduleSuperChatExpiry();
    _notify();
  }

  bool get _wantsDanmaku =>
      !isArchive &&
      !_danmakuSuspended &&
      (store.settings.get(Settings.enableDanmakuDisplay) || store.settings.get(Settings.enablePipDanmaku));

  Future<void> _setDanmakuSuspended({required bool suspended}) async {
    if (_disposed || _danmakuSuspended == suspended) return;
    _danmakuSuspended = suspended;
    await _syncDanmaku();
  }

  /// The room has a stream, or is on air and only its stream is withheld
  /// (U.2g c11), and the platform gave danmaku arguments: its danmaku
  /// connects. A room without arguments (an AcFun paid show) stays idle
  /// instead of failing the connection (E05.4), as multi-view does.
  bool get _danmakuStage =>
      (_stage == RoomStage.playing || (_stage == RoomStage.unplayable && _room.isLiveNow)) && _room.danmakuData != null;

  Future<void> _syncDanmaku({bool force = false}) async {
    if (_disposed) return;
    if (isArchive) {
      await danmaku.close();
      _setChat(_archive?.supportsDanmaku == true ? ChatConnection.connected : ChatConnection.unsupported);
      return;
    }
    if (!_danmakuStage || !_wantsDanmaku || site.id == SiteIds.iptv) {
      _setChat(ChatConnection.idle);
      await danmaku.close();
      return;
    }
    if (!danmakuSupported) {
      _setChat(ChatConnection.unsupported);
      if (!_unsupportedShown) {
        _unsupportedShown = true;
        _system(i18n('live_play_danmaku_unsupported'));
      }
      return;
    }
    if (!force && danmaku.status != DanmakuStatus.idle && danmaku.status != DanmakuStatus.closed) return;
    final epoch = ++_danmakuEpoch;
    _maskedChats = 0;
    _namedChats = 0;
    _setChat(ChatConnection.connecting);
    if (_room.isRecord) _system(i18n('recording_mode_notice'));
    _system(i18n('connect_danmaku_server'));
    try {
      final budget = switch (danmaku) {
        DanmakuStartupBudget(:final startupBudget) when startupBudget > danmakuStartTimeout => startupBudget,
        _ => danmakuStartTimeout,
      };
      await danmaku.connect(_room.danmakuData).timeout(budget);
      if (epoch == _danmakuEpoch && !_disposed && danmaku.isConnected) _setChat(ChatConnection.connected);
    } on TimeoutException {
      if (epoch != _danmakuEpoch || _disposed) return;
      await danmaku.close();
      _setChat(ChatConnection.timedOut);
      _system(i18n('danmaku_connection_timeout'));
    } on Object catch (error, stackTrace) {
      if (epoch != _danmakuEpoch || _disposed) return;
      developer.log('Danmaku start failed', name: 'LivePlay', error: error, stackTrace: stackTrace);
      await danmaku.close();
      _setChat(ChatConnection.failed);
      _system(i18n('live_play_danmaku_connect_failed'));
    }
  }

  void _onDanmaku(DanmakuEvent event) {
    if (_interrupted || isArchive) return;
    if (_disposed) return;
    switch (event) {
      case DanmakuReady():
        _setChat(ChatConnection.connected);
        _system(i18n('danmaku_connected'));
      case DanmakuReceived(:final message):
        _onMessage(message);
      case DanmakuReconnecting(:final reason):
        _setChat(ChatConnection.connecting);
        _system(interruptionText(reason));
      case DanmakuClosed(:final reason):
        _setChat(ChatConnection.failed);
        _system(closeText(reason));
    }
  }

  /// A message from the platform. Chat, notices, gifts and retractions only
  /// change [chat], which tells the list itself (B08); the room's listeners
  /// hear of what they show: the super chats and [nameHint].
  void _onMessage(LiveMessage message) {
    switch (message.type) {
      case LiveMessageType.chat:
        // B06: the names tell whether this connection is a guest's
        // ([nameHint]); 3.x added a system line here every connection.
        if (_room.platform == SiteIds.bilibili && message.userName.trim().isNotEmpty) {
          final masked = BilibiliDanmakuProtocol.isMaskedName(message.userName);
          if (masked) {
            _maskedChats++;
          } else {
            _namedChats++;
          }
          // The hint turns at the last masked name it waits for, or at the
          // first full name after them.
          if (masked
              ? _maskedChats == LiveRoomController.maskedChatsForExpiredLogin && _namedChats == 0
              : _namedChats == 1 && _maskedChats >= LiveRoomController.maskedChatsForExpiredLogin) {
            if (masked && !_nameHintDismissed) {
              _nameHintTimer ??= Timer(const Duration(seconds: 8), dismissNameHint);
            }
            _notify();
          }
        }
        switch (_filter.judge(message)) {
          case DanmakuVerdict.shown:
            break;
          case DanmakuVerdict.blocked || DanmakuVerdict.repeated || DanmakuVerdict.similar:
            blocked.add();
            return;
          case DanmakuVerdict.duplicate:
            return;
        }
        chat.add(ChatLine.chat(message));
        _flying.add(message);
      case LiveMessageType.online:
        _applyAudience(message.data);
      case LiveMessageType.roomInfo:
        if (message.data case final LiveRoomInfoUpdate update) {
          final key = '${update.broadcastId}:${update.section.name}';
          final previous = _roomInfoVersions[key];
          if (previous != null && update.version > 0 && update.version <= previous) return;
          if (_roomInfoVersions.length >= 32 && !_roomInfoVersions.containsKey(key)) _roomInfoVersions.clear();
          _roomInfoVersions[key] = update.version;
          _room = _room.copyWith(broadcastInfo: update.applyTo(_room.broadcastInfo));
          _notify();
        }
      case LiveMessageType.superChat:
        if (message.data case final LiveSuperChatMessage superChat) {
          _addSuperChats([superChat]);
          chat.add(ChatLine.superChat(superChat));
          _notify();
        }
      case LiveMessageType.retraction:
        if (message.data case final LiveRetraction retraction) {
          chat.retract(retraction);
          _retractions.add(retraction);
        }
      case LiveMessageType.notice:
        if (message.message.trim().isEmpty || !_notices.accepts(message.message)) return;
        final line = ChatLine.notice(message);
        chat.add(line);
        if (message.data == LiveNoticeKind.presence) _expirePresence(line);
        // D07.2: a subscription's notice stays the list's one line; with
        // "上舰和开会员进醒目留言" it is a card among the super chats too.
        _addMembershipCard(message);
      case LiveMessageType.gift:
        // B-21: a line in the chat list, not on the video; the switch hides
        // them, and then nothing is filtered or merged (D07.1 c5). D07.1:
        // blocked viewers and words and the duplicate gate apply; a combo is
        // one line, and the lines are limited. A08.12: the valuable ones fly
        // too with "飞行弹幕显示礼物", which does not need the list's switch.
        final list = showGifts;
        final fly = flyGifts;
        // D07.2: a guard or another membership is also a card among the
        // super chats (its own switch, whatever the list shows); the list
        // keeps the gift line, so the event is one line there, never a gift
        // line and a super chat line.
        final card = membershipCards && _RoomSuperChatAndBlocking._isMembership(message.gift);
        if ((!list && !fly && !card) || message.message.trim().isEmpty) return;
        switch (_filter.judge(message)) {
          case DanmakuVerdict.shown:
            break;
          case DanmakuVerdict.blocked:
            // A blocked gift counts too ("本场已屏蔽 N 条", D02.2 c4).
            blocked.add();
            return;
          case DanmakuVerdict.duplicate || DanmakuVerdict.repeated || DanmakuVerdict.similar:
            return;
        }
        if (card) _addMembershipCard(message);
        if (list) {
          _gifts.minTier = store.settings.get(Settings.chatGiftsAboveTier)
              ? LiveGiftTier.valuable
              : LiveGiftTier.normal;
          _gifts.add(message);
        }
        if (fly) _giftFlights.add(message);
    }
  }

  ChatLine? _addLocal(LiveMessage message, {required bool fly}) {
    if (_disposed || message.message.trim().isEmpty) return null;
    final line = message.type == LiveMessageType.gift ? ChatLine.gift(message) : ChatLine.chat(message);
    chat.add(line);
    if (fly) _flying.add(message);
    chat.flush();
    return line;
  }

  ChatLine? _replaceLocal(ChatLine line, LiveMessage message) {
    if (_disposed) return null;
    final current = line.latest;
    var next = ChatLine.gift(message, revision: current.revision + 1);
    if (!chat.replace(current, next)) {
      next = ChatLine.gift(message);
      chat.add(next);
    }
    chat.flush();
    return next;
  }

  void _replayLocal(List<LiveMessage> messages) {
    if (_disposed || _localReplayed) return;
    _localReplayed = true;
    chat
      ..addOldest([
        for (final message in messages)
          if (message.message.trim().isNotEmpty) ChatLine.chat(message),
      ])
      ..flush();
  }

  /// Takes a viewer activity line back after it has been read: the room's
  /// website shows these briefly, not as chat history.
  void _expirePresence(ChatLine line) {
    late final Timer timer;
    timer = Timer(const Duration(seconds: 6), () {
      _presenceTimers.remove(timer);
      if (!_disposed) {
        // A paused list may retain a line after live-feed eviction. Its own
        // tombstone survives the feed's bounded removal predicate history.
        line.removed = true;
        chat.removeWhere((shown) => identical(shown, line));
      }
    });
    _presenceTimers.add(timer);
  }

  void _system(String text) {
    if (!_statusLines.accepts(text)) return;
    chat.add(ChatLine.system(text));
  }

  /// An audience figure from the danmaku (3.x `updateRuntimeAudience`).
  void _applyAudience(Object? data) {
    if (data is LiveVipCount) {
      if (_room.platform == SiteIds.douyu &&
          _room.isLiveNow &&
          _danmakuStage &&
          data.value >= 0 &&
          _vipCount != data.value) {
        _vipCount = data.value;
        _notify();
      }
      return;
    }
    final update = switch (data) {
      final LiveAudienceUpdate update => update,
      final num value => LiveAudienceUpdate(
        kind: _room.platform == SiteIds.bilibili
            ? LiveAudienceMetricKind.popularity
            : LiveAudienceMetricKind.onlineViewers,
        value: value.toInt(),
      ),
      _ => null,
    };
    if (update == null || update.value < 0) return;
    final text = '${update.value}';
    final candidate = switch (update.kind) {
      LiveAudienceMetricKind.popularity => _room.copyWith(
        popularity: text,
        watching: text,
        audienceMetricType: AudienceMetricType.popularity,
      ),
      LiveAudienceMetricKind.onlineViewers => _room.copyWith(onlineViewers: text),
      LiveAudienceMetricKind.totalViewers => _room.copyWith(totalViewers: text),
    };
    _room = candidate.withAudienceFallbackFrom(_room);
    _notify();
  }
}
