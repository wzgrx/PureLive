import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/danmaku/danmaku_settings_panel.dart';
import 'package:pure_live/features/live_play/danmaku/super_chat_unread.dart';
import 'package:pure_live/features/live_play/danmaku/super_chats.dart';
import 'package:pure_live/features/live_play/dialogs/room_proxy_sheet.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/layout/room_view_memory.dart';
import 'package:pure_live/features/live_play/local_interaction/local_composer.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/replay/room_replay_controls.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

export 'package:pure_live/features/live_play/danmaku/chat_list.dart' show superChatPrice;
export 'package:pure_live/features/live_play/danmaku/super_chats.dart' show SuperChatCard, SuperChatList;

/// Streamlined 2-Tab live feed panel (`弹幕列表` | `醒目留言`, plus `回放列表`
/// in archive mode) with a customizable right-hand Quick Tools Dock (VPN/代理,
/// 字幕翻译, 弹幕设置, 刷新, 纯音频) that stays reachable even when video fails to connect.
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

  /// Only rebuilds the header row when unread/super-chat badge counts actually
  /// change, avoiding 120 Hz header and quick-dock rebuilds on every chat line.
  late final ValueNotifier<({int unread, int superChats})> _headerCounts = ValueNotifier(_currentHeaderCounts());

  ({int unread, int superChats}) _currentHeaderCounts() => (
    unread: _unreadFrom == null ? 0 : widget.controller.chat.added - _unreadFrom!,
    superChats: widget.controller.superChats.length,
  );

  void _syncHeaderCounts() {
    final next = _currentHeaderCounts();
    if (_headerCounts.value != next) _headerCounts.value = next;
  }

  void _attachHeaderListeners(LiveRoomController controller) {
    controller.addListener(_syncHeaderCounts);
    controller.chat.addListener(_syncHeaderCounts);
  }

  void _detachHeaderListeners(LiveRoomController controller) {
    controller.removeListener(_syncHeaderCounts);
    controller.chat.removeListener(_syncHeaderCounts);
  }

  @override
  void initState() {
    super.initState();
    if (widget.detailsOpen) _unreadFrom = widget.controller.chat.added;
    _attachHeaderListeners(widget.controller);
    _syncHeaderCounts();
  }

  @override
  void didUpdateWidget(ChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detachHeaderListeners(oldWidget.controller);
      _attachHeaderListeners(widget.controller);
    }
    if (_archiveMode != widget.controller.isArchive) {
      _tabs.dispose();
      _archiveMode = widget.controller.isArchive;
      widget.memory?.chatTab = 0;
      _tabs = _newTabs();
    }
    if (widget.detailsOpen && !oldWidget.detailsOpen) _unreadFrom = widget.controller.chat.added;
    _syncHeaderCounts();
  }

  @override
  void dispose() {
    _detachHeaderListeners(widget.controller);
    _headerCounts.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _seen() {
    if (_unreadFrom != null && !widget.detailsOpen) {
      setState(() => _unreadFrom = null);
      _syncHeaderCounts();
    }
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
          child: LayoutBuilder(
            builder: (context, constraints) => ValueListenableBuilder<({int unread, int superChats})>(
              valueListenable: _headerCounts,
              builder: (context, counts, _) {
                final unreadCount = counts.unread;
                final superChatCount = counts.superChats;
                final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
                final metrics = _ChatHeaderMetrics.compute(
                  maxWidth: constraints.maxWidth,
                  textScale: textScale,
                  tabCount: _tabCount,
                  hasUnreadBadge: unreadCount > 0,
                  hasSuperChatBadge: superChatCount > 0,
                );
                return Row(
                  children: [
                    Expanded(
                      child: TabBar(
                        key: const ValueKey('live-play-tabs'),
                        controller: _tabs,
                        isScrollable: _archiveMode && constraints.maxWidth < 340,
                        tabAlignment: _archiveMode && constraints.maxWidth < 340
                            ? TabAlignment.start
                            : TabAlignment.fill,
                        indicatorSize: TabBarIndicatorSize.label,
                        dividerHeight: 0,
                        labelPadding: EdgeInsets.symmetric(horizontal: metrics.tabHorizontalPadding),
                        onTap: (index) {
                          if (index == _chatTabIndex) _seen();
                        },
                        tabs: [
                          if (_archiveMode)
                            TabLabel(label: i18n('archive_tab_label'), labelFontSize: metrics.tabFontSize),
                          _counted(
                            label: i18n('danmaku_list'),
                            count: unreadCount,
                            key: const ValueKey('live-play-unread-count'),
                            semantics: i18n('live_play_unread_count', args: {'count': '$unreadCount'}),
                            labelFontSize: metrics.tabFontSize,
                            badgeFontSize: metrics.badgeFontSize,
                            badgeMinSize: metrics.badgeMinSize,
                          ),
                          _counted(
                            label: i18n('super_chat'),
                            count: superChatCount,
                            key: const ValueKey('live-play-super-chat-count'),
                            labelFontSize: metrics.tabFontSize,
                            badgeFontSize: metrics.badgeFontSize,
                            badgeMinSize: metrics.badgeMinSize,
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: SizedBox(width: 1, height: 18, child: ColoredBox(color: tokens.borderSubtle)),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: metrics.maxDockWidth),
                      child: _ChatHeaderQuickDock(
                        controller: widget.controller,
                        onOpenDanmakuSettings: _openDanmakuSettings,
                        metrics: metrics,
                      ),
                    ),
                  ],
                );
              },
            ),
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
                        displayMode: host.preferences.chatDisplayMode,
                        translationOf:
                            host.preferences.enabled &&
                                host.preferences.translateSuperChat &&
                                host.preferences.chatDisplayMode != TranslationDisplayMode.sourceOnly
                            ? (sc) {
                                final presId = 'sc-${sc.userName}-${sc.startTime.millisecondsSinceEpoch}';
                                final roomKey = widget.controller.room.identityKey;
                                final hit = host.lookupMessageTranslation(roomKey, presId, sourceText: sc.message);
                                if (hit != null) return hit.translatedText;
                                host.submitSuperChat(presId, sc, roomKey: roomKey);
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

/// Responsive typography and spacing metrics for the portrait/wide chat header bar.
/// Dynamically scales tab labels, super-chat badges, and right-dock pills so that
/// `弹幕列表` and `醒目留言` (including its count badge `1`/`12`/`99+`) never clip
/// or get occluded by the VPN latency / translation dock.
final class _ChatHeaderMetrics {
  const new({
    required this.tabFontSize,
    required this.badgeFontSize,
    required this.badgeMinSize,
    required this.tabHorizontalPadding,
    required this.pillFontSize,
    required this.pillIconSize,
    required this.compactDock,
    required this.maxDockWidth,
  });

  factory compute({
    required double maxWidth,
    required double textScale,
    required int tabCount,
    required bool hasUnreadBadge,
    required bool hasSuperChatBadge,
  }) {
    final safeWidth = maxWidth.isFinite && maxWidth > 0 ? maxWidth : 393.0;
    final effWidth = safeWidth / textScale.clamp(1.0, 2.0);
    final hasAnyBadge = hasUnreadBadge || hasSuperChatBadge;
    final bothBadges = hasUnreadBadge && hasSuperChatBadge;

    final double minTabs;
    if (tabCount >= 3) {
      minTabs = hasAnyBadge ? 196.0 : 182.0;
    } else if (bothBadges) {
      minTabs = 172.0;
    } else if (hasAnyBadge) {
      minTabs = 160.0;
    } else {
      minTabs = 144.0;
    }
    final reservedTabs = minTabs.clamp(120.0, safeWidth * 0.54);
    final maxDockWidth = (safeWidth - reservedTabs - 5.0).clamp(136.0, safeWidth);
    final compactDock = effWidth < 430 || (hasAnyBadge && effWidth < 470) || tabCount >= 3;

    final double tabFontSize;
    if (effWidth < 330 || (bothBadges && effWidth < 385) || (hasAnyBadge && effWidth < 360)) {
      tabFontSize = 11.5;
    } else if (effWidth < 380 || (hasAnyBadge && effWidth < 428)) {
      tabFontSize = 12.5;
    } else if (effWidth < 435 || hasAnyBadge) {
      tabFontSize = 13.0;
    } else {
      tabFontSize = 14.0;
    }

    final badgeFontSize = tabFontSize <= 12.0 ? 9.5 : (tabFontSize <= 13.0 ? 10.0 : 11.0);
    final badgeMinSize = tabFontSize <= 12.5 ? 16.0 : 18.0;
    final tabHorizontalPadding = effWidth < 375 ? 3.0 : (compactDock ? 4.0 : AppSpacing.sm);
    final pillFontSize = effWidth < 365 ? 9.5 : (compactDock ? 10.5 : 11.5);
    final pillIconSize = effWidth < 365 ? 14.0 : 15.0;

    return _ChatHeaderMetrics(
      tabFontSize: tabFontSize,
      badgeFontSize: badgeFontSize,
      badgeMinSize: badgeMinSize,
      tabHorizontalPadding: tabHorizontalPadding,
      pillFontSize: pillFontSize,
      pillIconSize: pillIconSize,
      compactDock: compactDock,
      maxDockWidth: maxDockWidth,
    );
  }

  final double tabFontSize;
  final double badgeFontSize;
  final double badgeMinSize;
  final double tabHorizontalPadding;
  final double pillFontSize;
  final double pillIconSize;
  final bool compactDock;
  final double maxDockWidth;
}

/// Customizable right-hand quick tools dock inside the `弹幕列表 | 醒目留言` header bar.
/// Stays accessible even when the room fails to connect, allowing instant VPN,
/// translation, danmaku settings, refresh, or audio-only control.
class _ChatHeaderQuickDock extends ConsumerWidget {
  const new({required this.controller, required this.onOpenDanmakuSettings, required this.metrics});

  final LiveRoomController controller;
  final VoidCallback onOpenDanmakuSettings;
  final _ChatHeaderMetrics metrics;

  static const _catalog = [
    ('vpn', '代理 / VPN 快捷切换', '查看延迟、速度、自动选最佳节点'),
    ('translate', '实时字幕与翻译', '开关字幕、切换横屏与弹幕翻译模式'),
    ('danmaku', '弹幕与屏蔽设置', '字号、透明度、屏蔽词与过滤'),
    ('refresh', '刷新直播间', '重新拉取房间与直播流'),
    ('audioOnly', '纯音频模式', '一键切到后台听声'),
  ];

  static List<String> _parseTools(String raw) {
    final parsed = raw.split(',').map((e) => e.trim()).where((e) => _catalog.any((c) => c.$1 == e)).toList();
    return parsed.isEmpty ? const ['vpn', 'translate', 'danmaku'] : parsed;
  }

  Future<void> _openCustomizeSheet(BuildContext context, SettingsStore settings, List<String> current) async {
    final panels = RoomPanelScope.maybeOf(context);
    if (panels != null) {
      if (panels.value == RoomPanelKind.quickDock) {
        panels.close();
      } else {
        panels.open(RoomPanelKind.quickDock);
      }
      return;
    }
    await showRoomPanelSheet(
      context,
      heightFactor: 0.56,
      builder: (sheetCtx, close) =>
          RoomChatQuickDockPanel(onClose: close, dragToClose: MediaQuery.sizeOf(sheetCtx).width < sidePanelBreakpoint),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = LiveColorTokens.of(context);
    final cs = Theme.of(context).colorScheme;
    final settings = ref.read(storeProvider).settings;
    final raw = watchSetting(ref, Settings.roomChatHeaderQuickTools);
    final tools = _parseTools(raw);
    final proxyHost = ref.watch(proxySubscriptionHostProvider);
    final translateHost = ref.watch(translationHostProvider);
    final site = controller.site.id;

    return ListenableBuilder(
      listenable: Listenable.merge([proxyHost, translateHost, controller]),
      builder: (context, _) {
        final ms = proxyHost.liveLatencyMsFor(site);
        final proxyOn = proxyHost.siteUsesProxy(site) && proxyHost.routingMode != ProxyRoutingMode.manual;
        final proxyFailed = proxyHost.liveProbeFailed(site);
        final transOn = translateHost.preferences.enabled;
        final compactTranslate = metrics.compactDock || tools.length >= 4;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.xxs),
            child: Row(
              key: const ValueKey('chat-panel-quick-dock'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tools.contains('vpn'))
                  _DockPill(
                    key: const ValueKey('chat-panel-quick-vpn'),
                    tooltip: '代理 / VPN（长按自定义快捷栏）',
                    active: proxyOn,
                    error: proxyFailed,
                    icon: AppIcons.settingsAppProxy,
                    iconSize: metrics.pillIconSize,
                    fontSize: metrics.pillFontSize,
                    compact: metrics.compactDock,
                    label: proxyFailed
                        ? '超时'
                        : (ms != null
                              ? (ms >= 1000 ? '${(ms / 1000).toStringAsFixed(1)}s' : '${ms}ms')
                              : (proxyOn ? 'VPN' : null)),
                    onTap: () => unawaited(
                      showLiveRoomProxySheet(context, site: site, onReconnect: () => unawaited(controller.retry())),
                    ),
                    onLongPress: () => unawaited(_openCustomizeSheet(context, settings, tools)),
                  ),
                if (tools.contains('translate'))
                  _DockPill(
                    key: const ValueKey('chat-panel-quick-translate'),
                    tooltip: '实时字幕与翻译（长按自定义快捷栏）',
                    active: transOn,
                    showActiveDot: transOn && compactTranslate,
                    icon: AppIcons.settingsLanguage,
                    iconSize: metrics.pillIconSize,
                    fontSize: metrics.pillFontSize,
                    compact: metrics.compactDock,
                    label: transOn && !compactTranslate ? 'CC' : null,
                    onTap: () => unawaited(showTranslationControlSheet(context)),
                    onLongPress: () => unawaited(_openCustomizeSheet(context, settings, tools)),
                  ),
                if (tools.contains('refresh'))
                  IconButton(
                    key: const ValueKey('chat-panel-quick-refresh'),
                    tooltip: i18n('refresh'),
                    padding: EdgeInsets.zero,
                    onPressed: () => unawaited(controller.load()),
                    icon: Icon(AppIcons.refresh, size: 18, color: tokens.inkSecondary),
                  ),
                if (tools.contains('audioOnly'))
                  IconButton(
                    key: const ValueKey('chat-panel-quick-audio'),
                    tooltip: i18n('audio_only_mode'),
                    padding: EdgeInsets.zero,
                    onPressed: () => unawaited(controller.setAudioOnly(enabled: !controller.audioOnly)),
                    icon: Icon(
                      AppIcons.audioOnly,
                      size: 18,
                      color: controller.audioOnly ? cs.primary : tokens.inkSecondary,
                    ),
                  ),
                if (tools.contains('danmaku'))
                  FocusRing(
                    borderRadius: AppRadii.sm,
                    gap: -2,
                    child: IconButton(
                      key: const ValueKey('chat-panel-danmaku-settings'),
                      tooltip: i18n('danmaku_settings'),
                      padding: EdgeInsets.zero,
                      onPressed: onOpenDanmakuSettings,
                      icon: Icon(AppIcons.settings, size: AppIconSizes.md, color: tokens.inkSecondary),
                    ),
                  ),
                IconButton(
                  key: const ValueKey('chat-panel-quick-customize'),
                  tooltip: '自定义右侧快捷栏',
                  padding: EdgeInsets.zero,
                  onPressed: () => unawaited(_openCustomizeSheet(context, settings, tools)),
                  icon: Icon(AppIcons.more, size: 16, color: tokens.inkMuted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DockPill extends StatelessWidget {
  const new({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.label,
    this.active = false,
    this.error = false,
    this.showActiveDot = false,
    this.compact = false,
    this.iconSize = 16,
    this.fontSize,
    this.onLongPress,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final String? label;
  final bool active;
  final bool error;
  final bool showActiveDot;
  final bool compact;
  final double iconSize;
  final double? fontSize;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final fg = error ? cs.error : (active ? cs.primary : tokens.inkSecondary);
    final bg = error
        ? cs.errorContainer.withValues(alpha: 0.45)
        : (active ? cs.primaryContainer.withValues(alpha: 0.45) : OnVideoColors.clear);
    final hPad = label == null ? (compact ? 6.0 : 8.0) : (compact ? 6.5 : 9.0);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: compact ? 4 : 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showActiveDot)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(icon, size: iconSize, color: fg),
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                            ),
                          ),
                        ],
                      )
                    else
                      Icon(icon, size: iconSize, color: fg),
                    if (label != null) ...[
                      SizedBox(width: compact ? 2 : 3),
                      Text(
                        label!,
                        maxLines: 1,
                        softWrap: false,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: fg,
                          fontSize: fontSize,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Unified [RoomSidePanel] for editing the right-hand chat-header quick tools dock.
class RoomChatQuickDockPanel extends ConsumerWidget {
  /// Creates the unified quick-dock customization panel.
  const new({required this.onClose, this.dragToClose = false, super.key});

  /// Closes the panel.
  final VoidCallback onClose;

  /// A downward drag on the header closes the panel (portrait).
  final bool dragToClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(storeProvider).settings;
    final raw = watchSetting(ref, Settings.roomChatHeaderQuickTools);
    final selected = _ChatHeaderQuickDock._parseTools(raw).toSet();
    final tokens = LiveColorTokens.of(context);
    return RoomSidePanel(
      key: const ValueKey('live-play-quick-dock-panel'),
      title: '自定义快捷栏',
      onClose: onClose,
      dragToClose: dragToClose,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '选择显示在「弹幕列表 / 醒目留言」右侧的快捷工具，即使画面断网也能一键调节。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
            ),
          ),
          PanelCard(
            children: [
              for (final (id, title, sub) in _ChatHeaderQuickDock._catalog)
                CheckboxListTile(
                  title: Text(title),
                  subtitle: Text(sub),
                  value: selected.contains(id),
                  onChanged: (checked) {
                    final next = Set<String>.of(selected);
                    if (checked == true) {
                      next.add(id);
                    } else if (next.length > 1) {
                      next.remove(id);
                    }
                    final ordered = [
                      for (final (key, _, _) in _ChatHeaderQuickDock._catalog)
                        if (next.contains(key)) key,
                    ];
                    unawaited(settings.set(Settings.roomChatHeaderQuickTools, ordered.join(',')));
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A tab with [count] as its badge (U.2a change 9), keyed by [key] while
/// there is one.
Widget _counted({
  required String label,
  required int count,
  required Key key,
  String? semantics,
  double? labelFontSize,
  double? badgeFontSize,
  double? badgeMinSize,
}) {
  if (count <= 0) return TabLabel(label: label, labelFontSize: labelFontSize);
  final tab = TabLabel(
    key: key,
    label: label,
    badge: count > 99 ? '99+' : '$count',
    labelFontSize: labelFontSize,
    badgeFontSize: badgeFontSize,
    badgeMinSize: badgeMinSize,
  );
  return semantics == null ? tab : Semantics(label: semantics, child: tab);
}
