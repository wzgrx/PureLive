part of 'astra_adapters.dart';

/// Only the public catalogue endpoints below use the optional host transport.
/// Media, sign-in, authenticated calls and arbitrary addresses stay on the
/// existing client. A host that returned an HTTP status owns the result.
typedef SiteReply=({int status,Uint8List? body});
typedef SiteRequest=Future<SiteReply?> Function(Uri url,Map<String,String> headers,
    Uint8List? body,int maximum,ProxyEndpoint? proxy);

bool _usesPlatformClient(Uri uri,bool post) {
  if (uri.scheme!='https' || uri.port!=443 || uri.hasFragment || uri.userInfo.isNotEmpty ||
      uri.toString().length>8192) return false;
  if (uri.host=='gql.twitch.tv') return post && uri.path=='/gql' && !uri.hasQuery;
  if (post) return false;
  if (uri.host=='kick.com') {
    return const {'/api/v1/categories','/api/v1/subcategories','/stream/livestreams/en',
        '/api/search'}.contains(uri.path) ||
        RegExp(r'^/api/v2/channels/[a-zA-Z0-9_-]{1,100}$').hasMatch(uri.path);
  }
  return uri.host=='live-room.xiaohongshu.com' && const {
    '/api/sns/red/live/web/feed/category','/api/sns/red/live/web/feed/v1/squarefeed',
  }.contains(uri.path);
}

extension _SiteTransport on WebTransport {
  Future<Uint8List?> _hostExchange(http.Request request,int limit) async {
    final send=siteRequest;
    final uri=request.url;
    if (send==null || limit<1 || limit>8388608 ||
        !_usesPlatformClient(uri,request.method=='POST')) return null;
    final values=<String,String>{};
    for (final field in request.headers.entries) {
      final key=field.key.toLowerCase();
      if (!const {'user-agent','accept','origin','referer','device-id','client-id','content-type',
          'accept-language'}.contains(key)) return null;
      if (field.value.length>1024 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(field.value)) return null;
      values[key]=field.value;
    }
    final body=request.method=='POST'?request.bodyBytes:null;
    if (body!=null && body.length>262144) return null;
    final proxy=settings?.route(RouteScope.app,uri);
    final result=await send(uri,values,body,limit,proxy);
    if (result==null) return null;
    if (settings?.route(RouteScope.app,uri)?.authority!=proxy?.authority) {
      throw const Failure(Problem.cancelled,'网络设置已变更，请重新加载');
    }
    final code=result.status;
    settings?.recordEvent(SystemEvent.systemDirectory,status:code>=100 && code<=599?code:null);
    if (code==429) throw const Failure(Problem.throttled,'请求频繁，请稍后再试',httpStatus:429);
    if (code==451) throw const Failure(Problem.unavailable,'平台未在当前地区提供此内容',httpStatus:451);
    if (code==-2) throw const Failure(Problem.transport,'当前连接未协商到 HTTP/2，请检查系统和代理设置');
    if (code==-3) throw const Failure(Problem.malformed,'平台响应超过本次请求限制');
    if (code<100 || code>599) throw const Failure(Problem.transport,'系统网络连接未完成，请检查网络和代理设置');
    if (code!=200) throw Failure(Problem.transport,'服务器返回 HTTP '+code.toString(),httpStatus:code);
    final bytes=result.body;
    if (bytes==null || bytes.length>limit) throw const Failure(Problem.malformed,'平台返回的数据过大或不完整');
    return bytes;
  }
}
