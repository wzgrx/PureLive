import 'package:live_ui/src/theme/tv_colors.dart';
import 'package:material_ui/material_ui.dart';

export 'package:live_ui/src/theme/tv_colors.dart' show AppScrims;

/// Typed 3-mode surface, ink, border, and semantic colour tokens for PureLive
/// v6.0: **Light Paper**, **Dark Theater** (also Forced-Dark Fullscreen & TV),
/// and **OLED Pure Black**.
///
/// Read via `LiveColorTokens.of(context)` or `context.liveColors`.
@immutable
final class LiveColorTokens extends ThemeExtension<LiveColorTokens> {
  /// Creates a complete set of PureLive surface and semantic colour tokens.
  const new({
    required this.brand,
    required this.brandSoft,
    required this.canvas,
    required this.surface,
    required this.surface2,
    required this.elevated,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.borderSubtle,
    required this.borderStrong,
    required this.live,
    required this.onLive,
    required this.rec,
    required this.onRec,
    required this.recSoft,
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.info,
    required this.onInfo,
    required this.infoContainer,
    required this.onInfoContainer,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.scrim,
    required this.focus,
    required this.tvFocus,
    required this.isPureBlack,
  });

  /// Light Paper mode tokens (`#F4F6FA` canvas / `#FFFFFF` L1 / `#EEF1F7` L2).
  static const LiveColorTokens lightPaper = LiveColorTokens(
    brand: Color(0xFF235FD0),
    brandSoft: Color(0x1F235FD0),
    canvas: Color(0xFFF4F6FA),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEEF1F7),
    elevated: Color(0xFFFFFFFF),
    ink: Color(0xFF11141C),
    inkSecondary: Color(0xFF3F4859),
    inkMuted: Color(0xFF758096),
    borderSubtle: Color(0x1411141C),
    borderStrong: Color(0x2411141C),
    live: LiveSemanticColors.live,
    onLive: LiveSemanticColors.onLive,
    rec: LiveSemanticColors.recording,
    onRec: LiveSemanticColors.onRecording,
    recSoft: LiveSemanticColors.recordingSoft,
    success: LiveSemanticColors.successLight,
    onSuccess: LiveSemanticColors.onSuccessLight,
    successContainer: LiveSemanticColors.successContainerLight,
    onSuccessContainer: LiveSemanticColors.onSuccessContainerLight,
    warning: LiveSemanticColors.warningLight,
    onWarning: LiveSemanticColors.onWarningLight,
    warningContainer: LiveSemanticColors.warningContainerLight,
    onWarningContainer: LiveSemanticColors.onWarningContainerLight,
    info: LiveSemanticColors.infoLight,
    onInfo: LiveSemanticColors.onInfoLight,
    infoContainer: LiveSemanticColors.infoContainerLight,
    onInfoContainer: LiveSemanticColors.onInfoContainerLight,
    error: LiveSemanticColors.errorLight,
    onError: LiveSemanticColors.onErrorLight,
    errorContainer: LiveSemanticColors.errorContainerLight,
    onErrorContainer: LiveSemanticColors.onErrorContainerLight,
    scrim: AppScrims.modal,
    focus: Color(0xFF235FD0),
    tvFocus: TvColors.focusRing,
    isPureBlack: false,
  );

  /// Dark Theater & Forced-Dark Fullscreen overlay tokens
  /// (`#0F1116` canvas / `#161922` L1 / `#1E222E` L2 / `#242938` L3).
  static const LiveColorTokens darkTheater = LiveColorTokens(
    brand: Color(0xFF5B93F5),
    brandSoft: Color(0x2E5B93F5),
    canvas: Color(0xFF0F1116),
    surface: Color(0xFF161922),
    surface2: Color(0xFF1E222E),
    elevated: Color(0xFF242938),
    ink: Color(0xFFF2F4F8),
    inkSecondary: Color(0xFFA6B0C3),
    inkMuted: Color(0xFF6F7A90),
    borderSubtle: Color(0x17FFFFFF),
    borderStrong: Color(0x29FFFFFF),
    live: LiveSemanticColors.live,
    onLive: LiveSemanticColors.onLive,
    rec: LiveSemanticColors.recording,
    onRec: LiveSemanticColors.onRecording,
    recSoft: LiveSemanticColors.recordingSoft,
    success: LiveSemanticColors.successDark,
    onSuccess: LiveSemanticColors.onSuccessDark,
    successContainer: LiveSemanticColors.successContainerDark,
    onSuccessContainer: LiveSemanticColors.onSuccessContainerDark,
    warning: LiveSemanticColors.warningDark,
    onWarning: LiveSemanticColors.onWarningDark,
    warningContainer: LiveSemanticColors.warningContainerDark,
    onWarningContainer: LiveSemanticColors.onWarningContainerDark,
    info: LiveSemanticColors.infoDark,
    onInfo: LiveSemanticColors.onInfoDark,
    infoContainer: LiveSemanticColors.infoContainerDark,
    onInfoContainer: LiveSemanticColors.onInfoContainerDark,
    error: LiveSemanticColors.errorDark,
    onError: LiveSemanticColors.onErrorDark,
    errorContainer: LiveSemanticColors.errorContainerDark,
    onErrorContainer: LiveSemanticColors.onErrorContainerDark,
    scrim: AppScrims.modal,
    focus: Color(0xFF5B93F5),
    tvFocus: TvColors.focusRing,
    isPureBlack: false,
  );

  /// OLED Pure Black mode tokens (`#000000` canvas / `#0E0E10` L1 / `#161618`
  /// L2 / `#1E1E21` L3 / `#2C2C30` hairline).
  static const LiveColorTokens oledBlack = LiveColorTokens(
    brand: Color(0xFF5B93F5),
    brandSoft: Color(0x2E5B93F5),
    canvas: LivePureBlack.surface,
    surface: LivePureBlack.containerLow,
    surface2: LivePureBlack.container,
    elevated: LivePureBlack.containerHigh,
    ink: Color(0xFFF2F4F8),
    inkSecondary: Color(0xFFA6B0C3),
    inkMuted: Color(0xFF6F7A90),
    borderSubtle: LivePureBlack.borderSubtle,
    borderStrong: LivePureBlack.borderStrong,
    live: LiveSemanticColors.live,
    onLive: LiveSemanticColors.onLive,
    rec: LiveSemanticColors.recording,
    onRec: LiveSemanticColors.onRecording,
    recSoft: LiveSemanticColors.recordingSoft,
    success: LiveSemanticColors.successDark,
    onSuccess: LiveSemanticColors.onSuccessDark,
    successContainer: LiveSemanticColors.successContainerDark,
    onSuccessContainer: LiveSemanticColors.onSuccessContainerDark,
    warning: LiveSemanticColors.warningDark,
    onWarning: LiveSemanticColors.onWarningDark,
    warningContainer: LiveSemanticColors.warningContainerDark,
    onWarningContainer: LiveSemanticColors.onWarningContainerDark,
    info: LiveSemanticColors.infoDark,
    onInfo: LiveSemanticColors.onInfoDark,
    infoContainer: LiveSemanticColors.infoContainerDark,
    onInfoContainer: LiveSemanticColors.onInfoContainerDark,
    error: LiveSemanticColors.errorDark,
    onError: LiveSemanticColors.onErrorDark,
    errorContainer: LiveSemanticColors.errorContainerDark,
    onErrorContainer: LiveSemanticColors.onErrorContainerDark,
    scrim: AppScrims.modal,
    focus: Color(0xFF5B93F5),
    tvFocus: TvColors.focusRing,
    isPureBlack: true,
  );

  /// Reads the [LiveColorTokens] from [context], falling back safely by
  /// theme brightness if a subtree did not come from `LiveTheme`.
  static LiveColorTokens of(BuildContext context) => fromTheme(Theme.of(context));

  /// Reads the [LiveColorTokens] from [theme], falling back safely by
  /// [ThemeData.brightness] when the extension is absent.
  static LiveColorTokens fromTheme(ThemeData theme) {
    final ext = theme.extension<LiveColorTokens>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark ? darkTheater : lightPaper;
  }

  /// Primary brand accent colour.
  final Color brand;

  /// Soft translucent brand accent fill for selection pills and highlights.
  final Color brandSoft;

  /// L0 page canvas / scaffold background.
  final Color canvas;

  /// L1 card and `SettingsGroup` surface.
  final Color surface;

  /// L2 recessed surface for inputs, search bars, and chips.
  final Color surface2;

  /// L3 elevated surface for menus, drawers, sheets, and modal dialogs.
  final Color elevated;

  /// Primary foreground ink.
  final Color ink;

  /// Secondary body / subtitle ink.
  final Color inkSecondary;

  /// Muted hint / metadata ink.
  final Color inkMuted;

  /// Subtle 1 px hairline divider and card border.
  final Color borderSubtle;

  /// Stronger 1 px border for interactive outlines and drag handles.
  final Color borderStrong;

  /// Live badge fill (`#EF4444`).
  final Color live;

  /// Ink on [live].
  final Color onLive;

  /// Recording badge / glyph fill (`#C81E32`), distinct from [live].
  final Color rec;

  /// Ink on [rec].
  final Color onRec;

  /// Soft recording highlight tint (`rgba(200,30,50,0.18)`).
  final Color recSoft;

  /// Semantic success foreground.
  final Color success;

  /// Ink on [success].
  final Color onSuccess;

  /// Semantic success container fill.
  final Color successContainer;

  /// Ink on [successContainer].
  final Color onSuccessContainer;

  /// Semantic warning foreground.
  final Color warning;

  /// Ink on [warning].
  final Color onWarning;

  /// Semantic warning container fill.
  final Color warningContainer;

  /// Ink on [warningContainer].
  final Color onWarningContainer;

  /// Semantic info foreground.
  final Color info;

  /// Ink on [info].
  final Color onInfo;

  /// Semantic info container fill.
  final Color infoContainer;

  /// Ink on [infoContainer].
  final Color onInfoContainer;

  /// Semantic error foreground.
  final Color error;

  /// Ink on [error].
  final Color onError;

  /// Semantic error container fill.
  final Color errorContainer;

  /// Ink on [errorContainer].
  final Color onErrorContainer;

  /// Backdrop scrim behind sheets, drawers, and modals (`rgba(0,0,0,0.56)`).
  final Color scrim;

  /// Keyboard focus ring colour for phone and desktop.
  final Color focus;

  /// High-contrast 10-foot TV focus ring colour (`#F1F3F9`).
  final Color tvFocus;

  /// Whether OLED Pure Black mode is active.
  final bool isPureBlack;

  @override
  LiveColorTokens copyWith({
    Color? brand,
    Color? brandSoft,
    Color? canvas,
    Color? surface,
    Color? surface2,
    Color? elevated,
    Color? ink,
    Color? inkSecondary,
    Color? inkMuted,
    Color? borderSubtle,
    Color? borderStrong,
    Color? live,
    Color? onLive,
    Color? rec,
    Color? onRec,
    Color? recSoft,
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? info,
    Color? onInfo,
    Color? infoContainer,
    Color? onInfoContainer,
    Color? error,
    Color? onError,
    Color? errorContainer,
    Color? onErrorContainer,
    Color? scrim,
    Color? focus,
    Color? tvFocus,
    bool? isPureBlack,
  }) => LiveColorTokens(
    brand: brand ?? this.brand,
    brandSoft: brandSoft ?? this.brandSoft,
    canvas: canvas ?? this.canvas,
    surface: surface ?? this.surface,
    surface2: surface2 ?? this.surface2,
    elevated: elevated ?? this.elevated,
    ink: ink ?? this.ink,
    inkSecondary: inkSecondary ?? this.inkSecondary,
    inkMuted: inkMuted ?? this.inkMuted,
    borderSubtle: borderSubtle ?? this.borderSubtle,
    borderStrong: borderStrong ?? this.borderStrong,
    live: live ?? this.live,
    onLive: onLive ?? this.onLive,
    rec: rec ?? this.rec,
    onRec: onRec ?? this.onRec,
    recSoft: recSoft ?? this.recSoft,
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    successContainer: successContainer ?? this.successContainer,
    onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    warningContainer: warningContainer ?? this.warningContainer,
    onWarningContainer: onWarningContainer ?? this.onWarningContainer,
    info: info ?? this.info,
    onInfo: onInfo ?? this.onInfo,
    infoContainer: infoContainer ?? this.infoContainer,
    onInfoContainer: onInfoContainer ?? this.onInfoContainer,
    error: error ?? this.error,
    onError: onError ?? this.onError,
    errorContainer: errorContainer ?? this.errorContainer,
    onErrorContainer: onErrorContainer ?? this.onErrorContainer,
    scrim: scrim ?? this.scrim,
    focus: focus ?? this.focus,
    tvFocus: tvFocus ?? this.tvFocus,
    isPureBlack: isPureBlack ?? this.isPureBlack,
  );

  @override
  LiveColorTokens lerp(ThemeExtension<LiveColorTokens>? other, double t) {
    if (other is! LiveColorTokens) return this;
    return LiveColorTokens(
      brand: Color.lerp(brand, other.brand, t) ?? brand,
      brandSoft: Color.lerp(brandSoft, other.brandSoft, t) ?? brandSoft,
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surface2: Color.lerp(surface2, other.surface2, t) ?? surface2,
      elevated: Color.lerp(elevated, other.elevated, t) ?? elevated,
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t) ?? inkSecondary,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t) ?? inkMuted,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t) ?? borderSubtle,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t) ?? borderStrong,
      live: Color.lerp(live, other.live, t) ?? live,
      onLive: Color.lerp(onLive, other.onLive, t) ?? onLive,
      rec: Color.lerp(rec, other.rec, t) ?? rec,
      onRec: Color.lerp(onRec, other.onRec, t) ?? onRec,
      recSoft: Color.lerp(recSoft, other.recSoft, t) ?? recSoft,
      success: Color.lerp(success, other.success, t) ?? success,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t) ?? onSuccess,
      successContainer: Color.lerp(successContainer, other.successContainer, t) ?? successContainer,
      onSuccessContainer: Color.lerp(onSuccessContainer, other.onSuccessContainer, t) ?? onSuccessContainer,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      onWarning: Color.lerp(onWarning, other.onWarning, t) ?? onWarning,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t) ?? warningContainer,
      onWarningContainer: Color.lerp(onWarningContainer, other.onWarningContainer, t) ?? onWarningContainer,
      info: Color.lerp(info, other.info, t) ?? info,
      onInfo: Color.lerp(onInfo, other.onInfo, t) ?? onInfo,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t) ?? infoContainer,
      onInfoContainer: Color.lerp(onInfoContainer, other.onInfoContainer, t) ?? onInfoContainer,
      error: Color.lerp(error, other.error, t) ?? error,
      onError: Color.lerp(onError, other.onError, t) ?? onError,
      errorContainer: Color.lerp(errorContainer, other.errorContainer, t) ?? errorContainer,
      onErrorContainer: Color.lerp(onErrorContainer, other.onErrorContainer, t) ?? onErrorContainer,
      scrim: Color.lerp(scrim, other.scrim, t) ?? scrim,
      focus: Color.lerp(focus, other.focus, t) ?? focus,
      tvFocus: Color.lerp(tvFocus, other.tvFocus, t) ?? tvFocus,
      isPureBlack: t < 0.5 ? isPureBlack : other.isPureBlack,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LiveColorTokens &&
      other.brand == brand &&
      other.brandSoft == brandSoft &&
      other.canvas == canvas &&
      other.surface == surface &&
      other.surface2 == surface2 &&
      other.elevated == elevated &&
      other.ink == ink &&
      other.inkSecondary == inkSecondary &&
      other.inkMuted == inkMuted &&
      other.borderSubtle == borderSubtle &&
      other.borderStrong == borderStrong &&
      other.live == live &&
      other.onLive == onLive &&
      other.rec == rec &&
      other.onRec == onRec &&
      other.recSoft == recSoft &&
      other.success == success &&
      other.onSuccess == onSuccess &&
      other.successContainer == successContainer &&
      other.onSuccessContainer == onSuccessContainer &&
      other.warning == warning &&
      other.onWarning == onWarning &&
      other.warningContainer == warningContainer &&
      other.onWarningContainer == onWarningContainer &&
      other.info == info &&
      other.onInfo == onInfo &&
      other.infoContainer == infoContainer &&
      other.onInfoContainer == onInfoContainer &&
      other.error == error &&
      other.onError == onError &&
      other.errorContainer == errorContainer &&
      other.onErrorContainer == onErrorContainer &&
      other.scrim == scrim &&
      other.focus == focus &&
      other.tvFocus == tvFocus &&
      other.isPureBlack == isPureBlack;

  @override
  int get hashCode => Object.hashAll([
    brand,
    brandSoft,
    canvas,
    surface,
    surface2,
    elevated,
    ink,
    inkSecondary,
    inkMuted,
    borderSubtle,
    borderStrong,
    live,
    onLive,
    rec,
    onRec,
    recSoft,
    success,
    onSuccess,
    successContainer,
    onSuccessContainer,
    warning,
    onWarning,
    warningContainer,
    onWarningContainer,
    info,
    onInfo,
    infoContainer,
    onInfoContainer,
    error,
    onError,
    errorContainer,
    onErrorContainer,
    scrim,
    focus,
    tvFocus,
    isPureBlack,
  ]);
}

