import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'words.dart';

/// Used by the paired controller and Studio. The receiver decides which
/// commands exist. No network, pairing data or media handles live here.
final class AstraRemotePad extends StatelessWidget {
  const AstraRemotePad({super.key,required this.commands,required this.send,
    this.kind='',this.positionMs=0,this.lengthMs=0,this.paused=false,this.busy=false,
    this.seek,this.playbackKey=''});
  final Set<String> commands;
  final ValueChanged<String> send;
  final String kind,playbackKey;
  final ValueChanged<double>? seek;
  final int positionMs,lengthMs;
  final bool paused,busy;

  VoidCallback? _tap(String action) {
    if (!commands.contains(action)) return null;
    // A status request should not move the hardware focus off its button.
    return () { if (!busy) send(action); };
  }

  Widget _arrows(BuildContext context,double edge) {
    final colors=Theme.of(context).colorScheme;
    final cell=math.min(58.0,edge/3);
    final center=math.min(64.0,edge-cell*2);
    Widget arrow(String action,String title,IconData icon,Alignment where) =>
        Align(alignment:where,child:SizedBox.square(dimension:cell,
          child:IconButton(tooltip:ClientWords.of(context,title),
            onPressed:_tap(action),padding:EdgeInsets.zero,icon:Icon(icon,size:26))));
    return SizedBox.square(dimension:edge,child:Material(
      color:colors.surfaceContainerHighest,shape:const CircleBorder(),
      child:Stack(children:[
        arrow('up','上',Icons.keyboard_arrow_up_rounded,Alignment.topCenter),
        arrow('left','左',Icons.keyboard_arrow_left_rounded,Alignment.centerLeft),
        Center(child:SizedBox.square(dimension:center,child:FilledButton(
          onPressed:_tap('ok'),style:FilledButton.styleFrom(shape:const CircleBorder(),
            padding:const EdgeInsets.all(7),minimumSize:Size.zero),
          child:const FittedBox(fit:BoxFit.scaleDown,child:AstraText('确定'))))),
        arrow('right','右',Icons.keyboard_arrow_right_rounded,Alignment.centerRight),
        arrow('down','下',Icons.keyboard_arrow_down_rounded,Alignment.bottomCenter),
      ])));
  }

