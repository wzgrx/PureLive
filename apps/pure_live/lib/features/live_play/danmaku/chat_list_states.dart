part of 'chat_list.dart';

/// The line above the chat list about Bilibili's names (B06 c1): an info
/// mark, [text] and a [action] button that logs in.
class ChatNameHintBar extends StatelessWidget {
  /// Creates the line.
  const new({required this.text, required this.action, required this.onAction, required this.onDismiss, super.key});

  /// What happens to the names.
  final String text;

  /// The button's label.
  final String action;

  /// Opens the login.
  final VoidCallback onAction;

  /// Dismisses for the current room visit, including reconnects and rotation.
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      key: const ValueKey('live-play-name-hint'),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 4),
        child: Row(
          children: [
            Icon(AppIcons.info, size: 16, color: scheme.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSecondaryContainer),
              ),
            ),
            TextButton(
              key: const ValueKey('live-play-name-hint-login'),
              // The bar's ink: the primary colour falls under 4.5:1 on the
              // secondary container in the light theme (A05.1).
              style: TextButton.styleFrom(foregroundColor: scheme.onSecondaryContainer),
              onPressed: onAction,
              child: Text(action),
            ),
            IconButton(
              key: const ValueKey('live-play-name-hint-dismiss'),
              tooltip: i18n('close'),
              color: scheme.onSecondaryContainer,
              icon: const Icon(AppIcons.close, size: 18),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

/// The chat list's state before its first message, and with the danmaku
/// display off (docs/A-界面设计/A08-弹幕界面/A08.1-弹幕列表和弹幕设置页 c2, c3): an icon or a spinner, a line,
/// a reason and at most one button.
class ChatListState extends StatelessWidget {
  /// Creates the state.
  const new({
    required this.title,
    this.subtitle,
    this.icon,
    this.busy = false,
    this.action,
    this.actionIcon,
    this.onAction,
    super.key,
  });

  /// The line.
  final String title;

  /// The reason, or what still works.
  final String? subtitle;

  /// The icon.
  final IconData? icon;

  /// A spinner instead of the icon.
  final bool busy;

  /// The button's words.
  final String? action;

  /// The button's icon.
  final IconData? actionIcon;

  /// The button.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 3))
            else if (icon != null)
              Icon(icon, size: 32, color: scheme.onSurfaceVariant),
            const SizedBox(height: 10),
            Text(
              title,
              key: const ValueKey('live-play-chat-state-title'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.emphasis.copyWith(fontSize: 15, color: scheme.onSurface),
            ),
            if (subtitle case final text?) ...[
              const SizedBox(height: 6),
              Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
              ),
            ],
            if (action != null && onAction != null) ...[
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                key: const ValueKey('live-play-chat-state-action'),
                onPressed: onAction,
                icon: actionIcon == null ? null : Icon(actionIcon, size: 18),
                label: Text(action!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The chat area of a room that is not on air (docs/A-界面设计/A07-直播间界面/A07.7-直播间的状态 c7): the
/// streamer's announcement when the platform gave one (folded to three
/// lines, "展开" shows it all), and "开播后这里显示弹幕".
class RoomNoticeState extends StatefulWidget {
  /// Creates the area for [room].
  const new({required this.room, super.key});

  /// The room.
  final LiveRoom room;

  @override
  State<RoomNoticeState> createState() => _RoomNoticeStateState();
}

class _RoomNoticeStateState extends State<RoomNoticeState> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final notice = (widget.room.notice ?? widget.room.introduction ?? '').trim();
    return ListView(
      key: const ValueKey('live-play-chat-offline'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      children: [
        if (notice.isNotEmpty) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              color: LiveColorTokens.of(context).surface2,
              borderRadius: AppRadii.md,
              border: Border.all(color: LiveColorTokens.of(context).borderSubtle),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final formatted = platformNotice(notice);
                  final textStyle = theme.textTheme.bodyLarge?.regular.copyWith(fontSize: 14, height: 1.5);
                  final painter = TextPainter(
                    text: TextSpan(text: formatted, style: textStyle),
                    maxLines: 1,
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                  )..layout(maxWidth: constraints.maxWidth);
                  final overflows = painter.didExceedMaxLines;
                  painter.dispose();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i18n('live_play_info_notice'),
                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatted,
                        key: const ValueKey('live-play-offline-notice'),
                        maxLines: _open ? null : 1,
                        overflow: _open ? null : TextOverflow.ellipsis,
                        style: textStyle,
                      ),
                      if (overflows)
                        TextButton(
                          key: const ValueKey('live-play-offline-notice-more'),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 36)),
                          onPressed: () => setState(() => _open = !_open),
                          child: Text(i18n(_open ? 'live_play_details_fold' : 'live_play_details_expand')),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        Center(
          child: DecoratedBox(
            decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Text(
                i18n('live_play_chat_after_live'),
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
