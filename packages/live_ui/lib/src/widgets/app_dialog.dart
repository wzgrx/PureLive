import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/scope.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/live_theme.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/widgets/dialog_buttons_theme.dart';
import 'package:live_ui/src/widgets/dialog_keys.dart';
import 'package:material_ui/material_ui.dart';

// The canonical modal dialog of PureLive v6.0 (Container 3 — [AppModalDialog]
// / [AppDialog]): confirm, message, input, card and option dialogs share one
// `L3 Elevated` 16 px surface with pinned 18/w600 header, auto-divided
// scrollable 14 px body, and aligned 12 px action footer.

/// Canonical alias for [AppDialog] (PureLive v6.0 Container 3).
typedef AppModalDialog = AppDialog;

/// The widest an ordinary modal dialog gets (440 px, clamped to viewport).
const double appDialogMaxWidth = 440;

/// The widest a wide modal dialog gets (520 px, clamped to viewport).
const double appDialogWideMaxWidth = 520;

/// The space a dialog keeps from every edge of the screen.
const double appDialogMargin = AppSpacing.md;

/// The canonical modal dialog (PureLive v6.0 Container 3): `L3 Elevated`
/// surface, 16 px corners (`AppRadii.dialog`), 1 px hairline border, bounded
/// to [appDialogMaxWidth] ([appDialogWideMaxWidth] when [wide]).
///
/// Pinned 18/w600 [title] (with RTL-safe directional leading [icon] spacing),
/// auto-divided scrollable 14 px [message] / [content] (`allowShortViewportScroll`
/// enabled by default), and aligned 12 px Cancel (`TextButton`) & Primary
/// (`FilledButton`) footer wired through [DialogButtonsTheme] and [DialogKeys].
class AppDialog extends StatelessWidget {
  /// Creates the dialog.
  const new({
    this.title,
    this.icon,
    this.message,
    this.content,
    this.actions = const [],
    this.leading,
    this.wide = false,
    this.onEnter,
    this.busy = false,
    this.autofocus = true,
    this.scrollable = true,
    this.allowShortViewportScroll,
    this.contentPadding,
    this.selectable = false,
    super.key,
  });

  /// The title; none for a short question.
  final String? title;

  /// An icon before the title, in the primary colour.
  final IconData? icon;

  /// The text under the title.
  final String? message;

  /// What comes under the message: a field, options, a list.
  final Widget? content;

  /// The buttons at the bottom end, "取消" first.
  final List<Widget> actions;

  /// A button or tick box at the bottom start.
  final Widget? leading;

  /// Long content: up to [appDialogWideMaxWidth] wide.
  final bool wide;

  /// The main button's action for Enter.
  final VoidCallback? onEnter;

  /// Saving: Back, Esc and a tap outside do nothing.
  final bool busy;

  /// Whether the dialog takes the keyboard focus when it opens (off when a
  /// field or a button inside takes it).
  final bool autofocus;

  /// Whether the middle scrolls as a whole (off when [content] scrolls by
  /// itself: a long list, a file browser).
  final bool scrollable;

  /// Allows the whole frame to scroll when a short viewport cannot leave a
  /// usable body below pinned chrome. Enabled by default when null; ignored
  /// when the content owns its own scroll view ([scrollable] is false).
  final bool? allowShortViewportScroll;

  /// The padding of the middle; by default 24 on the sides.
  final EdgeInsetsGeometry? contentPadding;

