import 'package:flutter/widgets.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart' show ClientWords;

/// Keep the clock readable when a translated prefix would displace it.
/// The complete description is always available to screen readers.
class ArchivePosition extends StatelessWidget {
  const ArchivePosition(this.time, {this.part, super.key});

  final String time;
  final int? part;

  @override
  Widget build(BuildContext context) {
    final page = part;
    final label = ClientWords.of(context,
        page == null ? '上次看到 {time}' : '上次看到第 {part} 段 · {time}',
        args: {'time': time, if (page != null) 'part': page});
    const style = TextStyle(fontSize: 11, color: Color(0xffffffff));
    return LayoutBuilder(builder: (context, bounds) {
      final measure = TextPainter(
        text: TextSpan(text: label, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      final fits = measure.width.ceil() <= bounds.maxWidth;
      measure.dispose();
      final short = page == null ? time : '#$page · $time';
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(fits ? label : short, style: style, semanticsLabel: label,
            maxLines: 1, softWrap: false),
      );
    });
  }
}