/// Convenience getter for [LiveColorTokens] on [ThemeData].
extension LiveColorTokensThemeX on ThemeData {
  /// PureLive v6.0 surface and semantic colour tokens for this theme.
  LiveColorTokens get liveColors => LiveColorTokens.fromTheme(this);
}

/// Convenience getter for [LiveColorTokens] on [BuildContext].
extension LiveColorTokensContext on BuildContext {
  /// PureLive v6.0 surface and semantic colour tokens in scope.
  LiveColorTokens get liveColors => LiveColorTokens.of(this);
}

/// Colours of everything drawn over the video: the control bars, their text
/// and icons, the status messages and the gesture cards (docs/specs/UI.md
/// §6.1: the picture area is black with white controls in every theme).
///
/// Built around a 5-step overlay opacity ladder ([scrimSubtle], [scrimMedium],
/// [scrimStrong], [scrimPanel], plus [surfaceChip], [surfaceButton],
/// [borderSubtle], [borderStrong]), with semantic aliases kept for callers.
abstract final class OnVideoColors {
  // ---- 5-step overlay ladder ----

  /// Step 1: subtle scrim over video (30 % black).
  static const Color scrimSubtle = AppScrims.subtle;

  /// Step 2: medium scrim behind drawers/sheets/modals (`rgba(0,0,0,0.56)`).
  static const Color scrimMedium = AppScrims.modal;