  /// Whether the [message] can be selected and copied (an error's details).
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final title = this.title;
    final message = this.message;
    final content = this.content;
    final hasBody = message != null || content != null;
    final hasButtons = actions.isNotEmpty || leading != null;
    final messageStyle = theme.textTheme.bodyLarge?.regular.copyWith(color: tokens.inkSecondary, height: 1.5);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (message != null)
          Padding(
            padding: contentPadding == null ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
            child: selectable
                ? SelectableText(message, key: const ValueKey('app-dialog-message'), style: messageStyle)
                : Text(message, key: const ValueKey('app-dialog-message'), style: messageStyle),
          ),
        if (message != null && content != null) const SizedBox(height: AppSpacing.sm),
        if (content != null && scrollable) content,
        if (content != null && !scrollable) Flexible(child: content),
      ],
    );
    final titleStyle = theme.textTheme.titleLarge?.emphasis.copyWith(color: tokens.ink);
    final maxWidth = wide ? appDialogWideMaxWidth : appDialogMaxWidth;
    return DialogButtonsTheme(
      child: DialogKeys(
        autofocus: autofocus,
        onEnter: busy ? null : onEnter,
        onEscape: busy ? () {} : null,
        child: PopScope(
          canPop: !busy,
          child: Dialog(
            backgroundColor: tokens.elevated,
            surfaceTintColor: Colors.transparent,
            elevation: isDark ? 8 : 6,
            shadowColor: scheme.shadow.withValues(alpha: isDark ? 0.45 : 0.20),
            shape: RoundedRectangleBorder(
              borderRadius: AppRadii.dialog,
              side: BorderSide(color: tokens.borderSubtle),
            ),
            insetPadding: const EdgeInsets.all(appDialogMargin),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: maxWidth,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final tight = constraints.hasBoundedHeight && constraints.maxHeight < 420;
                  final headerTop = tight ? 14.0 : AppSpacing.xl;
                  final top = title == null
                      ? (tight ? AppSpacing.md : AppSpacing.xl)
                      : (tight ? AppSpacing.xs : AppSpacing.sm);
                  final padding = (contentPadding ?? const EdgeInsets.symmetric(horizontal: AppSpacing.xl)).add(
                    EdgeInsets.only(top: top, bottom: hasButtons ? 0 : (tight ? AppSpacing.md : AppSpacing.xl)),
                  );
                  final paddedBody = Padding(padding: padding, child: body);
                  final buttons = !hasButtons
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            tight ? AppSpacing.xs : AppSpacing.md,
                            AppSpacing.md,
                            tight ? AppSpacing.xs : AppSpacing.md,
                          ),
                          child: Row(
                            children: [
                              if (leading case final leading?) ...[leading, const SizedBox(width: AppSpacing.xs)],
                              Expanded(
                                child: OverflowBar(
                                  alignment: MainAxisAlignment.end,
                                  spacing: AppSpacing.xs,
                                  overflowSpacing: AppSpacing.xs,
                                  overflowAlignment: OverflowBarAlignment.end,
                                  overflowDirection: VerticalDirection.up,
                                  children: actions,
                                ),
                              ),
                            ],
                          ),
                        );
                  final heading = title == null
                      ? null
                      : Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(AppSpacing.xl, headerTop, AppSpacing.xl, 0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (icon case final icon?)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(top: 2, end: AppSpacing.sm),
                                  child: Icon(icon, size: AppIconSizes.lg, color: scheme.primary),
                                ),
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(title, key: const ValueKey('app-dialog-title'), style: titleStyle),
                                ),
                              ),
                            ],
                          ),
                        );
                  var compact = false;
                  if ((allowShortViewportScroll ?? true) && scrollable && hasBody && constraints.hasBoundedHeight) {
                    final scaler = MediaQuery.textScalerOf(context);
                    var headerHeight = 0.0;
                    if (title != null) {
                      final painter = TextPainter(
                        text: TextSpan(text: title, style: DefaultTextStyle.of(context).style.merge(titleStyle)),
                        textDirection: Directionality.of(context),
                        textScaler: scaler,
                        locale: Localizations.maybeLocaleOf(context),
                      )..layout(maxWidth: math.max(1, constraints.maxWidth - 48 - (icon == null ? 0 : 36)));
                      headerHeight = headerTop + math.max(painter.height, icon == null ? 0 : 24);
                      painter.dispose();
                    }
                    final bodyStyle = theme.textTheme.bodyLarge;
                    final minimumBody =
                        math.max(
                          kMinInteractiveDimension,
                          2 * scaler.scale(bodyStyle?.fontSize ?? 14) * (bodyStyle?.height ?? 1.5),
                        ) +
                        top;
                    final labelStyle = theme.textTheme.labelLarge?.copyWith(
                      fontSize: theme.textTheme.bodyLarge?.fontSize,
                    );
                    final actionHeight = math.max(
                      kMinInteractiveDimension,
                      scaler.scale(labelStyle?.fontSize ?? 14) * (labelStyle?.height ?? 1.5) + 16,
                    );
                    var actionWidth = math.max(0, actions.length - 1) * 8.0;
                    var labelsKnown = leading == null;
                    for (final action in actions) {
                      final child = action is ButtonStyleButton ? action.child : null;
                      final label = child is _ActionLabel
                          ? child.label
                          : action is DialogCancelButton
                          ? action.label ?? LiveUiScope.of(context).strings.cancel
                          : child is Text
                          ? child.data
                          : null;
                      if (label == null) {
                        labelsKnown = false;
                        break;
                      }
                      final painter = TextPainter(
                        text: TextSpan(text: label, style: DefaultTextStyle.of(context).style.merge(labelStyle)),
                        textDirection: Directionality.of(context),
                        textScaler: scaler,
                        locale: Localizations.maybeLocaleOf(context),
                      )..layout();
                      actionWidth += math.max(kMinInteractiveDimension, painter.width + 48);
                      if (action is DialogActionButton && action.busy) actionWidth += 22;
                      painter.dispose();
                    }
                    // OverflowBar stacks all actions when their labelled touch
                    // targets do not fit. Unknown custom actions reserve rows.
                    final rows = labelsKnown && actionWidth <= constraints.maxWidth - 32
                        ? 1
                        : math.max(1, actions.length);
                    final buttonPadding = tight ? 16.0 : 32.0;
                    final actionBudget = !hasButtons
                        ? 24.0
                        : buttonPadding + rows * actionHeight + math.max(0, rows - 1) * 8;
                    compact = constraints.maxHeight < headerHeight + minimumBody + actionBudget;
                  }
                  return _DialogSections(
                    heading: heading,
                    body: hasBody ? paddedBody : null,
                    buttons: buttons,
                    hasButtons: hasButtons,
                    compact: compact,
                    scrollable: scrollable,
                    dividerColor: tokens.borderSubtle,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Stable subtrees retain editing/focus state when an IME changes the layout
// between pinned chrome and whole-frame scrolling in the same open route, and
// paint 1 px top/bottom scroll-boundary hairlines whenever body content overflows.
class _DialogSections extends StatefulWidget {
  const new({
    required this.heading,
    required this.body,
    required this.buttons,
    required this.hasButtons,
    required this.compact,
    required this.scrollable,
    required this.dividerColor,
  });

  final Widget? heading;
  final Widget? body;
  final Widget buttons;
  final bool hasButtons;
  final bool compact;
  final bool scrollable;
  final Color dividerColor;

  @override
  State<_DialogSections> createState() => _DialogSectionsState();
}

class _DialogSectionsState extends State<_DialogSections> {
  final GlobalKey<State<StatefulWidget>> _headerKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _bodyKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _buttonsKey = GlobalKey();
  final ScrollController _bodyScroll = ScrollController();

  bool _scrolledTop = false;
  bool _scrolledBottom = false;

  @override
  void initState() {
    super.initState();
    _scheduleMetricsSync();
  }

  @override
  void didUpdateWidget(covariant _DialogSections oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.compact != widget.compact || oldWidget.scrollable != widget.scrollable) {
      _scheduleMetricsSync();
    }
  }

  @override
  void dispose() {
    _bodyScroll.dispose();
    super.dispose();
  }

  void _scheduleMetricsSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.compact || !widget.scrollable || !_bodyScroll.hasClients) return;
      _updateScrollEdges(_bodyScroll.position);
    });
  }

  void _updateScrollEdges(ScrollMetrics metrics) {
    final top = metrics.extentBefore > 0.5;
    final bottom = metrics.extentAfter > 0.5;
    if (top != _scrolledTop || bottom != _scrolledBottom) {
      setState(() {
        _scrolledTop = top;
        _scrolledBottom = bottom;
      });
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      _updateScrollEdges(notification.metrics);
    }
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      _updateScrollEdges(notification.metrics);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final heading = widget.heading;
    final body = widget.body;
    final content = body == null ? null : KeyedSubtree(key: _bodyKey, child: body);
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading != null) KeyedSubtree(key: _headerKey, child: heading),
        if (!widget.compact && heading != null && content != null)
          Divider(
            key: const ValueKey('app-dialog-top-divider'),
            height: 1,
            thickness: 1,
            color: _scrolledTop ? widget.dividerColor : Colors.transparent,
          ),
        if (content != null)
          if (widget.compact)
            content
          else
            Flexible(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: _onMetrics,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: widget.scrollable
                      ? SingleChildScrollView(
                          key: const ValueKey('app-dialog-body'),
                          controller: _bodyScroll,
                          physics: const ClampingScrollPhysics(),
                          child: content,
                        )
                      : content,
                ),
              ),
            ),
        if (!widget.compact && widget.hasButtons && content != null)
          Divider(
            key: const ValueKey('app-dialog-bottom-divider'),
            height: 1,
            thickness: 1,
            color: _scrolledBottom ? widget.dividerColor : Colors.transparent,
          ),
        KeyedSubtree(key: _buttonsKey, child: widget.buttons),
      ],
    );
    return widget.compact
        ? SingleChildScrollView(
            key: const ValueKey('app-dialog-compact-scroll'),
            physics: const ClampingScrollPhysics(),
            child: column,
          )
        : column;
  }
}

