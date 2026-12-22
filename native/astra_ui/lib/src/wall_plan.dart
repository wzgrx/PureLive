part of 'multiview.dart';

enum AuxAnchor { topRight, bottomRight, topLeft, bottomLeft, center }
enum AuxShape { rounded, square, circle }
enum LabelPlace { upperLeft, upperRight, lowerLeft, lowerRight }

double _valueIn(Object? value,double low,double high,double fallback)=>
    value is num && value.isFinite?value.toDouble().clamp(low,high).toDouble():fallback;
T _named<T extends Enum>(List<T> choices,Object? value,T fallback)=>
    choices.where((item)=>item.name==value).firstOrNull??fallback;

/// Edited on a private copy. Store appearance only, never URLs or room data.
class AuxLook {
  AuxLook();
  double size=.28,margin=8,radius=10,border=0,opacity=1;
  bool inset=true,badge=true,smallChat=true;
  bool themeBorder=true;
  int ink=0xffffffff;
  // Largest axis-aligned content box inside the rounded border. The
  // video can bleed to the clip, but text and indicators need all corners.
  double overlayInset(Size size) {
    final half=size.shortestSide/2;
    final radius=switch(shape) {
      AuxShape.square=>0.0, AuxShape.circle=>half,
      AuxShape.rounded=>math.min(half,this.radius),
    };
    final stroke=math.min(half,border);
    return math.max(stroke,radius-(radius-stroke)/math.sqrt2);
  }
  Color outline(BuildContext context)=>themeBorder?Theme.of(context).colorScheme.primary:Color(ink);
  AuxShape shape=AuxShape.rounded;
  Map<String,Object> encode()=>{
    'size':size,'margin':margin,'radius':radius,'border':border,
    'opacity':opacity,'inset':inset,'badge':badge,'smallChat':smallChat,
    'themeBorder':themeBorder,'ink':ink,'shape':shape.name,
  };
  factory AuxLook.read(Object? raw) {
    final out=AuxLook();
    if(raw is! Map) return out;
    final ink=raw['ink'];
    return out
      ..size=_valueIn(raw['size'],.1,.45,.28)
      ..margin=_valueIn(raw['margin'],0,96,8)
      ..radius=_valueIn(raw['radius'],0,96,10)
      ..border=_valueIn(raw['border'],0,8,0)
      ..opacity=_valueIn(raw['opacity'],.3,1,1)
      ..inset=raw['inset']!=false
      ..badge=raw['badge']!=false
      ..smallChat=raw['smallChat']!=false
      ..themeBorder=raw['themeBorder']==true || ink==null
      ..ink=ink is int && ink>=0 && ink<=0xffffffff?ink:0xffffffff
      ..shape=_named(AuxShape.values,raw['shape'],AuxShape.rounded);
  }
}

/// The regular and full-screen captions are edited independently. Keeping
/// labels with hidden controls and timing them out are mutually exclusive.
final class WallCaption {
  bool titles=false;
  LabelPlace place=LabelPlace.lowerLeft;
  bool _keep=false,_hide=false;

  bool get labelAtTop=>place==LabelPlace.upperLeft || place==LabelPlace.upperRight;

  bool showLabel({required bool immersive,required bool hidden,
      required bool showNames,required bool translating,required double height}) =>
      (!immersive || keepCaption) && (!autoHide || !hidden) &&
      (showNames || titles) && (!translating || height >= (immersive ? 84 : 112));

  // Match the 36px title cap plus 4px inset and the opposite 24px CC badge.
  // CaptionLayoutGeometry adds the final gap around each occupied edge.
  ({double top,double bottom}) translationInsets({required double height,
      required bool immersive,required bool hidden,required bool showNames}) {
    final label=showLabel(immersive:immersive,hidden:hidden,showNames:showNames,
        translating:true,height:height)?40.0:0.0;
    final badges=immersive?0.0:28.0;
    return labelAtTop?(top:label,bottom:badges):(top:badges,bottom:label);
  }

  CaptionLayoutGeometry translationGeometry({required Size size,required EdgeInsets insets,
      required bool immersive,required bool hidden,required bool showNames}) {
    final safe=translationInsets(height:size.height-insets.vertical,immersive:immersive,
        hidden:hidden,showNames:showNames);
    final rect=Offset.zero & size;
    return CaptionLayoutGeometry(
      viewport:rect,videoContent:rect,systemInsets:insets,
      topControls:safe.top==0 ? null : Rect.fromLTWH(0,0,size.width,insets.top+safe.top),
      bottomControls:safe.bottom==0 ? null : Rect.fromLTRB(
          0,math.max(0.0,size.height-insets.bottom-safe.bottom),size.width,size.height),
    );
  }