  /// Step 3: strong scrim over active video states (72 % black).
  static const Color scrimStrong = AppScrims.strong;

  /// Step 4: deep HUD/card panel scrim (90 % black).
  static const Color scrimPanel = AppScrims.panel;

  /// Translucent chip fill over dark video (16 % white).
  static const Color surfaceChip = Color(0x29FFFFFF);

  /// Translucent circular/pill button backing over video (45 % black).
  static const Color surfaceButton = Color(0x73000000);

  /// Subtle hairline border over video (16 % white).
  static const Color borderSubtle = Color(0x29FFFFFF);

  /// Stronger hairline border over video (45 % white).
  static const Color borderStrong = Color(0x73FFFFFF);

  // ---- Semantic aliases mapped cleanly onto the ladder ----

  /// Behind the picture (letterboxing, fullscreen, picture-in-picture).
  static const Color ground = Color(0xFF000000);

  /// Text and icons of the controls.
  static const Color foreground = Color(0xFFFFFFFF);

  /// Secondary text over the picture (a programme line, a hint).
  static const Color secondary = Color(0xB3FFFFFF);

  /// A control over the picture that cannot be used now.
  static const Color disabled = Color(0x61FFFFFF);

  /// The darkest end of the shade under a control bar: 60 % black, on which
  /// white text keeps 5.7:1 even over a white picture.
  static const Color scrim = Color(0x99000000);

