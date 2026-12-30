import 'dart:math' as math;

import 'package:purelive_astra_ui/discussion_strip_64.dart';
import '../room64/surface.dart';
import 'package:material_ui/material_ui.dart';

import '../design64/tokens_64.dart';
import '../words.dart';
import '../tokens/visual.dart';

/// Keep the sender, amount and time together, separate from the message.
/// The caller owns the avatar, localized currency and any translated text.
class LiveHighlightCard extends StatelessWidget {
  const LiveHighlightCard({
    super.key,required this.avatar,required this.name,
    required this.amount,required this.time,required this.message,
  });
  final Widget avatar;
  final String name,amount,time,message;
  @override
  Widget build(BuildContext context) {
    final c=Theme.of(context).colorScheme;
    return Material(
      color:Color.alphaBlend(c.primary.withValues(alpha:.095), c.surfaceContainerLow),
      shape: RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),
        side:BorderSide(color:c.primary.withValues(alpha:.2))),
      clipBehavior:Clip.antiAlias,
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch, children:[
        Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:11),
          child:Row(children:[
            ExcludeSemantics(child:avatar),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(name,overflow:TextOverflow.ellipsis,maxLines:1,style:TextStyle(fontSize:14,fontWeight:FontWeight.w700,color:c.onSurface)),
              Text(time,style:TextStyle(fontSize:12,color:c.onSurfaceVariant)),
            ])),
            const SizedBox(width:8),
            ConstrainedBox(constraints:const BoxConstraints(maxWidth:96),child:Text(amount,softWrap:true,style:TextStyle(fontSize:15,fontWeight:FontWeight.w700,color:c.primary))),
          ])),
        ColoredBox(color:c.primary,child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:11),
          child:Text(message,style:TextStyle(color:c.onPrimary,fontSize:15,height:1.45)))),
      ]),
    );
  }
}

/// An action has the same name and behavior inline and in the overflow menu.
class DiscussionAction {
  const DiscussionAction(this.label, this.icon, this.invoke);
  final String label;
  final Widget icon;
  final VoidCallback invoke;
}

/// Shared between the room and the Studio host. The host owns the session,
/// unread events and editing state. Neither switching tabs nor a reconnect
/// replaces the draft.
class LiveDiscussionPanel extends StatelessWidget {
  const LiveDiscussionPanel({
    super.key,
    required this.messagesLabel,
    required this.onMessages,
    required this.settings,
    required this.messages,
    required this.composer,
    this.featured = false,
    this.onHighlights,
    this.count = 0,
    this.actions = const [],
    this.audience,
    this.notice,
    this.retry,
    this.headerSlot,
    this.trailingSlot,
    this.scTicker,
    this.filterStrip,
    this.jumpToLatest,
  });

  final String messagesLabel;
  final VoidCallback onMessages;
  final VoidCallback? onHighlights;
  final bool featured;
  final int count;
  final DiscussionAction settings;
  final List<DiscussionAction> actions;
  final Widget messages, composer;
  final Widget? audience, notice, retry, headerSlot, trailingSlot;
  final Widget? scTicker, filterStrip, jumpToLatest;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context);
    final tokens = PureLiveTokens64.of(context);
    final scope = Room64Scope.of(context);
    final header = headerSlot ?? _DiscussionHeader(panel: this);
    final inlineZone4 = headerSlot == null && scope != null && scope.plan.rows[4].isNotEmpty;
    final showScTicker =
        scTicker != null &&
        (scope?.plan.flag('scTicker') ?? true) &&
        (scope?.plan.flag('highlights') ?? true);
    final showFilterStrip =
        filterStrip != null && (scope?.plan.flag('filterBar') ?? true);
    return CustomMultiChildLayout(
      delegate: _DiscussionBands(),
      children: [
        LayoutId(
          id: _DiscussionBand.heading,
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (scope != null)
                  scope.target(
                    4,
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        header,
                        if (scope.plan.rows[4].isNotEmpty && !inlineZone4)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: tokens.surfaceSecondary,
                              border: Border(
                                bottom: BorderSide(
                                  color: tokens.hairline,
                                  width: tokens.borderWidth,
                                ),
                              ),
                            ),
                            child: LayoutBuilder(
                              builder: (context, b) =>
                                  scope.lane(4, width: b.maxWidth),
                            ),
                          ),
                      ],
                    ),
                  )
                else
                  header,
                if (showScTicker) scTicker!,
                if (showFilterStrip) filterStrip!,
                if (audience != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SingleChildScrollView(
                      primary: false,
                      scrollDirection: Axis.horizontal,
                      child: audience,
                    ),
                  ),
                if (notice != null) notice!,
              ],
            ),
          ),
        ),
        LayoutId(
          id: _DiscussionBand.messages,
          child: ClipRect(
            child: jumpToLatest == null
                ? messages
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      messages,
                      PositionedDirectional(
                        end: 12,
                        bottom: 12,
                        child: jumpToLatest!,
                      ),
                    ],
                  ),
          ),
        ),
        if (retry != null)
          LayoutId(
            id: _DiscussionBand.retry,
            child: SingleChildScrollView(primary: false, child: retry),
          ),
        LayoutId(
          id: _DiscussionBand.input,
          child: SingleChildScrollView(
            primary: false,
            reverse: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colors.colorScheme.outlineVariant, width: .75),
                ),
              ),
              child: composer,
            ),
          ),
        ),
      ],
    );
  }
}

