import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/remote/native_remote_input.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

/// Shows a TV dialog: the 60 % black scrim (U.15a c16), the route keeps the
/// focus inside, Back closes it, and the focus goes back to where it was
/// when it closes (Flutter's route focus scopes, U.15a c1).
Future<T?> showTvDialog<T>(BuildContext context, {required WidgetBuilder builder}) =>
    showDialog<T>(context: context, barrierColor: TvColors.scrim, builder: builder);

/// Standardized 3-tier dialog width presets on the 960 × 540 TV canvas,
/// always clamped to at most 88 % of the viewport width so 720p never overflows.
enum TvDialogSize {
  /// Compact dialogs: confirmations, choice menus, text input (480 canvas dp).
  sm(480),

  /// Medium dialogs: room detail cards, schedules, color grids (640 canvas dp).
  md(640),

  /// Wide dialogs: notices, multi-column pickers, phone QR, automation (760 canvas dp).
  lg(760);

  new(this.canvasWidth);

  /// Target width in 960 × 540 logical TV canvas dp.
  final double canvasWidth;

  /// Maps legacy free-form [width] values onto the nearest canonical tier.
  static TvDialogSize fromLegacyWidth(double width) {
    if (width <= 500) return TvDialogSize.sm;
    if (width <= 680) return TvDialogSize.md;
    return TvDialogSize.lg;
  }
}

/// The frame of every TV dialog (docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件 c16, the phone's
/// dialog in the TV style): the high surface container, corners of 24, no
/// ring and no glow (P17); the title (22, 600), an optional line under it
/// (14, secondary), the content and the buttons on the right, cancel before
/// the main one; [leading] sits at the left of the button row.
class TvDialog extends StatelessWidget {
  /// Creates the frame.
  const new({
    required this.child,
    this.title,
    this.subtitle,
    this.subtitleMaxLines,
    this.header,
    this.actions = const [],
    this.leading,
    this.size,
    this.width = 480,
    super.key,
  });

  /// The title.
  final String? title;

  /// The line under the title.
  final String? subtitle;

  /// Optional compact context for long room names. Other dialogs retain wrapping.
  final int? subtitleMaxLines;

  /// A header drawn instead of [title] and [subtitle] (the card dialog's
  /// logo and names).
  final Widget? header;

  /// The content.
  final Widget child;

  /// The buttons, right-aligned.
  final List<Widget> actions;

  /// A button at the left of the button row.
  final Widget? leading;

  /// Canonical 3-tier dialog width; when null, [width] maps to the nearest tier.
  final TvDialogSize? size;

