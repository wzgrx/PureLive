import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// The logos of the live platforms (3.x `Sites.logoForId`, artwork from
/// liuchuancong/pure_live), stored in this package as
/// `assets/platforms/<platform id>.png`.
abstract final class PlatformLogos {
  /// The package that holds the images (for [Image.asset]'s `package`).
  static const String package = 'live_ui';

  /// Platforms with a logo of their own: the 33 platforms of 3.x, Kick and
  /// IPTV.
  static const Set<String> ids = {
    'bilibili',
    'douyu',
    'huya',
    'douyin',
    'kuaishou',
    'cc',
    'iptv',
    'twitch',
    'soop',
    'yy',
    'acfun',
    'picarto',
    'twitcasting',
    'missevan',
    'inke',
    'kilakila',
    'xiaohongshu',
    'niconico',
    'weibo',
    'showroom',
    'chzzk',
    'kick',
    'pandalive',
    'fc2live',
    'steambroadcast',
    'jdlive',
    'kugoulive',
    'baidulive',
    'looklive',
    '17live',
    'sixroom',
    'youtube',
    'bigo',
    'liveme',
    'tiktok',
  };

  /// The app logo, shown for any other id.
  static const String fallback = 'assets/platforms/app.png';

  /// Each platform's colour, ARGB: the one place the app takes a platform's
  /// colour from (the local interaction's platform packs, a precious gift's
  /// name in the chat list).
  static const Map<String, int> colors = {
    'bilibili': 0xFFFB7299,
    'douyu': 0xFFFF6A00,
    'huya': 0xFFFF9800,
    'douyin': 0xFFFE2C55,
    'kuaishou': 0xFFFF4906,
    'cc': 0xFF1E7DFD,
    'twitch': 0xFF9146FF,
    'soop': 0xFF0675E8,
    'yy': 0xFFFFD800,
    'acfun': 0xFFFD4C5D,
    'picarto': 0xFF34A674,
    'twitcasting': 0xFF1E9FEA,
    'missevan': 0xFFF38AAE,
    'inke': 0xFF00D8C9,
    'kilakila': 0xFFFE696A,
    'xiaohongshu': 0xFFFF2442,
    'niconico': 0xFF252525,
    'weibo': 0xFFFF8200,
    'showroom': 0xFFFF2B67,
    'chzzk': 0xFF00E1B4,
    'kick': 0xFF53FC18,
    'liveme': 0xFFFFD60A,
    'tiktok': 0xFFFE2C55,
    'youtube': 0xFFFF0000,
    'bigo': 0xFF00C3FE,
    'pandalive': 0xFFFE4D6A,
    'fc2live': 0xFFFE7200,
    'steambroadcast': 0xFF1B2838,
    'jdlive': 0xFFE1251B,
    'kugoulive': 0xFF0063FE,
    'baidulive': 0xFF2932E1,
    'sixroom': 0xFFFE0469,
    'looklive': 0xFFFF2C55,
    '17live': 0xFFFF2D55,
    'iptv': 0xFF00A2FF,
  };

  /// The colour of [platformId] (trimmed, any case), ARGB, or null for an
  /// id without a logo of its own.
  static int? colorOf(String platformId) => colors[platformId.trim().toLowerCase()];

  /// Surface-safe accent colour for [platformId] in [brightness], clamping
  /// near-black brands up on dark surfaces and neon-bright brands down on
  /// light surfaces so text and pills remain legible.
  static Color? accentFor(String platformId, Brightness brightness) {
    final argb = colorOf(platformId);
    if (argb == null) return null;
    final hsl = HSLColor.fromColor(Color(argb));
    if (brightness == Brightness.dark) {
      var l = hsl.lightness.clamp(0.60, 0.78);
      var out = hsl.withLightness(l).toColor();
      while (out.computeLuminance() < 0.30 && l < 0.90) {
        l = (l + 0.04).clamp(0.0, 0.90);
        out = hsl.withLightness(l).toColor();
      }
      return out;
    }
    var l = hsl.lightness.clamp(0.22, 0.42);
    var out = hsl.withLightness(l).toColor();
    while (out.computeLuminance() > 0.30 && l > 0.14) {
      l = (l - 0.04).clamp(0.14, 1.0);
      out = hsl.withLightness(l).toColor();
    }
    return out;
  }

  /// The asset of [platformId] (trimmed, any case) inside [package].
  static String assetFor(String platformId) {
    final id = platformId.trim().toLowerCase();
    return ids.contains(id) ? 'assets/platforms/$id.png' : fallback;
  }
}

/// Platform logo rendered with a subtle neutral backing plate, DPR-scaled
/// `cacheWidth`, medium filter quality, and fallback handling so dark and neon
/// brand marks stay crisp across Light Paper, Dark Theater, and OLED modes.
class PlatformLogo extends StatelessWidget {
  /// The logo of [platformId] at [size] × [size].
  const new(this.platformId, {this.size = 28, this.framed = true, this.semanticLabel, super.key});

  /// Platform id (`douyu`).
  final String platformId;

  /// Width and height.
  final double size;

  /// Draws a subtle neutral rounded backing plate behind the logo to protect
  /// contrast on dark/OLED and light surfaces.
  final bool framed;

  /// Optional accessibility label for screen readers.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final decodeSide = size.isFinite && size > 0 ? (size * dpr).round().clamp(16, 256) : null;
    final asset = PlatformLogos.assetFor(platformId);
    final image = Image.asset(
      asset,
      package: PlatformLogos.package,
      width: size,
      height: size,
      cacheWidth: decodeSide,
      errorBuilder: (context, error, stackTrace) => Image.asset(
        PlatformLogos.fallback,
        package: PlatformLogos.package,
        width: size,
        height: size,
        cacheWidth: decodeSide,
      ),
    );

    Widget result = image;
    if (framed) {
      final theme = Theme.of(context);
      final tokens = LiveColorTokens.fromTheme(theme);
      final isDark = theme.brightness == Brightness.dark;
      final radius = (size * 0.22).clamp(3.0, 8.0);
      final inset = size >= 20 ? 1.5 : (size >= 16 ? 1.0 : 0.5);
      final plateColor = isDark ? const Color(0x1FFFFFFF) : tokens.surface;
      result = DecoratedBox(
        decoration: BoxDecoration(
          color: plateColor,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: tokens.borderSubtle, width: 0.75),
        ),
        child: Padding(
          padding: EdgeInsets.all(inset),
          child: ClipRRect(borderRadius: BorderRadius.circular((radius - inset).clamp(2.0, 7.0)), child: image),
        ),
      );
    }

    return Semantics(
      label: semanticLabel,
      image: semanticLabel != null,
      excludeSemantics: semanticLabel == null,
      child: SizedBox.square(dimension: size, child: result),
    );
  }
}
