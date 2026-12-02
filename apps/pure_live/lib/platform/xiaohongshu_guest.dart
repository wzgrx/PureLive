import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';

import 'package:pure_live/platform/public_guest_transport.dart';
import 'package:pure_live/platform/twitch_webview_http.dart';

/// The finite browser operation, isolated from platform plugins for testing.
abstract interface class XiaohongshuGuestBrowser {
  /// Loads the public [page], observes only read-only visitor traffic and
  /// runs [script]. Cancellation, failure and success all dispose the page.
  Future<Object?> run({required Uri page, required String script, String? proxyRule, CancelToken? cancel});
}

/// Anonymous directory and RWP bootstrap. Browsers exist only during a
/// request; playback and subsequent chat use the normal native transports.
final class WebViewXiaohongshuGuest implements XiaohongshuGuest {
  /// Creates the visitor client. It never reads CookieVault or account data.
  new({required this.proxy, XiaohongshuGuestBrowser? browser, DateTime Function()? now})
    : browser = browser ?? InAppXiaohongshuGuestBrowser(),
      _now = now ?? DateTime.now;

  /// Platforms with the existing WebView plugin backend.
  static bool get isAvailable =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// Same per-platform route used by HTTP and the independent socket.
  final ProxyPolicy proxy;

  /// Temporary page implementation.
  final XiaohongshuGuestBrowser browser;
  final DateTime Function() _now;
  XiaohongshuPushIdentity? _identity;
  DateTime? _identityAt;

  Future<Object?> _run(Uri page, String script, CancelToken? cancel) async {
    if (cancel?.isCancelled ?? false) throw const TransportFailure('xiaohongshu', TransportReason.cancelled);
    final route = proxy.routeFor('xiaohongshu', page);
    try {
      final value = await browser.run(
        page: page,
        script: script,
        proxyRule: route is HttpProxyRoute ? Uri(scheme: 'http', host: route.host, port: route.port).authority : null,
        cancel: cancel,
      );
      if (cancel?.isCancelled ?? false) throw const TransportFailure('xiaohongshu', TransportReason.cancelled);
      return value;
    } on TransportFailure {
      rethrow;
    } on SiteError {
      rethrow;
    } on TimeoutException {
      throw const TransportFailure('xiaohongshu', TransportReason.timeout, 'Visitor initialization timed out');
    } on Object {
      // Plugin and JS errors can include credentials. Keep diagnostics fixed.
      throw const TransportFailure('xiaohongshu', TransportReason.connect, 'Visitor initialization failed');
    }
  }

  Future<String> _request(String path, CancelToken? cancel) async {
    final value = await _run(Uri.parse('https://www.xiaohongshu.com/livelist'), requestScript(path), cancel);
    if (value is! String || value.length > 2 * 1024 * 1024) {
      throw const ApiChanged('xiaohongshu', 'Invalid visitor response');
    }
    return value;
  }

  @override
  Future<String> categories({CancelToken? cancel}) => _request('/api/sns/red/live/web/feed/category', cancel);

  @override
  Future<String> directory({required String category, required String cursor, CancelToken? cancel}) {
    if (!RegExp(r'^\d{1,8}$').hasMatch(category) || cursor.isEmpty || cursor.length > 128) {
      throw ArgumentError('Invalid directory request');
    }
    final query =
        'cursor_score=${Uri.encodeComponent(cursor)}&source=13&category=${Uri.encodeComponent(category)}&pre_source=&extra_info=%7B%22image_formats%22:[%22jpg%22,%22webp%22,%22avif%22]%7D&size=27';
    return _request('/api/sns/red/live/web/feed/v1/squarefeed?$query', cancel);
  }

  @override
  Future<XiaohongshuPushIdentity> pushIdentity(String roomId, {bool refresh = false, CancelToken? cancel}) async {
    if (!XiaohongshuApi.isRoomId(roomId)) throw ArgumentError.value(roomId, 'roomId');
    if (cancel?.isCancelled ?? false) throw const TransportFailure('xiaohongshu', TransportReason.cancelled);
    if (refresh) {
      _identity = null;
      _identityAt = null;
    }
    final kept = _identity;
    if (kept != null && _identityAt != null) {
      final age = _now().difference(_identityAt!);
      if (!age.isNegative && age < const Duration(minutes: 5)) return kept;
    }
    final value = await _run(XiaohongshuApi.roomUrl(roomId), identityScript, cancel);
    if (value is! Map) throw const ApiChanged('xiaohongshu', 'Missing visitor identity');
    String field(String key) {
      final item = value[key];
      if (item is! String || item.isEmpty || item.length > 4096) {
        throw const ApiChanged('xiaohongshu', 'Incomplete visitor identity');
      }
      return item;
    }

    final identity = XiaohongshuPushIdentity(
      sid: field('sid'),
      uid: field('uid'),
      deviceId: field('deviceId'),
      fingerprint: field('fingerprint'),
      userAgent: field('userAgent'),
    );
    _identityAt = _now();
    return _identity = identity;
  }

