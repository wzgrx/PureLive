import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/danmaku/danmaku_settings_panel.dart';
import 'package:pure_live/features/live_play/danmaku/super_chat_unread.dart';
import 'package:pure_live/features/live_play/danmaku/super_chats.dart';
import 'package:pure_live/features/live_play/layout/room_view_memory.dart';
import 'package:pure_live/features/live_play/local_interaction/local_composer.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/replay/room_replay_controls.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

export 'package:pure_live/features/live_play/danmaku/chat_list.dart' show superChatPrice;
export 'package:pure_live/features/live_play/danmaku/super_chats.dart' show SuperChatCard, SuperChatList;

/// Streamlined 2-Tab live feed panel (RM-057, RM-068, Sheet 05/07):
/// keeps live viewer feeds ONLY (`弹幕列表` | `醒目留言`, plus `回放列表` in
/// archive mode) with a compact trailing `⚙` button in the tab bar header
/// opening the unified 3-Tab Danmaku & Filter Sheet (`RoomPanelKind.danmaku`).
class ChatPanel extends StatefulWidget {
  /// Creates the panel.
  const new({
    required this.controller,
    this.detailsOpen = false,
    this.memory,
    this.composerCollapsed = false,
    this.visible = true,
    this.onOpenDanmakuSettings,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// The local composer is a button on the list instead of a bar under it
  /// (the portrait room's panel, A07.17 c3).
  final bool composerCollapsed;

  /// Whether the room details cover the panel.
  final bool detailsOpen;

  /// Whether the column itself is on screen: the wide room folds it away to
  /// nothing (U.2d change 7), and a folded list is not rebuilt either.
  final bool visible;

  /// The tab and the chat list's place, kept while the page builds the
  /// panel anew (leaving fullscreen, B09 c4).
  final RoomViewMemory? memory;

  /// Optional override for the trailing `⚙` button; defaults to
  /// [showRoomDanmakuSettings].
  final VoidCallback? onOpenDanmakuSettings;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> with TickerProviderStateMixin {
  late bool _archiveMode = widget.controller.isArchive;
  late TabController _tabs = _newTabs();

  int get _tabCount => _archiveMode ? 3 : 2;
  int get _chatTabIndex => _archiveMode ? 1 : 0;
  int get _superChatTabIndex => _archiveMode ? 2 : 1;

  TabController _newTabs() => TabController(
    length: _tabCount,
    vsync: this,
    initialIndex: (widget.memory?.chatTab ?? 0).clamp(0, _tabCount - 1),
    animationDuration: pureLiveTabTransitionDuration,
  )..addListener(_keepTab);

  void _keepTab() {
    widget.memory?.chatTab = _tabs.index;
    if (mounted) setState(() {});
  }

  /// The chat count when the details opened; null when nothing is pending.
  int? _unreadFrom;

  @override
  void initState() {
    super.initState();
    if (widget.detailsOpen) _unreadFrom = widget.controller.chat.added;
  }

  @override
  void didUpdateWidget(ChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_archiveMode != widget.controller.isArchive) {
      _tabs.dispose();
      _archiveMode = widget.controller.isArchive;
      widget.memory?.chatTab = 0;
      _tabs = _newTabs();
    }
    if (widget.detailsOpen && !oldWidget.detailsOpen) _unreadFrom = widget.controller.chat.added;
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _seen() {
    if (_unreadFrom != null && !widget.detailsOpen) setState(() => _unreadFrom = null);
  }

  void _openDanmakuSettings() {
    if (widget.onOpenDanmakuSettings case final callback?) {
      callback();
      return;
    }
    showRoomDanmakuSettings(context, widget.controller);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    return Column(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TabBar(
                  key: const ValueKey('live-play-tabs'),
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerHeight: 0,
                  labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  onTap: (index) {
                    if (index == _chatTabIndex) _seen();
                  },
                  tabs: [
                    if (_archiveMode) TabLabel(label: i18n('archive_tab_label')),
                    ListenableSelector<int>(
                      // The feed tells of new lines at most once a frame (B08).
                      listenable: widget.controller.chat,
                      selector: () {
                        final from = _unreadFrom;
                        return from == null ? 0 : widget.controller.chat.added - from;
                      },
                      builder: (context, count, _) => _counted(
                        label: i18n('danmaku_list'),
                        count: count,
                        key: const ValueKey('live-play-unread-count'),
                        semantics: i18n('live_play_unread_count', args: {'count': '$count'}),
                      ),
                    ),
                    ListenableSelector<int>(
                      listenable: widget.controller,
                      selector: () => widget.controller.superChats.length,
                      builder: (context, count, _) => _counted(
                        label: i18n('super_chat'),
                        count: count,
                        key: const ValueKey('live-play-super-chat-count'),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: AppSpacing.xxs),
                child: FocusRing(
                  borderRadius: AppRadii.sm,
                  gap: -2,
                  child: IconButton(
                    key: const ValueKey('chat-panel-danmaku-settings'),
                    tooltip: i18n('danmaku_settings'),
                    onPressed: _openDanmakuSettings,
                    icon: Icon(AppIcons.settings, size: AppIconSizes.md, color: tokens.inkSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            physics: const PureLivePageScrollPhysics(),
            children: [
              if (_archiveMode) RoomReplayLibrary(controller: widget.controller, withComposer: true),
              // U.2k-a: the local danmaku composer under the list (while local
              // interaction is on).
              LocalComposerBelow(
                collapsed: widget.composerCollapsed,
                child: _archiveMode && widget.controller.archive?.supportsDanmaku != true
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(i18n('archive_history_unavailable')),
                        ),
                      )
                    : ChatList(
                        controller: widget.controller,
                        onTouched: _seen,
                        memory: widget.memory,
                        // Off screen on another tab, or under the room details:
                        // it keeps its place, not its rebuilds.
                        active: widget.visible && _tabs.index == _chatTabIndex && !widget.detailsOpen,
                        buttonInset: widget.composerCollapsed ? LocalComposerBelow.starInset : 0,
                      ),
              ),
              // Rebuilt only when the super chats change; one clock inside
              // moves the times on (U.2e c6).
              SuperChatReadScope(
                controller: widget.controller,
                visible: _tabs.index == _superChatTabIndex && !widget.detailsOpen,
                child: Consumer(
                  builder: (context, ref, _) {
                    final host = ref.watch(translationHostProvider);
                    return ListenableBuilder(
                      listenable: Listenable.merge([widget.controller, host]),
                      builder: (context, _) => SuperChatList(
                        key: ObjectKey(widget.controller),
                        messages: widget.controller.superChats,
                        history: widget.controller.superChatHistory,
                        now: widget.controller.now,
                        platformName: platformName(widget.controller.site.id, fallback: widget.controller.site.name),
                        platformHasSuperChats: widget.controller.site.hasSuperChats,
                        translationOnTop: host.preferences.chatTargetOnTop,
                        translationOf: host.preferences.enabled && host.preferences.translateSuperChat
                            ? (sc) {
                                final presId = 'sc-${sc.userName}-${sc.startTime.millisecondsSinceEpoch}';
                                final hit = host.lookupMessageTranslation(widget.controller.room.identityKey, presId);
                                if (hit != null) return hit.translatedText;
                                host.submitSuperChat(presId, sc);
                                return null;
                              }
                            : null,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A tab with [count] as its badge (U.2a change 9), keyed by [key] while
/// there is one.
Widget _counted({required String label, required int count, required Key key, String? semantics}) {
  if (count <= 0) return TabLabel(label: label);
  final tab = TabLabel(key: key, label: label, badge: count > 99 ? '99+' : '$count');
  return semantics == null ? tab : Semantics(label: semantics, child: tab);
}