/// The main button of a dialog: filled with 12 px corners and 14/w600 ink;
/// red when it destroys something ([danger]); a spinner and no taps while it
/// runs ([busy]).
class DialogActionButton extends FilledButton {
  /// Creates the button.
  new({
    required String label,
    required VoidCallback? onPressed,
    this.danger = false,
    this.busy = false,
    super.autofocus,
    super.key,
  }) : super(
         onPressed: busy ? null : onPressed,
         child: _ActionLabel(label: label, busy: busy),
       );

  /// Removing, clearing or resetting something.
  final bool danger;

  /// The action runs.
  final bool busy;

  @override
  ButtonStyle defaultStyleOf(BuildContext context) {
    final style = super.defaultStyleOf(context);
    if (!danger) return style;
    final scheme = Theme.of(context).colorScheme;
    bool off(Set<WidgetState> states) => states.contains(WidgetState.disabled);
    return style.copyWith(
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => off(states) ? scheme.onSurface.withValues(alpha: 0.12) : scheme.error,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => off(states) ? scheme.onSurface.withValues(alpha: 0.38) : scheme.onError,
      ),
      iconColor: WidgetStateProperty.resolveWith(
        (states) => off(states) ? scheme.onSurface.withValues(alpha: 0.38) : scheme.onError,
      ),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.pressed) || states.contains(WidgetState.focused)) {
          return scheme.onError.withValues(alpha: 0.1);
        }
        return states.contains(WidgetState.hovered) ? scheme.onError.withValues(alpha: 0.08) : null;
      }),
    );
  }
}

