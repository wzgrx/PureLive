part of 'main.dart';

final class _BackgroundStore implements WallpaperShelf {
  _BackgroundStore(this.host,this.detectedTv);
  final bool detectedTv;
  bool get _television=>store.useTelevision(detectedTv);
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
  // Earlier Astra previews stored both layouts in the TV keys. Take a
  // snapshot before the first edit so a switch of layout never moves a file.
  Map<String,Object?> _personal(WallpaperScene? scene) => {
    'kind':scene?.kind??'none',
    'file':scene==null || !_saved.hasMatch(scene.id) ? '' : scene.id,
    'value':scene?.id??'',
    'source':scene?.source??'',
    if (scene!=null) ...{'mask':scene.mask,'blur':scene.blur,'fit':scene.fit.name},
  };

  WallpaperScene? _readScene(bool television) {
    final custom=store.preference('customBackground');
    final own=!television && custom is Map && custom.containsKey('kind');
    final legacy=own?null:store.preference('wallpaper');
    String read(String key) {
      final field=key[0].toLowerCase()+key.substring(1);
      final result=own ? (custom as Map)[field] : store.preference('tvWallpaper'+key);
      return result?.toString().trim()??'';
    }
    double number(String key,double fallback,double max) {
      final value=double.tryParse(read(key));
      return value==null || !value.isFinite?fallback:value.clamp(0.0,max).toDouble();
    }
    var kind=read('Kind'),id=read('Value');
    if (kind.isEmpty && legacy is String) { kind='image';id=legacy; }
    WallpaperScene scene;
    if (kind=='image' || kind=='video') {
      if (own && id.isEmpty) id=read('File');
      if (!_saved.hasMatch(id) || (kind=='video')!=id.contains('.')) return null;
      final file=_local(id);
      if (FileSystemEntity.typeSync(file.path,followLinks:false)!=FileSystemEntityType.file) return null;
      scene=_asset(id,read('Source'));
    } else if (kind=='color' || kind=='gradient') {
      if (own && kind=='color' && id.isEmpty) {
        final rgb=int.tryParse(read('Color'));
        if (rgb!=null && rgb>=0 && rgb<=0xffffffff) id=rgb.toRadixString(16);
      }
      if (id.startsWith('#')) id=id.substring(1);
      if (id.isEmpty || id.length>80) return null;
      scene=WallpaperScene(kind,id);
    } else {
      return null;
    }
    final fit=read('Fit');
    return scene.display(fit:BoxFit.values.where((e)=>e.name==fit).firstOrNull??BoxFit.cover,
        mask:number('Mask',own ? .7 : legacy==id ? .73 : .35,1),blur:number('Blur',0,48));
  }
  @override
  WallpaperScene? current()=>_readScene(_television);

  @override
  Future<void> commit(WallpaperScene? scene) async {
    final tv=_television;
    final old=_readScene(tv);
    final custom=store.preference('customBackground');
    store.setPreferences({
      if (tv) ...{
        if (custom is! Map || !custom.containsKey('kind')) 'customBackground':_personal(old),
        'wallpaper':null,
        'tvWallpaperKind':scene?.kind??'none',
        'tvWallpaperValue':scene?.id??'',
        'tvWallpaperSource':scene?.source??'',
        if (scene!=null) ...{
          'tvWallpaperFit':scene.fit.name,'tvWallpaperBlur':scene.blur,'tvWallpaperMask':scene.mask,
        },
      } else 'customBackground':_personal(scene),
    });
    if (old?.id!=scene?.id) unawaited(discard(old));
  }

  bool _used(String id) {
    final custom=store.preference('customBackground');
    return (custom is Map && (custom['file']==id || custom['value']==id)) ||
        id==store.preference('tvWallpaperValue') || id==store.preference('wallpaper');
  }

  @override
  Future<void> discard(WallpaperScene? scene) async {
    if (scene==null || !_saved.hasMatch(scene.id) || _used(scene.id)) return;
    try {
      await scene.image?.evict();
      final file=_local(scene.id);
      for (final delay in const [0,400,1600]) {
        if (delay>0) await Future<void>.delayed(Duration(milliseconds:delay));
        if (_used(scene.id) ||
            FileSystemEntity.typeSync(file.path,followLinks:false)!=FileSystemEntityType.file) return;
        try { await file.delete();return; } on FileSystemException { /* Waiting for a movie handle. */ }
      }
    } catch (_) { /* A rejected file must not affect the current wallpaper. */ }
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
        builder:(_) => const _LocalInbox());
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
