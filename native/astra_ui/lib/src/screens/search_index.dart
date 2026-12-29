import 'package:purelive_astra_ui/library_field_64.dart';
import 'package:material_ui/material_ui.dart';

import '../media_icons.dart';
import '../visual_elements.dart';

/// The host owns the editing session, clipboard permissions and request lifetime.
class AstraSearchToolbar extends StatelessWidget {
  const AstraSearchToolbar({
    super.key,
    required this.leading,
    required this.controller,
    required this.focus,
    required this.hint,
    required this.suffix,
    required this.actionLabel,
    required this.onAction,
    required this.onSubmit,
    this.onChanged,
    this.autofocus = false,
    this.autocorrect = true,
    this.busy = false,
  });

  final Widget leading, suffix;
  final TextEditingController controller;
  final FocusNode focus;
  final String hint, actionLabel;
  final VoidCallback? onAction;
  final ValueChanged<String> onSubmit;
  final ValueChanged<String>? onChanged;
  final bool autofocus, autocorrect, busy;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final tight = box.maxWidth < 300 || box.maxWidth < 246 * scale;
      final measure = TextPainter(
        text: TextSpan(text: actionLabel, style: theme.textTheme.labelLarge),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final iconOnly = tight || measure.width + 20 > box.maxWidth * .24;
      measure.dispose();
      return Row(
        children: [
          leading,
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              autofocus: autofocus,
              autocorrect: autocorrect,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              onSubmitted: onSubmit,
              style: theme.textTheme.bodyMedium,
              decoration: libraryField64(InputDecoration(
                hintText: hint,
                hintMaxLines: 1,
                filled: true,
                fillColor: colors.surfaceContainerLowest,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: tight ? 12 : 4,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide(color: colors.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: .65),
                  ),
                ),
                prefixIcon: tight
                    ? null
                    : const Icon(AstraIcons.search, size: 19),
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
                suffixIcon: suffix,
              ),Theme.of(context).colorScheme),
            ),
          ),
          if (iconOnly)
            IconButton(
              key: const ValueKey('query-submit'),
              tooltip: actionLabel,
              onPressed: onAction,
              icon: Icon(busy ? Icons.stop_circle_outlined : AstraIcons.search),
            )
          else
            TextButton(
              key: const ValueKey('query-submit'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: onAction,
              child: Text(actionLabel),
            ),
        ],
      );
    },
  );
}

/// One control for both the live scope switch and the Studio fixture.
class AstraSearchModeButton extends StatelessWidget {
  const AstraSearchModeButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.compact = false,
  });

  final String label;
  final bool selected, compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            backgroundColor: selected ? colors.primaryContainer : null,
            foregroundColor: selected
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant,
          ),
          onPressed: onPressed,
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}

/// Remains scrollable when the IME leaves only a short viewport.
class AstraSearchPrompt extends StatelessWidget {
  const AstraSearchPrompt({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title, description;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final flat = box.maxHeight < 320 && box.maxWidth >= 510;
      final symbol = icon == AstraIcons.search
          ? ExcludeSemantics(
              child: CircleAvatar(
                radius: 30,
                backgroundColor: colors.primaryContainer.withValues(alpha: .5),
                child: Icon(icon, size: 28, color: colors.primary),
              ),
            )
          : AstraStateMark(icon);
      final message = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: flat
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: flat ? TextAlign.start : TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            textAlign: flat ? TextAlign.start : TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                minimumSize: const Size(48, 44),
              ),
              onPressed: onAction,
              child: Text(action!, textAlign: TextAlign.center),
            ),
          ],
        ],
      );
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 510),
            child: flat
                ? Row(
                    children: [
                      symbol,
                      const SizedBox(width: 16),
                      Expanded(child: message),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [symbol, const SizedBox(height: 14), message],
                  ),
          ),
        ),
      );
    },
  );
}
