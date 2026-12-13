part of 'main.dart';

final class _BackgroundStore implements WallpaperShelf {
  _BackgroundStore(this.host);
  final Host host;
  RoomStore get store => host.store;
  static final _saved = RegExp(r'^wall-\d+(?:\.(?:mp4|mkv|webm|mov|m4v))?$');
  static const _limit = 32*1024*1024;
  String _newId() => 'wall-'+DateTime.now().microsecondsSinceEpoch.toString();
  File _local(String key) {
    if (!_saved.hasMatch(key)) throw const FormatException('无效背景');
    return File(host.root.path+'/'+key);
  }
  WallpaperScene _asset(String file,String source) {
    final f = _local(file);
    if (file.contains('.')) return WallpaperScene('video',file,video:f.uri,source:source);
    return WallpaperScene('image',file,image:ResizeImage(
        FileImage(f),width:2048,height:2048,policy:ResizeImagePolicy.fit),source:source);
  }
  @override
  WallpaperScene? current() {
    final legacy = store.preference('wallpaper');
    String read(String key) => store.preference('tvWallpaper'+key)?.toString() ?? '';
    double number(String key,double fallback,double max) {
      final value = double.tryParse(read(key));
      return value == null || !value.isFinite ? fallback : value.clamp(0.0,max).toDouble();
    }
    var kind = read('Kind'),id = read('Value');
    if (kind.isEmpty && legacy is String) { kind='image'; id=legacy; }
    WallpaperScene scene;
    if (kind=='image' || kind=='video') {
      if (!_saved.hasMatch(id) || !_local(id).existsSync()) return null;
      scene = _asset(id,read('Source'));
    } else if (kind=='gradient' || kind=='color') {
      scene = WallpaperScene(kind,id);
    } else {
      return null;
    }
    final fit = read('Fit');
    return scene.display(fit:BoxFit.values.where((e)=>e.name==fit).firstOrNull ?? BoxFit.cover,
        mask:number('Mask',legacy == id ? .73:.35,1),blur:number('Blur',0,48));
  }

  @override
  Future<void> commit(WallpaperScene? scene) async {
    final old = current();
    host.store.setPreferences({
      'wallpaper':null,
      'tvWallpaperKind':scene?.kind ?? 'none',
      'tvWallpaperValue':scene?.id ?? '',
      'tvWallpaperSource':scene?.source ?? '',
      if (scene!=null) ...{
        'tvWallpaperFit':scene.fit.name,'tvWallpaperBlur':scene.blur,'tvWallpaperMask':scene.mask,
      },
    });
    if (old?.id != scene?.id) unawaited(discard(old));
  }

  @override
  Future<void> discard(WallpaperScene? scene) async {
    if (scene==null || !_saved.hasMatch(scene.id) ||
        scene.id == store.preference('tvWallpaperValue') || scene.id == store.preference('wallpaper')) return;
    try {
      await scene.image?.evict();
      await _local(scene.id).delete();
    } catch (_) { /* A platform decoder may still have a read handle. */ }
  }

  @override
  Future<WallpaperScene?> pick({required bool video}) async {
    final input = await host.pick(video?FileType.video:FileType.image);
    if (input == null) return null;
    if (!video) {
      if (await input.length() > _limit) throw const FormatException('图片上限为 32 MB');
      return _still(await input.readAsBytes(),'本地图片');
    }
    final extension = input.path.split('.').last.toLowerCase();
    if (!const {'mp4','mkv','webm','mov','m4v'}.contains(extension)) {
      throw const FormatException('请选择 MP4、MKV、WebM 或 MOV 视频');
    }
    final length = await input.length();
    if (length <= 0 || length > 512*1024*1024) throw const FormatException('视频需小于 512 MB');
    final key = _newId()+'.'+extension;
    final copy = _local(key);
    try {
      await input.openRead(0,length).pipe(copy.openWrite());
      if (await copy.length() != length) throw const FormatException('视频复制不完整');
      return _asset(key,'本地视频');
    } catch (_) {
      if (await copy.exists()) await copy.delete();
      rethrow;
    }
  }

