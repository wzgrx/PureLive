import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _Path = (int route,int page,int area,int cap);
typedef _Result = (int status,Uint8List? data);

/// Match only public index requests. User searches, navigation URLs,
/// authentication and media requests never leave their original transport.
_Path? _publicPath(Uri uri,int limit) {
  if (uri.scheme!='https' || uri.port!=443 || uri.hasFragment ||
      uri.userInfo.isNotEmpty || limit<1 || limit>4194304) return null;
  final query=uri.queryParameters;
  int number(String? text)=>text!=null && RegExp(r'^\d{1,12}$').hasMatch(text)?int.parse(text):-1;
  if (uri.host=='api.live.bilibili.com') {
    final page = number(query['page']);
    if (uri.path=='/room/v1/Area/getList' && query.length==2 &&
        query['need_entrance']=='1' && query['parent_id']=='0') return (2,1,0,limit);
    if (page<1 || page>10000) return null;
    if (uri.path=='/xlive/web-interface/v1/webMain/getMoreRecList' &&
        query.length==2 && query['platform']=='web') return (1,page,0,limit);
    final topic=number(query['area_id']);
    if (uri.path=='/room/v1/area/getRoomList' && query.length==4 && topic>=0 &&
        query['page_size']=='30' && query['sort_type']=='online') return (3,page,topic,limit);
  }
  if (!uri.hasQuery) {
    if (uri.host=='m.douyu.com' && uri.path=='/api/cate/list') return (5,1,0,limit);
    if (uri.host!='www.douyu.com') return null;
    final hot = RegExp(r'^/japi/weblist/apinc/allpage/6/([1-9]\d{0,3})$').firstMatch(uri.path);
    if (hot!=null) return (4,number(hot[1]),0,limit);
    final topic = RegExp(r'^/gapi/rkc/directory/mixList/2_([1-9]\d{0,11})/([1-9]\d{0,3})$').firstMatch(uri.path);
    if (topic!=null) return (6,number(topic[2]),number(topic[1]),limit);
  }
  return null;
}

_Result _fetch(_Path input) {
  final (route,page,area,limit) = input;
  final get = DynamicLibrary.executable().lookupFunction<
      Int32 Function(Uint32,Uint32,Uint64,Pointer<Uint8>,Uint32,Pointer<Uint32>),
      int Function(int,int,int,Pointer<Uint8>,int,Pointer<Uint32>)>('AstraDirectory');
  return using((arena) {
    final bytes = arena<Uint8>(limit);
    final length = arena<Uint32>();
    final status = get(route,page,area,bytes,limit,length);
    if (status!=200 || length.value==0 || length.value>limit) return (status,null);
    return (status,Uint8List.fromList(bytes.asTypedList(length.value)));
  });
}

final _running=<_Path,Future<_Result>>{};

Future<_Result?> windowsDirectory(Uri url,int limit) async {
  if (!Platform.isWindows) return null;
  final job=_publicPath(url,limit);
  if (job==null || _running.length>=2 && !_running.containsKey(job)) return null;
  // Keep the slot until the actual native call returns, even if the UI left.
  final pending = _running[job] ??= Isolate.run<_Result>(()=>_fetch(job))
      .whenComplete(() { _running.remove(job); });
  try {
    return await pending.timeout(const Duration(seconds:11));
  } catch (_) { return (0,null); }
}

// The native host is fixed. Only a relative public catalogue path crosses
// the FFI boundary. Directory pages can share the same in-flight worker.
typedef _KickJob=({String path,String proxy,int cap});
final _kickReads=<_KickJob,Future<_Result?>>{};

_Result? _readKick(_KickJob job) {
  final library=DynamicLibrary.executable();
  if (!library.providesSymbol('AstraKickPages')) return null;
  final fetch=library.lookupFunction<
    Int32 Function(Pointer<Utf16>,Pointer<Utf16>,Pointer<Uint8>,Uint32,Pointer<Uint32>),
    int Function(Pointer<Utf16>,Pointer<Utf16>,Pointer<Uint8>,int,Pointer<Uint32>)>('AstraKickPages');
  return using((arena) {
    final bytes=arena<Uint8>(job.cap);
    final length=arena<Uint32>();
    final status=fetch(job.path.toNativeUtf16(allocator:arena),job.proxy.toNativeUtf16(allocator:arena),
      bytes,job.cap,length);
    if (status!=200 || length.value>job.cap) return (status,null);
    return (status,Uint8List.fromList(bytes.asTypedList(length.value)));
  });
}

Future<_Result?> windowsKickDirectory(Uri uri,int limit,String? proxy) async {
  if (!Platform.isWindows || uri.scheme!='https' || uri.host!='kick.com' || uri.port!=443 ||
      uri.userInfo.isNotEmpty || uri.hasFragment || limit<1 || limit>8388608) return null;
  final path=uri.path+(uri.hasQuery?'?'+uri.query:'');
  if (path.length>8192 || path.contains(RegExp(r'[\x00-\x20\x7f\\#]'))) return (0,null);
  final job=(path:path,proxy:proxy??'',cap:limit);
  if (_kickReads.length>=8 && !_kickReads.containsKey(job)) return (0,null);
  final request=_kickReads[job]??=Isolate.run<_Result?>(()=>_readKick(job))
    .whenComplete(() { _kickReads.remove(job); });
  try {
    return await request.timeout(const Duration(seconds:10));
  } catch (_) {
    return (0,null);
  }
}
