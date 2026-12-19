part of 'main.dart';

Future<String?> _phoneInput(BuildContext context) async {
  if (!await _allowLocalDevices(context,'手机传入文字') || !context.mounted) return null;
  Uint8List? bytes;
  while(context.mounted) {
    var retry=false,keyboard=false;
    bytes=await showDialog<Uint8List>(context:context,barrierDismissible:false,
        builder:(_)=>_LocalInbox(text:true,onRetry:()=>retry=true,onType:()=>keyboard=true));
    if (!context.mounted) return null;
    if (keyboard) {
      final typed=await ask(context,'直接输入','填写要传入的文字');
      if (typed==null || typed.trim().isEmpty) return null;
      bytes=Uint8List.fromList(utf8.encode(typed.trim()));
    }
    if (!retry) break;
    if (WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return null;
  }
  if(bytes==null || bytes.length>65536) return null;
  final raw=utf8.decode(bytes,allowMalformed:true).trim();
  if(raw.isEmpty || raw.length>16384 || raw.contains('\u0000')) {
    if (context.mounted) notice(context,'输入内容为空或过长，请重新发送');
    return null;
  }
  return raw;
}

class _LocalInbox extends StatefulWidget {
  const _LocalInbox({this.text=false,this.onRetry,this.onType});
  final VoidCallback? onRetry,onType;
  final bool text;
  @override
  State<_LocalInbox> createState()=>_LocalInboxState();
}

class _LocalInboxState extends State<_LocalInbox> {
  int get limit=>widget.text ? 65536 : _BackgroundStore._limit;
  String get _form {
    final label=widget.text?'手机输入':'发送背景图片';
    final description=widget.text?'填写直播网址、分享内容或搜索词。接收端确认后再打开。':
        '请选择 32 MB 以内的图片，发送后在接收端预览并确认。';
    final field=widget.text?'<textarea maxlength="16384" rows="6" placeholder="粘贴分享内容或输入关键词"></textarea>':
        '<input type="file" accept="image/*">';
    return '''<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>PureLive · $label</title>
<style>body{font:16px system-ui;background:#151923;color:#e6e9f5;margin:9vh auto;max-width:32rem;padding:24px}
input,button,textarea{display:block;max-width:100%;margin:24px 0;font:inherit}
textarea{box-sizing:border-box;width:100%;padding:14px;resize:vertical;background:#212938;color:white;border:1px solid #8d9bb3;border-radius:14px}
button{background:#c5d5ff;border:0;border-radius:16px;padding:12px 24px}</style>
<h2>$label</h2><p>$description</p>$field
<button>发送到 PureLive</button><p role="status" id="status"></p>
<script>
const button=document.querySelector('button'),info=document.querySelector('#status');
button.onclick=async()=>{
 const area=document.querySelector('textarea');
 const data=area?new Blob([area.value.trim()]):document.querySelector('input').files[0];
 if(!data || data.size>$limit || !data.size){info.textContent='内容为空或超过限制';return;}
 button.disabled=true;info.textContent='正在发送…';
 try {
  const response=await fetch(location.pathname,{method:'POST',headers:{'Content-Type':'application/octet-stream'},body:data});
  if(!response.ok)throw Error();
  info.textContent='已发送，请在接收端确认。';
 } catch(e){info.textContent='发送失败，请重新扫码。';button.disabled=false;}
};
</script></html>''';
  }
  HttpServer? _server;
  Uri? _destination;
  String? _error;
  Timer? _expires;
  bool _receiving=false;
  List<InternetAddress> _addresses=[];
  int _revision=0;
  late final AppLifecycleListener _life;
  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide:_expire,onPause:_expire);
    unawaited(_start());
  }

  bool _expired=false;
  void _expire() {
    _expired=true;
    _stop();
    if (mounted) setState(() { _error='本次连接已断开，旧二维码已失效'; _destination=null; });
  }
  void _stop() {
    _revision++;
    _expires?.cancel();
    final server=_server;
    _server=null;
    unawaited(server?.close(force:true));
  }
  @override
  void dispose() {
    _expired=true;
    _life.dispose();
    _stop();
    super.dispose();
  }

  Future<void> _start([InternetAddress? selected]) async {
    if (_receiving || _expired) return;
    _stop();
    final revision=_revision;
    if (selected!=null) setState(() { _destination=null; _error=null; });
    try {
      if (_addresses.isEmpty) {
        final available=await LocalExchange.interfaces();
        if (!mounted || _expired || revision!=_revision) return;
        _addresses=available.where((i)=>i.rawAddress[0]!=169).toSet().toList();
      }
      final ip=selected ?? _addresses.firstOrNull;
      if(ip==null) throw const FormatException('未连接局域网');
      final server=await HttpServer.bind(ip,0);
      if (!mounted || _expired || revision!=_revision) { await server.close(force:true); return; }
      server.idleTimeout=const Duration(seconds:15);
      _server=server;
      final random=math.Random.secure();
      final route=base64Url.encode(List.generate(24,(_)=>random.nextInt(256)));
      final dest=Uri(scheme:'http',host:ip.address,port:server.port,path:'/'+route);
      server.listen((r)=>unawaited(_handle(r,dest)),onError:(Object _) {
        if (revision==_revision) _expire();
      });
      _expires=Timer(const Duration(minutes:2),_expire);
      setState(()=>_destination=dest);
    } catch (_) {
      if(mounted && !_expired && revision==_revision) setState(()=>_error='请连接可用的 Wi-Fi 或有线局域网');
    }
  }

  Future<void> _handle(HttpRequest request,Uri dest) async {
    final response=request.response;
    bool owner=false;
    try {
      response.headers.set('Cache-Control','no-store');
      response.headers.set('Referrer-Policy','no-referrer');
      response.headers.set('Content-Security-Policy',
          "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'");
      final ip=request.connectionInfo?.remoteAddress;
      if(_expired || dest!=_destination || ip==null || !LocalExchange.private(ip) || request.uri.path!=dest.path ||
          request.headers.value('host')!=dest.authority) {
        response.statusCode=404;
      } else if(request.method=='GET') {
        response.headers.contentType=ContentType.html;
        response.add(utf8.encode(_form));
      } else if(request.method=='POST' && request.headers.value('origin')==dest.origin &&
          request.headers.contentType?.mimeType=='application/octet-stream' && !_receiving) {
        if(request.contentLength<=0 || request.contentLength>limit) {
          response.statusCode=413;
        } else {
          owner=true;
          _receiving=true;
          final data=BytesBuilder(copy:false);
          await for(final part in request.timeout(const Duration(seconds:12))) {
            if(_expired || data.length+part.length>limit) throw const FormatException();
            data.add(part);
          }
          if(data.length!=request.contentLength) throw const FormatException();
          response.statusCode=204;
          await response.close();
          if(mounted && !_expired && ModalRoute.isCurrentOf(context)==true) {
            _expired=true;
            _stop();
            Navigator.pop(context,data.takeBytes());
          }
          return;
        }
      } else { response.statusCode=403; }
      await response.close();
    } catch (_) {
      try { response.statusCode=400; await response.close(); } catch (_) {}
    } finally {
      if(owner) _receiving=false;
    }
  }

  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.text?'用手机输入':'手机发送图片'),
    scrollable:true,
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      if(_error!=null) Text(_error!) else if(_destination case final dest?) ...[
        Semantics(label:'使用同一局域网的手机扫码',child:CustomPaint(
            size:const Size.square(214),painter:_PairImage(dest.toString()))),
        const SizedBox(height:14),
        Text(widget.text?'使用同一局域网的手机扫码发送文字，2 分钟内有效。收到后请核对内容。':'在同一局域网内扫码，2 分钟内接收一张图片。关闭此窗口即停止接收。'),
      ] else const CircularProgressIndicator(),
      if (!_expired && _addresses.length>1)
        DropdownButton<String>(hint:const Text('选择局域网地址'),value:_destination?.host,
          items:[for(final ip in _addresses) DropdownMenuItem(value:ip.address,child:Text(ip.address))],
          onChanged:(key) {
            if (key==null || key==_destination?.host) return;
            unawaited(_start(_addresses.firstWhere((ip)=>ip.address==key)));
          }),
    ]),
    actions:[
      TextButton(autofocus:true,onPressed:()=>Navigator.pop(context),child:const AstraText('关闭')),
      if (widget.text && _error!=null) ...[
        TextButton(onPressed:(){
          widget.onType?.call();
          Navigator.pop(context);
        },child:Text(TelevisionSettings.active(context)?'在电视上输入':'直接输入')),
        FilledButton.icon(onPressed:(){
          widget.onRetry?.call();
          Navigator.pop(context);
        },icon:const Icon(AstraIcons.refresh),label:const Text('重新生成连接')),
      ],
    ],
  );
}