  /// The middle of the shade, where it reaches into the picture (30 % black).
  static const Color scrimMid = scrimSubtle;

  /// The faded end of the shade.
  static const Color clear = Color(0x00000000);

  /// The dimming behind a message over the picture (failed, offline).
  static const Color dim = Color(0x8A000000);

  /// The audio-only cover's dimming over the room's cover picture.
  static const Color coverDim = Color(0xB3000000);

  /// The card of the brightness and volume gestures.
  static const Color panel = Color(0xDD000000);

  /// The empty part of a level bar on [panel].
  static const Color track = Color(0x3DFFFFFF);

  /// A filled chip on the picture (stream picker, aspect ratio).
  static const Color chip = surfaceChip;

  /// The outline of a chip on the picture.
  static const Color chipOutline = Color(0x66FFFFFF);

  /// A control that is switched away from its default (3.x's yellow for
  /// audio only and a fixed orientation).
  static const Color active = Color(0xFFFFD166);

  /// The round backing of the lock button at the side of a fullscreen
  /// picture (3.x `LockButton`: 38 % black).
  static const Color lockBacking = Color(0x61000000);

  /// The followed chip on the picture ("✓ 已关注" in fullscreen, U.2c).
  static const Color followChip = surfaceChip;

  /// The portrait fullscreen's entry hint (3.x: 66 % black).
  static const Color hint = Color(0xA8000000);

  /// The hint's outline (16 % white).
  static const Color hintOutline = borderSubtle;

  /// The veil over the ambient background (3.x: 15 % black).
  static const Color ambientVeil = Color(0x26000000);

  /// The ambient background before (or without) the cover: 3.x's gradient.
  static const LinearGradient ambientFallback = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF342B3A), Color(0xFF171B27), Color(0xFF2A202B)],
  );

  /// The outline of a text field on the picture (the fullscreen local
  /// danmaku composer, white 24 %).
  static const Color fieldOutline = Color(0x3DFFFFFF);

  /// A dark stage standing for the picture where there is none: the local
  /// danmaku style's preview (3.x's gradient, top left to bottom right).
  static const List<Color> stage = [Color(0xFF27344D), Color(0xFF101623), Color(0xFF06080E)];

  /// The faint television drawn in the middle of [stage] (white 10 %).
  static const Color stageMark = Color(0x1AFFFFFF);

  /// The "实时预览" mark on [stage] (black 38 %).
  static const Color stageBadge = lockBacking;

  /// The dark end of a banner over the picture (the local gift effect,
  /// black 78 %).
  static const Color bannerEnd = Color(0xC7000000);

  /// The thin outline of a banner over the picture (white 45 %).
  static const Color bannerOutline = borderStrong;

  /// Errors on the picture (a failed multi-view cell): the dark theme's
  /// error tone, readable on black in every theme.
  static const Color error = Color(0xFFFFB4AB);

  /// Marks on [error] (the "!" of a failed recording's glyph, U.2a2): the
  /// dark theme's on-error tone.
  static const Color onError = Color(0xFF2A0604);

  /// The user's colour on the picture (the selected multi-view cell's
  /// outline, the picked cell's dashed frame): the light tone of the
  /// primary colour in both themes, since the picture is always black.
  static Color accent(ColorScheme scheme) =>
      scheme.brightness == Brightness.light ? scheme.inversePrimary : scheme.primary;

  /// The soft shadow under icons and text on the picture.
  static const Color shadow = scrim;

  /// [shadow] as text and icon shadows.
  static const List<Shadow> shadows = [Shadow(color: shadow, blurRadius: 6)];

  /// Icons of the control bars: white, with [shadows].
  static const IconThemeData icons = IconThemeData(color: foreground, size: 24, shadows: shadows);

  /// The lighter dimming of a state over a moving picture (45 %: the
  /// reconnecting message, docs/A-界面设计/A07-直播间界面/A07.7-直播间的状态 c13).
  static const Color dimLight = surfaceButton;

  /// The text of a state's main button (on a [foreground] fill, U.2g c2).
  static const Color buttonInk = Color(0xFF191C20);

  /// The fill of a state's second button (outlined with [buttonOutline]).
  static const Color buttonFill = Color(0x59000000);

  /// The outline of a state's second button.
  static const Color buttonOutline = borderStrong;

  /// The ring around a streamer's picture in a state (offline, carousel).
  static const Color avatarRing = Color(0x47FFFFFF);

  /// The round disc under a mini window's buttons (U.2j: 45 % black, 3.x
  /// `Colors.black45`), so they read on a bright picture without a blur.
  static const Color button = surfaceButton;

  /// The shadow of the in-app floating window (U.2j c10: square corners and
  /// a floating shadow instead of clipping the video round).
  static const List<BoxShadow> floatingShadow = [
    BoxShadow(color: Color(0x61000000), blurRadius: 24, offset: Offset(0, 8)),
  ];

  /// The shade of a bar along the [edge] of the picture: [scrim] at the edge,
  /// fading out into the picture.
  static LinearGradient shade({required VerticalDirection edge}) => LinearGradient(
    begin: edge == VerticalDirection.up ? Alignment.topCenter : Alignment.bottomCenter,
    end: edge == VerticalDirection.up ? Alignment.bottomCenter : Alignment.topCenter,
    colors: const [scrim, scrimMid, clear],
    stops: const [0, 0.55, 1],
  );
}

