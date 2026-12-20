part of 'main.dart';

/// Ignore legacy paths; only load locally chosen copies in the app library.
class _FontShelf implements LocalFonts {
  _FontShelf(this.host);
  final Host host;
  final _registered=<String,String>{};
  final _source=_FontRepository();
  final _localNames=<String>{};
  @override
  Iterable<FontListing> get catalogue=>_source.entries.values.map((item)=>item.listing);
  static String _nameKey(bool overlay)=>overlay?'danmakuFontFamilyName':'fontFamilyName';
  static String _slot(String key,String? file)=>key+'/'+(file??'');
  final _labels=<String,String>{};
  static final _valid=RegExp(r'^face-[0-9a-f]{64}\.(ttf|otf)$');
  Directory get folder=>Directory(host.root.path+'/fonts');
  static String _fileKey(bool overlay)=>overlay?'danmakuFontFamilyFileName':'fontFamilyFileName';
  @override
  Map<String,String> get choices=>Map.unmodifiable(_labels);

  @override
  String? selected(bool overlay) {
    final type=host.store.preference(_nameKey(overlay));
    if (type=='Default') return null;
    if (type is String && _source.entries.containsKey(type)) return _labels.containsKey(type)?type:null;
    final value=host.store.preference(_fileKey(overlay));
    return value is String && _localNames.contains(value)?value:null;
  }

  @override
  String? pinned(String key,bool overlay) {
    if (selected(overlay)!=key) return null;
    final value=host.store.preference(_fileKey(overlay));
    return _source.entries[key]?.files.any((a)=>a.name==value)==true?value as String:null;
  }

  String? active(bool overlay) {
    final key=selected(overlay);
    if (key==null) return null;
    return _registered[_slot(key,pinned(key,overlay))];
  }

  /// Only an installed, registered face may be reused by the Android window.
  /// Return a shelf-relative identifier, never the user's import location.
  Future<String?> overlayFace() async {
    final key=selected(true);
    if (key==null || active(true)==null) return null;
    if (_localNames.contains(key)) return key;
    final entry=_source.entries[key];
    if (entry==null) return null;
    final pin=pinned(key,true);
    var file=pin??entry.files.first.name;
    if (pin==null && entry.files.length>1) {
      final pref=host.store.preference('pipDanmakuFontWeight');
      final weight=pref is int?pref.clamp(100,900).toInt():500;
      var distance=1001;
      for (final face in await faces(key)) {
        if (face.weight<=0) continue;
        final delta=(face.weight-weight).abs();
        if (delta<distance || delta==distance && weight>=500) {
          distance=delta;
          file=face.file;
        }
      }
      if (selected(true)!=key || pinned(key,true)!=pin || active(true)==null) return null;
    }
    return 'catalogue/'+_source.revision+'/'+key+'/'+file;
  }

  Future<void> restore() async {
    try {
      await _source.readIndex();
      for (final item in catalogue) {
        if (await _source.available(folder,item.key)) _labels[item.key]=item.label;
      }
    } catch (_) {
      // Local imports continue to work when the optional catalog is absent.
    }
    try {
      if (!await folder.exists()) return;
      await for(final file in folder.list(followLinks:false)) {
        if (file is! File) continue;
        final key=file.uri.pathSegments.last;
        if (!_valid.hasMatch(key)) continue;
        final title=host.store.preference('font.label.'+key);
        _labels[key]=title is String && title.length<=128?title:key.substring(0,16);
        _localNames.add(key);
        if (_localNames.length==64) break;
      }
      for(final overlay in [false,true]) {
        final key=selected(overlay);
        if (key==null) continue;
        try {
          await preview(key,file:pinned(key,overlay));
        } catch (_) {
          await apply(null,overlay);
        }
      }
    } on FileSystemException {
      // A disconnected storage volume must not block startup.
    }
  }

