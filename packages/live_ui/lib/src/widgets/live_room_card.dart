import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/icons/platform_logo.dart';
import 'package:live_ui/src/scope.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/live_theme.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/text_styles.dart';
import 'package:live_ui/src/theme/tv_colors.dart';
import 'package:live_ui/src/widgets/avatar.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:live_ui/src/widgets/network_image.dart';
import 'package:live_ui/src/widgets/overflow_marquee_text.dart';
import 'package:live_ui/src/widgets/room_card.dart';
import 'package:live_ui/src/widgets/room_card_appearance.dart';
import 'package:material_ui/material_ui.dart';

/// The room card of the browsing pages (`DS-073`, `BR-030`, `BR-112`):
/// L1 surface (`#FFFFFF` + 1 px hairline in Light Paper, `#161922` in Dark
/// Theater, `#0E0E10` + `#2C2C30` in OLED), default `12 px` corners
/// (`AppRadii.md`), strictly `<= 2` non-colliding RTL-safe cover overlay slots
/// (top-start platform / `REC` / status badge with distinct `LIVE #EF4444` vs
/// `REC #C81E32`, bottom-end tabular audience heat), live duration placed
/// cleanly in the caption metadata line, hover/focus-only marquee, and
/// canonical 2 px [FocusRing].
///
/// [RoomCardSkeleton] is the static placeholder of the exact same size.
class LiveRoomCard extends StatefulWidget {
  /// Creates the card.
  const new({
    required this.data,
    this.appearance = RoomCardAppearance.standard,
    this.dense = true,
    this.mixedPlatforms = false,
    this.statusPending = false,
    this.statusPendingLabel,
    this.followed = false,
    this.showDelete = false,
    this.onDelete,
    this.deleteTooltip,
    this.onTap,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    super.key,
  });

  /// What to show.
  final RoomCardData data;

  /// How to show it (the card settings of this device).
  final RoomCardAppearance appearance;

  /// The small form of the grids (3.x `dense`); the large one is the follows
  /// page with "compact mode" off.
  final bool dense;

  /// The list mixes platforms (follows' "all", search, history): an
  /// "automatic" platform badge shows.
  final bool mixedPlatforms;

  /// The live status is being checked: the status badge replaces the
  /// audience.
  final bool statusPending;

  /// Words of the [statusPending] badge; null shows "verifying".
  final String? statusPendingLabel;

  /// The room is followed (issue #10): a heart on the cover's top start,
  /// after the platform badge. The follows page leaves it off.
  final bool followed;

  /// Shows the delete button (history).
  final bool showDelete;

  /// The delete button's action.
  final VoidCallback? onDelete;

  /// The delete button's tooltip; null shows "delete".
  final String? deleteTooltip;

  /// Opens the room.
  final VoidCallback? onTap;

  /// Opens the card dialog (long press and right click).
  final VoidCallback? onLongPress;

  /// The card's focus (grids that move focus by keys).
  final FocusNode? focusNode;

  /// Takes the focus when first shown.
  final bool autofocus;

  /// Whether the platform badge shows with [appearance] in a list that
  /// [mixedPlatforms] or not.
  static bool showsPlatform(RoomCardAppearance appearance, {required bool mixedPlatforms}) =>
      appearance.showPlatformBadge || (appearance.automaticPlatformBadge && mixedPlatforms);

  @override
  State<LiveRoomCard> createState() => _LiveRoomCardState();
}

class _LiveRoomCardState extends State<LiveRoomCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final appearance = widget.appearance;
    final radius = BorderRadius.circular(appearance.cornerRadius);
    final parts = _Parts(
      card: widget,
      theme: theme,
      tokens: tokens,
      words: LiveUiScope.of(context).strings,
      marqueeActive: _hovered || _focused,
    );
    final cover = appearance.layout == RoomCardLayout.cover;
    final card = Material(
      key: const ValueKey('room-card-surface'),
      color: _hovered ? tokens.surface2 : tokens.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: tokens.borderSubtle),
      ),
      child: InkWell(
        borderRadius: radius,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onLongPress,
        onFocusChange: (value) => setState(() => _focused = value),
        child: cover ? parts.cover(context) : parts.compact(context),
      ),
    );
    final outlined = MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: FocusRing(key: const ValueKey('room-card-ring'), borderRadius: radius, child: card),
    );
    if (!cover) return outlined;
    // The whole title on hover (mouse only: a long press opens the dialog).
    return Tooltip(
      message: widget.data.title,
      triggerMode: TooltipTriggerMode.manual,
      waitDuration: const Duration(milliseconds: 500),
      child: outlined,
    );
  }
}

