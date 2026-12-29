import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../tokens/surface_scale.dart';
import 'interaction_64.dart';
import 'tokens_64.dart';

/// Active rendering tier resolved by [LiquidGlassSurface64].
enum LiquidGlassRenderTier64 {
  /// Impeller GLSL edge-refraction + chromatic dispersion shader filter.
  shader,

  /// Standard cached Gaussian [ui.ImageFilter.blur] backdrop fallback.
  blur,

  /// Zero-blur optical static glass (dual-stop tint + dual 45-degree specular rim).
  frostedStatic,

  /// High-contrast or explicit opaque solid surface.
  solid,
}

/// Tiered Apple/Linear Liquid Glass surface with Impeller GLSL refraction and
/// safe 6-platform fallback.
///
/// Rendering ladder:
/// 1. Impeller GLSL (`ui.ImageFilter.shader(..., filterQuality: FilterQuality.medium)`)
///    when `isShaderFilterSupported && materiality == liquidGlass && !highContrast &&
///    !floatingPlayer && !movingWallpaper && !overVideo && !reducedMotion &&
///    tickerEnabled && routeResting && allowLiveBackdrop`.
/// 2. Cached `ui.ImageFilter.blur` fallback on Skia/Windows/Linux/Web/older Android
///    when live backdrop is permitted.
/// 3. Static Frosted (zero blur cost + dual-stop optical tint + dual 45-degree
///    specular rim highlight border). Always enforced when `overVideo || floatingPlayer`.
/// 4. Solid Contrast when `solidContrast`, `highContrast`, or `!enabled`.
class LiquidGlassSurface64 extends StatefulWidget {
  const LiquidGlassSurface64({
    super.key,
    required this.child,
    this.borderRadius = 24.0,
    this.useSquircle = true,
    this.strength = 0.14,
    this.aberration = 0.55,
    this.blurSigma = 12.0,
    this.frost = 0.5,
    this.enabled = true,
    this.allowLiveBackdrop = true,
    this.overVideo = false,
    this.floatingPlayer = false,
    this.movingWallpaper = false,
    this.tintColor,
    this.borderColor,
    this.shadows,
  });

  final Widget child;
  final double borderRadius;
  final bool useSquircle;
  final double strength;
  final double aberration;
  final double blurSigma;
  final double frost;
  final bool enabled;
  final bool allowLiveBackdrop;
  final bool overVideo;
  final bool floatingPlayer;
  final bool movingWallpaper;
  final Color? tintColor;
  final Color? borderColor;
  final List<BoxShadow>? shadows;

  static const String _packageShaderAsset =
      'packages/purelive_astra_ui/shaders/liquid_glass_64.frag';
  static const String _localShaderAsset = 'shaders/liquid_glass_64.frag';

  static ui.FragmentProgram? _cachedProgram;
  static Future<ui.FragmentProgram?>? _loadingProgram;
  static bool _loadFailed = false;

  /// Preloads and caches the compiled GLSL program once per process.
  static Future<ui.FragmentProgram?> prewarm() {
    if (_cachedProgram != null) return Future.value(_cachedProgram);
    if (_loadFailed) return Future.value(null);
    return _loadingProgram ??= _loadProgramOnce();
  }

  static Future<ui.FragmentProgram?> _loadProgramOnce() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(_packageShaderAsset);
      _cachedProgram = program;
      return program;
    } catch (_) {
      try {
        final program = await ui.FragmentProgram.fromAsset(_localShaderAsset);
        _cachedProgram = program;
        return program;
      } catch (_) {
        _loadFailed = true;
        return null;
      }
    } finally {
      _loadingProgram = null;
    }
  }

  /// Pure deterministic tier resolver shared by runtime and unit tests.
  static LiquidGlassRenderTier64 resolveTier({
    required bool enabled,
    required MaterialityTier64 materiality,
    required bool highContrast,
    required bool floatingPlayer,
    required bool movingWallpaper,
    required bool overVideo,
    required bool reducedMotion,
    required bool tickerEnabled,
    required bool routeResting,
    required bool allowLiveBackdrop,
    required bool shaderFilterSupported,
    required bool shaderReady,
  }) {
    if (!enabled ||
        highContrast ||
        materiality == MaterialityTier64.solidContrast) {
      return LiquidGlassRenderTier64.solid;
    }
    // Over live video or floating PiP player: ALWAYS static/opaque fill, NEVER live blur or shader.
    if (overVideo || floatingPlayer) {
      return LiquidGlassRenderTier64.frostedStatic;
    }
    if (materiality == MaterialityTier64.frostedStatic ||
        movingWallpaper ||
        reducedMotion ||
        !tickerEnabled ||
        !routeResting ||
        !allowLiveBackdrop) {
      return LiquidGlassRenderTier64.frostedStatic;
    }
    if (shaderFilterSupported && shaderReady) {
      return LiquidGlassRenderTier64.shader;
    }
    return LiquidGlassRenderTier64.blur;
  }

  @override
  State<LiquidGlassSurface64> createState() => _LiquidGlassSurface64State();
}