/// Semantic overlay and theater palette for live translation captions, preview
/// stages, and TV translation dialogs.
///
/// Centralised in `live_ui` so `apps/pure_live/lib/` never embeds raw
/// `Color(0x...)` literals while keeping the `#101520` pure caption preview
/// stage and video-overlay contrast fixed across themes.
abstract final class CaptionOverlayColors {
  /// Pure dark caption preview stage background (`#101520`).
  static const Color previewCanvas = Color(0xFF101520);

  /// Default dark caption scrim base before user opacity clamping (`#080C14`).
  static const Color scrimBase = Color(0xFF080C14);

  /// Standard translucent caption scrim backdrop.
  static const Color scrimDefault = Color(0xBD080C14);

  /// OLED true-black translucent caption scrim backdrop.
  static const Color scrimOled = Color(0xD1000000);

  /// Android TV caption scrim backdrop (standard contrast).
  static const Color scrimTv = Color(0xCC0D1017);

  /// Android TV caption scrim backdrop (high contrast).
  static const Color scrimTvHighContrast = Color(0xE60D1017);

  /// Primary translated caption ink over video.
  static const Color targetText = OnVideoColors.foreground;

  /// Secondary source-language caption ink over video.
  static const Color sourceText = Color(0xFFD4DFEE);

  /// Secondary source-language caption ink on Android TV far-field overlays.
  static const Color sourceTextTv = Color(0xFFDCE6F5);

  /// Draft hypothesis caption ink before stabilization.
  static const Color draftText = Color(0xADD4DFEE);

  /// Draft hypothesis caption ink on Android TV far-field overlays.
  static const Color draftTextTv = Color(0xB8DCE6F5);

  /// Primary downward shadow stroke for video-overlay captions.
  static const Color strokePrimary = Color(0xD9000000);

  /// Lateral shadow stroke for video-overlay captions.
  static const Color strokeSide = Color(0xA6000000);

  /// Full-bleed translucent veil while dragging caption position.
  static const Color editVeil = Color(0x33000000);

  /// Floating edit toolbar pill fill in standard light/dark themes.
  static const Color overlayPillDark = Color(0x99081524);

  /// Floating edit toolbar pill fill in OLED pure black mode.
  static const Color overlayPillOled = Color(0xB3080C14);

  /// Android TV translation surface background.
  static const Color tvBg = Color(0xFF0D1017);

  /// Android TV translation modal dialog surface.
  static const Color tvDialogSurface = Color(0xFF151B28);

  /// Android TV translation row surface.
  static const Color tvCanvas = Color(0xFF1C2331);

  /// Android TV translation secondary bar fill.
  static const Color tvBar = Color(0xFF252E40);

  /// Android TV translation hairline divider and border.
  static const Color tvLine = Color(0xFF2B3548);

  /// Android TV translation primary ink.
  static const Color tvInk = Color(0xFFF3F6FF);

  /// Android TV translation secondary ink.
  static const Color tvDim = Color(0xFFCAD3DE);

  /// Android TV translation muted ink.
  static const Color tvSub = Color(0xFFB8C3D8);

  /// Android TV translation accent brand ink.
  static const Color tvBrand = Color(0xFFB5CEFF);

  /// Android TV translation focused-row fill.
  static const Color tvSoft = Color(0xFF2A487A);

  /// Android TV translation action highlight blue.
  static const Color tvBlue = Color(0xFF62A7FF);

  /// Android TV translation error ink.
  static const Color tvRed = Color(0xFFFFADAE);

  /// Android TV translation error container fill.
  static const Color tvRedSoft = Color(0x29FFADAE);

  /// Android TV translation warning ink.
  static const Color tvWarn = Color(0xFFFFD982);

  /// Android TV translation warning container fill.
  static const Color tvWarnSoft = Color(0x29FFD982);

  /// Three-direction text shadow used by on-video captions when stroke is on.
  static const List<Shadow> captionShadows = [
    Shadow(color: strokePrimary, offset: Offset(0, 1), blurRadius: 2),
    Shadow(color: strokeSide, offset: Offset(1, 0), blurRadius: 1.5),
    Shadow(color: strokeSide, offset: Offset(-1, 0), blurRadius: 1.5),
  ];

  /// Single drop shadow used by the settings preview stage when stroke is on.
  static const List<Shadow> previewShadow = [Shadow(color: strokePrimary, offset: Offset(0, 1), blurRadius: 2)];

  /// Default subtitle outline stroke color (`#000000`).
  static const Color strokeDefault = Color(0xFF000000);

  /// Default subtitle neon/bloom glow accent color (`#38BDF8`).
  static const Color glowDefault = Color(0xFF38BDF8);

  /// Pure OLED black backdrop for subtitle preview stage.
  static const Color previewOledBg = Color(0xFF000000);

  /// Bright gameplay preview backdrop gradient start (`#93C5FD`).
  static const Color previewBrightStart = Color(0xFF93C5FD);

  /// Bright gameplay preview backdrop gradient mid (`#FDE68A`).
  static const Color previewBrightMid = Color(0xFFFDE68A);

  /// Bright gameplay preview backdrop gradient end (`#6EE7B7`).
  static const Color previewBrightEnd = Color(0xFF6EE7B7);

  /// High-contrast check icon color over light subtitle color swatches.
  static const Color swatchDarkCheck = Color(0xFF000000);