/// Colour roles for [LiveRoomCard] and [RoomRow].
abstract final class LiveRoomCardColors {
  /// The resting L1 card surface for [scheme] and [brightness].
  static Color surface(ColorScheme scheme, Brightness brightness) =>
      brightness == Brightness.dark ? scheme.surfaceContainerLow : scheme.surfaceContainerLowest;

  /// The dimming over an offline room's cover (a plain layer, no filter).
  static const Color offlineDim = Color(0x61000000);

  /// A badge on a cover: dark enough on bright and dark pictures.
  static const Color chip = Color(0x8C000000);

  /// The heart of a followed room: the TV's pink (V02.12).
  static const Color followed = TvColors.followed;
}

/// Heights of [LiveRoomCard], unified directly with [RoomCardLayoutMetrics]
/// so fixed-extent grids and cards share one exact height calculator (`DS-072`).
abstract final class LiveRoomCardMetrics {
  /// The caption height beneath a 16:9 cover.
  static double captionHeight({
    required bool dense,
    RoomCardAppearance appearance = RoomCardAppearance.standard,
    TextScaler textScaler = TextScaler.noScaling,
    LiveFontSizes fontSizes = const LiveFontSizes(),
  }) => RoomCardLayoutMetrics.captionHeight(
    dense: dense,
    appearance: appearance,
    textScaler: textScaler,
    fontSizes: fontSizes,
  );

  /// Total main-axis extent of a card [itemWidth] wide.
  static double extent({
    required double itemWidth,
    required bool dense,
    RoomCardAppearance appearance = RoomCardAppearance.standard,
    TextScaler textScaler = TextScaler.noScaling,
    LiveFontSizes fontSizes = const LiveFontSizes(),
  }) => RoomCardLayoutMetrics.gridMainAxisExtent(
    itemWidth: itemWidth,
    appearance: appearance,
    dense: dense,
    textScaler: textScaler,
    fontSizes: fontSizes,
  );
}

final class _Parts {
  new({required this.card, required this.theme, required this.tokens, required this.words, required this.marqueeActive})
    : styles = AppTextStyles(theme),
      scheme = theme.colorScheme;

  final LiveRoomCard card;
  final ThemeData theme;
  final LiveColorTokens tokens;
  final LiveUiStrings words;
  final bool marqueeActive;
  final AppTextStyles styles;
  final ColorScheme scheme;

  RoomCardData get data => card.data;
  RoomCardAppearance get appearance => card.appearance;
  bool get dense => card.dense;
  bool get showPlatform => LiveRoomCard.showsPlatform(appearance, mixedPlatforms: card.mixedPlatforms);
  bool get showReplay => appearance.showReplayBadge && data.isReplay;
  bool get showLiveDot => data.isLive && !data.isReplay && !data.isOffline && !card.statusPending;
  bool get showAudience => appearance.showAudience && !card.statusPending && !data.isOffline && data.isLive;

  String get platformLabel {
    final name = data.platformName?.trim();
    return name != null && name.isNotEmpty ? name : data.platformId.toUpperCase();
  }

  String? get restriction {
    final text = data.restrictionLabel?.trim();
    return text != null && text.isNotEmpty ? text : null;
  }

  String get pendingText => card.statusPendingLabel ?? words.verifying;

  Widget coverPlaceholder() => ColoredBox(
    key: const ValueKey('room-card-cover-placeholder'),
    color: tokens.surface2,
    child: Center(
      child: Icon(AppIcons.coverPlaceholder, size: dense ? 26 : 32, color: tokens.inkMuted.withValues(alpha: 0.55)),
    ),
  );