/// The words of a [DialogActionButton], after a spinner while it runs (in
/// the button's ink).
class _ActionLabel extends StatelessWidget {
  const new({required this.label, required this.busy});

  final String label;
  final bool busy;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (busy) ...[
        SizedBox.square(
          key: const ValueKey('dialog-action-busy'),
          dimension: AppIconSizes.sm,
          child: CircularProgressIndicator(strokeWidth: 2, color: IconTheme.of(context).color),
        ),
        const SizedBox(width: AppSpacing.xs),
      ],
      Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ],
  );
}

/// "取消" of a dialog: a 12 px text button that closes it with nothing (or
/// runs [onPressed]).
class DialogCancelButton extends StatelessWidget {
  /// Creates the button.
  const new({this.label, this.onPressed, this.autofocus = false, this.enabled = true, super.key});

  /// Its words; "取消" by default.
  final String? label;

  /// What it does; null closes the dialog.
  final VoidCallback? onPressed;

  /// Whether it takes taps (not while the dialog saves).
  final bool enabled;

  /// Takes the focus when the dialog opens (a destructive question starts on
  /// "取消").
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextButton(
    autofocus: autofocus,
    onPressed: enabled ? onPressed ?? () => Navigator.of(context).pop() : null,
    child: Text(label ?? LiveUiScope.of(context).strings.cancel),
  );
}

