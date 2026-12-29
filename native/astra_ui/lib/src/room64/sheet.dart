import 'package:material_ui/material_ui.dart';

import '../words.dart';
import '../tokens/surface_scale.dart';

/// Fixed shell. Scroll only the controls, keeping the exit and selected tab visible.
class RoomSheetTitle extends StatelessWidget {
  const RoomSheetTitle(
    this.title, {
    super.key,
    this.leading,
    this.trailing,
    this.handle = true,
  });
  final String title;
  final Widget? leading, trailing;
  final bool handle;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (handle)
          Center(
            child: Container(
              width: 34,
              height: 4,
              margin: const EdgeInsets.only(top: 9, bottom: 1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: c.outlineVariant,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(left: leading == null ? 20 : 4, right: 8),
          child: Row(
            children: [
              if (leading != null) leading!,
              Expanded(
                child: Semantics(
                  header: true,
                  child: AstraText(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: leading == null
                        ? TextAlign.start
                        : TextAlign.center,
                    style: t.textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              trailing ??
                  IconButton(
                    tooltip: ClientWords.of(context, '关闭'),
                    icon: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.surfaceContainerHigh,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.close_rounded,
                          size: 17,
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A single moving selection. No outlines or partial options at the viewport edge.
class RoomSegments extends StatelessWidget {
  const RoomSegments(
    this.items,
    this.selected,
    this.choose, {
    super.key,
    this.keyPrefix,
    this.leading = const [],
    this.decorate,
  });
  final Widget Function(int, Widget)? decorate;
  final List<String> items;
  final int selected;
  final ValueChanged<int> choose;
  final String? keyPrefix;
  final List<IconData> leading;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), c = theme.colorScheme;
    return LayoutBuilder(
      builder: (ctx, b) {
        final scale = MediaQuery.textScalerOf(ctx).scale(13);
        // Six two-character zone labels fit a 280px landscape tools
        // panel at normal scale. With large text keep rows balanced.
        final short =
            leading.isEmpty && items.every((s) => s.runes.length <= 2);
        final compact =
            scale > 16 ||
            b.maxWidth / items.length <
                (short
                    ? (scale * 2 + 12).clamp(44.0, double.infinity)
                    : scale * 3.8);
        Widget button(int i) {
          final active = selected == i;
          final color = active ? c.primary : c.onSurfaceVariant;
          return Semantics(
            selected: active,
            button: true,
            child: InkWell(
              key: keyPrefix == null ? null : ValueKey('$keyPrefix${i + 1}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => choose(i),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (leading.isNotEmpty &&
                            scale < 16 &&
                            b.maxWidth >= 335) ...[
                          Icon(leading[i], size: 16, color: color),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: AstraText(
                            items[i],
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: color,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        Widget piece(int i) => decorate?.call(i, button(i)) ?? button(i);
        if (compact ||
            items.length < 2 ||
            selected < 0 ||
            selected >= items.length) {
          final capacity = (b.maxWidth / (scale * 4.7)).floor().clamp(
            1,
            items.length,
          );
          final rows = (items.length / capacity).ceil();
          final cols = (items.length / rows).ceil();
          return Wrap(
            runSpacing: 3,
            children: [
              for (int i = 0; i < items.length; i++)
                SizedBox(
                  width: b.maxWidth / cols,
                  child: Material(
                    color: i == selected
                        ? c.primaryContainer
                        : c.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    child: piece(i),
                  ),
                ),
            ],
          );
        }
        return Material(
          color: c.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedAlign(
                  duration: Duration(
                    milliseconds: MediaQuery.disableAnimationsOf(ctx) ? 0 : 165,
                  ),
                  curve: Curves.easeOutCubic,
                  alignment: AlignmentDirectional(
                    -1 + selected * 2 / (items.length - 1),
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / items.length,
                    heightFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            width: .65,
                            color: c.outlineVariant.withValues(alpha: .6),
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x100b1938),
                              blurRadius: 5,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (int i = 0; i < items.length; i++)
                    Expanded(child: piece(i)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Group contiguous settings while preserving each action's original callback and key.
class RoomSettingGroup extends StatelessWidget {
  const RoomSettingGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme;
    return Material(
      color: c.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SurfaceScale64.card),
        side: SurfaceScale64.line(c),
      ),
      surfaceTintColor: Colors.transparent,
      child: ListTileTheme(
        data: t.listTileTheme.copyWith(
          titleTextStyle: t.textTheme.bodyLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: c.onSurface,
          ),
          subtitleTextStyle: t.textTheme.bodySmall?.copyWith(
            fontSize: 12,
            color: c.onSurfaceVariant,
            height: 1.4,
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          horizontalTitleGap: 12,
          iconColor: c.primary,
          minLeadingWidth: 22,
          minVerticalPadding: 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, item) in children.indexed) ...[
              if (i > 0 && item is! Slider && children[i - 1] is! Slider)
                Divider(
                  height: .6,
                  thickness: .6,
                  indent: 16,
                  endIndent: 16,
                  color: c.outlineVariant.withValues(alpha: .67),
                ),
              item,
            ],
          ],
        ),
      ),
    );
  }
}
