import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// The host resolves aliases once per preference change. Individual rows never
/// read storage or own a separate timer.
class AstraActivityStyle extends InheritedWidget {
  const AstraActivityStyle(this.style,{required super.child,super.key});
  final String style;

  static const labels=<String,String>{
    'default':'圆环','threeBounce':'跳动圆点','wave':'声波','orbit':'轨道',
    'ripple':'涟漪','fadingGrid':'方阵','waveSpinner':'信号','beat':'心跳',
  };
  static const _groups=<String,Set<String>>{
    'threeBounce':{'threeInOut','waveDots','staggeredDotsWave','progressiveDots',
      'horizontalRotatingDots','newtonCradle','stretchedDots','bouncingBall',
      'fallingDot','ballPulse','ballPulseSync','ballPulseRise','ballBeat','flickr'},
    'wave':{'pianoWave','spinningLines','lineScale','lineScaleParty','lineScalePulseOut',
      'lineScalePulseOutRapid','audioEqualizer'},
    'orbit':{'chasingDots','twistingDots','threeRotatingDots','fourRotatingDots',
      'ballRotate','ballRotateChase','ballZigZag','ballZigZagDeflect','ballTrianglePath',
      'ballTrianglePathColored','ballTrianglePathColoredFilled','dotsTriangle','halfTriangleDot','pacman'},
    'ripple':{'pulse','doubleBounce','inkDrop','ballScale','ballScaleMultiple','ballScaleRipple',
      'ballScaleRippleMultiple'},
    'fadingGrid':{'rotatingPlain','wanderingCubes','fadingFour','fadingCube','cubeGrid','foldingCube',
      'squareCircle','dancingSquare','pulsingGrid','hexagonDots','ballGridPulse','ballGridBeat',
      'squareSpin','cubeTransition','triangleSkewSpin','hourGlass','pouringHourGlass',
      'pouringHourGlassRefined'},
    'waveSpinner':{'threeArchedCircle','twoRotatingArc','ballClipRotatePulse','ballClipRotateMultiple'},
    'beat':{'pumpingHeart'},
  };
  static String resolve(Object? raw) {
    final value=raw is String ? raw.trim() : '';
    if (value is String && labels.containsKey(value)) return value;
    for (final entry in _groups.entries) {
      if (entry.value.contains(value)) return entry.key;
    }
    return 'default';
  }
  @override
  bool updateShouldNotify(AstraActivityStyle old)=>old.style!=style;
}

class AstraActivity extends StatefulWidget {
  const AstraActivity({super.key,this.size=28,this.style,this.color});
  final double size;
  final String? style;
  final Color? color;
  @override
  State<AstraActivity> createState()=>_ActivityState();
}
class _ActivityState extends State<AstraActivity> with SingleTickerProviderStateMixin {
  late final loop=AnimationController(vsync:this,value:.18,duration:const Duration(milliseconds:1200));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      loop.stop();
    } else if (!loop.isAnimating) {
      loop.repeat();
    }
  }
  @override
  void dispose() { loop.dispose();super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final style=widget.style??context.dependOnInheritedWidgetOfExactType<AstraActivityStyle>()?.style??'default';
    final theme=Theme.of(context);
    final color=widget.color??theme.progressIndicatorTheme.color??theme.colorScheme.primary;
    return Semantics(label:'正在加载',child:RepaintBoundary(child:SizedBox.square(
        dimension:widget.size,child:CustomPaint(painter:_ActivityArt(style,color,loop)))));
  }
}

class _ActivityArt extends CustomPainter {
  _ActivityArt(this.style,this.color,this.clock):super(repaint:clock);
  final Animation<double> clock;
  final String style;
  final Color color;
  @override
  void paint(Canvas canvas,Size size) {
    final side=size.shortestSide;
    if (side<=0) return;
    canvas.save();
    canvas.translate(size.width/2,size.height/2);
    canvas.scale(side/32);
    const tau=math.pi*2;
    final t=clock.value;
    final ink=Paint()..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round..color=color;
    double crest(double phase)=>(math.sin(tau*(t-phase))+1)*.5;
    void line(double width,double opacity){
      ink..style=PaintingStyle.stroke..strokeWidth=width..color=color.withValues(alpha:opacity*color.a);
    }
    switch (style) {
      case 'threeBounce':
        for (var i=0;i<3;i++) {
          final step=crest(.16*i);
          canvas.drawCircle(Offset((i-1)*10.0,4-8*step),2.5+step*1.5,ink);
        }
      case 'wave':
        line(3.4,1);
        for(var i=0;i<5;i++){
          final x=6.0*(i-2),h=3+9*crest(.15*i);
          canvas.drawLine(Offset(x,-h),Offset(x,h),ink);
        }
      case 'orbit':
        line(1.5,.26);
        canvas.drawCircle(Offset.zero,11,ink);
        ink.style=PaintingStyle.fill;
        for (var i=0;i<3;i++) {
          ink.color=color.withValues(alpha:color.a*(1-i*.23));
          canvas.drawCircle(Offset.fromDirection(tau*(t-i/3),11),4-i*.75,ink);
        }
      case 'ripple':
        for (final r in [t,(t+.5)%1]) {
          line(2.3,1-r);
          canvas.drawCircle(Offset.zero,3+11*r,ink);
        }
      case 'fadingGrid':
        for (var i=-1;i<=1;i++) {
          for (var j=-1;j<=1;j++) {
            ink.color=color.withValues(alpha:color.a*(.24+.76*crest(.12*(i+j))));
            final box=Rect.fromCenter(center:Offset(i*9.0,j*9.0),width:7,height:7);
            canvas.drawRRect(RRect.fromRectAndRadius(box,const Radius.circular(1.8)),ink);
          }
        }
      case 'waveSpinner':
        for(var i=0;i<3;i++) {
          line(2.5,.32+.68*crest(i/4));
          canvas.drawArc(Rect.fromCircle(center:Offset.zero,radius:4.0+i*5),
              tau*(t-.10*i),math.pi*1.2,false,ink);
        }
      case 'beat':
        final beat=math.pow(crest(.03),4).toDouble();
        line(2.5,1);
        canvas.drawPath(Path()..moveTo(-14,0)..lineTo(-7,0)..lineTo(-3,-5-6*beat)
          ..lineTo(2,5+7*beat)..lineTo(6,-4)..lineTo(9,0)..lineTo(14,0),ink);
      default:
        line(3,.18);
        canvas.drawCircle(Offset.zero,12,ink);
        line(3,1);
        canvas.drawArc(Rect.fromCircle(center:Offset.zero,radius:12),tau*t,1.3+2.7*crest(0),false,ink);
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(_ActivityArt other)=>other.style!=style || other.color!=color || other.clock!=clock;
}
