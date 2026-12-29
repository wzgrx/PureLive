import 'package:material_ui/material_ui.dart';

import 'media_icons.dart';

/// Local Studio samples are supplied by the preview host. The label stays
/// visible when a standalone checkout has no matching client image.
class StudioReaction extends StatelessWidget {
  const StudioReaction(this.lookup,this.name,this.fallback,{super.key,this.size=18});
  final ImageProvider? Function(String)? lookup;
  final String name,fallback;
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduced=name=='playful' && MediaQuery.disableAnimationsOf(context);
    final art=reduced?null:lookup?.call(name);
    final label=FittedBox(child:Text(fallback,style:TextStyle(fontSize:size*.8)));
    return SizedBox.square(dimension:size,child:Center(child:art==null?label:
        Image(image:art,width:size,height:size,fit:BoxFit.contain,semanticLabel:fallback,
            errorBuilder:(_,_,_)=>label)));
  }
}

/// The surrounding message provides the accessible name.
class AstraStateMark extends StatelessWidget {
  const AstraStateMark(this.icon, {super.key, this.size = 50, this.color});
  final IconData icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = switch (icon) {
      AstraIcons.emptySearch => AstraIcons.emptySearchTint,
      AstraIcons.emptyFollowing => AstraIcons.emptyFollowingTint,
      AstraIcons.offline => AstraIcons.offlineTint,
      AstraIcons.loadError => AstraIcons.loadErrorTint,
      _ => null,
    };
    if (tint == null) return CircleAvatar(radius: size / 2, child: Icon(icon));
    final ink = color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: Stack(alignment: Alignment.center, children: [
        Icon(tint, size: size, color: ink.withValues(alpha: .15)),
        Icon(icon, size: size, color: ink),
      ]),
    );
  }
}

/// Preserve platform artwork and reserve a physical pixel for the keyline.
class AstraSiteMark extends StatelessWidget {
  const AstraSiteMark(this.image, {super.key, required this.size, this.fallback});
  final ImageProvider image;
  final double size;
  final WidgetBuilder? fallback;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final edge = 1 / MediaQuery.devicePixelRatioOf(context);
    final radius = BorderRadius.circular(size * .26);
    final inset = size <= 16 ? edge : size * .05;
    return ExcludeSemantics(
      child: Container(
        width: size, height: size,
        decoration: BoxDecoration(
          color: dark ? const Color(0xff242933) : const Color(0xfff2f5f9),
          borderRadius: radius,
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(width: edge,
              color: colors.onSurface.withValues(alpha: dark ? .28 : .14)),
        ),
        padding: EdgeInsets.all(inset),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .22),
          child: Image(
            image: image, fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, _, _) => fallback?.call(context) ??
                Icon(Icons.live_tv, size: size * .8),
          ),
        ),
      ),
    );
  }
}

/// Navigation bars inherit the foreground from the host, including TV focus.
class AstraNavGlyph extends StatelessWidget {
  const AstraNavGlyph(this.icon, {super.key, this.color, this.size,this.selected=false});
  final IconData icon;
  // Moving focus does not change which destination is open.
  final bool selected;
  IconData get _mark => !selected ? icon : switch(icon) {
    AstraIcons.listen => AstraIcons.listenActive,
    AstraIcons.videoMode => AstraIcons.videoModeActive,
    AstraIcons.adjust => AstraIcons.adjustActive,
    AstraIcons.rows => AstraIcons.rowsActive,
    AstraIcons.shareScreen => AstraIcons.shareScreenActive,
    AstraIcons.dan => AstraIcons.danActive,
    AstraIcons.tune => AstraIcons.tuneActive,
    AstraIcons.pip => AstraIcons.pipActive,
    AstraIcons.rewind => AstraIcons.rewindActive,
    AstraIcons.cast => AstraIcons.castActive,
    AstraIcons.quality => AstraIcons.qualityActive,
    AstraIcons.line => AstraIcons.lineActive,
    AstraIcons.heart => AstraIcons.heartActive,
    AstraIcons.hot => AstraIcons.hotActive,
    AstraIcons.area => AstraIcons.areaActive,
    AstraIcons.grid => AstraIcons.gridActive,
    AstraIcons.record => AstraIcons.recordActive,
    AstraIcons.search => AstraIcons.searchActive,
    AstraIcons.recent => AstraIcons.recentActive,
    AstraIcons.prefs => AstraIcons.prefsActive,
    _ => icon,
  };
  final Color? color;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final glyph = _mark;
    final tint = switch (glyph) {
      AstraIcons.gridActive => AstraIcons.gridActiveTint,
      AstraIcons.recordActive => AstraIcons.recordActiveTint,
      AstraIcons.searchActive => AstraIcons.searchActiveTint,
      _ => null,
    };
    final mark = Icon(glyph, color: color, size: size);
    if (tint == null) return mark;
    final ink = color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.primary;
    return Stack(alignment: Alignment.center, children: [
      Icon(tint, size: size, color: ink.withValues(alpha: .17)),
      mark,
    ]);
  }
}