  Widget _actions(BuildContext context,double width) {
    final replay=kind=='replay',music=kind=='music';
    final play=paused?'play':'pause';
    final media=commands.contains('play') || commands.contains('pause');
    final toggle=commands.contains(play)?play:(paused?'pause':'play');
    final items=<String,String>{
      'previous':replay?'上一集':music?'上一首':'上一台',
      if (media) toggle:toggle=='play'?'播放':'暂停',
      'next':replay?'下一集':music?'下一首':'下一台',
      'seekBack':'后退 10 秒','speed':'播放速度','seekForward':'快进 10 秒',
      'episodes':'分集','stations':'换台','fullscreen':'全屏','danmaku':'弹幕',
      'mute':'静音','refresh':'刷新','menu':music && !commands.contains('refresh')?'播放队列':'菜单','back':'返回','home':'首页',
    };
    final available=items.entries.where((e)=>commands.contains(e.key) ||
        replay && media && (e.key=='previous' || e.key=='next')).toList();
    final scale=MediaQuery.textScalerOf(context).scale(14)/14;
    final n=math.min(available.length,(width/(94*math.max(1.0,scale))).floor().clamp(1,3).toInt());
    if (n<1) return const SizedBox.shrink();
    final cell=(width-(n-1)*8)/n;
    final style=FilledButton.styleFrom(minimumSize:const Size(0,46),
        padding:const EdgeInsets.symmetric(horizontal:6,vertical:8),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)));
    Widget button(MapEntry<String,String> entry) {
      final action=entry.key;
      final text=AstraText(entry.value,textAlign:TextAlign.center);
      if (action=='play' || action=='pause') {
        return FilledButton(key:const ValueKey('mediaToggle'),onPressed:_tap(action),
            style:style,child:text);
      }
      return FilledButton.tonal(key:ValueKey(action),onPressed:_tap(action),style:style,child:text);
    }
    return Column(mainAxisSize:MainAxisSize.min,children:[
      if ((replay || music) && lengthMs>0) _RemoteClock(key:ValueKey(playbackKey),music:music,
          position:positionMs,length:lengthMs,enabled:!busy && commands.contains('seekTo'),seek:seek),
      Wrap(alignment:WrapAlignment.center,spacing:8,runSpacing:8,children:[
        for (final entry in available) SizedBox(width:cell,child:button(entry)),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(ctx,box){
    final width=math.min(box.maxWidth,700.0);
    final edge=math.min(width,192.0);
    final pad=_arrows(ctx,edge);
    final wide=width>=550;
    return Align(alignment:Alignment.center,child:SizedBox(width:width,
      child:FocusTraversalGroup(child:wide?
        Row(children:[pad,const SizedBox(width:24),Expanded(child:_actions(ctx,width-edge-24))]):
        Column(mainAxisSize:MainAxisSize.min,children:[pad,const SizedBox(height:10),_actions(ctx,width)]))));
  });
}

/// A drag belongs to one receiver and playback clock. Only the release (or a
/// discrete keyboard/accessibility action) crosses the device boundary.
class _RemoteClock extends StatefulWidget {
  const _RemoteClock({required super.key,required this.length,required this.position,
      required this.enabled,required this.music,this.seek});
  final bool enabled,music;
  final int length,position;
  final ValueChanged<double>? seek;

  @override
  State<_RemoteClock> createState()=>_RemoteClockState();
}

class _RemoteClockState extends State<_RemoteClock> {
  final _touches=<int>{};
  double? _draft;
  bool _cancelled=false;

  @override
  void didUpdateWidget(_RemoteClock old) {
    super.didUpdateWidget(old);
    if (!widget.enabled || widget.seek==null || old.length!=widget.length) {
      _cancelled=_touches.isNotEmpty || _draft!=null;
      _draft=null;
    }
  }

  void _cancel() {
    _cancelled=true;
    if (_draft!=null) setState(()=>_draft=null);
  }

  void _commit(double ms) {
    if (!mounted || !widget.enabled || _cancelled || widget.seek==null || widget.length<=0) return;
    widget.seek!((ms/widget.length).clamp(0,1).toDouble());
  }

  String _stamp(int ms) {
    final t=Duration(milliseconds:ms);
    String pad(int n)=>n.toString().padLeft(2,'0');
    return (t.inHours>0?pad(t.inHours)+':':'')+pad(t.inMinutes%60)+':'+pad(t.inSeconds%60);
  }

  @override
  Widget build(BuildContext context) {
    final pos=(_draft?.round()??widget.position).clamp(0,widget.length).toInt();
    final current=_stamp(pos),end=_stamp(widget.length);
    final label=ClientWords.of(context,widget.music?'播放进度':'回放进度');
    final style=Theme.of(context).textTheme.bodySmall;
    final track=widget.seek==null
        ? LinearProgressIndicator(value:pos/widget.length,minHeight:5,
            semanticsLabel:label,semanticsValue:current+' / '+end,
            borderRadius:BorderRadius.circular(6))
        : Listener(
            onPointerDown:(e) {
              if (_touches.isEmpty) _cancelled=false;
              _touches.add(e.pointer);
              if (_touches.length>1) _cancel();
            },
            onPointerUp:(e)=>_touches.remove(e.pointer),
            onPointerCancel:(e){_touches.remove(e.pointer);_cancel();},
            child:Semantics(label:label,child:Slider(
              value:pos.toDouble(),max:widget.length.toDouble(),
              semanticFormatterCallback:(v)=>_stamp(v.round())+' / '+end,
              onChangeStart:(v){
                if (_touches.isEmpty) _cancelled=false;
                if (!_cancelled) setState(()=>_draft=v);
              },
              onChanged:!widget.enabled?null:(v){
                if (_cancelled) return;
                if (_draft==null && _touches.isEmpty) {
                  _commit(v);
                } else {
                  setState(()=>_draft=v);
                }
              },
              onChangeEnd:(v){
                final submit=_draft!=null && !_cancelled;
                setState(()=>_draft=null);
                // A pointer-cancel can reach the Listener after Slider has
                // delivered its drag-end callback during the same dispatch.
                if (submit) scheduleMicrotask(()=>_commit(v));
              },
            )));
    final labels=Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
      Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:Text(current,
          style:style?.copyWith(color:_draft==null?null:Theme.of(context).colorScheme.primary)))),
      const SizedBox(width:12),
      Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:Text(end,style:style))),
    ]);
    return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          labels,
          if (widget.seek==null) const SizedBox(height:8),
          track,
        ]));
  }
}
