import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

// PureLive v6.0 5-step corner radii, 4 px spacing grid, icon size tokens,
// standard durations, and easing curves.

/// The 5-step corner radii of PureLive v6.0 (`6 / 8 / 12 / 16 / pill`) plus
/// semantic aliases mapped strictly onto those five stops.
abstract final class AppRadii {
  // ---- 5-step primitive scale ----

  /// Extra-small corners (`6 px`): micro live/arch/platform badges, inline tags.
  static const BorderRadius xs = BorderRadius.all(Radius.circular(6));

  /// Small corners (`8 px`): `AppChip`, compact stream/video triggers, hover fills.
  static const BorderRadius sm = BorderRadius.all(Radius.circular(8));

  /// Medium corners (`12 px`): ALL buttons (`Filled`, `Outlined`, `Elevated`,
  /// `Text`), inputs, `RoomCard`, list rows, `AppAnchoredMenu`, `StatusBanner`,
  /// `AppToast`.
  static const BorderRadius md = BorderRadius.all(Radius.circular(12));

  /// Large corners (`16 px`): `SettingsGroup` cards, `AppModalDialog`,
  /// `AppDrawerPanel`, TV cards and `TvSettingsGroup`.
  static const BorderRadius lg = BorderRadius.all(Radius.circular(16));

  /// Full capsule / pill corners (`9999 px`): search pills, status badges,
  /// `FollowPill`, floating navigation capsule.
  static const BorderRadius pill = BorderRadius.all(Radius.circular(9999));

  // ---- Semantic aliases (mapped strictly onto the 5 steps) ----

  /// Cards other than room cards, setting groups, framed blocks (`16 px`).
  static const BorderRadius card = lg;

  /// All buttons: filled, outlined, elevated, and text (`12 px`).
  static const BorderRadius button = md;

  /// Text buttons, unified with [button] (`12 px`).
  static const BorderRadius textButton = md;

  /// List and settings rows (`12 px`).
  static const BorderRadius listRow = md;

  /// Text fields (`12 px`).
  static const BorderRadius input = md;

  /// Modal dialogs (`16 px`).
  static const BorderRadius dialog = lg;

  /// Anchored menus and toasts (`12 px`).
  static const BorderRadius menu = md;

  /// Chips and compact triggers (`8 px`).
  static const BorderRadius chip = sm;

  /// The top corners of a bottom sheet panel (`16 px`).
  static const BorderRadius panelTop = BorderRadius.vertical(top: Radius.circular(16));

  /// RTL-aware start corners of an end-edge side drawer panel (`16 px`).
  static const BorderRadiusDirectional panelSideDirectional = BorderRadiusDirectional.horizontal(
    start: Radius.circular(16),
  );

  /// Alias of [panelSideDirectional] for `RoundedRectangleBorder` /
  /// `BorderRadiusGeometry` callers (RTL-safe).
  static const BorderRadiusDirectional panelSide = panelSideDirectional;
}

/// 4 px spacing grid (`4 / 8 / 12 / 16 / 20 / 24 / 32`).
abstract final class AppSpacing {
  /// 4 px micro gap.
  static const double xxs = 4;

  /// 8 px tight gap.
  static const double xs = 8;

  /// 12 px compact / mobile card gap.
  static const double sm = 12;

  /// 16 px standard inset and desktop gap.
  static const double md = 16;

  /// 20 px comfortable section padding.
  static const double lg = 20;

  /// 24 px modal / pane gutter.
  static const double xl = 24;

  /// 32 px major section separation.
  static const double xxl = 32;
}

/// Canonical icon optical sizes (`16 / 20 / 24 px`).
abstract final class AppIconSizes {
  /// 16 px compact badge/inline icon.
  static const double sm = 16;

  /// 20 px standard action/menu/row icon.
  static const double md = 20;

  /// 24 px navigation/app-bar/player control icon.
  static const double lg = 24;
}

/// Standard animation durations (respect `MediaQuery.disableAnimationsOf` via
/// `AppMotion.duration`).
abstract final class AppDurations {
  /// The quickest feedback, and a small menu closing (`100 ms`).
  static const Duration instant = Duration(milliseconds: 100);

  /// Feedback to a press or a hover, a small menu opening (`150 ms`).
  static const Duration fast = Duration(milliseconds: 150);

  /// A state change: something fading or sliding in place (`200 ms`).
  static const Duration normal = Duration(milliseconds: 200);

  /// A page part or panel coming in (`300 ms`).
  static const Duration slow = Duration(milliseconds: 300);

  /// Mobile spring page push (`320 ms`).
  static const Duration pageMobile = Duration(milliseconds: 320);

  /// Mobile spring page pop (`280 ms`).
  static const Duration pageMobileReverse = Duration(milliseconds: 280);

  /// Desktop/TV fade-through route transition (`180 ms`).
  static const Duration pageDesktop = Duration(milliseconds: 180);
}

/// Standard non-spring easing curves paired with [AppDurations].
abstract final class AppCurves {
  /// Default state and layout easing.
  static const Curve standard = Curves.easeOutCubic;

  /// Emphasized entrance easing for menus, sheets, and panels.
  static const Curve emphasizedDecelerate = Curves.easeOutQuart;

  /// Gentle deceleration for subtle hover/opacity reveals.
  static const Curve decelerate = Curves.easeOut;

  /// Snappy exit easing for dismissing popovers and banners.
  static const Curve exit = Curves.easeInCubic;

  /// Constant-rate easing for progress bars and indicators.
  static const Curve linear = Curves.linear;
}
