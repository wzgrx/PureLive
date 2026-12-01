import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/areas/douyin_area_manager.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Reuses TV frame and native text entry without duplicating category logic.
Future<void> showTvCustomAreas(BuildContext context) =>
    showTvDialog<void>(context, builder: (_) => const TvCustomAreaManager());

/// TV typography, frame and input over the same transaction owner.
class TvCustomAreaManager extends StatelessWidget {
  /// Optional offline source boundaries match the shared manager.
  const new({this.search, this.resolve, this.validate, super.key});

  /// Category discovery boundary.
  final Future<List<LiveArea>> Function(String)? search;

  /// Link/room resolver boundary.
  final Future<LiveArea?> Function(String)? resolve;

  /// Category request validation boundary.
  final Future<void> Function(LiveArea)? validate;
  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        textTheme: base.textTheme.copyWith(
          bodyLarge: scale.font(18),
          bodyMedium: scale.font(18),
          bodySmall: scale.font(14),
          labelLarge: scale.font(18),
        ),
      ),
      child: DouyinAreaManager(
        inputBuilder: buildTvAreaInput,
        search: search,
        resolve: resolve,
        validate: validate,
        dialogBuilder: (context, content, run, saving, label) => TvDialog(
          key: const ValueKey('tv-custom-area-manager'),
          width: 720,
          title: i18n('custom_area_title'),
          actions: [
            TvButton(label: i18n('close'), onTap: saving ? null : () => Navigator.pop(context)),
            TvButton(key: const ValueKey('custom-area-run'), label: label, kind: TvButtonKind.primary, onTap: run),
          ],
          child: content,
        ),
      ),
    );
  }
}

/// Existing TV native input over the manager's draft controller.
Widget buildTvAreaInput(
  TextEditingController controller,
  String hint,
  VoidCallback submit,
  VoidCallback invalidate,
  bool enabled,
) => ExcludeFocus(
  excluding: !enabled,
  child: IgnorePointer(
    ignoring: !enabled,
    child: ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TvInputField(
        text: value.text,
        hint: hint,
        onEditingStarted: invalidate,
        onSubmitted: (text) {
          controller.text = text;
        },
      ),
    ),
  ),
);