  static Future<({String key,Uint8List bytes})> _load(String path) => Isolate.run(() async {
    final file=File(path);
    final bytes=await _readSelection(file,64*1024*1024);
    final length=bytes.length;
    if (length<16) throw const FormatException();
    final data=ByteData.sublistView(bytes);
    final magic=data.getUint32(0);
    if (!{0x00010000,0x4F54544F,0x74727565}.contains(magic)) throw const FormatException();
    final count=data.getUint16(4);
    if (count<3 || count>4096 || 12+count*16>length) throw const FormatException();
    final requiredTags={'cmap','head','maxp'};
    for (var i=0;i<count;i++) {
      final start=12+16*i;
      final tag=String.fromCharCodes(bytes,start,start+4);
      final offset=data.getUint32(start+8);
      final size=data.getUint32(start+12);
      if (offset>length || size>length-offset) throw const FormatException();
      if (size>0) requiredTags.remove(tag);
    }
    if (requiredTags.isNotEmpty) throw const FormatException();
    final digest=sha256.convert(bytes).toString();
    return (bytes:bytes,key:'face-'+digest+(magic==0x4F54544F?'.otf':'.ttf'));
  });

  @override
  Future<void> install(String key,void Function(int) progress) async {
    if (_labels.containsKey(key)) return;
    await _source.fetch(folder,key,host.store,progress);
    _labels[key]=_source.entries[key]!.listing.label;
  }

  @override
  void cancelInstall()=>_source.cancel();

  @override
  Future<bool> revealFont(String key) async {
    if (!_labels.containsKey(key) || !(Platform.isMacOS || Platform.isLinux || Platform.isWindows)) return false;
    final directory=_localNames.contains(key)?folder:_source.directory(folder,key);
    if (await FileSystemEntity.type(directory.path,followLinks:false)!=FileSystemEntityType.directory) return false;
    return launchUrl(directory.uri,mode:LaunchMode.externalApplication);
  }

  @override
  Future<bool> openFontLink(String key,{required bool license}) async {
    final listing=_source.entries[key]?.listing;
    final uri=license?listing?.license:listing?.official;
    return uri!=null && await launchUrl(uri,mode:LaunchMode.externalApplication);
  }

  // Read the actual OS/2 usWeightClass from each font's table directory.
  // No inferred or synthetic weights are offered for a missing face.
  static Future<int> _weight(File font) async {
    final handle=await font.open();
    try {
      final header=await handle.read(12);
      if (header.length!=12) return 0;
      final n=ByteData.sublistView(header).getUint16(4);
      if (n>4096) return 0;
      final table=await handle.read(16*n);
      if (table.length!=16*n) return 0;
      final reader=ByteData.sublistView(table);
      for (var i=0;i<n;i++) {
        final p=i*16;
        if (reader.getUint32(p)!=0x4f532f32 || reader.getUint32(p+12)<6) continue;
        await handle.setPosition(reader.getUint32(p+8)+4);
        final pair=await handle.read(2);
        if (pair.length==2) {
          final weight=ByteData.sublistView(pair).getUint16(0);
          if (weight>=1 && weight<=1000) return weight;
        }
      }
      return 0;
    } finally { await handle.close(); }
  }

  @override
  Future<List<FontFaceChoice>> faces(String key) async {
    if (!_labels.containsKey(key)) throw const FormatException();
    final entry=_source.entries[key];
    if (entry==null) {
      if (!_localNames.contains(key)) throw const FormatException();
      return [(file:key,weight:await _weight(File(folder.path+'/'+key)))];
    }
    final dir=_source.directory(folder,key);
    final list=<FontFaceChoice>[];
    for (final asset in entry.files) {
      final file=File(dir.path+'/'+asset.name);
      list.add((file:asset.name,weight:await _weight(file)));
    }
    return list..sort((a,b)=>a.weight.compareTo(b.weight));
  }

