part of '../astra_presentation.dart';

/// Use the same bounds on remote, hardware keyboard and touchscreen.
Future<int?> _tvNumberEntry(BuildContext context,Services s,String title,{
  required int initial,required int min,required int max,required String hint,
}) async {
  var text=initial.clamp(min,max).toString();
  while (context.mounted) {
    final input=await _TvEditor.of(s).askFor(context,s,title,hint,
        initial:text,limit:max.toString().length);
    if (!context.mounted || input==null) return null;
    text=input.trim();
    final value=int.tryParse(text);
    if (value!=null && value>=min && value<=max && RegExp(r'^\d+$').hasMatch(text)) return value;
    final retry=await _systemChoice(context,true,'请输入 $min 至 $max 之间的整数',
        ['取消','重新输入'],selected:1);
    if (retry!=1) return null;
  }
  return null;
}


/// A native editor does not push a Flutter route. Keep its identity separate
/// from focus hashes, and stop broadcasting any underlying screen controls.
class _TvEditor {
  static const channel=MethodChannel('astra/host');
  static final _perClient=Expando<_TvEditor>();
  static _TvEditor of(Services s)=>_perClient[s]??=_TvEditor();
  static int _next=0;
  int revision=0;
  int? _active;
  bool _shared=false;
  ModalRoute<dynamic>? _owner;
  int? _cancelled;

  // A native dialog is not in the Flutter route stack. Invalidate its
  // remote controls synchronously, even if the original route later returns.
  void routeChanged(Route<dynamic>? top) {
    final ticket=_active;
    if (ticket==null || _cancelled==ticket || top!=null && identical(_owner,top)) return;
    _cancelled=ticket;
    _shared=false;
    revision++;
    unawaited(_closeOwned(ticket));
  }

  Future<void> _closeOwned(int ticket) async {
    try {
      await channel.invokeMethod<bool>('closeTvEditor',{'id':ticket});
    } on MissingPluginException {
      // An earlier host will dismiss its dialog itself. Drop its result.
    } on PlatformException {
      // The activity may already be gone.
    }
  }

  int? get field=>_shared && _active!=null?-_active!:null;
  bool get active=>_active!=null;
  static const buttons=['up','down','left','right','ok','back'];

  Future<bool> _request(String method,String key,String value) async {
    final session=field;
    if(session==null) return false;
    try {
      return await channel.invokeMethod<bool>(method,{'id':-session,key:value})??false;
    } on PlatformException { return false; }
    on MissingPluginException { return false; }
  }

  Future<bool> insert(int id,String text) async {
    if(field!=id || text.length>512 || text.contains(RegExp(r'[\x00-\x1f]'))) return false;
    return _request('fillTvEditor','value',text);
  }
  Future<bool> press(String key) async =>
      buttons.contains(key) && await _request('keyTvEditor','key',key);

  Future<String?> askFor(BuildContext context,Services s,String title,String hint,
      {String initial='',int limit=200,bool share=false,bool multiline=false}) async {
    if(active || !context.mounted) return null;
    final origin=ModalRoute.of(context);
    if (origin?.isCurrent==false) return null;
    if(s.operatingSystem=='android' && s.televisionLayout) {
      final ticket=++_next;
      revision++;
      _active=ticket;
      _owner=origin;
      _cancelled=null;
      _shared=share;
      bool current()=>context.mounted && origin?.isCurrent!=false && _active==ticket && _cancelled!=ticket;
      try {
        final value=await channel.invokeMethod<String>('openTvEditor',{
          'id':ticket,'title':title,'hint':hint,'value':initial,
          'limit':limit,'remote':share,'multiline':multiline,
        });
        if (!current()) return null;
        return value;
      } on MissingPluginException {
        if (!current()) return null;
      } on PlatformException {
        if (!current()) return null;
      } finally {
        if(_active==ticket) {
          _active=null;
          _owner=null;
          _cancelled=null;
          _shared=false;
          revision++;
          _ShareInbox.wake(s);
        }
      }
    }
    if (!context.mounted || origin?.isCurrent==false) return null;
    if(!s.televisionLayout) return ask(context,title,hint,initial:initial);
    var draft=initial;
    var completed=false;
    void finish(BuildContext dialog,String? value) {
      if (completed || !dialog.mounted || ModalRoute.isCurrentOf(dialog)!=true) return;
      completed=true;
      Navigator.pop<String>(dialog,value);
    }
    final entered=await showDialog<String>(context:context,builder:(ctx)=>Dialog(
      backgroundColor:_tvPanel,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:590),
        child:SingleChildScrollView(padding:const EdgeInsets.all(18),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(title,style:_tvMenuHeading(ctx)),
            const SizedBox(height:14),
            TextFormField(initialValue:initial,maxLength:limit,autofocus:true,maxLines:multiline?5:1,
              style:_tvMenuText(ctx),textInputAction:multiline?TextInputAction.newline:TextInputAction.done,
              decoration:InputDecoration(hintText:hint,hintStyle:_tvMenuDetail(ctx),
                border:const OutlineInputBorder(),counterStyle:_tvMenuDetail(ctx)),
              onChanged:(v)=>draft=v,onFieldSubmitted:(v)=>finish(ctx,v.trim())),
            Text(ClientWords.of(ctx,'按确认键输入，按返回键收起键盘'),style:_tvMenuDetail(ctx)),
            const SizedBox(height:10),
            _TvRow('确认',()=>finish(ctx,draft.trim()),translate:true,icon:Icons.check),
            _TvRow('取消',()=>finish(ctx,null),translate:true,icon:Icons.close),
          ])))));
    return context.mounted && origin?.isCurrent!=false?entered:null;
  }
}
