import 'package:flutter/widgets.dart';

/// Shared 16:9 room cover layout for feed cards across host and studio.
///
/// Handles real cover image rendering with fallback, optional offline dimming,
/// a subtle bottom legibility scrim, non-overlapping top left/right badge safe
/// zones, and a bottom status badge safe zone.
class FeedCover64 extends StatelessWidget {
  const FeedCover64({
    super.key,
    required this.fallback,
    this.image,
    this.cover,
    this.aspectRatio = 16 / 9,
    this.dimColor,
    this.showBottomScrim = true,
    this.inset = 6,
    this.badgeGap = 4,
    this.topLeading,
    this.topLeadingAccessory,
    this.topTrailing,
    this.bottomLeading,
    this.bottomTrailing,
  });

  final Widget fallback;
  final ImageProvider? image;
  final Widget? cover;
  final double aspectRatio;
  final Color? dimColor;
  final bool showBottomScrim;
  final double inset;
  final double badgeGap;
  final Widget? topLeading;
  final Widget? topLeadingAccessory;
  final Widget? topTrailing;
  final Widget? bottomLeading;
  final Widget? bottomTrailing;

  @override
  Widget build(BuildContext context) {
    final hasTopLeading = topLeading != null || topLeadingAccessory != null;
    final hasTop = hasTopLeading || topTrailing != null;
    final hasBottom = bottomLeading != null || bottomTrailing != null;

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: Stack(
        fit: StackFit.expand,
        children: [
          cover ??
              (image == null
                  ? fallback
                  : Image(
                      image: image!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => fallback,
                    )),
          if (dimColor != null)
            IgnorePointer(child: ColoredBox(color: dimColor!)),
          if (showBottomScrim)
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.55, 1.0],
                    colors: [Color(0x00000000), Color(0x66000000)],
                  ),
                ),
              ),
            ),
          if (hasTop)
            Positioned(
              left: inset,
              top: inset,
              right: inset,
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        if (topLeading != null) Flexible(child: topLeading!),
                        if (topLeadingAccessory != null)
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                              start: topLeading != null ? badgeGap : 0,
                            ),
                            child: topLeadingAccessory!,
                          ),
                      ],
                    ),
                  ),
                  if (topTrailing != null) ...[
                    if (hasTopLeading) SizedBox(width: badgeGap),
                    topTrailing!,
                  ],
                ],
              ),
            ),
          if (hasBottom)
            Positioned(
              left: inset,
              right: inset,
              bottom: inset,
              child: bottomLeading == null
                  ? Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: bottomTrailing!,
                    )
                  : bottomTrailing == null
                      ? Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: bottomLeading!,
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: bottomLeading!,
                              ),
                            ),
                            SizedBox(width: badgeGap),
                            Flexible(child: bottomTrailing!),
                          ],
                        ),
            ),
        ],
      ),
    );
  }
}