class _LiquidGlassSurface64State extends State<LiquidGlassSurface64> {
  Animation<double>? _secondary;
  bool _routeResting = true;
  bool _tickerEnabled = true;

  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.ImageFilter? _shaderFilter;
  double? _shaderDpr;
  double? _shaderRadius;
  double? _shaderStrength;
  double? _shaderAberration;

  late ui.ImageFilter _blurFilter = ui.ImageFilter.blur(
    sigmaX: widget.blurSigma,
    sigmaY: widget.blurSigma,
  );

  @override
  void initState() {
    super.initState();
    _program = LiquidGlassSurface64._cachedProgram;
    if (_program == null &&
        !LiquidGlassSurface64._loadFailed &&
        ui.ImageFilter.isShaderFilterSupported) {
      unawaited(_ensureProgram());
    }
  }

  Future<void> _ensureProgram() async {
    final program = await LiquidGlassSurface64.prewarm();
    if (!mounted || program == null) return;
    if (!identical(_program, program)) {
      setState(() => _program = program);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _tickerEnabled =
        TickerMode.valuesOf(context).enabled && (route?.isCurrent ?? true);
    final next = route?.secondaryAnimation;
    if (!identical(_secondary, next)) {
      _secondary?.removeStatusListener(_onRouteStatus);
      _secondary = next;
      next?.addStatusListener(_onRouteStatus);
    }
    _routeResting = next?.isDismissed ?? true;
  }

  @override
  void didUpdateWidget(covariant LiquidGlassSurface64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blurSigma != widget.blurSigma) {
      _blurFilter = ui.ImageFilter.blur(
        sigmaX: widget.blurSigma,
        sigmaY: widget.blurSigma,
      );
    }
    if (_program == null &&
        !LiquidGlassSurface64._loadFailed &&
        ui.ImageFilter.isShaderFilterSupported) {
      unawaited(_ensureProgram());
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    final resting = status == AnimationStatus.dismissed;
    if (resting == _routeResting) return;
    if (_tickerEnabled && widget.enabled) {
      setState(() => _routeResting = resting);
    } else {
      _routeResting = resting;
    }
  }

  ui.ImageFilter _obtainShaderFilter(double dpr) {
    final program = _program!;
    final radiusPx = widget.borderRadius * dpr;
    final strength = widget.strength.clamp(0.0, 0.25);
    final aberration = widget.aberration.clamp(0.0, 1.0);
    if (_shaderFilter != null &&
        _shaderDpr == dpr &&
        _shaderRadius == radiusPx &&
        _shaderStrength == strength &&
        _shaderAberration == aberration) {
      return _shaderFilter!;
    }
    final shader = _shader ??= program.fragmentShader();
    // u_size (0, 1) is populated by Impeller with the bound texture dimensions;
    // initialize non-zero defaults as a defensive guard.
    shader
      ..setFloat(0, 1.0)
      ..setFloat(1, 1.0)
      ..setFloat(2, radiusPx)
      ..setFloat(3, strength)
      ..setFloat(4, aberration);
    _shaderDpr = dpr;
    _shaderRadius = radiusPx;
    _shaderStrength = strength;
    _shaderAberration = aberration;
    return _shaderFilter = ui.ImageFilter.shader(
      shader,
      filterQuality: FilterQuality.medium,
    );
  }

  @override
  void dispose() {
    _secondary?.removeStatusListener(_onRouteStatus);
    _shader?.dispose();
    _shader = null;
    _shaderFilter = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final cfg = InteractionConfig64.of(context);
    final highContrast = MediaQuery.highContrastOf(context) || tokens.highContrast;
    final reducedMotion =
        MediaQuery.disableAnimationsOf(context) || cfg.reducedMotion;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final materiality = cfg.materiality;

    final tier = LiquidGlassSurface64.resolveTier(
      enabled: widget.enabled,
      materiality: materiality,
      highContrast: highContrast,
      floatingPlayer: widget.floatingPlayer,
      movingWallpaper: widget.movingWallpaper,
      overVideo: widget.overVideo,
      reducedMotion: reducedMotion,
      tickerEnabled: _tickerEnabled,
      routeResting: _routeResting,
      allowLiveBackdrop: widget.allowLiveBackdrop,
      shaderFilterSupported: ui.ImageFilter.isShaderFilterSupported,
      shaderReady: _program != null,
    );

    final OutlinedBorder shape = widget.useSquircle
        ? SurfaceScale64.squircle(widget.borderRadius)
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(widget.borderRadius),
          );

    final effectiveBorder = widget.borderColor ?? tokens.glassBorder;
    final effectiveShadows =
        tier == LiquidGlassRenderTier64.solid || highContrast
            ? const <BoxShadow>[]
            : (widget.shadows ?? tokens.softShadows);

    final bool liveBackdrop = tier == LiquidGlassRenderTier64.shader ||
        tier == LiquidGlassRenderTier64.blur;

    final ui.ImageFilter activeFilter = tier == LiquidGlassRenderTier64.shader
        ? _obtainShaderFilter(dpr)
        : _blurFilter;

    // Dual-stop optical fill: opaque/high-alpha over video & solid mode;
    // luminous gradient wash on frostedStatic / blur / shader tiers.
    final Color baseTone = widget.tintColor ?? tokens.navCapsuleFill;
    final bool opaqueVideoGuard = widget.overVideo || widget.floatingPlayer;
    final Decoration surfaceDecoration;
    if (tier == LiquidGlassRenderTier64.solid) {
      surfaceDecoration = ShapeDecoration(
        color: baseTone.withValues(alpha: 1.0),
        shape: shape.copyWith(
          side: BorderSide(
            color: effectiveBorder,
            width: tokens.borderWidth,
          ),
        ),
      );
    } else {
      final frostClamped = widget.frost.clamp(0.0, 1.0);
      final double topAlpha;
      final double bottomAlpha;
      if (opaqueVideoGuard) {
        topAlpha = 0.96;
        bottomAlpha = 0.98;
      } else if (liveBackdrop) {
        topAlpha = tokens.isDark
            ? (0.58 + 0.24 * frostClamped)
            : (0.66 + 0.22 * frostClamped);
        bottomAlpha = tokens.isDark
            ? (0.68 + 0.22 * frostClamped)
            : (0.76 + 0.18 * frostClamped);
      } else {
        // Static frosted: rich dual-stop optical surface with zero blur cost.
        topAlpha = tokens.isDark ? 0.94 : 0.97;
        bottomAlpha = tokens.isDark ? 0.98 : 0.99;
      }
      final topStop = Color.alphaBlend(
        Colors.white.withValues(alpha: tokens.isDark ? 0.055 : 0.45),
        baseTone.withValues(alpha: topAlpha),
      );
      final bottomStop = baseTone.withValues(alpha: bottomAlpha);
      surfaceDecoration = ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topStop, bottomStop],
        ),
        shape: shape,
      );
    }

    Widget surface = DecoratedBox(
      decoration: surfaceDecoration,
      child: widget.child,
    );

    if (tier != LiquidGlassRenderTier64.solid) {
      surface = CustomPaint(
        foregroundPainter: _SpecularRimPainter(
          shape: shape,
          isDark: tokens.isDark,
          isOled: tokens.isOled,
          hairlineColor: effectiveBorder,
          hairlineWidth: tokens.borderWidth,
          textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
        ),
        child: surface,
      );
    }

    // Keep BackdropFilter mounted with `enabled` toggled so route transitions
    // never unmount child state or lose focus.
    Widget clipped = ClipPath(
      clipper: ShapeBorderClipper(
        shape: shape,
        textDirection: Directionality.maybeOf(context),
      ),
      child: BackdropFilter(
        enabled: liveBackdrop,
        filter: activeFilter,
        child: surface,
      ),
    );

    if (effectiveShadows.isNotEmpty) {
      clipped = DecoratedBox(
        decoration: ShapeDecoration(
          shape: shape,
          shadows: effectiveShadows,
        ),
        child: clipped,
      );
    }

    return clipped;
  }
}