  /// Legacy width in canvas pixels (mapped onto [TvDialogSize]).
  final double width;

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final viewport = MediaQuery.sizeOf(context);
    final tier = size ?? TvDialogSize.fromLegacyWidth(width);
    final maxWidth = math.min(scale.px(tier.canvasWidth), viewport.width * 0.88);
    return Dialog(
      backgroundColor: palette.raised,
      insetPadding: EdgeInsets.symmetric(horizontal: scale.px(48), vertical: scale.px(28)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(scale.px(TvRadius.dialog))),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: viewport.height * 0.9),
        child: Padding(
          padding: EdgeInsets.fromLTRB(scale.px(28), scale.px(28), scale.px(28), scale.px(24)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (header case final header?)
                header
              else if (title case final title?)
                Text(
                  title,
                  key: const ValueKey('tv-dialog-title'),
                  style: scale.font(TvTextSize.title, weight: FontWeight.w600, color: palette.text, height: 1.3),
                ),
              if (subtitle case final subtitle? when header == null && subtitle.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: scale.px(4)),
                  child: Text(
                    subtitle,
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines == null ? null : TextOverflow.ellipsis,
                    style: scale.font(TvTextSize.small, color: palette.textSecondary, height: 1.4),
                  ),
                ),
              Flexible(child: child),
              if (actions.isNotEmpty || leading != null)
                Padding(
                  padding: EdgeInsets.only(top: scale.px(24)),
                  child: Wrap(
                    alignment: leading != null ? WrapAlignment.spaceBetween : WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: scale.px(12),
                    runSpacing: scale.px(10),
                    children: [
                      ?leading,
                      if (actions.isNotEmpty)
                        Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: scale.px(12),
                          runSpacing: scale.px(10),
                          children: actions,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The body text of a dialog (16, secondary colour).
class TvDialogText extends StatelessWidget {
  /// Creates the text.
  const new(this.text, {super.key});

  /// The words.
  final String text;

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    return Padding(
      padding: EdgeInsets.only(top: scale.px(14)),
      child: Text(text, style: scale.font(TvTextSize.body, color: TvTheme.of(context).textSecondary, height: 1.6)),
    );
  }
}

/// Asks a yes/no question with the remote (U.15a, dialog 51–52): cancel on
/// the left, the main button naming the action on the right. A [danger]ous
/// question (unfollow, clear, delete; choice A4) has the focus on cancel and
/// its main button in the error colour; any other has the focus on the main
/// button, which ignores OK for half a second after opening (a held OK that
/// opened the dialog must not answer it). Completing [cancel] dismisses only
/// this question, even if a different route now covers it.
Future<bool> showTvConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  bool danger = false,
  Future<void>? cancel,
}) async {
  Widget builder(BuildContext context) =>
      _TvConfirm(title: title, message: message, confirmLabel: confirmLabel ?? i18n('confirm'), danger: danger);
  if (cancel == null) return await showTvDialog<bool>(context, builder: builder) ?? false;
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<bool>(context: context, barrierColor: TvColors.scrim, builder: builder);
  var pending = true;
  unawaited(
    cancel.then((_) {
      if (pending && navigator.mounted && route.isActive) navigator.removeRoute(route);
    }),
  );
  final result = await navigator.push(route);
  pending = false;
  return result ?? false;
}

class _TvConfirm extends StatefulWidget {
  const new({required this.title, required this.message, required this.confirmLabel, required this.danger});

  final String title;
  final String message;
  final String confirmLabel;
  final bool danger;

  @override
  State<_TvConfirm> createState() => _TvConfirmState();
}

class _TvConfirmState extends State<_TvConfirm> {
  late bool _armed = widget.danger;
  Timer? _arm;

  @override
  void initState() {
    super.initState();
    if (!_armed) _arm = Timer(tvLongPressDelay, () => _armed = true);
  }

  @override
  void dispose() {
    _arm?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TvDialog(
    title: widget.title,
    actions: [
      TvButton(
        key: const ValueKey('tv-confirm-no'),
        label: i18n('cancel'),
        autofocus: widget.danger,
        onTap: () => Navigator.pop(context, false),
      ),
      TvButton(
        key: const ValueKey('tv-confirm-yes'),
        label: widget.confirmLabel,
        kind: widget.danger ? TvButtonKind.danger : TvButtonKind.primary,
        autofocus: !widget.danger,
        onTap: () {
          if (_armed) Navigator.pop(context, true);
        },
      ),
    ],
    child: TvDialogText(widget.message),
  );
}

/// One choice of [showTvChoice].
@immutable
final class TvChoice<T> {
  /// Creates the choice.
  const new({required this.value, required this.label, this.description, this.icon, this.leading});

  /// What is chosen.
  final T value;

  /// The words.
  final String label;

  /// A second line.
  final String? description;

  /// An icon before the words.
  final IconData? icon;

  /// An image before the words, preferred over [icon].
  final Widget? leading;
}

/// Picks one of [options] (U.15a, dialog 41–43): the current one is in the
/// primary colour with a tick and has the focus when the dialog opens (a
/// long list scrolls to it); the focused one is a step lighter and ringed,
/// so the two never look alike (P3). OK picks and closes; "关闭" or Back
/// keep the value. Without [current] it is a menu.
Future<T?> showTvChoice<T>(
  BuildContext context, {
  required String title,
  required List<TvChoice<T>> options,
  T? current,
  String? subtitle,
  TvDialogSize size = TvDialogSize.sm,
}) => showTvDialog<T>(
  context,
  builder: (context) {
    final selected = options.indexWhere((option) => option.value == current);
    return TvDialog(
      title: title,
      subtitle: subtitle,
      size: size,
      actions: [
        TvButton(key: const ValueKey('tv-choice-close'), label: i18n('close'), onTap: () => Navigator.pop(context)),
      ],
      child: Padding(
        padding: EdgeInsets.only(top: TvScale.of(context).px(12)),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, option) in options.indexed)
                TvOptionRow(
                  key: ValueKey('tv-choice-$index'),
                  label: option.label,
                  description: option.description,
                  icon: option.icon,
                  leading: option.leading,
                  current: index == selected,
                  autofocus: index == (selected < 0 ? 0 : selected),
                  onTap: () => Navigator.pop(context, option.value),
                ),
            ],
          ),
        ),
      ),
    );
  },
);

