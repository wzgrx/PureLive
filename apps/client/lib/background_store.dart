part of 'main.dart';

final class _BackgroundStore implements WallpaperShelf {
  _BackgroundStore(this.host,this.detectedTv);
  final bool detectedTv;
  bool get _television=>store.useTelevision(detectedTv);
  final Host host;
  RoomStore get store => host.store;
  static final _saved = RegExp(r'^wall-\d+(?:\.(?:mp4|mkv|webm|mov|m4v))?$');
  static const _limit = 32*1024*1024;
  static const _maxEdge = 2048;
  static const _rawLimit = 2*1024*1024;
  int _lastId = 0;
  final _images = <String,ImageProvider>{};
  final _retained=<String,int>{};
  final _deferred=<String,WallpaperScene>{};
  final _deleting=<String>{};
  (bool,String,String,String,BoxFit,double,double)? _sceneKey;
  WallpaperScene? _sceneCache;
  String _newId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    _lastId = now > _lastId ? now : _lastId + 1;
    return 'wall-' + _lastId.toString();
  }
  File _local(String key) {
    if (!_saved.hasMatch(key)) throw const FormatException('无效背景');
    return File(host.root.path+'/'+key);
  }

  // The old home, a settings route and its editable draft can all own
  // the same copy during one transition. Only retire the last reference.
  VoidCallback _keep(String id) {
    _retained[id]=(_retained[id]??0)+1;
    var released=false;
    return () {
      if (released) return;
      released=true;
      final left=(_retained[id]??1)-1;
      if (left>0) {
        _retained[id]=left;
        return;
      }
      _retained.remove(id);
      final retired=_deferred.remove(id);
      if (retired!=null) unawaited(discard(retired));
    };
  }

  WallpaperScene _asset(String file,String source) {
    final f = _local(file);
    if (file.contains('.')) return WallpaperScene('video',file,video:f.uri,source:source,retain:()=>_keep(file));
    var provider = _images[file];
    if (provider == null) {
      if (_images.length >= 8) _images.remove(_images.keys.first);
      provider = _images[file] = ResizeImage(
          FileImage(f),width:_maxEdge,height:_maxEdge,policy:ResizeImagePolicy.fit,allowUpscaling:false);
    }
    return WallpaperScene('image',file,image:provider,source:source,retain:()=>_keep(file));
  }
  static bool _isStillFormat(Uint8List d) =>
      (d.length >= 3 && d[0] == 0xff && d[1] == 0xd8 && d[2] == 0xff) ||
      (d.length >= 8 && d[0] == 0x89 && d[1] == 0x50 && d[2] == 0x4e && d[3] == 0x47 &&
          d[4] == 0x0d && d[5] == 0x0a && d[6] == 0x1a && d[7] == 0x0a) ||
      (d.length >= 12 && d[0] == 0x52 && d[1] == 0x49 && d[2] == 0x46 && d[3] == 0x46 &&
          d[8] == 0x57 && d[9] == 0x45 && d[10] == 0x42 && d[11] == 0x50);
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
    var kind=read('Kind'),id=read('Value'),source='';
    if (kind.isEmpty && legacy is String) { kind='image';id=legacy; }
    if (kind=='image' || kind=='video') {
      if (own && id.isEmpty) id=read('File');
      if (!_saved.hasMatch(id) || (kind=='video')!=id.contains('.')) return null;
      final file=_local(id);
      if (FileSystemEntity.typeSync(file.path,followLinks:false)!=FileSystemEntityType.file) {
        if (_sceneCache?.id==id) { _sceneKey=null;_sceneCache=null; }
        _images.remove(id);
        return null;
      }
      source=read('Source');
    } else if (kind=='color' || kind=='gradient') {
      if (own && kind=='color' && id.isEmpty) {
        final rgb=int.tryParse(read('Color'));
        if (rgb!=null && rgb>=0 && rgb<=0xffffffff) id=rgb.toRadixString(16);
      }
      if (id.startsWith('#')) id=id.substring(1);
      if (id.isEmpty || id.length>80) return null;
    } else {
      return null;
    }
    final fitName=read('Fit');
    final resolvedFit=BoxFit.values.where((e)=>e.name==fitName).firstOrNull??BoxFit.cover;
    final resolvedMask=number('Mask',own ? .7 : legacy==id ? .73 : .35,1);
    final resolvedBlur=number('Blur',0,48);
    final key=(television,kind,id,source,resolvedFit,resolvedMask,resolvedBlur);
    if (_sceneKey==key && _sceneCache!=null) return _sceneCache;
    final scene=kind=='image' || kind=='video' ? _asset(id,source) : WallpaperScene(kind,id);
    _sceneKey=key;
    return _sceneCache=scene.display(fit:resolvedFit,mask:resolvedMask,blur:resolvedBlur);
  }
  @override
  WallpaperScene? current()=>_readScene(_television);

  @override
  Future<void> commit(WallpaperScene? scene) async {
    if (scene!=null && (scene.kind=='image' || scene.kind=='video')) {
      final file=_local(scene.id);
      if (_deleting.contains(scene.id) || (scene.kind=='video')!=scene.id.contains('.') ||
          FileSystemEntity.typeSync(file.path,followLinks:false)!=FileSystemEntityType.file ||
          file.lengthSync()<=0) {
        throw const FormatException('无效背景');
      }
    }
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
    _sceneKey=null;
    _sceneCache=null;
    if (old?.id!=scene?.id) unawaited(discard(old));
  }

  bool _used(String id) {
    final custom=store.preference('customBackground');
    bool refers(Object? value)=>value is String && value.trim()==id;
    return (custom is Map && (refers(custom['file']) || refers(custom['value']))) ||
        refers(store.preference('tvWallpaperValue')) || refers(store.preference('wallpaper'));
  }

  bool _canDiscard(WallpaperScene scene) {
    final id=scene.id;
    if (_used(id) || _deleting.contains(id)) return false;
    if (!_retained.containsKey(id)) return true;
    _deferred[id]=scene;
    return false;
  }

  @override
  Future<void> discard(WallpaperScene? scene) async {
    if (scene==null || !_saved.hasMatch(scene.id)) return;
    try {
      if (!_canDiscard(scene)) return;
      if (_sceneCache?.id==scene.id) { _sceneKey=null;_sceneCache=null; }
      final cached=_images.remove(scene.id);
      try { await (scene.image ?? cached)?.evict(); } catch (_) { /* Cache only. */ }
      final file=_local(scene.id);
      for (final delay in const [0,400,1600]) {
        if (delay>0) await Future<void>.delayed(Duration(milliseconds:delay));
        if (!_canDiscard(scene) ||
            FileSystemEntity.typeSync(file.path,followLinks:false)!=FileSystemEntityType.file) return;
        _deleting.add(scene.id);
        try {
          await file.delete();
          return;
        } on FileSystemException {
          // A movie handle may still be closing on Windows.
        } finally {
          _deleting.remove(scene.id);
        }
      }
    } catch (_) { /* A rejected file must not affect the current wallpaper. */ }
  }

  @override
  Future<WallpaperScene?> pick({required bool video}) async {
    if (!video) {
      return host.document<WallpaperScene>(_limit,(file,_) async =>
          _still(await _readSelection(file,_limit),'本地图片'),type:FileType.image);
    }
    final input=await host.pick(FileType.video);
    if (input==null) return null;
    final extension = input.path.split('.').last.toLowerCase();
    if (!const {'mp4','mkv','webm','mov','m4v'}.contains(extension)) {
      throw const FormatException('请选择 MP4、MKV、WebM 或 MOV 视频');
    }
    final length = await input.length();
    if (length <= 0 || length > 512*1024*1024) throw const FormatException('视频需小于 512 MB');
    final key = _newId()+'.'+extension;
    final copy = _local(key);
    await copy.create(exclusive:true);
    try {
      await input.openRead(0,length).pipe(copy.openWrite());
      if (await copy.length() != length) throw const FormatException('视频复制不完整');
      return _asset(key,'本地视频');
    } catch (_) {
      if (await copy.exists()) await copy.delete();
      rethrow;
    }
  }

  // Reuse the validated first frame under the very same file/resize key
  // that preview and home will request. A cache miss must always be able
  // to load the bounded file normally, including after memory pressure.
  Future<void> _primeStill(WallpaperScene scene,ui.Image frame) async {
    final provider=scene.image;
    if (provider is! ResizeImage || provider.width!=_maxEdge || provider.height!=_maxEdge ||
        provider.policy!=ResizeImagePolicy.fit || provider.allowUpscaling ||
        frame.width>_maxEdge || frame.height>_maxEdge) return;
    final source=provider.imageProvider;
    if (source is! FileImage || source.file.path!=_local(scene.id).path || source.scale!=1) return;
    final cache=PaintingBinding.instance.imageCache;
    if (cache.maximumSize==0 || frame.width*frame.height*4>cache.maximumSizeBytes) return;
    final key=await provider.obtainKey(ImageConfiguration.empty);
    final ready=Completer<ImageInfo>();
    OneFrameImageStreamCompleter? inserted;
    ui.Image? copy;
    try {
      final actual=cache.putIfAbsent(key,() {
        final entry=OneFrameImageStreamCompleter(ready.future);
        inserted=entry;
        return entry;
      });
      // A pending or live hit retains the original completer. Clone a
      // handle only after the cache accepted this new entry.
      if (inserted==null || !identical(actual,inserted)) return;
      copy=frame.clone();
      ready.complete(ImageInfo(image:copy,scale:source.scale));
      copy=null;
    } catch (_) {
      if (inserted!=null && !ready.isCompleted) cache.evict(key);
      rethrow;
    } finally {
      copy?.dispose();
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
        final oversized = w > _maxEdge || h > _maxEdge;
        final scale = oversized ? (_maxEdge / (w > h ? w : h)).clamp(0.0,1.0) : 1.0;
        final codec = await info.instantiateCodec(
          targetWidth:oversized ? (w * scale).round().clamp(1,_maxEdge) : null,
          targetHeight:oversized ? (h * scale).round().clamp(1,_maxEdge) : null,
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final Uint8List output;
            final original=!oversized && codec.frameCount==1 &&
                data.length<=_rawLimit && _isStillFormat(data);
            if (original) {
              output = data;
            } else {
              final bytes = await frame.image.toByteData(format:ui.ImageByteFormat.png);
              if (bytes == null) throw const FormatException('图片读取失败');
              output = bytes.buffer.asUint8List(bytes.offsetInBytes,bytes.lengthInBytes);
            }
            final cache = _local(name);
            await cache.create(exclusive:true);
            try {
              await cache.writeAsBytes(output,flush:true);
            } catch (_) {
              if (await cache.exists()) await cache.delete();
              rethrow;
            }
            final scene=_asset(name,source);
            // Re-encoded PNGs have the frame's dimensions. For an
            // unchanged file, also require its original descriptor to
            // agree (e.g. a decoder may apply image orientation).
            if (!original || frame.image.width==w && frame.image.height==h) {
              try { await _primeStill(scene,frame.image); }
              catch (_) { /* The saved file is still the source of truth. */ }
            }
            return scene;
          } finally { frame.image.dispose(); }
        } finally { codec.dispose(); }
      } finally { info.dispose(); }
    } finally { buffer.dispose(); }
  }

  @override
  Future<WallpaperScene?> receive(BuildContext context) async {
    if (!await _allowLocalDevices(context,'手机发送壁纸') || !context.mounted) return null;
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
