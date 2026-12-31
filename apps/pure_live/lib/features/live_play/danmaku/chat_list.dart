import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/chat_feed.dart';
import 'package:pure_live/features/live_play/danmaku/chat_text.dart';
import 'package:pure_live/features/live_play/danmaku/fan_badge.dart';
import 'package:pure_live/features/live_play/danmaku/gift_line.dart';
import 'package:pure_live/features/live_play/danmaku/message_panel.dart';
import 'package:pure_live/features/live_play/layout/room_view_memory.dart';
import 'package:pure_live/features/live_play/local_interaction/local_chat_line.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_scope.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/danmaku/chat_list_settings.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';
import 'package:pure_live/shared/images.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/chat_translation_support.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

part 'chat_list_helpers.dart';
part 'chat_list_line_view.dart';
part 'chat_list_states.dart';

/// The chat list (3.x `DanmakuListView`): follows new lines while at the
/// bottom; scrolled up it stays put and offers "N 条新弹幕" (3.x's button).
/// A long press or right click on a message opens copy and block; a double
/// tap copies it.
///
/// B08: it listens to the room's [ChatFeed] (at most once a frame) rather
/// than to the whole room. The list is reversed, the newest line at the
/// bottom as index 0, so following needs no jump, and a line already built
/// is not built again. From the moment a finger drags it, or it is moved
/// away from the bottom, it holds the lines it shows (3.x's snapshot: they
/// stay where they are, new ones are counted) and follows the feed again
/// when a scroll ends at the bottom or "N 条新弹幕" is pressed.
class ChatList extends ConsumerStatefulWidget {
  /// Creates the list.
  const new({
    required this.controller,
    this.onTouched,
    this.memory,
    this.buttonInset = 0,
    this.active = true,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// How much further from the right the new-messages button sits: clear of
  /// the composer's star on the list (A07.17 c3).
  final double buttonInset;

  /// Called when the user touches the list (clears the tab's count).
  final VoidCallback? onTouched;

  /// Where the list keeps the lines it held and its place when the page
  /// builds it anew (leaving the fullscreen, B09 c4); null: it starts at
  /// the newest line.
  final RoomViewMemory? memory;

  /// Whether the list is on screen (its tab is the one shown, no details
  /// cover it, the column is not folded away). Off screen it keeps the
  /// feed's lines for the moment it comes back, but does not rebuild: a
  /// busy room's list used to be rebuilt and repainted in frames nobody
  /// looked at, in the budget the flying danmaku needed.
  final bool active;

  @override
  ConsumerState<ChatList> createState() => _ChatListState();
}

class _ChatListState extends ConsumerState<ChatList> {
  /// This close to the newest line the list is at the bottom.
  static const double _bottomSlack = 24;

  /// The most often a burst hands the list the feed's lines (15 times a
  /// second): a room sending 200 messages a second used to rebuild, lay out
  /// and repaint the whole list in every frame, against the frame the flying
  /// danmaku needed. Two lines or fewer since the last batch still show at
  /// once, so a quiet room reads exactly as before.
  static const Duration _leastBetween = Duration(milliseconds: 66);

  /// The largest quiet arrival batch, kept visible on its next frame.
  static const int _burst = 2;

  late final ScrollController _scroll;

  /// Lines added since the list last showed the newest one.
  final ValueNotifier<int> _unseen = ValueNotifier(0);

  /// Each line's widget, made once for the list's look (its style, names,
  /// gift options and text size and spacing, A08.15) and emoticons, with
  /// the message it was made for: the same widget is not built again when
  /// the list rebuilds (B08), and a line whose message was replaced (D07.1's
  /// combo count, A08.11 c4) is.
  final Expando<(ChatLineView, LiveMessage?)> _views = Expando('chat line views');

  /// The lines shown, oldest first: the feed's while following, else the
  /// ones that were shown when the list stopped following. A new batch
  /// rebuilds only the list, not the hint above it.
  final ValueNotifier<List<ChatLine>> _shown = ValueNotifier(const []);
  bool _following = true;
  int _seen = 0;
  int _removals = 0;
  int _replacements = 0;
  bool _hasSnapshotContent = false;
  EmoteTable _emotes = EmoteTable.empty;

  /// Whether the list is on screen ([ChatList.active]).
  late bool _active = widget.active;

  /// The feed changed and the list has not been handed the lines yet.
  bool _stale = false;

  /// Waits out [_leastBetween] after a busy batch.
  Timer? _flush;

  /// Frame timestamp and monotonic stopwatch of the last live-following push,
  /// enforcing [_leastBetween] even on sustained 1–2 msg/frame rooms while
  /// keeping quiet rooms instant.
  Duration? _lastShownAt;
  Stopwatch? _sinceShown;

  /// What the list shows of the room besides its lines.
  late _RoomFacts _facts;

  ChatFeed get _feed => widget.controller.chat;

  @override
  void initState() {
    super.initState();
    // B09 c4: back where it was left (the memory is the page's; the offset
    // is not left to the page storage, which keys by place in the tree).
    final held = widget.memory?.chatList;
    final restore = held != null && identical(held.feed, widget.controller.chat);
    _scroll = ScrollController(initialScrollOffset: restore ? held.offset : 0, keepScrollOffset: false)
      ..addListener(_onScroll);
    _attach(widget.controller, held: restore ? held : null);
  }

  @override
  void deactivate() {
    // Leaving the tree (the fullscreen, another layout, another tab): what
    // it held, for the list built in its place.
    final memory = widget.memory;
    if (memory != null) {
      memory.chatList = _following || !_scroll.hasClients
          ? null
          : ChatListMemory(feed: _feed, shown: _shown.value, seen: _seen, removals: _removals, offset: _scroll.offset);
    }
    super.deactivate();
  }

  @override
  void didUpdateWidget(ChatList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detach(oldWidget.controller);
      _following = true;
      _attach(widget.controller);
    }
    if (widget.active != _active) {
      _active = widget.active;
      if (!_active) {
        _flush?.cancel();
        _flush = null;
      } else if (_stale) {
        // Back on screen: the lines it missed in one batch, not one per frame.
        _flush?.cancel();
        _flush = null;
        // After the frame: the lines are the list's to show, not the build's.
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted && _active) _show();
        });
      }
    }
  }

  @override
  void dispose() {
    _flush?.cancel();
    _detach(widget.controller);
    _scroll.dispose();
    _unseen.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _attach(LiveRoomController controller, {ChatListMemory? held}) {
    controller.addListener(_onRoom);
    controller.chat.addListener(_onLines);
    _stale = false;
    _lastShownAt = null;
    _sinceShown = null;
    _replacements = held == null ? controller.chat.replacements : -1;
    if (held != null) {
      // Holding the lines it showed: removals since apply, new lines count.
      _following = false;
      _setShown(held.shown);
      _seen = held.seen;
      _removals = held.removals;
      _onLines();
    } else {
      _setShown(controller.chat.lines);
      _seen = controller.chat.added;
      _removals = controller.chat.removals;
      _unseen.value = 0;
    }
    _facts = _RoomFacts.of(controller);
    // The platform's bundled emoticons (M13.16), read once per platform.
    final library = ref.read(emoteLibraryProvider);
    final platform = controller.site.id;
    _emotes = library.tableOf(platform);
    if (_emotes.codes.isEmpty) {
      unawaited(
        library.load(platform).then((table) {
          if (mounted && identical(widget.controller, controller) && table.codes.isNotEmpty) {
            setState(() => _emotes = table);
          }
        }),
      );
    }
  }

  void _detach(LiveRoomController controller) {
    _flush?.cancel();
    _flush = null;
    _lastShownAt = null;
    _sinceShown = null;
    controller.removeListener(_onRoom);
    controller.chat.removeListener(_onLines);
  }

  /// The room changed: the list rebuilds only for what it shows of it.
  void _onRoom() {
    if (!mounted) return;
    final facts = _RoomFacts.of(widget.controller);
    if (facts != _facts) setState(() => _facts = facts);
  }

  /// The feed changed (at most once a frame): the lines are handed to the
  /// list now while the room is quiet, or in the next slice while it is
  /// busy (see [_leastBetween]), and never while the list is off screen.
  void _onLines() {
    if (!mounted) return;
    _stale = true;
    _flushSoon();
  }

  /// Hands the list the feed's lines as soon as its budget allows: at once
  /// while the room is quiet, in the next slice while it is busy.
  void _flushSoon() {
    if (!mounted || !_active || !_stale) return;
    final feed = _feed;
    final pending = feed.added - _seen;
    final hasFreshLocal = pending > 0 && _hasFreshLocalLine(feed.lines, pending);
    final mustShowNow =
        !_hasSnapshotContent || hasFreshLocal || feed.removals != _removals || feed.replacements != _replacements;
    if (!mustShowNow && !_following) {
      // New arrivals do not change held rows: only their independent label.
      _flush?.cancel();
      _flush = null;
      _stale = false;
      _unseen.value = feed.added - _seen;
      return;
    }
    final frameNow = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final last = _lastShownAt;
    final elapsed = last == null ? null : frameNow - last;
    final wallElapsed = _sinceShown?.elapsed;
    final cooledDown =
        elapsed == null ||
        elapsed >= _leastBetween ||
        (elapsed == Duration.zero && wallElapsed != null && wallElapsed >= _leastBetween);
    // First content, redactions, gift revisions, and quiet arrivals after
    // [_leastBetween] keep their original next-frame semantics. Sustained
    // streams (even 1-2 msgs/frame) wait out the 15 Hz paint budget.
    if (mustShowNow || (feed.added - _seen <= _burst && cooledDown)) {
      _flush?.cancel();
      _flush = null;
      _show();
      return;
    }
    if (_flush != null) return;
    final wait = elapsed != null && elapsed > Duration.zero && elapsed < _leastBetween
        ? _leastBetween - elapsed
        : _leastBetween;
    final target = (last != null && elapsed != null && elapsed < _leastBetween ? last : frameNow) + _leastBetween;
    // A busy room: one batch every [_leastBetween], between frames, while
    // the flying danmaku is drawn — the list's rebuild and repaint land in
    // frames of their own. The timer's own batch always shows, so the lines
    // never wait behind a room that keeps sending.
    _flush = Timer(wait, () {
      _flush = null;
      if (mounted && _active) _show(shownAt: target);
    });
  }

  bool _hasFreshLocalLine(List<ChatLine> lines, int pending) {
    final start = (lines.length - pending).clamp(0, lines.length);
    for (var i = lines.length - 1; i >= start; i--) {
      final message = lines[i].message;
      if (message != null && message.isLocal) return true;
    }
    return false;
  }

  void _setShown(List<ChatLine> lines) {
    if (identical(lines, _shown.value)) return;
    _hasSnapshotContent = lines.any((line) {
      if (line.kind == ChatLineKind.system) return false;
      final message = line.message;
      return message == null || !LocalProfile.replayedIn(message);
    });
    _shown.value = lines;
  }

  /// Hands the list the lines of the feed (or of what it held).
  void _show({Duration? shownAt}) {
    if (!mounted || !_active) return;
    _stale = false;
    final feed = _feed;
    _replacements = feed.replacements;
    if (_following) {
      final frameNow = SchedulerBinding.instance.currentSystemFrameTimeStamp;
      _lastShownAt = shownAt != null && shownAt > frameNow ? shownAt : frameNow;
      (_sinceShown ??= Stopwatch())
        ..reset()
        ..start();
      final lines = feed.lines;
      _setShown(lines);
      _removals = feed.removals;
      _seen = feed.added;
      return;
    }
    // Held: a merged gift shows its new count where it is (D07.1); taken-back
    // and blocked lines still go, also those the feed has already let go of
    // (3.x); new ones are counted.
    if (_shown.value.any((line) => line.replacement != null)) {
      _setShown([for (final line in _shown.value) line.latest]);
    }
    if (feed.removals != _removals) {
      final tests = feed.removalsSince(_removals) ?? const [];
      _removals = feed.removals;
      _setShown([
        for (final line in _shown.value)
          if (!line.removed && !tests.any((test) => test(line))) line,
      ]);
    }
    _unseen.value = feed.added - _seen;
  }

  /// What the list says before its first message, or null for the list.
  Widget? _emptyState(List<ChatLine> lines) {
    final controller = widget.controller;
    if (controller.stage == RoomStage.offline) return RoomNoticeState(room: controller.room);
    final last = lines.isEmpty ? null : lines.last.text;
    return switch (controller.chatConnection) {
      ChatConnection.idle => null,
      ChatConnection.connecting => ChatListState(
        key: const ValueKey('live-play-chat-connecting'),
        busy: true,
        title: last ?? i18n('connect_danmaku_server'),
      ),
      ChatConnection.connected => ChatListState(
        key: const ValueKey('live-play-chat-quiet'),
        icon: AppIcons.chatEmpty,
        title: i18n('live_play_chat_empty'),
        subtitle: i18n('live_play_chat_empty_desc'),
      ),
      ChatConnection.timedOut => ChatListState(
        key: const ValueKey('live-play-chat-timeout'),
        icon: AppIcons.danmakuTimeout,
        title: i18n('live_play_chat_timeout'),
        subtitle: i18n('live_play_chat_timeout_desc'),
        action: i18n('live_play_chat_reconnect'),
        actionIcon: AppIcons.refresh,
        onAction: () => unawaited(controller.reconnectDanmaku()),
      ),
      ChatConnection.failed => ChatListState(
        key: const ValueKey('live-play-chat-failed'),
        icon: AppIcons.danmakuTimeout,
        title: last ?? i18n('live_play_danmaku_connect_failed'),
        action: i18n('live_play_chat_reconnect'),
        actionIcon: AppIcons.refresh,
        onAction: () => unawaited(controller.reconnectDanmaku()),
      ),
      ChatConnection.unsupported => ChatListState(
        key: const ValueKey('live-play-chat-unsupported'),
        icon: AppIcons.danmakuUnavailable,
        title: i18n(
          'live_play_chat_unsupported',
          args: {'platform': platformName(controller.site.id, fallback: controller.site.name)},
        ),
        subtitle: i18n('live_play_chat_unsupported_desc'),
      ),
    };
  }

  /// Reversed: 0 is the newest line.
  bool get _atBottom => !_scroll.hasClients || _scroll.position.pixels <= _bottomSlack;

  void _onScroll() {
    if (_following && !_atBottom) _hold();
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification && notification.dragDetails != null) {
      // A finger on the list: the lines under it stay where they are.
      _hold();
    } else if (notification is ScrollEndNotification && _atBottom) {
      _follow();
    }
    return false;
  }

  /// Stops following: the lines shown stay, new ones are counted.
  void _hold() {
    if (!_following) return;
    setState(() => _following = false);
    _removals = _feed.removals;
    _unseen.value = _feed.added - _seen;
  }

  /// Follows the feed again, from its newest line.
  void _follow() {
    if (_following) return;
    setState(() => _following = true);
    _flush?.cancel();
    _flush = null;
    _stale = false;
    _lastShownAt = null;
    _sinceShown = null;
    _setShown(_feed.lines);
    _replacements = _feed.replacements;
    _removals = _feed.removals;
    _seen = _feed.added;
    _unseen.value = 0;
  }

  void _toBottom() {
    _follow();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  ChatLineView _view(
    ChatLine line,
    ChatListStyle style, {
    required bool names,
    required GiftLineRoom room,
    required bool yuan,
    required ChatSizing sizing,
    required Map<String, MarkedChatUser> marks,
    required TranslationHost translationHost,
  }) {
    final platform = room.platform;
    final userMark = markedChatUser(marks, platform, line.message);
    final translationOnTop = translationHost.preferences.chatTargetOnTop;
    final chatDisplayMode = translationHost.preferences.chatDisplayMode;
    String? translatedText;
    if (translationHost.preferences.enabled && chatDisplayMode != TranslationDisplayMode.sourceOnly) {
      final roomKey = widget.controller.room.identityKey;
      if (line.kind == ChatLineKind.superChat && line.superChat != null) {
        if (translationHost.preferences.translateSuperChat) {
          final presId = superChatPresentationId(line.superChat!);
          final existing = translationHost.lookupMessageTranslation(
            roomKey,
            presId,
            sourceText: line.superChat!.message,
          );
          if (existing != null) {
            translatedText = existing.translatedText;
          } else {
            translationHost.submitSuperChat(presId, line.superChat!, roomKey: roomKey);
          }
        }
      } else if ((line.kind == ChatLineKind.chat || line.kind == ChatLineKind.notice) &&
          line.message != null &&
          isTranslatableChatMessage(line.message!)) {
        final presId = 'chat-${line.id}';
        final rawSource = line.message!.message.isNotEmpty ? line.message!.message : line.text;
        final existing = translationHost.lookupMessageTranslation(roomKey, presId, sourceText: rawSource);
        if (existing != null) {
          translatedText = existing.translatedText;
        } else {
          translationHost.submitChatMessage(presId, line.message!, roomKey: roomKey);
        }
      }
    }
    if (_views[line] case (final made, final message)
        when identical(message, line.message) &&
            made.userMark == userMark &&
            made.style == style &&
            made.showName == names &&
            made.platform == platform &&
            made.giftRoom == room &&
            made.giftValueInYuan == yuan &&
            made.sizing == sizing &&
            made.translatedText == translatedText &&
            made.translationOnTop == translationOnTop &&
            made.chatDisplayMode == chatDisplayMode &&
            identical(made.emotes, _emotes)) {
      return made;
    }
    final message = chatLineActionable(line) ? line.message : null;
    final view = ChatLineView(
      key: ValueKey(line.id),
      line: line,
      userMark: userMark,
      style: style,
      showName: names,
      platform: platform,
      emotes: _emotes,
      giftRoom: room,
      giftValueInYuan: yuan,
      sizing: sizing,
      translatedText: translatedText,
      translationOnTop: translationOnTop,
      chatDisplayMode: chatDisplayMode,
      onActions: message == null ? null : () => unawaited(_actions(line)),
      onCopy: message == null ? null : () => unawaited(_copy(message)),
    );
    _views[line] = (view, line.message);
    return view;
  }

  Future<void> _copy(LiveMessage message) async {
    await Clipboard.setData(ClipboardData(text: chatCopyText(message)));
    AppNavigator.toast(i18n('copied_to_clipboard'));
  }

  Future<void> _actions(ChatLine line) async {
    final message = line.message;
    if (message == null) return;
    await showRoomMessageActions(context, widget.controller, message);
  }

  /// B06 c1: Bilibili's names for a guest, or for an expired login, with
  /// the way to log in; null when there is nothing to say.
  Widget? _nameHint() => switch (_facts.nameHint) {
    ChatNameHint.none => null,
    ChatNameHint.guest => ChatNameHintBar(
      text: i18n('bilibili_guest_names_hidden'),
      action: i18n('live_play_go_login'),
      onAction: () => unawaited(AppNavigator.toBiliBiliLogin()),
      onDismiss: widget.controller.dismissNameHint,
    ),
    ChatNameHint.loginExpired => ChatNameHintBar(
      text: i18n('bilibili_login_expired_short'),
      action: i18n('bilibili_login_again'),
      onAction: () => unawaited(AppNavigator.toBiliBiliLogin()),
      onDismiss: widget.controller.dismissNameHint,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final marks = ref.watch(markedChatUsersProvider).value ?? const <String, MarkedChatUser>{};
    final display = watchSetting(ref, Settings.enableDanmakuDisplay);
    if (!display) {
      // U.2e c3: 3.x only said where else to go; the switch is here now.
      return ChatListState(
        key: const ValueKey('live-play-chat-display-off'),
        icon: AppIcons.danmakuUnavailable,
        title: i18n('danmaku_display_disabled_title'),
        subtitle: i18n('danmaku_display_disabled_desc'),
        action: i18n('danmaku_display_enable'),
        onAction: () => unawaited(ref.read(storeProvider).settings.set(Settings.enableDanmakuDisplay, true)),
      );
    }
    final style = ChatListStyle.of(watchSetting(ref, Settings.danmakuListStyle));
    // A08.10: one switch for every layout's list (portrait, the phone held
    // sideways, the wide chat column are this one component).
    final names = watchSetting(ref, Settings.showChatNames);
    // A08.12: "礼物价值换算成元".
    final yuan = watchSetting(ref, Settings.giftValueInYuan);
    // A08.15: "列表文字大小" and "行间距" (0 and standard: as before).
    final sizing = ChatSizing(
      fontSize: watchSetting(ref, Settings.danmakuListFontSize),
      spacing: ChatSpacing.of(watchSetting(ref, Settings.danmakuListLineSpacing)),
    );
    final hint = names ? _nameHint() : null;
    // B06 c1: the hint stays above the lines (and the empty states); the
    // list keeps its place in the tree, so its scroll position, when the
    // hint comes or goes.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?hint,
        Expanded(
          key: const ValueKey('live-play-chat-body'),
          child: Stack(
            children: [
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: Listenable.merge([_shown, ref.watch(translationHostProvider)]),
                  builder: (context, _) => _content(
                    style,
                    _shown.value,
                    names: names,
                    yuan: yuan,
                    sizing: sizing,
                    marks: marks,
                    translationHost: ref.read(translationHostProvider),
                  ),
                ),
              ),
              // Beside the list rather than inside it: a batch of lines
              // rebuilds and repaints the list, and the button (a layer of
              // its own) is left alone; the count alone updates it.
              if (!_following)
                Positioned(
                  right: 12 + widget.buttonInset,
                  bottom: 12,
                  child: ValueListenableBuilder<List<ChatLine>>(
                    valueListenable: _shown,
                    builder: (context, lines, button) =>
                        _showsList(lines) ? (button ?? const SizedBox.shrink()) : const SizedBox.shrink(),
                    child: _newMessages(Theme.of(context).colorScheme),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Whether [lines] leave the list itself on screen; only then is the way
  /// back to its bottom worth offering (the empty states replace it).
  bool _showsList(List<ChatLine> lines) =>
      lines.any((line) => line.kind != ChatLineKind.system) || _emptyState(lines) == null;

  /// "N 条新弹幕" / "回到底部", the way back to the newest line.
  Widget _newMessages(ColorScheme scheme) => RepaintBoundary(
    // Its own layer, and its own text: the count changes with every batch of
    // lines while nothing else about the button does.
    key: const ValueKey('live-play-new-messages-paint'),
    child: FilledButton.icon(
      key: const ValueKey('live-play-new-messages'),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: const Icon(AppIcons.newMessages, size: 18),
      label: ValueListenableBuilder<int>(
        valueListenable: _unseen,
        builder: (context, unseen, _) =>
            Text(unseen > 0 ? i18n('danmaku_new_messages', args: {'count': '$unseen'}) : i18n('scroll_to_bottom')),
      ),
      onPressed: () {
        widget.onTouched?.call();
        _toBottom();
      },
    ),
  );

  Widget _content(
    ChatListStyle style,
    List<ChatLine> lines, {
    required bool names,
    required bool yuan,
    required ChatSizing sizing,
    required Map<String, MarkedChatUser> marks,
    required TranslationHost translationHost,
  }) {
    if (!lines.any((line) => line.kind != ChatLineKind.system)) {
      // U.2e c2, U.2g c7: until the first message the list says where the
      // danmaku is (3.x: blank, or a few "系统消息" cards).
      final empty = _emptyState(lines);
      if (empty != null) return empty;
    }
    final count = lines.length;
    final controller = widget.controller;
    final room = GiftLineRoom(platform: controller.site.id, streamer: controller.room.nick);
    return Listener(
      onPointerDown: (_) => widget.onTouched?.call(),
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        // Its own layer: a line coming in repaints this list, not the
        // picture, the flying danmaku and the strip above it.
        child: RepaintBoundary(
          key: const ValueKey('live-play-chat-paint'),
          child: ListView.builder(
            key: const ValueKey('live-play-chat'),
            controller: _scroll,
            // B08: the newest line is index 0 at the bottom; new lines
            // come in under the others without a jump.
            reverse: true,
            // No line off screen is worth building or laying out while following
            // live bursts; restore default cache extent during manual scrollback.
            scrollCacheExtent: _following ? const ScrollCacheExtent.pixels(0) : null,
            padding: EdgeInsets.symmetric(horizontal: style == ChatListStyle.card ? 6 : 16, vertical: 6),
            itemCount: count,
            // Nothing in a line is worth keeping off screen, and the
            // keep-alive wrappers were built again for every line on
            // every new batch (3.x turned them off too).
            addAutomaticKeepAlives: false,
            // A line keeps its element when lines come in under it.
            findChildIndexCallback: (key) {
              if (key is! ValueKey<int>) return null;
              final at = _indexOfId(lines, key.value);
              return at < 0 ? null : count - 1 - at;
            },
            itemBuilder: (context, index) => _view(
              lines[count - 1 - index],
              style,
              names: names,
              room: room,
              yuan: yuan,
              sizing: sizing,
              marks: marks,
              translationHost: translationHost,
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the line with [id] is in [lines] (in id order), or -1.
int _indexOfId(List<ChatLine> lines, int id) {
  var low = 0;
  var high = lines.length - 1;
  while (low <= high) {
    final middle = (low + high) >> 1;
    final at = lines[middle].id;
    if (at == id) return middle;
    if (at < id) {
      low = middle + 1;
    } else {
      high = middle - 1;
    }
  }
  return -1;
}

/// What the chat list shows of the room besides its lines: the empty
/// states and the Bilibili names hint. The room's other changes (audience,
/// volume, the player) leave the list alone.
@immutable
final class _RoomFacts {
  const new({required this.stage, required this.connection, required this.nameHint, required this.room});

  factory of(LiveRoomController controller) => _RoomFacts(
    stage: controller.stage,
    connection: controller.chatConnection,
    nameHint: controller.nameHint,
    // The offline state shows the room's notice.
    room: controller.stage == RoomStage.offline ? controller.room : null,
  );

  final RoomStage stage;
  final ChatConnection connection;
  final ChatNameHint nameHint;
  final LiveRoom? room;

  @override
  bool operator ==(Object other) =>
      other is _RoomFacts &&
      other.stage == stage &&
      other.connection == connection &&
      other.nameHint == nameHint &&
      identical(other.room, room);

  @override
  int get hashCode => Object.hash(stage, connection, nameHint, room == null ? null : identityHashCode(room));
}
