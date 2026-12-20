part of '../astra_presentation.dart';

const _noticeKey='tv.noticeAccepted';
const _tvIntro=[
  'PureLive 是免费开源的直播聚合应用，用于个人观看与学习。内容来自各直播平台，使用时请遵守平台协议并尊重创作者权益。',
  '关注、观看记录和偏好保存在本机。访问直播间会连接对应平台。启用同步或云端备份后，所选资料将发送到指定设备或服务器。',
  '方向键移动，确认键打开，返回键逐级退出。需要恢复界面时，进入「设置 → 外观与界面 → 界面模式」，选择「自动识别」。',
];
bool _tvAcknowledged(Library store) {
  final value=store.preference(_noticeKey);
  return value=='1' || value==true || value==1;
}

class _TvWelcome extends StatefulWidget {
  const _TvWelcome(this.accept,this.decline,{required this.exit});
  final VoidCallback accept,decline;
  final bool exit;
  @override State<_TvWelcome> createState()=>_TvWelcomeState();
}

class _TvWelcomeState extends State<_TvWelcome> {
  final scroll=ScrollController();
  @override void dispose(){scroll.dispose();super.dispose();}
  KeyEventResult _move(FocusNode _,KeyEvent event) {
    if (event is KeyUpEvent || !scroll.hasClients) return KeyEventResult.ignored;
    final direction=event.logicalKey==LogicalKeyboardKey.arrowUp?-1:
      event.logicalKey==LogicalKeyboardKey.arrowDown?1:0;
    if (direction==0) return KeyEventResult.ignored;
    final position=scroll.position;
    final next=position.pixels+direction*position.viewportDimension*.75;
    scroll.jumpTo(next.clamp(0.0,position.maxScrollExtent).toDouble());
    return KeyEventResult.handled;
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:false,
    onPopInvokedWithResult:(popped,_) { if (!popped) widget.decline(); },
    child:Focus(skipTraversal:true,onKeyEvent:_move,child:Scaffold(backgroundColor:const Color(0xff111722),body:SafeArea(child:Center(
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:900),child:Padding(
        padding:const EdgeInsets.symmetric(horizontal:24,vertical:14),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Flexible(child:SingleChildScrollView(controller:scroll,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const AstraText('使用须知',style:TextStyle(color:_tvInk,fontSize:26,fontWeight:FontWeight.w600)),
            const SizedBox(height:14),
            for(final text in _tvIntro)
              Padding(padding:const EdgeInsets.only(bottom:14),child:AstraText(text,
                style:const TextStyle(color:_tvSoft,fontSize:18,height:1.55))),
          ]))),
          const SizedBox(height:8),
          Row(children:[
            Expanded(child:_TvRow(widget.exit?'退出':'返回原界面',widget.decline,translate:true)),
            Expanded(child:_TvRow('已阅读并同意',widget.accept,translate:true,autofocus:true,selected:true)),
          ]),
        ]))))))));
}

Future<bool> _enterTelevision(BuildContext context,Library store) async {
  if (_tvAcknowledged(store)) return true;
  final agreed=await Navigator.push<bool>(context,MaterialPageRoute(builder:(ctx)=>
      _TvWelcome(()=>Navigator.pop(ctx,true),()=>Navigator.pop(ctx,false),exit:false)));
  if (agreed!=true || !context.mounted) return false;
  try { store.setPreference(_noticeKey,'1');return true; }
  catch (_) {
    if (context.mounted) notice(context,ClientWords.of(context,'使用须知未保存，请检查可用空间'));
    return false;
  }
}

extension _FirstTelevisionUse on _ClientState {
  void _completeWelcome({required bool accepted}) {
    if (!mounted || !_pendingWelcome) return;
    try {
      if (accepted) {
        store.setPreference(_noticeKey,'1');
      } else {
        if (s.operatingSystem=='android' || s.desktop!=null) {
          unawaited(_exitPlayback(manual:true));
          return;
        }
        store.setPreference('uiMode','phone');
      }
    } catch (_) {
      final ctx=navigator.currentState?.overlay?.context;
      if (ctx!=null) notice(ctx,'设置未保存，请检查可用空间');
      return;
    }
    _updateView(() {
      _pendingWelcome=false;
      if (!accepted) _loadInterface();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (tv) _toMenu();
      _beginHome();
    });
  }
}