/// Paints a subtle hairline border plus dual 45-degree specular rim highlights
/// matching Apple/Linear Liquid Glass bevel optics with zero extra saveLayer.
class _SpecularRimPainter extends CustomPainter {
  const _SpecularRimPainter({
    required this.shape,
    required this.isDark,
    required this.isOled,
    required this.hairlineColor,
    required this.hairlineWidth,
    required this.textDirection,
  });

  final OutlinedBorder shape;
  final bool isDark;
  final bool isOled;
  final Color hairlineColor;
  final double hairlineWidth;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final outerPath = shape.getOuterPath(
      rect.deflate(hairlineWidth * 0.5),
      textDirection: textDirection,
    );

    // Base neutral optical hairline.
    final basePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = hairlineWidth
      ..color = hairlineColor.withValues(alpha: isDark ? 0.78 : 0.72);
    canvas.drawPath(outerPath, basePaint);

    // Primary 45-degree diagonal specular rim (top-left catchlight -> bottom-right bounce).
    final primaryRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.38, 0.68, 1.0],
        colors: [
          Colors.white.withValues(alpha: isDark ? (isOled ? 0.30 : 0.24) : 0.90),
          Colors.white.withValues(alpha: isDark ? 0.03 : 0.14),
          Colors.white.withValues(alpha: isDark ? 0.02 : 0.10),
          Colors.white.withValues(alpha: isDark ? (isOled ? 0.16 : 0.12) : 0.58),
        ],
      ).createShader(rect);
    canvas.drawPath(
      shape.getOuterPath(rect.deflate(0.85), textDirection: textDirection),
      primaryRim,
    );

    // Secondary top-edge inner sheen for crisp Linear/Apple bevel definition.
    final topGlint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.42],
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.16 : 0.48),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(rect);
    canvas.drawPath(
      shape.getOuterPath(rect.deflate(1.3), textDirection: textDirection),
      topGlint,
    );
  }

  @override
  bool shouldRepaint(covariant _SpecularRimPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.isDark != isDark ||
      oldDelegate.isOled != isOled ||
      oldDelegate.hairlineColor != hairlineColor ||
      oldDelegate.hairlineWidth != hairlineWidth ||
      oldDelegate.textDirection != textDirection;
}