  /// High-contrast check icon color over dark subtitle color swatches.
  static const Color swatchLightCheck = Color(0xFFFFFFFF);
}

/// The paint of the local gifts' vehicles over the picture (D08.5: a
/// rocket, a jet and a meteor drawn in code, after flame_barrage's motion
/// effects, MIT): fixed like the picture's other colours, the same in every
/// theme. Solid fills and gradients only, no blur (UI.md §9.3).
abstract final class GiftEffectColors {
  /// A vehicle's body (the rocket's hull, the jet's fuselage).
  static const Color hull = Color(0xFFECEFF1);

  /// The rocket's nose and fins, the jet's tail.
  static const Color livery = Color(0xFFE53935);

  /// Windows, the jet's wings.
  static const Color trim = Color(0xFF546E7A);

  /// The rocket's porthole glass.
  static const Color glass = Color(0xFF4FC3F7);

  /// The outer flame of the rocket.
  static const Color flame = Color(0xFFFF6D00);

  /// The flame's core.
  static const Color flameCore = Color(0xFFFFEA00);

  /// The rocket's smoke.
  static const Color smoke = Color(0x66B0BEC5);

  /// Sparks of the rocket and the meteor.
  static const Color spark = Color(0xFFFFB74D);

  /// The jet's contrail.
  static const Color contrail = Color(0x59FFFFFF);

  /// The jet's beacon.
  static const Color beacon = Color(0xFFFF1744);

  /// The meteor's embers.
  static const Color ember = Color(0xFFFF7043);

  /// The meteor's head, its glow and the clear end of its tail.
  static const List<Color> meteorGlow = [Color(0xB3FFF59D), Color(0x66FF6D00), Color(0x00FF6D00)];

  /// The meteor's tail, from the head out.
  static const List<Color> meteorTail = [Color(0xE6FFE082), Color(0x5CFF6D00), Color(0x00FF6D00)];
}

/// Fixed semantic colours: they keep their meaning whatever the user's theme
/// colour is (PureLive v6.0 §2.1).
///
/// [live] (`#EF4444`) and [recording] (`#C81E32`) are intentionally distinct so
/// a live status indicator never collides visually with an active recording.
abstract final class LiveSemanticColors {
  /// The "直播" mark (`#EF4444`). Always shown with the word, not as a dot alone.
  static const Color live = Color(0xFFEF4444);

  /// The gold of a super chat's price and "SC" mark.
  static const Color superChatGold = Color(0xFFFFC107);

  /// Text and dots on [live].
  static const Color onLive = Color(0xFFFFFFFF);

  /// The recording dot and the "录制中" mark (`#C81E32`, deep crimson).
  static const Color recording = Color(0xFFC81E32);

  /// Text and dots on [recording].
  static const Color onRecording = Color(0xFFFFFFFF);

  /// Soft recording container tint (`rgba(200,30,50,0.18)`).
  static const Color recordingSoft = Color(0x2EC81E32);

  /// The soft ring around a recording button (its resting tone: the halo
  /// breathes between 15 % and 45 % of [recording]).
  static const Color recordingHalo = Color(0x4DC81E32);

  // ---- Success quartet ----

  /// Success text and icons in light themes.
  static const Color successLight = Color(0xFF1B7236);

  /// Ink on [successLight].
  static const Color onSuccessLight = Color(0xFFFFFFFF);

  /// Success container fill in light themes.
  static const Color successContainerLight = Color(0xFFE6F4EA);

  /// Ink on [successContainerLight].
  static const Color onSuccessContainerLight = Color(0xFF0B3D1A);

  /// Success text and icons in dark themes.
  static const Color successDark = Color(0xFF6FDD8B);

  /// Ink on [successDark].
  static const Color onSuccessDark = Color(0xFF003915);

  /// Success container fill in dark themes.
  static const Color successContainerDark = Color(0xFF103A1F);

  /// Ink on [successContainerDark].
  static const Color onSuccessContainerDark = Color(0xFFB7F3C5);

  /// The success colour for [brightness].
  static Color success(Brightness brightness) => brightness == Brightness.dark ? successDark : successLight;

  /// Ink on [success] for [brightness].
  static Color onSuccess(Brightness brightness) => brightness == Brightness.dark ? onSuccessDark : onSuccessLight;

  /// The success container for [brightness].
  static Color successContainer(Brightness brightness) =>
      brightness == Brightness.dark ? successContainerDark : successContainerLight;

  /// Ink on [successContainer] for [brightness].
  static Color onSuccessContainer(Brightness brightness) =>
      brightness == Brightness.dark ? onSuccessContainerDark : onSuccessContainerLight;

  // ---- Warning quartet ----

  /// Warning text and icons in light themes.
  static const Color warningLight = Color(0xFF915600);

  /// Ink on [warningLight].
  static const Color onWarningLight = Color(0xFFFFFFFF);

  /// Warning container fill in light themes.
  static const Color warningContainerLight = Color(0xFFFFF4E5);

  /// Ink on [warningContainerLight].
  static const Color onWarningContainerLight = Color(0xFF4A2800);

  /// Warning text and icons in dark themes.
  static const Color warningDark = Color(0xFFFFB95C);

  /// Ink on [warningDark].
  static const Color onWarningDark = Color(0xFF3B2100);

  /// Warning container fill in dark themes.
  static const Color warningContainerDark = Color(0xFF3A2A0E);

  /// Ink on [warningContainerDark].
  static const Color onWarningContainerDark = Color(0xFFFFDDB8);

  /// The warning colour for [brightness].
  static Color warning(Brightness brightness) => brightness == Brightness.dark ? warningDark : warningLight;

  /// Ink on [warning] for [brightness].
  static Color onWarning(Brightness brightness) => brightness == Brightness.dark ? onWarningDark : onWarningLight;

  /// The warning / reminder bar's ground for [brightness].
  static Color warningContainer(Brightness brightness) =>
      brightness == Brightness.dark ? warningContainerDark : warningContainerLight;

  /// Ink on [warningContainer] for [brightness].
  static Color onWarningContainer(Brightness brightness) =>
      brightness == Brightness.dark ? onWarningContainerDark : onWarningContainerLight;

  // ---- Info quartet ----

  /// Info text and icons in light themes.
  static const Color infoLight = Color(0xFF235FD0);