  Future<WallpaperScene> _still(Uint8List data,String source) async {
    if (data.isEmpty || data.length > _limit) throw const FormatException('图片大小超出限制');
    final name = _newId();
    // Store a bounded still frame. Very tall photos and animated sources
    // must not keep decoding full-size frames behind the player route.
    final buffer = await ui.ImmutableBuffer.fromUint8List(data);
    try {
      final info = await ui.ImageDescriptor.encoded(buffer);
      try {
        final w = info.width, h = info.height;
        if (w <= 0 || h <= 0 || w > 32768 || h > 32768 || w * h > 120000000) {
          throw const FormatException('图片尺寸超出限制');
        }
        final scale = (2048 / (w > h ? w : h)).clamp(0.0,1.0);
        final codec = await info.instantiateCodec(
          targetWidth:(w * scale).round().clamp(1,2048),
          targetHeight:(h * scale).round().clamp(1,2048),
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final bytes = await frame.image.toByteData(format:ui.ImageByteFormat.png);
            if (bytes == null) throw const FormatException('图片读取失败');
            final cache = _local(name);
            await cache.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes,bytes.lengthInBytes),flush:true);
            return _asset(name,source);
          } finally { frame.image.dispose(); }
        } finally { codec.dispose(); }
      } finally { info.dispose(); }
    } finally { buffer.dispose(); }
  }

  @override
  Future<WallpaperScene?> receive(BuildContext context) async {
    final bytes = await showDialog<Uint8List>(context:context,barrierDismissible:false,
        builder:(_) => const _BackgroundInbox());
    if (bytes == null) return null;
    return _still(bytes,'手机发送');
  }

  @override
  Future<WallpaperScene> fetch(Uri uri,String category) async {
    if (uri.scheme!='https' || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) {
      throw const FormatException('请填写完整的 HTTPS 图片地址');
    }
    Uint8List data;
    try {
      data = await host.net.bytes(uri,maxBytes:_limit,followRedirects:false);
    } on Failure catch (f) {
      throw Failure(f.kind,'原图下载失败 · '+f.description);
    } catch (_) { throw const Failure(Problem.transport,'原图下载失败，请检查图片地址和连接'); }
    return _still(data,category);
  }

  @override
  Future<List<WallpaperItem>> collection(String category,int page) async {
    final bing = category == '每日一图';
    if (page < 1 || page > (bing ? 2 : 100)) return [];
    final url = bing
        ? Uri.https('www.bing.com','/HPImageArchive.aspx',{
            'format':'js','n':'8','idx':((page-1)*8).toString(),'mkt':'zh-CN'})
        : Uri.https('wallhaven.cc','/api/v1/search',{
            'page':page.toString(),'purity':'100','atleast':'1920x1080',
            'categories':switch(category){'风景'=>'100','动漫'=>'010',_=>'110'},
            'sorting':switch(category){'最新'=>'date_added','随机'=>'random',_=>'toplist'},
            if(category=='风景') 'q':'landscape',
          });
    final raw = await host.net.bytes(url,maxBytes:2*1024*1024,followRedirects:false);
    final result = jsonDecode(utf8.decode(raw));
    final entries = result is Map ? result[bing?'images':'data'] : null;
    if (entries is! List) throw const FormatException('图库返回的内容格式有变');
    final items = <WallpaperItem>[];
    Uri? image(Object? input) {
      final value = input is String ? Uri.tryParse(input) : null;
      if (value==null || value.scheme!='https' || value.userInfo.isNotEmpty ||
          !const {'w.wallhaven.cc','th.wallhaven.cc','wallhaven.cc'}.contains(value.host)) return null;
      return value;
    }
    for (final row in entries.whereType<Map>().take(48)) {
      if (bing) {
        final base = row['urlbase'];
        if (base is! String || !base.startsWith('/th?')) continue;
        items.add((title:row['copyright']?.toString() ?? category,
            preview:Uri.parse('https://www.bing.com'+base+'_400x240.jpg'),
            original:Uri.parse('https://www.bing.com'+base+'_1920x1080.jpg')));
      } else if (row['purity']=='sfw') {
        final thumbs = row['thumbs'];
        final preview = thumbs is Map ? image(thumbs['large']) ?? image(thumbs['small']) : null;
        final original = image(row['path']);
        if (original==null || preview==null) continue;
        items.add((title:category+' · '+(row['resolution']?.toString() ?? '高清'),
            preview:preview,original:original));
      }
    }
    if (entries.isNotEmpty && items.isEmpty) throw const FormatException('图库没有可用的公开缩略图');
    return items;
  }
}

