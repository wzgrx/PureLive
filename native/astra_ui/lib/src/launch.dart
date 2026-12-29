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
                      child: Image.asset('assets/brand.png',
                          package: 'purelive_astra_ui', fit: BoxFit.contain,
                          excludeFromSemantics: true),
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
