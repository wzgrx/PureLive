import 'package:material_ui/material_ui.dart';

/// Shared modal and overlay scrim opacities used across phone, desktop,
/// fullscreen video, and Android TV surfaces.
abstract final class AppScrims {
  /// Subtle backdrop tint (30 % black).
  static const Color subtle = Color(0x4D000000);

  /// Standard modal, drawer, and dialog backdrop scrim (`rgba(0,0,0,0.56)`).
  static const Color modal = Color(0x8F000000);

  /// Alias of [modal] for the 5-step overlay ladder (`rgba(0,0,0,0.56)`).
  static const Color medium = modal;

  /// Strong backdrop dimming behind high-emphasis overlays (72 % black).
  static const Color strong = Color(0xB8000000);

  /// Deep opaque-leaning HUD/panel scrim (90 % black).
  static const Color panel = Color(0xE6000000);
}

/// The fixed colours of the TV interface (docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件). Everything
/// else on the TV comes from the phone's dark colour roles, seeded with the
/// user's theme colour (U.15a choice A2).
abstract final class TvColors {
  /// The focus ring: near white (`#F1F3F9`), 3 px, the same on every theme
  /// colour, so a focused item never reads as a selected one (selected items
  /// are filled with the primary container; U.15a c2, c3).
  static const Color focusRing = Color(0xFFF1F3F9);

  /// The scrim behind a TV dialog (`rgba(0,0,0,0.56)`).
  static const Color scrim = AppScrims.modal;

  /// The heart of a followed room or area on a cover (pure_live_TV's pink,
  /// kept: it reads on any picture).
  static const Color followed = Color(0xFFFF5C7A);
}