/// One option of a dialog: 48 min height, 24 from the sides, the current one
/// in the primary colour, semi-bold, with a 20 px checkmark at the end; an
/// optional leading widget and 14 px [description] under it.
class DialogOptionRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.label,
    required this.selected,
    required this.onTap,
    this.description,
    this.leading,
    this.enabled = true,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.xs),
    this.descriptionMaxLines,
    this.trailing,
    super.key,
  });

  /// The option's name.
  final String label;

  /// Its explanation.
  final String? description;

  /// A picture before the name (a platform's logo).
  final Widget? leading;

  /// Whether it is the current option.
  final bool selected;

  /// Picks it.
  final VoidCallback? onTap;

  /// Whether it takes taps.
  final bool enabled;

  /// Around the row's content (24 from the dialog's edges).
  final EdgeInsetsGeometry padding;

  /// At most this many lines of [description].
  final int? descriptionMaxLines;

  /// In place of the checkmark at the end (e.g. a spinner while working).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final base = theme.textTheme.bodyLarge ?? const TextStyle();
    final ink = !enabled ? tokens.ink.withValues(alpha: 0.38) : (selected ? colors.primary : tokens.ink);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
          child: Padding(
            padding: padding,
            child: Row(
              children: [
                if (leading case final leading?) ...[leading, const SizedBox(width: AppSpacing.sm)],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: base.copyWith(
                          fontSize: theme.textTheme.titleMedium?.fontSize,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                          color: ink,
                        ),
                      ),
                      if (description case final description?)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            description,
                            maxLines: descriptionMaxLines,
                            overflow: descriptionMaxLines == null ? null : TextOverflow.ellipsis,
                            style: base.copyWith(height: 1.4, color: tokens.inkSecondary),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                SizedBox(
                  width: AppIconSizes.lg,
                  child:
                      trailing ??
                      (selected ? Icon(AppIcons.selected, size: AppIconSizes.md, color: colors.primary) : null),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The unified look of a text field inside a dialog: `L2 Surface-2` fill,
/// 12 px corners (`AppRadii.input`), 1 px hairline border, 1.5 px primary
/// focus border and error border.
InputDecoration dialogFieldDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  String? helper,
  String? error,
  String? suffix,
  Widget? suffixIcon,
}) {
  final scheme = Theme.of(context).colorScheme;
  final tokens = LiveColorTokens.of(context);
  OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
    borderRadius: AppRadii.input,
    borderSide: BorderSide(color: color, width: width),
  );
  return InputDecoration(
    filled: true,
    fillColor: tokens.surface2,
    labelText: label,
    hintText: hint,
    helperText: helper,
    helperMaxLines: 3,
    errorText: error,
    errorMaxLines: 3,
    suffixText: suffix,
    suffixIcon: suffixIcon,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: border(tokens.borderSubtle, 1),
    enabledBorder: border(tokens.borderSubtle, 1),
    focusedBorder: border(scheme.primary, 1.5),
    errorBorder: border(scheme.error, 1.5),
    focusedErrorBorder: border(scheme.error, 1.5),
  );
}

/// Opens [builder]'s dialog (usually an [AppDialog]) in the middle of the
/// screen over a 56% scrim ([AppScrims.modal]); a tap outside closes it unless
/// not [dismissible]. When [forcedDark] is true, wraps the dialog subtree in
/// [LiveTheme.forcedDarkOverlay].
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
  bool useRootNavigator = true,
  bool forcedDark = false,
}) {
  final darkTheme = forcedDark ? LiveTheme.forcedDarkOverlay(context) : null;
  return showDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierColor: AppScrims.modal,
    useRootNavigator: useRootNavigator,
    builder: darkTheme == null
        ? builder
        : (dialogContext) => Theme(
            data: darkTheme,
            child: Builder(builder: builder),
          ),
  );
}

