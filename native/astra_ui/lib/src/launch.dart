import 'package:material_ui/material_ui.dart';

/// The caller removes this view when initialization completes.
/// No delay, network request or navigation is owned by this widget.
class AstraLaunchView extends StatelessWidget {
  const AstraLaunchView({super.key, this.name = '纯粹直播', this.progress});
  final String name;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), dark = theme.brightness == Brightness.dark;
    final bg = dark ? const Color(0xff0f1116) : const Color(0xfff4f6fa);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [bg, Color.lerp(bg, const Color(0xff508bef), .12)!],
        ),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final side = (c.biggest.shortestSide * .19).clamp(76.0, 103.0);
            return Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: side,
                      height: side,
                      child: CustomPaint(painter: _LaunchMark(bg)),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      name,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: (c.maxWidth * .45).clamp(0.0, 180.0),
                      child: LinearProgressIndicator(
                        value: progress?.clamp(0, 1).toDouble(),
                        semanticsLabel: '正在启动',
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LaunchMark extends CustomPainter {
  const _LaunchMark(this.cutout);
  final Color cutout;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 100, size.height / 100);
    final color = Paint()
      ..color = const Color(0xff41c5f8)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    c.drawPath(
      Path()
        ..moveTo(31, 5)
        ..lineTo(50, 24)
        ..lineTo(69, 5),
      color,
    );
    const frame = Rect.fromLTWH(0, 18, 100, 82);
    c.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(18)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff41cafd), Color(0xff2864d8)],
        ).createShader(frame),
    );
    c.drawPath(
      Path()
        ..moveTo(39, 36)
        ..lineTo(72, 59)
        ..lineTo(39, 82)
        ..close(),
      Paint()..color = cutout,
    );
  }

  @override
  bool shouldRepaint(_LaunchMark oldDelegate) => oldDelegate.cutout != cutout;
}
