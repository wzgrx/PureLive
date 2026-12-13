part of 'main.dart';

/// Ignore legacy paths; only load locally chosen copies in the app library.
class _FontShelf implements LocalFonts {
  _FontShelf(this.host);
  final Host host;
  final _registered=<String,String>{};
  final _labels=<String,String>{};
  static final _valid=RegExp(r'^face-[0-9a-f]{64}\.(ttf|otf)$');
  Directory get folder=>Directory(host.root.path+'/fonts');
  static String _fileKey(bool overlay)=>overlay?'danmakuFontFamilyFileName':'fontFamilyFileName';
  @override
  Map<String,String> get choices=>Map.unmodifiable(_labels);

  @override
  String? selected(bool overlay) {
    final value=host.store.preference(_fileKey(overlay));
    return value is String && _labels.containsKey(value)?value:null;
  }

  String? active(bool overlay) {
    final type=host.store.preference(overlay?'danmakuFontFamilyName':'fontFamilyName');
    if (type=='Default') return null;
    // Existing local fonts are selected by content key, never by an imported path.
    return _registered[selected(overlay)];
  }

  Future<void> restore() async {
    try {
      if (!await folder.exists()) return;
      await for(final file in folder.list(followLinks:false)) {
        if (file is! File) continue;
        final key=file.uri.pathSegments.last;
        if (!_valid.hasMatch(key)) continue;
        final title=host.store.preference('font.label.'+key);
        _labels[key]=title is String && title.length<=128?title:key.substring(0,16);
        if (_labels.length==64) break;
      }
      for(final overlay in [false,true]) {
        final key=selected(overlay);
        if (key==null) continue;
        try {
          await _register(key);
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

  Future<void> _register(String key) async {
    if (_registered.containsKey(key)) return;
    if (!_valid.hasMatch(key) || !_labels.containsKey(key)) throw const FormatException();
    final data=await _load(folder.path+'/'+key);
    if (data.key!=key) throw const FormatException();
    final name='PureLive-'+key.split('.').first;
    final font=FontLoader(name)..addFont(Future.value(ByteData.sublistView(data.bytes)));
    await font.load();
    _registered[key]=name;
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
    if (_labels.length>=64) throw const Failure(Problem.unavailable,'最多保存 64 种字体，请先移除不需要的字体');
    await folder.create(recursive:true);
    final dest=File(folder.path+'/'+key);
    await dest.create(exclusive:true);
    try {
      await dest.writeAsBytes(file.bytes,flush:true);
      final raw=originalName.replaceAll(RegExp(r'[\x00-\x1f]'),'').trim();
      final title=raw.length>128?raw.substring(0,128):raw;
      host.store.setPreference('font.label.'+key,title);
      _labels[key]=title;
    } catch (_) {
      if (await dest.exists()) await dest.delete();
      rethrow;
    }
    return (key:key,existing:false);
  }

  @override
  Future<void> apply(String? key,bool overlay) async {
    if (key!=null) await _register(key);
    host.store.setPreference(_fileKey(overlay),key);
    host.store.setPreference(overlay?'danmakuFontFamilyName':'fontFamilyName',key==null?'Default':'Local');
  }

  @override
  Future<void> remove(String key) async {
    if (!_labels.containsKey(key) || !_valid.hasMatch(key)) throw const FormatException();
    for (final target in [false,true]) {
      if (selected(target)==key) await apply(null,target);
    }
    final file=File(folder.path+'/'+key);
    if (await file.exists()) await file.delete();
    host.store.setPreference('font.label.'+key,null);
    _labels.remove(key);
    _registered.remove(key);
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