/// A confirmation dialog: [message] under an optional [title], "取消" and
/// [confirmLabel]; red with focus starting on "取消" when [danger] is true.
Future<bool> showAppConfirmDialog({
  required BuildContext context,
  required String message,
  required String confirmLabel,
  String? title,
  bool danger = false,
  String? cancelLabel,
  Widget? content,
  bool forcedDark = false,
  Key? key,
  Key? confirmKey,
  Key? cancelKey,
}) async =>
    await showAppDialog<bool>(
      context: context,
      forcedDark: forcedDark,
      builder: (dialogContext) => AppDialog(
        key: key,
        title: title,
        message: message,
        content: content,
        autofocus: !danger,
        onEnter: danger ? null : () => Navigator.of(dialogContext).pop(true),
        actions: [
          DialogCancelButton(
            key: cancelKey,
            label: cancelLabel,
            autofocus: danger,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          DialogActionButton(
            key: confirmKey,
            label: confirmLabel,
            danger: danger,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    ) ??
    false;

/// A message dialog: one "知道了" ([buttonLabel]); with [actionLabel] a main
/// button after it. True when the main button was pressed.
Future<bool> showAppMessageDialog({
  required BuildContext context,
  required String message,
  String? title,
  String? buttonLabel,
  String? actionLabel,
  Widget? content,
  bool wide = false,
  bool forcedDark = false,
  Key? key,
  Key? actionKey,
}) async =>
    await showAppDialog<bool>(
      context: context,
      forcedDark: forcedDark,
      builder: (dialogContext) {
        final close = buttonLabel ?? LiveUiScope.of(dialogContext).strings.gotIt;
        return AppDialog(
          key: key,
          title: title,
          message: message,
          content: content,
          wide: wide,
          onEnter: () => Navigator.of(dialogContext).pop(actionLabel != null),
          actions: [
            if (actionLabel == null)
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(close))
            else ...[
              DialogCancelButton(label: close, onPressed: () => Navigator.of(dialogContext).pop(false)),
              DialogActionButton(
                key: actionKey,
                label: actionLabel,
                onPressed: () => Navigator.of(dialogContext).pop(true),
              ),
            ],
          ],
        );
      },
    ) ??
    false;

/// One option of [showAppOptionDialog].
@immutable
final class AppDialogOption<T> {
  /// Creates the option.
  const new({
    required this.value,
    required this.label,
    this.description,
    this.descriptionMaxLines,
    this.leading,
    this.key,
  });

  /// What picking it returns.
  final T value;

  /// Its name.
  final String label;

  /// A line under the name.
  final String? description;

  /// At most this many lines of [description].
  final int? descriptionMaxLines;

  /// A picture before the name.
  final Widget? leading;

  /// The row's key.
  final Key? key;
}

/// An option picker dialog: renders [options] as [DialogOptionRow]s, marking
/// [selected] with primary semibold ink and a checkmark.
Future<T?> showAppOptionDialog<T>({
  required BuildContext context,
  required List<AppDialogOption<T>> options,
  String? title,
  IconData? icon,
  T? selected,
  String? message,
  bool showCancel = true,
  Widget? leading,
  bool forcedDark = false,
  Key? key,
}) {
  if (AppOptionPresenter.maybeOf(context) case final presenter?) {
    return presenter
        .present(
          context,
          AppOptionRequest(
            title: title,
            message: message,
            selected: selected,
            options: [
              for (final option in options)
                (
                  value: option.value,
                  label: option.label,
                  description: option.description,
                  key: option.key,
                  leading: option.leading,
                ),
            ],
          ),
        )
        .then((value) => value is T ? value : null);
  }
  return _showAppOptionDialog(
    context: context,
    options: options,
    title: title,
    icon: icon,
    selected: selected,
    message: message,
    showCancel: showCancel,
    leading: leading,
    forcedDark: forcedDark,
    key: key,
  );
}

Future<T?> _showAppOptionDialog<T>({
  required BuildContext context,
  required List<AppDialogOption<T>> options,
  String? title,
  IconData? icon,
  T? selected,
  String? message,
  bool showCancel = true,
  Widget? leading,
  bool forcedDark = false,
  Key? key,
}) => showAppDialog<T>(
  context: context,
  forcedDark: forcedDark,
  builder: (dialogContext) => AppDialog(
    key: key,
    title: title,
    icon: icon,
    message: message,
    contentPadding: EdgeInsets.zero,
    leading: leading,
    actions: [if (showCancel) DialogCancelButton(onPressed: () => Navigator.of(dialogContext).pop())],
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final option in options)
          DialogOptionRow(
            key: option.key,
            label: option.label,
            description: option.description,
            descriptionMaxLines: option.descriptionMaxLines,
            leading: option.leading,
            selected: option.value == selected,
            onTap: () => Navigator.of(dialogContext).pop(option.value),
          ),
      ],
    ),
  ),
);

