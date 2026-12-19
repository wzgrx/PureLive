part of 'main.dart';

typedef _TypefaceAsset=({String path,String name,int bytes,String digest});
typedef _FamilySource=({FontListing listing,List<_TypefaceAsset> files});
const _fontSource='liuchuancong/fonts';

class _FontRepository {
  final entries=<String,_FamilySource>{};
  String revision='';
  HttpClient? _download;
  bool _busy=false;

  Future<void> readIndex() async {
    final data=jsonDecode(await rootBundle.loadString('assets/fonts/catalog.json')) as Json;
    final hash=RegExp(r'^[a-f0-9]{40}$');
    final part=RegExp(r'^[A-Za-z0-9_-]+$');
    final leaf=RegExp(r'^[A-Za-z0-9][a-zA-Z0-9_. -]*\.(ttf|otf)$',caseSensitive:false);
    if (data['repository']!=_fontSource || !hash.hasMatch(data['revision'].toString())) return;
    revision=data['revision'] as String;
    Uri? link(Object? raw) {
      final value=Uri.tryParse(raw?.toString()??'');
      return value!=null && value.scheme=='https' && value.host.isNotEmpty && value.userInfo.isEmpty?value:null;
    }
    for (final row in (data['families'] as List).whereType<Json>()) {
      final key=row['key'] as String;
      if (!part.hasMatch(key) || key.length>70) continue;
      final files=<_TypefaceAsset>[];
      final names=<String>{};
      var total=0;
      for (final file in (row['files'] as List).whereType<Json>()) {
        final path=file['path'] as String,pieces=path.split('/');
        final digest=file['blob'] as String,size=file['size'] as int;
        if (pieces.length!=2 || !part.hasMatch(pieces.first) || !leaf.hasMatch(pieces.last) ||
            !names.add(pieces.last.toLowerCase()) || size<16 || size>64*1024*1024 ||
            !hash.hasMatch(digest)) throw const FormatException('字体目录元数据有误');
        files.add((path:path,name:pieces.last,bytes:size,digest:digest));
        total+=size;
      }
      if (total>256*1024*1024 || files.isEmpty || files.length>32) continue;
      final FontListing listing=(key:key,label:row['label'] as String,rights:row['rights'] as String,
          bytes:total,count:files.length,official:link(row['official']),license:link(row['license']));
      entries[key]=(listing:listing,files:List<_TypefaceAsset>.unmodifiable(files));
    }
  }

  Directory directory(Directory root,String key) {
    if (!entries.containsKey(key)) throw const FormatException();
    return Directory(root.path+'/catalogue/'+revision+'/'+key);
  }

  Future<bool> available(Directory root,String key) async {
    final target=directory(root,key);
    if (await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.directory) return false;
    for (final asset in entries[key]!.files) {
      final file=File(target.path+'/'+asset.name);
      if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
          await file.length()!=asset.bytes) return false;
    }
    return true;
  }

  // Git hashes the object header and contents. A checksum mismatch, a quota
  // response or a partial family cannot become an installed font.
  static Future<void> verify(String path,_TypefaceAsset asset) async {
    final file=File(path);
    if (await file.length()!=asset.bytes) throw const Failure(Problem.malformed,'字体大小与目录不一致');
    final bytes=() async* {
      yield utf8.encode('blob '+asset.bytes.toString()+'\u0000');
      yield* file.openRead();
    };
    if ((await sha1.bind(bytes()).single).toString()!=asset.digest) {
      throw const Failure(Problem.malformed,'字体校验未通过，请稍后重试');
    }
  }

  void cancel() {
    final client=_download;
    _download=null;
    client?.close(force:true);
  }

  Future<void> fetch(Directory root,String key,Library store,void Function(int) progress) async {
    if (_busy) throw const Failure(Problem.unavailable,'已有字体正在下载');
    final family=entries[key];
    if (family==null) throw const FormatException();
    final where=directory(root,key);
    final client=routed(store)..connectionTimeout=const Duration(seconds:15);
    _busy=true;
    _download=client;
    Directory? stage;
    const stopped=Failure(Problem.cancelled,'已取消下载');
    void check() { if (!identical(_download,client)) throw stopped; }
    try {
      await where.parent.create(recursive:true);
      final temp=await where.parent.createTemp('.incoming-');
      stage=temp;
      var complete=0;
      for (final asset in family.files) {
        check();
        final uri=Uri.https('raw.githubusercontent.com','/$_fontSource/$revision/'+asset.path);
        final request=await client.getUrl(uri);
        request.followRedirects=false;
        final response=await request.close().timeout(const Duration(seconds:25));
        if (response.statusCode!=200) throw const Failure(Problem.transport,'字体源暂不可用');
        final path=temp.path+'/'+asset.name;
        final writer=await File(path).open(mode:FileMode.write);
        var count=0;
        try {
          await for(final chunk in response.timeout(const Duration(seconds:25))) {
            check();
            count+=chunk.length;
            if (count>asset.bytes) throw const Failure(Problem.malformed,'文件长度超出目录标注');
            await writer.writeFrom(chunk);
            progress(complete+count);
          }
        } finally { await writer.close(); }
        await verify(path,asset);
        complete+=count;
      }
      check();
      // Keep a previous incomplete copy recoverable until the rename succeeds.
      if (await where.exists()) {
        final old=await where.rename(temp.path+'-previous');
        try {
          await temp.rename(where.path);
        } catch (_) {
          await old.rename(where.path);
          rethrow;
        }
        stage=null;
        try { await old.delete(recursive:true); } on FileSystemException { /* orphan stays outside the catalog */ }
      } else {
        await temp.rename(where.path);
        stage=null;
      }
    } catch (_) {
      if (!identical(_download,client)) throw stopped;
      rethrow;
    } finally {
      client.close(force:true);
      _download=null;
      _busy=false;
      if (stage!=null) {
        try { await stage.delete(recursive:true); } on FileSystemException { /* never exposed as installed */ }
      }
    }
  }
}
