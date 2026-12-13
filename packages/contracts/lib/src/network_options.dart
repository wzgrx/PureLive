part of '../astra_contracts.dart';

enum RouteScope { app, video }

final class ProxyEndpoint {
  const ProxyEndpoint._(this.host,this.port);
  final String host;
  final int port;
  String get authority=>Uri(host:host,port:port).authority;
  static ProxyEndpoint? parse(String raw,int port) {
    if (port<1 || port>65535) return null;
    var host=raw.trim().toLowerCase();
    if (host.isEmpty || host.length>253) return null;
    if (host.startsWith('[') && host.endsWith(']')) host=host.substring(1,host.length-1);
    if (host.contains(':')) {
      if (!RegExp(r'^[a-f0-9:.]+$').hasMatch(host)) return null;
      try { Uri.parseIPv6Address(host); } on FormatException { return null; }
    } else {
      if (host.split('.').any((label)=>!RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(label))) return null;
      if (RegExp(r'^[0-9.]+$').hasMatch(host)) {
        try { Uri.parseIPv4Address(host); } on FormatException { return null; }
      }
    }
    return ProxyEndpoint._(host,port);
  }

  /// Explicit local endpoints, including the private HLS relay and LAN
  /// channels, must not leak opaque playback tokens to a proxy.
  static bool external(Uri uri) {
    if (!const {'https','http','wss','ws'}.contains(uri.scheme)) return false;
    final name=uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'),'');
    if (name.contains(':')) {
      try {
        final bytes=Uri.parseIPv6Address(name);
        return (bytes[0]&0xe0)==0x20;
      } on FormatException { return false; }
    }
    if (!name.contains('.') || name.endsWith('.local') || name.endsWith('.localhost') ||
        name.endsWith('.lan') || name.endsWith('.internal')) return false;
    if (RegExp(r'^[0-9.]+$').hasMatch(name)) {
      try {
        final ip=Uri.parseIPv4Address(name);
        if (ip[0]==0 || ip[0]==10 || ip[0]==127 || ip[0]>=224 ||
            ip[0]==172 && ip[1]>=16 && ip[1]<=31 || ip[0]==192 && ip[1]==168 ||
            ip[0]==169 && ip[1]==254 || ip[0]==100 && ip[1]>=64 && ip[1]<=127) return false;
      } on FormatException { return false; }
    }
    return true;
  }
}

extension RoutePreferences on Library {
  ProxyEndpoint? endpoint(RouteScope mode) {
    final app=mode==RouteScope.app;
    final value=preference(app?'appProxyHost':'proxyHost');
    final port=preference(app?'appProxyPort':'proxyPort');
    return ProxyEndpoint.parse(value is String?value:'',port is int?port:7897);
  }

  ProxyEndpoint? route(RouteScope mode,Uri uri) {
    if (!ProxyEndpoint.external(uri)) return null;
    if (preference(mode==RouteScope.app?'enableAppProxy':'enableProxy')!=true) return null;
    return endpoint(mode)??(throw const Failure(Problem.unavailable,'请检查网络代理的地址和端口'));
  }
}