  /// Ink on [infoLight].
  static const Color onInfoLight = Color(0xFFFFFFFF);

  /// Info container fill in light themes.
  static const Color infoContainerLight = Color(0xFFEAF1FD);

  /// Ink on [infoContainerLight].
  static const Color onInfoContainerLight = Color(0xFF12357A);

  /// Info text and icons in dark themes.
  static const Color infoDark = Color(0xFF5B93F5);

  /// Ink on [infoDark].
  static const Color onInfoDark = Color(0xFF002B6B);

  /// Info container fill in dark themes.
  static const Color infoContainerDark = Color(0xFF18294A);

  /// Ink on [infoContainerDark].
  static const Color onInfoContainerDark = Color(0xFFD6E4FF);

  /// The info colour for [brightness].
  static Color info(Brightness brightness) => brightness == Brightness.dark ? infoDark : infoLight;

  /// Ink on [info] for [brightness].
  static Color onInfo(Brightness brightness) => brightness == Brightness.dark ? onInfoDark : onInfoLight;

  /// The info container for [brightness].
  static Color infoContainer(Brightness brightness) =>
      brightness == Brightness.dark ? infoContainerDark : infoContainerLight;

  /// Ink on [infoContainer] for [brightness].
  static Color onInfoContainer(Brightness brightness) =>
      brightness == Brightness.dark ? onInfoContainerDark : onInfoContainerLight;

  // ---- Error quartet ----

  /// Error foreground in light themes.
  static const Color errorLight = Color(0xFFC62828);

  /// Ink on [errorLight].
  static const Color onErrorLight = Color(0xFFFFFFFF);

  /// Error container fill in light themes.
  static const Color errorContainerLight = Color(0xFFFDECEC);

  /// Ink on [errorContainerLight].
  static const Color onErrorContainerLight = Color(0xFF7A1313);

  /// Error foreground in dark themes (high-contrast pair with [onErrorDark]).
  static const Color errorDark = Color(0xFFFF6B57);

  /// Ink on [errorDark] (high contrast against [errorDark]).
  static const Color onErrorDark = Color(0xFF2A0604);

  /// Error container fill in dark themes.
  static const Color errorContainerDark = Color(0xFF4A1410);

  /// Ink on [errorContainerDark].
  static const Color onErrorContainerDark = Color(0xFFFFDAD6);

  /// The error colour for [brightness].
  static Color error(Brightness brightness) => brightness == Brightness.dark ? errorDark : errorLight;

  /// Ink on [error] for [brightness].
  static Color onError(Brightness brightness) => brightness == Brightness.dark ? onErrorDark : onErrorLight;

  /// The error container for [brightness].
  static Color errorContainer(Brightness brightness) =>
      brightness == Brightness.dark ? errorContainerDark : errorContainerLight;

  /// Ink on [errorContainer] for [brightness].
  static Color onErrorContainer(Brightness brightness) =>
      brightness == Brightness.dark ? onErrorContainerDark : onErrorContainerLight;

  // ---- Warm container (compatibility aliases unified onto warning) ----

  /// A warm container next to the theme's primary container, light themes.
  static const Color warmContainerLight = Color(0xFFFFDDB8);

  /// Text and icons on [warmContainerLight].
  static const Color onWarmContainerLight = onWarningContainerLight;

  /// The warm container in dark themes.
  static const Color warmContainerDark = Color(0xFF5C3A12);

  /// Text and icons on [warmContainerDark].
  static const Color onWarmContainerDark = onWarningContainerDark;

  /// The warm container for [brightness].
  static Color warmContainer(Brightness brightness) =>
      brightness == Brightness.dark ? warmContainerDark : warmContainerLight;

  /// Text and icons on [warmContainer] for [brightness].
  static Color onWarmContainer(Brightness brightness) =>
      brightness == Brightness.dark ? onWarmContainerDark : onWarmContainerLight;

  // ---- Recording note ----

  /// The soft ground of a "recording" note in light themes.
  static const Color recordingNoteLight = Color(0xFFFCEEEE);

  /// Ink on [recordingNoteLight].
  static const Color onRecordingNoteLight = onErrorContainerLight;

  /// [recordingNoteLight] in dark themes.
  static const Color recordingNoteDark = Color(0xFF3A1A18);

  /// Ink on [recordingNoteDark].
  static const Color onRecordingNoteDark = onErrorContainerDark;

  /// The recording note's ground for [brightness].
  static Color recordingNote(Brightness brightness) =>
      brightness == Brightness.dark ? recordingNoteDark : recordingNoteLight;

  /// Ink on [recordingNote] for [brightness].
  static Color onRecordingNote(Brightness brightness) =>
      brightness == Brightness.dark ? onRecordingNoteDark : onRecordingNoteLight;
}

/// The desktop title bar's fixed colours: its close button turns Windows' red
/// under the pointer on Windows.
abstract final class WindowButtonColors {
  /// The close button under the pointer (`#E81123`, as Windows draws it).
  static const Color closeHover = Color(0xFFE81123);

  /// The close icon on [closeHover].
  static const Color onCloseHover = Color(0xFFFFFFFF);
}

/// Text on a colour the platform chose (super chat cards, a viewer's
/// danmaku colour, swatches): dark ink on light colours, white on dark ones.
///
/// Standardized on WCAG relative-luminance contrast ([contrastOn]).
abstract final class InkOnColor {
  /// Opaque dark ink (`#18181A`).
  static const Color ink = Color(0xFF18181A);

  /// Secondary dark ink (62 %).
  static const Color inkMuted = Color(0x9E18181A);

  /// Light text (`#FFFFFF`).
  static const Color light = Color(0xFFFFFFFF);

  /// Secondary light ink (80 %).
  static const Color lightMuted = Color(0xCCFFFFFF);

  /// Compatibility alias for [ink].
  static const Color dark = ink;

  /// Compatibility alias for [inkMuted].
  static const Color darkMuted = inkMuted;

  /// Whether dark [ink] has the higher contrast on [background] (WCAG ratios).
  static bool darkInkOn(Color background) {
    final luminance = background.withValues(alpha: 1).computeLuminance();
    final darkRatio = (luminance + 0.05) / (ink.computeLuminance() + 0.05);
    final lightRatio = 1.05 / (luminance + 0.05);
    return darkRatio >= lightRatio;
  }