  Widget coverImage() {
    final url = data.coverUrl?.trim() ?? '';
    if (url.isEmpty) return coverPlaceholder();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 240.0;
        final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context)).round().clamp(240, 720);
        return LiveNetworkImage(
          url: url,
          memCacheWidth: cacheWidth,
          deferWhileFlinging: true,
          placeholder: (_) => coverPlaceholder(),
          error: (_) => coverPlaceholder(),
        );
      },
    );
  }

  Widget _statusDot(Color color, {Key? key}) => Container(
    key: key,
    width: 6,
    height: 6,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  Widget platformChip({bool includeLiveDot = false}) => CoverChip(
    key: const ValueKey('room-card-platform-badge'),
    leading: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        if (includeLiveDot) _statusDot(tokens.live, key: const ValueKey('room-card-live-dot')),
        ClipRRect(borderRadius: AppRadii.xs, child: PlatformLogo(data.platformId, size: 14)),
      ],
    ),
    text: platformLabel,
  );

  Widget replayChip() => CoverChip(
    key: const ValueKey('room-card-replay-badge'),
    icon: AppIcons.replay,
    text: words.replay,
    background: tokens.rec,
    foreground: tokens.onRec,
  );

  Widget audienceChip({bool includeLiveDot = false}) {
    final audience = data.audience ?? const RoomAudience(kind: RoomAudienceKind.unknown, value: '');
    final label = switch (audience.kind) {
      RoomAudienceKind.popularity => words.audiencePopularity,
      RoomAudienceKind.onlineViewers => words.audienceOnline,
      RoomAudienceKind.totalViewers => words.audienceTotal,
      RoomAudienceKind.followers => words.audienceFollowers,
      RoomAudienceKind.unknown => words.audienceCount,
    };
    final value = audience.value.isEmpty ? words.audienceWaiting : audience.value;
    final icon = switch (audience.kind) {
      RoomAudienceKind.onlineViewers => AppIcons.audienceOnline,
      RoomAudienceKind.followers => AppIcons.audienceFollowers,
      RoomAudienceKind.totalViewers => AppIcons.audienceTotal,
      _ => AppIcons.audienceHeat,
    };
    return CoverChip(
      key: const ValueKey('cover-audience-metric'),
      leading: includeLiveDot
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 3,
              children: [
                _statusDot(tokens.live, key: const ValueKey('room-card-live-dot')),
                Icon(icon, size: 13, color: OnVideoColors.foreground),
              ],
            )
          : null,
      icon: includeLiveDot ? null : icon,
      text: value,
      tabular: true,
      tooltip: '$label $value',
    );
  }

  Widget followedMark() => _followed(
    Container(
      width: 22,
      height: 22,
      decoration: const BoxDecoration(color: LiveRoomCardColors.chip, shape: BoxShape.circle),
      child: const Icon(AppIcons.followedHeart, size: 14, color: LiveRoomCardColors.followed),
    ),
  );

  Widget _followed(Widget heart) => Semantics(
    key: const ValueKey('room-card-followed'),
    label: words.followed,
    child: Tooltip(message: words.followed, excludeFromSemantics: true, child: heart),
  );

  Widget deleteButton({required bool onCover}) => IconButton(
    key: const ValueKey('room-card-delete'),
    tooltip: card.deleteTooltip ?? words.delete,
    onPressed: card.onDelete,
    padding: onCover ? const EdgeInsets.all(10) : EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: onCover
        ? DecoratedBox(
            decoration: const BoxDecoration(color: OnVideoColors.scrim, shape: BoxShape.circle),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(AppIcons.delete, color: OnVideoColors.foreground, size: dense ? 16 : 18),
            ),
          )
        : Icon(AppIcons.delete, size: dense ? 17 : 19),
  );

  Widget avatar() => KeyedSubtree(
    key: const ValueKey('room-card-avatar'),
    child: CommonAvatar(avatarUrl: data.avatarUrl, fallbackName: data.anchorName, dense: dense),
  );

  bool get scrollName =>
      appearance.showAnchorName && appearance.textScrollTarget == RoomCardTextScrollTarget.anchorName;

  bool get showDuration => appearance.showLiveDuration && (data.durationLabel?.isNotEmpty ?? false);

  TextStyle get secondaryStyle =>
      (dense ? styles.t12 : styles.t13).copyWith(height: 1.3, fontWeight: FontWeight.w400, color: tokens.inkSecondary);

  Widget title() => OverflowMarqueeText(
    data.title,
    key: const ValueKey('room-card-title'),
    // Hover/focus-only marquee so idle grids stay calm (`DS-085`, `BR-030`).
    enabled:
        marqueeActive &&
        scrollName &&
        data.introLine != null &&
        data.title.trim().toLowerCase() == data.anchorName.trim().toLowerCase(),
    style: (dense ? styles.t13 : styles.t15).copyWith(height: 1.3, fontWeight: FontWeight.w600, color: tokens.ink),
  );

  /// The second line keeps the full caption width, independently of time.
  Widget anchorName() => OverflowMarqueeText(
    data.introLine ?? data.anchorName,
    key: const ValueKey('room-card-anchor-name'),
    enabled: marqueeActive && scrollName && data.introLine == null,
    style: secondaryStyle,
  );

  /// Live duration sits in its own caption metadata line so it never collides
  /// with cover badges or squeezes the streamer name (`BR-030`, `BR-112`).
  Widget duration({TextStyle? style}) => OverflowMarqueeText(
    data.durationLabel!,
    key: const ValueKey('room-card-duration'),
    enabled: marqueeActive && appearance.textScrollTarget == RoomCardTextScrollTarget.duration,
    style: (style ?? secondaryStyle).tabular,
  );

  Widget cover(BuildContext context) {
    final topRadius = BorderRadius.vertical(top: Radius.circular(appearance.cornerRadius));
    final restricted = restriction;
    // Cap cover overlays strictly to <= 2 non-colliding slots:
    // Slot 1 (top-start): platform / REC / live dot / followed (or secondary status when restricted).
    // Slot 2 (bottom-end): primary status or tabular audience heat.
    final liveDotInTopSlot = showLiveDot && showPlatform;
    final liveDotInAudienceSlot = showLiveDot && !liveDotInTopSlot;

    final topSlotItems = <Widget>[
      if (showPlatform) Flexible(child: platformChip(includeLiveDot: liveDotInTopSlot)),
      if (showReplay) replayChip(),
      if (card.followed) followedMark(),
      if (restricted != null && (card.statusPending || data.isOffline || showAudience))
        Flexible(
          child: CoverChip(
            key: const ValueKey('room-card-restriction'),
            icon: AppIcons.restrictedBadge,
            text: restricted,
          ),
        ),
    ];

    final Widget? bottomEndChip;
    if (card.statusPending) {
      bottomEndChip = CoverChip(
        key: const ValueKey('room-card-pending'),
        icon: AppIcons.statusPending,
        text: pendingText,
      );
    } else if (data.isOffline) {
      bottomEndChip = CoverChip(key: const ValueKey('room-card-offline'), text: words.offline);
    } else if (showAudience) {
      bottomEndChip = audienceChip(includeLiveDot: liveDotInAudienceSlot);
    } else if (restricted != null) {
      bottomEndChip = CoverChip(
        key: const ValueKey('room-card-restriction'),
        icon: AppIcons.restrictedBadge,
        text: restricted,
      );
    } else {
      bottomEndChip = null;
    }

    final captionHeight = LiveRoomCardMetrics.captionHeight(
      dense: dense,
      appearance: appearance,
      textScaler: MediaQuery.textScalerOf(context),
      fontSizes: LiveFontSizes.of(theme.textTheme),
    );
    return Column(
      key: const ValueKey('room-card-cover-layout'),
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(borderRadius: topRadius, child: coverImage()),
              if (data.isOffline && !card.statusPending)
                DecoratedBox(
                  key: const ValueKey('room-card-offline-dim'),
                  decoration: BoxDecoration(color: LiveRoomCardColors.offlineDim, borderRadius: topRadius),
                ),
              if (topSlotItems.isNotEmpty)
                PositionedDirectional(
                  key: const ValueKey('room-card-cover-top-slot'),
                  start: AppSpacing.xs,
                  end: card.showDelete ? 48 : AppSpacing.xs,
                  top: AppSpacing.xs,
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: AppSpacing.xxs, children: topSlotItems),
                ),
              if (bottomEndChip != null)
                PositionedDirectional(
                  key: const ValueKey('room-card-cover-metadata'),
                  start: AppSpacing.xs,
                  end: AppSpacing.xs,
                  bottom: AppSpacing.xs,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [Flexible(child: bottomEndChip)],
                  ),
                ),
              if (card.showDelete) PositionedDirectional(end: 0, top: 0, child: deleteButton(onCover: true)),
            ],
          ),
        ),
        SizedBox(
          height: captionHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: dense ? 10 : AppSpacing.sm),
            child: Row(
              children: [
                if (appearance.showAvatar) ...[avatar(), SizedBox(width: dense ? AppSpacing.xs : AppSpacing.sm)],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      title(),
                      if (appearance.showAnchorName) ...[const SizedBox(height: 2), anchorName()],
                      if (showDuration) ...[const SizedBox(height: 2), duration()],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget? compactTrailing(double width, double textScale) {
    final minimumMetricWidth = card.showDelete ? 360.0 : (dense ? 260.0 : 300.0);
    final canShowMetrics = width >= minimumMetricWidth && textScale < 1.8;
    final restricted = restriction;
    final children = <Widget>[
      if (canShowMetrics) ...[
        if (showPlatform) platformChip(),
        if (card.followed) followedMark(),
        if (restricted != null)
          CoverChip(key: const ValueKey('room-card-restriction'), icon: AppIcons.restrictedBadge, text: restricted),
        if (card.statusPending)
          CoverChip(key: const ValueKey('room-card-pending'), icon: AppIcons.statusPending, text: pendingText)
        else if (data.isOffline)
          CoverChip(key: const ValueKey('room-card-offline'), text: words.offline)
        else if (showAudience)
          audienceChip(includeLiveDot: showLiveDot)
        else if (showReplay)
          replayChip(),
      ] else ...[
        if (card.followed) _followed(const Icon(AppIcons.followedHeart, size: 18, color: LiveRoomCardColors.followed)),
        if (card.statusPending) Tooltip(message: pendingText, child: const Icon(AppIcons.statusPending, size: 18)),
      ],
      if (card.showDelete) deleteButton(onCover: false),
    ];
    if (children.isEmpty) return null;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: Row(mainAxisSize: MainAxisSize.min, spacing: AppSpacing.xxs, children: children),
    );
  }

  Widget compact(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScaler = MediaQuery.textScalerOf(context);
      final height = RoomCardLayoutMetrics.compactHeight(
        appearance: appearance,
        dense: dense,
        hasAction: card.showDelete,
        textScaler: textScaler,
        fontSizes: LiveFontSizes.of(theme.textTheme),
      );
      final trailing = compactTrailing(constraints.maxWidth, textScaler.scale(1));
      return SizedBox(
        key: const ValueKey('room-card-compact-layout'),
        height: height,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: dense ? AppSpacing.xs : 10, vertical: dense ? AppSpacing.xs : 10),
          child: Row(
            children: [
              if (appearance.showAvatar) ...[avatar(), SizedBox(width: dense ? AppSpacing.xs : 10)],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title(),
                    if (appearance.showAnchorName) ...[SizedBox(height: dense ? 2 : 3), anchorName()],
                    if (showDuration) ...[SizedBox(height: dense ? 2 : 3), duration()],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      );
    },
  );
}

