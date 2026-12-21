part of 'astra_adapters.dart';

typedef DavFile = ({String name,int size,DateTime? modified,bool folder,String? tag});

final class DavRemote {
  DavRemote(this.server,this.login,{this.connected});
  final bool Function()? connected;
  final DavEndpoint server;
  final DavLogin login;
  static const maxBytes = 33554432;
  static const _bad = Failure(Problem.transport,'WebDAV 请求失败，请检查网络、地址和服务端设置');

  Future<Uint8List> _request(String method,List<String> segments,{
    bool directory = false,List<int>? body,Map<String,String> headers = const {},
    required Set<int> accept,int max = 65536,void Function(String)? captureTag,
    bool Function()? current,
  }) async {
    void ensureCurrent() {
      if (connected?.call()==false || current?.call()==false) {
        throw const Failure(Problem.cancelled,'已取消备份');
      }
    }
    ensureCurrent();
    login.validate();
    final url = server.under(segments,directory:directory);
    final http = HttpClient()..autoUncompress = false..connectionTimeout = const Duration(seconds:10);
    Future<Uint8List> run() async {
      final request = await http.openUrl(method,url);
      // DNS and connection establishment can outlive the route, policy
      // or upload lease. Nothing has been added to this request yet.
      try {
        ensureCurrent();
      } catch (_) {
        request.done.ignore();
        request.abort();
        rethrow;
      }
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptEncodingHeader,'identity');
      if (!login.empty) {
        final token = base64.encode(utf8.encode(login.user + ':' + login.password));
        request.headers.set(HttpHeaders.authorizationHeader,'Basic ' + token);
      }
      headers.forEach((key,value) => request.headers.set(key,value));
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      } else {
        request.contentLength = 0;
      }
      final response = await request.close();
      final status = response.statusCode;
      if (!accept.contains(status)) {
        if (status == 401 || status == 403) throw const Failure(Problem.login,'登录失败或目录权限不足');
        if (status == 409 || status == 412) throw const Failure(Problem.unavailable,'目录或文件已变化，请刷新后重试');
        if (status == 404) throw const Failure(Problem.unavailable,'远端路径不存在',httpStatus:404);
        if (status >= 300 && status < 400) throw const Failure(Problem.transport,'服务器要求跳转，请直接填写最终地址');
        if (status == 507) throw const Failure(Problem.unavailable,'远端存储空间不足');
        throw Failure(Problem.transport,'WebDAV 响应异常（HTTP ' + status.toString() + '）');
      }
      final revision = response.headers.value(HttpHeaders.etagHeader);
      if (revision != null && _strong.hasMatch(revision)) captureTag?.call(revision);
      if (response.contentLength > max) throw const Failure(Problem.unavailable,'远端文件过大');
      final bytes = BytesBuilder(copy:false);
      await for (final chunk in response.timeout(const Duration(seconds:15))) {
        if (bytes.length + chunk.length > max) throw const Failure(Problem.unavailable,'远端内容超出限制');
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    }
    try {
      return await run().timeout(const Duration(seconds:90));
    } on Failure {
      rethrow;
    } catch (_) {
      throw _bad;
    } finally {
      http.close(force:true);
    }
  }

  // WsgiDAV omits the surrounding quotes in DAV:getetag even when
  // returning a quoted HTTP ETag for the same resource. Only repair a
  // single bare token in XML. HTTP weak tags are never strong validators.
  static final _strong = RegExp(r'^"[\x21\x23-\x7e]{1,200}"$');
  static final _bare = RegExp(r'^[a-zA-Z0-9._:-]{1,200}$');
  static String? _listingTag(String value) {
    if (_strong.hasMatch(value)) return value;
    return _bare.hasMatch(value) ? '"$value"' : null;
  }

  static const _fields = '<?xml version="1.0" encoding="utf-8"?>'
    '<d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getlastmodified/>'
    '<d:getcontentlength/><d:getetag/></d:prop></d:propfind>';

  Future<List<DavFile>> list(List<String> folder,{bool check = false}) async {
    final xml = await _request('PROPFIND',folder,directory:true,body:utf8.encode(_fields),
      accept:{207},max:4194304,headers:{'Content-Type':'application/xml; charset=utf-8','Depth':check ? '0' : '1'});
    final root = server.under(folder,directory:true);
    try {
      final text = utf8.decode(xml);
      if (RegExp(r'<!DOCTYPE|<!ENTITY',caseSensitive:false).hasMatch(text)) throw _bad;
      final document = XmlDocument.parse(text);
      final files = <String,DavFile>{};
      final ambiguous=<String>{};
      if (document.rootElement.name.local != 'multistatus') throw _bad;
      final base = root.pathSegments.where((e) => e.isNotEmpty).toList();
      Iterable<XmlElement> children(XmlElement e,String name) => e.childElements.where((c) => c.name.local == name);
      String field(XmlElement e,String name) => children(e,name).firstOrNull?.innerText.trim() ?? '';
      var success = false;
      for (final row in children(document.rootElement,'response')) {
        final href = field(row,'href');
        if (href.isEmpty || href.contains('\\') || RegExp(r'(^|/)(?:\.|%2e){1,2}(/|$)',caseSensitive:false).hasMatch(href)) continue;
        final current = root.resolve(href);
        if (current.origin != root.origin || current.userInfo.isNotEmpty || current.hasQuery || current.hasFragment) continue;
        final parts = current.pathSegments.toList();
        if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
        if (parts.length < base.length || parts.length > base.length+1 ||
            base.indexed.any((e) => parts[e.$1] != e.$2)) continue;
        final flags = children(row,'propstat').where((e) =>
          RegExp(r'^HTTP/\S+\s+2\d\d\b').hasMatch(field(e,'status')));
        final props = flags.expand((stat) => children(stat,'prop')).toList();
        if (props.isEmpty || check && parts.length!=base.length) continue;
        success = true;
        if (parts.length == base.length) continue;
        final name = parts.last;
        if (!DavEndpoint.validSegment(name)) continue;
        String read(String key) => props.map((e) => field(e,key)).where((v) => v.isNotEmpty).firstOrNull ?? '';
        final collection = props.expand((p) => children(p,'resourcetype'))
          .any((p) => children(p,'collection').isNotEmpty);
        DateTime? modified;
        try { modified = HttpDate.parse(read('getlastmodified')).toLocal(); } catch (_) {
          modified = DateTime.tryParse(read('getlastmodified'))?.toLocal();
        }
        if (ambiguous.contains(name)) continue;
        final tags=props.expand((p)=>children(p,'getetag')).map((e)=>e.innerText.trim()).toSet();
        final tag=tags.length==1?tags.single:'';
        final DavFile entry=(name:name,folder:collection,modified:modified,
          size:int.tryParse(read('getcontentlength')) ?? -1,
          tag:_listingTag(tag));
        // Two conflicting depth-one rows cannot identify a file for
        // selection or retention, regardless of server response order.
        if (files.containsKey(name) && files[name]!=entry) {
          files.remove(name);
          ambiguous.add(name);
        } else {
          files[name]=entry;
        }
      }
      if (!success && (check || children(document.rootElement,'response').isNotEmpty)) throw _bad;
      final sorted = files.values.toList()..sort((a,b) {
        if (a.folder != b.folder) return a.folder ? -1 : 1;
        final time = (b.modified?.millisecondsSinceEpoch ?? 0).compareTo(a.modified?.millisecondsSinceEpoch ?? 0);
        return time == 0 ? a.name.compareTo(b.name) : time;
      });
      return sorted;
    } catch (_) {
      throw const Failure(Problem.malformed,'请检查服务器地址及 WebDAV 目录格式');
    }
  }

  Future<void> create(List<String> parts) async {
    await _request('MKCOL',parts,directory:true,accept:{201,405});
  }

  Future<void> save(List<String> folder,String name,Uint8List data,
      {void Function(String)? captureTag,bool Function()? current}) async {
    if (data.isEmpty || data.length > maxBytes) throw const Failure(Problem.unavailable,'备份过大，请选择仅关注');
    await _request('PUT',[...folder,name],accept:{200,201,204},body:data,captureTag:captureTag,current:current,
      headers:{'Content-Type':'application/octet-stream','If-None-Match':'*'});
  }

  // Only a byte-for-byte match counts as an acknowledged upload. A name,
  // modification time or length alone is not proof of ownership. No archive
  // is decompressed or opened while reconciling an interrupted PUT.
  Future<({String? tag})?> _uploaded(List<String> folder,_DavAttempt attempt) async {
    String? tag;
    final Uint8List data;
    try {
      data=await _request('GET',[...folder,attempt.name],accept:{200},max:maxBytes,
          headers:const {'Cache-Control':'no-cache'},captureTag:(value)=>tag=value);
    } on Failure catch (error) {
      if (error.httpStatus==404) return null;
      rethrow;
    }
    if (data.length!=attempt.size || await _DavAttempt.digestOf(data)!=attempt.digest) return null;
    return (tag:tag);
  }

  Future<Uint8List> load(List<String> folder,DavFile file) async {
    if (file.folder || file.size > maxBytes) throw const Failure(Problem.malformed,'请选择 32 MB 以内的文件');
    return _request('GET',[...folder,file.name],accept:{200},max:maxBytes,
      headers:{if (file.tag != null) 'If-Match':file.tag!});
  }

  Future<void> remove(List<String> folder,DavFile file,{bool Function()? current}) async {
    if (file.folder) throw const Failure(Problem.unavailable,'请只选择单个备份文件');
    await _request('DELETE',[...folder,file.name],accept:{200,204},current:current,
      headers:{if (file.tag != null) 'If-Match':file.tag!});
  }
}
