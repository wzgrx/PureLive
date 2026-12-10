import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

/// "选择颜色" of the TV (`TV-092`, Sheet 12): standardized `MD=640` dialog
/// with 6-column × 3-row swatch grids (max 6 horizontal D-pad steps) and a
/// centered `px(22)` checkmark. OK picks and closes; Back keeps the colour.
Future<Color?> showTvColorGrid(BuildContext context, {required String title, required Color current}) =>
    showTvDialog<Color>(
      context,
      builder: (context) => TvDialog(
        key: const ValueKey('tv-color-grid'),
        title: title,
        size: TvDialogSize.md,
        actions: [
          TvButton(key: const ValueKey('tv-color-close'), label: i18n('cancel'), onTap: () => Navigator.pop(context)),
        ],
        child: _ColorGrid(current: current),
      ),
    );

class _ColorGrid extends StatefulWidget {
  const new({required this.current});

  final Color current;

  @override
  State<_ColorGrid> createState() => _ColorGridState();
}

class _ColorGridState extends State<_ColorGrid> {
  static const int _columns = 6;

  final ScrollController _scroll = ScrollController();
  late Color _focused = widget.current;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _same(Color a, Color b) => a.toARGB32() == b.toARGB32();

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final groups = [LiveSwatches.common, ...LiveSwatches.palette];
    final hasCurrent = groups.any((group) => group.any((color) => _same(color, widget.current)));

    Widget label(String text) => Padding(
      padding: EdgeInsets.only(top: scale.px(12), bottom: scale.px(8)),
      child: Text(
        text,
        style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: palette.textSecondary),
      ),
    );

    Widget swatchTile(Color color, int groupIndex, int index) => SizedBox(
      height: scale.px(44),
      child: TvFocusable(
        key: ValueKey('tv-color-$groupIndex-$index'),
        autofocus: hasCurrent ? _same(color, widget.current) : groupIndex == 0 && index == 0,
        onFocusChange: (focused) {
          if (focused) setState(() => _focused = color);
        },
        onTap: () => Navigator.pop(context, color),
        builder: (context, focused) => DecoratedBox(
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(scale.px(TvRadius.card))),
          child: _same(color, widget.current)
              ? Center(
                  child: Icon(
                    TvIcons.ticked,
                    size: scale.px(22),
                    color: ThemeData.estimateBrightnessForColor(color) == Brightness.dark
                        ? OnVideoColors.foreground
                        : OnVideoColors.ground,
                  ),
                )
              : null,
        ),
      ),
    );

    Widget groupGrid(List<Color> colors, int groupIndex) {
      final rowCount = (colors.length / _columns).ceil();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < rowCount; r++) ...[
            if (r > 0) SizedBox(height: scale.px(8)),
            Row(
              children: [
                for (var c = 0; c < _columns; c++) ...[
                  if (c > 0) SizedBox(width: scale.px(8)),
                  Expanded(
                    child: (r * _columns + c) < colors.length
                        ? swatchTile(colors[r * _columns + c], groupIndex, r * _columns + c)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.only(right: scale.px(6), top: scale.px(4), bottom: scale.px(4)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(i18n('tv_color_common')),
                  groupGrid(groups.first, 0),
                  label(i18n('tv_color_palette')),
                  for (final (index, colors) in groups.skip(1).indexed) ...[
                    if (index > 0) SizedBox(height: scale.px(10)),
                    groupGrid(colors, index + 1),
                  ],
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: scale.px(12)),
          child: Row(
            children: [
              Container(
                width: scale.px(22),
                height: scale.px(22),
                decoration: BoxDecoration(
                  color: _focused,
                  borderRadius: BorderRadius.circular(scale.px(TvRadius.pill)),
                  border: Border.all(color: palette.outline),
                ),
              ),
              SizedBox(width: scale.px(10)),
              Expanded(
                child: Text(
                  i18n(
                    'tv_color_codes',
                    args: {
                      'focused': '#${colorHex(_focused).substring(2)}',
                      'current': '#${colorHex(widget.current).substring(2)}',
                    },
                  ),
                  key: const ValueKey('tv-color-codes'),
                  style: scale.font(TvTextSize.body, color: palette.text, height: 1.35),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: scale.px(4)),
        Text(i18n('tv_color_hint'), style: scale.font(TvTextSize.small, color: palette.textSecondary, height: 1.35)),
      ],
    );
  }
}