/// A row of a choice or a list in a dialog: 48 high, an optional icon, the
/// words (16) and a second line; [current] is the primary colour with a
/// tick; a [leading] widget replaces the icon (a check box). Focused rows
/// are a step lighter and ringed, never grown (c2). It scrolls itself into
/// view when focused.
class TvOptionRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.label,
    this.description,
    this.icon,
    this.leading,
    this.current = false,
    this.accent = false,
    this.autofocus = false,
    this.focusNode,
    this.onTap,
    super.key,
  });

  /// The words.
  final String label;

  /// A second line.
  final String? description;

  /// The icon.
  final IconData? icon;

  /// Drawn instead of [icon].
  final Widget? leading;

  /// The current choice: primary colour and a tick.
  final bool current;

  /// Words and icon in the primary colour without a tick (an action such
  /// as "新建标签").
  final bool accent;

  /// Takes the focus when first built.
  final bool autofocus;

  /// Optional focus target for deterministic focus restoration.
  final FocusNode? focusNode;

  /// OK.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final color = current || accent ? palette.accent : palette.text;
    final iconColor = current || accent ? palette.accent : palette.textSecondary;
    return Padding(
      padding: EdgeInsets.only(top: scale.px(2)),
      child: TvFocusable(
        focusNode: focusNode,
        autofocus: autofocus,
        zoom: false,
        onTap: onTap,
        onFocusChange: (focused) {
          if (!focused) return;
          final element = context;
          if (element.mounted) {
            Scrollable.ensureVisible(element, alignment: 0.5, duration: const Duration(milliseconds: 150));
          }
        },
        builder: (context, focused) => Container(
          constraints: BoxConstraints(minHeight: scale.pxTextCapped(46, maxScale: 1.15)),
          padding: EdgeInsets.symmetric(horizontal: scale.px(16), vertical: scale.px(6)),
          decoration: BoxDecoration(
            color: focused ? palette.highest : null,
            borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
          ),
          child: Row(
            children: [
              if (leading case final leading?) ...[
                leading,
                SizedBox(width: scale.px(14)),
              ] else if (icon != null) ...[
                Icon(icon, size: scale.pxTextCapped(22, maxScale: 1.15), color: iconColor),
                SizedBox(width: scale.px(14)),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: scale.font(
                        TvTextSize.body,
                        weight: current ? FontWeight.w600 : FontWeight.w400,
                        color: color,
                      ),
                    ),
                    if (description case final description? when description.isNotEmpty)
                      Text(description, style: scale.font(TvTextSize.small, color: palette.textSecondary, height: 1.3)),
                  ],
                ),
              ),
              if (current)
                Icon(
                  AppIcons.selected,
                  key: const ValueKey('tv-option-current'),
                  size: scale.pxTextCapped(22, maxScale: 1.15),
                  color: palette.accent,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Native TV text entry over a shared live draft controller.
class TvDraftInputField extends StatelessWidget {
  /// Keeps draft ownership in the shared dialog.
  const new({
    required this.controller,
    required this.hint,
    this.onEditingStarted,
    this.onSubmitted,
    this.enabled = true,
    this.autofocus = false,
    super.key,
  });

  /// Shared editor state.
  final TextEditingController controller;

  /// Visible native input hint.
  final String hint;

  /// Cancels work before a native editor opens.
  final VoidCallback? onEditingStarted;

  /// Optional explicit native confirmation action over the new draft.
  final VoidCallback? onSubmitted;

  /// Disabled while the owning transaction commits.
  final bool enabled;

  /// First remote destination.
  final bool autofocus;
  @override
  Widget build(BuildContext context) => ExcludeFocus(
    excluding: !enabled,
    child: IgnorePointer(
      ignoring: !enabled,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => TvInputField(
          text: value.text,
          hint: hint,
          autofocus: autofocus,
          onEditingStarted: onEditingStarted,
          onSubmitted: (text) {
            controller.text = text;
            onSubmitted?.call();
          },
        ),
      ),
    ),
  );
}

/// Reads one line of text with the remote.
///
/// Android shows a native input dialog (`pure_live/app` `inputText`): an
/// EditText opens the system keyboard (the TV's own IME, voice input where
/// the box has it) reliably, where Flutter's text input stays closed on some
/// TV boxes (pure_live_TV used a native platform view for the same reason,
/// flutter#154924). Elsewhere the TV input dialog ([TvInputDialog]). Tests
/// replace [prompt].
abstract final class TvTextInput {
  /// Asks for the text; null when cancelled.
  static Future<String?> Function(
    BuildContext context, {
    required String title,
    String hint,
    String text,
    String? subtitle,
    bool numeric,
    String? suffix,
    int? maxLength,
  })
  prompt = defaultPrompt;

  /// The prompt of the system ([prompt] starts as this).
  static Future<String?> defaultPrompt(
    BuildContext context, {
    required String title,
    String hint = '',
    String text = '',
    String? subtitle,
    bool numeric = false,
    String? suffix,
    int? maxLength,
  }) {
    if (Platform.isAndroid) return _native(context, title: title, hint: hint, text: text);
    return showTvInput(
      context,
      title: title,
      hint: hint,
      text: text,
      subtitle: subtitle,
      numeric: numeric,
      suffix: suffix,
      maxLength: maxLength,
    );
  }

  static Future<String?> _native(
    BuildContext context, {
    required String title,
    required String hint,
    required String text,
  }) async {
    try {
      return await NativeRemoteInput.prompt({'title': title, 'hint': hint, 'text': text});
    } on MissingPluginException {
      return context.mounted ? await showTvInput(context, title: title, hint: hint, text: text) : null;
    } on PlatformException {
      return context.mounted ? await showTvInput(context, title: title, hint: hint, text: text) : null;
    }
  }
}

/// Shows the TV input dialog ([TvInputDialog]); null when cancelled.
Future<String?> showTvInput(
  BuildContext context, {
  required String title,
  String hint = '',
  String text = '',
  String? subtitle,
  bool numeric = false,
  String? suffix,
  int? maxLength,
  int maxLines = 1,
}) => showTvDialog<String>(
  context,
  builder: (_) => TvInputDialog(
    title: title,
    hint: hint,
    text: text,
    subtitle: subtitle,
    numeric: numeric,
    suffix: suffix,
    maxLength: maxLength,
    maxLines: maxLines,
  ),
);

/// The input dialog of the TV (U.15a, dialog 61–63): the field has the focus
/// when it opens, so the keyboard comes up at once (pure_live_TV); under it
/// a line says how to type with a remote (c16); "取消 / 确定".
class TvInputDialog extends StatefulWidget {
  /// Creates the dialog.
  const new({
    required this.title,
    this.hint = '',
    this.text = '',
    this.subtitle,
    this.numeric = false,
    this.suffix,
    this.maxLength,
    this.maxLines = 1,
    super.key,
  });

  /// The title.
  final String title;

  /// Shown while the field is empty.
  final String hint;

  /// The text to start with.
  final String text;

  /// The line under the title.
  final String? subtitle;

  /// Digits only (the remote's number keys type them).
  final bool numeric;

  /// A unit after the text ("条").
  final String? suffix;

  /// The longest text.
  final int? maxLength;

  /// One line by default; notes can use a bounded multiline field.
  final int maxLines;

  @override
  State<TvInputDialog> createState() => _TvInputDialogState();
}

class _TvInputDialogState extends State<TvInputDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.text);
  final FocusNode _field = FocusNode(debugLabel: 'tv input field');
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _field.addListener(() {
      if (mounted) setState(() => _focused = _field.hasFocus);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _field.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    return TvDialog(
      title: widget.title,
      subtitle: widget.subtitle,
      actions: [
        TvButton(key: const ValueKey('tv-input-cancel'), label: i18n('cancel'), onTap: () => Navigator.pop(context)),
        TvButton(
          key: const ValueKey('tv-input-confirm'),
          label: i18n('tv_ok'),
          kind: TvButtonKind.primary,
          onTap: _submit,
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: scale.px(18)),
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
                border: _focused
                    ? Border.all(
                        color: palette.focusRing,
                        width: scale.px(tvFocusRingWidth),
                        strokeAlign: BorderSide.strokeAlignOutside,
                      )
                    : null,
              ),
              child: TextField(
                key: const ValueKey('tv-text-input'),
                controller: _controller,
                focusNode: _field,
                autofocus: true,
                maxLength: widget.maxLength,
                maxLines: widget.numeric ? 1 : widget.maxLines.clamp(1, 8),
                minLines: widget.maxLines > 1 && !widget.numeric ? 3 : 1,
                keyboardType: widget.numeric
                    ? TextInputType.number
                    : widget.maxLines > 1
                    ? TextInputType.multiline
                    : TextInputType.text,
                inputFormatters: widget.numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
                textInputAction: widget.maxLines > 1 && !widget.numeric
                    ? TextInputAction.newline
                    : TextInputAction.done,
                cursorColor: palette.accent,
                style: scale.font(18, color: palette.text),
                onSubmitted: widget.maxLines > 1 && !widget.numeric ? null : (_) => _submit(),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: scale.font(18, color: palette.textSecondary),
                  counterText: '',
                  filled: true,
                  fillColor: palette.low,
                  suffixText: widget.suffix,
                  suffixStyle: scale.font(TvTextSize.small, color: palette.textSecondary),
                  contentPadding: EdgeInsets.symmetric(horizontal: scale.px(16), vertical: scale.px(14)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            SizedBox(height: scale.px(8)),
            Text(
              i18n(widget.numeric ? 'tv_input_hint_numeric' : 'tv_input_hint_text'),
              key: const ValueKey('tv-input-how'),
              style: scale.font(TvTextSize.small, color: palette.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A text field for the remote (pure_live_TV `TvInputField`, the read-only
/// display half): it shows the text or the hint; OK opens [TvTextInput].
/// Like the other whole-width parts it is ringed, not grown, when focused.
class TvInputField extends StatelessWidget {
  /// Creates the field.
  const new({
    required this.text,
    required this.hint,
    required this.onSubmitted,
    this.title,
    this.focusNode,
    this.autofocus = false,
    this.icon = TvIcons.search,
    this.onKey,
    this.onEditingStarted,
    super.key,
  });

  /// The current text.
  final String text;

  /// Shown while [text] is empty, and in the input dialog.
  final String hint;

  /// The input dialog's title; [hint] when null.
  final String? title;

  /// The text the user confirmed.
  final ValueChanged<String> onSubmitted;

  /// Cancels work on the old input before a native editor is opened.
  final VoidCallback? onEditingStarted;

  /// The node.
  final FocusNode? focusNode;

  /// Takes the focus when first built.
  final bool autofocus;

  /// The leading icon.
  final IconData icon;

  /// Keys before the default handling.
  final TvKeyHandler? onKey;

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    return TvFocusable(
      key: const ValueKey('tv-input-field'),
      focusNode: focusNode,
      autofocus: autofocus,
      onKey: onKey,
      zoom: false,
      onTap: () async {
        onEditingStarted?.call();
        final value = await TvTextInput.prompt(context, title: title ?? hint, hint: hint, text: text);
        if (context.mounted && value != null) onSubmitted(value.trim());
      },
      builder: (context, focused) => Container(
        constraints: BoxConstraints(minHeight: scale.pxTextCapped(48, maxScale: 1.15)),
        padding: EdgeInsets.symmetric(horizontal: scale.px(16), vertical: scale.px(8)),
        decoration: BoxDecoration(
          color: focused ? palette.highest : palette.low,
          borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
        ),
        child: Row(
          children: [
            Icon(icon, color: palette.textSecondary, size: scale.pxTextCapped(22, maxScale: 1.15)),
            SizedBox(width: scale.px(12)),
            Expanded(
              child: Text(
                text.isEmpty ? hint : text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: scale.font(18, color: text.isEmpty ? palette.textSecondary : palette.text),
              ),
            ),
            Text(i18n('tv_input_ok_hint'), style: scale.font(TvTextSize.small, color: palette.textSecondary)),
          ],
        ),
      ),
    );
  }
}

/// The notice on the first start (A17.2 c10): the words in a light box at
/// most 720 wide; Up and Down scroll them while the focus stays on the
/// buttons ("退出", "已阅读并同意" focused). True when accepted; Back is
/// "退出".
Future<bool> showTvNotice(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierColor: TvColors.scrim,
      barrierDismissible: false,
      builder: (context) => const _TvNotice(),
    ) ??
    false;

class _TvNotice extends StatefulWidget {
  const new();

  @override
  State<_TvNotice> createState() => _TvNoticeState();
}

class _TvNoticeState extends State<_TvNotice> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_scroll.hasClients) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 80.0,
      LogicalKeyboardKey.arrowUp => -80.0,
      _ => null,
    };
    if (step == null) return KeyEventResult.ignored;
    final position = _scroll.position;
    _scroll.animateTo(
      (position.pixels + step).clamp(0.0, position.maxScrollExtent),
      duration: tvFocusDuration,
      curve: Curves.easeOut,
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, false);
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: TvDialog(
          key: const ValueKey('tv-notice'),
          title: i18n('tv_notice_title'),
          size: TvDialogSize.lg,
          actions: [
            TvButton(
              key: const ValueKey('tv-notice-exit'),
              label: i18n('tv_exit'),
              onTap: () => Navigator.pop(context, false),
            ),
            TvButton(
              key: const ValueKey('tv-notice-agree'),
              label: i18n('tv_notice_agree'),
              kind: TvButtonKind.primary,
              autofocus: true,
              onTap: () => Navigator.pop(context, true),
            ),
          ],
          child: Padding(
            padding: EdgeInsets.only(top: scale.px(16)),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.low,
                borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
              ),
              child: ShaderMask(
                // More below: the bottom fades out.
                // Only the alpha counts (dstIn).
                shaderCallback: (rect) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [palette.text, palette.text, palette.text.withValues(alpha: 0)],
                  stops: const [0, 0.85, 1],
                ).createShader(rect),
                blendMode: BlendMode.dstIn,
                child: Scrollbar(
                  controller: _scroll,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: EdgeInsets.all(scale.px(20)),
                    child: Text(
                      i18n('tv_notice_body'),
                      style: scale.font(TvTextSize.body, color: palette.text, height: 1.6),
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

/// The canonical round tick of a TV multiple choice (Room Tags, Search Scope,
/// Room Picker, Automation Batch): an outlined circle, filled with the accent
/// colour and a Remix tick when on.
class TvTick extends StatelessWidget {
  /// Creates the tick.
  const new({required this.ticked, super.key});

  /// On or off.
  final bool ticked;

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final size = scale.pxTextCapped(22, maxScale: 1.2);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ticked ? palette.accent : null,
        border: Border.all(color: ticked ? palette.accent : palette.outline, width: scale.px(2)),
      ),
      child: ticked ? Icon(TvIcons.ticked, size: scale.pxTextCapped(16, maxScale: 1.2), color: palette.onAccent) : null,
    );
  }
}
