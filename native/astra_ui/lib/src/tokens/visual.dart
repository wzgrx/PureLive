import 'package:material_ui/material_ui.dart';

/// Neutral surfaces remain stable across user-selected accent colours.
@immutable
class AstraPalette {
  const AstraPalette(this.canvas, this.panel, this.secondary, this.elevated,
      this.ink, this.detail, this.edge);

  final Color canvas, panel, secondary, elevated, ink, detail, edge;
  static const brand = Color(0xff235bc6);

  static const _light = AstraPalette(
    Color(0xfff4f6fa), Color(0xffffffff), Color(0xffeef1f7), Color(0xffe7ecf5),
    Color(0xff11141c), Color(0xff3f4859), Color(0xffd9dfeb));
  static const _dark = AstraPalette(
    Color(0xff0f1116), Color(0xff161922), Color(0xff1e222e), Color(0xff242938),
    Color(0xfff2f4f8), Color(0xffa6b0c3), Color(0xff353c4e));
  static const _oled = AstraPalette(
    Color(0xff000000), Color(0xff0e1016), Color(0xff151820), Color(0xff1c2130),
    Color(0xfff2f4f8), Color(0xffa6b0c3), Color(0xff333949));

  static AstraPalette forDisplay({required bool dark, required bool oled}) =>
      !dark ? _light : oled ? _oled : _dark;
}

abstract final class AstraMetrics {
  static const panel = BorderRadius.all(Radius.circular(16));
  static const row = BorderRadius.all(Radius.circular(12));
  static const pageInset = 16.0;
  static const railInset = 10.0;
  static const tabTransition = Duration(milliseconds: 190);
}