/// A 22-high capsule badge over a room card's cover.
class CoverChip extends StatelessWidget {
  /// Creates the badge.
  const new({
    required this.text,
    this.leading,
    this.icon,
    this.background,
    this.foreground,
    this.tabular = false,
    this.tooltip,
    this.labelBuilder,
    super.key,
  });

  /// The label.
  final String text;

  /// Optional leading widget (logo or status dot).
  final Widget? leading;

  /// Optional leading icon when [leading] is null.
  final IconData? icon;

  /// Pill fill; defaults to [LiveRoomCardColors.chip].
  final Color? background;

  /// Ink colour; defaults to [OnVideoColors.foreground].
  final Color? foreground;

  /// Use tabular figures for numbers.
  final bool tabular;

  /// Shown on hover and read by screen readers.
  final String? tooltip;

  /// Optional label with the badge's resolved style.
  final Widget Function(TextStyle style)? labelBuilder;

  @override
  Widget build(BuildContext context) {
    final ink = foreground ?? OnVideoColors.foreground;
    var style = (Theme.of(context).textTheme.labelMedium ?? const TextStyle()).copyWith(
      height: 1.2,
      color: ink,
      fontWeight: FontWeight.w600,
    );
    if (tabular) style = style.tabular;
    final chip = Container(
      height: 22,
      padding: EdgeInsetsDirectional.only(start: leading != null ? 5 : 7, end: 7),
      decoration: BoxDecoration(color: background ?? LiveRoomCardColors.chip, borderRadius: AppRadii.pill),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.xxs,
        children: [
          if (leading case final picture?) picture else if (icon case final glyph?) Icon(glyph, size: 14, color: ink),
          Flexible(
            child:
                labelBuilder?.call(style) ??
                Text(text, maxLines: 1, softWrap: false, overflow: TextOverflow.fade, style: style),
          ),
        ],
      ),
    );
    // On the picture like the player's controls: words grow at most 1.3× so
    // they stay inside the 22-high capsule.
    final capped = MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: chip);
    final message = tooltip;
    if (message == null) return capped;
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(label: message, container: true, excludeSemantics: true, child: capped),
    );
  }
}