/// Checks a field's text: the reason it is not acceptable, or null.
typedef DialogTextCheck = String? Function(String text);

/// Saves a field's text: the reason it failed, or null when done.
typedef DialogTextSave = Future<String?> Function(String text);

/// A text input dialog built on [AppDialog].
Future<String?> showAppInputDialog({
  required BuildContext context,
  required String title,
  required String confirmLabel,
  String initial = '',
  String? message,
  String? label,
  String? hint,
  String? helper,
  int? maxLength,
  int maxLines = 1,
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,
  bool obscure = false,
  bool trim = true,
  bool allowEmpty = false,
  bool danger = false,
  String? suffix,
  String? clearLabel,
  int? messageMaxLines,
  bool adaptiveLines = false,
  bool selectAllOnOpen = true,
  bool forcedDark = false,
  DialogTextCheck? check,
  DialogTextSave? save,
  Widget? extra,
  Key? key,
  Key? fieldKey,
  Key? confirmKey,
}) => showAppDialog<String>(
  context: context,
  forcedDark: forcedDark,
  builder: (_) => _InputDialog(
    key: key,
    title: title,
    confirmLabel: confirmLabel,
    initial: initial,
    message: message,
    label: label,
    hint: hint,
    helper: helper,
    maxLength: maxLength,
    maxLines: maxLines,
    keyboardType: keyboardType,
    inputFormatters: inputFormatters,
    obscure: obscure,
    trim: trim,
    allowEmpty: allowEmpty,
    danger: danger,
    suffix: suffix,
    clearLabel: clearLabel,
    messageMaxLines: messageMaxLines,
    adaptiveLines: adaptiveLines,
    selectAllOnOpen: selectAllOnOpen,
    check: check,
    save: save,
    extra: extra,
    fieldKey: fieldKey,
    confirmKey: confirmKey,
  ),
);

