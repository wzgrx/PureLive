import 'dart:io';
import 'package:astra_contracts/astra_contracts.dart';

HttpClient routed(Library? store,{RouteScope scope=RouteScope.app}) {
  final client=HttpClient();
  if (store!=null) {
    client.findProxy=(uri) {
      final endpoint=store.route(scope,uri);
      return endpoint==null ? 'DIRECT':'PROXY '+endpoint.authority;
    };
  }
  return client;
}

/// User-initiated connectivity check, using an HTTPS handshake with the
/// public catalogue. A listening port alone doesn't prove forwarding works.
Future<void> checkEndpoint(ProxyEndpoint endpoint) async {
  final client=HttpClient()
    ..connectionTimeout=const Duration(seconds:6)
    ..findProxy=(_)=>'PROXY '+endpoint.authority;
  try {
    final req=await client.headUrl(Uri.https('github.com','/wzgrx/PureLive'))
        .timeout(const Duration(seconds:8));
    req.followRedirects=false;
    final response=await req.close().timeout(const Duration(seconds:8));
    if (response.statusCode<200 || response.statusCode>=400) {
      throw const Failure(Problem.transport,'代理可连接，但目标站点未返回成功响应');
    }
  } finally {
    client.close(force:true);
  }
}