class _BackgroundInbox extends StatefulWidget {
  const _BackgroundInbox();
  @override
  State<_BackgroundInbox> createState()=>_BackgroundInboxState();
}

class _BackgroundInboxState extends State<_BackgroundInbox> {
  static const _form = '''<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>PureLive · 发送背景图片</title>
<style>body{font:16px system-ui;background:#151923;color:#e6e9f5;margin:10vh auto;max-width:32rem;padding:24px}
input,button{display:block;max-width:100%;margin:24px 0}button{font:inherit;background:#c5d5ff;border:0;border-radius:16px;padding:12px 24px}</style>
<h2>发送背景图片</h2><p>请选择 32 MB 以内的图片，发送后在接收端预览并确认。</p>
<input type="file" accept="image/*"><button>发送到 PureLive</button><p role="status" id="status"></p>
<script>
const button=document.querySelector('button'), info=document.querySelector('#status');
button.onclick=async()=>{
 const file=document.querySelector('input').files[0];
 if(!file || file.size>33554432 || file.size===0){info.textContent='请选择大小合适的图片';return;}
 button.disabled=true;info.textContent='正在发送…';
 try {
  const response=await fetch(location.pathname,{method:'POST',headers:{'Content-Type':'application/octet-stream'},body:file});
  if(!response.ok)throw Error();
  info.textContent='已发送，请在接收端确认。';
 } catch(e){info.textContent='发送失败，请重新扫码。';button.disabled=false;}
};
</script></html>''';
  HttpServer? _server;
  Uri? _destination;
  String? _error;
  Timer? _expires;
  bool _receiving=false;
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
    if (mounted) setState(() { _error='本次接收已结束，请重新打开'; _destination=null; });
  }
  void _stop() {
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

  Future<void> _start() async {
    try {
      final interfaces=await LocalExchange.interfaces();
      final ip=interfaces.where((i)=>i.rawAddress[0]!=169).firstOrNull;
      if(ip==null) throw const FormatException('未连接局域网');
      final server=await HttpServer.bind(ip,0);
      if (!mounted || _expired) { await server.close(force:true); return; }
      server.idleTimeout=const Duration(seconds:15);
      _server=server;
      final random=math.Random.secure();
      final route=base64Url.encode(List.generate(24,(_)=>random.nextInt(256)));
      final dest=Uri(scheme:'http',host:ip.address,port:server.port,path:'/'+route);
      server.listen((r)=>unawaited(_handle(r,dest)),onError:(Object _)=>_expire());
      _expires=Timer(const Duration(minutes:2),_expire);
      setState(()=>_destination=dest);
    } catch (_) {
      if(mounted && !_expired) setState(()=>_error='请连接可用的 Wi-Fi 或有线局域网');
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
      if(_expired || ip==null || !LocalExchange.private(ip) || request.uri.path!=dest.path ||
          request.headers.value('host')!=dest.authority) {
        response.statusCode=404;
      } else if(request.method=='GET') {
        response.headers.contentType=ContentType.html;
        response.add(utf8.encode(_form));
      } else if(request.method=='POST' && request.headers.value('origin')==dest.origin &&
          request.headers.contentType?.mimeType=='application/octet-stream' && !_receiving) {
        if(request.contentLength<=0 || request.contentLength>_BackgroundStore._limit) {
          response.statusCode=413;
        } else {
          owner=true;
          _receiving=true;
          final data=BytesBuilder(copy:false);
          await for(final part in request.timeout(const Duration(seconds:12))) {
            if(_expired || data.length+part.length>_BackgroundStore._limit) throw const FormatException();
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
    title:const Text('手机发送图片'),
    scrollable:true,
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      if(_error!=null) Text(_error!) else if(_destination case final dest?) ...[
        Semantics(label:'使用同一局域网的手机扫码',child:CustomPaint(
            size:const Size.square(214),painter:_PairImage(dest.toString()))),
        const SizedBox(height:14),
        const Text('在同一局域网内扫码，2 分钟内接收一张图片。关闭此窗口即停止接收。'),
      ] else const CircularProgressIndicator(),
    ]),
    actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(context),child:const Text('关闭'))],
  );
}
