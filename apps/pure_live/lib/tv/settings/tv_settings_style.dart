import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/shared/settings/settings_text_presenter.dart';
import 'package:pure_live/tv/phone/tv_phone_dialogs.dart';
import 'package:pure_live/tv/settings/tv_color_grid.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// The phone's settings rows and dialogs in their TV look (A17.9 c2, c7):
/// the rows a step larger, with a focus frame inside their bounds, ← off
/// and → on on a switch; a dialog of options is the TV's choice dialog
/// (the current one in the primary colour with a tick and the focus).
class TvSettingsStyle extends StatelessWidget {
  /// Wraps [child].
  const new({required this.child, super.key});

  /// The page.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = TvScale.of(context);
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(style: _focusStyle(theme.filledButtonTheme.style)),
        outlinedButtonTheme: OutlinedButtonThemeData(style: _focusStyle(theme.outlinedButtonTheme.style)),
        elevatedButtonTheme: ElevatedButtonThemeData(style: _focusStyle(theme.elevatedButtonTheme.style)),
        textButtonTheme: TextButtonThemeData(style: _focusStyle(theme.textButtonTheme.style)),
        iconButtonTheme: IconButtonThemeData(style: _focusStyle(theme.iconButtonTheme.style)),
        chipTheme: theme.chipTheme.copyWith(
          side: WidgetStateBorderSide.resolveWith((states) {
            if (states.contains(WidgetState.focused) && !states.contains(WidgetState.disabled)) {
              return const BorderSide(color: TvColors.focusRing, width: 2.5);
            }
            final base = theme.chipTheme.side;
            return base is WidgetStateBorderSide ? base.resolve(states) : base;
          }),
        ),
      ),
      child: SettingsRowStyle(
        tv: true,
        // #358: lock shared SettingsRow / SettingsGroup subpages (Platforms, IPTV,
        // Navigation, Refresh, etc.) onto the exact TvScale ladder of TvSettingsRow.
        titleFontSize: scale.px(TvTextSize.row),
        subtitleFontSize: scale.px(TvTextSize.small),
        groupTitleFontSize: scale.px(TvTextSize.small),
        valueFontSize: scale.px(TvTextSize.body),
        noteFontSize: scale.px(TvTextSize.small),
        minRowHeight: scale.pxText(64),
        rowPadding: EdgeInsets.symmetric(horizontal: scale.px(20), vertical: scale.px(12)),
        iconSize: scale.pxText(24),
        child: AppOptionPresenter(
          present: presentTvOptions,
          child: SettingsColorPresenter(
            pick: showTvColorGrid,
            child: SettingsTextPresenter(
              prompt: _editText,
              child: TvPhoneBridge(child: child),
            ),
          ),
        ),
      ),
    );
  }

  // TV rows already draw their actual focus in every input mode. Standard
  // buttons must follow the same rule, including after a touch or IME key.
  // Keep the override local: ordinary phone/desktop touch stays unchanged.
  ButtonStyle _focusStyle(ButtonStyle? original) => (original ?? const ButtonStyle()).copyWith(
    side: WidgetStateBorderSide.resolveWith((states) {
      if (states.contains(WidgetState.focused) && !states.contains(WidgetState.disabled)) {
        return const BorderSide(color: TvColors.focusRing, width: 2);
      }
      return original?.side?.resolve(states);
    }),
  );
}

Future<String?> _editText(BuildContext context, {required String title, required String initial, int? maxLength}) =>
    TvTextInput.prompt(context, title: title, text: initial, maxLength: maxLength);

/// [AppOptionRequest] as [showTvChoice].
Future<Object?> presentTvOptions(BuildContext context, AppOptionRequest request) => showTvChoice<Object?>(
  context,
  title: request.title ?? '',
  subtitle: request.message,
  current: request.selected,
  options: [
    for (final option in request.options)
      TvChoice<Object?>(
        value: option.value,
        label: option.label,
        description: option.description,
        leading: option.leading,
      ),
  ],
);
