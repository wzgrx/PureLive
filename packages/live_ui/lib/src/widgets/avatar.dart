import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:live_ui/src/widgets/network_image.dart';
import 'package:material_ui/material_ui.dart';

/// A round avatar: decodes the network picture at its shown size, shows a
/// neutral placeholder while loading, and falls back to the first letter of
/// [fallbackName] (clamped with [TextScaler.noScaling] so large system font
/// scales never overflow small avatar discs) or a person icon.
///
/// With [onTap] it becomes a button with subtle hover/press darkening,
/// [FocusRing] keyboard framing, and optional [tooltip].
class CommonAvatar extends StatelessWidget {
  /// Creates the avatar.
  const new({
    required this.avatarUrl,
    this.dense = false,
    this.radius,
    this.fallbackName,
    this.onTap,
    this.tooltip,
    super.key,
  });

  /// Picture address (already normalised by the app); null or empty shows
  /// the letter.
  final String? avatarUrl;

  /// The smaller size (radius 17 instead of 20).
  final bool dense;

  /// Radius; overrides [dense].
  final double? radius;

  /// Name whose first letter stands in for the picture.
  final String? fallbackName;

  /// Makes the avatar a button.
  final VoidCallback? onTap;

  /// The button's name (hover, screen readers).
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final r = radius ?? (dense ? 17.0 : 20.0);
    final size = r * 2;
    final url = avatarUrl?.trim() ?? '';
    final scheme = Theme.of(context).colorScheme;
    final rimColor = scheme.outlineVariant.withValues(alpha: 0.35);

    Widget fallback(BuildContext context) {
      final name = fallbackName?.trim() ?? '';
      return Container(
        key: const ValueKey('avatar-fallback'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.secondaryContainer,
          border: Border.all(color: rimColor, width: 0.75),
        ),
        child: name.isEmpty
            ? Icon(AppIcons.avatarPlaceholder, size: size * 0.6, color: scheme.onSecondaryContainer)
            : Text(
                name.characters.first.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: size * 0.42,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSecondaryContainer,
                ),
              ),
      );
    }

    var avatar = url.isEmpty
        ? fallback(context)
        : SizedBox(
            width: size,
            height: size,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: rimColor, width: 0.75),
              ),
              child: ClipOval(
                child: LiveNetworkImage(
                  url: url,
                  memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(48, 256),
                  placeholder: (context) =>
                      ColoredBox(key: const ValueKey('avatar-loading'), color: scheme.surfaceContainer),
                  error: fallback,
                ),
              ),
            ),
          );
    final tap = onTap;
    if (tap == null) return avatar;
    avatar = SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          avatar,
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: tap,
                customBorder: const CircleBorder(),
                splashFactory: NoSplash.splashFactory,
                hoverColor: Colors.black.withValues(alpha: 0.10),
                highlightColor: Colors.black.withValues(alpha: 0.18),
                focusColor: Colors.transparent,
              ),
            ),
          ),
        ],
      ),
    );
    avatar = FocusRing(borderRadius: BorderRadius.circular(r), child: avatar);
    final name = tooltip;
    return name == null ? avatar : Tooltip(message: name, child: avatar);
  }
}