  bool get keepCaption=>_keep;
  set keepCaption(bool value) {
    _keep=value;
    if (value) _hide=false;
  }
  bool get autoHide=>_hide;
  set autoHide(bool value) {
    _hide=value;
    if (value) _keep=false;
  }

  Map<String,Object> encode()=>{
    'titles':titles,'place':place.name,'keepCaption':keepCaption,'autoHide':autoHide,
  };

  void _read(Object? raw,{WallCaption? fallback}) {
    final data=raw is Map?raw:const {};
    final show=data['titles'],keep=data['keepCaption'],hide=data['autoHide'];
    titles=show is bool?show:fallback?.titles??false;
    place=_named(LabelPlace.values,data['place'],fallback?.place??LabelPlace.lowerLeft);
    keepCaption=keep is bool?keep:fallback?.keepCaption??false;
    autoHide=hide is bool?hide:keep==true?false:fallback?.autoHide??false;
  }
}

class WallPlan {
  WallPlan();
  int count=3,railCount=4;
  String preset='rail';
  bool fillAvailable=false;
  bool smallCellsLowQuality=false;
  final _regular=WallCaption(),_full=WallCaption();
  WallCaption captionFor(bool full)=>full?_full:_regular;

  // The original public properties and flat storage keys remain regular mode.
  bool get titles=>_regular.titles;
  set titles(bool value)=>_regular.titles=value;
  LabelPlace get place=>_regular.place;
  set place(LabelPlace value)=>_regular.place=value;
  bool get keepCaption=>_regular.keepCaption;
  set keepCaption(bool value)=>_regular.keepCaption=value;
  AuxLook common=AuxLook();
  final overrides=<int,AuxLook>{};
  final anchors=[...AuxAnchor.values];
  final order=[1,2,3,4,5];
  AuxLook look(int slot)=>overrides[slot]??common;

  void position(int slot,AuxAnchor anchor) {
    final old=anchors.indexOf(anchor);
    anchors[old]=anchors[slot-1];
    anchors[slot-1]=anchor;
    preset='custom';
  }
  void choose(String name,int limit) {
    preset=name;
    count=(switch(name){'rail'=>3,'singleCorner'=>1,'fourCorners'=>4,_=>5}).clamp(1,limit);
    anchors.setAll(0,AuxAnchor.values);
    order.setAll(0,[1,2,3,4,5]);
  }
  void raise(int slot) {
    if(order.remove(slot)) order.add(slot);
  }

  Map<String,Object> encode()=>{
    'smallCellsLowQuality':smallCellsLowQuality,
    'count':count,'railCount':railCount,'mode':preset,'common':common.encode(),
    'fillAvailable':fillAvailable,..._regular.encode(),'fullCaption':_full.encode(),
    'windows':[for(final slot in [1,2,3,4,5]) overrides[slot]?.encode()],
    'anchors':[for(final anchor in anchors) anchor.name],'order':order.toList(),
  };

  factory WallPlan.read(Object? raw){
    final plan=WallPlan();
    if(raw is! Map) return plan;
    plan.count=_valueIn(raw['count'],1,5,3).round();
    plan.railCount=_valueIn(raw['railCount'],4,9,4).round();
    plan.smallCellsLowQuality=raw['smallCellsLowQuality']==true;
    plan.fillAvailable=raw['fillAvailable']==true;
    plan._regular._read(raw);
    // Older plans applied a single appearance in both modes. Start with a
    // value copy so editing one mode never changes the other.
    plan._full._read(raw['fullCaption'],fallback:plan._regular);
    plan.common=AuxLook.read(raw['common']);
    final mode=raw['mode'];
    if(mode is String && const {'rail','fourCorners','fivePoints','singleCorner','custom'}.contains(mode)) {
      plan.preset=mode;
    }
    final windows=raw['windows'];
    if(windows is List) {
      for(final (i,value) in windows.take(5).indexed) {
        if(value is Map) plan.overrides[i+1]=AuxLook.read(value);
      }
    }
    final saved=raw['anchors'];
    if(saved is List && saved.length==5) {
      final positions=[for(final entry in saved) _named(AuxAnchor.values,entry,AuxAnchor.topRight)];
      if(positions.toSet().length==5) plan.anchors.setAll(0,positions);
    }
    final levels=raw['order'];
    if(levels is List && levels.length==5 && levels.whereType<int>().toSet().containsAll(plan.order)){
      plan.order.setAll(0,levels.cast<int>());
    }
    return plan;
  }