/// The static placeholder of a [LiveRoomCard] while the first rooms load:
/// exact same size and hairline L1 framing, no shimmer animation.
class RoomCardSkeleton extends StatelessWidget {
  /// Creates the placeholder.
  const new({this.appearance = RoomCardAppearance.standard, this.dense = true, super.key});

  /// The card settings (radius, layout, avatar).
  final RoomCardAppearance appearance;

  /// The small form.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final block = tokens.surface2;
    final radius = BorderRadius.circular(appearance.cornerRadius);
    final topRadius = BorderRadius.vertical(top: Radius.circular(appearance.cornerRadius));
    Widget bar(double factor) => FractionallySizedBox(
      widthFactor: factor,
      child: Container(
        height: 10,
        decoration: BoxDecoration(color: block, borderRadius: AppRadii.xs),
      ),
    );
    final avatarSize = dense ? 34.0 : 40.0;
    final caption = Row(
      children: [
        if (appearance.showAvatar) ...[
          Container(
            width: avatarSize,
            height: avatarSize,
            decoration: BoxDecoration(color: block, shape: BoxShape.circle),
          ),
          SizedBox(width: dense ? AppSpacing.xs : AppSpacing.sm),
        ],
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(0.86),
              const SizedBox(height: AppSpacing.xs),
              bar(0.46),
            ],
          ),
        ),
      ],
    );
    final compact = appearance.layout == RoomCardLayout.compact;
    return DecoratedBox(
      key: const ValueKey('room-card-skeleton'),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: radius,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: compact
          ? SizedBox(
              height: RoomCardLayoutMetrics.compactHeight(
                appearance: appearance,
                dense: dense,
                textScaler: MediaQuery.textScalerOf(context),
                fontSizes: LiveFontSizes.of(theme.textTheme),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: caption,
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: block, borderRadius: topRadius),
                  ),
                ),
                SizedBox(
                  height: LiveRoomCardMetrics.captionHeight(
                    dense: dense,
                    appearance: appearance,
                    textScaler: MediaQuery.textScalerOf(context),
                    fontSizes: LiveFontSizes.of(theme.textTheme),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: dense ? 10 : AppSpacing.sm),
                    child: caption,
                  ),
                ),
              ],
            ),
    );
  }
}