  /// Uses the currently served website signer; no copied or hard-coded
  /// signature algorithm. Only the two public directory endpoints qualify.
  @visibleForTesting
  static String requestScript(String path) {
    final uri = Uri.parse(path);
    if (uri.hasScheme ||
        uri.hasAuthority ||
        !const ['/api/sns/red/live/web/feed/category', '/api/sns/red/live/web/feed/v1/squarefeed'].contains(uri.path)) {
      throw ArgumentError.value(path, 'path');
    }
    return '''
const path = ${jsonEncode(path)};
for (let n=0; n<250; n++) {
  const s = window.__pureLiveXhs;
  if (s && s.headers && typeof window._webmsxyw === 'function') {
    const headers = Object.assign({}, s.headers, window._webmsxyw(path));
    const r = await fetch('https://live-room.xiaohongshu.com'+path, {headers, credentials:'include'});
    if (r.status !== 200) throw new Error('Visitor directory refused');
    const body = await r.text();
    if (body.length > 2097152) throw new Error('Visitor response too large');
    return body;
  }
  await new Promise(resolve=>setTimeout(resolve,100));
}
throw new Error('Visitor directory unavailable');
''';
  }

  /// Only an acknowledged visitor handshake is returned. The page never
  /// sends a test comment, reaction, follow or account request on our behalf.
  @visibleForTesting
  static const String identityScript = '''
for (let n=0; n<250; n++) {
  const s=window.__pureLiveXhs;
  if(s && s.identity) return s.identity;
  if(s && s.refused) throw new Error('Visitor handshake refused');
  await new Promise(resolve=>setTimeout(resolve,100));
}
throw new Error('Visitor chat unavailable');
''';

  /// Observes the site's own feed headers and RWP auth ack, keeping them in
  /// the ephemeral incognito page. No general HTTP or account bridge exists.
  @visibleForTesting
  static const String captureScript = '''
(()=>{
  if(window.__pureLiveXhs)return;
  const state=window.__pureLiveXhs={};
  const wanted=k=>['x-s-common','xy-common-params','accept'].includes(k.toLowerCase());
  const feed=url=>{try{const u=new URL(url,location.href);return u.hostname==='live-room.xiaohongshu.com'&&u.pathname==='/api/sns/red/live/web/feed/v1/squarefeed';}catch{return false;}};
  const save=(url,headers)=>{
    if(!feed(url))return;
    const h={};new Headers(headers).forEach((v,k)=>{if(wanted(k))h[k]=v;});
    if(h['x-s-common'])state.headers=h;
  };
  const X=XMLHttpRequest.prototype,open=X.open,set=X.setRequestHeader,send=X.send;
  X.open=function(method,url,...rest){this.__plUrl=String(url);this.__plHeaders={};return open.call(this,method,url,...rest);};
  X.setRequestHeader=function(k,v){if(wanted(String(k)))this.__plHeaders[k]=String(v);return set.call(this,k,v);};
  X.send=function(...args){save(this.__plUrl,this.__plHeaders);return send.apply(this,args);};
  const fetch=window.fetch;
  window.fetch=function(input,options){save(typeof input==='string'?input:input.url,options?.headers||input?.headers);return fetch.apply(this,arguments);};
  const Socket=window.WebSocket;
  window.WebSocket=class extends Socket {
    constructor(...args){
      super(...args);
      if(String(args[0])!=='wss://apppush-rws.xiaohongshu.com/rwp')return;
      this.__plRwp=true;
      this.addEventListener('message',event=>{
        try{const f=JSON.parse(event.data);if(f.m!==this.__plAuthId)return;
          if(f.b?.a?.c===0)state.identity=this.__plIdentity;else state.refused=true;
        }catch{}
      });
    }
    send(data){
      if(this.__plRwp)try{const f=JSON.parse(data),b=f.b?.d?.b;
        if(f.t===2&&f.b?.d?.s===0&&b?.appId==='xhs-pc'&&b.authInfo?.authType==='generic'){
          this.__plAuthId=f.m;
          this.__plIdentity={sid:b.authInfo.sid,uid:b.authInfo.uid,deviceId:b.deviceInfo?.deviceId,fingerprint:b.deviceInfo?.fingerprint,userAgent:navigator.userAgent};
        }
      }catch{}
      return super.send(data);
    }
  };
})();
''';
}

