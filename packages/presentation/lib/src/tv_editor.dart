part of '../astra_presentation.dart';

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
    if(active) return null;
    if(s.operatingSystem=='android' && s.televisionLayout) {
      final ticket=++_next;
      revision++;
      _active=ticket;
      _shared=share;
      try {
        final value=await channel.invokeMethod<String>('openTvEditor',{
          'id':ticket,'title':title,'hint':hint,'value':initial,
          'limit':limit,'remote':share,'multiline':multiline,
        });
        if(!context.mounted || _active!=ticket || ModalRoute.of(context)?.isCurrent==false) return null;
        return value;
      } on MissingPluginException {
        // A host without this channel still has a Flutter text editor.
      } on PlatformException {
        // Fall through when the activity is being recreated.
      } finally {
        if(_active==ticket) {
          _active=null;
          _shared=false;
          revision++;
          _ShareInbox.wake(s);
        }
      }
    }
    if(!context.mounted) return null;
    if(!s.televisionLayout) return ask(context,title,hint,initial:initial);
    var draft=initial;
    return showDialog<String>(context:context,builder:(ctx)=>Dialog(
      backgroundColor:_tvPanel,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:590),
        child:SingleChildScrollView(padding:const EdgeInsets.all(18),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(title,style:const TextStyle(color:_tvInk,fontSize:21,fontWeight:FontWeight.bold)),
            const SizedBox(height:14),
            TextFormField(initialValue:initial,maxLength:limit,autofocus:true,maxLines:multiline?5:1,
              style:const TextStyle(color:_tvInk),textInputAction:multiline?TextInputAction.newline:TextInputAction.done,
              decoration:InputDecoration(hintText:hint,hintStyle:const TextStyle(color:_tvSoft),
                border:const OutlineInputBorder(),counterStyle:const TextStyle(color:_tvSoft)),
              onChanged:(v)=>draft=v,onFieldSubmitted:(v)=>Navigator.pop(ctx,v.trim())),
            const Text('按确认键输入，按返回键收起键盘',style:TextStyle(color:_tvSoft)),
            const SizedBox(height:10),
            _TvRow('确认',()=>Navigator.pop(ctx,draft.trim()),icon:Icons.check),
            _TvRow('取消',()=>Navigator.pop(ctx),icon:Icons.close),
          ])))));
  }
}