  /// [ink] or [light], whichever achieves higher WCAG contrast on [background].
  static Color contrastOn(Color background) => darkInkOn(background) ? ink : light;

  /// The secondary form of [contrastOn].
  static Color contrastMutedOn(Color background) => darkInkOn(background) ? inkMuted : lightMuted;

  /// Compatibility alias delegating to WCAG [contrastOn].
  static Color on(Color background) => contrastOn(background);
}

/// The surfaces of the OLED pure-black dark theme (`#000000` canvas, crisp
/// `#0E0E10` / `#161618` / `#1E1E21` tiers and `#2C2C30` / `#3E3E44` hairlines).
abstract final class LivePureBlack {
  /// L0 pages (`surface`).
  static const Color surface = Color(0xFF000000);

  /// L1 cards and settings groups (`surfaceContainerLow`).
  static const Color containerLow = Color(0xFF0E0E10);

  /// L2 recessed inputs and chips (`surfaceContainer`).
  static const Color container = Color(0xFF161618);

  /// L3 dialogs, drawers, search fields (`surfaceContainerHigh`).
  static const Color containerHigh = Color(0xFF1E1E21);

  /// Elevated popovers (`surfaceContainerHighest`).
  static const Color containerHighest = Color(0xFF26262A);

  /// Subtle 1 px hairline border in OLED Pure Black mode (`#2C2C30`).
  static const Color borderSubtle = Color(0xFF2C2C30);

  /// Stronger 1 px hairline border in OLED Pure Black mode (`#3E3E44`).
  static const Color borderStrong = Color(0xFF3E3E44);

  /// Returns [scheme] (a dark scheme) with OLED Pure Black surfaces and borders.
  static ColorScheme apply(ColorScheme scheme) => scheme.copyWith(
    surface: surface,
    surfaceDim: surface,
    surfaceBright: containerHighest,
    surfaceContainerLowest: containerLow,
    surfaceContainerLow: containerLow,
    surfaceContainer: container,
    surfaceContainerHigh: containerHigh,
    surfaceContainerHighest: containerHighest,
    onSurface: const Color(0xFFF2F4F8),
    onSurfaceVariant: const Color(0xFFA6B0C3),
    outline: borderStrong,
    outlineVariant: borderSubtle,
  );
}

/// The colour swatches of the colour picker and danmaku palettes.
abstract final class LivePalettes {
  /// The colours offered for danmaku.
  static const List<Color> danmaku = [
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFFFE0302),
    Color(0xFFFF7204),
    Color(0xFFFFAA02),
    Color(0xFFFFD302),
    Color(0xFF00CD00),
    Color(0xFF00A2FF),
    Color(0xFF4266BE),
    Color(0xFFCC0273),
  ];

  /// The outline of a flying danmaku.
  static const Color danmakuStroke = Color(0xFF000000);

  /// A platform gift flying over the video (shared gold with [OnVideoColors.active]).
  static const Color danmakuGift = OnVideoColors.active;

  /// Recommended theme seed colours, starting with PureLive Brand Blue.
  static const List<(String name, Color color)> recommended = [
    ('Brand', Color(0xFF2E6FE0)),
    ('Crimson', Color.fromARGB(255, 220, 20, 60)),
    ('Orange', Color(0xFFFF9800)),
    ('Chrome', Color.fromARGB(255, 230, 184, 0)),
    ('Grass', Color(0xFF8BC34A)),
    ('Teal', Color(0xFF009688)),
    ('SeaFoam', Color.fromARGB(255, 112, 193, 207)),
    ('Ice', Color.fromARGB(255, 115, 155, 208)),
    ('Blue', Color(0xFF2196F3)),
    ('Indigo', Color(0xFF3F51B5)),
    ('Violet', Color(0xFF673AB7)),
    ('Primary', Color(0xFF6200EE)),
    ('Orchid', Color.fromARGB(255, 218, 112, 214)),
    ('Variant', Color(0xFF3700B3)),
    ('Secondary', Color(0xFF03DAC6)),
  ];

  /// Material's primary colours and grey.
  static final List<ColorSwatch<int>> primaries = [...Colors.primaries, Colors.grey];

  /// Material's accent colours.
  static const List<ColorSwatch<int>> accents = Colors.accents;

  /// Ten perceptual HSL lightness shades of [color], light to dark, with
  /// [color] itself at index 5.
  static List<Color> shadesOf(Color color) {
    final hsl = HSLColor.fromColor(color);
    final baseL = hsl.lightness;
    final lightSteps = [
      for (final f in const [0.85, 0.70, 0.52, 0.34, 0.16])
        hsl.withLightness((baseL + (1 - baseL) * f).clamp(0.0, 1.0)).toColor(),
    ];
    final darkSteps = [
      for (final f in const [0.16, 0.32, 0.48, 0.64]) hsl.withLightness((baseL * (1 - f)).clamp(0.0, 1.0)).toColor(),
    ];
    return [...lightSteps, color, ...darkSteps];
  }

  /// The shades of a Material [swatch], light to dark.
  static List<Color> swatchShades(ColorSwatch<int> swatch) {
    final keys = swatch[50] == null
        ? const [100, 200, 400, 700]
        : const [50, 100, 200, 300, 400, 500, 600, 700, 800, 900];
    return [for (final key in keys) ?swatch[key]];
  }
}

/// Compatibility alias for TV focus colour, unified onto [TvColors.focusRing]
/// (`#F1F3F9`).
abstract final class LiveTvColors {
  /// The near-white frame of the focused item (`#F1F3F9`, unified with [TvColors.focusRing]).
  static const Color focusFrame = TvColors.focusRing;
}

/// Text helpers of the design system.
extension LiveTextStyleX on TextStyle {
  /// Digits of equal width, so counts and clocks do not jump as they change.
  TextStyle get tabular => copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// The regular weight (400); PureLive v6.0 uses strictly 400 and 600.
  TextStyle get regular => copyWith(fontWeight: FontWeight.w400);

  /// The emphasis weight (600); PureLive v6.0 uses strictly 400 and 600.
  TextStyle get emphasis => copyWith(fontWeight: FontWeight.w600);
}