/// A full-size but short-lived, isolated visitor page. It shares Twitch's
/// exclusive Android proxy scope; it is never kept per multiview cell.
final class InAppXiaohongshuGuestBrowser implements XiaohongshuGuestBrowser {
  /// Creates the browser.
  new({
    this.site = SiteIds.xiaohongshu,
    this.capture = WebViewXiaohongshuGuest.captureScript,
    this.requestTimeout = const Duration(seconds: 29),
  });

  /// Fixed operation budget, separate from its acknowledged cleanup allowance.
  final Duration requestTimeout;

  /// Namespace for one fixed-policy anonymous public operation.
  final String site;

  /// Application-owned observation script for this operation, never downloaded code.
  final String capture;

  static const MethodChannel _channel = MethodChannel('pure_live/xiaohongshu_guest');
  static int _sequence = 0;

  /// Android uses a dedicated profile or a separately owned browser process.
  /// The plugin's incognito flag
  /// deletes default-profile cookies, so it must never be used on Android.
  @visibleForTesting
  Future<Object?> androidRequest(
    Uri page,
    String script,
    CancelToken? cancel, {
    String? proxyRule,
    bool forceProcess = false,
    bool forceLateInjection = false,
  }) async {
    final id = 'xhs-${_sequence++}';
    final run = _channel.invokeMethod<String>('run', {
      'id': id,
      'url': page.toString(),
      'capture': capture,
      'script': script,
      if (requestTimeout != const Duration(seconds: 29)) 'timeoutMillis': requestTimeout.inMilliseconds,
      'proxyRule': ?proxyRule,
      if (forceProcess) 'forceProcess': true,
      if (forceLateInjection) 'forceLateInjection': true,
    });
    var requestFailed = false;
    try {
      final body = await Future.any([
        run,
        if (cancel != null)
          cancel.whenCancelled.then<String?>((_) => throw TransportFailure(site, TransportReason.cancelled)),
        // The finite native job returns its phase only after an
        // acknowledged cleanup (up to four more seconds).
      ]).timeout(requestTimeout + const Duration(seconds: 7));
      if (body == null || body.length > 2 * 1024 * 1024 + 65536) throw StateError('Invalid visitor result');
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['ok'] != true) throw StateError('Visitor request failed');
      return decoded['value'];
    } on PlatformException catch (error) {
      requestFailed = true;
      throw _visitorFailure(page, error, site: site);
    } on Object {
      requestFailed = true;
      rethrow;
    } finally {
      try {
        await _channel.invokeMethod<void>('cancel', {'id': id}).timeout(const Duration(seconds: 5));
      } on Object {
        // The native operation has its own cleanup deadline. A failed
        // redundant acknowledgement must not replace its diagnostic.
        if (!requestFailed) {
          throw TransportFailure(site, TransportReason.protocol, 'Visitor cleanup not acknowledged');
        }
      }
    }
  }

  static Exception _visitorFailure(Uri page, PlatformException error, {required String site}) {
    final reason = switch (error.code) {
      'cancelled' => TransportReason.cancelled,
      'timeout' => TransportReason.timeout,
      'unsupported' || 'cleanup' || 'invalid' => TransportReason.protocol,
      _ => TransportReason.connect,
    };
    final stageData = error.details;
    final data = stageData is Map<Object?, Object?> ? stageData : const <Object?, Object?>{};
    final stage = data['stage'];
    final label = switch (error.code) {
      'unsupported' => 'WebView visitor isolation unavailable',
      'cleanup' => 'Visitor cleanup failed',
      'network' => 'Visitor page request failed',
      'timeout' => 'Visitor initialization timed out',
      'cancelled' => 'Visitor initialization cancelled',
      'busy' => 'Visitor browser busy',
      _ => 'Visitor initialization failed',
    };
    // Do not propagate the native error message or arbitrary diagnostics.
    final hints = [
      if (site != SiteIds.xiaohongshu) 'public' else if (page.path == '/livelist') 'directory' else 'chat',
      if (stage is String &&
          const {'created', 'profile_clear', 'load_requested', 'load_started', 'script'}.contains(stage))
        'stage=$stage',
      if (data['backend'] == 'process') 'backend=process',
      if (data['network_code'] case final int code when code < 0 && code >= -30) 'webview=$code',
      if (data['missing'] case final List<Object?> missing)
        for (final feature in const [
          'MULTI_PROFILE',
          'DOCUMENT_START_SCRIPT',
          'WEB_MESSAGE_LISTENER',
          'DELETE_BROWSING_DATA',
        ])
          if (missing.contains(feature)) 'missing=$feature',
      for (final key in const ['has_headers', 'has_identity', 'signer'])
        if (data[key] case final bool present) '$key=$present',
    ];
    if (error.code == 'unsupported' && data['backend'] == 'webkitgtk') {
      return ApiChanged.withCode(
        site,
        ApiFailureCode.publicBrowserRuntimeUnavailable,
        'WebKitGTK visitor runtime unavailable',
      );
    }
    if (error.code == 'unsupported' && site == SiteIds.xiaohongshu) {
      return ApiChanged.withCode(
        'xiaohongshu',
        ApiFailureCode.xiaohongshuVisitorIsolationUnavailable,
        '$label (${hints.join(', ')})',
      );
    }
    return TransportFailure(site, reason, '$label (${hints.join(', ')})');
  }

  @override
  Future<Object?> run({required Uri page, required String script, String? proxyRule, CancelToken? cancel}) =>
      InAppHeadlessBrowser.exclusive(
        proxyRule: Platform.isLinux ? null : proxyRule,
        body: () async {
          if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
          if (Platform.isLinux) return await androidRequest(page, script, cancel, proxyRule: proxyRule);
          if (proxyRule != null &&
              (!Platform.isAndroid || !await WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE))) {
            throw TransportFailure(site, TransportReason.protocol, 'Visitor browser cannot use the configured proxy');
          }
          if (Platform.isAndroid) return await androidRequest(page, script, cancel, proxyRule: proxyRule);
          final loaded = Completer<InAppWebViewController>();
          final view = HeadlessInAppWebView(
            initialSize: const Size(1280, 900),
            initialUrlRequest: URLRequest(url: WebUri.uri(page)),
            initialSettings: InAppWebViewSettings(
              incognito: true,
              transparentBackground: true,
              userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            ),
            initialUserScripts: UnmodifiableListView([
              UserScript(source: capture, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
            ]),
            onLoadStop: (controller, url) {
              if (!loaded.isCompleted) loaded.complete(controller);
            },
          );
          Future<Object?> execute() async {
            await view.run();
            final controller = await loaded.future;
            final result = await controller.callAsyncJavaScript(functionBody: script);
            if (result == null || result.error != null) throw StateError('Visitor script failed');
            final value = result.value;
            if (site != SiteIds.tiktok) return value;
            final target = PublicGuestTransport.target(value);
            if (target == null) return value;
            Object? cookies;
            if (Platform.isWindows) {
              final response = await controller.callDevToolsProtocolMethod(
                methodName: 'Network.getCookies',
                parameters: {
                  'urls': [target.toString()],
                },
              );
              final decoded = response is String ? jsonDecode(response) : response;
              cookies = decoded is Map ? decoded['cookies'] : null;
            } else if (Platform.isMacOS || Platform.isIOS) {
              cookies = await MethodChannel('com.pichillilorenzo/flutter_inappwebview_${controller.getViewId()}')
                  .invokeMethod<Object?>('pureLivePrivateCookies', {'url': target.toString()});
            } else {
              throw StateError('Private visitor backend missing');
            }
            if (cancel?.isCancelled ?? false) throw TransportFailure(site, TransportReason.cancelled);
            return PublicGuestTransport.attach(value as Map<Object?, Object?>, cookies);
          }

          try {
            return await Future.any([
              execute(),
              if (cancel != null)
                cancel.whenCancelled.then<Object?>((_) => throw TransportFailure(site, TransportReason.cancelled)),
            ]).timeout(requestTimeout + const Duration(seconds: 1));
          } finally {
            if (view.isRunning()) await view.dispose();
          }
        },
      );
}
