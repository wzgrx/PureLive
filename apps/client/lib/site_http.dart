import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';

import 'windows_directory.dart';

/// A method call is owned by one engine. A background engine without this
/// channel can use the ordinary Dart transport.
final class PublicSiteClient {
  static const _channel=MethodChannel('astra/site_http');
  static int _serial=0;
  static SiteRequest? get available=>Platform.isAndroid || Platform.isWindows?_send:null;

  static Future<SiteReply?> _send(Uri url,Map<String,String> headers,
      Uint8List? body,int limit,ProxyEndpoint? proxy) async {
    if (Platform.isWindows) {
      if (url.host!='kick.com' || body!=null) return null;
      final response=await windowsKickDirectory(url,limit,proxy?.authority);
      return response==null?null:(status:response.$1,body:response.$2);
    }
    if (!Platform.isAndroid) return null;
    final id=++_serial;
    try {
      final data=await _channel.invokeMapMethod<String,Object?>('read',{
        'id':id,'url':url.toString(),'max':limit,'headers':headers,
        if (body!=null) 'payload':body,
        if (proxy!=null) ...{'proxy':proxy.host,'port':proxy.port},
      }).timeout(const Duration(seconds:10));
      if (data==null) throw const Failure(Problem.transport,'系统网络请求没有结果');
      final status=data['status'],bytes=data['body'];
      if (status is! int || bytes!=null && bytes is! Uint8List) {
        throw const Failure(Problem.malformed,'系统网络响应格式异常');
      }
      return (status:status,body:bytes as Uint8List?);
    } on MissingPluginException {
      return null;
    } on TimeoutException {
      _channel.invokeMethod<void>('cancel',id).ignore();
      throw const Failure(Problem.transport,'系统网络请求超时');
    } on PlatformException catch (error) {
      throw switch(error.code) {
        'cancelled'=>const Failure(Problem.cancelled,'本次加载已取消'),
        'large'=>const Failure(Problem.malformed,'平台返回的数据超过限制'),
        'busy'=>const Failure(Problem.throttled,'系统网络请求过多，请稍后重试'),
        'protocol'=>const Failure(Problem.transport,'服务器未提供需要的网络协议'),
        _=>const Failure(Problem.transport,'系统网络请求失败，请检查网络和代理设置'),
      };
    }
  }
}