  @override
  Future<String> preview(String key,{String? file}) async {
    if (!_labels.containsKey(key)) throw const FormatException();
    final slot=_slot(key,file);
    final registered=_registered[slot];
    if (registered!=null) return registered;
    final name='PureLive-'+sha256.convert(utf8.encode(slot)).toString();
    final entry=_source.entries[key];
    if (entry==null) {
      if (!_localNames.contains(key) || !_valid.hasMatch(key) || file!=null) throw const FormatException();
      final data=await _load(folder.path+'/'+key);
      if (data.key!=key) throw const FormatException();
      await ui.loadFontFromList(data.bytes,fontFamily:name);
    } else {
      final dir=_source.directory(folder,key);
      final files=entry.files.where((asset)=>file==null || asset.name==file);
      if (files.isEmpty) throw const FormatException();
      for (final asset in files) {
        final path=dir.path+'/'+asset.name;
        if (await FileSystemEntity.type(path,followLinks:false)!=FileSystemEntityType.file) throw const FormatException();
        await _FontRepository.verify(path,asset);
        final data=await _readSelection(File(path),64*1024*1024);
        await ui.loadFontFromList(data,fontFamily:name);
      }
    }
    return _registered[slot]=name;
  }

  @override
  Future<({String key,bool existing})?> importFile() async {
    late final String originalName;
    final file=await host.document<({String key,Uint8List bytes})>(64*1024*1024,(source,name) {
      if (!const ['ttf','otf'].contains(name.split('.').last.toLowerCase())) throw const FormatException();
      originalName=name;
      return _load(source.path);
    });
    if (file==null) return null;
    final key=file.key;
    if (_labels.containsKey(key)) return (key:key,existing:true);
    if (_localNames.length>=64) throw const Failure(Problem.unavailable,'最多保存 64 种字体，请先移除不需要的字体');
    await folder.create(recursive:true);
    final dest=File(folder.path+'/'+key);
    await dest.create(exclusive:true);
    try {
      await dest.writeAsBytes(file.bytes,flush:true);
      final raw=originalName.replaceAll(RegExp(r'[\x00-\x1f]'),'').trim();
      final title=raw.length>128?raw.substring(0,128):raw;
      host.store.setPreference('font.label.'+key,title);
      _labels[key]=title;
      _localNames.add(key);
    } catch (_) {
      if (await dest.exists()) await dest.delete();
      rethrow;
    }
    return (key:key,existing:false);
  }

  @override
  Future<void> apply(String? key,bool overlay) async {
    if (key!=null) return chooseFace(key,overlay,null);
    host.store.setPreferences({_fileKey(overlay):null,_nameKey(overlay):'Default'});
  }

  @override
  Future<void> chooseFace(String key,bool overlay,String? file) async {
    await preview(key,file:file);
    if (!_labels.containsKey(key)) throw const FormatException();
    final local=_localNames.contains(key);
    host.store.setPreferences({
      _fileKey(overlay):local?key:file??'',
      _nameKey(overlay):local?'Local':key,
    });
  }

  @override
  Future<void> remove(String key) async {
    if (!_labels.containsKey(key)) throw const FormatException();
    final local=_localNames.contains(key);
    final resets=<String,Object?>{
      if (local) 'font.label.'+key:null,
    };
    for (final overlay in [false,true]) {
      if (selected(overlay)==key) {
        resets[_fileKey(overlay)]=null;
        resets[_nameKey(overlay)]='Default';
      }
    }
    final FileSystemEntity copy=local?File(folder.path+'/'+key):_source.directory(folder,key);
    final original=copy.path;
    if (await FileSystemEntity.isLink(original)) throw const FormatException();
    final trash=await copy.rename(original+'.remove-'+DateTime.now().microsecondsSinceEpoch.toString());
    try {
      host.store.setPreferences(resets);
    } catch (_) {
      await trash.rename(original);
      rethrow;
    }
    _labels.remove(key);
    _localNames.remove(key);
    _registered.removeWhere((slot,_)=>slot.startsWith(key+'/'));
    try {
      await trash.delete(recursive:!local);
    } on FileSystemException {
      throw const Failure(Problem.unavailable,'已停用字体，本机仍有文件未能清理');
    }
  }
}

Future<int?> _systemAccent() async {
  if (Platform.isIOS) return null;
  try {
    final channel=MethodChannel(Platform.isWindows?'astra/desktop':
        Platform.isAndroid?'astra/host':'astra/appearance');
    final value=await channel.invokeMethod<int>('accent').timeout(const Duration(seconds:2));
    return value==null?null:value|0xff000000;
  } catch (_) {
    return null;
  }
}