class _InputDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.confirmLabel,
    required this.initial,
    required this.message,
    required this.label,
    required this.hint,
    required this.helper,
    required this.maxLength,
    required this.maxLines,
    required this.keyboardType,
    required this.inputFormatters,
    required this.obscure,
    required this.trim,
    required this.allowEmpty,
    required this.danger,
    required this.suffix,
    required this.clearLabel,
    required this.messageMaxLines,
    required this.adaptiveLines,
    required this.selectAllOnOpen,
    required this.check,
    required this.save,
    required this.extra,
    required this.fieldKey,
    required this.confirmKey,
    super.key,
  });

  final String title;
  final String confirmLabel;
  final String initial;
  final String? message;
  final String? label;
  final String? hint;
  final String? helper;
  final int? maxLength;
  final int maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool obscure;
  final bool trim;
  final bool allowEmpty;
  final bool danger;
  final String? suffix;
  final String? clearLabel;
  final int? messageMaxLines;
  final bool adaptiveLines;
  final bool selectAllOnOpen;
  final DialogTextCheck? check;
  final DialogTextSave? save;
  final Widget? extra;
  final Key? fieldKey;
  final Key? confirmKey;

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  late final TextEditingController _input = TextEditingController(text: widget.initial)
    ..selection = widget.selectAllOnOpen
        ? TextSelection(baseOffset: 0, extentOffset: widget.initial.length)
        : TextSelection.collapsed(offset: widget.initial.length);
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(_edited);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  // The error goes with the next edit; the main button follows whether
  // there is anything to save.
  void _edited() => setState(() => _error = null);

  String get _text => widget.trim ? _input.text.trim() : _input.text;

  bool get _canSave => !_busy && (widget.allowEmpty || _text.isNotEmpty);

  int get _visibleLines {
    final available = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    return widget.adaptiveLines && available < 500 ? math.min(2, widget.maxLines) : widget.maxLines;
  }

  Future<void> _submit() async {
    if (!_canSave) return;
    final text = _text;
    final problem = widget.check?.call(text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final save = widget.save;
    if (save != null) {
      setState(() => _busy = true);
      final failed = await save(text);
      if (!mounted) return;
      if (failed != null) {
        setState(() {
          _busy = false;
          _error = failed;
        });
        return;
      }
    }
    if (mounted) Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: widget.title,
    message: widget.messageMaxLines == null ? widget.message : null,
    busy: _busy,
    autofocus: false,
    leading: widget.clearLabel == null
        ? null
        : TextButton(
            key: const ValueKey('app-input-clear'),
            onPressed: _busy || _input.text.isEmpty ? null : _input.clear,
            child: Text(widget.clearLabel!),
          ),
    actions: [
      DialogCancelButton(enabled: !_busy),
      DialogActionButton(
        key: widget.confirmKey,
        label: widget.confirmLabel,
        danger: widget.danger,
        busy: _busy,
        onPressed: _canSave ? () => unawaited(_submit()) : null,
      ),
    ],
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.message != null && widget.messageMaxLines != null) ...[
          Text(
            widget.message!,
            key: const ValueKey('app-dialog-message'),
            maxLines: widget.messageMaxLines,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: LiveColorTokens.of(context).inkSecondary, height: 1.5),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        // Room above the label on the outline.
        const SizedBox(height: 6),
        TextField(
          key: widget.fieldKey,
          controller: _input,
          autofocus: true,
          enabled: !_busy,
          obscureText: widget.obscure,
          maxLines: widget.obscure ? 1 : math.max(1, _visibleLines),
          minLines: 1,
          maxLength: widget.maxLength,
          keyboardType: widget.keyboardType,
          inputFormatters: widget.inputFormatters,
          textInputAction: widget.maxLines > 1 ? TextInputAction.newline : TextInputAction.done,
          onSubmitted: widget.maxLines > 1 ? null : (_) => unawaited(_submit()),
          decoration: dialogFieldDecoration(
            context,
            label: widget.label,
            hint: widget.hint,
            helper: widget.helper,
            error: _error,
            suffix: widget.suffix,
          ),
        ),
        ?widget.extra,
      ],
    ),
  );
}

/// One option dialog asked of an [AppOptionPresenter].
@immutable
final class AppOptionRequest {
  /// Creates the request.
  const new({required this.options, this.title, this.message, this.selected});

  /// The title.
  final String? title;

  /// The line under it.
  final String? message;

  /// The current value.
  final Object? selected;

  /// The options, in order.
  final List<({Object? value, String label, String? description, Key? key, Widget? leading})> options;
}

/// Shows the option dialogs ([showAppOptionDialog]) below it another way:
/// the TV's choice dialog for the phone's settings rows.
class AppOptionPresenter extends InheritedWidget {
  /// Creates the presenter.
  const new({required this.present, required super.child, super.key});

  /// Shows [AppOptionRequest]; the value picked, or null.
  final Future<Object?> Function(BuildContext context, AppOptionRequest request) present;

  /// The presenter above [context], if any.
  static AppOptionPresenter? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppOptionPresenter>();

  @override
  bool updateShouldNotify(AppOptionPresenter oldWidget) => oldWidget.present != present;
}