  /// Preview and playback use identical rectangles. Keep the outer frame
  /// separate from the decoder's fit policy for the video inside each cell.
  Map<int,Rect> frames(Size size,ViewingSelection value,{bool vertical=false}) {
    final count=value.count;
    final mode=value.layout;
    final area=Offset.zero & size;
    const aspect=16/9;
    Rect fit(Rect box,double ratio) {
      if(fillAvailable || box.isEmpty) return box;
      final width=math.min(box.width,box.height*ratio);
      return Rect.fromCenter(center:box.center,width:width,height:width/ratio);
    }
    Rect cell(Rect bounds,int cols,int rows,int index) {
      final width=bounds.width/cols,height=bounds.height/rows;
      return Rect.fromLTWH(bounds.left+index%cols*width,bounds.top+(index~/cols)*height,width,height);
    }
    if(mode==MatrixLayout.overlay) {
      final main=fit(area,aspect);
      return {0:main,for(final i in order.where((slot)=>slot<count))
        i:rectangle(main.size,i,count-1).shift(main.topLeft)};
    }
    if(mode==MatrixLayout.focus) {
      final columns=count>6?2:1;
      final rows=((count-1)/columns).ceil();
      final ratio=1+columns/rows;
      // Compare the area available to the primary video in each orientation.
      final across=fit(area,aspect*ratio),below=fit(area,aspect/ratio);
      final right=fillAvailable?size.width>=size.height:
          across.width*across.height>=below.width*below.height;
      final box=right?across:below;
      final width=right?box.width/ratio:box.width;
      final height=right?box.height:box.height/ratio;
      final primary=Rect.fromLTWH(box.left,box.top,width,height);
      final rail=Rect.fromLTRB(right?primary.right:box.left,right?box.top:primary.bottom,box.right,box.bottom);
      return {
        0:primary,
        for(int i=1;i<count;i++)
          i:cell(rail,right?columns:rows,right?rows:columns,i-1),
      };
    }
    final cols=vertical || mode==MatrixLayout.stacked || mode==MatrixLayout.vertical || count==1?1:2;
    final rows=(count/cols).ceil();
    final box=fit(area,aspect*cols/rows);
    return {for(int i=0;i<count;i++) i:cell(box,cols,rows,i)};
  }

  // The focus layout puts its rail on the right OR underneath the main
  // picture. Count alone does not tell the remote which tile is adjacent.
  int? focusNeighbour(Map<int,Rect> frames,int slot,int dx,int dy) {
    final origin=frames[slot];
    if (origin==null || origin.isEmpty) return null;
    int? best;
    var distance=double.infinity;
    for (final entry in frames.entries) {
      final box=entry.value;
      if (entry.key==slot || box.isEmpty) continue;
      const gap=.001;
      if (dx!=0) {
        if (dx>0?box.left<origin.right-gap:box.right>origin.left+gap) continue;
        if (box.top>=origin.bottom-gap || box.bottom<=origin.top+gap) continue;
      } else {
        if (dy>0?box.top<origin.bottom-gap:box.bottom>origin.top+gap) continue;
        if (box.left>=origin.right-gap || box.right<=origin.left+gap) continue;
      }
      final score=(box.center-origin.center).distanceSquared;
      if (score<distance) { distance=score; best=entry.key; }
    }
    return best;
  }

  Rect rectangle(Size bounds,int slot,int total) {
    final look=this.look(slot);
    var width=bounds.width*look.size;
    var height=bounds.height*look.size;
    if(preset=='rail') height=math.min(height,bounds.height/total);
    if(look.shape==AuxShape.circle) {
      final edge=math.min(width,height);
      width=edge;
      height=edge;
    }
    final spaceX=math.max(0.0,bounds.width-width);
    final spaceY=math.max(0.0,bounds.height-height);
    final margin=look.inset?look.margin:0.0;
    // A large saved margin must not collapse opposite corners onto the
    // same centre when the wall shrinks. Keep each corner in its own half.
    final horizontal=math.min(total>1 && preset!='rail'?
        math.max(0.0,bounds.width/2-width):spaceX/2,margin);
    final vertical=math.min(total>1?math.max(0.0,bounds.height/2-height):spaceY/2,margin);
    if(preset=='rail') {
      final step=bounds.height/total;
      final y=(slot-1)*step+(step-height)*.5;
      return Rect.fromLTWH(spaceX-horizontal,y,width,height);
    }
    final anchor=anchors[slot-1];
    final left=switch(anchor){
      AuxAnchor.topLeft || AuxAnchor.bottomLeft=>horizontal,
      AuxAnchor.center=>spaceX/2,
      _=>spaceX-horizontal,
    };
    final top=switch(anchor){
      AuxAnchor.topLeft || AuxAnchor.topRight=>vertical,
      AuxAnchor.center=>spaceY/2,
      _=>spaceY-vertical,
    };
    return Rect.fromLTWH(left,top,width,height);
  }

  BorderRadius corners(int slot)=>BorderRadius.circular(switch(look(slot).shape){
    AuxShape.square=>0.0,AuxShape.circle=>10000.0,AuxShape.rounded=>look(slot).radius,
  });
}