/// A single controller keeps the selected tab visible across keyboard,
/// pointer and programmatic changes, including when the labels scroll.
class _DiscussionHeader extends StatefulWidget {
  const _DiscussionHeader({required this.panel});
  final LiveDiscussionPanel panel;
  @override
  State<_DiscussionHeader> createState() => _DiscussionHeaderState();
}

class _DiscussionHeaderState extends State<_DiscussionHeader>
    with SingleTickerProviderStateMixin {
  LiveDiscussionPanel get panel => widget.panel;
  bool reverse=false;
  int get selected => (panel.featured && panel.onHighlights != null) != reverse ? 1 : 0;
  late final TabController _controller;
  // The parent can receive several new messages per frame. Only reshape
  // the tab captions when their text, font or display settings change.
  double? _tabsWidth;

  @override
  void initState() {
    super.initState();
    _controller = TabController(
      length: 2,
      vsync: this,
      initialIndex: selected,
      animationDuration: AstraMetrics.tabTransition,
    );
  }

  void _syncTabs() {
    final scope = Room64Scope.of(context);
    final allowHighlights =
        panel.onHighlights != null && (scope == null || scope.plan.flag('highlights'));
    final swap = allowHighlights && scope?.plan.flag('reverse') == true;
    if (reverse != swap) reverse = swap;
    if (_controller.index != selected) _controller.index = selected;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabsWidth = null;
    _syncTabs();
  }

  @override
  void didUpdateWidget(_DiscussionHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.panel;
    if (old.messagesLabel != panel.messagesLabel ||
        (old.onHighlights == null) != (panel.onHighlights == null) ||
        old.count != panel.count) {
      _tabsWidth = null;
    }
    _syncTabs();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static const target = 48.0;
  Widget action(DiscussionAction a, Color iconColor) => IconButton(
    constraints: const BoxConstraints.tightFor(width: target, height: target),
    color: iconColor,
    icon: a.icon,
    tooltip: a.label,
    onPressed: a.invoke,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = PureLiveTokens64.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final secondary = ClientWords.of(context, '醒目留言');
    final badge = panel.count > 99 ? '99+' : panel.count.toString();
    final style = theme.textTheme.titleSmall!.copyWith(
      fontWeight: FontWeight.w700,
      fontSize: 15,
      height: 1.25,
    );
    final number = theme.textTheme.labelSmall!.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.15,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final height = (scaler.scale(15) * 1.4 + 16)
        .clamp(target, double.infinity)
        .toDouble();
    final scope = Room64Scope.of(context);
    final allowHighlights =
        panel.onHighlights != null && (scope == null || scope.plan.flag('highlights'));
    if (!allowHighlights && panel.featured) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) panel.onMessages();
      });
    }
    final hasSecond = allowHighlights;
    final centered = scope?.plan.flag('centerTabs') == true;
    final hasCount = hasSecond && panel.count > 0;
    const inset = 11.0;
    const rowLead = 5.0;
    const rowEnd = 4.0;
    final direction = Directionality.of(context);
    double measure(String label, TextStyle textStyle) {
      final text = TextPainter(
        text: TextSpan(text: label, style: textStyle),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = text.width.ceilToDouble();
      text.dispose();
      return width;
    }

    return DiscussionStrip64(
      divider: tokens.hairline,
      child: LayoutBuilder(
        builder: (context, box) {
          // Measure the actual translations and optional count, never the
          // width of the screen behind a desktop sidebar or a split pane.
          final tabsWidth = _tabsWidth ??=
              measure(panel.messagesLabel, style) +
              inset * 2 +
              (hasSecond ? measure(secondary, style) + inset * 2 : 0) +
              (hasCount ? measure(badge, number) + 16 : 0);
          final trailingReserve = panel.trailingSlot != null
              ? (scaler.scale(104)).clamp(104.0, 152.0).toDouble()
              : 0.0;
          final zone4Count = scope?.plan.rows[4].length ?? 0;
          final zone4Width = zone4Count * target;
          final available = math.max(
            0.0,
            box.maxWidth - rowLead - rowEnd - target - trailingReserve,
          );
          final zone4FitsInline = zone4Count > 0 && available - tabsWidth >= zone4Width;
          final slots = (((available - tabsWidth - (zone4FitsInline ? zone4Width : 0)) / target))
              .floor()
              .clamp(0, panel.actions.length);
          final overflow = slots < panel.actions.length;
          final inline = overflow ? (slots - 1).clamp(0, slots) : slots;
          final Widget tabs = hasSecond
              ? TabBar(
                  controller: _controller,
                  isScrollable: true,
                  tabAlignment: centered?TabAlignment.center:TabAlignment.start,
                  labelPadding: const EdgeInsets.symmetric(horizontal: inset),
                  dividerHeight: 0,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicator: UnderlineTabIndicator(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide(width: 3, color: tokens.accent),
                  ),
                  labelColor: tokens.accent,
                  unselectedLabelColor: tokens.inkMuted,
                  labelStyle: style,
                  unselectedLabelStyle: style.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: (i) =>
                      (i == 0)!=reverse ? panel.onMessages() : panel.onHighlights!(),
                  tabs: [
                    if(!reverse)Tab(height: height - 3, text: panel.messagesLabel),
                    Tab(
                      height: height - 3,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(secondary, maxLines: 1),
                          if (hasCount)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: 5,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: tokens.accentSoft,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: tokens.accent.withValues(
                                      alpha: 0.34,
                                    ),
                                    width: tokens.borderWidth,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    badge,
                                    style: number.copyWith(
                                      color: tokens.onAccentSoft,
                                    ),
                                    semanticsLabel: panel.count.toString(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if(reverse)Tab(height:height-3,text:panel.messagesLabel),
                  ],
                )
              : TextButton(
                  onPressed: panel.onMessages,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: inset),
                  ),
                  child: Text(
                    panel.messagesLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                );
          final alignedTabs = hasSecond
              ? tabs
              : Align(
                  alignment: centered ? Alignment.center : AlignmentDirectional.centerStart,
                  child: tabs,
                );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: rowLead,
                  end: rowEnd,
                ),
                child: SizedBox(
                  height: height,
                  child: Row(
                    children: [
                      Expanded(
                        child: scope == null
                            ? alignedTabs
                            : scope.field('tabs', alignedTabs),
                      ),
                      if (zone4FitsInline && scope != null)
                        scope.lane(4, width: zone4Width),
                      if (panel.trailingSlot != null) ...[
                        panel.trailingSlot!,
                        const SizedBox(width: 2),
                      ],
                      for (final entry in panel.actions.take(inline))
                        action(entry, tokens.inkMuted),
                      if (overflow)
                        MenuAnchor(
                          alignmentOffset: const Offset(0, 4),
                          menuChildren: [
                            for (final entry in panel.actions.skip(inline))
                              MenuItemButton(
                                leadingIcon: entry.icon,
                                onPressed: entry.invoke,
                                child: Text(entry.label),
                              ),
                          ],
                          builder: (context, controller, child) => IconButton(
                            constraints: const BoxConstraints.tightFor(
                              width: target,
                              height: target,
                            ),
                            color: tokens.inkMuted,
                            tooltip: ClientWords.of(context, '更多操作'),
                            icon: const Icon(Icons.more_horiz_rounded),
                            onPressed: () => controller.isOpen
                                ? controller.close()
                                : controller.open(),
                          ),
                        ),
                      action(panel.settings, tokens.inkMuted),
                    ],
                  ),
                ),
              ),
              if (zone4Count > 0 && !zone4FitsInline && scope != null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.surfaceSecondary,
                    border: Border(
                      top: BorderSide(
                        color: tokens.hairline,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: scope.lane(
                      4,
                      width: math.max(0.0, box.maxWidth - 12),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

enum _DiscussionBand { heading, messages, retry, input }

/// In a short window the draft has priority. Both it and the status header
/// can scroll independently when enlarged text leaves no space for the list.
class _DiscussionBands extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    double top = 0, bottom = size.height;
    Size measure(_DiscussionBand slot, {bool fill = false}) {
      final height = (bottom - top).clamp(0.0, double.infinity).toDouble();
      return layoutChild(
        slot,
        BoxConstraints(
          minWidth: size.width,
          maxWidth: size.width,
          minHeight: fill ? height : 0,
          maxHeight: height,
        ),
      );
    }

    for (final slot in const [_DiscussionBand.input, _DiscussionBand.retry]) {
      if (!hasChild(slot)) continue;
      bottom -= measure(slot).height;
      positionChild(slot, Offset(0, bottom));
    }
    top = measure(_DiscussionBand.heading).height;
    positionChild(_DiscussionBand.heading, Offset.zero);
    measure(_DiscussionBand.messages, fill: true);
    positionChild(_DiscussionBand.messages, Offset(0, top));
  }

  @override
  bool shouldRelayout(_DiscussionBands oldDelegate) => false;
}