/// A room as one horizontal row (`DS-073`): 12 px radius L1 surface with 1 px
/// hairline, RTL-safe platform badge corner, canonical [FocusRing], and 64 min
/// height.
class RoomRow extends StatefulWidget {
  /// Creates the row.
  const new({required this.data, this.onTap, this.onLongPress, this.trailing, super.key});

  /// What to show ([RoomCardData.anchorName] first, then the title).
  final RoomCardData data;

  /// Opens the room.
  final VoidCallback? onTap;

  /// Opens the card dialog (long press and right click).
  final VoidCallback? onLongPress;

  /// Shown at the end of the row (a status).
  final Widget? trailing;

  /// The row's height before text scaling.
  static const double height = 64;

  @override
  State<RoomRow> createState() => _RoomRowState();
}

class _RoomRowState extends State<RoomRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final styles = AppTextStyles(theme);
    final data = widget.data;
    final surface = tokens.surface;
    final row = Material(
      color: _hovered ? tokens.surface2 : surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.md,
        side: BorderSide(color: tokens.borderSubtle),
      ),
      child: InkWell(
        borderRadius: AppRadii.md,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onLongPress,
        onHover: (value) => setState(() => _hovered = value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: RoomRow.height),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                SizedBox.square(
                  dimension: 40,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      CommonAvatar(avatarUrl: data.avatarUrl, fallbackName: data.anchorName),
                      PositionedDirectional(
                        end: -3,
                        bottom: -3,
                        child: Container(
                          key: const ValueKey('room-row-platform'),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: AppRadii.xs,
                            border: Border.all(color: surface, width: 2),
                          ),
                          child: ClipRRect(
                            borderRadius: AppRadii.xs,
                            child: PlatformLogo(data.platformId, size: AppIconSizes.sm),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.durationLabel == null ? data.anchorName : '${data.anchorName} · ${data.durationLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: styles.t15.copyWith(fontWeight: FontWeight.w600, height: 1.4, color: tokens.ink),
                      ),
                      Text(
                        data.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: styles.t13.copyWith(height: 1.4, color: tokens.inkSecondary),
                      ),
                    ],
                  ),
                ),
                ?widget.trailing,
              ],
            ),
          ),
        ),
      ),
    );
    return FocusRing(child: row);
  }
}
