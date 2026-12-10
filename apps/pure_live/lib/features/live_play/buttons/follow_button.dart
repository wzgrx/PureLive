import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_live_alert.dart';
import 'package:pure_live/shared/rooms/room_menu.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Where a [FollowButton] sits, selecting between standard surface tokens and
/// translucent on-video dark tokens while keeping ONE unified pill grammar
/// (PureLive v6.0 RM-049).
enum FollowButtonPlace {
  /// The room's app bar.
  bar,

  /// The room details sheet/panel.
  details,

  /// Over the dark video stage (Portrait-FS / Landscape-FS).
  video,
}

/// What the followed room's small menu chose.
enum _FollowChoice { liveAlert, unfollow }

/// Follow and unfollow (RM-049): ONE unified `FollowPill` grammar across
/// Portrait AppBar, Wide AppBar, Details sheet, and Fullscreen video
/// (`surface: standard | onVideo`).
///
/// Unfollowing asks first in an [AppAnchoredMenu] (Forced-Dark when
/// [place] == [FollowButtonPlace.video]) and then offers "撤销".
class FollowButton extends ConsumerStatefulWidget {
  /// Creates the button for [room].
  const new({required this.room, this.latest, this.place = FollowButtonPlace.bar, this.compact = false, super.key});

  /// The room.
  final LiveRoom room;

  /// The room as known at the tap (its newest title and audience go into
  /// the follow list); [room] when null.
  final LiveRoom Function()? latest;

  /// Where the button sits.
  final FollowButtonPlace place;

  /// Compact icon-only form for very narrow bars (subtle 36 px circle inside a
  /// 48 px touch target, never an oversized screaming circle).
  final bool compact;

  @override
  ConsumerState<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<FollowButton> {
  bool _pending = false;
  bool _asking = false;
  late Stream<bool> _followed;

  @override
  void initState() {
    super.initState();
    _followed = ref.read(storeProvider).follows.watchContains(widget.room);
  }

  @override
  void didUpdateWidget(FollowButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.room.hasSameIdentity(widget.room)) {
      _followed = ref.read(storeProvider).follows.watchContains(widget.room);
    }
  }

  Future<void> _toggle(bool followed) async {
    if (_pending || _asking) return;
    final room = widget.latest?.call() ?? widget.room;
    final store = ref.read(storeProvider);
    final onVideo = widget.place == FollowButtonPlace.video;
    if (followed) {
      _asking = true;
      final _FollowChoice? chosen;
      final alertOn = roomLiveAlertOn(store.settings, room);
      try {
        chosen = await AppAnchoredMenu.show<_FollowChoice>(
          context,
          title: '${room.displayNick(platformName(room.platform))} · ${platformName(room.platform)}',
          preferAbove: onVideo,
          onVideo: onVideo,
          entries: [
            if (liveAlertsAvailable)
              AppMenuEntry(
                key: const ValueKey('follow-live-alert'),
                value: _FollowChoice.liveAlert,
                icon: alertOn ? AppIcons.liveAlertOff : AppIcons.settingsLiveAlert,
                label: i18n(alertOn ? 'room_live_alert_turn_off' : 'room_live_alert_turn_on'),
              ),
            AppMenuEntry(
              key: const ValueKey('unfollow-confirm'),
              value: _FollowChoice.unfollow,
              icon: AppIcons.unfollow,
              label: i18n('unfollow'),
              danger: true,
            ),
          ],
        );
      } finally {
        _asking = false;
      }
      if (!mounted || chosen == null) return;
      if (chosen == _FollowChoice.liveAlert) {
        await toggleRoomLiveAlert(context, store: store, room: room);
        return;
      }
    }
    setState(() => _pending = true);
    try {
      if (followed) {
        await unfollowRoom(context, store: store, room: room, confirmed: true);
      } else if (await store.follows.add(room)) {
        AppNavigator.toast(i18n('live_play_followed_toast'));
      }
    } on Object {
      AppNavigator.toast(i18n('favorite_changes_save_failed'));
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  Widget _mark(IconData icon, Color color, {double size = 16}) => _pending
      ? SizedBox.square(
          dimension: size,
          child: CircularProgressIndicator(strokeWidth: 2, color: color),
        )
      : Icon(icon, size: size, color: color);

  Key get _key => switch (widget.place) {
    FollowButtonPlace.bar => const ValueKey('live-play-follow'),
    FollowButtonPlace.details => const ValueKey('live-play-details-follow'),
    FollowButtonPlace.video => const ValueKey('live-play-video-follow'),
  };

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _followed,
    builder: (context, snapshot) {
      final known = snapshot.hasData;
      final followed = snapshot.data ?? false;
      final onPressed = known && !_pending ? () => unawaited(_toggle(followed)) : null;
      return _pill(context, followed: followed, onPressed: onPressed);
    },
  );

  /// Unified FollowPill across bar, details, and video surfaces (RM-049).
  Widget _pill(BuildContext context, {required bool followed, required VoidCallback? onPressed}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final onVideo = widget.place == FollowButtonPlace.video;
    final icon = followed ? AppIcons.followedHeart : AppIcons.followHeart;
    final label = i18n(followed ? 'followed' : 'follow');
    final tooltip = i18n(followed ? 'unfollow' : 'follow');

    final Color background;
    final Color foreground;
    final Color? borderColor;
    if (onVideo) {
      background = followed ? OnVideoColors.followChip : tokens.live.withValues(alpha: 0.90);
      foreground = OnVideoColors.foreground;
      borderColor = followed ? OnVideoColors.borderSubtle : null;
    } else {
      background = followed ? tokens.surface2 : tokens.brandSoft;
      final brandInk = theme.brightness == Brightness.dark
          ? Color.lerp(scheme.primary, tokens.ink, 0.28)!
          : scheme.primary;
      foreground = followed ? tokens.inkSecondary : brandInk;
      borderColor = followed ? tokens.borderSubtle : scheme.primary.withValues(alpha: 0.28);
    }

    if (widget.compact) {
      return Tooltip(
        message: tooltip,
        child: FocusRing(
          borderRadius: AppRadii.pill,
          child: InkWell(
            key: _key,
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: kMinInteractiveDimension,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: background,
                    shape: BoxShape.circle,
                    border: borderColor != null ? Border.all(color: borderColor) : null,
                  ),
                  child: SizedBox.square(dimension: 34, child: Center(child: _mark(icon, foreground, size: 17))),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final height = onVideo ? 32.0 : 34.0;
    return Tooltip(
      message: tooltip,
      child: FocusRing(
        borderRadius: AppRadii.pill,
        child: InkWell(
          key: _key,
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: kMinInteractiveDimension, minHeight: kMinInteractiveDimension),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                widthFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: AppRadii.pill,
                    border: borderColor != null ? Border.all(color: borderColor) : null,
                  ),
                  child: SizedBox(
                    height: height,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _mark(icon, foreground, size: 15),
                          const SizedBox(width: 5),
                          Text(
                            label,
                            maxLines: 1,
                            style: theme.textTheme.labelLarge?.emphasis.copyWith(color: foreground),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
