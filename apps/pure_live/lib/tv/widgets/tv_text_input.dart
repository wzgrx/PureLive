part of 'tv_dialogs.dart';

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
/// replace [prompt] / [secretPrompt].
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

  /// Asks for sensitive/masked text (`obscureText: true`); null when cancelled.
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
  secretPrompt = defaultSecretPrompt;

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
  }) => _open(
    context,
    title: title,
    hint: hint,
    text: text,
    subtitle: subtitle,
    numeric: numeric,
    suffix: suffix,
    maxLength: maxLength,
    obscureText: false,
  );

  /// Masked prompt preserving password/secret obfuscation on Android TV & desktop (#399).
  static Future<String?> defaultSecretPrompt(
    BuildContext context, {
    required String title,
    String hint = '',
    String text = '',
    String? subtitle,
    bool numeric = false,
    String? suffix,
    int? maxLength,
  }) => _open(
    context,
    title: title,
    hint: hint,
    text: text,
    subtitle: subtitle,
    numeric: numeric,
    suffix: suffix,
    maxLength: maxLength,
    obscureText: true,
  );

  static Future<String?> _open(
    BuildContext context, {
    required String title,
    required String hint,
    required String text,
    required String? subtitle,
    required bool numeric,
    required String? suffix,
    required int? maxLength,
    required bool obscureText,
  }) {
    if (Platform.isAndroid) {
      return _native(
        context,
        title: title,
        hint: hint,
        text: text,
        subtitle: subtitle,
        numeric: numeric,
        suffix: suffix,
        maxLength: maxLength,
        obscureText: obscureText,
      );
    }
    return showTvInput(
      context,
      title: title,
      hint: hint,
      text: text,
      subtitle: subtitle,
      numeric: numeric,
      obscureText: obscureText,
      suffix: suffix,
      maxLength: maxLength,
    );
  }

  static Future<String?> _native(
    BuildContext context, {
    required String title,
    required String hint,
    required String text,
    required String? subtitle,
    required bool numeric,
    required String? suffix,
    required int? maxLength,
    required bool obscureText,
  }) async {
    Future<String?> fallback() => showTvInput(
      context,
      title: title,
      hint: hint,
      text: text,
      subtitle: subtitle,
      numeric: numeric,
      obscureText: obscureText,
      suffix: suffix,
      maxLength: maxLength,
    );
    try {
      return await NativeRemoteInput.prompt({
        'title': title,
        'hint': hint,
        'text': text,
        if (numeric) 'numeric': true,
        if (obscureText) 'obscure': true,
        'maxLength': ?maxLength,
      });
    } on MissingPluginException {
      return context.mounted ? await fallback() : null;
    } on PlatformException {
      return context.mounted ? await fallback() : null;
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
  bool obscureText = false,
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
    obscureText: obscureText,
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
    this.obscureText = false,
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

  /// Masks characters and disables IME suggestions for secret inputs (#399).
  final bool obscureText;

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
    final singleLine = widget.obscureText || widget.numeric || widget.maxLines <= 1;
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
                obscureText: widget.obscureText,
                enableSuggestions: !widget.obscureText,
                autocorrect: !widget.obscureText,
                maxLength: widget.maxLength,
                maxLines: singleLine ? 1 : widget.maxLines.clamp(1, 8),
                minLines: singleLine ? 1 : 3,
                keyboardType: widget.numeric
                    ? TextInputType.number
                    : widget.obscureText
                    ? TextInputType.visiblePassword
                    : singleLine
                    ? TextInputType.text
                    : TextInputType.multiline,
                inputFormatters: widget.numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
                textInputAction: singleLine ? TextInputAction.done : TextInputAction.newline,
                cursorColor: palette.accent,
                style: scale.font(18, color: palette.text),
                onSubmitted: singleLine ? (_) => _submit() : null,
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
